"use strict";

/* Stopping a viewport tool from the panel: the Mark floor and Classify tools each take one stop at a time, a
   refused stop can be sent again, and a view that is not shown stops its tool once, not on every snapshot. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var source = require("../support/panel_source");

function start(entries) {
  var context = {
    document: dom.buildDocument(source.markup("index.html")), Intl: Intl, innerWidth: 1280, innerHeight: 800,
    sketchup: { ph_composer_message: function () {} }
  };
  context.window = context;
  dom.attachEvents(context);
  var modules = source.start(context, entries);
  modules.document = context.document;
  return modules;
}

/* One tool's panel half, driven by snapshots: `stops()` is how many stops it has sent. */
function markFloor() {
  var sent = [], refusals = [];
  var MarkPaint = start(["features/spaces/mark_paint"])["features/spaces/mark_paint"];
  var tool, paint = new MarkPaint({ session: "s", refuse: function (message) { refusals.push(message); },
    send: function (type, payload) { sent.push(payload); tool.sending(payload); } });
  tool = driver(sent, "ph_composer.spaces.mark_tool", "ph_composer.spaces.mark_tool.stop",
    function (state) { paint.consume(state); }, paint);
  tool.paint = paint; tool.refusals = refusals;
  return tool;
}
function classify() {
  var sent = [], tool, modules = start(["features/zones/classify"]), module = modules["features/zones/classify"];
  function send(type, payload) { sent.push(payload); tool.sending(payload); }
  tool = driver(sent, "ph_composer.zones.faces.palette", "ph_composer.zones.faces.stop_classifying",
    function (state) { module.refresh(state, send); }, module);
  tool.document = modules.document;
  return tool;
}
function driver(sent, section, stopName, consume, owner) {
  var results = {}, active = true;
  function stops() { return sent.filter(function (payload) { return payload.name === stopName; }); }
  function render(shown) {
    var sections = {};
    sections[section] = { status: "completed",
      value: { active: active, palette: {}, face_types: [], boundary_conditions: [], weighting_factor: 1 } };
    consume({ session: "s", revision: 1, sections: sections, ui: { activeTab: "overview", viewResults: results } });
    owner.shown(shown);
  }
  return {
    sending: function () {},
    sent: sent, owner: owner, render: render, stops: function () { return stops().length; },
    tool: function (on) { active = on; },
    answer: function (payload, outcome) {
      results[payload.request_id] = { request_id: payload.request_id, session: "s", outcome: outcome };
    },
    refuseStop: function () {
      var last = stops().pop();
      results[last.request_id] = { request_id: last.request_id, session: "s",
        outcome: { status: "refused", code: "session.busy", message: "PH-Composer is busy." } };
    }
  };
}

[["Mark floor", markFloor], ["Classify", classify]].forEach(function (entry) {
  test(entry[0] + ": a view that is not shown stops its tool once, and again only after it was shown", function () {
    var tool = entry[1]();
    tool.render(true);
    assert.strictEqual(tool.stops(), 0);
    tool.owner.leave();
    tool.render(false);
    assert.strictEqual(tool.stops(), 1);
    tool.refuseStop();
    tool.render(false); tool.render(false); tool.render(false);
    assert.strictEqual(tool.stops(), 1, "a refusal is not answered with another stop");
    tool.render(true);
    tool.owner.leave();
    assert.strictEqual(tool.stops(), 2, "leaving again asks again");
  });

  test(entry[0] + ": each run that starts out of view is stopped", function () {
    var tool = entry[1]();
    tool.render(false); tool.render(false);
    assert.strictEqual(tool.stops(), 1);
    tool.tool(false); tool.render(false);
    tool.answer(tool.sent[tool.sent.length - 1], { status: "completed" });
    tool.render(false);
    tool.tool(true); tool.render(false); tool.render(false);
    assert.strictEqual(tool.stops(), 2);
    // The run ends and another starts before the last stop is answered.
    tool.tool(false); tool.render(false);
    tool.tool(true); tool.render(false); tool.render(false);
    assert.strictEqual(tool.stops(), 3);
  });

  test(entry[0] + ": a host that refuses at once is asked once", function () {
    var tool = entry[1]();
    tool.render(true);
    tool.sending = function () {
      if (tool.stops() > 5) return;
      tool.refuseStop();
      tool.render(false);
    };
    tool.owner.leave();
    assert.strictEqual(tool.stops(), 1);

    // A view that its section's withdrawal closes is left again by the render the answer starts.
    tool.sending = function () {};
    tool.render(true);
    tool.sending = function () {
      if (tool.stops() > 5) return;
      tool.refuseStop();
      tool.owner.leave();
    };
    tool.owner.leave();
    assert.strictEqual(tool.stops(), 2);
  });
});

test("Classify: Escape sends nothing while the stop of leaving is on its way", function () {
  var tool = classify();
  tool.render(true);
  tool.owner.leave();
  tool.render(false);
  tool.document.dispatchEvent({ type: "keydown", key: "Escape", preventDefault: function () {} });
  assert.strictEqual(tool.stops(), 1);
  tool.refuseStop();
  tool.render(false);
  tool.document.dispatchEvent({ type: "keydown", key: "Escape", preventDefault: function () {} });
  assert.strictEqual(tool.stops(), 2, "and can stop it once that is refused");
});

test("Mark floor: Escape sends one stop at a time, and another once the first is refused", function () {
  var tool = markFloor();
  tool.render(true);
  assert.strictEqual(tool.paint.stop(), true);
  assert.strictEqual(tool.paint.stop(), true, "the key is still used while the stop is on its way");
  assert.strictEqual(tool.stops(), 1);
  tool.refuseStop();
  tool.render(true);
  assert.deepStrictEqual(tool.refusals, ["PH-Composer is busy."]);
  assert.strictEqual(tool.paint.stop(), true);
  assert.strictEqual(tool.stops(), 2);
});

test("Mark floor: a start left before it landed is stopped once when it lands, refused or not", function () {
  var tool = markFloor();
  tool.tool(false);
  tool.render(true);
  tool.paint.start(1);
  tool.owner.leave();
  tool.render(false);
  assert.strictEqual(tool.stops(), 0, "nothing runs yet");
  tool.tool(true);
  tool.answer(tool.sent[0], { status: "completed" });
  tool.render(false);
  assert.strictEqual(tool.stops(), 1);
  tool.refuseStop();
  tool.render(false); tool.render(false);
  assert.strictEqual(tool.stops(), 1);
});

/* The shipped panel with its Zones views, driven by what the host sends. `zones(view)` opens the Zones tab on a view
   with both tools off; `mark` and `palette` set what the next publication says of each tool. */
var FACES = "ph_composer.zones.faces", MARK = "ph_composer.spaces.mark_tool";
function zones(view) {
  var sent = [], revision = 0, marks = [];
  var context = {
    document: dom.buildDocument(source.markup("index.html")), Intl: Intl, innerWidth: 1280, innerHeight: 800,
    setTimeout: function () { return 1; }, clearTimeout: function () {},
    sketchup: { ph_composer_message: function (message) { sent.push(JSON.parse(message)); } }
  };
  context.window = context;
  dom.attachEvents(context);
  var modules = source.start(context, ["features/spaces/view", "features/zones/faces_view", "features/zones/overview"]);
  var MarkPaint = modules["features/spaces/mark_paint"], consume = MarkPaint.prototype.consume;
  MarkPaint.prototype.consume = function (state) { marks[0] = this; consume.call(this, state); };
  var p = { panel: modules.panel, classify: modules["features/zones/classify"],
    mark: { active: false, weighting_factor: 1 }, palette: { active: false, palette: {} },
    markPaint: function () { return marks[0]; } };
  function asked(name) {
    return sent.filter(function (message) { return message.type === "view.invoke" && message.payload.name === name; });
  }
  p.stops = function (name) { return asked(name).length; };
  p.publish = function () {
    function done(value) { return { status: "completed", value: value }; }
    var sections = { "ph_composer.zones.overview": done({ zones: [], findings: [] }) };
    sections[FACES + ".faces"] = done({ faces: [] });
    sections[FACES + ".palette"] = done(Object.assign({ face_types: ["Wall"], boundary_conditions: [] }, p.palette));
    sections["ph_composer.spaces.spaces"] = done({ spaces: [], zones: [] });
    sections[MARK] = done(p.mark);
    p.panel.receive({ type: "panel.snapshot", payload: { product: "PH-Composer", version: "0.1.0-dev",
      build: { build: "development", commit: null }, session: "s", revision: revision += 1, file_name: "house.skp",
      edit_path: [], sections: JSON.parse(JSON.stringify(sections)),
      preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } } } });
  };
  p.answer = function (name, outcome) {
    p.panel.receive({ type: "view.result", payload: { request_id: asked(name).pop().payload.request_id, session: "s",
      outcome: outcome } });
  };
  p.publish();
  var intent = { view: view };
  p.panel.navigate("overview", intent);
  assert.strictEqual(intent.viewShown, true);
  return p;
}
var BUSY = { status: "refused", code: "session.busy", message: "PH-Composer is busy." };
var DONE = { status: "completed", value: {} };

/* Each tool on the page: the view that shows it, its commands, and how it is started and read as running. */
var TOOLS = [
  { name: "Mark floor", view: "ph_composer.spaces", start: MARK + ".start", stop: MARK + ".stop",
    begin: function (p) { p.markPaint().start(1); },
    running: function (p, on) { p.mark = { active: on, weighting_factor: 1 }; } },
  { name: "Classify", view: FACES, start: FACES + ".choose", stop: FACES + ".stop_classifying",
    begin: function (p) { p.classify.paint("face_type", "Wall", "Wall").run(null); },
    running: function (p, on) { p.palette = { active: on, palette: on ? { face_type: "Wall" } : {} }; } }
];
TOOLS.forEach(function (tool) {
  function run(p, on) { tool.running(p, on); p.publish(); }

  test(tool.name + ": leaving the Zones tab stops the tool once, refused or not", function () {
    var p = zones(tool.view);
    run(p, true);
    p.panel.showTab("windows");
    assert.strictEqual(p.stops(tool.stop), 1);
    p.answer(tool.stop, BUSY);
    p.publish(); p.publish(); p.publish();
    p.panel.showTab("climate");
    assert.strictEqual(p.stops(tool.stop), 1, "a refusal is not answered with another stop");
    p.panel.showTab("overview");
    p.panel.showTab("windows");
    assert.strictEqual(p.stops(tool.stop), 2, "leaving again asks again");
  });

  test(tool.name + ": a start on its way when the Zones tab is left is stopped once it lands", function () {
    var p = zones(tool.view);
    tool.begin(p);
    assert.strictEqual(p.stops(tool.start), 1);
    p.panel.showTab("windows");
    p.publish();
    assert.strictEqual(p.stops(tool.stop), 0, "nothing runs yet");
    run(p, true);
    p.answer(tool.start, DONE);
    p.publish();
    assert.strictEqual(p.stops(tool.stop), 1);
  });

  test(tool.name + ": a run started elsewhere while another tab is shown is left alone", function () {
    var p = zones(tool.view);
    run(p, true);
    p.panel.showTab("windows");
    run(p, false);
    p.answer(tool.stop, DONE);
    run(p, true); p.publish();
    p.panel.showTab("climate");
    assert.strictEqual(p.stops(tool.stop), 1);
  });
});

test("Classify: painting an Assembly goes on while the Assemblies tab shows it, and stops after it", function () {
  var p = zones(FACES);
  p.palette = { active: true, palette: { assembly_id: "asm_1" } };
  p.publish();
  p.panel.showTab("assemblies");
  p.publish();
  assert.strictEqual(p.stops(FACES + ".stop_classifying"), 0);
  p.panel.showTab("windows");
  assert.strictEqual(p.stops(FACES + ".stop_classifying"), 1);
});

test("Classify: painting started from the Assemblies tab stops when that tab is left", function () {
  var p = zones(FACES);
  p.panel.showTab("assemblies");
  p.palette = { active: true, palette: { assembly_id: "asm_1" } };
  p.publish();
  p.panel.showTab("windows");
  assert.strictEqual(p.stops(FACES + ".stop_classifying"), 1);
});

test("Classify: painting a Face Type stops on the Assemblies tab, which does not show it", function () {
  var p = zones(FACES);
  p.palette = { active: true, palette: { face_type: "Wall" } };
  p.publish();
  p.panel.showTab("assemblies");
  assert.strictEqual(p.stops(FACES + ".stop_classifying"), 1);
});
