"use strict";

/* Cross-language parity between the panel's JavaScript constants/decoders and the Ruby and Python
   sources they mirror: Climate zones and Phius distance limit, project details fields, Building Segment
   settings choices and defaults, the foundation interface types and values, and the outline map's encoded polyline
   rings. */

var assert = require("assert");
var fs = require("fs");
var path = require("path");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");
var root = require("../support/panel_files").root;

function plain(value) { return JSON.parse(JSON.stringify(value)); }

function readJson(relative) {
  return JSON.parse(fs.readFileSync(path.join(root, relative), "utf8"));
}

test("climate zone labels and station distance limit match Ruby", function () {
  var context = {};
  context.window = context;
  var shared = panelSource.start(context, ["features/climate/shared"])["features/climate/shared"];

  var rubyZones = fs.readFileSync(path.join(root, "src/ph_composer/features/climate/site/climate_zones.rb"), "utf8");
  var pairs = [], match, pattern = /(\d+) => "([^"]+)"/g;
  while ((match = pattern.exec(rubyZones))) pairs.push([Number(match[1]), match[2]]);
  assert.deepStrictEqual(plain(shared.ZONES), pairs);

  var vectors = readJson("tests/support/map_ring_vectors.json");
  assert.strictEqual(shared.DISTANCE_LIMIT_KM, vectors.radius_km);
});

test("project details fields and their length limit match Ruby", function () {
  var context = { document: dom.buildDocument("") };
  context.window = context;
  var details = panelSource.start(context, ["features/project/details"])["features/project/details"];
  var stored = readJson("tests/fixtures/project/fields.json"), fields = [];
  details.PARTIES.forEach(function (party) {
    party.fields.forEach(function (field) { fields.push(party.id + "_" + field); });
  });

  assert.deepStrictEqual(fields, stored.fields);
  assert.strictEqual(details.MAX_LENGTH, stored.max_length);
});

test("Building Segment settings choices and defaults match Ruby fixtures", function () {
  var context = { document: dom.buildDocument("") };
  context.window = context;
  var stub = { register: function () {} };
  var modules = panelSource.start(context, [
    "features/programs/airtightness",
    "features/certification/section",
    "features/mechanical/segment_settings",
    "features/mechanical/segment_heat_pump"
  ], { segment_settings: stub, table_views: { heading: function () {} } });

  var airtightness = modules["features/programs/airtightness"];
  var airChoices = readJson("tests/fixtures/segments/airtightness_choices.json");
  assert.deepStrictEqual(plain(airtightness.BASES.map(function (p) { return p[0]; })), airChoices.bases);
  assert.deepStrictEqual(plain(airtightness.WIND_EXPOSURES.map(function (p) { return p[0]; })),
    airChoices.wind_exposures);
  assert.deepStrictEqual(plain(airtightness.DEFAULTS), airChoices.defaults);

  var cert = modules["features/certification/section"];
  var certChoices = readJson("tests/fixtures/segments/certification_choices.json");
  cert.FIELDS.forEach(function (field) {
    assert.deepStrictEqual(plain(field.values.map(function (p) { return p[0]; })), certChoices.choices[field.key],
      field.key);
  });
  var programs = cert.FIELDS.filter(function (field) { return field.key === "program"; })[0].values;
  programs.forEach(function (pair) { assert.equal(pair[1], certChoices.programs[pair[0]].label); });
  assert.deepStrictEqual(plain(cert.DEFAULTS), certChoices.defaults);
  // What a blank factor shows is what Ruby exports for it.
  Object.keys(certChoices.programs).forEach(function (program) {
    var published = certChoices.programs[program].grid_electricity["United States"];
    assert.strictEqual(cert.GRID_ELECTRICITY[program], published, program);
  });
  assert.strictEqual(cert.NOT_PUBLISHED, certChoices.factors.not_published);
  cert.FUELS.forEach(function (fuel) {
    var shown = Object.assign({}, fuel);
    delete shown.key; delete shown.label;
    assert.deepStrictEqual(plain(shown), certChoices.factors.common[fuel.key], fuel.key);
  });
  assert.deepStrictEqual(plain(cert.FUELS.map(function (fuel) { return fuel.key; })).sort(),
    Object.keys(certChoices.factors.common).sort());
  // Each limit, its fields and the default a blank one shows, as Ruby exports them.
  function limitFacts(spec) {
    return { id: spec.id, label: spec.label, field: spec.field, note: spec.note, quantity: spec.unit.quantity,
      default: spec.default };
  }
  assert.deepStrictEqual(plain(cert.LIMITS_FROM.map(function (pair) { return pair[0]; })), certChoices.limits.from);
  assert.deepStrictEqual(plain(cert.SPACE_CONDITIONING.map(limitFacts)), certChoices.limits.space_conditioning);
  Object.keys(certChoices.limits.source_energy).forEach(function (category) {
    assert.deepStrictEqual(plain(limitFacts(cert.SOURCE_ENERGY[category])),
      certChoices.limits.source_energy[category], category);
  });

  var mech = modules["features/mechanical/segment_settings"];
  var mechChoices = readJson("tests/fixtures/segments/mechanical_choices.json");
  assert.deepStrictEqual(plain(mech.BYPASS_MODES.map(function (p) { return p[0]; })), mechChoices.bypass_modes);
  assert.deepStrictEqual(plain(mech.DEFAULTS), mechChoices.defaults);
  var heatPump = modules["features/mechanical/segment_heat_pump"];
  assert.deepStrictEqual(plain(heatPump.DEFAULTS), mechChoices.heat_pump_defaults);
  assert.deepStrictEqual({ default_cop: heatPump.DEFAULT_COP, max_cop: heatPump.MAX_COP },
    mechChoices.dehumidification);
});

test("the Foundation section's types, values and defaults match Ruby's", function () {
  var context = { document: dom.buildDocument("") };
  context.window = context;
  var section = panelSource.start(context, ["features/foundation_interface/segment_section"])[
    "features/foundation_interface/segment_section"];
  var choices = readJson("tests/fixtures/segments/foundation_choices.json");
  assert.strictEqual(section.LIMIT, choices.limit);
  var types = {};
  section.TYPES.forEach(function (entry) { types[entry[0]] = { keys: entry[2], label: entry[1] }; });
  assert.deepStrictEqual(plain(types), choices.types);
  assert.deepStrictEqual(plain(section.TYPES.map(function (entry) { return entry[0]; })), Object.keys(choices.types));
  var values = {};
  Object.keys(section.VALUES).forEach(function (key) {
    var value = section.VALUES[key];
    values[key] = { above_zero: value.aboveZero, default: value.fallback, label: value.label,
      quantity: value.quantity };
  });
  assert.deepStrictEqual(plain(values), choices.values);
});

test("outline map borders decode the Python generator's encoded polyline rings", function () {
  var context = { document: dom.buildDocument("<html><body></body></html>") };
  context.window = context;
  dom.attachEvents(context);
  // Vectors pinned by tests/python/test_map_borders.py, one split across two lines as a long layer is.
  var modules = panelSource.start(context, ["outline_map"], { map_borders: { grid: 100,
    countries: ["gEoKwQ~W", "bBwB"], states: ["n}@f^SS?f@"] } });
  var map = modules.outline_map({});
  assert.strictEqual(map.root.querySelector(".phc-outline-map-countries").getAttribute("d"), "M1 -2L4 2L3.5 1.4Z");
  assert.strictEqual(map.root.querySelector(".phc-outline-map-states").getAttribute("d"), "M-10 5L-9.9 4.9L-9.9 5.1Z");
});
