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
