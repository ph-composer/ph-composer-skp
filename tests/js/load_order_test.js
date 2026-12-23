"use strict";

/* The module registry (html/module.js) and the pages that use it. The registry refuses a graph it
   cannot build, and every panel file makes exactly one declaration named after its path. */

var assert = require("assert");
var childProcess = require("child_process");
var fs = require("fs");
var os = require("os");
var path = require("path");
var test = require("node:test");
var panelSource = require("../support/panel_source");
var manifest = require("../../tools/panel_manifest");

function registry() {
  var context = {};
  context.window = context;
  panelSource.load(context, "module.js");
  return context.PhComposerUI;
}

test("the registry builds dependencies first and hands their exports to the factory", function () {
  var ui = registry(), built = [];
  ui.define("b", ["a"], function (a) { built.push("b"); return { value: a.value + 1 }; });
  ui.define("a", [], function () { built.push("a"); return { value: 1 }; });
  assert.strictEqual(ui.start().b.value, 2);
  assert.deepStrictEqual(built, ["a", "b"]);
  assert.strictEqual(ui.start(), ui.start(), "start is idempotent");
  assert.strictEqual(ui.get("a").value, 1);
});

test("the registry refuses a missing dependency, a cycle, a duplicate and a late define", function () {
  var ui = registry();
  ui.define("a", ["missing"], function () {});
  assert.throws(function () { ui.start(); }, /"a" depends on undefined module "missing"/);

  ui = registry();
  ui.define("a", ["b"], function () {});
  ui.define("b", ["a"], function () {});
  assert.throws(function () { ui.start(); }, /dependency cycle a -> b -> a/);

  ui = registry();
  ui.define("a", [], function () {});
  assert.throws(function () { ui.define("a", [], function () {}); }, /defined twice/);
  assert.throws(function () { ui.get("a"); }, /before PhComposerUI.start/);
  ui.start();
  assert.throws(function () { ui.define("b", [], function () {}); }, /after PhComposerUI.start/);
  assert.throws(function () { ui.get("b"); }, /no module "b"/);
});

test("every panel file declares one module named after its path, and the graph builds", function () {
  var graph = manifest.graph();
  Object.keys(graph.definitions).forEach(function (name) {
    assert.strictEqual(graph.definitions[name].file, panelSource.sourcePath(name + ".js"));
  });
  assert.deepStrictEqual(Array.from(graph.order).sort(), Object.keys(graph.definitions).sort());
});

var dom = require("../support/dom_stub");
var markup = panelSource.markup("index.html");
var scripts = [];
markup.replace(/<script src="([^"]+)"><\/script>/g, function (tag, src) { scripts.push(src); return tag; });

test("index.html's script list is the generated order of every declared module", function () {
  var graph = manifest.graph();
  assert.strictEqual(manifest.render(markup, graph.order), markup, "run 'make panel-manifest' after a define changes");
  assert.deepStrictEqual(scripts, ["module.js"].concat(Array.from(graph.order).map(function (name) {
    return name + ".js";
  }), ["boot.js"]));
});

test("the page's scripts, run in their listed order, start every module and announce the panel", function () {
  var sent = [];
  var context = {
    document: dom.buildDocument(markup), Intl: Intl, setTimeout: setTimeout, clearTimeout: clearTimeout,
    sketchup: { ph_composer_message: function (message) { sent.push(JSON.parse(message)); } }
  };
  context.window = context;
  dom.attachEvents(context);
  // The stub's body is not the page's <body>, so it is given the entry the page names there.
  context.document.body.setAttribute("data-phc-entry", /<body[^>]* data-phc-entry="([^"]+)"/.exec(markup)[1]);
  scripts.forEach(function (src) { panelSource.load(context, src); });
  assert.deepStrictEqual(Object.keys(context.PhComposerUI.start()).sort(),
    Object.keys(manifest.graph().definitions).sort());
  assert.deepStrictEqual(sent.map(function (message) { return message.type; }), ["panel.ready"]);
});

test("panel manifest enforces non-feature isolation and cross-feature allowlist", function () {
  var definitions = manifest.graph(true).definitions;
  assert.deepStrictEqual(manifest.checkBoundaries(definitions), []);

  var badKit = manifest.checkBoundaries({
    "table": { dependencies: ["features/zones/zones"] }
  });
  assert.strictEqual(badKit.length, 1);
  assert.match(badKit[0], /non-feature module "table"/);

  var badFeature = manifest.checkBoundaries({
    "features/zones/view": { dependencies: ["features/spaces/view"] }
  });
  assert.strictEqual(badFeature.length, 1);
  assert.match(badFeature[0], /"zones -> spaces" is not in CROSS_FEATURE_ALLOWLIST/);

  var allowedFeature = manifest.checkBoundaries({
    "features/programs/multifamily_section": { dependencies: ["features/zones/segment_settings"] }
  });
  assert.deepStrictEqual(allowedFeature, []);
});

test("panel manifest forbids *.pure modules from depending on DOM, UI kit, or host modules", function () {
  var bad = manifest.checkBoundaries({
    "features/windows/calc.pure": { dependencies: ["dom", "panel", "library/store", "features/windows/cards.view"] }
  });
  assert.strictEqual(bad.length, 4);
  assert.match(bad[0], /pure module "features\/windows\/calc\.pure"/);
  assert.match(bad[0], /context\/CODING_STANDARDS\.md/);

  var realGraph = manifest.graph(true).definitions;
  var transitiveBad = manifest.checkBoundaries(Object.assign({}, realGraph, {
    "features/windows/calc.pure": { dependencies: ["build_label"] },
    "features/windows/indirect.pure": { dependencies: ["features/windows/helper"] },
    "features/windows/helper": { dependencies: ["dom"] }
  }));
  assert.strictEqual(transitiveBad.length, 2);
  assert.match(transitiveBad[0], /"build_label"/);
  assert.match(transitiveBad[1], /via "dom"/);

  var good = manifest.checkBoundaries({
    "features/windows/calc.pure": {
      dependencies: ["fields", "units", "snapshot", "unit_preferences", "features/windows/editor_shared.pure"]
    }
  });
  assert.deepStrictEqual(good, []);
});

test("eslint strips browser, timer, globalThis, and sketchup globals from *.pure.js modules", function (t) {
  var root = path.resolve(__dirname, "..", "..");
  var eslint = process.env.ESLINT || path.join(root, "node_modules", ".bin", "eslint");
  if (!fs.existsSync(eslint)) {
    t.skip("eslint is not installed");
    return;
  }
  var probe = [
    "PhComposerUI.define(\"features/windows/_probe.pure\", [], function () {",
    "  \"use strict\";",
    "  return [document, window, setTimeout, sketchup, globalThis.document];",
    "});",
    ""
  ].join("\n");
  var result = childProcess.spawnSync(
    eslint,
    ["--stdin", "--stdin-filename", "src/ph_composer/html/features/windows/_probe.pure.js"],
    { cwd: root, input: probe, encoding: "utf8" }
  );
  var output = result.stdout + result.stderr;
  assert.notStrictEqual(result.status, 0, "expected eslint to reject browser globals in *.pure.js");
  assert.match(output, /'document' is not defined/);
  assert.match(output, /'window' is not defined/);
  assert.match(output, /'setTimeout' is not defined/);
  assert.match(output, /'sketchup' is not defined/);
  assert.match(output, /'globalThis'/);
});

test("types/panel-modules.d.ts matches the declared panel module graph", function () {
  var names = Object.keys(manifest.graph(true).definitions).sort();
  var actual = fs.readFileSync(manifest.MODULE_TYPES, "utf8");
  assert.strictEqual(actual, manifest.renderModuleTypes(names),
    "run 'make panel-manifest' to update types/panel-modules.d.ts");
});

test("tsc rejects swapped PhComposerUI.define dependency order and bad payload types", function (t) {
  var root = path.resolve(__dirname, "..", "..");
  var tsc = process.env.TSC || path.join(root, "node_modules", ".bin", "tsc");
  if (!fs.existsSync(tsc)) {
    t.skip("typescript is not installed");
    return;
  }
  var tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "phc-tsc-check-"));
  try {
    var probe = path.join(tempDir, "probe.js");
    var tsconfig = path.join(tempDir, "tsconfig.json");
    fs.writeFileSync(probe, [
      "// @ts-check",
      "PhComposerUI.define(\"request\", [\"snapshot\", \"units\"], function (units, snapshot) {",
      "  return units.channel(null, function () {}, \"bad\");",
      "});",
      ""
    ].join("\n"));
    fs.writeFileSync(tsconfig, JSON.stringify({
      compilerOptions: {
        target: "ES2024", lib: ["ES2024", "DOM", "DOM.Iterable"],
        allowJs: true, checkJs: false, noEmit: true, strict: true, skipLibCheck: true
      },
      files: [
        path.join(root, "types", "panel-contracts.d.ts"),
        path.join(root, "types", "panel-modules.d.ts"),
        probe
      ]
    }));
    var result = childProcess.spawnSync(tsc, ["-p", tsconfig, "--noEmit"], { encoding: "utf8" });
    assert.notStrictEqual(result.status, 0, "expected tsc to reject swapped PhComposerUI.define dependencies");
    assert.match(result.stdout + result.stderr, /Property 'channel' does not exist/);

    var contractProbe = path.join(tempDir, "contract_probe.js");
    var contractConfig = path.join(tempDir, "contract_tsconfig.json");
    fs.writeFileSync(contractProbe, [
      "// @ts-check",
      "PhComposerUI.define(\"sections/overview\", [\"panel\", \"record_edits\"], function (panel, RecordEdits) {",
      "  panel.send(\"panel.typo\", {});",
      "  panel.send(\"panel.support\", {});",
      "  var msg = RecordEdits.normalizationError({ ok: false, message: \"bad\" });",
      "  return { msg: msg };",
      "});",
      ""
    ].join("\n"));
    fs.writeFileSync(contractConfig, JSON.stringify({
      compilerOptions: {
        target: "ES2024", lib: ["ES2024", "DOM", "DOM.Iterable"],
        allowJs: true, checkJs: false, noEmit: true, strict: true, skipLibCheck: true
      },
      files: [
        path.join(root, "types", "panel-contracts.d.ts"),
        path.join(root, "types", "panel-modules.d.ts"),
        contractProbe
      ]
    }));
    var contractResult = childProcess.spawnSync(tsc, ["-p", contractConfig, "--noEmit"], { encoding: "utf8" });
    var output = contractResult.stdout + contractResult.stderr;
    assert.notStrictEqual(contractResult.status, 0, "expected tsc to reject invalid panel.send calls");
    assert.match(output, /"panel\.typo"/);
    assert.match(output, /incident/);
    assert.doesNotMatch(output, /normalizationError/);
  } finally {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});
