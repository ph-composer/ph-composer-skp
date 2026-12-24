"use strict";

var assert = require("node:assert/strict");
var fs = require("node:fs");
var path = require("node:path");
var test = require("node:test");
var manifest = require("../../tools/panel_manifest");
var fuzzRng = require("../../tools/ui-preview/support/fuzz_rng.cjs");

var ROOT = path.resolve(__dirname, "..", "..");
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

test("preview checks invoke the collector rather than only importing it", function (t) {
  var eslint = process.env.ESLINT || path.join(ROOT, "node_modules", ".bin", "eslint");
  if (!fs.existsSync(eslint)) return t.skip("eslint is not installed");
  var invoke = function (code) {
    return require("child_process").spawnSync(eslint,
      ["--stdin", "--stdin-filename", "tools/ui-preview/probe_checks.cjs"],
      { cwd: ROOT, input: code, encoding: "utf8" });
  };
  var header = 'const { check } = require("./support/browser_evidence.cjs");\n';
  var result = invoke(header + "// check({}, body);");
  assert.strictEqual(result.status, 1);
  assert.match(result.stdout, /preview\/use-evidence/);
  assert.strictEqual(invoke(header + "check({}, body);").status, 0);
});

test("panel lint refuses mixed syntax styles and native titles", function (t) {
  var eslint = process.env.ESLINT || path.join(ROOT, "node_modules", ".bin", "eslint");
  if (!fs.existsSync(eslint)) return t.skip("eslint is not installed");
  var lint = function (code) {
    var result = require("child_process").spawnSync(eslint,
      ["--stdin", "--stdin-filename", "src/ph_composer/html/features/zones/probe.js", "--format", "json"],
      { cwd: ROOT, input: code, encoding: "utf8" });
    return JSON.parse(result.stdout)[0].messages.map(function (message) { return message.ruleId; });
  };
  var frame = function (body) { return "PhComposerUI.define(\"probe\", [], function (ui) {\n" + body + "\n});\n"; };
  assert.deepStrictEqual(lint(frame("var a = 1; return a;")), []);
  assert.deepStrictEqual(lint(frame("const a = () => `x`; return a;")), []);
  assert.deepStrictEqual(lint(frame("var a = 1; const b = () => `x${a}`; return b;")),
    ["panel/one-style", "panel/one-style", "panel/one-style"]);
  assert.deepStrictEqual(lint(frame("var a = ui?.b ?? 1; return a;")), ["panel/one-style", "panel/one-style"]);
  assert.deepStrictEqual(lint(frame("this.title = ui.node;")), []);
  assert.deepStrictEqual(lint(frame("ui.node.title = \"Area \" + ui.area;")), ["panel/no-native-title"]);
  assert.deepStrictEqual(lint(frame("ui.tooltip(ui.node, \"Area\");")), []);
  assert.deepStrictEqual(lint(frame("ui.node.setAttribute(\"title\", \"Area\");")), ["panel/no-native-title"]);
});

test("the panel diff separates comments, runtime edits and same-line siblings", function (t) {
  var inspect;
  try { inspect = require("../../tools/panel_changes.cjs").inspect; } catch (error) {
    if (error.code === "MODULE_NOT_FOUND" && !process.env.CI) return t.skip("eslint is not installed");
    throw error;
  }
  var inline = "function label() { return 1; }";
  assert.deepStrictEqual(inspect(inline).lines, []);
  assert.deepStrictEqual(inspect("a(); b();").lines, [1]);
  assert.strictEqual(inspect("// @ts-check\n" + inline).signature, inspect(inline).signature);
  assert.notStrictEqual(inspect(inline).signature, inspect(inline.replace("1", "2")).signature);
});
