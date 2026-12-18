"use strict";

/* Deterministic hidden-view DOM paint guardrails for #898.
   Ratchets record the current paint baseline so new regressions fail CI immediately;
   tighten each upper bound in the PR that resolves its corresponding item. */

var assert = require("assert");
var test = require("node:test");
var dom = require("./support/dom_stub");
var source = require("./support/panel_source");

function buildEnv() {
  var doc = dom.buildDocument(source.markup("index.html"));
  var context = {
    document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800,
    setTimeout: setTimeout, clearTimeout: clearTimeout
  };
  context.window = context;
  dom.attachEvents(context);
  return { doc: doc, context: context };
}

test("Windows Library adapter categories reference churn triggers list rebuild (ratchet for #898)", function () {
  var env = buildEnv();
  var modules = source.start(env.context, ["library/sidebar", "features/windows/library"]);
  var Sidebar = modules["library/sidebar"];
  var winLib = modules["features/windows/library"];
  var state = {
    session: "s",
    revision: 1,
    sections: {
      "ph_composer.library.provider_catalogs": { status: "completed", value: [] },
      "ph_composer.windows.frames": {
        status: "completed",
        value: {
          records: [
            { id: "frm_1", display_label: "Wood",
              values: { name: "Wood", manufacturer: "Alpha", notes: "", color: "#aa8866" } }
          ]
        }
      }
    },
    ui: { setupResults: {}, queryResults: {} }
  };
  var sidebar = new Sidebar({
    session: "s", send: function () {}, changed: function () {},
    adapter: winLib.adapter("frames")
  });
  var replaceCalls = 0;
  var origReplace = sidebar.list.replaceChildren.bind(sidebar.list);
  sidebar.list.replaceChildren = function () { replaceCalls += 1; return origReplace.apply(null, arguments); };

  sidebar.refresh(state, {}, true);
  sidebar.refresh(state, {}, true);
  sidebar.refresh(state, {}, true);
  // Ratchet (#898): currently 3 rebuilds for 3 identical refreshes because categories() returns a fresh array.
  // Tighten to === 1 when Windows library categories/memoization stabilize.
  assert.ok(replaceCalls <= 3, "Windows Frame sidebar rebuilds must not exceed baseline (got " + replaceCalls + ")");
  sidebar.dispose();
});

test("Mechanical EquipmentTable paints even when shown is false (ratchet for #898)", function () {
  var env = buildEnv();
  var modules = source.start(env.context, ["features/mechanical/equipment_table", "table", "unit_preferences"]);
  modules.unit_preferences.replace({
    unit_system: "SI", number_format: { decimal: ".", locale: "en-US" }
  });
  var EquipmentTable = modules["features/mechanical/equipment_table"].EquipmentTable;
  var tables = modules.table;
  var paints = 0;
  var origTable = tables.table;
  tables.table = function () { paints += 1; return origTable.apply(this, arguments); };
  var root = env.doc.createElement("div");
  var spec = {
    section: "ph_composer.mechanical.pumps",
    action: "ph_composer.mechanical.pumps.update",
    label: "Pump",
    locate: "pumps",
    columns: [["name", "Name"]],
    editable: ["name"],
    createValues: { name: "Pump" },
    value: function (record, field) { return record.values[field]; }
  };
  var view = new EquipmentTable(root, { session: "s", send: function () {} }, spec);
  view.render({
    session: "s", revision: 1, ui: { activeTab: "mechanical" },
    sections: {
      "ph_composer.mechanical.pumps": {
        status: "completed",
        value: { records: [{ id: "pmp_1", values: { name: "Pump 1" } }] }
      }
    }
  }, false);
  // Ratchet (#898): tighten to === 0 when EquipmentTable honors its `shown` parameter.
  assert.ok(paints <= 1, "hidden EquipmentTable paints must not exceed baseline (got " + paints + ")");
});

test("Windows Schedule rebuilds rows twice on Builder render (ratchet for #898)", function () {
  var env = buildEnv();
  var modules = source.start(env.context, ["features/windows/schedule", "table", "unit_preferences"]);
  modules.unit_preferences.replace({
    unit_system: "SI", number_format: { decimal: ".", locale: "en-US" }
  });
  var Schedule = modules["features/windows/schedule"].Schedule;
  var tables = modules.table;
  var paints = 0;
  var origTable = tables.table;
  tables.table = function () { paints += 1; return origTable.apply(this, arguments); };
  var owner = {
    session: "s", state: { revision: 1 }, send: function () {}, enabled: true, page: {},
    notice: { show: function () {} }, guard: function () { return null; },
    entries: [{ record: { id: "wnt_1", name: "Casement" } }],
    placement: { enabled: true, available: function () { return false; } }
  };
  var schedule = new Schedule(owner);
  var state = {
    session: "s", revision: 1,
    sections: {
      "ph_composer.windows.units": { status: "completed", value: { units: [] } },
      "ph_composer.windows.units.selected": { status: "completed", value: { units: [] } },
      "ph_composer.zones.overview": { status: "completed", value: { zones: [] } },
      "ph_composer.zones.faces.faces": { status: "completed", value: { faces: [] } },
      "ph_composer.windows.unit_areas": { status: "completed", value: { faces: [] } }
    },
    ui: { activeTab: "windows" }
  };
  schedule.render(state);
  schedule.paint();
  // Ratchet (#898): mirrors Windows editor calling schedule.render() then schedule.paint().
  // Tighten to === 0 when Schedule skips hidden projection and paints once.
  assert.ok(paints <= 2, "Windows Schedule paints must not exceed baseline (got " + paints + ")");
});

test("Material sidebar splice with nested JSON defaults keeps zero extra DOM rebuilds", function () {
  var env = buildEnv();
  var modules = source.start(env.context, ["library/sidebar"]);
  var Sidebar = modules["library/sidebar"];
  var records = [
    { id: "mat_1",
      values: { name: "Mineral wool", category: "insulation", notes: "", color: "#cccccc",
        datasheet_links: [{ label: "Spec", url: "https://example.test/spec" }], source: { kind: "manual" } },
      uses: [], use_count: 0 }
  ];
  var categories = [{ id: "insulation", label: "Insulation", tone: "warm" }];
  var state = {
    session: "s", revision: 1,
    sections: { "ph_composer.library.provider_catalogs": { status: "completed", value: [] } },
    ui: { setupResults: {}, queryResults: {} }
  };
  var sidebar = new Sidebar({
    session: "s", send: function () {}, changed: function () {},
    adapter: {
      title: "Material Library", localLabel: "Materials in this file", wireKind: "materials",
      name: function (row) { return row.values.name; },
      read: function () { return records; },
      sameRow: function (a, b, same) {
        return a.id === b.id && a.display_label === b.display_label &&
          same(a.library, b.library) && same(a.resolution, b.resolution) && same(a.values, b.values);
      },
      categories: function () { return categories; }, properties: [], decorate: function () {}
    }
  });
  var replaceCalls = 0;
  var origReplace = sidebar.list.replaceChildren.bind(sidebar.list);
  sidebar.list.replaceChildren = function () { replaceCalls += 1; return origReplace.apply(null, arguments); };

  sidebar.refresh(state, {}, true);
  records = JSON.parse(JSON.stringify(records));
  records[0].uses = [{ assembly_id: "asm_1", name: "Wall" }];
  records[0].use_count = 1;
  sidebar.refresh(state, {}, true);
  assert.strictEqual(replaceCalls, 1, "JSON-round-tripped Material splice must not rebuild sidebar list");
  sidebar.dispose();
});
