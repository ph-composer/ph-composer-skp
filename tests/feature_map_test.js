"use strict";

var assert = require("node:assert/strict");
var fs = require("node:fs");
var path = require("node:path");
var test = require("node:test");
var manifest = require("../tools/panel_manifest");
var fuzzRng = require("../tools/ui-preview/support/fuzz_rng.cjs");

var ROOT = path.resolve(__dirname, "..");
var MAP_PATH = path.join(ROOT, "tools", "ui-preview", "feature_map.json");

test("every js_module in feature_map.json is a declared panel module", function () {
  var map = JSON.parse(fs.readFileSync(MAP_PATH, "utf8"));
  var definitions = manifest.graph(true).definitions;
  var entries = map.tabs.concat(map.dialogs);
  map.tabs.forEach(function (tab) { entries = entries.concat(tab.subtabs || []); });

  entries.forEach(function (entry) {
    entry.js_modules.forEach(function (file) {
      var moduleId = file.replace(/\.js$/, "");
      assert.ok(Object.prototype.hasOwnProperty.call(definitions, moduleId),
        entry.id + " references undeclared panel module \"" + moduleId + "\" (" + file + ")");
    });
  });
});

test("fuzz_rng produces identical sequences for the same seed and diverges across seeds", function () {
  var seqA = [];
  var seqB = [];
  var seqC = [];
  var rngA = fuzzRng.createRng(20261218);
  var rngB = fuzzRng.createRng(20261218);
  var rngC = fuzzRng.createRng(42);
  for (var i = 0; i < 20; i += 1) {
    seqA.push(rngA.int(1000));
    seqB.push(rngB.int(1000));
    seqC.push(rngC.int(1000));
  }
  assert.deepStrictEqual(seqA, seqB);
  assert.notDeepStrictEqual(seqA, seqC);

  var cfg = fuzzRng.parseConfig({ UI_FUZZ_SEED: "42", UI_FUZZ_STEPS: "10", UI_FUZZ_FIXTURES: "rich",
    UI_FUZZ_SIZES: "360x520" }, [[1280, 800]]);
  assert.strictEqual(cfg.seed, 42);
  assert.strictEqual(cfg.steps, 10);
  assert.deepStrictEqual(cfg.fixtures, ["rich"]);
  assert.deepStrictEqual(cfg.sizes, [[360, 520]]);
  assert.match(fuzzRng.replayCommand(cfg), /UI_FUZZ_SEED=42 UI_FUZZ_STEPS=10/);

  assert.throws(function () {
    fuzzRng.parseConfig({ UI_FUZZ_FIXTURES: "emty" }, [[1280, 800]]);
  }, /unknown UI_FUZZ_FIXTURES emty/);
});
