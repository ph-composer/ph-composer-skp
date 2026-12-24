"use strict";

/* What a view adds about its own request that did not complete, beside the notice panel.js shows. */

var assert = require("assert");
var test = require("node:test");
var panelSource = require("../support/panel_source");

var context = { Intl: Intl };
context.window = context;
var snapshot = panelSource.start(context, ["units", "snapshot"]).snapshot;

test("a view leaves a failure with an incident to the panel and says every other complaint itself", function () {
  function said(outcome) { return snapshot.complaint(outcome, "It did not run."); }
  assert.strictEqual(said({ status: "failed", message: "It broke.", detail: { incident: "PHC-3FA9C1" } }), null);
  assert.strictEqual(said({ status: "completed", message: "Done." }), null);
  assert.strictEqual(said({ status: "refused", message: "It is locked.", detail: null }), "It is locked.");
  assert.strictEqual(said({ status: "failed", code: "request.abandoned", message: "Not known." }), "Not known.");
  assert.strictEqual(said({ status: "refused" }), "It did not run.");
});
