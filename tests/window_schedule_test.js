"use strict";

var assert = require("assert");
var test = require("node:test");
var dom = require("./support/dom_stub");
var panelSource = require("./support/panel_source");

function scheduleInstance() {
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl,
    innerWidth: 1280, innerHeight: 800, setTimeout: setTimeout, clearTimeout: clearTimeout
  };
  context.window = context;
  dom.attachEvents(context);
  var Schedule = panelSource.start(context, ["features/windows/schedule"])["features/windows/schedule"].Schedule;
  var owner = {
    session: "session-a",
    send: function () {},
    enabled: true,
    page: {},
    notice: { show: function () {} },
    entries: [{ record: { id: "wnt_a", name: "Casement" } }],
    placement: { enabled: true, available: function () { return false; } }
  };
  return new Schedule(owner);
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
