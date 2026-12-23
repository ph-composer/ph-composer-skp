"use strict";

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function servesModule() {
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl,
    innerWidth: 1280, innerHeight: 800, setTimeout: setTimeout, clearTimeout: clearTimeout
  };
  context.window = context;
  dom.attachEvents(context);
  return panelSource.start(context, ["features/mechanical/serves"])["features/mechanical/serves"];
}

test("grouped orders adopted Segments, copied unadopted Zones under adopt:, and No Building Segment last", function () {
  var serves = servesModule();
  var state = {
    sections: {
      "ph_composer.zones.options": {
        status: "completed",
        value: {
          building_segments: [
            { id: "bsg_local", values: { name: "Main House" } }
          ]
        }
      }
    }
  };
  var rows = [
    { name: "Unassigned", building_segment_id: null, building_segment: null, building_segment_source: null,
      reference: { zone_path: [400] } },
    { name: "Renamed Copy", building_segment_id: "bsg_foreign", building_segment: "Workshop",
      building_segment_source: "copied:building_segment:after", reference: { zone_path: [300] } },
    { name: "Pasted", building_segment_id: "bsg_foreign", building_segment: "Garage",
      building_segment_source: "copied:building_segment:before", reference: { zone_path: [200] } },
    { name: "Local", building_segment_id: "bsg_local", building_segment: "Main House", building_segment_source: null,
      reference: { zone_path: [100] } }
  ];

  var groups = serves.grouped(state, rows);

  var actual = JSON.parse(JSON.stringify(
    groups.map(function (group) {
      return [group.key, group.label, group.rank, group.rows.map(function (row) { return row.name; })];
    })
  ));
  assert.deepStrictEqual(actual, [
    ["segment:bsg_local", "Main House", 0, ["Local"]],
    ["adopt:copied:building_segment:before", "Garage (not adopted)", 1, ["Pasted"]],
    ["adopt:copied:building_segment:after", "Workshop (not adopted)", 1, ["Renamed Copy"]],
    ["none", "No Building Segment", 2, ["Unassigned"]]
  ]);
});

test("grouped keeps adopted Segments in rank 0 when options read is refused", function () {
  var serves = servesModule();
  var state = {
    sections: {
      "ph_composer.zones.options": {
        status: "refused",
        code: "record.unreadable"
      }
    }
  };
  var rows = [
    { name: "Apt 1", building_segment_id: "bsg_local", building_segment: "Apartments", building_segment_source: null,
      reference: { zone_path: [100] } }
  ];

  var groups = serves.grouped(state, rows);
  var actual = JSON.parse(JSON.stringify(
    groups.map(function (group) {
      return [group.key, group.label, group.rank, group.rows.map(function (row) { return row.name; })];
    })
  ));
  assert.deepStrictEqual(actual, [
    ["segment:bsg_local", "Apartments", 0, ["Apt 1"]]
  ]);
});
