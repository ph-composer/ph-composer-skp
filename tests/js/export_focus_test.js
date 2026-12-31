"use strict";
var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function setup() {
  var doc = dom.buildDocument(
    "<main><div class=\"panel-panes\"><div data-pane=\"export\">" +
    "<section data-section=\"export\"></section></div></div></main>"
  );
  var timers = [];
  var context = {
    document: doc,
    Intl: Intl,
    innerWidth: 1280,
    innerHeight: 800,
    setTimeout: function (fn) { timers.push(fn); return timers.length; },
    clearTimeout: function () {}
  };
  context.window = context;
  dom.attachEvents(context);
  var sent = [];
  context.sketchup = {
    ph_composer_message: function (raw) { sent.push(JSON.parse(raw)); }
  };
  var modules = panelSource.start(context, ["panel", "sections/export"]);
  var panel = modules.panel;
  var root = doc.querySelector("[data-section='export']");
  panel.receive({
    type: "panel.snapshot",
    payload: {
      session: "s1",
      revision: 1,
      sections: {},
      preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
    }
  });
  panel.showTab("export");
  function lastSent(type) {
    var list = sent.filter(function (msg) { return msg.type === type; });
    return list[list.length - 1];
  }
  function deliver(type, payload) {
    panel.receive({ type: type, payload: payload });
  }
  deliver("export.result", {
    request_id: lastSent("export.preflight").payload.request_id,
    session: "s1",
    outcome: {
      status: "completed",
      value: { findings: [], exporters: [{ name: "metr", label: "METr", format: "METr JSON" }], repairs: [] }
    }
  });
  deliver("export.result", {
    request_id: lastSent("export.latest").payload.request_id,
    session: "s1",
    outcome: { status: "completed", value: null }
  });
  return { doc: doc, root: root, sent: sent, timers: timers, lastSent: lastSent, deliver: deliver };
}

function buttonNamed(root, text) {
  return root.querySelectorAll("button").filter(function (node) { return node.textContent === text; })[0] || null;
}

test("Export tab moves focus from Export to Cancel export, holds it across status polls, and returns on finish",
  function () {
    var o = setup();
    var hb = buttonNamed(o.root, "Export HBJSON…");
    assert.ok(hb);
    hb.focus();
    hb.listeners.click({});

    // While waiting for native destination picker, button is disabled and Chromium blurs to body.
    o.doc.activeElement = o.doc.body;
    var start = o.lastSent("export.start");
    o.deliver("export.result", {
      request_id: start.payload.request_id,
      session: "s1",
      outcome: { status: "completed", value: { task_id: "t1", stage: "reading", cancellable: true, outcome: null } }
    });
    var cancel = buttonNamed(o.root, "Cancel export");
    assert.ok(cancel);
    assert.strictEqual(o.doc.activeElement, cancel, "focus moves to Cancel export when run starts");

    // Status poll repaints the tab: Cancel export keeps focus.
    o.timers.pop()();
    var status = o.lastSent("export.status");
    o.deliver("export.result", {
      request_id: status.payload.request_id,
      session: "s1",
      outcome: {
        status: "completed",
        value: { task_id: "t1", stage: "translating", cancellable: true, outcome: null }
      }
    });
    var cancelAfterPoll = buttonNamed(o.root, "Cancel export");
    assert.strictEqual(o.doc.activeElement, cancelAfterPoll, "Cancel export keeps focus across poll repaints");

    // Pressing Cancel export disables it, then returns focus to Export HBJSON when the run finishes.
    cancelAfterPoll.listeners.click({});
    o.doc.activeElement = o.doc.body;
    var cancelReq = o.lastSent("export.cancel");
    o.deliver("export.result", {
      request_id: cancelReq.payload.request_id,
      session: "s1",
      outcome: {
        status: "completed",
        value: { task_id: "t1", stage: "finished", cancellable: false,
          outcome: { status: "cancelled", message: "Export cancelled." } }
      }
    });
    var hbAfter = buttonNamed(o.root, "Export HBJSON…");
    assert.strictEqual(o.doc.activeElement, hbAfter, "focus returns to Export HBJSON after cancellation");
  });

test("Export tab returns focus to the Export button when destination selection is cancelled", function () {
  var o = setup();
  var metr = buttonNamed(o.root, "Export METr…");
  assert.ok(metr);
  metr.focus();
  metr.listeners.click({});
  o.doc.activeElement = o.doc.body;

  var start = o.lastSent("export.start");
  o.deliver("export.result", {
    request_id: start.payload.request_id,
    session: "s1",
    outcome: { status: "cancelled", message: "Export cancelled." }
  });
  var metrAfter = buttonNamed(o.root, "Export METr…");
  assert.strictEqual(o.doc.activeElement, metrAfter, "focus returns to Export METr after cancelled start");
});
