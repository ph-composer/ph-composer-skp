"use strict";

/* Split walls at grade's dialog (features/zones/grade_split.js), driven with the panel's real kit: both kinds of
   grade, a height typed in either unit system, a surface gone since it was used, each summary line, the walls left
   whole and left out, nothing to change, an answer that comes after a later question, a split refused and one done,
   and a dialog put away while a question is waiting. The 300 ms wait runs on a clock the test turns. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

var SESSION = "session-a";
var PREFIX = "ph_composer.zones.grade.";
var opened = [];
test.afterEach(function () { opened.splice(0).forEach(function (api) { api.split.dispose(); }); });

var WALL = { zone_id: "zon_AAAAAAAAAAAA", zone_path: [100], entity_path: [103], entity_id: "fac_A00000000003" };
var PIECE = { zone_id: "zon_AAAAAAAAAAAA", zone_path: [100], entity_path: [104], entity_id: "fac_A00000000004" };
var FLOOR = { zone_id: "zon_AAAAAAAAAAAA", zone_path: [100], entity_path: [101], entity_id: "fac_A00000000001" };

function summary(extra) {
  return Object.assign({ cut: 14, ground: 22, outdoors: 61, exempt: 0, left: 0, changes: 45, boundary_changes: 9,
    ground_wall_area_m2: 184.2, unclassified: 0, floors_below: [], floors_below_total: 0 }, extra || {});
}

function dialog(unitSystem) {
  var timers = [];
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl, innerWidth: 1280, innerHeight: 800,
    setTimeout: function (run, ms) { timers.push({ run: run, ms: ms }); return timers.length; },
    clearTimeout: function (id) { if (timers[id - 1]) timers[id - 1].run = null; }
  };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["features/zones/grade_split", "unit_preferences"]);
  modules.unit_preferences.replace({ unit_system: unitSystem || "SI",
    number_format: { decimal: ".", locale: "en-US" } });
  var sent = [], results = {}, viewResults = {}, notices = [], revision = 4, actionResult = null;
  var GradeSplit = modules["features/zones/grade_split"];
  var split = new GradeSplit(SESSION, function (type, payload) { sent.push({ type: type, payload: payload }); },
    function (message, tone, action) { notices.push({ message: message, tone: tone, action: action }); });
  function state() {
    return { revision: revision, ui: { queryResults: Object.assign({}, results), actionResult: actionResult,
      viewResults: Object.assign({}, viewResults) } };
  }
  split.consume(state());
  var api = {
    split: split, sent: sent, notices: notices, timers: timers,
    open: function (zones) { split.open(zones || [], 3); return api; },
    // Runs every wait that is due, as 300 ms passing would.
    wait: function () {
      timers.splice(0).forEach(function (timer) { if (timer.run) timer.run(); });
    },
    asked: function (name) {
      return sent.filter(function (entry) { return entry.payload.name === name; }).map(function (entry) {
        return entry.payload;
      });
    },
    last: function (name) { var asked = api.asked(name); return asked[asked.length - 1]; },
    answer: function (name, value, request, refusal) {
      var asked = request || api.last(name);
      results[asked.request_id] = { request_id: asked.request_id, session: SESSION,
        outcome: refusal || { status: "completed", value: value, revision: revision } };
      split.consume(state());
    },
    // Opens on a saved height and answers its first plan.
    planned: function (value) {
      api.open();
      api.answer(PREFIX + "get", { grade: { kind: "height", height_m: 1, surface_paths: [] }, missing: [],
        surface_label: null });
      api.wait();
      if (value) api.answer(PREFIX + "plan", value);
      return api;
    },
    // Answers the last view command of that name, as the panel files a view result by its request id.
    viewed: function (name, outcome) {
      var asked = api.last(name);
      viewResults[asked.request_id] = { request_id: asked.request_id, session: SESSION, outcome: outcome };
      split.consume(state());
    },
    settle: function (outcome) {
      var asked = api.last(PREFIX + "split");
      actionResult = { request_id: asked.request_id, session: SESSION, outcome: outcome };
      split.consume(state());
    },
    move: function () { revision += 1; split.consume(state()); },
    root: function () { return context.document.querySelector(".phc-grade-split-dialog"); },
    button: function (name) {
      return Array.prototype.filter.call(api.root().querySelectorAll("button"), function (node) {
        return (node.getAttribute("aria-label") || node.textContent) === name;
      })[0] || null;
    },
    click: function (name) { api.button(name).listeners.click({}); },
    type: function (text) {
      var input = api.root().querySelector("input");
      input.value = text; input.listeners.input({});
    },
    lines: function () {
      var lines = api.root().querySelector(".phc-grade-split-summary").querySelectorAll("p");
      return Array.prototype.map.call(lines, text);
    },
    rows: function (index) {
      var lists = api.root().querySelectorAll(".phc-grade-split-list");
      return Array.prototype.map.call(lists[index].querySelectorAll("li"), function (item) {
        return Array.prototype.map.call(item.querySelectorAll("span"), function (node) { return node.textContent; });
      });
    },
    status: function () { return api.root().querySelector(".phc-form-status").textContent; }
  };
  opened.push(api);
  return api;
}

function plain(value) { return JSON.parse(JSON.stringify(value)); }

// A node's text and all its children's: the stub keeps each node's own.
function text(node) {
  return (node.textContent || "") + Array.prototype.map.call(node.children || [], text).join("");
}

test("a saved height fills the dialog, and the plan and the line are asked 300 ms after, not before", function () {
  var d = dialog().open([{ zone_id: "zon_AAAAAAAAAAAA", zone_path: [100] }]);
  assert.strictEqual(d.asked(PREFIX + "plan").length, 0);
  d.answer(PREFIX + "get", { grade: { kind: "height", height_m: 0.9, surface_paths: [] }, missing: [],
    surface_label: null });
  assert.strictEqual(d.asked(PREFIX + "plan").length, 0, "nothing asked before the wait");
  assert.strictEqual(d.root().querySelector("input").value, "0.9");
  d.wait();
  var expected = { grade: { height_m: 0.9 }, zones: [{ zone_id: "zon_AAAAAAAAAAAA", zone_path: [100] }] };
  assert.deepStrictEqual(plain(d.last(PREFIX + "plan").params),
    Object.assign({ results: ["left", "exempt"], limit: 500 }, expected));
  assert.deepStrictEqual(plain(d.last(PREFIX + "show").params), expected);
  assert.strictEqual(d.root().querySelector(".phc-grade-split-zones").textContent, "1 checked Zone");
  assert.strictEqual(d.button("Height").getAttribute("aria-pressed"), "true");
});

test("a height typed in feet is sent in metres, a negative one too, and one that does not read waits", function () {
  var d = dialog("IP").planned(null);
  d.type("3'");
  d.wait();
  assert.ok(Math.abs(d.last(PREFIX + "plan").params.grade.height_m - 0.9144) < 1e-9);
  d.type("-2'");
  d.wait();
  assert.ok(Math.abs(d.last(PREFIX + "plan").params.grade.height_m + 0.6096) < 1e-9);
  var asked = d.asked(PREFIX + "plan").length;
  d.type("three feet");
  d.wait();
  assert.strictEqual(d.asked(PREFIX + "plan").length, asked);
  assert.notStrictEqual(d.status(), "");

  var si = dialog("SI").planned(null);
  si.type("1.25");
  si.wait();
  assert.strictEqual(si.last(PREFIX + "plan").params.grade.height_m, 1.25);
});

test("Use selection holds the selected surface by name and plans on it", function () {
  var d = dialog().planned(null);
  d.click("Use selection");
  d.answer(PREFIX + "selection", { surface: [[900]], label: "Terrain" });
  d.wait();
  assert.strictEqual(d.button("Drawn surface").getAttribute("aria-pressed"), "true");
  assert.strictEqual(d.root().querySelector(".phc-grade-split-held").textContent, "Terrain");
  assert.deepStrictEqual(plain(d.last(PREFIX + "plan").params.grade), { surface: [[900]] });

  var refused = dialog().planned(null);
  refused.click("Use selection");
  refused.answer(PREFIX + "selection", null, null, { status: "refused", code: "grade.surface_invalid",
    message: "Select the grade surface: nothing is selected." });
  assert.strictEqual(refused.status(), "Select the grade surface: nothing is selected.");
});

test("a surface gone since it was used asks for a new selection and plans nothing", function () {
  var d = dialog().open();
  d.answer(PREFIX + "get", { grade: { kind: "surface", height_m: null, surface_paths: [[900]] }, missing: [[900]],
    surface_label: null });
  d.wait();
  assert.strictEqual(d.asked(PREFIX + "plan").length, 0);
  assert.match(d.root().querySelector(".phc-grade-split-held").textContent, /Select it again/);
  assert.deepStrictEqual(d.lines(), ["Select the grade surface in SketchUp, then Use selection."]);
  assert.strictEqual(d.button("Split walls").disabled, true);
});

test("the summary counts the walls, the Ground wall area and the Floors below grade, which Locate frames",
  function () {
    var d = dialog().planned({ summary: summary({ floors_below: [FLOOR], floors_below_total: 3 }), walls: [],
      next_cursor: null, total: 0 });
    assert.deepStrictEqual(d.lines(), [
      "14 walls will be cut. 22 are wholly Ground. 61 are wholly Outdoors. 9 change boundary.",
      "Ground wall area 184.2 m².", "3 Floors are below grade and Outdoors. Locate"]);
    d.click("Locate");
    assert.deepStrictEqual(plain(d.last("ph_composer.zones.faces.locate").params), { faces: [FLOOR] });
    assert.strictEqual(d.button("Split walls").disabled, false);
  });

test("walls left whole show their reason and Locate their pieces; left out ones can be taken back or added",
  function () {
    var left = { reference: WALL, zone_name: "Zone A", result: "left", changes: false, joins: [WALL, PIECE],
      reason: { code: "grade.component_below", message: "A window reaches below grade." } };
    var out = { reference: PIECE, zone_name: "Zone B", result: "exempt", changes: false, joins: null, reason: null };
    var d = dialog().planned({ summary: summary({ left: 1, exempt: 1 }), walls: [left, out], next_cursor: null,
      total: 2 });
    assert.deepStrictEqual(d.rows(0), [["Zone A", "A window reaches below grade."]]);
    assert.deepStrictEqual(d.rows(1), [["Zone B"]]);
    d.root().querySelectorAll(".phc-grade-split-list")[0].querySelector("button").listeners.click({});
    assert.deepStrictEqual(plain(d.last("ph_composer.zones.faces.locate").params), { faces: [WALL, PIECE] });

    d.click("Take back Zone B wall");
    d.wait();
    assert.deepStrictEqual(plain(d.last(PREFIX + "plan").params.include), [PIECE]);

    d.click("Leave out selected walls");
    d.answer("ph_composer.zones.faces.selection", { faces: [], targets: [
      { reference: PIECE, expected_values: { face_type: "Wall", boundary_condition: "Outdoors" } },
      { reference: FLOOR, expected_values: { face_type: "Floor", boundary_condition: "Ground" } }] });
    d.wait();
    var params = plain(d.last(PREFIX + "plan").params);
    assert.deepStrictEqual([params.exempt, params.include], [[PIECE], undefined]);
  });

test("with nothing to change Split walls is disabled and says why", function () {
  var d = dialog().planned({ summary: summary({ cut: 0, changes: 0, boundary_changes: 0 }), walls: [],
    next_cursor: null, total: 0 });
  assert.strictEqual(d.lines()[0], "Every wall already matches this grade.");
  assert.strictEqual(d.button("Split walls").disabled, true);
  assert.ok(d.button("Why Split walls is unavailable"));
});

test("an answer to an earlier question is dropped once a later one is asked", function () {
  var d = dialog().planned(null);
  var first = d.last(PREFIX + "plan");
  d.type("2");
  d.wait();
  d.answer(PREFIX + "plan", { summary: summary({ cut: 1 }), walls: [], next_cursor: null, total: 0 }, first);
  assert.deepStrictEqual(d.lines(), ["Reading the walls…"]);
  d.answer(PREFIX + "plan", { summary: summary({ cut: 2 }), walls: [], next_cursor: null, total: 0 });
  assert.match(d.lines()[0], /^2 walls will be cut/);
});

test("a refused split keeps the dialog open with the reason; a split done closes it and offers the Ground walls",
  function () {
    var d = dialog().planned({ summary: summary(), walls: [], next_cursor: null, total: 0 });
    d.click("Split walls");
    var asked = d.last(PREFIX + "split");
    assert.deepStrictEqual(plain(asked.params), { expected_grade: { kind: "height", height_m: 1, surface_paths: [] },
      grade: { height_m: 1 } });
    assert.strictEqual(asked.expected_revision, 4);
    d.settle({ status: "refused", code: "target.changed", message: "The saved grade changed since it was read." });
    assert.strictEqual(d.status(), "The saved grade changed since it was read.");
    assert.ok(d.root());

    d.click("Split walls");
    d.settle({ status: "completed", effect: "committed", value: { summary: summary(), left: [], left_total: 0 } });
    assert.strictEqual(d.root(), null);
    assert.deepStrictEqual(d.notices.map(function (notice) { return [notice.message, notice.tone]; }),
      [["Split 14 walls.", "success"]]);
    d.notices[0].action.run();
    assert.deepStrictEqual(plain(d.last(PREFIX + "select_ground").params), { grade: { height_m: 1 } });
    assert.ok(d.asked(PREFIX + "hide").length >= 1, "the line went with the dialog");
  });

test("a change to the Model asks again; Cancel clears the line; put away while waiting, nothing more is sent",
  function () {
    var d = dialog().planned({ summary: summary(), walls: [], next_cursor: null, total: 0 });
    var asked = d.asked(PREFIX + "plan").length;
    d.move();
    d.wait();
    assert.strictEqual(d.asked(PREFIX + "plan").length, asked + 1);
    d.click("Cancel");
    assert.strictEqual(d.root(), null);
    assert.strictEqual(d.asked(PREFIX + "hide").length, 1);

    var pending = dialog().planned(null);
    pending.type("2");
    var sent = pending.sent.length;
    pending.split.dispose();
    pending.wait();
    assert.strictEqual(pending.sent.length, sent);
    assert.strictEqual(pending.root(), null);
  });

test("a height that does not read is no grade, and Escape in the field puts the plan back on the last value",
  function () {
    var d = dialog().planned({ summary: summary(), walls: [], next_cursor: null, total: 0 });
    var hides = d.asked(PREFIX + "hide").length;
    d.type("abc");
    assert.strictEqual(d.button("Split walls").disabled, true, "nothing is split while the height does not read");
    assert.strictEqual(d.asked(PREFIX + "hide").length, hides + 1, "the line goes with it");
    d.click("Split walls");
    assert.strictEqual(d.asked(PREFIX + "split").length, 0);

    d.type("2");
    d.wait();
    assert.strictEqual(d.last(PREFIX + "plan").params.grade.height_m, 2);
    d.root().querySelector("input").listeners.keydown({ key: "Escape", preventDefault: function () {} });
    d.wait();
    assert.strictEqual(d.root().querySelector("input").value, "1");
    assert.strictEqual(d.last(PREFIX + "plan").params.grade.height_m, 1);
  });

test("a plan still on its way when the grade changes never enables Split walls for the new grade", function () {
  var d = dialog().planned(null);
  var earlier = d.last(PREFIX + "plan");
  d.type("2");
  d.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 }, earlier);
  assert.strictEqual(d.button("Split walls").disabled, true);
  assert.deepStrictEqual(d.lines(), ["Reading the walls…"]);
});

test("every page of walls left whole and left out is read before the lists show", function () {
  var d = dialog().planned(null);
  var row = function (zone, result) {
    return { reference: WALL, zone_name: zone, result: result, changes: false, joins: null,
      reason: result === "left" ? { code: "grade.touches_zone", message: "Run Solve first." } : null };
  };
  d.answer(PREFIX + "plan", { summary: summary(), walls: [row("Zone A", "left")], next_cursor: "next", total: 2 });
  assert.deepStrictEqual(d.lines(), ["Reading the walls…"]);
  assert.strictEqual(d.last(PREFIX + "plan").params.cursor, "next");
  d.answer(PREFIX + "plan", { summary: summary(), walls: [row("Zone B", "exempt")], next_cursor: null, total: 2 });
  assert.deepStrictEqual([d.rows(0), d.rows(1)], [[["Zone A", "Run Solve first."]], [["Zone B"]]]);
});

test("a wall outside the checked Zones is not left out, and the dialog says which walls it takes", function () {
  var d = dialog().open([{ zone_id: "zon_BBBBBBBBBBBB", zone_path: [200] }]);
  d.answer(PREFIX + "get", { grade: { kind: "height", height_m: 1, surface_paths: [] }, missing: [],
    surface_label: null });
  d.wait();
  d.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });
  d.click("Leave out selected walls");
  d.answer("ph_composer.zones.faces.selection", { faces: [], targets: [
    { reference: WALL, expected_values: { face_type: "Wall", boundary_condition: "Outdoors" } }] });
  d.wait();
  assert.strictEqual(d.last(PREFIX + "plan").params.exempt, undefined);
  assert.match(d.status(), /in the checked Zones/);
});

test("Escape waits for a split on its way", function () {
  var d = dialog().planned({ summary: summary(), walls: [], next_cursor: null, total: 0 });
  d.click("Split walls");
  d.root().listeners.cancel({ preventDefault: function () {} });
  assert.ok(d.root(), "the dialog stays while the split is answered");
  d.settle({ status: "completed", effect: "committed", value: { summary: summary(), left: [], left_total: 0 } });
  assert.strictEqual(d.root(), null);
  assert.strictEqual(d.notices.length, 1);
});

test("after a split that left out a wall, Select Ground walls reads the grade alone and says what it did not select",
  function () {
    var zones = [{ zone_id: "zon_AAAAAAAAAAAA", zone_path: [100] }];
    var d = dialog().open(zones);
    d.answer(PREFIX + "get", { grade: { kind: "height", height_m: 1, surface_paths: [] }, missing: [],
      surface_label: null });
    d.wait();
    d.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });
    d.click("Leave out selected walls");
    d.answer("ph_composer.zones.faces.selection", { faces: [], targets: [
      { reference: PIECE, expected_values: { face_type: "Wall", boundary_condition: "Ground" } }] });
    d.wait();
    d.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });
    d.click("Split walls");
    assert.deepStrictEqual(plain(d.last(PREFIX + "split").params.exempt), [PIECE]);
    d.settle({ status: "completed", effect: "committed", value: { summary: summary(), left: [], left_total: 0 } });

    // The piece left out is joined into its wall, so the split's exemptions no longer name anything.
    d.notices[0].action.run();
    assert.deepStrictEqual(plain(d.last(PREFIX + "select_ground").params), { grade: { height_m: 1 }, zones: zones });
    d.viewed(PREFIX + "select_ground", { status: "completed", value: { selected: 3, not_selected: 0, unresolved: 0 } });
    assert.strictEqual(d.notices.length, 1, "every Ground wall selected says nothing more");

    d.notices[0].action.run();
    d.viewed(PREFIX + "select_ground", { status: "completed", value: { selected: 3, not_selected: 2, unresolved: 0 } });
    assert.deepStrictEqual([d.notices[1].message, d.notices[1].tone], ["Selected 3 of 5 Ground walls. SketchUp " +
      "selects only in the Group open for editing.", "warning"]);

    d.notices[0].action.run();
    d.viewed(PREFIX + "select_ground", { status: "completed", value: { selected: 3, not_selected: 0, unresolved: 2 } });
    assert.deepStrictEqual([d.notices[2].message, d.notices[2].tone], ["Selected 3 of 5 Ground walls. 2 could not " +
      "be resolved (duplicate Face or Zone id).", "warning"]);

    d.notices[0].action.run();
    d.viewed(PREFIX + "select_ground", { status: "completed", value: { selected: 0, not_selected: 0, unresolved: 2 } });
    assert.deepStrictEqual([d.notices[3].message, d.notices[3].tone], ["Selected 0 of 2 Ground walls. 2 could not " +
      "be resolved (duplicate Face or Zone id).", "warning"]);

    d.notices[0].action.run();
    d.viewed(PREFIX + "select_ground", { status: "completed", value: { selected: 0, not_selected: 0, unresolved: 1 } });
    assert.deepStrictEqual([d.notices[4].message, d.notices[4].tone], ["Selected 0 of 1 Ground wall. 1 could not " +
      "be resolved (duplicate Face or Zone id).", "warning"]);

    d.notices[0].action.run();
    d.viewed(PREFIX + "select_ground", { status: "completed", value: { selected: 2, not_selected: 1, unresolved: 1 } });
    assert.deepStrictEqual([d.notices[5].message, d.notices[5].tone], ["Selected 2 of 4 Ground walls. 1 is outside " +
      "the Group open for editing, and 1 could not be resolved (duplicate Face or Zone id).", "warning"]);

    d.notices[0].action.run();
    d.viewed(PREFIX + "select_ground", { status: "completed", value: { selected: 4, not_selected: 3, unresolved: 2 } });
    assert.deepStrictEqual([d.notices[6].message, d.notices[6].tone], ["Selected 4 of 9 Ground walls. 3 are outside " +
      "the Group open for editing, and 2 could not be resolved (duplicate Face or Zone id).", "warning"]);

    d.notices[0].action.run();
    d.viewed(PREFIX + "select_ground", { status: "completed", value: { selected: 0, not_selected: 0, unresolved: 0 } });
    assert.deepStrictEqual([d.notices[7].message, d.notices[7].tone],
      ["There are no Ground walls in these Zones.", "warning"]);

    d.notices[0].action.run();
    d.viewed(PREFIX + "select_ground", { status: "refused", code: "grade.surface_invalid", message: "Gone." });
    assert.strictEqual(d.notices.length, 8, "the panel says why a view command was refused");
  });

test("a revision change reads the saved grade again without replacing what the user typed", function () {
  var d = dialog().planned({ summary: summary(), walls: [], next_cursor: null, total: 0 });
  var gets = d.asked(PREFIX + "get").length;
  d.type("2");
  d.wait();
  d.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });

  d.move();
  assert.strictEqual(d.asked(PREFIX + "get").length, gets + 1);
  assert.strictEqual(d.root().querySelector("input").value, "2");
  assert.strictEqual(d.button("Split walls").disabled, true);

  var cleared = { kind: null, height_m: null, surface_paths: [] };
  d.answer(PREFIX + "get", { grade: cleared, missing: [], surface_label: null });
  assert.strictEqual(d.root().querySelector("input").value, "2");
  assert.strictEqual(d.button("Height").getAttribute("aria-pressed"), "true");

  d.wait();
  assert.deepStrictEqual(plain(d.last(PREFIX + "plan").params.grade), { height_m: 2 });
  d.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });
  assert.strictEqual(d.button("Split walls").disabled, false);

  d.click("Split walls");
  var split = d.last(PREFIX + "split");
  assert.strictEqual(split.expected_revision, 5);
  assert.deepStrictEqual(plain(split.params), { expected_grade: cleared, grade: { height_m: 2 } });
});

test("Split walls waits for the refreshed saved grade, drops stale reads, and keeps a get refusal", function () {
  var d = dialog().planned({ summary: summary(), walls: [], next_cursor: null, total: 0 });
  d.move();
  d.wait();
  d.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });
  assert.strictEqual(d.button("Split walls").disabled, true);
  d.click("Split walls");
  assert.strictEqual(d.asked(PREFIX + "split").length, 0);

  var saved = { kind: "height", height_m: 0.5, surface_paths: [] };
  d.answer(PREFIX + "get", { grade: saved, missing: [], surface_label: null });
  assert.strictEqual(d.button("Split walls").disabled, false);
  d.click("Split walls");
  assert.deepStrictEqual(plain(d.last(PREFIX + "split").params.expected_grade), saved);

  // Two quick Model changes drop the first saved-grade answer and keep the second.
  var second = dialog().planned({ summary: summary(), walls: [], next_cursor: null, total: 0 });
  second.move();
  var staleGet = second.last(PREFIX + "get");
  second.move();
  second.wait();
  second.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });
  second.answer(PREFIX + "get", { grade: { kind: "height", height_m: 0.25, surface_paths: [] }, missing: [],
    surface_label: null }, staleGet);
  assert.strictEqual(second.button("Split walls").disabled, true);
  var latest = { kind: "height", height_m: 0.75, surface_paths: [] };
  second.answer(PREFIX + "get", { grade: latest, missing: [], surface_label: null });
  assert.strictEqual(second.button("Split walls").disabled, false);
  second.click("Split walls");
  assert.deepStrictEqual(plain(second.last(PREFIX + "split").params.expected_grade), latest);

  // A plan completed or an edit made after a refused grade.get keeps the refusal until a retry succeeds.
  var refused = dialog().planned({ summary: summary(), walls: [], next_cursor: null, total: 0 });
  refused.move();
  refused.answer(PREFIX + "get", null, null, { status: "refused", code: "record.unreadable",
    message: "The grade record could not be read." });
  refused.wait();
  refused.answer(PREFIX + "get", null, null, { status: "refused", code: "record.unreadable",
    message: "The grade record could not be read." });
  refused.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });
  assert.strictEqual(refused.button("Split walls").disabled, true);
  assert.strictEqual(refused.status(), "The grade record could not be read.");
  var retryGets = refused.asked(PREFIX + "get").length;
  refused.type("2");
  assert.strictEqual(refused.status(), "The grade record could not be read.");
  refused.wait();
  assert.strictEqual(refused.asked(PREFIX + "get").length, retryGets + 1);
  refused.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });
  assert.strictEqual(refused.button("Split walls").disabled, true);
  assert.strictEqual(refused.status(), "The grade record could not be read.");
  refused.answer(PREFIX + "get", { grade: saved, missing: [], surface_label: null });
  assert.strictEqual(refused.status(), "");
  assert.strictEqual(refused.button("Split walls").disabled, false);

  // A split refused after the Model moved refreshes the saved grade while keeping the refusal message.
  var moved = dialog().planned({ summary: summary(), walls: [], next_cursor: null, total: 0 });
  var movedGets = moved.asked(PREFIX + "get").length;
  moved.click("Split walls");
  moved.move();
  moved.settle({ status: "refused", code: "target.changed", message: "The Model changed." });
  assert.strictEqual(moved.asked(PREFIX + "get").length, movedGets + 1);
  assert.strictEqual(moved.status(), "The Model changed.");
  assert.strictEqual(moved.button("Split walls").disabled, true);
});

test("typing before the first saved grade answers keeps what the user typed", function () {
  var d = dialog().open();
  d.type("3");
  var saved = { kind: "height", height_m: 1, surface_paths: [] };
  d.answer(PREFIX + "get", { grade: saved, missing: [], surface_label: null });
  assert.strictEqual(d.root().querySelector("input").value, "3");
  d.wait();
  assert.deepStrictEqual(plain(d.last(PREFIX + "plan").params.grade), { height_m: 3 });
  d.answer(PREFIX + "plan", { summary: summary(), walls: [], next_cursor: null, total: 0 });
  d.click("Split walls");
  assert.deepStrictEqual(plain(d.last(PREFIX + "split").params), { expected_grade: saved, grade: { height_m: 3 } });
});
