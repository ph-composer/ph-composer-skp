// The panel is plain script files loaded by an HtmlDialog, not ES modules, and the runtime floor is
// Chromium 137 (SketchUp 2026, the compatibility floor). `ecmaVersion: 2025` is the newest syntax level
// that engine parses. context/CODING_STANDARDS.md "JavaScript" owns the rules a linter cannot express.

// Every panel file is one `PhComposerUI.define` call (html/module.js); the registry is the only global.
const PANEL_GLOBALS = {
  PhComposerUI: "writable",
};

// What the HtmlDialog gives a panel file, and what the Ruby side installs on it.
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
  sketchup: "readonly",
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
};

export default [
  {
    ignores: ["src/ph_composer/vendor/**", "vendor/**", "node_modules/**", "_private/**"],
  },
  {
    // The shipped panel.
    files: ["src/ph_composer/html/**/*.js"],
    languageOptions: {
      ecmaVersion: 2025,
      sourceType: "script",
      globals: { ...BROWSER_GLOBALS, ...PANEL_GLOBALS },
    },
    rules: SHARED_RULES,
  },
  {
    // Development pages and scripts that run in the panel's browser, held to the shipped panel's floor.
    files: ["tools/examples/**/*.js", "tools/ui-preview/**/*.js"],
    languageOptions: {
      ecmaVersion: 2025,
      sourceType: "script",
      globals: { ...BROWSER_GLOBALS, ...PANEL_GLOBALS },
    },
    rules: SHARED_RULES,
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
