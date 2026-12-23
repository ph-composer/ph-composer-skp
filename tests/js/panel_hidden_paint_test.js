"use strict";

/* Deterministic hidden-view DOM paint guardrails for #898.
   Ratchets mount the real parent views and record current paint baselines so new
   regressions fail CI immediately; tighten each upper bound as #898 fixes land. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var source = require("../support/panel_source");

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

test("Windows Library list survives repeated and deserialized refreshes, then updates and prunes", function () {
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
  assert.strictEqual(replaceCalls, 1);
  state = JSON.parse(JSON.stringify(state));
  sidebar.refresh(state, {}, true);
  assert.strictEqual(replaceCalls, 1);
  var frames = state.sections["ph_composer.windows.frames"].value;
  frames.records = [{ id: "frm_1", values: { name: "Wood", manufacturer: "Beta" } }];
  sidebar.refresh(state, {}, true);
  assert.strictEqual(replaceCalls, 2);
  assert.strictEqual(sidebar.category.children[1].textContent, "Beta");
  frames.records = [];
  sidebar.refresh(state, {}, true);
  assert.strictEqual(sidebar.entries.frm_1, undefined);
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
  var lookups = 0;
  Object.defineProperty(usage, "assembly_id", { get: function () { lookups += 1; return "wall"; } });
  var state = { session: "s", sections: {
    "ph_composer.zones.faces.faces": { status: "completed", value: { faces: [], assembly_usage: [usage] } }
  } };
  var table = modules.workspace.composeTable(section, { columns: [], value: function () {} }, state);
  assert.strictEqual(table.value(row, "face_usage"), usage);
  assert.strictEqual(table.actions(row).find(function (item) { return item.id === "select_assembly_faces"; }).disabled,
    false);
  assert.strictEqual(lookups, 1, "index the usage array once for values and actions");
  state.sections["ph_composer.zones.faces.faces"].value.assembly_usage = [];
  assert.strictEqual(table.value(row, "face_usage").face_count, 0);
});

test("Library paints one table per message, settles a hidden result and preserves a filtered draft", function () {
  var env = buildEnv();
  var modules = source.start(env.context, ["library/section", "features/assemblies/materials",
    "features/zones/attached_zones", "features/windows/section", "table", "unit_preferences"]);
  modules.unit_preferences.replace({ unit_system: "SI", number_format: { decimal: ".", locale: "en-US" } });
  var root = env.doc.createElement("div"), library = modules["library/section"];
  var paints = 0, original = modules.table.table;
  modules.table.table = function () { paints += 1; return original.apply(this, arguments); };
  var frames = Array.from({ length: 20 }, function (_, index) {
    return { id: "f" + index, values: { name: "Frame " + index, manufacturer: "Factory" } };
  });
  var state = { session: "s", revision: 1, sections: {
    "ph_composer.windows.frames": { status: "completed", value: { records: frames } },
    "ph_composer.assemblies.materials": { status: "completed", value: { records: [], categories: [] } },
    "ph_composer.library.provider_catalogs": { status: "completed", value: [] }
  }, ui: { activeTab: "library", setupResults: {}, queryResults: {}, fileExportResults: {} } };
  function render() { library.render(root, state, function () {}); }
  render();
  var view = root._view, inventory = view.surface("frames").inventory;
  assert.strictEqual(paints, 1);
  assert.strictEqual(inventory.scroll._table, undefined);
  view.tabs.select("frames");
  render();
  assert.strictEqual(paints, 2);
  assert.strictEqual(inventory.grid.rows.length, 20);
  state.ui.actionResult = { session: "s", request_id: "other", outcome: { status: "completed" } };
  render();
  assert.strictEqual(paints, 3);
  var request = inventory.requests.run("ph_composer.windows.frames.update", {});
  state.ui.actionResult = { session: "s", request_id: request, outcome: { status: "completed" } };
  state.ui.activeTab = "windows";
  render();
  assert.strictEqual(paints, 3);
  assert.strictEqual(inventory.requests.busy(), false);
  state.ui.activeTab = "library";
  var cell = inventory.edits.cells["f3:name"];
  cell.input.value = "Name draft";
  cell.input.listeners.input({});
  inventory.controls.filter.value = "unmatched";
  var scans = 0, dirty = inventory.dirty;
  inventory.dirty = function (id) { if (id) scans += 1; return dirty.call(this, id); };
  var queries = 0, query = inventory.scroll.querySelectorAll;
  inventory.scroll.querySelectorAll = function (selector) {
    queries += 1;
    return query.call(this, selector);
  };
  var groups = 0, group = inventory.config.group;
  inventory.controls.groupBy.value = "manufacturer";
  inventory.config.group = function () { groups += 1; return group.apply(this, arguments); };
  render();
  assert.strictEqual(paints, 4);
  inventory.grid.sync();
  assert.strictEqual(queries, 0);
  assert.strictEqual(scans, 0);
  assert.strictEqual(groups, frames.length);
  assert.strictEqual(inventory.grid.rows.join(), "f3");
  assert.strictEqual(cell.input.value, "Name draft");
  assert.ok(inventory.guard());
  view.dispose();
});

test("Window Types reuse unchanged projections and only assigned Frame widths affect the canvas", function () {
  var env = buildEnv();
  var modules = source.start(env.context, ["features/windows/editor", "unit_preferences"]);
  modules.unit_preferences.replace({ unit_system: "SI", number_format: { decimal: ".", locale: "en-US" } });
  var types = Array.from({ length: 80 }, function (_, index) {
    return { id: "t" + index, values: { name: "Type " + index, rows_m: [1.5], columns_m: [1],
      elements: [{ id: "a", name: "Pane", kind: "glazed", row_span: [0, 0], column_span: [0, 0],
        frames: { top: "f", right: "f", bottom: "f", left: "f" } }] } };
  });
  var frames = { records: [{ id: "f", values: { name: "Frame", width_m: 0.1 } }] };
  var state = { session: "s", revision: 1, sections: {
    "ph_composer.windows.types": { status: "completed", value: { records: types } },
    "ph_composer.windows.frames": { status: "completed", value: frames },
    "ph_composer.windows.glazings": { status: "completed", value: { records: [] } },
    "ph_composer.windows.place_tool": { status: "completed", value: {} },
    "ph_composer.library.provider_catalogs": { status: "completed", value: [] }
  }, ui: { activeTab: "windows", setupResults: {}, queryResults: {}, viewResults: {} } };
  var View = modules["features/windows/editor"].View;
  var view = new View(env.doc.createElement("div"), "s", function () {}, { manual: true, order: ["t7"] });
  var draws = 0, render = view.canvas.render, searches = 0;
  view.canvas.render = function () { draws += 1; return render.apply(this, arguments); };
  types.filter = function () { searches += 1; return Array.prototype.filter.apply(this, arguments); };
  view.order.indexOf = function () { searches += 1; return Array.prototype.indexOf.apply(this, arguments); };
  view.render(state);
  var original = view.entries, list = view.typeList;
  assert.strictEqual(view.chooser.children[0].value, "t7");
  state.ui.actionResult = { request_id: "other", session: "s", outcome: { status: "completed" } };
  view.render(state);
  assert.strictEqual(searches, 0);
  assert.strictEqual(view.entries, original);
  assert.strictEqual(view.typeList, list);
  view.order.reverse();
  view.paint();
  assert.strictEqual(view.chooser.children[0].value, "t79");
  var next = types.slice();
  next[7] = JSON.parse(JSON.stringify(types[7]));
  next[7].values.rows_m = [null];
  state.sections["ph_composer.windows.types"].value = { records: next };
  view.render(state);
  assert.strictEqual(view.entries[0], original[0]);
  assert.notStrictEqual(view.entries[7], original[7]);
  assert.strictEqual(view.placement.available("t7"), false);
  frames.records = frames.records.concat([{ id: "g", values: { name: "Unused", width_m: 0.2 } }]);
  view.render(state);
  view.render(JSON.parse(JSON.stringify(state)));
  assert.strictEqual(draws, 1);
  frames.records = [{ id: "f", values: { name: "Frame", width_m: 0.3 } }];
  view.render(state);
  assert.strictEqual(draws, 2);
  assert.strictEqual(view.product("frames", "g"), undefined);
  assert.strictEqual(view.product("frames", "f").width_m, 0.3);
  view.dispose();
});

test("Thermal Bridge Types settle while the Schedule is visible without painting the inventory", function () {
  var env = buildEnv(), name = "features/thermal_bridges/section";
  var modules = source.start(env.context, [name, "table", "unit_preferences"]);
  modules.unit_preferences.replace({ unit_system: "SI", number_format: { decimal: ".", locale: "en-US" } });
  var root = env.doc.createElement("div"), sent = [], paints = 0, table = modules.table.table;
  var state = { session: "s", revision: 1, ui: { activeTab: "thermal_bridges" }, sections: {
    "ph_composer.thermal_bridges.types": { status: "completed", value: { records: [
      { id: "t1", values: { name: "Edge", group: "15-Ambient" } }
    ] } }
  } };
  modules.table.table = function (mount) {
    if (mount.closest(".tb-types")) paints += 1;
    return table.apply(this, arguments);
  };
  function paint() { modules[name].render(root, state, function (_, payload) { sent.push(payload); }); }
  paint();
  assert.strictEqual(paints, 1);
  var view = root._view, bar = view.types.bar, barPaints = 0, renderBar = bar.paint;
  bar.paint = function () { barPaints += 1; return renderBar.apply(this, arguments); };
  view.tabs.select("schedule");
  state.revision += 1;
  state.sections["ph_composer.thermal_bridges.edges.selected"] = { status: "completed", value: {
    edges: [{ reference: {}, path: [12], values: { thermal_bridge_type_id: "t1", quantity: 3 } }]
  } };
  paint();
  state.sections["ph_composer.thermal_bridges.edges.selected"].value = { edges: [] };
  var inventory = view.types.inventory;
  inventory.requests.run("ph_composer.thermal_bridges.types.update", {});
  state.ui.actionResult = { session: "s", request_id: sent.at(-1).request_id, outcome: { status: "completed" } };
  paint();
  assert.strictEqual(inventory.busy(), false);
  assert.strictEqual(barPaints, 0);
  assert.strictEqual(paints, 1);
  view.tabs.select("types");
  paint();
  assert.strictEqual(bar.type.value, "t1");
  assert.strictEqual(bar.quantity.value, "3");
  assert.strictEqual(paints, 2);
  view.dispose();
});
