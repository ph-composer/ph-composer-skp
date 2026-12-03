"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const source = fs.readFileSync(path.join(__dirname, "../tools/hostkit/interaction_probe.js"), "utf8");
const panel = { state: { session: "current", edit_path: [] } };
const reports = [];
const frames = [];
const ready = [];
const context = {
  window: {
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
