"use strict";

var assert = require("assert");
var test = require("node:test");
var lintCss = require("../tools/lint_css");

test("all shipped panel stylesheets pass the CSS guardrail", function () {
  assert.strictEqual(lintCss.main([]), 0);
});

test("allows square corners with partial borders and rounded full-border resets", function () {
  var valid = [
    ".card { border-radius: 0; border-bottom: 1px solid var(--line); }",
    ".banner { border: 1px solid var(--warning-border); border-top: 0; border-radius: 0 0 6px 6px; }",
    "@media (max-width: 480px) { .row { border-radius: 0px 0px; border-left: 2px solid var(--red); } }",
  ].join("\n");
  assert.deepStrictEqual(lintCss.checkCssContent("features/test/sample.css", valid), []);
});

test("rejects non-zero border-radius combined with visible partial side borders", function () {
  var bad = [
    ".card {",
    "  border-radius: var(--radius-md);",
    "  border-left: 3px solid var(--red);",
    "}",
  ].join("\n");
  var errors = lintCss.checkCssContent("features/test/sample.css", bad);
  assert.strictEqual(errors.length, 1);
  assert.match(errors[0], /border-left/);
  assert.match(errors[0], /REVIEW\.md/);
});

test("rejects raw #hex color literals outside base.css and over file budget", function () {
  var bad = ".badge { color: #ff0000; }\n";
  var errors = lintCss.checkCssContent("features/test/sample.css", bad);
  assert.strictEqual(errors.length, 1);
  assert.match(errors[0], /base\.css/);

  assert.deepStrictEqual(lintCss.checkCssContent("base.css", ":root { --ink: #111111; }\n"), []);
});
