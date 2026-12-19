"use strict";

/* Deterministic hidden-view DOM paint guardrails for #898.
   Ratchets mount the real parent views and record current paint baselines so new
   regressions fail CI immediately; tighten each upper bound as #898 fixes land. */

var assert = require("assert");
var test = require("node:test");
var dom = require("./support/dom_stub");
var source = require("./support/panel_source");

function buildEnv() {
  var doc = dom.buildDocument(source.markup("index.html"));
  var context = {
    document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800,
    setTimeout: setTimeout, clearTimeout: clearTimeout,
    sketchup: { ph_composer_message: function () {} }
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
    session: "s", revision: 1,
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
  // Ratchet (#898): tighten to === 1 when Windows library categories/memoization stabilize.
  assert.strictEqual(replaceCalls, 3, "Windows Frame sidebar rebuild count changed (tighten #898)");
  sidebar.dispose();
});

test("Mechanical paints only the visible equipment table on delta and result", function () {
  var env = buildEnv();
  var modules = source.start(env.context, [
    "features/mechanical/section", "features/mechanical/systems",
    "features/mechanical/pumps", "features/mechanical/fans",
    "table", "unit_preferences"
  ]);
  modules.unit_preferences.replace({ unit_system: "SI", number_format: { decimal: ".", locale: "en-US" } });
  var tables = modules.table, paints = 0, origTable = tables.table;
  tables.table = function () { paints += 1; return origTable.apply(this, arguments); };
  var section = modules["features/mechanical/section"];
  var root = env.doc.createElement("div");
  var state = {
    session: "s", revision: 1, ui: { activeTab: "mechanical" },
    sections: {
      "ph_composer.mechanical.pumps": {
        status: "completed",
        value: { records: [{ id: "pmp_1", values: { name: "Pump 1" } }] }
      },
      "ph_composer.mechanical.fans": {
        status: "completed",
        value: { records: [{ id: "fan_1", values: { name: "Fan 1" } }] }
      }
    }
  };
  section.render(root, state, function () {});
  var initialPaints = paints;
  paints = 0;
  section.render(root, state, function () {});
  assert.strictEqual(initialPaints, 1);
  assert.strictEqual(paints, 1);
  state.ui.actionResult = { status: "completed", request_id: "other" };
  section.render(root, state, function () {});
  assert.strictEqual(paints, 2);
  state.ui.activeTab = "windows";
  section.render(root, state, function () {});
  assert.strictEqual(paints, 2, "no table while Mechanical is hidden");
});

test("Windows projects Schedule only on demand and reuses rows across selection and result", function () {
  var env = buildEnv();
  var modules = source.start(env.context, [
    "features/windows/editor", "features/windows/schedule", "table", "unit_preferences"
  ]);
  modules.unit_preferences.replace({ unit_system: "SI", number_format: { decimal: ".", locale: "en-US" } });
  var Schedule = modules["features/windows/schedule"].Schedule;
  var tables = modules.table;
  var rowBuilds = 0, paints = 0;
  var origRows = Schedule.prototype.rows, origTable = tables.table;
  Schedule.prototype.rows = function () { rowBuilds += 1; return origRows.apply(this, arguments); };
  tables.table = function () { paints += 1; return origTable.apply(this, arguments); };
  var root = env.doc.createElement("div");
  var state = {
    session: "s", revision: 1,
    sections: {
      "ph_composer.windows.types": { status: "completed", value: { records: [] } },
      "ph_composer.windows.frames": { status: "completed", value: { records: [] } },
      "ph_composer.windows.glazings": { status: "completed", value: { records: [] } },
      "ph_composer.windows.psi_install_types": { status: "completed", value: { records: [] } },
      "ph_composer.windows.units": { status: "completed", value: { units: [] } },
      "ph_composer.windows.units.selected": { status: "completed", value: { units: [] } },
      "ph_composer.zones.overview": { status: "completed", value: { zones: [] } },
      "ph_composer.zones.faces.faces": { status: "completed", value: { faces: [] } },
      "ph_composer.windows.unit_areas": { status: "completed", value: { faces: [] } },
      "ph_composer.library.provider_catalogs": { status: "completed", value: [] }
    },
    ui: { activeTab: "windows", actionResult: null, viewResults: {}, setupResults: {}, queryResults: {} }
  };
  var WinView = modules["features/windows/editor"].View;
  var view = new WinView(root, "s", function () {}, {});
  view.render(state);
  assert.strictEqual(rowBuilds, 0);
  assert.strictEqual(paints, 0);
  view.tabs.select("schedule");
  assert.strictEqual(rowBuilds, 1);
  assert.strictEqual(paints, 1);
  state.sections["ph_composer.windows.units.selected"].value = { units: [{ entity_path: [101] }] };
  view.render(state);
  assert.strictEqual(paints, 2);
  state.ui.actionResult = { status: "completed", request_id: "other" };
  view.render(state);
  assert.strictEqual(paints, 3);
  assert.strictEqual(rowBuilds, 1);
  state.ui.activeTab = "mechanical";
  state.sections["ph_composer.windows.units"].value = { units: [] };
  view.render(state);
  assert.strictEqual(rowBuilds, 1);
  assert.strictEqual(paints, 3);
  state.ui.activeTab = "windows";
  view.render(state);
  assert.strictEqual(rowBuilds, 2);
  assert.strictEqual(paints, 4);
  view.dispose();
});

test("Assembly Editor sidebar ignores uses/use_count-only row splice with nested defaults", function () {
  var env = buildEnv();
  var modules = source.start(env.context, ["features/assemblies/editor", "snapshot"]);
  var Editor = modules["features/assemblies/editor"].Editor;
  var snapshot = modules.snapshot;
  var matRecords = [
    { id: "mat_a",
      values: { name: "Mineral wool", category: "insulation", conductivity_w_mk: 0.036,
        density_kg_m3: 40, specific_heat_j_kgk: 1000, emissivity: 0.9, color: "#e0c097", notes: "",
        datasheet_links: [{ label: "Spec", url: "https://example.test/spec" }], source: { kind: "manual" } },
      uses: [], use_count: 0 },
    { id: "mat_b",
      values: { name: "Wood stud", category: "framing", conductivity_w_mk: 0.13,
        density_kg_m3: 500, specific_heat_j_kgk: 1600, emissivity: 0.9, color: "#b08968", notes: "",
        datasheet_links: [], source: { kind: "manual" } },
      uses: [], use_count: 0 }
  ];
  var asmRecord = {
    id: "asm_1",
    values: { name: "Wall", type: "Wall", exterior_condition: "Outdoors", ventilated_cladding: false,
      orientation: "first_layer_outside", air_barrier: null, notes: "", color: "#cccccc",
      layers: [{ id: "lyr_1", thickness_mm: 140, segments: [{ id: "seg_1", width_mm: 550, material_id: "mat_a",
        is_continuous_insulation: false, steel_stud_spacing_mm: null }] }] },
    display: { color: "#cccccc", layer_count: 1, total_thickness_mm: 140,
      thermal: { complete: true, flags: [], warnings: [], message_parts: [], u_effective_w_m2k: 0.25,
        u_construction_w_m2k: 0.26, r_construction_m2k_w: 3.8, rsi_m2k_w: 0.13, rse_m2k_w: 0.04,
        direction: "horizontal" } },
    findings: []
  };
  var state = {
    session: "session-a", revision: 1,
    sections: {
      "ph_composer.assemblies.assemblies": { status: "completed", revision: 1,
        value: { records: [asmRecord], unreadable: [] } },
      "ph_composer.assemblies.materials": { status: "completed", revision: 1,
        value: { records: matRecords, categories: [
          { id: "insulation", label: "Insulation", tone: "warm" },
          { id: "framing", label: "Framing", tone: "wood" }
        ] } },
      "ph_composer.library.provider_catalogs": { status: "completed", revision: 1, value: [] }
    },
    ui: { actionResult: null, viewResults: {}, setupResults: {}, queryResults: {},
      fileExportResults: {}, exportResult: null, notice: null }
  };
  var editor = new Editor("session-a", function () {}, function () {}, function () {}, function () {});
  env.doc.body.appendChild(editor.root);
  editor.refresh(state, "asm_1");
  var replaceCalls = 0;
  var origReplace = editor.sidebar.list.replaceChildren.bind(editor.sidebar.list);
  editor.sidebar.list.replaceChildren = function () { replaceCalls += 1; return origReplace.apply(null, arguments); };

  var usageRow = JSON.parse(JSON.stringify(matRecords[0]));
  usageRow.uses = [{ assembly_id: "asm_1", name: "Wall" }];
  usageRow.use_count = 1;
  state.revision = 2;
  state.sections = snapshot.applySectionChanges(state.sections, {}, {
    "ph_composer.assemblies.materials": { field: "records", start: 0, remove: 1, rows: [usageRow] }
  }, 2);
  assert.ok(state.sections, "usage splice must apply cleanly");
  editor.refresh(state, "asm_1");
  assert.strictEqual(replaceCalls, 0, "uses/use_count-only splice must not rebuild Assembly sidebar");
  assert.strictEqual(editor.sidebar.entries.mat_a.row.use_count, 1, "cached row updates on skip-hit");

  var colorRow = JSON.parse(JSON.stringify(usageRow));
  colorRow.values.color = "#ff0000";
  state.revision = 3;
  state.sections = snapshot.applySectionChanges(state.sections, {}, {
    "ph_composer.assemblies.materials": { field: "records", start: 0, remove: 1, rows: [colorRow] }
  }, 3);
  assert.ok(state.sections, "color splice must apply cleanly");
  editor.refresh(state, "asm_1");
  assert.strictEqual(replaceCalls, 1, "visible Material color change must rebuild Assembly sidebar");
  editor.dispose();
});

test("Blended result defers its first DOM update until shown", function () {
  var env = buildEnv(), name = "features/mechanical/heat_pump_blended";
  var modules = source.start(env.context, [name]);
  var view = new modules[name].Blended(env.doc.createElement("div"));
  var state = { sections: {}, ui: {} };
  view.render(state, false);
  assert.strictEqual(view.body.children.length, 0);
  view.render(state, true);
  assert.strictEqual(view.body.children.length, 1);
  view.dispose();
});

test("Programs paints one page and settles late device types with the grid hidden", function () {
  var env = buildEnv(), name = "features/programs/tab";
  var modules = source.start(env.context, [name, "features/programs/record_page", "table", "unit_preferences"]);
  modules.unit_preferences.replace({ unit_system: "SI", number_format: { decimal: ".", locale: "en-US" } });
  var page = modules["features/programs/record_page"].prototype, render = page.render;
  var pages = [], tables = modules.table, paints = 0, grid = tables.table, sent = [];
  page.render = function () { pages.push(this.kind.id); return render.apply(this, arguments); };
  tables.table = function () { paints += 1; return grid.apply(this, arguments); };
  var root = env.doc.createElement("div");
  var state = { session: "s", revision: 1, ui: { activeTab: "programs", queryResults: {} }, sections: {
    "ph_composer.programs.programs": { status: "completed", value: { records: [] } },
    "ph_composer.programs.schedules": { status: "completed", value: { records: [] } },
    "ph_composer.programs.equipment_sets": { status: "completed",
      value: { records: [{ id: "set", values: { name: "Set", devices: [] } }] } }
  } };
  function paint() { modules[name].render(root, state, function (_, payload) { sent.push(payload); }); }
  paint();
  assert.deepStrictEqual(pages, ["programs"]);
  assert.strictEqual(sent.length, 0);
  assert.strictEqual(paints, 0);
  var view = root._view;
  view.tabs.select("equipment_sets");
  paint();
  assert.strictEqual(paints, 1);
  assert.strictEqual(sent[0].name, "ph_composer.programs.equipment_sets.device_types");
  var id = sent[0].request_id;
  view.tabs.select("schedules");
  state.ui.queryResults[id] = { session: "s", request_id: id, outcome: { status: "completed", value: { types: [] } } };
  paint();
  assert.strictEqual(view.pages.equipment_sets.body.reads.busy(), false);
  state.ui.queryResults = {};
  state.ui.activeTab = "mechanical";
  paint();
  assert.deepStrictEqual(pages, ["programs", "equipment_sets", "schedules"]);
  assert.strictEqual(paints, 1);
  state.ui.activeTab = "programs";
  view.tabs.select("equipment_sets");
  paint();
  assert.strictEqual(paints, 2);
  assert.strictEqual(sent.length, 1);
  view.dispose();
});

test("Assembly usage and Locate read the Face inventory alone", function () {
  var env = buildEnv(), modules = source.start(env.context, ["workspace", "features/zones/assembly_assignment"]);
  var section = "ph_composer.assemblies.assemblies", row = { record: { id: "wall", values: { name: "Wall" } } };
  var usage = { assembly_id: "wall", face_count: 1, gross_area_m2: 12, faces: [{}] };
  var state = { session: "s", sections: {
    "ph_composer.zones.faces.faces": { status: "completed", value: { faces: [], assembly_usage: [usage] } }
  } };
  var table = modules.workspace.composeTable(section, { columns: [], value: function () {} }, state);
  assert.strictEqual(table.value(row, "face_usage"), usage);
  assert.strictEqual(table.actions(row).find(function (item) { return item.id === "select_assembly_faces"; }).disabled,
    false);
});
