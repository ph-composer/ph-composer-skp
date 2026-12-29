"use strict";

/* The CAD Underlays dialog (features/underlays/underlays.dialog.js and the place step, rows and point tool modules
   it uses), driven with the panel's real kit: the list, Import drawing…, each Place step, typed and matched
   placements, the scale words, SI and feet and inches, Cancel import, Escape unwinding the tool, then the step,
   then the dialog, a Model change, points from an earlier run, the row actions, Mark selected Group, and a dispose
   while a write is pending. Synthetic underlays only. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

var SESSION = "session-a";
var PREFIX = "ph_composer.underlays.";
var TOOL = PREFIX + "point_tool";
var opened = [];
test.afterEach(function () { opened.splice(0).forEach(function (api) { api.dialog.dispose(); }); });

var ROWS = [
  { id: "und_Plan00000001", entity_path: [9001], readable: true, name: "First floor", kind: "plan",
    file_name: "first-floor.dxf", placed: true,
    fit: { drawing_m: [[0, 0], [9.144, 0]], model_m: [[0, 0, 3.2], [9.144, 0, 3.2]], scale: 1 },
    placement: { height_m: 3.2, line_m: null, normal: null }, tag_name: "First floor", shown: true, locked: true },
  { id: "und_South0000001", entity_path: [9002], readable: true, name: "South elevation", kind: "upright",
    file_name: "south.dwg", placed: true,
    fit: { drawing_m: [[0, 0], [0.762, 0]], model_m: [[0, 0, 0], [9.144, 0, 0]], scale: 12 },
    placement: { height_m: 0, line_m: [[0, 0], [9.144, 0]], normal: [0, -1, 0] }, tag_name: "South elevation",
    shown: false, locked: true },
  { id: "und_Section00001", entity_path: [9003], readable: true, name: "Section A", kind: "plan",
    file_name: "section-a.dxf", placed: false, fit: null, placement: null, tag_name: "Section A", shown: true,
    locked: true },
  { id: null, entity_path: [9004], readable: false, name: "Old site plan", kind: null, file_name: null,
    placed: false, fit: null, placement: null, tag_name: null, shown: true, locked: true }];
var NEW = { id: "und_Second000001", name: "second-floor", file_name: "second-floor.dxf" };

function plain(value) { return JSON.parse(JSON.stringify(value)); }

// A node's text and all its children's: the stub keeps each node's own.
function text(node) {
  return (node.textContent || "") + Array.prototype.map.call(node.children || [], text).join("");
}

function fitValue(extra) {
  return Object.assign({ kind: "plan", drawing_m: [[0, 0], [9.144, 0]], model_m: [[0, 0, 3.2], [9.144, 0, 3.2]],
    swapped: false, scale: 1, measured_scale: 1, exact: true, slip: null, turn_deg: 0, normal: [0, 0, 1], rise: 0,
    point_2_off_m: 0, matrix: [], warnings: [] }, extra || {});
}

function harness(unitSystem) {
  var context = { document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl, innerWidth: 1280,
    innerHeight: 800, setTimeout: function () { return 0; }, clearTimeout: function () {} };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["features/underlays/underlays.dialog", "unit_preferences"]);
  modules.unit_preferences.replace({ unit_system: unitSystem || "SI", number_format: { decimal: ".",
    locale: "en-US" } });
  var sent = [], results = {}, viewResults = {}, setupResults = {}, notices = [], revision = 4, actionResult = null;
  var tool = { active: false, run: 0, purpose: null, id: null, points_m: [] };
  var Dialog = modules["features/underlays/underlays.dialog"];
  var dialog = new Dialog(SESSION, function (type, payload) { sent.push({ type: type, payload: payload }); },
    function (message, tone) { notices.push([message, tone]); });
  function state() {
    return { revision: revision, sections: { [TOOL]: { status: "completed", value: plain(tool) } },
      ui: { queryResults: Object.assign({}, results), actionResult: actionResult,
        viewResults: Object.assign({}, viewResults), setupResults: Object.assign({}, setupResults) } };
  }
  function done(value) { return { status: "completed", value: value, revision: revision }; }
  var api = {
    dialog: dialog, sent: sent, notices: notices, words: modules["features/underlays/words.pure"],
    consume: function () { dialog.consume(state()); },
    asked: function (name) {
      return sent.filter(function (entry) { return entry.payload.name === PREFIX + name; })
        .map(function (entry) { return entry.payload; });
    },
    last: function (name) { var asked = api.asked(name); return asked[asked.length - 1]; },
    open: function (rows) {
      dialog.consume(state()); dialog.open();
      api.answer("list", { underlays: plain(rows || ROWS) });
      return api;
    },
    answer: function (name, value, refusal) {
      var asked = api.last(name);
      results[asked.request_id] = { request_id: asked.request_id, session: SESSION, outcome: refusal || done(value) };
      api.consume();
    },
    act: function (name, outcome) {
      var asked = api.last(name);
      actionResult = { request_id: asked.request_id, session: SESSION, outcome: outcome };
      if (outcome.status === "completed") revision += 1;
      api.consume();
    },
    view: function (name, outcome) {
      var asked = api.last(name);
      viewResults[asked.request_id] = { request_id: asked.request_id, session: SESSION, outcome: outcome };
      api.consume();
    },
    chosen: function (outcome) {
      var asked = api.last("files.choose");
      setupResults[asked.request_id] = { request_id: asked.request_id, session: SESSION, outcome: outcome };
      api.consume();
    },
    /* The tool starts as SketchUp answers it, takes `points` one click at a time, and ends itself at the second. */
    pick: function (points) {
      var asked = api.last("point_tool.start");
      tool = { active: true, run: tool.run + 1, purpose: asked.params.purpose, id: asked.params.id || null,
        points_m: [] };
      api.view("point_tool.start", done(plain(tool)));
      (points || []).forEach(function (point) {
        tool.points_m.push(point);
        if (tool.points_m.length === 2) tool.active = false;
        api.consume();
      });
    },
    setTool: function (value) { tool = value; api.consume(); },
    move: function () { revision += 1; api.consume(); },
    root: function () { return context.document.querySelector(".phc-underlays-dialog"); },
    doc: function () { return context.document; },
    button: function (name) {
      return Array.prototype.filter.call(api.root().querySelectorAll("button"), function (node) {
        return (node.getAttribute("aria-label") || node.textContent) === name;
      })[0] || null;
    },
    click: function (name) {
      var button = api.button(name);
      assert.ok(button, "a button named " + name);
      button.listeners.click({});
    },
    input: function (label) {
      return Array.prototype.filter.call(api.root().querySelectorAll("input"), function (node) {
        return node.getAttribute("aria-label") === label;
      })[0];
    },
    type: function (label, value) {
      var input = api.input(label);
      input.value = value; input.listeners.input({});
    },
    title: function () { return api.root().querySelector("h2").textContent; },
    status: function () { return api.root().querySelector(".phc-form-status").textContent; },
    escape: function () { api.root().listeners.cancel({ preventDefault: function () {} }); },
    fitLines: function () {
      return Array.prototype.map.call(api.root().querySelector(".phc-underlays-fit").children, text);
    },
    /* Opens the Place step on the drawing just imported. */
    imported: function (rows) {
      api.open(rows);
      api.click("Import drawing…");
      api.chosen(done({ file_id: "ulf_Preview00001", file_name: NEW.file_name, size_bytes: 10, sha256: "0" }));
      api.act("import", done(plain(NEW)));
      return api;
    }
  };
  opened.push(api);
  return api;
}

test("the list shows each underlay's kind, height, facing and scale, or Not placed; an unreadable row offers nothing",
  function () {
    var d = harness().open();
    var rows = Array.prototype.map.call(d.root().querySelectorAll(".phc-underlays-row"), text);
    assert.match(rows[0], /^First floorPlan3\.2 m1 to 1/);
    assert.match(rows[1], /South elevationElevation or section0 mfaces southScale 12Hidden/);
    assert.match(rows[2], /^Section ANot placed$/);
    assert.match(rows[3], /Old site planIts mark cannot be read/);
    var last = d.root().querySelectorAll(".phc-underlays-row")[3];
    assert.strictEqual(last.querySelectorAll("button").length, 0);
    assert.ok(d.button("Place First floor again") && d.button("Place Section A"));
    assert.ok(d.button("Show South elevation") && d.button("Hide First floor"), "the label says what a click does");
  });

test("with no underlay the list names the next step, and Done closes", function () {
  var d = harness().open([]);
  assert.match(text(d.root()), /No CAD drawing is in this Model yet/);
  d.click("Done");
  assert.strictEqual(d.root(), null);
});

test("Import drawing… chooses, imports while SketchUp reads, and opens the Place step; a dismissed picker is quiet",
  function () {
    var d = harness().open();
    d.click("Import drawing…");
    assert.match(text(d.root()), /Choose the drawing in the window that opened/);
    d.chosen({ status: "cancelled", code: "request.cancelled", message: "Cancelled. Nothing changed." });
    assert.strictEqual(d.asked("import").length, 0);
    assert.strictEqual(d.status(), "");

    d.click("Import drawing…");
    d.chosen({ status: "completed", value: { file_id: "ulf_Preview00001" }, revision: 4 });
    assert.deepStrictEqual(plain(d.last("import").params), { file_id: "ulf_Preview00001" });
    assert.strictEqual(d.last("import").expected_revision, 4);
    assert.match(text(d.root()), /SketchUp is reading the drawing\./);
    assert.strictEqual(d.button("Import drawing…").disabled, true);
    d.act("import", { status: "completed", value: plain(NEW), revision: 5 });
    assert.strictEqual(d.title(), "Place second-floor");
    assert.strictEqual(d.button("Plan").getAttribute("aria-pressed"), "true");
    assert.ok(d.button("Cancel import"));
  });

test("an import that fails names its cause", function () {
  var d = harness().open();
  d.click("Import drawing…");
  d.chosen({ status: "completed", value: { file_id: "ulf_Preview00001" } });
  d.act("import", { status: "failed", code: "operation.failed", message: "Failed.",
    detail: { cause: "underlay.empty" } });
  assert.strictEqual(d.status(), "The drawing holds no lines once its faces, text and layers are removed.");
  assert.strictEqual(d.title(), "CAD underlays");
});

test("a typed plan asks fit with point 1, the distance and no angle as drawn; Place sends the same", function () {
  var d = harness().imported([]);
  assert.strictEqual(d.button("Type it").getAttribute("aria-pressed"), "true", "the first drawing is typed");
  assert.strictEqual(d.button("Place").disabled, true);
  assert.ok(d.button("Why Place is unavailable"));
  d.click("Pick on the drawing");
  assert.deepStrictEqual(plain(d.last("point_tool.start").params), { purpose: "drawing", id: NEW.id });
  d.pick([[0, 0], [9.144, 0]]);
  d.type("X of point 1", "1"); d.type("Y of point 1", "2"); d.type("Height", "3.2");
  d.type("Distance from 1 to 2", "9.144");
  var asked = d.last("fit").params;
  assert.deepStrictEqual(plain(asked), { kind: "plan", drawing_m: [[0, 0], [9.144, 0]],
    typed: { point_1_m: [1, 2, 3.2], distance_m: 9.144 } });
  assert.deepStrictEqual(d.fitLines(), ["Checking the fit…"]);
  d.answer("fit", fitValue());
  assert.deepStrictEqual(d.fitLines(), ["Scale1 to 1"]);
  assert.strictEqual(d.button("Place").disabled, false);
  d.click("Place");
  assert.deepStrictEqual(plain(d.last("place").params), Object.assign({ id: NEW.id }, plain(asked)));
  d.act("place", { status: "completed", value: { id: NEW.id }, revision: 6 });
  assert.deepStrictEqual(d.notices.pop(), ["Placed second-floor.", "success"]);
  assert.strictEqual(d.title(), "CAD underlays");
});

test("an angle typed for a plan, and always for an elevation, goes with the typed points", function () {
  var d = harness().imported([]);
  d.click("Pick on the drawing");
  d.pick([[0, 0], [9.144, 0]]);
  d.type("X of point 1", "0"); d.type("Y of point 1", "0"); d.type("Height", "0");
  d.type("Distance from 1 to 2", "9.144");
  d.click("Angle");
  assert.strictEqual(d.last("fit").params.typed.distance_m, 9.144);
  assert.strictEqual(d.button("Place").disabled, true, "an angle chosen and not typed waits");
  d.type("Angle from the red axis", "90");
  assert.strictEqual(d.last("fit").params.typed.angle_deg, 90);
  d.click("As drawn");
  assert.strictEqual("angle_deg" in d.last("fit").params.typed, false);
  d.click("Elevation or section");
  assert.strictEqual(d.last("fit").params.typed.angle_deg, 90, "an elevation always sends its angle");
  assert.strictEqual(d.root().querySelector(".phc-underlays-direction").hidden, true);
});

test("matched in the Model, a plan takes the typed height and an elevation its points' own", function () {
  var d = harness().imported();
  assert.strictEqual(d.button("Match in the Model").getAttribute("aria-pressed"), "true",
    "once a plan is placed the rest are matched");
  assert.strictEqual(d.input("Height").value, "3.2", "the height last used fills the field");
  d.click("Pick on the drawing");
  d.pick([[1, 1], [10.144, 1]]);
  d.click("Pick in the Model");
  assert.deepStrictEqual(plain(d.last("point_tool.start").params), { purpose: "model" });
  d.pick([[0, 0, 3.2], [9.144, 0, 3.2]]);
  d.type("Height", "6.4");
  assert.deepStrictEqual(plain(d.last("fit").params.model_m), [[0, 0, 6.4], [9.144, 0, 6.4]]);
  d.click("Elevation or section");
  assert.deepStrictEqual(plain(d.last("fit").params.model_m), [[0, 0, 3.2], [9.144, 0, 3.2]]);
  assert.strictEqual(d.root().querySelector(".phc-underlays-height").hidden, true);
  assert.strictEqual(d.last("fit").params.kind, "upright");
});

test("each scale is said in words, and the amber checks under it", function () {
  var words = harness().words;
  var length = function (metres) { return metres * 1000 + " mm"; };
  assert.deepStrictEqual(plain(words.scale(fitValue())), { text: "1 to 1", tone: "ok" });
  assert.deepStrictEqual(plain(words.scale(fitValue({ scale: 12, measured_scale: 12.004,
    slip: { drawn: "ft", read: "in", factor: 12 } }))), { text: "Drawn in feet, read as inches. Scale 12.",
    tone: "ok" });
  assert.strictEqual(words.scale(fitValue({ slip: { drawn: "mm", read: "in", factor: 1 / 25.4 } })).text,
    "Drawn in millimetres, read as inches. Scale 1/25.4.");
  assert.strictEqual(words.scale(fitValue({ slip: { drawn: "m", read: "ft", factor: 3.2808399 } })).text,
    "Drawn in metres, read as feet. Scale 3.281.");
  assert.deepStrictEqual(plain(words.scale(fitValue({ exact: false, measured_scale: 1.01312 }))),
    { text: "This drawing is scaled by 1.013. Check the two points.", tone: "warning" });
  assert.deepStrictEqual(plain(words.warnings(fitValue({ rise: 0.012, point_2_off_m: 0.003,
    warnings: ["scaled", "not_level", "point_2_off"] }), length)),
  ["The two drawing points are not level: they rise 1.2% of the distance between them.",
    "Point 2 lands 3 mm from its target."]);
  assert.strictEqual(words.storedScale(1.0000000001), "1 to 1");
  assert.strictEqual(words.storedScale(0.0833333), "Scale 1/12");
});

test("in feet and inches a typed distance is sent in metres and the picked points read in feet", function () {
  var d = harness("IP").imported([]);
  d.click("Pick on the drawing");
  d.pick([[0, 0], [9.144, 0]]);
  assert.match(text(d.root().querySelector(".phc-underlays-points")), /30 ft, 0 ft/);
  d.type("X of point 1", "0"); d.type("Y of point 1", "0"); d.type("Height", "10'6\"");
  d.type("Distance from 1 to 2", "30'");
  var typed = d.last("fit").params.typed;
  assert.ok(Math.abs(typed.distance_m - 9.144) < 1e-9);
  assert.ok(Math.abs(typed.point_1_m[2] - 3.2004) < 1e-9);
  d.type("Distance from 1 to 2", "thirty feet");
  assert.strictEqual(d.button("Place").disabled, true);
  assert.ok(d.button("Why Place is unavailable"));
});

test("Cancel import removes the drawing just imported; a refused remove leaves it listed as Not placed",
  function () {
    var d = harness().imported();
    d.click("Cancel import");
    assert.deepStrictEqual(plain(d.last("remove").params), { id: NEW.id });
    d.act("remove", { status: "completed", value: { id: NEW.id }, revision: 6 });
    assert.deepStrictEqual(d.notices.pop(), ["Removed second-floor.", "success"]);
    assert.strictEqual(d.title(), "CAD underlays");

    var kept = harness().imported();
    kept.click("Cancel import");
    kept.act("remove", { status: "refused", code: "underlay.group_open",
      message: "A Group is open for editing. Close the open Group first." });
    assert.strictEqual(kept.status(), "A Group is open for editing. Close the open Group first. It stays, Not placed.");
  });

/* Picks one view of the sheet and answers how many lines its box holds. */
function pickView(d, box, total) {
  d.click(d.button("Pick a view") ? "Pick a view" : "Pick another view");
  d.pick(box);
  d.answer("edges.list", { id: NEW.id, edges_m: [], total: total, next_cursor: null });
}

test("a sheet of several views is split by two corners and a name for each, in one write", function () {
  var d = harness().imported();
  d.click("Split into views…");
  assert.strictEqual(d.title(), "Split second-floor");
  assert.strictEqual(d.button("Split").disabled, true);
  pickView(d, [[0, 0], [9, 6]], 212);
  assert.deepEqual(plain(d.last("point_tool.start").params), { purpose: "corners", id: NEW.id });
  assert.deepEqual(plain(d.last("edges.list").params), { id: NEW.id, box_m: [[0, 0], [9, 6]], limit: 1 });
  pickView(d, [[21, 6], [12, 0]], 1);
  d.type("Name of view 1", " South elevation ");
  var rows = Array.prototype.map.call(d.root().querySelectorAll(".phc-underlays-view-lines"), text);
  assert.deepEqual(rows, ["212 lines", "1 line"]);
  d.click("Split into 2 views");
  var sent = d.last("split");
  assert.deepEqual(plain(sent.params), { id: NEW.id, views: [
    { name: "South elevation", box_m: [[0, 0], [9, 6]] }, { name: "View 2", box_m: [[21, 6], [12, 0]] }] });
  assert.strictEqual(sent.expected_revision, 5, "the revision the import left");
  d.act("split", { status: "completed", value: { views: [{ id: "a" }, { id: "b" }], edges_left: 4 } });
  assert.strictEqual(d.title(), "CAD underlays");
  assert.deepEqual(d.notices.pop(),
    ["Split second-floor into 2 views. Not in any view: 4 lines.", "success"]);
  assert.strictEqual(d.asked("remove").length, 0);
});

test("a view with no line or no name holds Split and says why, until it is removed or named", function () {
  var d = harness().imported();
  d.click("Split into views…");
  pickView(d, [[0, 0], [9, 6]], 212);
  pickView(d, [[50, 50], [60, 60]], 0);
  assert.match(text(d.root()), /No line ends inside/);
  assert.strictEqual(d.button("Split into 2 views").disabled, true);
  d.click("Remove View 2");
  assert.strictEqual(d.button("Split into 1 view").disabled, false);
  d.type("Name of view 1", "  ");
  assert.strictEqual(d.button("Split into 1 view").disabled, true);
  d.click("Pick another view");
  assert.ok(d.button("Stop picking"));
  assert.strictEqual(d.button("Split into 1 view").disabled, true, "nor while a view is being picked");
});

test("Escape in the Split step stops a pick, then goes back to the Place step, whose Cancel import still removes",
  function () {
    var d = harness().imported();
    d.click("Split into views…");
    d.click("Pick a view");
    d.pick([]);
    d.escape();
    assert.strictEqual(d.last("point_tool.stop").params.run, 1);
    d.view("point_tool.stop", { status: "completed", value: {} });
    d.escape();
    assert.strictEqual(d.title(), "Place second-floor");
    assert.ok(d.button("Cancel import"));
    assert.strictEqual(d.asked("split").length, 0);
    d.click("Split into views…");
    d.click("Cancel");
    assert.strictEqual(d.title(), "Place second-floor");
  });

test("a Split refused as stale keeps the views and their counts, and sends the newer revision next",
  function () {
    var d = harness().imported();
    d.click("Split into views…");
    pickView(d, [[0, 0], [9, 6]], 212);
    d.click("Split into 1 view");
    d.move();
    var row = Object.assign(plain(ROWS[2]), NEW, { drawing_state: "moved" });
    d.answer("list", { underlays: [row] });
    d.act("split", { status: "refused", code: "revision.stale", message: "The Model changed since it was read." });
    assert.match(d.status(), /The Model changed/);
    assert.strictEqual(d.asked("edges.list").length, 1, "a count reads the whole sheet, and split checks it anyway");
    d.click("Split into 1 view");
    assert.strictEqual(d.last("split").expected_revision, 6);
    d.act("split", { status: "refused", code: "underlay.holds_other", message: "It holds more than lines." });
    d.move();
    d.answer("list", { underlays: [] });
    assert.strictEqual(d.title(), "CAD underlays");
    assert.match(d.status(), /no longer in the Model/);
  });

test("a sheet placed by another caller holds Split, before it is sent and after it is refused", function () {
  var placed = Object.assign(plain(ROWS[0]), NEW);
  [false, true].forEach(function (sent) {
    var d = harness().imported();
    d.click("Split into views…");
    pickView(d, [[0, 0], [9, 6]], 212);
    if (sent) d.click("Split into 1 view");
    d.move();
    d.answer("list", { underlays: [placed] });
    if (sent) d.act("split", { status: "refused", code: "revision.stale", message: "The Model changed." });
    assert.strictEqual(d.button("Split into 1 view").disabled, true);
    assert.match(text(d.root()), /placed meanwhile/);
    d.click("Cancel");
    assert.strictEqual(d.title(), "Place second-floor");
    assert.strictEqual(d.button("Cancel import"), null, "its Cancel no longer removes the drawing");
  });
});

test("a count the host refuses holds Split until the view is removed", function () {
  var d = harness().imported();
  d.click("Split into views…");
  d.click("Pick a view");
  d.pick([[0, 0], [9, 6]]);
  d.answer("edges.list", null, { status: "refused", message: "The lines could not be read." });
  assert.match(text(d.root()), /The lines could not be read/);
  assert.strictEqual(d.button("Split into 1 view").disabled, true);
  d.click("Remove View 1");
  assert.ok(d.button("Pick a view"));
});

test("a second Escape waits for the first one's stop, so a refused stop leaves Stop picking in reach", function () {
  var d = harness().imported();
  d.click("Split into views…");
  d.click("Pick a view");
  d.pick([]);
  d.escape(); d.escape();
  assert.strictEqual(d.title(), "Split second-floor");
  d.view("point_tool.stop", { status: "failed", message: "The point tool did not stop." });
  assert.ok(d.button("Stop picking"));
});

test("the reason Split waits is kept while it is unchanged, so an open explanation stays open", function () {
  var d = harness().imported();
  d.click("Split into views…");
  var reason = d.button("Why Split is unavailable");
  d.consume();
  assert.ok(d.button("Why Split is unavailable") === reason);
});

test("only a drawing not yet placed offers the Split step, and a dispose ends its pick", function () {
  var d = harness().open();
  d.click("Place First floor again");
  assert.strictEqual(d.root().querySelector(".phc-underlays-sheet").hidden, true);
  d.click("Cancel");
  d.click("Place Section A");
  assert.strictEqual(d.root().querySelector(".phc-underlays-sheet").hidden, false);
  d.click("Split into views…");
  d.click("Pick a view");
  d.pick([[0, 0]]);
  d.dialog.dispose();
  assert.strictEqual(d.last("point_tool.stop").params.run, 1);
});

test("Cancel on Place again leaves the drawing where it is and starts from its stored points", function () {
  var d = harness().open();
  d.click("Place First floor again");
  assert.strictEqual(d.title(), "Place First floor");
  assert.ok(d.button("Cancel") && !d.button("Cancel import"));
  assert.deepStrictEqual(plain(d.last("fit").params), { kind: "plan", drawing_m: [[0, 0], [9.144, 0]],
    model_m: [[0, 0, 3.2], [9.144, 0, 3.2]] });
  d.click("Cancel");
  assert.strictEqual(d.asked("remove").length, 0);
  assert.strictEqual(d.title(), "CAD underlays");
});

test("Escape stops a running pick, then leaves the step without removing the drawing, then closes the dialog",
  function () {
    var d = harness().imported();
    d.click("Pick on the drawing");
    d.pick([[0, 0]]);
    assert.strictEqual(d.button("Stop picking").getAttribute("aria-pressed"), "true");
    d.escape();
    assert.strictEqual(d.asked("point_tool.stop").length, 1);
    d.view("point_tool.stop", { status: "completed", value: {} });
    d.setTool({ active: false, run: 1, purpose: "drawing", id: NEW.id, points_m: [[0, 0]] });
    assert.strictEqual(d.title(), "Place second-floor");
    d.escape();
    assert.strictEqual(d.title(), "CAD underlays");
    assert.strictEqual(d.asked("remove").length, 0, "Escape never removes the drawing");
    d.escape();
    assert.strictEqual(d.root(), null);
  });

test("points from an earlier run are never taken for a new one", function () {
  var d = harness().imported();
  d.setTool({ active: false, run: 7, purpose: "drawing", id: NEW.id, points_m: [[5, 5], [6, 6]] });
  assert.strictEqual(d.asked("fit").length, 0);
  assert.match(text(d.root().querySelector(".phc-underlays-points")), /Not picked/);
});

test("a Model change reads the list again, and a drawing gone from it closes its step", function () {
  var d = harness().imported();
  var reads = d.asked("list").length;
  d.move();
  assert.strictEqual(d.asked("list").length, reads + 1);
  d.answer("list", { underlays: plain(ROWS) });
  assert.strictEqual(d.title(), "CAD underlays");
  assert.strictEqual(d.status(), "That drawing is no longer in the Model.");
});

test("rows show and hide, locate, rename in place and remove, each through its own command", function () {
  var d = harness().open();
  d.click("Show South elevation");
  assert.deepStrictEqual(plain(d.last("set_visible").params), { id: "und_South0000001", visible: true });
  var reads = d.asked("list").length;
  d.view("set_visible", { status: "completed", value: { id: "und_South0000001", shown: true } });
  assert.strictEqual(d.asked("list").length, reads + 1, "a tag change moves no revision, so the list is read");
  d.click("Locate First floor");
  assert.deepStrictEqual(plain(d.last("locate").params), { id: "und_Plan00000001" });
  d.view("locate", { status: "completed", value: {} });
  d.click("Rename First floor");
  d.input("Underlay name").value = "Ground floor";
  d.consume();
  var input = d.input("Underlay name");
  assert.strictEqual(input.value, "Ground floor", "a snapshot keeps the typed name");
  input.listeners.keydown({ key: "Enter", preventDefault: function () {}, stopPropagation: function () {} });
  assert.deepStrictEqual(plain(d.last("rename").params), { id: "und_Plan00000001", name: "Ground floor" });
  d.act("rename", { status: "completed", value: { id: "und_Plan00000001", name: "Ground floor" } });
  d.click("Remove Section A");
  assert.strictEqual(d.asked("remove").length, 0, "Remove asks first");
  var ask = d.doc().querySelector(".phc-confirm-dialog");
  assert.strictEqual(ask.querySelector("h2").textContent, "Remove Section A?");
  Array.prototype.filter.call(ask.querySelectorAll("button"), function (node) {
    return node.textContent === "Remove";
  })[0].listeners.click({});
  assert.deepStrictEqual(plain(d.last("remove").params), { id: "und_Section00001" });
  d.act("remove", { status: "completed", value: { id: "und_Section00001" } });
  assert.deepStrictEqual(d.notices.pop(), ["Removed Section A.", "success"]);
});

test("Mark selected Group marks the one markable root Group selected, or says why not", function () {
  var d = harness().open();
  d.click("Mark selected Group");
  d.answer("selection", { groups: [], group_total: 0 });
  assert.match(d.status(), /^Select a Group of lines at the Model root/);
  d.click("Mark selected Group");
  d.answer("selection", { groups: [{ entity_path: [9100], name: "Plan", marked: false, markable: false,
    code: "underlay.holds_other", message: "The Group holds more than Edges." }], group_total: 1 });
  assert.strictEqual(d.status(), "The Group holds more than Edges.");
  d.click("Mark selected Group");
  d.answer("selection", { groups: [{ entity_path: [9100], name: "Plan", marked: false, markable: true,
    code: null, message: null }], group_total: 1 });
  assert.deepStrictEqual(plain(d.last("mark").params), { entity_path: [9100] });
  d.act("mark", { status: "completed", value: { id: "und_Marked000001", name: "Plan" } });
  assert.deepStrictEqual(d.notices.pop(), ["Marked Plan as an underlay.", "success"]);
});

test("a dispose while Place is pending forgets it, removes nothing and ignores its late answer", function () {
  var d = harness().open();
  d.click("Place Section A");
  d.click("Pick on the drawing");
  d.pick([[0, 0], [9.144, 0]]);
  d.click("Pick in the Model");
  d.pick([[0, 0, 0], [9.144, 0, 0]]);
  d.answer("fit", fitValue());
  d.click("Place");
  assert.strictEqual(d.asked("place").length, 1);
  d.dialog.dispose();
  assert.strictEqual(d.root(), null);
  d.act("place", { status: "completed", value: { id: "und_Section00001" } });
  assert.strictEqual(d.asked("remove").length, 0);
  assert.deepStrictEqual(d.notices, []);
});

test("Escape while the tool is still starting stops it as soon as it has the viewport", function () {
  var d = harness().imported();
  d.click("Pick on the drawing");
  d.escape();
  assert.strictEqual(d.asked("point_tool.stop").length, 0, "nothing to stop until the start is answered");
  assert.ok(d.button("Pick on the drawing"), "the button no longer reads as picking");
  d.pick([]);
  assert.strictEqual(d.asked("point_tool.stop").length, 1);
  assert.deepStrictEqual(plain(d.last("point_tool.stop").params), { run: 1 }, "it stops only its own run");
  assert.strictEqual(d.title(), "Place second-floor", "the first Escape took only the pick");
});

/* ------------------------------------------------------------------ CU-03 review: stale writes and picks */

var PLACED_NEW = Object.assign({}, NEW, { entity_path: [9005], readable: true, kind: "plan", placed: true,
  fit: { drawing_m: [[0, 0], [1, 0]], model_m: [[2, 2, 6.4], [3, 2, 6.4]], scale: 1 },
  placement: { height_m: 6.4, line_m: null, normal: null, point_2_off_m: null }, tag_name: "second-floor",
  shown: true, locked: true });

test("Cancel import names the revision the step read, so a change made meanwhile refuses it as stale", function () {
  var d = harness().imported();
  d.move();
  d.click("Cancel import");
  assert.strictEqual(d.last("remove").expected_revision, 5, "the import's revision, not the newer one");
});

test("a drawing just imported and placed by another caller is no longer removed by Cancel", function () {
  var d = harness().imported();
  d.move();
  d.answer("list", { underlays: plain(ROWS.concat([PLACED_NEW])) });
  assert.strictEqual(d.button("Cancel import"), null);
  assert.match(d.status(), /^second-floor was placed by another change\./);
  assert.deepStrictEqual(plain(d.last("fit").params.model_m), PLACED_NEW.fit.model_m, "it starts from where it stands");
  d.click("Cancel");
  assert.strictEqual(d.asked("remove").length, 0);
  assert.strictEqual(d.title(), "CAD underlays");
});

test("Place again writes against the revision its points were read at, and starts again from a newer placement",
  function () {
    var d = harness().open();
    d.click("Place First floor again");
    d.answer("fit", fitValue());
    d.move();
    d.click("Place");
    assert.strictEqual(d.last("place").expected_revision, 4, "the list's revision: a newer one would overwrite");

    var again = harness().open();
    again.click("Place First floor again");
    again.move();
    var moved = plain(ROWS);
    moved[0].fit = { drawing_m: [[0, 0], [9.144, 0]], model_m: [[1, 1, 3.2], [10.144, 1, 3.2]], scale: 1 };
    again.answer("list", { underlays: moved });
    assert.deepStrictEqual(plain(again.last("fit").params.model_m), moved[0].fit.model_m);
    again.answer("fit", fitValue());
    again.click("Place");
    assert.strictEqual(again.last("place").expected_revision, 5);
  });

test("Mark selected Group marks against the revision the selection was read at", function () {
  var d = harness().open();
  d.click("Mark selected Group");
  d.move();
  d.answer("selection", { groups: [{ entity_path: [9100], name: "Plan", marked: false, markable: true,
    code: null, message: null }], group_total: 1 });
  assert.strictEqual(d.last("mark").expected_revision, 4);
});

test("a replacement pick holds Place until it ends; stopped, the earlier points are asked about again", function () {
  var d = harness().open();
  d.click("Place First floor again");
  d.answer("fit", fitValue());
  assert.strictEqual(d.button("Place").disabled, false);
  var fits = d.asked("fit").length;
  d.click("Pick on the drawing");
  assert.strictEqual(d.button("Place").disabled, true, "the old fit goes as the pick starts");
  d.pick([[1, 1]]);
  assert.strictEqual(d.button("Place").disabled, true, "one new point does not bring back the old pair");
  d.click("Place");
  assert.strictEqual(d.asked("place").length, 0);
  assert.strictEqual(d.asked("fit").length, fits, "no fit is asked while picking");
  assert.deepStrictEqual(d.fitLines(), [], "no fit is said to be checked while picking");
  d.escape();
  assert.deepStrictEqual(plain(d.last("fit").params.drawing_m), [[0, 0], [9.144, 0]]);
  d.answer("fit", fitValue());
  d.view("point_tool.stop", { status: "completed", value: {} });
  d.setTool({ active: false, run: 1, purpose: "drawing", id: ROWS[0].id, points_m: [[1, 1]] });
  assert.strictEqual(d.button("Place").disabled, false);
});

test("a stop names its run, a refused stop gives the Stop control back, and a dispose stops the run it owns",
  function () {
    var d = harness().imported();
    d.click("Pick on the drawing");
    d.pick([[0, 0]]);
    d.escape();
    assert.deepStrictEqual(plain(d.last("point_tool.stop").params), { run: 1 });
    assert.ok(d.button("Pick on the drawing"));
    d.view("point_tool.stop", { status: "refused", code: "operation.failed", message: "SketchUp kept the tool." });
    assert.strictEqual(d.button("Stop picking").getAttribute("aria-pressed"), "true");
    assert.match(text(d.root()), /SketchUp kept the tool\./);
    assert.strictEqual(d.button("Place").disabled, true);

    var stops = d.asked("point_tool.stop").length;
    d.dialog.dispose();
    assert.strictEqual(d.asked("point_tool.stop").length, stops + 1);
    assert.deepStrictEqual(plain(d.last("point_tool.stop").params), { run: 1 });
  });

test("a miss of millimetres reads in millimetres or inches, in the fit and in the placed row", function () {
  var d = harness().open();
  d.click("Place First floor again");
  d.answer("fit", fitValue({ point_2_off_m: 0.002, warnings: ["point_2_off"] }));
  assert.deepStrictEqual(d.fitLines(), ["Scale1 to 1", "Point 2 lands 2 mm from its target."]);

  var rows = plain(ROWS);
  rows[0].placement.point_2_off_m = 0.002;
  var listed = harness().open(rows);
  assert.match(text(listed.root().querySelectorAll(".phc-underlays-row")[0]), /1 to 1Point 2 off by 2 mm/);
  var inches = harness("IP").open(rows);
  assert.match(text(inches.root().querySelectorAll(".phc-underlays-row")[0]), /Point 2 off by 0\.08 in/);
});

test("a value typed in a field the placement hides does not hold Place back", function () {
  var d = harness().imported([]);
  d.click("Pick on the drawing");
  d.pick([[0, 0], [9.144, 0]]);
  d.type("X of point 1", "abc");
  d.click("Match in the Model");
  d.click("Pick in the Model");
  d.pick([[0, 0, 3.2], [9.144, 0, 3.2]]);
  d.type("Height", "3.2");
  d.answer("fit", fitValue());
  assert.strictEqual(d.button("Place").disabled, false);
  d.click("Type it");
  assert.strictEqual(d.button("Place").disabled, true, "back in Type it, the bad X counts again");
});

test("a list read while Place is on its way is taken when Place is refused as stale, so the retry is current",
  function () {
    var d = harness().open();
    d.click("Place First floor again");
    d.answer("fit", fitValue());
    d.click("Place");
    d.move();
    var moved = plain(ROWS);
    moved[0].fit = { drawing_m: [[0, 0], [9.144, 0]], model_m: [[1, 1, 3.2], [10.144, 1, 3.2]], scale: 1 };
    d.answer("list", { underlays: moved });
    d.act("place", { status: "refused", code: "revision.stale", message: "The Model changed since it was read." });
    assert.match(d.status(), /^The Model changed since it was read\. First floor was placed by another change\./);
    assert.deepStrictEqual(plain(d.last("fit").params.model_m), moved[0].fit.model_m);
    d.answer("fit", fitValue());
    d.click("Place");
    assert.strictEqual(d.last("place").expected_revision, 5);
  });

test("a Cancel import refused as stale after another caller placed the drawing keeps the step, now a plain Cancel",
  function () {
    var d = harness().imported();
    d.click("Cancel import");
    d.move();
    d.answer("list", { underlays: plain(ROWS.concat([PLACED_NEW])) });
    d.act("remove", { status: "refused", code: "revision.stale", message: "The Model changed since it was read." });
    assert.strictEqual(d.title(), "Place second-floor");
    assert.ok(d.button("Cancel") && !d.button("Cancel import"));
    assert.doesNotMatch(d.status(), /Not placed/);
  });

/* ---------------------------------------------------------------------------------------------------- the grid */

var GRID = { lines: [{ label: "A", points_m: [[0, 0], [0, 9]] }, { label: "B", points_m: [[6, 0], [6, 9]] }],
  heights: [{ label: "First floor", height_m: 3.2 }] };
var EMPTY_GRID = { lines: [], heights: [] };

function checked(grid) {
  return { grid: plain(grid || GRID), underlays: [
    { id: "und_Plan00000001", name: "First floor", kind: "plan", fit: plain(ROWS[0].fit), result: "off",
      worst: { kind: "grid", label: "B", offset_m: -0.024 }, lines: [
        { kind: "grid", label: "A", result: "agrees", offset_m: 0, run_m: [[0, 0, 3.2], [0, 9, 3.2]],
          line_m: [[0, 0, 3.2], [0, 9, 3.2]] },
        { kind: "grid", label: "B", result: "off", offset_m: -0.024, run_m: [[6.024, 0, 3.2], [6.024, 9, 3.2]],
          line_m: [[6, 0, 3.2], [6, 9, 3.2]] }] },
    { id: "und_South0000001", name: "South elevation", kind: "upright", fit: plain(ROWS[1].fit), result: "none",
      worst: { kind: "height", label: "First floor", offset_m: null }, lines: [
        { kind: "height", label: "First floor", result: "none", offset_m: null, run_m: null, line_m: null }] },
    { id: "und_Section00001", name: "Section A", kind: "plan", fit: null, result: "not_placed", worst: null,
      lines: [] }] };
}

/* The dialog open on its Grid tab, the grid read as `grid`. */
function onGrid(grid, rows) {
  var d = harness().open(rows);
  d.answer("grid.get", plain(grid || GRID));
  d.click("Grid");
  return d;
}

/* The rows of the tab shown: the Drawings rows, or the Grid tab's own. */
function rowTexts(d, where) {
  var root = d.root().querySelector(where === "grid" ? ".phc-underlays-grid" : ".phc-underlays-rows");
  return Array.prototype.map.call(root.querySelectorAll(".phc-underlays-row"), text);
}

function gridText(d) { return text(d.root().querySelector(".phc-underlays-grid")); }

test("the Grid tab lists the grid lines and height lines, and the footer there holds Done alone", function () {
  var d = onGrid();
  var rows = rowTexts(d, "grid");
  assert.match(rows[0], /^Afrom 0 m, 0 mto 0 m, 9 m/);
  assert.match(rows[2], /^First floorHeight 3\.2 m/);
  assert.ok(d.button("Edit Grid line A") && d.button("Remove Height line First floor"));
  var footer = Array.prototype.map.call(d.root().querySelector(".phc-underlays-footer").querySelectorAll("button"),
    function (node) { return node.textContent; });
  assert.deepStrictEqual(footer, ["Done"]);
  d.click("Drawings");
  assert.ok(d.button("Import drawing…"), "the Drawings tab keeps Import and Mark");
});

test("an empty grid names the next step, and Check drawings says why it waits", function () {
  var d = onGrid(EMPTY_GRID);
  assert.match(text(d.root()), /No grid yet/);
  assert.strictEqual(d.button("Check drawings").disabled, true);
  assert.ok(d.button("Why Check drawings is unavailable"));
  assert.match(text(d.root()), /Add a grid line or a height line first/);
  var none = onGrid(GRID, [ROWS[2]]);
  assert.match(text(none.root()), /Place a drawing first/);
});

test("a grid line typed with the next free letter is added in one write against the grid as read", function () {
  var d = onGrid();
  d.click("Add grid line");
  assert.strictEqual(d.title(), "New grid line");
  assert.strictEqual(d.input("Label").value, "C", "the next letter no line uses");
  assert.strictEqual(d.button("Add grid line").disabled, true);
  d.type("X of point 1", "12"); d.type("Y of point 1", "0"); d.type("X of point 2", "12"); d.type("Y of point 2", "9");
  d.click("Add grid line");
  var asked = d.last("grid.update");
  assert.deepStrictEqual(plain(asked.params.expected_grid), GRID);
  assert.deepStrictEqual(plain(asked.params.grid.lines[2]), { label: "C", points_m: [[12, 0], [12, 9]] });
  assert.strictEqual(asked.expected_revision, 4, "it writes against the revision the grid was read at");
  d.act("grid.update", { status: "completed", value: {} });
  assert.deepStrictEqual(d.notices.pop(), ["Saved C.", "success"]);
  assert.strictEqual(d.title(), "CAD underlays");
});

test("a grid line picked in the Model takes the two points in plan; a height line is typed", function () {
  var d = onGrid();
  d.click("Edit Grid line B");
  assert.strictEqual(d.title(), "Grid line B");
  d.click("Pick in the Model");
  assert.deepStrictEqual(plain(d.last("point_tool.start").params), { purpose: "model" });
  assert.strictEqual(d.button("Save grid line").disabled, true, "Save waits for the pick");
  d.pick([[6.5, 0, 3.2], [6.5, 9, 3.2]]);
  assert.strictEqual(d.input("X of point 2").value, "6.5");
  d.click("Save grid line");
  assert.deepStrictEqual(plain(d.last("grid.update").params.grid.lines[1]),
    { label: "B", points_m: [[6.5, 0], [6.5, 9]] });
  d.act("grid.update", { status: "completed", value: {} });
  d.click("Add height line");
  d.type("Label", "Roof"); d.type("Height", "9.6");
  d.click("Add height line");
  assert.deepStrictEqual(plain(d.last("grid.update").params.grid.heights[1]), { label: "Roof", height_m: 9.6 });
});

test("a label is used once: a taken one holds Save and says why; a refused write keeps the step", function () {
  var d = onGrid();
  d.click("Add grid line");
  d.type("Label", " A ");
  d.type("X of point 1", "1"); d.type("Y of point 1", "0"); d.type("X of point 2", "1"); d.type("Y of point 2", "9");
  assert.strictEqual(d.button("Add grid line").disabled, true);
  assert.match(text(d.root()), /Another grid line is labelled A\. Labels are used once\./);
  d.type("Label", "D");
  d.click("Add grid line");
  d.act("grid.update", { status: "refused", code: "target.changed",
    message: "Grid settings changed since they were read." });
  assert.strictEqual(d.title(), "New grid line");
  assert.match(d.status(), /Grid settings changed/);
});

test("Escape stops a pick, then leaves the grid step writing nothing, then closes the dialog", function () {
  var d = onGrid();
  d.click("Add grid line");
  d.click("Pick in the Model");
  d.pick([]);
  d.escape();
  assert.ok(d.last("point_tool.stop"), "the pick stops first");
  d.view("point_tool.stop", { status: "completed", value: {} });
  d.setTool({ active: false, run: 1, purpose: "model", id: null, points_m: [] });
  d.escape();
  assert.strictEqual(d.title(), "CAD underlays");
  assert.strictEqual(d.asked("grid.update").length, 0);
  d.escape();
  assert.strictEqual(d.root(), null);
});

test("removing a line applies at once in one write against the grid as read", function () {
  var d = onGrid();
  d.click("Remove Grid line A");
  var asked = d.last("grid.update");
  assert.deepStrictEqual(plain(asked.params.grid), { lines: [GRID.lines[1]], heights: GRID.heights });
  assert.deepStrictEqual(plain(asked.params.expected_grid), GRID);
  d.act("grid.update", { status: "completed", value: {} });
  assert.deepStrictEqual(d.notices.pop(), ["Removed Grid line A.", "success"]);
});

test("Check drawings puts each drawing's worst result on its row and every line on the Grid tab", function () {
  var d = onGrid();
  d.click("Check drawings");
  assert.deepStrictEqual(plain(d.last("grid.check").params), {});
  assert.strictEqual(d.button("Checking…").disabled, true);
  d.answer("grid.check", checked());
  var all = gridText(d);
  assert.match(all, /First floorGrid line B off by 24 mm/);
  assert.match(all, /Grid line AAgrees/);
  assert.match(all, /Grid line BOff by 24 mm/);
  assert.match(all, /South elevationNo line found for Height line First floor/);
  assert.doesNotMatch(all, /Section A/, "a drawing not placed was not checked");
  d.click("Drawings");
  var rows = rowTexts(d);
  assert.match(rows[0], /Grid line B off by 24 mm$/);
  assert.match(rows[1], /No line found for Height line First floor$/);
  assert.match(rows[2], /^Section ANot placed$/);
});

test("a check goes out of date when a drawing is placed again or the grid changes, and not for other changes",
  function () {
    var d = onGrid();
    d.click("Check drawings");
    d.answer("grid.check", checked());
    d.move();
    d.answer("list", { underlays: plain(ROWS) });
    d.answer("grid.get", plain(GRID));
    assert.doesNotMatch(text(d.root()), /Check again/, "a change elsewhere in the Model leaves the check");
    var moved = plain(ROWS);
    moved[0].fit.model_m = [[0, 0.024, 3.2], [9.144, 0.024, 3.2]];
    d.move();
    d.answer("list", { underlays: moved });
    d.click("Drawings");
    var rows = rowTexts(d);
    assert.match(rows[0], /Check again$/);
    assert.match(rows[1], /No line found for Height line First floor$/, "the other drawing's check still holds");
    d.move();
    d.answer("grid.get", { lines: [GRID.lines[0]], heights: GRID.heights });
    assert.match(rowTexts(d)[1], /Check again$/, "a grid change puts every drawing out of date");
    d.click("Grid");
    assert.match(text(d.root()), /A drawing or the grid changed since\. Check again\./);
  });

test("Locate draws a checked line and its run; closing the dialog clears it, and so does a dispose", function () {
  var d = onGrid();
  d.click("Check drawings");
  d.answer("grid.check", checked());
  assert.strictEqual(d.button("Locate Grid line A on South elevation"), null);
  d.click("Locate Grid line B on First floor");
  assert.deepStrictEqual(plain(d.last("grid.locate").params), { line_m: [[6, 0, 3.2], [6, 9, 3.2]],
    run_m: [[6.024, 0, 3.2], [6.024, 9, 3.2]] });
  d.view("grid.locate", { status: "completed", value: { lines: 2 } });
  d.click("Done");
  assert.strictEqual(d.asked("grid.clear_locate").length, 1, "closing leaves nothing drawn");
  d.dialog.open();
  d.answer("list", { underlays: plain(ROWS) });
  d.answer("grid.get", plain(GRID));
  d.click("Locate Grid line A on First floor");
  d.view("grid.locate", { status: "completed", value: { lines: 2 } });
  d.dialog.dispose();
  assert.strictEqual(d.asked("grid.clear_locate").length, 2, "a dispose leaves nothing drawn");
});

test("a grid read that lands while Save is on its way is taken once Save is refused, so a retry is current",
  function () {
    var d = onGrid();
    d.click("Add height line");
    d.type("Label", "Roof"); d.type("Height", "9.6");
    d.click("Add height line");
    var newer = { lines: GRID.lines, heights: GRID.heights.concat([{ label: "Attic", height_m: 7 }]) };
    d.move();
    d.answer("grid.get", newer);
    d.act("grid.update", { status: "refused", code: "revision.stale",
      message: "The Model changed since it was read." });
    assert.strictEqual(d.title(), "New height line");
    d.click("Add height line");
    var retry = d.last("grid.update");
    assert.deepStrictEqual(plain(retry.params.expected_grid), newer);
    assert.strictEqual(retry.expected_revision, 5, "the retry names the revision the newer grid was read at");
    assert.deepStrictEqual(plain(retry.params.grid.heights.map(function (row) { return row.label; })),
      ["First floor", "Attic", "Roof"]);
  });

/* ------------------------------------------------------------------------------------- the grid: review fixes */

test("a picked point replaces a value still being typed, so Save sends what the field shows", function () {
  var d = onGrid();
  d.click("Edit Grid line B");
  d.type("X of point 1", "14");
  d.click("Pick in the Model");
  d.pick([[6.5, 0, 3.2], [6.5, 9, 3.2]]);
  assert.strictEqual(d.input("X of point 1").value, "6.5", "the typed draft gives way to the point picked");
  d.click("Save grid line");
  assert.deepStrictEqual(plain(d.last("grid.update").params.grid.lines[1]),
    { label: "B", points_m: [[6.5, 0], [6.5, 9]] });
});

test("points picked before a Model change ask for a fresh pick; Save names the revision they were picked at",
  function () {
    var d = onGrid();
    d.click("Edit Grid line B");
    d.click("Pick in the Model");
    d.pick([[6.5, 0, 3.2], [6.5, 9, 3.2]]);
    d.move();
    d.answer("list", { underlays: plain(ROWS) });
    d.answer("grid.get", plain(GRID));
    assert.strictEqual(d.button("Save grid line").disabled, true, "the plan they were picked on may have moved");
    assert.ok(d.button("Why Save grid line is unavailable"));
    d.click("Save grid line");
    assert.strictEqual(d.asked("grid.update").length, 0);
    d.click("Pick in the Model");
    d.pick([[6.4, 0, 3.2], [6.4, 9, 3.2]]);
    d.click("Save grid line");
    assert.strictEqual(d.last("grid.update").expected_revision, 5, "the revision of the fresh pick");

    var typed = onGrid();
    typed.click("Edit Grid line B");
    typed.click("Pick in the Model");
    typed.pick([[6.5, 0, 3.2], [6.5, 9, 3.2]]);
    ["X of point 1", "Y of point 1", "X of point 2", "Y of point 2"].forEach(function (label, index) {
      typed.type(label, ["7", "0", "7", "9"][index]);
    });
    typed.move();
    typed.answer("grid.get", plain(GRID));
    typed.click("Save grid line");
    assert.strictEqual(typed.last("grid.update").expected_revision, 5, "typed over, no picked point stands");
  });

test("a Model change between the two points of one pick asks for a fresh pick", function () {
  var d = onGrid();
  d.click("Edit Grid line B");
  d.click("Pick in the Model");
  d.pick([[6.5, 0, 3.2]]);
  d.move();
  d.answer("grid.get", plain(GRID));
  d.setTool({ active: false, run: 1, purpose: "model", id: null, points_m: [[6.5, 0, 3.2], [6.5, 9, 3.2]] });
  assert.strictEqual(d.input("X of point 2").value, "6.5");
  assert.strictEqual(d.button("Save grid line").disabled, true, "the run started on the Model before the change");
});

test("a refused Stop keeps the grid step picking: Save waits and the next point pair is taken", function () {
  var d = onGrid();
  d.click("Add grid line");
  d.click("Pick in the Model");
  d.pick([[1, 0, 0]]);
  d.click("Stop picking");
  assert.ok(d.last("point_tool.stop"));
  assert.strictEqual(d.button("Add grid line").disabled, true, "Save waits for the stop's answer");
  assert.strictEqual(d.button("Cancel").disabled, true, "Cancel would leave a run nobody ends");
  d.view("point_tool.stop", { status: "refused", code: "operation.failed", message: "SketchUp kept the tool." });
  assert.strictEqual(d.button("Stop picking").getAttribute("aria-pressed"), "true");
  assert.strictEqual(d.button("Add grid line").disabled, true);
  d.setTool({ active: false, run: 1, purpose: "model", id: null, points_m: [[1, 0, 0], [1, 9, 0]] });
  assert.strictEqual(d.input("Y of point 2").value, "9");
  d.click("Add grid line");
  assert.deepStrictEqual(plain(d.last("grid.update").params.grid.lines[2]), { label: "C", points_m: [[1, 0], [1, 9]] });
});

test("a drawing moved with its record unchanged puts its check out of date, and a stale Locate draws nothing",
  function () {
    var rows = plain(ROWS);
    rows[0].drawing_state = "s1"; rows[1].drawing_state = "s2";
    var d = onGrid(GRID, rows);
    var answer = checked();
    answer.underlays[0].drawing_state = "s1"; answer.underlays[1].drawing_state = "s2";
    d.click("Check drawings");
    d.answer("grid.check", answer);
    assert.strictEqual(d.button("Locate Grid line B on First floor").disabled, false);
    var moved = plain(rows);
    moved[0].drawing_state = "s1-moved";
    d.move();
    d.answer("list", { underlays: moved });
    d.answer("grid.get", plain(GRID));
    assert.match(gridText(d), /A drawing or the grid changed since\. Check again\./);
    var locate = d.button("Locate Grid line B on First floor");
    assert.strictEqual(locate.disabled, true);
    locate.listeners.click({});
    assert.strictEqual(d.asked("grid.locate").length, 0, "a stale line is never sent");

    d.move();
    d.answer("list", { underlays: rows });
    d.answer("grid.get", plain(EMPTY_GRID));
    d.button("Locate Grid line A on First floor").listeners.click({});
    assert.strictEqual(d.asked("grid.locate").length, 0, "nor one whose grid lines were all removed");
  });

test("a grid that cannot be read drops the last check and its actions, and Read again asks for it", function () {
  var d = onGrid();
  d.click("Check drawings");
  d.answer("grid.check", checked());
  d.move();
  d.answer("list", { underlays: plain(ROWS) });
  d.answer("grid.get", null, { status: "refused", code: "record.unreadable",
    message: "Grid settings cannot be used: the stored grid is null." });
  var all = gridText(d);
  assert.match(all, /the stored grid is null/);
  assert.doesNotMatch(all, /Last check|Grid line A/);
  assert.strictEqual(d.button("Check drawings").disabled, true);
  assert.strictEqual(d.button("Add grid line").disabled, true);
  d.click("Check drawings");
  assert.strictEqual(d.asked("grid.check").length, 1);
  var reads = d.asked("grid.get").length;
  d.click("Read again");
  assert.strictEqual(d.asked("grid.get").length, reads + 1);
  d.answer("grid.get", plain(GRID));
  assert.match(gridText(d), /Grid line|First floor/);
  d.click("Drawings");
  assert.doesNotMatch(rowTexts(d)[0], /off by 24 mm/, "no row keeps a result from before");
});

test("a grid that cannot be read closes an open grid step, so nothing saves over it", function () {
  var d = onGrid();
  d.click("Add height line");
  d.type("Label", "Roof"); d.type("Height", "9.6");
  d.move();
  d.answer("grid.get", null, { status: "refused", code: "record.unreadable",
    message: "Grid settings cannot be used: the stored grid is null." });
  assert.strictEqual(d.title(), "CAD underlays");
  assert.strictEqual(d.asked("grid.update").length, 0);
  d.answer("grid.get", null, { status: "refused", code: "record.unreadable",
    message: "Grid settings cannot be used: the stored grid is null." });
  assert.ok(d.button("Read again"));
});

test("only the tab shown is painted; the other is brought up to date as it is shown", function () {
  var d = harness().open();
  d.answer("grid.get", plain(GRID));
  var content = d.root().querySelector(".phc-underlays-grid-content");
  var before = content.children.slice();
  d.move();
  d.answer("list", { underlays: plain(ROWS) });
  d.answer("grid.get", { lines: [GRID.lines[0]], heights: [] });
  assert.ok(content.children.length === before.length && content.children.every(function (node, index) {
    return node === before[index];
  }), "the hidden Grid tab is not rebuilt");
  d.click("Grid");
  assert.doesNotMatch(gridText(d), /Height lines/);
  var list = d.root().querySelector(".phc-underlays-rows");
  var rowsBefore = list.children.slice();
  d.move();
  d.answer("list", { underlays: plain(ROWS).slice(0, 2) });
  assert.strictEqual(list.children.length, rowsBefore.length, "the hidden Drawings tab is not rebuilt");
});
