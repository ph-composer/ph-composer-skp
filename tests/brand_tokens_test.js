"use strict";

/* Guards the in-app panel colour and typography tokens:
   SketchUp greys for large surfaces, espresso for structural chrome, contrast-safe green for
   checkboxes, red/amber retained for errors/warnings, and zero retired teal literals. */

var assert = require("assert");
var fs = require("fs");
var path = require("path");
var test = require("node:test");
var panelFiles = require("./support/panel_files");

var RETIRED_PATTERNS = [
  /#075360/i,
  /#064550/i,
  /#e3eff1/i,
  /#edf6f7/i,
  /#e6f1f3/i,
  /#233c43/i,
  /#f5f9fa/i,
  /#eef7f5/i,
  /#132a2b/i,
  /%23132a2b/i,
  /rgb\(\s*19\s*,\s*42\s*,\s*43\s*\)/i,
  /#10242c/i,
  /#3a4a51/i,
  /#20363a/i,
  /#314e50/i,
  /#425a60/i,
  /#1e2931/i,
  /#edf1f2/i,
  /#53676e/i,
  /#8c989e/i,
  /#8a979c/i,
  /#40535a/i,
  /--green(?:-dark)?\b/
];

function linearChannel(hexByte) {
  var c = parseInt(hexByte, 16) / 255;
  return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

function luminance(hex) {
  assert.match(hex, /^#[0-9a-f]{6}$/i, "expected 6-digit hex colour, got " + hex);
  var r = linearChannel(hex.slice(1, 3));
  var g = linearChannel(hex.slice(3, 5));
  var b = linearChannel(hex.slice(5, 7));
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

function contrastRatio(hexA, hexB) {
  var l1 = luminance(hexA);
  var l2 = luminance(hexB);
  var hi = Math.max(l1, l2);
  var lo = Math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

function parseRootTokens(css) {
  var rootMatch = /:root\s*\{([^}]*)\}/.exec(css);
  assert.ok(rootMatch, "expected :root block in base.css");
  var tokens = Object.create(null);
  var re = /(--[a-z0-9-]+)\s*:\s*([^;]+);/gi;
  var match;
  while ((match = re.exec(rootMatch[1]))) {
    tokens[match[1]] = match[2].trim();
  }
  return tokens;
}

test("no panel stylesheet contains retired teal colours or legacy --green tokens", function () {
  var stylesheets = fs.readdirSync(panelFiles.html, { recursive: true }).filter(function (name) {
    return path.extname(name) === ".css";
  }).sort();
  assert.ok(stylesheets.length >= 20, "expected all panel stylesheets to be scanned");
  var violations = [];
  stylesheets.forEach(function (name) {
    var source = fs.readFileSync(path.join(panelFiles.html, name), "utf8");
    RETIRED_PATTERNS.forEach(function (pattern) {
      if (pattern.test(source)) violations.push(name + " matches " + pattern);
    });
  });
  assert.deepStrictEqual(violations, [], "retired palette tokens remain:\n  " + violations.join("\n  "));
});

test("base.css defines panel palette and system-font tokens with WCAG AA contrast", function () {
  var css = fs.readFileSync(path.join(panelFiles.html, "base.css"), "utf8");
  var tokens = parseRootTokens(css);

  assert.strictEqual(tokens["--interaction-highlight"], "#33261d");
  assert.strictEqual(tokens["--chosen-accent"], "#7d9415");
  assert.strictEqual(tokens["--surface-alt"], "#f3f3f7");
  assert.strictEqual(tokens["--line"], "#e0e1e9");
  assert.strictEqual(tokens["--line-strong"], "#c9cdd2");
  assert.strictEqual(tokens["--muted-strong"], "#4a4d57");
  assert.strictEqual(tokens["--muted"], "#6a6e79");
  assert.strictEqual(tokens["--red"], "#a43a2d");
  assert.strictEqual(tokens["--error-surface"], "#fff0ed");
  assert.strictEqual(tokens["--amber"], "#a45d05");
  assert.strictEqual(tokens["--warning-surface"], "#fff0c2");
  assert.ok(tokens["--font-sans"].indexOf("-apple-system") >= 0, "panel keeps system font stack");

  // Text contrast >= 4.5:1 (WCAG AA)
  assert.ok(contrastRatio("#ffffff", tokens["--interaction-highlight"]) >= 4.5, "primary button white on espresso");
  assert.ok(contrastRatio(tokens["--ink"], "#ffffff") >= 4.5, "body ink on white");
  assert.ok(contrastRatio(tokens["--muted-strong"], tokens["--surface-alt"]) >= 4.5, "header ink on surface-alt");
  assert.ok(contrastRatio(tokens["--muted"], tokens["--surface-alt"]) >= 4.5, "muted ink on surface-alt");
  assert.ok(contrastRatio(tokens["--red"], tokens["--error-surface"]) >= 4.5, "error text on error surface");
  assert.ok(contrastRatio(tokens["--warning-ink"], tokens["--warning-surface"]) >= 4.5,
    "warning text on warning surface");
  // Non-text UI control contrast >= 3.0:1 (WCAG AA)
  assert.ok(contrastRatio(tokens["--chosen-accent"], "#ffffff") >= 3.0, "checkbox green on white");
  assert.ok(contrastRatio(tokens["--chosen-accent"], tokens["--surface-alt"]) >= 3.0, "checkbox green on checked row");
  assert.ok(contrastRatio(tokens["--chosen-accent-dark"], "#efeeed") >= 3.0,
    "menu checkmark green on pressed espresso tint");
  assert.ok(contrastRatio(tokens["--muted"], tokens["--surface-alt"]) >= 3.0,
    "unchecked checkbox border on grey header");
  assert.ok(contrastRatio(tokens["--muted-strong"], "#efeeed") >= 4.5,
    "menu state value on tinted hover/focus");
});

test("empty states use the crane mark and Support dialog uses the green Lift mark", function () {
  var tableCss = fs.readFileSync(path.join(panelFiles.html, "table.css"), "utf8");
  var shellCss = fs.readFileSync(path.join(panelFiles.html, "shell.css"), "utf8");
  var supportCss = fs.readFileSync(path.join(panelFiles.html, "support", "support.css"), "utf8");
  assert.ok(tableCss.indexOf('url("brand/crane.svg")') >= 0, "table empty state uses crane mark");
  assert.ok(shellCss.indexOf('url("brand/crane.svg")') >= 0, "no-model state uses crane mark");
  assert.ok(supportCss.indexOf('url("../brand/lift-plain.svg")') >= 0, "Support dialog uses green Lift mark");
  assert.ok(fs.existsSync(path.join(panelFiles.html, "brand", "crane.svg")), "vendored crane SVG exists");
  assert.ok(fs.existsSync(path.join(panelFiles.html, "brand", "lift-plain.svg")),
    "vendored green plain Lift SVG exists");
});
