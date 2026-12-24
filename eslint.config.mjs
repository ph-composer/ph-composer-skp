import browserEvidence from "./tools/preview_rule.cjs";
import panelRules from "./tools/panel_rules.cjs";

// The panel is plain script files loaded by an HtmlDialog, not ES modules, and the runtime floor is
// Chromium 137 (SketchUp 2026, the compatibility floor). `ecmaVersion: 2025` is the newest syntax level
// that engine parses. context/CODING_STANDARDS.md "JavaScript" owns the rules a linter cannot express.

// Every panel file is one `PhComposerUI.define` call (html/module.js); the registry is the only global.
const PANEL_GLOBALS = {
  PhComposerUI: "writable",
};

// What the HtmlDialog gives a panel file. `sketchup` is declared only on the 4 host-bridge files below.
const BROWSER_GLOBALS = {
  console: "readonly",
  document: "readonly",
  window: "readonly",
  navigator: "readonly",
  location: "readonly",
  setTimeout: "readonly",
  clearTimeout: "readonly",
  setInterval: "readonly",
  clearInterval: "readonly",
  requestAnimationFrame: "readonly",
  cancelAnimationFrame: "readonly",
  getComputedStyle: "readonly",
  performance: "readonly",
  Image: "readonly",
  Event: "readonly",
  CustomEvent: "readonly",
  ClipboardEvent: "readonly",
  DataTransfer: "readonly",
  MutationObserver: "readonly",
  ResizeObserver: "readonly",
  XMLHttpRequest: "readonly",
  fetch: "readonly",
  URL: "readonly",
  Blob: "readonly",
  FileReader: "readonly",
};

const NODE_GLOBALS = {
  require: "readonly",
  module: "writable",
  exports: "writable",
  __dirname: "readonly",
  __filename: "readonly",
  process: "readonly",
  console: "readonly",
  Buffer: "readonly",
  URL: "readonly",
  setTimeout: "readonly",
  clearTimeout: "readonly",
  setImmediate: "readonly",
  global: "writable",
};

const SHARED_RULES = {
  "no-undef": "error",
  "no-unused-vars": ["error", { args: "none", caughtErrors: "none" }],
  "max-len": ["error", { code: 120, ignoreUrls: true }],
  "eqeqeq": ["error", "always", { null: "ignore" }],
  "no-dupe-keys": "error",
  "no-unreachable": "error",
  "no-constant-condition": "error",
  "no-eval": "error",
  "no-implied-eval": "error",
  "no-new-func": "error",
  "no-alert": "error",
};

const NO_NODELIST_FOREACH = {
  selector: "CallExpression[callee.property.name='forEach'][callee.object.callee.property.name='querySelectorAll']",
  message: "Use Array.prototype.forEach.call(root.querySelectorAll(...), ...) instead of NodeList.forEach " +
    "(context/CODING_STANDARDS.md).",
};

const NO_SKETCHUP_PROP = {
  object: "window",
  property: "sketchup",
  message: "Only the 4 host-bridge files (panel.js, agent_access/page.js, support/page.js, runtime/runtime.js) " +
    "may call window.sketchup.",
};

const NO_INNER_HTML_PROP = {
  property: "innerHTML",
  message: "Prefer dom.element(...) or ui.setSvgIcon(...) over .innerHTML (context/CODING_STANDARDS.md).",
};

const FEATURE_TIMER_GLOBALS = ["setTimeout", "setInterval", "requestAnimationFrame"];

const NO_FEATURE_TIMER_PROPS = FEATURE_TIMER_GLOBALS.map((name) => ({
  object: "window",
  property: name,
  message: "Avoid ad-hoc timers in html/features/; use request channels or explicit lifecycle hooks.",
}));

export default [
  {
    ignores: ["src/ph_composer/vendor/**", "vendor/**", "node_modules/**", "_private/**"],
  },
  {
    linterOptions: {
      reportUnusedDisableDirectives: "error",
    },
  },
  {
    files: ["tools/ui-preview/*_checks.cjs"],
    plugins: { preview: { rules: { "use-evidence": browserEvidence } } },
    rules: { "preview/use-evidence": "error" },
  },
  {
    // The shipped panel.
    files: ["src/ph_composer/html/**/*.js"],
    languageOptions: {
      ecmaVersion: 2025,
      sourceType: "script",
      globals: { ...BROWSER_GLOBALS, ...PANEL_GLOBALS },
    },
    plugins: { panel: { rules: panelRules } },
    rules: {
      ...SHARED_RULES,
      "panel/one-style": "error",
      "panel/no-native-title": "error",
      "no-restricted-syntax": ["error", NO_NODELIST_FOREACH],
      "no-restricted-properties": ["error", NO_SKETCHUP_PROP, NO_INNER_HTML_PROP],
    },
  },
  {
    // An iframe is named by its title. The other two predate the rule and still need the panel's tooltip.
    files: [
      "src/ph_composer/html/sections/export.js",
      "src/ph_composer/html/library/setup.js",
      "src/ph_composer/html/features/programs/schedule_editor.js",
    ],
    rules: { "panel/no-native-title": "off" },
  },
  {
    // The 4 host-bridge files that may touch `sketchup` / `window.sketchup`.
    files: [
      "src/ph_composer/html/panel.js",
      "src/ph_composer/html/agent_access/page.js",
      "src/ph_composer/html/support/page.js",
      "src/ph_composer/html/runtime/runtime.js",
    ],
    languageOptions: {
      globals: { sketchup: "readonly" },
    },
    rules: {
      "no-restricted-properties": ["error", NO_INNER_HTML_PROP],
    },
  },
  {
    // Allowlisted SVG icon/chevron kit sites that render trusted static icon markup via `.innerHTML`.
    files: [
      "src/ph_composer/html/icons.js",
      "src/ph_composer/html/overlay.js",
      "src/ph_composer/html/table.js",
      "src/ph_composer/html/sections/setup.js",
    ],
    rules: {
      "no-restricted-properties": ["error", NO_SKETCHUP_PROP],
    },
  },
  {
    // Feature modules may not introduce ad-hoc timers (`setTimeout`/`setInterval`/`requestAnimationFrame`).
    files: ["src/ph_composer/html/features/**/*.js"],
    rules: {
      "no-restricted-globals": ["error", ...FEATURE_TIMER_GLOBALS],
      "no-restricted-properties": ["error", NO_SKETCHUP_PROP, NO_INNER_HTML_PROP, ...NO_FEATURE_TIMER_PROPS],
    },
  },
  {
    // Audited feature timers: input debounce (grade_split), post-drag click suppression (layer_drag),
    // and deferred library startup after initial paint (programs/zones_view).
    files: [
      "src/ph_composer/html/features/zones/grade_split.js",
      "src/ph_composer/html/features/assemblies/layer_drag.js",
      "src/ph_composer/html/features/programs/zones_view.js",
    ],
    rules: {
      "no-restricted-globals": "off",
      "no-restricted-properties": ["error", NO_SKETCHUP_PROP, NO_INNER_HTML_PROP],
    },
  },
  {
    // Pure panel modules (`*.pure.js`) may not use browser, DOM, timer, or SketchUp host globals.
    files: ["src/ph_composer/html/**/*.pure.js"],
    languageOptions: {
      globals: {
        ...Object.fromEntries(Object.keys(BROWSER_GLOBALS).map((name) => [name, "off"])),
        globalThis: "off",
        sketchup: "off",
        ...PANEL_GLOBALS,
      },
    },
    rules: {
      ...SHARED_RULES,
      "no-restricted-globals": ["error", ...FEATURE_TIMER_GLOBALS, "globalThis"],
      "no-restricted-syntax": ["error", NO_NODELIST_FOREACH],
      "no-restricted-properties": ["error", NO_SKETCHUP_PROP, NO_INNER_HTML_PROP],
    },
  },
  {
    // Development pages and scripts that run in the panel's browser, held to the shipped panel's floor.
    files: ["tools/examples/**/*.js", "tools/ui-preview/**/*.js"],
    languageOptions: {
      ecmaVersion: 2025,
      sourceType: "script",
      globals: { ...BROWSER_GLOBALS, ...PANEL_GLOBALS },
    },
    rules: {
      ...SHARED_RULES,
      "no-restricted-syntax": ["error", NO_NODELIST_FOREACH],
    },
  },
  {
    // The offline suite and the Node tools.
    files: ["tests/**/*.js", "tools/**/*.js"],
    ignores: ["tools/examples/**/*.js", "tools/ui-preview/**/*.js"],
    languageOptions: {
      ecmaVersion: 2020,
      sourceType: "script",
      globals: { ...NODE_GLOBALS, ...PANEL_GLOBALS },
    },
    rules: SHARED_RULES,
  },
  {
    // The feedback relay runs in Cloudflare Workers. Its offline tests use Node's Web APIs.
    files: ["services/feedback/*.mjs"],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "module",
      globals: {
        ...NODE_GLOBALS,
        AbortSignal: "readonly",
        Headers: "readonly",
        ReadableStream: "readonly",
        Request: "readonly",
        Response: "readonly",
        TextDecoder: "readonly",
        TextEncoder: "readonly",
        btoa: "readonly",
        crypto: "readonly",
        fetch: "readonly",
        structuredClone: "readonly",
      },
    },
    rules: SHARED_RULES,
  },
];
