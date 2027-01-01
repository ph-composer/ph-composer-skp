"use strict";

/* Pure rules for Face opaque_shading_factor formatting, validation, eligibility and selection summary. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function shading() {
  var context = { document: dom.buildDocument("") };
  context.window = context;
  return panelSource.start(context, ["features/zones/opaque_shading.pure"])["features/zones/opaque_shading.pure"];
}

test("eligibility admits only Outdoors Wall, RoofCeiling and Floor Faces", function () {
  var s = shading();
  assert.strictEqual(s.isEligible({ face_type: "Wall", boundary_condition: "Outdoors" }), true);
  assert.strictEqual(s.isEligible({ face_type: "RoofCeiling", boundary_condition: "Outdoors" }), true);
  assert.strictEqual(s.isEligible({ face_type: "Floor", boundary_condition: "Outdoors" }), true);
  assert.strictEqual(s.isEligible({ face_type: "Wall", boundary_condition: "Ground" }), false);
  assert.strictEqual(s.isEligible({ face_type: "Wall", boundary_condition: "Surface" }), false);
  assert.strictEqual(s.isEligible({ face_type: "Wall", boundary_condition: "Adiabatic" }), false);
  assert.strictEqual(s.isEligible({ face_type: "Wall", boundary_condition: "AttachedZone" }), false);
  assert.strictEqual(s.isEligible({ face_type: "AirBoundary", boundary_condition: "Outdoors" }), false);
  assert.strictEqual(s.isEligible({}), false);
});

test("parseInput accepts 0..1 decimals, treats blank as clear, and refuses invalid input", function () {
  var s = shading();
  assert.deepStrictEqual(JSON.parse(JSON.stringify(s.parseInput(""))), { ok: true, mode: "clear", value: null });
  assert.deepStrictEqual(JSON.parse(JSON.stringify(s.parseInput("   "))), { ok: true, mode: "clear", value: null });
  assert.deepStrictEqual(JSON.parse(JSON.stringify(s.parseInput("0"))), { ok: true, mode: "set", value: 0 });
  assert.deepStrictEqual(JSON.parse(JSON.stringify(s.parseInput("0.0"))), { ok: true, mode: "set", value: 0 });
  assert.deepStrictEqual(JSON.parse(JSON.stringify(s.parseInput(".4"))), { ok: true, mode: "set", value: 0.4 });
  assert.deepStrictEqual(JSON.parse(JSON.stringify(s.parseInput("1"))), { ok: true, mode: "set", value: 1 });
  assert.deepStrictEqual(JSON.parse(JSON.stringify(s.parseInput("1.0"))), { ok: true, mode: "set", value: 1 });

  ["-0.01", "1.01", "abc", "0.4px", "NaN", "Infinity", "1e2"].forEach(function (bad) {
    var parsed = s.parseInput(bad);
    assert.strictEqual(parsed.ok, false, "expected invalid for " + bad);
  });
});

test("formatFactor preserves 0 and explicit 1 without treating 0 as empty", function () {
  var s = shading();
  assert.strictEqual(s.hasFactor({ opaque_shading_factor: 0 }), true);
  assert.strictEqual(s.hasFactor({ opaque_shading_factor: 1 }), true);
  assert.strictEqual(s.hasFactor({}), false);
  assert.strictEqual(s.formatFactor(0), "0");
  assert.strictEqual(s.formatFactor(0.4), "0.4");
  assert.strictEqual(s.formatFactor(1), "1");
});

test("selectionSummary distinguishes explicit 1 from unset Default (1.0) as Mixed", function () {
  var s = shading();
  var ext = function (extra) {
    return { expected_values: Object.assign({ face_type: "Wall", boundary_condition: "Outdoors" }, extra) };
  };

  var bothUnset = s.selectionSummary([ext({}), ext({})]);
  assert.strictEqual(bothUnset.kind, "default");
  assert.strictEqual(bothUnset.placeholder, "Default (1.0)");
  assert.strictEqual(bothUnset.anySet, false);

  var bothOne = s.selectionSummary([ext({ opaque_shading_factor: 1 }), ext({ opaque_shading_factor: 1.0 })]);
  assert.strictEqual(bothOne.kind, "value");
  assert.strictEqual(bothOne.text, "1");
  assert.strictEqual(bothOne.anySet, true);

  var explicitOneAndUnset = s.selectionSummary([ext({ opaque_shading_factor: 1 }), ext({})]);
  assert.strictEqual(explicitOneAndUnset.kind, "mixed");
  assert.strictEqual(explicitOneAndUnset.placeholder, "Mixed");
  assert.strictEqual(explicitOneAndUnset.anySet, true);

  var withGround = s.selectionSummary([ext({ opaque_shading_factor: 0.4 }),
    { expected_values: { face_type: "Floor", boundary_condition: "Ground" } }]);
  assert.strictEqual(withGround.allEligible, false);
  assert.strictEqual(withGround.anyIneligible, true);
  assert.strictEqual(withGround.anySet, true);
});
