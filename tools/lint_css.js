"use strict";

// Lightweight CSS guardrail for src/ph_composer/html/**/*.css:
//   1. Border invariant (REVIEW.md / ph-composer-ui-polish): never combine a non-zero border-radius
//      with a visible partial side border (border-top/bottom/left/right/inline/inline-*/block/block-*,
//      or asymmetric border-width / border-style).
//   2. Raw #hex guard: keep existing files within their baseline budget and forbid new raw #hex
//      color literals in declaration values outside src/ph_composer/html/base.css.
//
// Usage:
//   node tools/lint_css.js [path ...]

var fs = require("fs");
var path = require("path");

var ROOT = path.resolve(__dirname, "..");
var HTML_ROOT = path.join(ROOT, "src", "ph_composer", "html");

var TOKEN_STYLESHEET = "base.css";
var HEX_BUDGET = Object.freeze({
  "agent_access/agent_access.css": 1,
  "drawing_dimensions.css": 4,
  "features/assemblies/assembly.css": 5,
  "features/piping/piping.css": 1,
  "features/programs/programs.css": 4,
  "features/thermal_bridges/thermal_bridges.css": 1,
  "features/windows/windows.css": 25,
  "library/library.css": 20,
  "outline_map.css": 1,
  "overlay.css": 23,
  "shell.css": 3,
  "table.css": 11,
});

var RADIUS_PROPS = new Set([
  "border-radius",
  "border-top-left-radius",
  "border-top-right-radius",
  "border-bottom-left-radius",
  "border-bottom-right-radius",
]);

var PARTIAL_BORDER_PROPS = new Set([
  "border-top",
  "border-bottom",
  "border-left",
  "border-right",
  "border-inline",
  "border-inline-start",
  "border-inline-end",
  "border-block",
  "border-block-start",
  "border-block-end",
  "border-top-width",
  "border-bottom-width",
  "border-left-width",
  "border-right-width",
  "border-inline-width",
  "border-inline-start-width",
  "border-inline-end-width",
  "border-block-width",
  "border-block-start-width",
  "border-block-end-width",
  "border-top-style",
  "border-bottom-style",
  "border-left-style",
  "border-right-style",
  "border-inline-style",
  "border-inline-start-style",
  "border-inline-end-style",
  "border-block-style",
  "border-block-start-style",
  "border-block-end-style",
]);

var HEX_COLOR_RE =
  /(?:^|[^A-Za-z0-9_-])#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})(?![A-Za-z0-9_-])/g;

function stripComments(css) {
  return css.replace(/\/\*[\s\S]*?\*\//g, function (comment) {
    return comment.replace(/[^\n]/g, " ");
  });
}

function lineNumberAt(text, index) {
  var line = 1;
  for (var i = 0; i < index; i += 1) {
    if (text.charCodeAt(i) === 10) line += 1;
  }
  return line;
}

function parseRuleBlocks(css) {
  var cleaned = stripComments(css);
  var rules = [];
  var stack = [];
  var quote = null;
  var parens = 0;
  var segmentStart = 0;

  for (var i = 0; i < cleaned.length; i += 1) {
    var ch = cleaned[i];
    if (quote) {
      if (ch === "\\" && i + 1 < cleaned.length) i += 1;
      else if (ch === quote) quote = null;
      continue;
    }
    if (ch === "\"" || ch === "'") {
      quote = ch;
      continue;
    }
    if (ch === "(") { parens += 1; continue; }
    if (ch === ")" && parens > 0) { parens -= 1; continue; }
    if (parens > 0) continue;

    if (ch === ";" && cleaned.slice(segmentStart, i).trimStart().charAt(0) === "@") {
      segmentStart = i + 1;
    } else if (ch === "{") {
      var prelude = cleaned.slice(segmentStart, i).trim();
      var isAtGroup = prelude.charAt(0) === "@";
      stack.push({ prelude: prelude, isAtGroup: isAtGroup, bodyStart: i + 1, line: lineNumberAt(cleaned, i) });
      segmentStart = i + 1;
    } else if (ch === "}") {
      var frame = stack.pop();
      if (frame && !frame.isAtGroup) {
        rules.push({
          selector: frame.prelude,
          line: frame.line,
          declarations: parseDeclarations(cleaned.slice(frame.bodyStart, i)),
        });
      }
      segmentStart = i + 1;
    }
  }
  return rules;
}

function parseDeclarations(body) {
  var declarations = [];
  var quote = null;
  var parens = 0;
  var start = 0;

  function pushChunk(end) {
    var raw = body.slice(start, end).trim();
    if (!raw) return;
    var colon = raw.indexOf(":");
    if (colon <= 0) return;
    declarations.push({
      prop: raw.slice(0, colon).trim().toLowerCase(),
      value: raw.slice(colon + 1).trim(),
    });
  }

  for (var i = 0; i < body.length; i += 1) {
    var ch = body[i];
    if (quote) {
      if (ch === "\\" && i + 1 < body.length) i += 1;
      else if (ch === quote) quote = null;
      continue;
    }
    if (ch === "\"" || ch === "'") { quote = ch; continue; }
    if (ch === "(") { parens += 1; continue; }
    if (ch === ")" && parens > 0) { parens -= 1; continue; }
    if (parens === 0 && ch === ";") {
      pushChunk(i);
      start = i + 1;
    }
  }
  pushChunk(body.length);
  return declarations;
}

function cleanCssValue(raw) {
  return raw.replace(/!important\s*$/i, "").trim().toLowerCase();
}

function splitCssTokens(value) {
  var tokens = [];
  var current = "";
  var parens = 0;
  var quote = null;
  for (var i = 0; i < value.length; i += 1) {
    var ch = value[i];
    if (quote) {
      current += ch;
      if (ch === "\\" && i + 1 < value.length) { current += value[i + 1]; i += 1; }
      else if (ch === quote) quote = null;
      continue;
    }
    if (ch === "\"" || ch === "'") { quote = ch; current += ch; continue; }
    if (ch === "(") { parens += 1; current += ch; continue; }
    if (ch === ")" && parens > 0) { parens -= 1; current += ch; continue; }
    if (parens === 0 && /\s/.test(ch)) {
      if (current) { tokens.push(current); current = ""; }
      continue;
    }
    current += ch;
  }
  if (current) tokens.push(current);
  return tokens;
}

function isZeroLength(token) {
  return /^0(?:[a-z%]+)?$/.test(token);
}

function isInvisibleKeyword(token) {
  return token === "none" || token === "hidden" || token === "transparent" ||
    token === "initial" || token === "unset" || token === "inherit";
}

function isZeroRadiusValue(raw) {
  var value = cleanCssValue(raw);
  if (!value || isInvisibleKeyword(value)) return true;
  var parts = value.replace(/\//g, " ").trim().split(/\s+/);
  return parts.every(isZeroLength);
}

function isVisiblePartialBorderValue(raw) {
  var value = cleanCssValue(raw);
  if (!value) return false;
  var tokens = splitCssTokens(value);
  if (tokens.length === 0) return false;
  if (tokens.some(isInvisibleKeyword)) return false;
  if (tokens.some(isZeroLength)) return false;
  return true;
}

function isAsymmetricMultiValue(raw, invisibleFn) {
  var tokens = splitCssTokens(cleanCssValue(raw));
  if (tokens.length <= 1) return false;
  var hasInvisible = tokens.some(invisibleFn);
  var hasVisible = tokens.some(function (token) { return !invisibleFn(token); });
  return hasInvisible && hasVisible;
}

function analyzeBorderRule(rule) {
  var radiusByProp = Object.create(null);
  var partialByProp = Object.create(null);
  var asymmetricWidth = false;
  var asymmetricStyle = false;

  rule.declarations.forEach(function (decl) {
    if (RADIUS_PROPS.has(decl.prop)) {
      radiusByProp[decl.prop] = decl.value;
    } else if (PARTIAL_BORDER_PROPS.has(decl.prop)) {
      partialByProp[decl.prop] = decl.value;
    } else if (decl.prop === "border-width") {
      asymmetricWidth = isAsymmetricMultiValue(decl.value, isZeroLength);
    } else if (decl.prop === "border-style") {
      asymmetricStyle = isAsymmetricMultiValue(decl.value, isInvisibleKeyword);
    } else if (decl.prop === "border") {
      Object.keys(partialByProp).forEach(function (key) { delete partialByProp[key]; });
      asymmetricWidth = false;
      asymmetricStyle = false;
    }
  });

  var hasRadius = Object.keys(radiusByProp).some(function (prop) {
    return !isZeroRadiusValue(radiusByProp[prop]);
  });
  if (!hasRadius) return [];

  var bad = Object.keys(partialByProp).filter(function (prop) {
    return isVisiblePartialBorderValue(partialByProp[prop]);
  });
  if (asymmetricWidth) bad.push("border-width");
  if (asymmetricStyle) bad.push("border-style");
  return bad;
}

function countDeclarationHexColors(rules) {
  var count = 0;
  rules.forEach(function (rule) {
    rule.declarations.forEach(function (decl) {
      var sanitized = decl.value
        .replace(/url\((?:"[^"]*"|'[^']*'|[^)]*)\)/gi, "url()")
        .replace(/"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'/g, "\"\"");
      var matches = sanitized.match(HEX_COLOR_RE);
      if (matches) count += matches.length;
    });
  });
  return count;
}

function checkCssContent(relPath, css) {
  var errors = [];
  var rules = parseRuleBlocks(css);
  var tokens = new Set();
  rules.forEach(function (rule) {
    rule.declarations.forEach(function (decl) {
      if (!/^--(interaction|drawing)-highlight(-|$)/.test(decl.prop)) return;
      if (relPath !== TOKEN_STYLESHEET || rule.selector !== ":root" || tokens.has(decl.prop)) {
        errors.push(relPath + ":" + rule.line + ": define " + decl.prop + " only once on :root in base.css");
      }
      tokens.add(decl.prop);
    });
    var partialSides = analyzeBorderRule(rule);
    if (partialSides.length > 0) {
      errors.push(relPath + ":" + rule.line + ": rounded selector \"" + rule.selector + "\" sets partial " +
        partialSides.join(", ") + " alongside non-zero border-radius. Square the corners (border-radius: 0) or " +
        "use a full perimeter border (REVIEW.md; .agents/skills/ph-composer-ui-polish/SKILL.md).");
    }
  });

  if (relPath !== TOKEN_STYLESHEET) {
    var hexCount = countDeclarationHexColors(rules);
    var budget = Object.prototype.hasOwnProperty.call(HEX_BUDGET, relPath) ? HEX_BUDGET[relPath] : 0;
    if (hexCount > budget) {
      errors.push(relPath + ": found " + hexCount + " raw #hex color literal(s) (budget " + budget +
        "). Use design tokens from src/ph_composer/html/base.css instead.");
    }
  }
  return errors;
}

function collectCssFiles(dir, out) {
  fs.readdirSync(dir, { withFileTypes: true }).forEach(function (entry) {
    var full = path.join(dir, entry.name);
    if (entry.isDirectory()) collectCssFiles(full, out);
    else if (entry.name.endsWith(".css")) out.push(full);
  });
  return out;
}

function resolveTargets(args) {
  if (args && args.length > 0) {
    return args.map(function (arg) {
      return path.resolve(ROOT, arg);
    }).filter(function (full) {
      return full.startsWith(HTML_ROOT + path.sep) && full.endsWith(".css") && fs.existsSync(full);
    }).sort();
  }
  return collectCssFiles(HTML_ROOT, []).sort();
}

function main(argv) {
  var targets = resolveTargets(argv || process.argv.slice(2));
  var errors = [];
  targets.forEach(function (full) {
    var rel = path.relative(HTML_ROOT, full).split(path.sep).join("/");
    errors = errors.concat(checkCssContent(rel, fs.readFileSync(full, "utf8")));
  });
  if (errors.length > 0) {
    errors.forEach(function (line) { console.error(line); });
    console.error("lint-css: " + errors.length + " violation(s)");
    return 1;
  }
  console.log("lint-css: ok (" + targets.length + " file(s))");
  return 0;
}

module.exports = {
  checkCssContent: checkCssContent,
  parseRuleBlocks: parseRuleBlocks,
  isZeroRadiusValue: isZeroRadiusValue,
  isVisiblePartialBorderValue: isVisiblePartialBorderValue,
  HEX_BUDGET: HEX_BUDGET,
  main: main,
};

if (require.main === module) process.exit(main());
