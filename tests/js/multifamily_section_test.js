"use strict";

/* The Lighting and plug loads section of the Building Segment settings dialog, driven through Zones' real dialog
   (features/zones/segment_settings.js), so its query channel and `receive` hook are the dialog's own: each method,
   a non-residential Segment, blank, typed and missing results, the two lists, units, a late answer, a dialog closed
   while one is open, a payload it cannot read, and the copied list. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

var NAMESPACE = "ph_composer.programs.multifamily_loads";
var GET = "ph_composer.programs.multifamily_loads.get";
var CERTIFICATION = "ph_composer.certification.segment";
var SESSION = "session-a";
var opened = [];
test.afterEach(function () { opened.splice(0).forEach(function (api) { api.settings.dispose(); }); });

var DEFAULTS = { method: null, interior_high_efficacy: null, exterior_high_efficacy: 1.0, garage_lighting: false,
  garage_high_efficacy: 1.0, elevators: null, areas: [], other_loads: [],
  typed_kwh: { interior_lighting: null, exterior_lighting: null, garage_lighting: null, plug_loads: null,
    plug_loads_outside: null },
  typed_source: null, workbook_version: null };

function settings(values) { return Object.assign(JSON.parse(JSON.stringify(DEFAULTS)), values || {}); }

function result(kwh, parts, missing) {
  return { kwh: kwh === null ? null : Math.round(kwh), calculated_kwh: kwh, typed_kwh: null,
    source: kwh === null ? null : "calculated", parts: parts, missing: missing || [] };
}

function answer(extra) {
  return Object.assign({ id: "bsg_AAAAAAAAAAAA", name: "Apartments", category: "residential", settings: settings(),
    stored: false, extension_status: null, applies: true, method: "multifamily", automatic_method: "multifamily",
    method_reason: "Automatic: its Dwellings hold 8 units.", units: 8, dwellings: [],
    interior_high_efficacy: 0.9, elevator_kwh: 0,
    results: {
      interior_lighting: result(28800.4, [{ part: "dwellings", kwh: 18400 }, { part: "common_areas", kwh: 9300.4 },
        { part: "elevator_cabs", kwh: 1100 }]),
      exterior_lighting: result(950, [{ part: "dwellings", kwh: 950 }, { part: "outdoor_areas", kwh: 0 }]),
      garage_lighting: result(0, [{ part: "garage", kwh: 0 }]),
      plug_loads: result(null, [{ part: "dwellings", kwh: 21000 }, { part: "common_areas", kwh: 0 },
        { part: "elevators", kwh: null }, { part: "other_loads", kwh: 0 }],
      ["ENERGY STAR gives no elevator energy for 8 units on 9 stories; enter it."]),
      plug_loads_outside: result(0, [{ part: "other_loads", kwh: 0 }])
    },
    workbook: { tabs: [], results: [], differences: [], text: "Dwelling Units\nUnit method\tMultifamily" } },
  extra || {});
}

function dialog(payload, options) {
  options = options || {};
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl,
    innerWidth: 1280, innerHeight: 800, setTimeout: setTimeout, clearTimeout: clearTimeout,
    navigator: { clipboard: null }
  };
  context.window = context;
  dom.attachEvents(context);
  var copied = [];
  context.document.execCommand = function (name) {
    var field = context.document.body.querySelector("textarea");
    copied.push([name, field && field.value]);
    return true;
  };
  var modules = panelSource.start(context, ["panel", "features/zones/segment_settings",
    "features/programs/multifamily_section", "unit_preferences"]);
  modules.unit_preferences.replace({ unit_system: options.unitSystem || "SI",
    number_format: { decimal: ".", locale: "en-US" } });
  var notices = [];
  modules.panel.notify = function (message, tone) { notices.push([message, tone]); };
  var sent = [], results = {};
  var settingsDialog = new modules["features/zones/segment_settings"](SESSION, function (type, message) {
    sent.push({ type: type, payload: message });
  }, function () {});
  var data = {};
  if (payload !== undefined) {
    data[NAMESPACE] = { schema_version: options.schemaVersion || 1, payload: payload, references: [],
      export_relevance: "required" };
  }
  if (options.category) {
    data[CERTIFICATION] = { schema_version: 1, payload: { category: options.category }, references: [],
      export_relevance: "required" };
  }
  var segment = { id: "bsg_AAAAAAAAAAAA", values: { name: "Apartments", colour: "#AABBCC" }, extension_data: data };
  var choices = { building_segments: [segment], default_segment_id: segment.id };
  function state() { return { revision: 4, ui: { queryResults: Object.assign({}, results) } }; }
  settingsDialog.consume(state(), choices);
  settingsDialog.open(segment, 6);
  var root = context.document.querySelector("[data-namespace='" + NAMESPACE + "']");
  var api = {
    settings: settingsDialog, sent: sent, root: root, copied: copied, notices: notices,
    asked: function () {
      return sent.filter(function (entry) { return entry.type === "query.invoke" && entry.payload.name === GET; })
        .map(function (entry) { return entry.payload; });
    },
    answer: function (value, request, refusal) {
      var asked = request || api.asked()[api.asked().length - 1];
      results[asked.request_id] = { request_id: asked.request_id, session: SESSION,
        outcome: refusal || { status: "completed", value: value, revision: 4 } };
      settingsDialog.consume(state(), choices);
    },
    input: function (name) { return find(root, "input", name); },
    select: function (name) { return find(root, "select", name); },
    button: function (name) { return find(root, "button", name); },
    helps: function () {
      return Array.prototype.map.call(root.querySelectorAll(".phc-zone-option-help"), function (node) {
        return node.textContent;
      });
    },
    parts: function () {
      return Array.prototype.map.call(root.querySelectorAll(".phc-multifamily-parts"), function (node) {
        return node.textContent;
      });
    },
    status: function () { return root.querySelector(".phc-multifamily-status").textContent; },
    type: function (name, text) { var input = api.input(name); input.value = text; input.listeners.input({}); },
    choose: function (name, value) {
      var select = api.select(name); select.value = value; select.listeners.change({});
    },
    click: function (name) { api.button(name).listeners.click({}); },
    formStatus: function () { return context.document.querySelector(".phc-form-status").textContent; },
    save: function () { return context.document.querySelector(".phc-dialog-actions").querySelectorAll("button")[1]; },
    saved: function () {
      api.save().listeners.click({});
      var request = sent.filter(function (entry) {
        return entry.payload.name === "ph_composer.zones.save_segment_settings";
      });
      return plain(request[request.length - 1].payload.params.extension_payloads);
    }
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

function plain(value) { return JSON.parse(JSON.stringify(value)); }

test("Automatic on more than one unit shows the Multifamily inputs; the results follow the calculation", function () {
  var d = dialog();
  assert.deepStrictEqual(plain(d.asked().map(function (asked) { return asked.params; })),
    [{ id: "bsg_AAAAAAAAAAAA" }], "asked once on open");
  assert.strictEqual(d.select("Method").value, "");
  assert.deepStrictEqual(d.helps(), ["Working out the Dwellings' units."]);
  assert.strictEqual(d.input("Interior lighting"), null, "the inputs wait for the method");
  d.answer(answer());
  assert.strictEqual(d.helps()[0], "Automatic: its Dwellings hold 8 units.");
  assert.strictEqual(d.input("Interior high-efficacy fixtures").getAttribute("placeholder"), "90");
  assert.strictEqual(d.input("Exterior high-efficacy fixtures").value, "100");
  assert.strictEqual(d.input("Interior lighting").value, "");
  assert.strictEqual(d.input("Interior lighting").getAttribute("placeholder"), "28,800");
  assert.strictEqual(d.input("Plug loads").getAttribute("placeholder"), "Enter", "a result with a missing part");
  assert.deepStrictEqual(d.parts(), [
    "Dwellings 18,400, common areas 9300, elevator cabs 1100.",
    "Dwellings 950, outdoor areas 0.",
    "Not included.",
    "Dwellings 21,000, common areas 0, elevators ?, other loads 0. ENERGY STAR gives no elevator energy for 8 " +
      "units on 9 stories; enter it.",
    "Other loads 0."
  ]);
  assert.strictEqual(d.status(), "In kWh a year, for the saved settings. A blank result follows the calculation.");
  assert.strictEqual(d.input("Source of typed results").parentNode.hidden, true);
  assert.strictEqual(d.button("Copy for the workbook").disabled, false);
  assert.strictEqual(d.save().disabled, false);
  assert.deepStrictEqual(d.saved(), {}, "a section left alone keeps its stored payload");
});

test("Single-family, chosen or Automatic on one unit, shows the method and why; a chosen method saves", function () {
  var one = dialog();
  one.answer(answer({ method: "single_family", automatic_method: "single_family", units: 1, results: null,
    workbook: null,
    method_reason: "Automatic: its Dwellings hold one unit." }));
  assert.deepStrictEqual(one.helps(), ["Automatic: its Dwellings hold one unit. Each Zone exports the Phius " +
    "single-family lighting and plug load devices of its Equipment Set."]);
  assert.strictEqual(one.input("Interior lighting"), null);
  one.choose("Method", "multifamily");
  assert.ok(one.input("Interior lighting"), "choosing Multifamily shows its inputs");
  assert.strictEqual(one.status(), "Save to update the results.");
  assert.strictEqual(one.button("Copy for the workbook").disabled, true);
  assert.deepStrictEqual(plain(one.saved()[NAMESPACE].method), "multifamily");

  var chosen = dialog(settings({ method: "single_family" }));
  chosen.answer(answer({ method: "single_family", results: null, workbook: null,
    settings: settings({ method: "single_family" }) }));
  assert.deepStrictEqual(chosen.helps(), ["Each Zone exports the Phius single-family lighting and plug load devices " +
    "of its Equipment Set."]);
});

test("a non-residential Segment shows one line", function () {
  var d = dialog(undefined, { category: "non_residential" });
  d.answer(answer({ category: "non_residential", applies: false, method: null, automatic_method: null, results: null,
    workbook: null }));
  assert.deepStrictEqual(d.helps(), ["For residential Building Segments."]);
  assert.strictEqual(d.select("Method"), null);
});

test("a typed result replaces the calculation, asks for its source and saves; bad text holds Save", function () {
  var d = dialog();
  d.answer(answer());
  d.type("Exterior lighting", "1,200");
  assert.strictEqual(d.input("Source of typed results").parentNode.hidden, false);
  assert.strictEqual(d.status(), "Save to update the results.");
  assert.strictEqual(d.button("Copy for the workbook").disabled, true, "the list is for the saved settings");
  d.type("Source of typed results", "  Workbook v24.0.2 ");
  d.type("Plug loads", "lots");
  assert.strictEqual(d.save().disabled, true);
  assert.match(d.formStatus(), /Lighting and plug loads: Enter plug loads as a number of 0 or more, or leave it blank/);
  d.type("Plug loads", "");
  d.type("Workbook submitted", "v24.0.2");
  var saved = d.saved()[NAMESPACE];
  assert.strictEqual(saved.typed_kwh.exterior_lighting, 1200);
  assert.strictEqual(saved.typed_kwh.plug_loads, null);
  assert.strictEqual(saved.typed_source, "Workbook v24.0.2");
  assert.strictEqual(saved.workbook_version, "v24.0.2");
  assert.deepStrictEqual(Object.keys(saved), Object.keys(DEFAULTS), "the whole payload");
});

test("areas and other loads add and remove; an area is in the user's units", function () {
  var d = dialog(undefined, { unitSystem: "IP" });
  d.answer(answer());
  d.click("Add area");
  assert.strictEqual(d.select("Area 1 type").value, "outdoor_walkway");
  d.type("Area 1 name", "Entry walk");
  d.type("Area 1 area", "452.1");
  assert.match(text(find(d.root, "input", "Area 1 area").parentNode), /ft²/, "the area's unit is ft²");
  d.click("Add area");
  d.choose("Area 2 type", "elevator_cab");
  d.type("Area 2 area", "60");
  d.click("Remove Area 1");
  d.click("Add load");
  d.type("Other load 1 name", "Pool pump");
  d.type("Other load 1 energy", "2400");
  find(d.root, "input", "Other load 1 in conditioned space").checked = false;
  find(d.root, "input", "Other load 1 in conditioned space").listeners.change({});
  d.type("Other load 1 source", "Datasheet");
  d.click("Add load");
  assert.strictEqual(d.save().disabled, true, "a new load's kWh is required");
  d.click("Remove Other load 2");
  var saved = d.saved()[NAMESPACE];
  assert.strictEqual(saved.areas.length, 1);
  assert.strictEqual(saved.areas[0].type, "elevator_cab");
  assert.ok(Math.abs(saved.areas[0].area_m2 - 60 * 0.09290304) < 1e-6, "ft² read back as m²");
  assert.deepStrictEqual(plain(saved.other_loads), [{ name: "Pool pump", annual_kwh: 2400,
    in_conditioned_space: false, source: "Datasheet" }]);
});

test("the fixtures read as percent, garage lighting and elevators show their own fields", function () {
  var d = dialog(settings({ interior_high_efficacy: 0.75, areas: [{ type: "open_parking", name: "Lot",
    area_m2: 500 }] }));
  d.answer(answer({ settings: settings({ interior_high_efficacy: 0.75, areas: [{ type: "open_parking", name: "Lot",
    area_m2: 500 }] }) }));
  assert.strictEqual(d.input("Interior high-efficacy fixtures").value, "75");
  assert.strictEqual(d.input("Area 1 area").value, "500");
  d.choose("Garage lighting", "yes");
  d.type("Garage high-efficacy fixtures", "80");
  d.choose("Elevators", "yes");
  assert.strictEqual(d.input("Elevator energy").getAttribute("placeholder"), "0");
  d.type("Stories served", "2.5");
  assert.strictEqual(d.save().disabled, true);
  d.type("Stories served", "9");
  d.type("Interior high-efficacy fixtures", "");
  var saved = d.saved()[NAMESPACE];
  assert.strictEqual(saved.garage_lighting, true);
  assert.strictEqual(saved.garage_high_efficacy, 0.8);
  assert.deepStrictEqual(plain(saved.elevators), { stories_served: 9, annual_kwh: null });
  assert.strictEqual(saved.interior_high_efficacy, null);
});

test("an answer to a question no longer open is ignored; a refusal says why", function () {
  var d = dialog();
  var first = d.asked()[0];
  d.settings.close();
  d.answer(answer(), first);
  assert.strictEqual(d.settings.active(), false, "closing forgets the question");

  var refused = dialog();
  refused.answer(null, null, { status: "refused", code: "target.not_found", message: "There is no such Segment." });
  assert.deepStrictEqual(refused.helps(), ["There is no such Segment."]);
});

test("a dialog disposed while its question is open sends nothing more", function () {
  var d = dialog();
  var before = d.sent.length;
  d.settings.dispose();
  d.answer(answer());
  assert.strictEqual(d.sent.length, before);
});

test("a payload it cannot read, or of another version, is kept as stored", function () {
  var odd = dialog({ method: "multifamily", extra: true });
  assert.strictEqual(odd.select("Method"), null);
  assert.match(text(odd.root), /kept as stored/);
  var newer = dialog(settings(), { schemaVersion: 2 });
  assert.strictEqual(newer.select("Method"), null);
  assert.deepStrictEqual(newer.saved(), {});
});

test("any edit marks the results and the list as not the saved settings'", function () {
  var stored = settings({ areas: [{ type: "open_parking", name: "Lot", area_m2: 500 }] });
  var d = dialog(stored);
  d.answer(answer({ settings: stored }));
  assert.strictEqual(d.button("Copy for the workbook").disabled, false);
  d.choose("Area 1 type", "elevator_cab");
  assert.strictEqual(d.status(), "Save to update the results.");
  assert.strictEqual(d.button("Copy for the workbook").disabled, true);
  d.choose("Area 1 type", "open_parking");
  assert.strictEqual(d.button("Copy for the workbook").disabled, false, "back to the saved settings");
});

test("garage lighting switched off with its share cleared saves the saved share", function () {
  var d = dialog(settings({ garage_lighting: true, garage_high_efficacy: 0.6 }));
  d.answer(answer({ settings: settings({ garage_lighting: true, garage_high_efficacy: 0.6 }) }));
  d.type("Garage high-efficacy fixtures", "");
  assert.strictEqual(d.save().disabled, true);
  d.choose("Garage lighting", "no");
  assert.strictEqual(d.save().disabled, false);
  var saved = d.saved()[NAMESPACE];
  assert.strictEqual(saved.garage_lighting, false);
  assert.strictEqual(saved.garage_high_efficacy, 0.6);
});

test("Copy for the workbook copies Ruby's list within the click", function () {
  var d = dialog();
  d.answer(answer());
  d.click("Copy for the workbook");
  assert.deepStrictEqual(d.copied, [["copy", "Dwelling Units\nUnit method\tMultifamily"]]);
  assert.deepStrictEqual(d.notices, [["Copied the values for the Phius workbook.", "success"]]);
});
