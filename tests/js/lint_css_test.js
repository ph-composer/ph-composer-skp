"use strict";

var assert = require("assert");
var test = require("node:test");
var lintCss = require("../../tools/lint_css");

test("all shipped panel stylesheets pass the CSS guardrail", function () {
  assert.strictEqual(lintCss.main([]), 0);
});

test("allows square corners, zero-width shorthands, and full-border resets", function () {
  var valid = [
    ".card { border-radius: 0; border-bottom: 1px solid var(--line); }",
    ".banner { border: 1px solid var(--warning-border); border-top: 0; border-radius: 0 0 6px 6px; }",
    ".zero-shorthand { border-radius: 4px; border-top: 0 solid red; }",
    ".reset-after { border-radius: 4px; border-left: 2px solid red; border: 1px solid var(--line); }",
    "@media (max-width: 480px) { .row { border-radius: 0px 0px; border-left: 2px solid var(--red); } }",
  ].join("\n");
  assert.deepStrictEqual(lintCss.checkCssContent("features/test/sample.css", valid), []);
});

test("rejects non-zero border-radius with physical, logical, or asymmetric partial borders", function () {
  var cases = [
    { css: ".card { border-radius: var(--radius-md); border-left: 3px solid var(--red); }", match: /border-left/ },
    { css: ".card { border-radius: 4px; border-inline: 1px solid; }", match: /border-inline/ },
    { css: ".card { border-radius: 4px; border-block: 1px solid; }", match: /border-block/ },
    { css: ".card { border-radius: 4px; border-style: solid; border-width: 0 0 1px; }", match: /border-width/ },
    { css: ".card { border-radius: 4px; border-width: 1px; border-style: solid none none none; }",
      match: /border-style/ },
    { css: "@import url(a.css); .x { border-radius: 4px; border-left: 1px solid; }", match: /border-left/ },
    { css: "@layer base; .x { border-radius: 4px; border-right: 1px solid; }", match: /border-right/ },
  ];
  cases.forEach(function (entry) {
    var errors = lintCss.checkCssContent("features/test/sample.css", entry.css);
    assert.strictEqual(errors.length, 1, entry.css);
    assert.match(errors[0], entry.match);
    assert.match(errors[0], /REVIEW\.md/);
  });
});

test("checks #hex color literals in declaration values only and enforces per-file budget", function () {
  assert.deepStrictEqual(lintCss.checkCssContent("features/test/sample.css", "#add-button { display: block; }\n"), []);
  assert.deepStrictEqual(lintCss.checkCssContent("base.css", ":root { --ink: #111111; }\n"), []);

  var bad = ".badge { color: #ff0000; }\n";
  var errors = lintCss.checkCssContent("features/test/sample.css", bad);
  assert.strictEqual(errors.length, 1);
  assert.match(errors[0], /base\.css/);

  // Budgeted file: 1 literal passes, 2 literals fail (`agent_access/agent_access.css` has budget 1).
  assert.deepStrictEqual(lintCss.checkCssContent("agent_access/agent_access.css", ".a { color: #111; }\n"), []);
  var over = lintCss.checkCssContent("agent_access/agent_access.css", ".a { color: #111; border-color: #222; }\n");
  assert.strictEqual(over.length, 1);
  assert.match(over[0], /budget 1/);
});

test("interaction and drawing tokens belong to one root declaration in base.css", function () {
  var base = "base.css";
  var root = ":root { --interaction-highlight: red; --drawing-highlight-tint: orange }";
  assert.deepStrictEqual(lintCss.checkCssContent(base, root), []);
  assert.strictEqual(lintCss.checkCssContent(base, root + root).length, 2);
  assert.strictEqual(lintCss.checkCssContent(base, root.replace(":root", ".card")).length, 2);
  assert.strictEqual(lintCss.checkCssContent("feature.css", root).length, 2);
  assert.deepStrictEqual(lintCss.checkCssContent("feature.css", ".card {color: var(--drawing-highlight)}"), []);
});
