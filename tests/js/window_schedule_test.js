"use strict";

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function scheduleInstance(unitSystem) {
  var sent = [];
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl,
    innerWidth: 1280, innerHeight: 800, setTimeout: setTimeout, clearTimeout: clearTimeout
  };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["features/windows/schedule", "unit_preferences"]);
  modules.unit_preferences.replace({
    unit_system: unitSystem || "SI",
    number_format: { decimal: ".", locale: "en-US" }
  });
  var Schedule = modules["features/windows/schedule"].Schedule;
  var owner = {
    session: "session-a",
    state: { revision: 1 },
    send: function (type, payload) { sent.push({ type: type, payload: payload }); },
    enabled: true,
    page: {},
    notice: { show: function () {} },
    guard: function () { return null; },
    entries: [{ record: { id: "wnt_a", name: "Casement" } }],
    placement: { enabled: true, available: function () { return false; } }
  };
  var schedule = new Schedule(owner);
  schedule.sent = sent;
  schedule.preferences = modules.unit_preferences;
  return schedule;
}

function unitSnapshot(units, revision, actionResult) {
  return {
    revision: revision || 1,
    ui: { actionResult: actionResult || null },
    sections: {
      "ph_composer.windows.units": { status: "completed", value: { units: units } },
      "ph_composer.windows.unit_areas": { status: "completed", value: { faces: [] } },
      "ph_composer.zones.overview": {
        status: "completed",
        value: {
          zones: [{
            reference: { zone_id: "zon_a", zone_path: [100] },
            values: { name: "Living", building_segment_id: "bsg_1", level_id: "lvl_2", ground_depth_mm: 0 },
            display: { building_segment: "House", level: "Level 2" }
          }]
        }
      },
      "ph_composer.zones.faces.faces": {
        status: "completed",
        value: {
          faces: [{
            reference: { zone_id: "zon_a", zone_path: [100], entity_id: "fac_a", entity_path: [101] },
            values: { face_type: "Wall", boundary_condition: "Outdoors" },
            azimuth_deg: 180
          }]
        }
      }
    }
  };
}

function findCell(schedule, rowKey, colClass) {
  return schedule.mount._table.rows[rowKey].node.querySelector("." + colClass);
}

function headerLabel(schedule, colKey) {
  return schedule.mount._table.headers[colKey].querySelector(".phc-th-label").textContent;
}

function typeAndCommit(input, text, key) {
  input.value = text;
  input.listeners.input({});
  input.listeners.keydown({ key: key || "Enter", preventDefault: function () {} });
}

test("window schedule reads the resolved Level from zone.display.level", function () {
  var schedule = scheduleInstance();
  schedule.zones = [
    {
      reference: { zone_id: "zon_a", zone_path: [100] },
      values: { name: "Living", building_segment_id: "bsg_1", level_id: "lvl_2", ground_depth_mm: 0 },
      display: { building_segment: "House", level: "Level 2" }
    },
    {
      reference: { zone_id: "zon_b", zone_path: [200] },
      values: { name: "Attic", building_segment_id: "bsg_1", level_id: null, ground_depth_mm: 0 },
      display: { building_segment: "House", level: null }
    }
  ];
  schedule.faces = [
    {
      reference: { zone_id: "zon_a", zone_path: [100], entity_id: "fac_a", entity_path: [101] },
      values: { face_type: "Wall", boundary_condition: "Outdoors" },
      azimuth_deg: 180
    },
    {
      reference: { zone_id: "zon_b", zone_path: [200], entity_id: "fac_b", entity_path: [201] },
      values: { face_type: "Wall", boundary_condition: "Outdoors" },
      azimuth_deg: 0
    }
  ];
  schedule.areas = [];
  schedule.units = [
    {
      id: "wun_a", name: "W-1",
      reference: { entity_path: [100, 102] },
      host: { zone_id: "zon_a", zone_path: [100], entity_id: "fac_a", entity_path: [101] },
      values: { window_type_id: "wnt_a" }, findings: []
    },
    {
      id: "wun_b", name: "W-2",
      reference: { entity_path: [200, 202] },
      host: { zone_id: "zon_b", zone_path: [200], entity_id: "fac_b", entity_path: [201] },
      values: { window_type_id: "wnt_a" }, findings: []
    }
  ];

  var unitRows = schedule.rows().filter(function (row) { return Boolean(row.record.unit); });
  assert.strictEqual(unitRows[0].record.level, "Level 2");
  assert.strictEqual(unitRows[1].record.level, "—");
});

test("hosted rows render Sill and Offset in display units and unhosted rows stay read-only", function () {
  var schedule = scheduleInstance("SI");
  var host = { zone_id: "zon_a", zone_path: [100], entity_id: "fac_a", entity_path: [101] };
  schedule.expanded["type:wnt_a"] = true;
  schedule.render(unitSnapshot([
    { id: "wun_a", name: "W-1", reference: { unit_id: "wun_a", entity_path: [100, 102] },
      host: host, offsets: { x_m: 1.524, y_m: 0.9144 },
      values: { window_type_id: "wnt_a", anchor: "sill_center" }, findings: [] },
    { id: "wun_b", name: "W-2", reference: { unit_id: "wun_b", entity_path: [100, 103] },
      host: null, offsets: null,
      values: { window_type_id: "wnt_a", anchor: "sill_center" }, findings: [] }
  ]));

  var sillInput = findCell(schedule, "[100,102]", "col-sill_m").querySelector("input");
  var offsetInput = findCell(schedule, "[100,102]", "col-offset_m").querySelector("input");
  assert.strictEqual(sillInput.value, "0.91");
  assert.strictEqual(offsetInput.value, "1.52");
  assert.strictEqual(findCell(schedule, "[100,102]", "col-zone").querySelector("input"), null);
  assert.strictEqual(findCell(schedule, "[100,102]", "col-net_area").querySelector("input"), null);
  assert.strictEqual(findCell(schedule, "[100,102]", "col-level").textContent, "Level 2");
  assert.strictEqual(headerLabel(schedule, "sill_m"), "Sill m");
  assert.strictEqual(headerLabel(schedule, "offset_m"), "Offset m");

  var unhostedSill = findCell(schedule, "[100,103]", "col-sill_m");
  var unhostedOffset = findCell(schedule, "[100,103]", "col-offset_m");
  assert.strictEqual(unhostedSill.querySelector("input"), null);
  assert.strictEqual(unhostedOffset.querySelector("input"), null);
  assert.strictEqual(unhostedSill.textContent, "—");
  assert.strictEqual(unhostedOffset.textContent, "—");

  schedule.preferences.replace({ unit_system: "IP", number_format: { decimal: ".", locale: "en-US" } });
  schedule.paint();
  assert.strictEqual(sillInput.value, "3");
  assert.strictEqual(offsetInput.value, "5");
  assert.strictEqual(headerLabel(schedule, "sill_m"), "Sill ft");
  assert.strictEqual(headerLabel(schedule, "offset_m"), "Offset ft");
  schedule.dispose();
});

test("Opaque elements stands beside the net area it is left out of, dashed where the Face withholds it", function () {
  var schedule = scheduleInstance("SI");
  var host = { zone_id: "zon_a", zone_path: [100], entity_id: "fac_a", entity_path: [101] };
  function shown(area) {
    var snapshot = unitSnapshot([{ id: "wun_a", name: "W-1", reference: { unit_id: "wun_a", entity_path: [100, 102] },
      host: host, offsets: { x_m: 1, y_m: 0 }, values: { window_type_id: "wnt_a", anchor: "sill_left" },
      findings: [] }]);
    snapshot.sections["ph_composer.windows.unit_areas"].value.faces = [Object.assign({ reference: host }, area)];
    schedule.render(snapshot);
    return ["opaque_area", "net_area"].map(function (field) {
      return findCell(schedule, "[100,102]", "col-" + field).textContent;
    });
  }
  schedule.expanded["type:wnt_a"] = true;
  assert.deepStrictEqual(shown({ opaque_element_area_m2: 2.4, net_opaque_area_m2: 8.6 }), ["2.4", "8.6"]);
  assert.strictEqual(headerLabel(schedule, "opaque_area"), "Opaque elements m²");
  assert.deepStrictEqual(shown({ opaque_element_area_m2: null, net_opaque_area_m2: null }), ["—", "—"]);
  schedule.dispose();
});

test("editing Sill or Offset sends units.move and settles within tolerance", function () {
  var schedule = scheduleInstance("SI");
  var host = { zone_id: "zon_a", zone_path: [100], entity_id: "fac_a", entity_path: [101] };
  var ref = { unit_id: "wun_a", entity_path: [100, 102] };
  var unit = { id: "wun_a", name: "W-1", reference: ref, host: host,
    offsets: { x_m: 1.8, y_m: 0.9 }, values: { window_type_id: "wnt_a", anchor: "sill_center" }, findings: [] };
  schedule.expanded["type:wnt_a"] = true;
  schedule.render(unitSnapshot([unit], 1));

  var sillInput = findCell(schedule, "[100,102]", "col-sill_m").querySelector("input");
  typeAndCommit(sillInput, "900 mm");
  assert.strictEqual(schedule.sent.length, 0, "no-op move inside 1e-6 m tolerance sends nothing");

  typeAndCommit(sillInput, "3' 6\"");
  assert.strictEqual(schedule.sent.length, 1);
  assert.strictEqual(schedule.sent[0].payload.name, "ph_composer.windows.units.move");
  assert.deepStrictEqual(JSON.parse(JSON.stringify(schedule.sent[0].payload.params)), {
    moves: [{ unit: ref, offsets: { y_m: 1.0668 } }]
  });
  assert.strictEqual(schedule.guard(), "Wait for the Window command.");

  // Read-back within 1e-6 m tolerance (simulating host matrix rounding) settles cleanly.
  unit.offsets = { x_m: 1.8, y_m: 1.0668004 };
  schedule.render(unitSnapshot([unit], 2, {
    session: "session-a", request_id: schedule.sent[0].payload.request_id,
    outcome: { status: "completed", effect: "committed", revision: 2, value: { unit_ids: ["wun_a"] } }
  }));
  assert.strictEqual(schedule.guard(), null);
  assert.strictEqual(sillInput.value, "1.07");

  var offsetInput = findCell(schedule, "[100,102]", "col-offset_m").querySelector("input");
  typeAndCommit(offsetInput, "2.5");
  assert.strictEqual(schedule.sent.length, 2);
  assert.deepStrictEqual(JSON.parse(JSON.stringify(schedule.sent[1].payload.params)), {
    moves: [{ unit: ref, offsets: { x_m: 2.5 } }]
  });
  schedule.dispose();
});

test("refused units.move retains draft, engages guard, and clears on Escape", function () {
  var schedule = scheduleInstance("SI");
  var host = { zone_id: "zon_a", zone_path: [100], entity_id: "fac_a", entity_path: [101] };
  var unit = { id: "wun_a", name: "W-1", reference: { unit_id: "wun_a", entity_path: [100, 102] },
    host: host, offsets: { x_m: 1.8, y_m: 0.9 },
    values: { window_type_id: "wnt_a", anchor: "sill_center" }, findings: [] };
  schedule.expanded["type:wnt_a"] = true;
  schedule.render(unitSnapshot([unit], 1));

  var sillCell = findCell(schedule, "[100,102]", "col-sill_m");
  var sillInput = sillCell.querySelector("input");
  typeAndCommit(sillInput, "9.9");
  assert.strictEqual(schedule.sent.length, 1);

  schedule.render(unitSnapshot([unit], 1, {
    session: "session-a", request_id: schedule.sent[0].payload.request_id,
    outcome: { status: "refused", effect: "none", code: "window.overhang",
      message: "The Window leaves its host Face. Nothing was written." }
  }));
  assert.strictEqual(sillInput.value, "9.9");
  assert.strictEqual(sillInput.getAttribute("aria-invalid"), "true");
  assert.match(sillCell.querySelector(".cell-error").textContent, /leaves its host Face/);
  assert.strictEqual(schedule.guard(), "Finish or cancel the Window edit first.");

  sillInput.listeners.keydown({ key: "Escape", preventDefault: function () {} });
  assert.strictEqual(sillInput.value, "0.9");
  assert.strictEqual(sillInput.getAttribute("aria-invalid"), "false");
  assert.strictEqual(schedule.guard(), null);
  schedule.dispose();
});

test("blank or negative sill/offset fails client-side validation without sending", function () {
  var schedule = scheduleInstance("SI");
  var host = { zone_id: "zon_a", zone_path: [100], entity_id: "fac_a", entity_path: [101] };
  var unit = { id: "wun_a", name: "W-1", reference: { unit_id: "wun_a", entity_path: [100, 102] },
    host: host, offsets: { x_m: 1.8, y_m: 0.9 },
    values: { window_type_id: "wnt_a", anchor: "sill_center" }, findings: [] };
  schedule.expanded["type:wnt_a"] = true;
  schedule.render(unitSnapshot([unit], 1));

  var sillCell = findCell(schedule, "[100,102]", "col-sill_m");
  var sillInput = sillCell.querySelector("input");
  typeAndCommit(sillInput, "");
  assert.strictEqual(schedule.sent.length, 0);
  assert.strictEqual(sillInput.getAttribute("aria-invalid"), "true");
  assert.match(sillCell.querySelector(".cell-error").textContent, /Enter a length/);

  sillInput.listeners.keydown({ key: "Escape", preventDefault: function () {} });
  typeAndCommit(sillInput, "-0.5");
  assert.strictEqual(schedule.sent.length, 0);
  assert.strictEqual(sillInput.getAttribute("aria-invalid"), "true");
  assert.match(sillCell.querySelector(".cell-error").textContent, /cannot be negative/);
  schedule.dispose();
});

test("becoming unhosted while a sill draft is open disposes the cell and clears guard", function () {
  var schedule = scheduleInstance("SI");
  var host = { zone_id: "zon_a", zone_path: [100], entity_id: "fac_a", entity_path: [101] };
  var unit = { id: "wun_a", name: "W-1", reference: { unit_id: "wun_a", entity_path: [100, 102] },
    host: host, offsets: { x_m: 1.8, y_m: 0.9 },
    values: { window_type_id: "wnt_a", anchor: "sill_center" }, findings: [] };
  schedule.expanded["type:wnt_a"] = true;
  schedule.render(unitSnapshot([unit], 1));

  var sillInput = findCell(schedule, "[100,102]", "col-sill_m").querySelector("input");
  sillInput.value = "1.2";
  sillInput.listeners.input({});
  assert.strictEqual(schedule.guard(), "Finish or cancel the Window edit first.");

  unit.host = null;
  unit.offsets = null;
  schedule.render(unitSnapshot([unit], 2));
  assert.strictEqual(schedule.guard(), null);
  assert.strictEqual(findCell(schedule, "[100,102]", "col-sill_m").querySelector("input"), null);
  assert.strictEqual(findCell(schedule, "[100,102]", "col-sill_m").textContent, "—");
  schedule.dispose();
});

test("Re-host offers the same numbered Face as the Schedule and skips interior candidates", function () {
  var schedule = scheduleInstance("SI"), state = unitSnapshot([]);
  var faces = state.sections["ph_composer.zones.faces.faces"].value.faces;
  faces.unshift({ reference: { zone_id: "zon_a", zone_path: [100], entity_id: "fac_b", entity_path: [99] },
    values: { face_type: "Wall", boundary_condition: "Surface" } });
  var unit = { id: "wun_a", name: "W-1", reference: { entity_path: [100, 102] },
    host: faces[1].reference, values: { window_type_id: "wnt_a" }, findings: [] };
  state.sections["ph_composer.windows.units"].value.units.push(unit);
  state.sections["ph_composer.windows.unit_areas"].value.faces.push({
    reference: unit.host, net_opaque_area_m2: 12.5
  });
  schedule.render(state);
  var row = schedule.rows()[1].record;
  assert.strictEqual(row.host, "Wall 2");
  assert.strictEqual(Number(row.net_area), 12.5);
  schedule.openRepair(unit, "rehost");
  var options = schedule.dialog.querySelector("select").children;
  assert.strictEqual(options.length, 2);
  assert.strictEqual(options[1].textContent, row.host);
  assert.deepStrictEqual(JSON.parse(options[1].value), unit.host);
  schedule.dispose();
});
