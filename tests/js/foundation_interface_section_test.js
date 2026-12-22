"use strict";

/* The Foundation section of the Building Segment settings dialog, driven through Zones' real dialog
   (features/zones/segment_settings.js), so the section's query channel and `receive` hook are the dialog's own: the
   five screen states, blank and typed values, units, a change of type, the limit of three, an answer that arrives
   after a later question, a dialog closed while one is open, and a payload it cannot read. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

var NAMESPACE = "ph_composer.foundation_interface.segment";
var SUGGEST = "ph_composer.foundation_interface.segment.suggest";
var SESSION = "session-a";
// Every dialog a test opens, disposed after it, so no unanswered read keeps its recovery timer running.
var opened = [];
test.afterEach(function () { opened.splice(0).forEach(function (api) { api.settings.dispose(); }); });

function dialog(payload, unitSystem, schemaVersion) {
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl,
    innerWidth: 1280, innerHeight: 800, setTimeout: setTimeout, clearTimeout: clearTimeout
  };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["features/zones/segment_settings",
    "features/foundation_interface/segment_section", "unit_preferences"]);
  modules.unit_preferences.replace({ unit_system: unitSystem || "SI",
    number_format: { decimal: ".", locale: "en-US" } });
  var sent = [], results = {};
  var settings = new modules["features/zones/segment_settings"](SESSION, function (type, message) {
    sent.push({ type: type, payload: message });
  }, function () {});
  var segment = { id: "bsg_AAAAAAAAAAAA", values: { name: "House", colour: "#AABBCC" },
    extension_data: payload === undefined ? {} : { [NAMESPACE]: { schema_version: schemaVersion || 1,
      payload: payload, references: [], export_relevance: "required" } } };
  var options = { building_segments: [segment], default_segment_id: segment.id };
  function state() { return { revision: 4, ui: { queryResults: Object.assign({}, results) } }; }
  settings.consume(state(), options);
  settings.open(segment, 2);
  var root = context.document.querySelector("[data-namespace='" + NAMESPACE + "']");
  var api = {
    modules: modules, settings: settings, sent: sent, root: root,
    // The suggest questions sent so far.
    asked: function () {
      return sent.filter(function (entry) { return entry.type === "query.invoke" && entry.payload.name === SUGGEST; })
        .map(function (entry) { return entry.payload; });
    },
    // Answers the question `request` (the last one by default) with `value`, or refuses it with `refusal`.
    answer: function (value, request, refusal) {
      var asked = request || api.asked()[api.asked().length - 1];
      results[asked.request_id] = { request_id: asked.request_id, session: SESSION,
        outcome: refusal || { status: "completed", value: value, revision: 4 } };
      settings.consume(state(), options);
    },
    snapshot: function () { settings.consume(state(), options); },
    input: function (name) { return find(root, "input", name); },
    select: function (name) { return find(root, "select", name); },
    button: function (name) { return find(root, "button", name); },
    helps: function () {
      return Array.prototype.map.call(root.querySelectorAll(".phc-zone-option-help"), function (node) {
        return node.textContent;
      });
    },
    type: function (name, text) { var input = api.input(name); input.value = text; input.listeners.input({}); },
    choose: function (name, value) {
      var select = api.select(name); select.value = value; select.listeners.change({});
    },
    click: function (name) { api.button(name).listeners.click({}); },
    status: function () { return context.document.querySelector(".phc-form-status").textContent; },
    save: function () { return context.document.querySelector(".phc-dialog-actions").querySelectorAll("button")[1]; }
  };
  opened.push(api);
  return api;
}

function find(root, tag, name) {
  return Array.prototype.filter.call(root.querySelectorAll(tag), function (node) {
    return (node.getAttribute("aria-label") || node.textContent) === name;
  })[0] || null;
}

// A node's text and all its children's: the stub keeps each node's own.
function text(node) {
  return (node.textContent || "") + Array.prototype.map.call(node.children || [], text).join("");
}

// A value from the panel's own realm, compared as plain data.
function plain(value) { return JSON.parse(JSON.stringify(value)); }

function found(type, values, extra) {
  return Object.assign({ type: type, values: values, reasons: {}, zone_ids: ["zon_A", "zon_B"], floor_count: 3,
    wall_thicknesses_m: [] }, extra || {});
}

var GROUND = { face_count: 7, floor_count: 3, floor_area_m2: 184.2, wall_count: 4 };
var BASEMENT = { floor_area_m2: 169.5, floor_u_w_m2k: 0.25, exposed_perimeter_m: 52.4, depth_below_grade_m: 2.4,
  wall_u_w_m2k: 0.2 };

test("no interface: one line for the Segment's Ground floor, or for none, and the add button", function () {
  var d = dialog();
  assert.deepStrictEqual(plain(d.asked().map(function (asked) { return asked.params; })),
    [{ id: "bsg_AAAAAAAAAAAA", types: [] }], "asked on open");
  assert.deepStrictEqual(d.helps(), ["Working out this Segment's Ground Faces."]);
  assert.strictEqual(d.button("Add foundation interface").disabled, true, "the first type waits for the Ground Walls");
  d.answer({ id: "bsg_AAAAAAAAAAAA", interfaces: [], ground: GROUND, unreadable: null });
  assert.strictEqual(d.button("Add foundation interface").disabled, false);
  assert.deepStrictEqual(d.helps(), ["This Segment has 184.2 m² of Ground floor and no foundation interface."]);
  assert.ok(d.button("Add foundation interface"));

  var none = dialog();
  none.answer({ id: "bsg_AAAAAAAAAAAA", interfaces: [], unreadable: null,
    ground: { face_count: 0, floor_count: 0, floor_area_m2: 0, wall_count: 0 } });
  assert.deepStrictEqual(none.helps(), ["No Face in this Segment is Ground."]);
});

test("the first interface is a Heated basement where a Wall is Ground, else a Slab on grade; each asks again",
  function () {
    var d = dialog();
    d.answer({ id: "bsg_AAAAAAAAAAAA", interfaces: [], ground: GROUND, unreadable: null });
    d.click("Add foundation interface");
    assert.strictEqual(d.select("Heated basement type").value, "heated_basement");
    assert.deepStrictEqual(plain(d.asked()[1].params.types), ["heated_basement"]);
    assert.strictEqual(d.input("Heated basement floor area").getAttribute("placeholder"), "Working out");

    var slab = dialog();
    slab.answer({ id: "bsg_AAAAAAAAAAAA", interfaces: [], unreadable: null,
      ground: { face_count: 1, floor_count: 1, floor_area_m2: 40, wall_count: 0 } });
    slab.click("Add foundation interface");
    assert.ok(slab.select("Slab on grade type"));
  });

test("a blank value shows the Model's number and saves as null; a typed one is entered", function () {
  var d = dialog({ interfaces: [{ type: "heated_basement", values: { floor_area_m2: null, floor_u_w_m2k: null,
    exposed_perimeter_m: 41.5, depth_below_grade_m: null, wall_u_w_m2k: null } }] });
  d.answer({ id: "bsg_AAAAAAAAAAAA", ground: GROUND, unreadable: null,
    interfaces: [found("heated_basement", BASEMENT, { wall_thicknesses_m: [0.3, 0.36] })] });
  var area = d.input("Heated basement floor area");
  assert.deepStrictEqual([area.value, area.getAttribute("placeholder")], ["", "169.5"]);
  assert.strictEqual(d.input("Heated basement exposed perimeter").value, "41.5");
  assert.deepStrictEqual(d.helps(), ["From 3 Ground floors in 2 Zones. Measured to the inside of the basement " +
    "walls, 0.3 m and 0.36 m thick."]);
  d.type("Heated basement mean depth below grade", "2.75");
  assert.strictEqual(d.settings.sections[0].changed, true);
  assert.deepStrictEqual(plain(d.settings.sections[0].spec.collect(d.settings.sections[0].draft)), { interfaces: [{
    type: "heated_basement", values: { floor_area_m2: null, floor_u_w_m2k: null, exposed_perimeter_m: 41.5,
      depth_below_grade_m: 2.75, wall_u_w_m2k: null } }] });
  assert.strictEqual(d.input("Heated basement floor area").getAttribute("placeholder"), "169.5",
    "receiving and typing never write a suggestion into the draft");
});

test("a value the Model cannot give reads Enter with its reason; a defaulted one shows its default", function () {
  var d = dialog({ interfaces: [{ type: "suspended_floor", values: { floor_area_m2: null, floor_u_w_m2k: null,
    exposed_perimeter_m: null, crawlspace_wall_height_m: null, crawlspace_wall_u_w_m2k: null,
    crawlspace_floor_u_w_m2k: null, vent_opening_m2: null } }] });
  var no = "No Face in this Segment is a Ground floor.";
  d.answer({ id: "bsg_AAAAAAAAAAAA", ground: GROUND, unreadable: null, interfaces: [found("suspended_floor",
    { floor_area_m2: null, floor_u_w_m2k: null, exposed_perimeter_m: null, crawlspace_wall_height_m: null,
      crawlspace_wall_u_w_m2k: null, crawlspace_floor_u_w_m2k: null, vent_opening_m2: null },
    { floor_count: 0, zone_ids: [], reasons: { floor_area_m2: no, floor_u_w_m2k: no, exposed_perimeter_m: no,
      crawlspace_wall_height_m: "PH-Composer does not read the crawlspace wall height above grade from the Model.",
      crawlspace_wall_u_w_m2k: "PH-Composer does not read the crawlspace wall U-value from the Model.",
      crawlspace_floor_u_w_m2k: "PH-Composer does not read the crawlspace floor U-value from the Model.",
      vent_opening_m2: "PH-Composer does not read the crawlspace vent openings from the Model." } })] });
  assert.deepStrictEqual(["floor area", "crawlspace wall height above grade", "crawlspace floor U-value",
    "crawlspace vent openings"].map(function (label) {
    return d.input("Suspended floor " + label).getAttribute("placeholder");
  }), ["Enter", "Enter", "5.678", "0"]);
  assert.deepStrictEqual(d.helps(), [no + " PH-Composer does not read the crawlspace wall height above grade from " +
    "the Model. PH-Composer does not read the crawlspace wall U-value from the Model."]);
  d.type("Suspended floor crawlspace wall height above grade", "0.6");
  assert.doesNotMatch(d.helps()[0], /wall height/, "a typed value needs no reason");
});

test("a refused read shows its reason in place of the help line, and typed values stay editable", function () {
  var d = dialog({ interfaces: [{ type: "slab_on_grade", values: { floor_area_m2: null, floor_u_w_m2k: null,
    exposed_perimeter_m: null } }] });
  assert.strictEqual(d.input("Slab on grade floor U-value").getAttribute("placeholder"), "Working out");
  assert.strictEqual(d.input("Slab on grade floor U-value").disabled, false, "editable while the read runs");
  d.answer(null, null, { status: "refused", code: "session.busy", message: "SketchUp is busy." });
  assert.deepStrictEqual(d.helps(), ["SketchUp is busy."]);
  assert.strictEqual(d.input("Slab on grade floor U-value").getAttribute("placeholder"), "Enter");
});

test("values show and read in the unit preference's units", function () {
  var d = dialog({ interfaces: [{ type: "slab_on_grade", values: { floor_area_m2: null, floor_u_w_m2k: null,
    exposed_perimeter_m: null } }] }, "IP");
  d.answer({ id: "bsg_AAAAAAAAAAAA", ground: GROUND, unreadable: null,
    interfaces: [found("slab_on_grade",
      { floor_area_m2: 92.903, floor_u_w_m2k: 0.5678, exposed_perimeter_m: 30.48 })] });
  assert.deepStrictEqual(["floor area", "floor U-value", "exposed perimeter"].map(function (label) {
    var input = d.input("Slab on grade " + label);
    var unit = input.parentNode.querySelector(".phc-segment-settings-unit").textContent;
    return [input.getAttribute("placeholder"), unit];
  }), [["1000", "ft²"], ["0.1", "Btu/(h ft² °F)"], ["100", "ft"]]);
  d.type("Slab on grade exposed perimeter", "100");
  var draft = d.settings.sections[0].draft;
  assert.ok(Math.abs(draft.interfaces[0].values.exposed_perimeter_m - 30.48) < 1e-9, "100 ft is stored as 30.48 m");
  d.type("Slab on grade floor area", "-3");
  assert.strictEqual(d.save().disabled, true);
  assert.match(d.status(), /Foundation: Enter the Slab on grade floor area as a number above 0, or leave it blank\./);
});

test("a change of type keeps area, floor U-value and perimeter and clears the rest", function () {
  var d = dialog({ interfaces: [{ type: "heated_basement", values: { floor_area_m2: 80, floor_u_w_m2k: null,
    exposed_perimeter_m: 36, depth_below_grade_m: 2.5, wall_u_w_m2k: 0.2 } }] });
  d.answer({ id: "bsg_AAAAAAAAAAAA", ground: GROUND, unreadable: null,
    interfaces: [found("heated_basement", BASEMENT)] });
  d.choose("Heated basement type", "suspended_floor");
  var entry = d.settings.sections[0].draft.interfaces[0];
  assert.deepStrictEqual(plain(entry), { type: "suspended_floor", values: { floor_area_m2: 80, floor_u_w_m2k: null,
    exposed_perimeter_m: 36, crawlspace_wall_height_m: null, crawlspace_wall_u_w_m2k: null,
    crawlspace_floor_u_w_m2k: null, vent_opening_m2: null } });
  assert.deepStrictEqual(plain(d.asked()[d.asked().length - 1].params.types), ["suspended_floor"]);
  assert.strictEqual(d.input("Suspended floor floor area").value, "80");
});

test("three interfaces disable the add button with the reason; Remove takes one out", function () {
  var blank = function (type, keys) {
    var values = {}; keys.forEach(function (key) { values[key] = null; }); return { type: type, values: values };
  };
  var d = dialog({ interfaces: [blank("slab_on_grade", ["floor_area_m2", "floor_u_w_m2k", "exposed_perimeter_m"]),
    blank("slab_on_grade", ["floor_area_m2", "floor_u_w_m2k", "exposed_perimeter_m"]),
    blank("slab_on_grade", ["floor_area_m2", "floor_u_w_m2k", "exposed_perimeter_m"])] });
  assert.strictEqual(d.button("Add foundation interface").disabled, true);
  var why = d.button("Why Add foundation interface is unavailable");
  assert.ok(why);
  assert.match(text(why.parentNode), /METr takes up to three foundation interfaces\./);
  d.click("Remove Slab on grade 2");
  assert.strictEqual(d.settings.sections[0].draft.interfaces.length, 2);
  assert.strictEqual(d.button("Add foundation interface").disabled, false);
  assert.strictEqual(d.button("Why Add foundation interface is unavailable"), null);
  assert.deepStrictEqual(plain(d.asked()[d.asked().length - 1].params.types), ["slab_on_grade", "slab_on_grade"]);
});

test("an answer to an earlier question is never shown once a later one is asked", function () {
  var d = dialog();
  var first = d.asked()[0];
  d.answer({ id: "bsg_AAAAAAAAAAAA", interfaces: [], ground: GROUND, unreadable: null }, first);
  d.click("Add foundation interface");
  var second = d.asked()[1];
  d.choose("Heated basement type", "slab_on_grade");
  d.answer({ id: "bsg_AAAAAAAAAAAA", ground: GROUND, unreadable: null,
    interfaces: [found("heated_basement", BASEMENT)] }, second);
  assert.strictEqual(d.input("Slab on grade floor area").getAttribute("placeholder"), "Working out",
    "the Heated basement's answer is not shown against the Slab on grade");
  assert.strictEqual(d.settings.sections[0].context.foundation.answer.interfaces.length, 0,
    "the earlier answer was never taken");
  d.answer({ id: "bsg_AAAAAAAAAAAA", ground: GROUND, unreadable: null, interfaces: [found("slab_on_grade",
    { floor_area_m2: 184.2, floor_u_w_m2k: 0.3, exposed_perimeter_m: 60 })] });
  assert.strictEqual(d.input("Slab on grade floor area").getAttribute("placeholder"), "184.2");
});

test("closing the dialog with a question open forgets it, and a late answer changes nothing", function () {
  var d = dialog();
  var channel = d.settings.queries[0];
  assert.strictEqual(channel.busy(), true);
  d.settings.dispose();
  assert.strictEqual(channel.busy(), false, "the dialog reset the section's channel");
  assert.doesNotThrow(function () {
    d.answer({ id: "bsg_AAAAAAAAAAAA", interfaces: [], ground: GROUND, unreadable: null });
  });
  assert.strictEqual(d.settings.active(), false);
});

test("a stored payload the section cannot read is kept as stored and asks nothing", function () {
  var slab = { floor_area_m2: null, floor_u_w_m2k: null, exposed_perimeter_m: null };
  [[{ interfaces: [{ type: "unheated_basement", values: {} }] }, 1, "an unknown type"],
    [{ interfaces: [{ type: "slab_on_grade", values: Object.assign({ depth_below_grade_m: 2 }, slab) }] }, 1,
      "a value the type does not take"],
    [{ interfaces: [{ type: "slab_on_grade", values: { floor_area_m2: 40 } }] }, 1, "a missing value"],
    [{ interfaces: [], note: "x" }, 1, "an unknown field"],
    [{ interfaces: [{ type: "slab_on_grade", values: slab }] }, 2, "a newer schema version"]].forEach(function (row) {
    var d = dialog(row[0], "SI", row[1]);
    assert.match(text(d.root), /These settings cannot be read, so they are kept as stored/, row[2]);
    assert.strictEqual(d.asked().length, 0, row[2]);
    assert.strictEqual(d.save().disabled, false, "the other sections still save: " + row[2]);
    assert.strictEqual(d.settings.sections[0].changed, false, row[2]);
  });
});
