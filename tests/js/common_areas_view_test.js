"use strict";

/* The Zones / Common areas view, driven through its registered hooks with a stub host: which Spaces show under which
   Zones, why a Zone's Spaces do not count, amber rows, cells in the user's units, a typed number and a type sent as
   one assign each, and checked Spaces given a type and a sensor together in one request. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

var SECTION = "ph_composer.programs.common_areas";
var ASSIGN = "ph_composer.programs.common_areas.assign";
var SESSION = "session-a";

function space(id, path, zonePath, values, extra) {
  var stored = Object.assign({ type: null, occupancy_sensor: false, hours_per_day: null, days_per_year: null,
    lighting_w_m2: null, plug_loads_kwh_m2: null }, values || {});
  return Object.assign({ space_id: id, reference: { space_id: id, entity_path: path }, number: id.slice(-1),
    name: "Space " + id.slice(-1), zone_id: "zon_" + zonePath[0], zone_path: zonePath, zone_name: "Zone",
    building_segment_id: "bsg_AAAAAAAAAAAA", method: "multifamily", in_dwelling: false, icfa_m2: 40,
    values: stored,
    defaults: stored.type ? { hours_per_day: 24, days_per_year: 365, lighting_w_m2: 5.381955, plug_loads_kwh_m2: 0 } :
      { hours_per_day: null, days_per_year: null, lighting_w_m2: null, plug_loads_kwh_m2: null },
    stored: true, extension_status: "current", counted: Boolean(stored.type), lighting_kwh: stored.type ? 1885.8 : null,
    plug_loads_kwh: stored.type ? 0 : null, missing: [] }, extra || {});
}

var SPACES = [
  space("spc_A", [1, 10], [1], { type: "indoor_corridor", occupancy_sensor: true }),
  space("spc_B", [1, 11], [1]),
  space("spc_C", [2, 10], [2], { type: "common_laundry" }, { in_dwelling: true, counted: false, lighting_kwh: null,
    plug_loads_kwh: null }),
  space("spc_D", [2, 11], [2], {}, { in_dwelling: true })
];
var ZONES = [
  { zone_id: "zon_1", zone_path: [1], building_segment_id: "bsg_AAAAAAAAAAAA", status: "counted", icfa_m2: 80,
    lighting_kwh: 1885.8, plug_loads_kwh: 0, missing: [] },
  { zone_id: "zon_2", zone_path: [2], building_segment_id: "bsg_AAAAAAAAAAAA", status: "in_dwelling", icfa_m2: 80,
    lighting_kwh: 0, plug_loads_kwh: 0, missing: [] }
];
var SEGMENTS = [{ id: "bsg_AAAAAAAAAAAA", method: "multifamily", icfa_m2: 80, lighting_kwh: 12345.6,
  plug_loads_kwh: 0, missing: [] }];

function harness(unitSystem) {
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl,
    innerWidth: 1280, innerHeight: 800, setTimeout: setTimeout, clearTimeout: clearTimeout
  };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["panel", "unit_preferences", "features/programs/common_areas_view"]);
  modules.unit_preferences.replace({ unit_system: unitSystem || "SI",
    number_format: { decimal: ".", locale: "en-US" } });
  modules.panel.repaint = function () {};
  modules.panel.notify = function () {};
  var view = modules["features/programs/common_areas_view"], sent = [], refused = [];
  var host = { session: SESSION, gated: {}, draftReason: function () { return null; },
    refuse: function (reason) { refused.push(reason); },
    send: function (type, payload) { sent.push({ type: type, payload: payload }); } };
  var vs = view.create(host);
  var sections = {};
  sections[SECTION] = { status: "completed", value: { spaces: SPACES, zones: ZONES, building_segments: SEGMENTS } };
  var state = { revision: 7, sections: sections, ui: { queryResults: {} } };
  view.consume(vs, state);
  function zoneRow(path) {
    var row = { key: JSON.stringify(["Zone", path]), parent: null,
      record: { id: "zon_" + path[0], name: "Zone " + path[0], zone: { reference: { zone_path: path } } } };
    view.zoneRecord(vs, row.record);
    return row;
  }
  var zones = [zoneRow([1]), zoneRow([2])];
  var rows = zones.reduce(function (all, row) { return all.concat([row], view.children(vs, row)); }, []);
  view.prepare(vs, rows);
  function cell(row, field) {
    var td = context.document.createElement("td");
    var drawn = view.cell(vs, td, row, field);
    return { td: td, drawn: drawn, input: td.children[0] };
  }
  return { context: context, view: view, vs: vs, rows: rows, zones: zones, sent: sent, refused: refused, cell: cell,
    space: function (id) { return rows.filter(function (row) { return row.record.id === id; })[0]; } };
}

function assigns(h) {
  return h.sent.filter(function (entry) { return entry.payload.name === ASSIGN; }).map(function (entry) {
    return JSON.parse(JSON.stringify(entry.payload.params));
  });
}

test("a counted Zone lists its Spaces; a Dwelling's Zone says why and lists only a typed Space, amber", function () {
  var h = harness();
  assert.deepStrictEqual(h.rows.map(function (row) { return row.record.id; }),
    ["zon_1", "spc_A", "spc_B", "zon_2", "spc_C"]);
  assert.strictEqual(h.view.rowFlagged(h.vs, h.space("spc_B")), true, "a counted Space with no type");
  assert.strictEqual(h.view.rowFlagged(h.vs, h.space("spc_A")), false);
  assert.strictEqual(h.view.rowFlagged(h.vs, h.space("spc_C")), true, "a typed Space in a Dwelling");
  assert.match(h.view.zoneMarker(h.vs, h.space("spc_C")).tooltip, /counts as part of the Dwelling/);
  var status = h.cell(h.zones[1], "type");
  assert.strictEqual(status.input.textContent, "In a Dwelling");
  assert.strictEqual(h.cell(h.zones[0], "type").drawn, false, "a counted Zone's row has no status");
  assert.strictEqual(h.view.value(h.vs, h.zones[0], "lighting_kwh"), "1886");
  assert.strictEqual(h.view.value(h.vs, h.zones[1], "lighting_kwh"), "", "no sums where nothing counts");
  assert.deepStrictEqual(JSON.parse(JSON.stringify(h.view.segmentSums(h.vs, { segment: { id: "bsg_AAAAAAAAAAAA" } }))),
    { icfa_m2: "80", lighting_kwh: "12,346", plug_loads_kwh: "0" });
  assert.strictEqual(h.view.count(h.vs), "1 common area");
});

test("a blank number shows what it follows in the user's units; a typed one is sent in SI", function () {
  var h = harness("IP");
  var lighting = h.cell(h.space("spc_A"), "lighting_w_m2").input;
  assert.strictEqual(lighting.value, "");
  assert.strictEqual(lighting.getAttribute("placeholder"), "0.5", "N-7's 0.5 W/ft²");
  var columns = h.view.columns(h.vs, { system: "IP" }).map(function (column) { return column[1]; });
  assert.ok(columns.indexOf("Lighting power W/ft²") >= 0 && columns.indexOf("Plug loads kWh/ft²") >= 0, columns);
  lighting.value = "0.4";
  lighting.listeners.input({});
  lighting.listeners.change({});
  var sent = assigns(h);
  assert.strictEqual(sent.length, 1);
  assert.deepStrictEqual(sent[0].spaces, [{ space_id: "spc_A", entity_path: [1, 10] }]);
  assert.ok(Math.abs(sent[0].values.lighting_w_m2 - 0.4 / 0.09290304) < 1e-6);

  var hours = harness().cell(harness().space("spc_A"), "hours_per_day");
  assert.strictEqual(hours.input.getAttribute("placeholder"), "24");
});

test("a number out of range is refused and restored; an untyped Space shows no numbers", function () {
  var h = harness();
  var hours = h.cell(h.space("spc_A"), "hours_per_day").input;
  hours.value = "30";
  hours.listeners.input({});
  hours.listeners.change({});
  assert.deepStrictEqual(assigns(h), []);
  assert.match(h.refused[0], /hours a day as a number of 0 or more and at most 24/);
  assert.strictEqual(hours.value, "");
  assert.strictEqual(h.cell(h.space("spc_B"), "hours_per_day").drawn, false);
});

test("the type cell sets one Space's type; None clears it", function () {
  var h = harness();
  var type = h.cell(h.space("spc_B"), "type").input;
  assert.strictEqual(type.value, "__none");
  type.value = "common_mail";
  type.listeners.change({});
  assert.deepStrictEqual(assigns(h)[0].values, { type: "common_mail" });
});

test("checked Spaces take a type and the sensor choice together, in one request", function () {
  var h = harness();
  var check = h.view.check(h.vs, { visible: h.rows });
  check.toggle(h.zones[0]);
  assert.strictEqual(check.state(h.zones[0]), true, "a Zone's box checks its Spaces");
  assert.deepStrictEqual(JSON.parse(JSON.stringify(h.view.checkedZones(h.vs))), [h.zones[0].key]);
  var overview = h.context.document.createElement("div");
  var bar = h.view.selectionBar(h.vs, overview);
  var selects = bar.root.querySelectorAll("select");
  assert.strictEqual(selects[0].value, "__mixed", "the two Spaces' types differ");
  selects[1].value = "yes";
  selects[0].value = "indoor_corridor";
  selects[0].listeners.change({});
  var sent = assigns(h);
  assert.strictEqual(sent.length, 1);
  assert.deepStrictEqual(sent[0], { spaces: [{ space_id: "spc_A", entity_path: [1, 10] },
    { space_id: "spc_B", entity_path: [1, 11] }], values: { type: "indoor_corridor", occupancy_sensor: true } });
});
