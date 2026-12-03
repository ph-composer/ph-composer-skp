"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const dom = require("./support/dom_stub");
const panelSource = require("./support/panel_source");

const source = fs.readFileSync(path.join(__dirname, "../tools/hostkit/interaction_probe.js"), "utf8");
const panel = { state: { session: "current", edit_path: [] } };
const reports = [];
const frames = [];
const ready = [];
const context = {
  window: {
    console: { error() {} },
    sketchup: {
      ph_composer_perf: (report) => reports.push(JSON.parse(report)),
      ph_composer_perf_ready: (sha) => ready.push(sha)
    }
  },
  phcProbeHash: "source SHA",
  PhComposerUI: { get: () => panel },
  document: { visibilityState: "visible" },
  performance: { now: () => 0 },
  requestAnimationFrame: (callback) => frames.push(callback)
};
vm.runInNewContext(source, context);
vm.runInNewContext(source, { ...context, phcProbeHash: "different SHA" });
assert.deepEqual(ready, ["source SHA"]);
const probe = context.window.PhComposerInteractionProbe;
const expected = [[["session"], "current"], [["edit_path"], ["Zone"]]];
function deliver(message, apply, delivered = true) {
  const mark = probe.before();
  apply();
  probe.after(1, message, mark, delivered, expected);
}

deliver(1, () => { panel.state = { session: "current", edit_path: ["Zone"] }; });
deliver(2, () => { panel.state = { session: "current", edit_path: ["Different Zone"] }; });
deliver(3, () => {}); // Reducer ignored a stale update.
deliver(4, () => { panel.state = { session: "current", edit_path: ["Zone"] }; }, false);
deliver(5, () => { panel.state = { session: "current", edit_path: ["Zone"] }; });
// An unrelated action result may replace the root object before the frame.
panel.state = { ...panel.state, ui: { actionResult: "ok" } };
while (frames.length) frames.shift()();

const outcomes = reports.map(([run, message, stage, started, elapsed, visibility, disposition, matched]) => {
  assert.equal(run, 1);
  assert.equal(started + elapsed, 0);
  assert.equal(visibility, "visible");
  return [message, stage, disposition, matched];
});
assert.deepEqual(outcomes, [
  [1, "receive", "applied", true],
  [2, "receive", "applied", false],
  [3, "receive", "obsolete", false],
  [4, "receive", "failed", false],
  [5, "receive", "applied", true],
  [1, "frame", "superseded", false],
  [2, "frame", "superseded", false],
  [5, "frame", "applied", true]
]);

// Exercise the shipping renderer's error path. The reducer advances, while the section
// retains its old DOM and the normal host diagnostic still ships.
const productionReports = [];
const sent = [];
const errors = [];
const logError = (...args) => errors.push(args);
const shippedPage = {
  ...context,
  console: { error: logError },
  document: dom.buildDocument(panelSource.markup("index.html")),
  Intl,
  setTimeout,
  clearTimeout,
  sketchup: {
    ph_composer_message: (message) => sent.push(JSON.parse(message)),
    ph_composer_perf: (report) => productionReports.push(JSON.parse(report)),
    ph_composer_perf_ready() {}
  }
};
shippedPage.window = shippedPage;
shippedPage.document.visibilityState = "visible";
dom.attachEvents(shippedPage);
const shipped = panelSource.start(shippedPage, ["panel"]).panel;
shipped.section("example.feedback", (root, state) => {
  if (state.revision === 2) throw new Error("private render failure");
  root.textContent = String(state.revision);
});
function applyShipped(revision) {
  shipped.receive({ type: "panel.snapshot", payload: {
    session: "current", revision, edit_path: ["Zone"], sections: {},
    preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
  } });
}
applyShipped(1);
vm.runInNewContext(source, shippedPage);
const liveProbe = shippedPage.PhComposerInteractionProbe;
const mark = liveProbe.before();
applyShipped(2);
liveProbe.after(2, 1, mark, true, [[["revision"], 2]]);
assert.equal(shipped.state.revision, 2);
assert.equal(shippedPage.document.querySelector("[data-section='example.feedback']").textContent, "1");
assert.equal(sent.find((message) => message.type === "panel.diagnostic").payload.event, "panel_render_failed");
assert.equal(errors.length, 1);
assert.equal(shippedPage.console.error, logError);
assert.equal(frames.length, 0);
assert.deepEqual(productionReports, [[2, 1, "receive", 0, 0, "visible", "render_failed", false]]);
