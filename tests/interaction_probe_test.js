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
  const mark = probe.before(1, message);
  probe.receive(() => probe.render(apply), {});
  probe.after(mark, delivered, expected, false);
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

reports.length = 0;
const outer = probe.before(1, 7);
probe.receive(() => {
  deliver(8, () => { panel.state = { session: "current", edit_path: ["Zone"] }; });
}, {});
probe.after(outer, true, expected, false);
while (frames.length) frames.shift()();
assert.deepEqual(reports.map((row) => [row[1], row[2], row[6], row[7]]), [
  [8, "receive", "applied", true], [7, "receive", "obsolete", false], [8, "frame", "applied", true]
]);

reports.length = 0;
deliver(9, () => {
  panel.state = { session: "current", edit_path: ["Intermediate"] };
  deliver(10, () => { panel.state = { session: "current", edit_path: ["Zone"] }; });
});
while (frames.length) frames.shift()();
assert.deepEqual(reports.map((row) => [row[1], row[2], row[6], row[7]]), [
  [10, "receive", "applied", true], [9, "receive", "superseded", false], [10, "frame", "applied", true]
]);

reports.length = 0;
const untracked = probe.before(1, 11);
probe.receive(() => probe.receive(() => probe.render(() => {
  panel.state = { session: "current", edit_path: ["Zone"] };
}), {}), {});
probe.after(untracked, true, expected, false);
assert.deepEqual(reports[0].slice(6), ["obsolete", false, [[], 0]]);
assert.equal(frames.length, 0);

function stateFrameAfterResult(message, repaint) {
  reports.length = 0;
  deliver(message, () => { panel.state = { session: "current", edit_path: ["Zone"] }; });
  const result = probe.before(1, message + 1);
  let delivered = false;
  try {
    probe.receive(() => probe.render(() => {
      panel.state = { ...panel.state, ui: { actionResult: "ok" } };
      repaint();
    }), {});
    delivered = true;
  } finally {
    probe.after(result, delivered, expected, true);
    while (frames.length) frames.shift()();
  }
}

stateFrameAfterResult(12, () => {});
assert.deepEqual(reports.map((row) => [row[2], row[6], row[7]]), [
  ["receive", "applied", true], ["command_result", "applied", null], ["frame", "applied", true]
]);
stateFrameAfterResult(14, () => context.window.console.error('panel section "example" failed to render'));
assert.deepEqual(reports.map((row) => [row[2], row[6], row[7]]), [
  ["receive", "applied", true], ["command_result", "render_failed", null], ["frame", "render_failed", false]
]);
assert.throws(() => stateFrameAfterResult(16, () => { throw new Error("render fault"); }), /render fault/);
assert.deepEqual(reports.map((row) => [row[2], row[6], row[7]]), [
  ["receive", "applied", true], ["command_result", "failed", null], ["frame", "render_failed", false]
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
const mark = liveProbe.before(2, 1);
applyShipped(2);
liveProbe.after(mark, true, [[["revision"], 2]], false);
assert.equal(shipped.state.revision, 2);
assert.equal(shippedPage.document.querySelector("[data-section='example.feedback']").textContent, "1");
assert.equal(sent.find((message) => message.type === "panel.diagnostic").payload.event, "panel_render_failed");
assert.equal(errors.length, 1);
assert.equal(shippedPage.console.error, logError);
assert.equal(frames.length, 0);
assert.deepEqual(productionReports, [[2, 1, "receive", 0, 0, "visible", "render_failed", false, [[], 0]]]);

// Distinguish queued command results, overlapping phase/section time and page-only repaints.
reports.length = 0;
let now = 30;
context.performance.now = () => now;
probe.activate(1, expected);
const command = probe.before(1, 6);
probe.receive(() => {
  probe.reducer(() => { now += 2; });
  panel.state = { ...panel.state };
  probe.render(() => {
    now += 1;
    probe.section("example.section", () => { now += 6; });
    now += 3;
  });
}, {});
probe.after(command, true, expected, true);
assert.deepEqual(reports.shift(), [1, 6, "command_result", 30, 12, "visible", "applied", null, [[
  ["reducer", null, 30, 2], ["section", "example.section", 33, 6], ["render", null, 32, 10]
], 0]]);
assert.equal(frames.length, 0);

// Untracked incoming messages should not be classified as local repaint activity.
probe.receive(() => probe.render(() => { now += 2; }), {});
assert.equal(reports.length, 0);
probe.render(() => probe.section("example.section", () => { now += 7; }));
assert.deepEqual(reports.shift(), [1, 1, "repaint", 44, 7, "visible", "applied", true,
  [[["section", "example.section", 44, 7]], 0]]);
frames.shift()();
now += 20;
frames.shift()();
assert.deepEqual(reports.shift(), [1, 1, "repaint_frame", 44, 27, "visible", "applied", true]);

probe.render(() => {
  for (let index = 0; index < 129; index += 1) probe.section("example.section", () => {});
});
const bounded = reports.shift()[8];
assert.equal(bounded[0].length, 128);
assert.equal(bounded[1], 1);
probe.deactivate(1);
assert.throws(() => probe.render(() => { throw new Error("should propagate"); }), /should propagate/);
while (frames.length) frames.shift()();
assert.equal(reports.length, 0);
