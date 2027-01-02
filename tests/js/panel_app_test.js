"use strict";

/* The panel page as one client: what it renders from a snapshot, what it sends, and what it refuses to
   paint. Each case builds a fresh page from the shipped index.html, so no state crosses cases. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function page(extra, stubs) {
  var sent = [];
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl,
    innerWidth: 1280, innerHeight: 800, setTimeout: setTimeout, clearTimeout: clearTimeout,
    sketchup: { ph_composer_message: function (message) { sent.push(JSON.parse(message)); } }
  };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["sections/shell", "sections/export", "request"].concat(extra || []), stubs);
  var panel = modules.panel;
  return {
    context: context, modules: modules, panel: panel, sent: sent,
    receive: function (type, payload) { panel.receive({ type: type, payload: payload }); },
    query: function (selector) { return context.document.querySelector(selector); },
    notice: function () { return context.document.querySelector(".phc-floating-notice"); }
  };
}

function snapshot(session, revision, extra) {
  return Object.assign({
    product: "PH-Composer", version: "0.1.0-dev", build: { build: "development", commit: null },
    session: session, revision: revision, file_name: "house.skp",
    edit_path: [], sections: {},
    preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
  }, extra || {});
}

function types(sent) { return sent.map(function (message) { return message.type; }); }

test("the footer updates the installed build at the same version, including without a Model", function () {
  var p = page();
  var packaged = { build: "0123456789ab", commit: "a1b2c3d4e5f6" };
  var dirty = { build: packaged.build, commit: packaged.commit + "-dirty" };
  function show(session, build, label, tooltip) {
    p.receive("panel.snapshot", snapshot(session, 1, { build: build }));
    var identity = p.query(".phc-footer-build");
    assert.strictEqual(identity.children[1].textContent, "0.1.0-dev · " + label);
    assert.strictEqual(identity.getAttribute("data-tooltip"), tooltip);
  }
  show("session-a", undefined, "Build unavailable", "PH-Composer 0.1.0-dev");
  show("session-a", packaged, "Build 0123456789ab", "Source commit a1b2c3d4e5f6");
  show("session-a", dirty, "Build 0123456789ab (dirty source)", "Source commit a1b2c3d4e5f6-dirty");
  show(null, { build: "development", commit: null }, "Development build", "PH-Composer 0.1.0-dev");
  show(null, { build: "unavailable", commit: null }, "Build unavailable", "PH-Composer 0.1.0-dev");
});

test("a same-revision delta preserves omitted sections, preferences and results", function () {
  var p = page(), inventory = { status: "completed", value: ["Wall"] };
  var full = snapshot("session-a", 7, {
    presentation_sequence: 1, sections: { inventory: inventory, selection: inventory, path: inventory }
  });
  p.receive("panel.snapshot", full);
  p.receive("action.result", { session: "session-a", request_id: "a1", outcome: { status: "completed" } });
  var before = p.panel.state;
  var failure = { status: "failed", code: "section.failed" };
  p.receive("panel.delta", {
    session: "session-a", revision: 7, base_sequence: 1, presentation_sequence: 2, edit_path: ["Level 1"],
    sections: { selection: failure, path: null }
  });
  var after = p.panel.state;
  assert.strictEqual(after.revision, 7);
  assert.strictEqual(after.presentation_sequence, 2);
  assert.strictEqual(after.edit_path[0], "Level 1");
  assert.strictEqual(after.sections.inventory, inventory);
  assert.strictEqual(before.sections.selection, inventory);
  assert.strictEqual(after.sections.selection, failure);
  assert.strictEqual(after.sections.path, null);
  assert.strictEqual(after.preferences, before.preferences);
  assert.strictEqual(after.ui.actionResult, before.ui.actionResult);
  assert.deepStrictEqual(p.sent, []);
});

test("authoritative row splices and whole outcomes reconstruct the complete current snapshot", function () {
  var p = page();
  var kept = { status: "completed", revision: 6, value: { rows: ["steady"] } };
  var original = { status: "completed", revision: 7, value: { rows: ["first", "old", "last"], count: 4 } };
  var refused = { status: "refused", revision: null, code: "section.refused", value: null };
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 2,
    sections: { inventory: original, other: kept, unavailable: original } }));
  p.receive("panel.delta", { session: "session-a", revision: 7, presentation_sequence: 3, base_sequence: 2,
    edit_path: [], sections: { selection: { status: "completed", revision: 7, value: ["face"] } } });

  var before = p.panel.state;
  p.receive("panel.delta", { session: "session-a", revision: 8, presentation_sequence: 4, base_sequence: 3,
    edit_path: [], authoritative: true, sections: { unavailable: refused },
    row_splices: { inventory: { field: "rows", start: 1, remove: 1, rows: ["new", "extra"] } } });
  var after = p.panel.state;
  var expected = { inventory: { status: "completed", revision: 8,
    value: { rows: ["first", "new", "extra", "last"], count: 4 } },
    other: { status: "completed", revision: 8, value: kept.value }, unavailable: refused,
    selection: { status: "completed", revision: 8, value: ["face"] } };
  assert.deepStrictEqual(JSON.parse(JSON.stringify(after.sections)), expected);
  assert.strictEqual(after.sections.other.value, kept.value);
  assert.strictEqual(after.ui, before.ui);
  assert.deepStrictEqual(before.sections.inventory.value.rows, ["first", "old", "last"]);
  assert.strictEqual(before.sections.other.revision, 6);
  assert.deepStrictEqual(p.sent, []);
});

test("an invalid splice rejects the whole delta and waits for a complete replacement", function () {
  var p = page();
  var initial = { inventory: { status: "completed", revision: 7, value: { rows: ["kept"] } } };
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 1, sections: initial }));
  var before = p.panel.state;
  var patch = { session: "session-a", revision: 8, presentation_sequence: 2, base_sequence: 1,
    edit_path: [], authoritative: true, sections: { other: { status: "failed", revision: 8 } },
    row_splices: { inventory: { field: "rows", start: 0, remove: 2, rows: [] } } };
  p.receive("panel.delta", patch);
  assert.strictEqual(p.panel.state, before);
  patch.row_splices.inventory.remove = 1;
  p.receive("panel.delta", patch);
  assert.strictEqual(p.panel.state, before);
  assert.deepStrictEqual(p.sent, [{ type: "panel.resync", payload: { session: "session-a", base_sequence: 1 } }]);

  p.receive("panel.snapshot", snapshot("session-a", 8, { presentation_sequence: 3, sections: {} }));
  assert.strictEqual(p.panel.state.presentation_sequence, 3);
});

["view", "setup"].forEach(function (kind) {
  test("a " + kind + " result waits for its missing same-revision delta", function () {
    var p = timedPage(), channel = p.modules.request.channel("session-a", p.panel.send, kind, kind + ".invoke");
    var settled = [];
    p.receive("panel.snapshot", snapshot("session-a", 4, { presentation_sequence: 1,
      sections: { item: { status: "completed", value: "before" } } }));
    p.panel.section("test.command", function (_root, state) { channel.consume(state); });
    var id = channel.run("example.command", {}, { onDone: function () {
      settled.push(p.panel.state.sections.item.value);
    } });

    p.receive(kind + ".result", { request_id: id, session: "session-a", presentation_sequence: 2,
      outcome: { status: "completed", revision: 4 } });
    assert.strictEqual(channel.busy(), true);
    assert.deepStrictEqual(settled, []);
    assert.deepStrictEqual(p.sent[1], { type: "panel.resync", payload: { session: "session-a", base_sequence: 1 } });
    p.receive("panel.snapshot", snapshot("session-a", 4, { presentation_sequence: 3,
      sections: { item: { status: "completed", value: "after" } } }));

    assert.strictEqual(channel.busy(), false);
    assert.deepStrictEqual(settled, ["after"]);
    assert.deepStrictEqual(types(p.sent), [kind + ".invoke", "panel.resync"]);
  });
});

test("Check status settles against usable current data even when its retained outcome is older", function () {
  var p = timedPage(), channel = p.modules.request.channel("session-a", p.panel.send, "form");
  var settled = [];
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 1,
    sections: { item: { status: "completed", value: "before" } } }));
  p.panel.section("test.command", function (_root, state) { channel.consume(state); });
  var id = channel.run("example.command", {}, { onDone: function (outcome) {
    settled.push([outcome.revision, p.panel.state.revision, p.panel.state.sections.item.value]);
  } });
  p.timers[0]();
  recoveryButton(p).listeners.click({});
  p.receive("panel.delta", { session: "session-a", revision: 8, base_sequence: 2, presentation_sequence: 3,
    edit_path: [], authoritative: true, sections: {} });
  p.receive("action.result", { request_id: id, session: "session-a", presentation_sequence: 3,
    outcome: { status: "completed", effect: "committed", revision: 7 } });
  p.receive("panel.snapshot", snapshot("session-a", 8, { presentation_sequence: 4,
    sections: { item: { status: "busy", code: "session.busy" } } }));

  assert.strictEqual(channel.busy(), true);
  assert.strictEqual(p.panel.state.sections.item.value, "before");
  assert.deepStrictEqual(settled, []);
  assert.deepStrictEqual(types(p.sent), ["action.invoke", "action.status", "panel.resync"]);

  p.receive("panel.snapshot", snapshot("session-a", 9, { presentation_sequence: 5,
    sections: { item: { status: "completed", value: "current" } } }));
  assert.deepStrictEqual(settled, [[7, 9, "current"]]);
  assert.strictEqual(p.recovery().hidden, true);
});

test("a Model switch discards a result waiting for recovery of the old Model", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 1 }));
  p.receive("action.result", { request_id: "old", session: "session-a", presentation_sequence: 2,
    outcome: { status: "refused", message: "Old warning." } });
  p.receive("panel.snapshot", snapshot("session-b", 1, { presentation_sequence: 3 }));
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 4 }));
  assert.strictEqual(p.panel.state.ui.actionResult, null);
  assert.strictEqual(p.panel.state.ui.notice, null);
});

test("stale deltas and snapshots stay out, and a forward gap resyncs once", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 2 }));
  var before = p.panel.state;
  function delta(session, base, changes) {
    p.receive("panel.delta", Object.assign({
      session: session, revision: 7, base_sequence: base, presentation_sequence: base + 1, edit_path: [],
      sections: { selection: { status: "completed", value: [] } }
    }, changes || {}));
  }
  delta("session-b", 2);
  delta("session-a", 1);
  delta("session-a", 2, { edit_path: null });
  delta("session-a", 2, { sections: [] });
  delta("session-a", 2, { revision: 6 });
  p.receive("panel.snapshot", snapshot("session-b", 1, { presentation_sequence: 1 }));
  p.receive("panel.snapshot", snapshot("session-b", 1));
  assert.strictEqual(p.panel.state, before);
  assert.deepStrictEqual(p.sent, []);

  delta("session-a", 3);
  delta("session-a", 4);
  delta("session-a", 2);
  assert.deepStrictEqual(p.sent, [{ type: "panel.resync", payload: { session: "session-a", base_sequence: 2 } }]);
  assert.strictEqual(p.panel.state, before);
  p.receive("query.result", { request_id: "q1", session: "session-a", outcome: { status: "completed" } });
  p.receive("panel.snapshot", snapshot("session-a", 8, { presentation_sequence: 6, sections: { inventory: null } }));
  delta("session-a", 6, { revision: 9 });
  assert.strictEqual(p.panel.state.presentation_sequence, 7);
  assert.strictEqual(p.panel.state.sections.inventory, null);
  assert.strictEqual(p.panel.state.ui.queryResults.q1.request_id, "q1");
  p.panel.send("action.invoke", { session: "session-a" });
  assert.strictEqual(p.sent[1].payload.expected_revision, 9);
  delta("session-a", 8, { revision: 9 });
  assert.deepStrictEqual(p.sent[2], { type: "panel.resync", payload: { session: "session-a", base_sequence: 7 } });

  p.receive("panel.snapshot", snapshot("session-b", 1, { presentation_sequence: 10 }));
  delta("session-a", 10, { revision: 9 });
  assert.strictEqual(p.panel.state.session, "session-b");
  assert.strictEqual(p.panel.state.sections.inventory, undefined);
  assert.strictEqual(p.panel.state.ui.queryResults.q1, undefined);
  p.receive("panel.snapshot", snapshot(null, null, { presentation_sequence: 11, file_name: null }));
  delta("session-b", 11);
  assert.strictEqual(p.panel.state.session, null);
  assert.strictEqual(p.sent.length, 3);
});

test("a delta without a sequenced base can recover through a synchronous replacement", function () {
  var p = page(), outgoing;
  p.receive("panel.snapshot", snapshot("session-a", 7));
  p.context.sketchup.ph_composer_message = function (message) {
    outgoing = JSON.parse(message);
    p.receive("panel.snapshot", snapshot("session-a", 8, { presentation_sequence: 4 }));
  };
  p.receive("panel.delta", {
    session: "session-a", revision: 7, base_sequence: 1, presentation_sequence: 2, edit_path: [], sections: {}
  });
  assert.deepStrictEqual(outgoing, { type: "panel.resync", payload: { session: "session-a", base_sequence: 0 } });
  assert.strictEqual(p.panel.state.presentation_sequence, 4);
  assert.strictEqual(p.panel.state.revision, 8);
});

test("a delta on the shown publication applies whatever sequences were reserved and never sent", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 2 }));
  p.receive("panel.delta", { session: "session-a", revision: 9, base_sequence: 2, presentation_sequence: 5,
    edit_path: [], sections: { selection: null } });
  assert.strictEqual(p.panel.state.presentation_sequence, 5);
  assert.strictEqual(p.panel.state.revision, 9);
  assert.deepStrictEqual(p.sent, []);

  p.receive("panel.delta", { session: "session-a", revision: 9, base_sequence: 6, presentation_sequence: 6,
    edit_path: [], sections: { selection: null } });
  assert.strictEqual(p.panel.state.presentation_sequence, 5);
  assert.deepStrictEqual(p.sent, []);

  p.receive("panel.delta", { session: "session-a", revision: 9, base_sequence: 7, presentation_sequence: 9,
    edit_path: [], sections: { selection: null } });
  assert.strictEqual(p.panel.state.presentation_sequence, 5);
  assert.deepStrictEqual(p.sent, [{ type: "panel.resync", payload: { session: "session-a", base_sequence: 5 } }]);
});

test("a missing initial or Model-switch replacement resyncs without applying a foreign delta", function () {
  var p = page();
  p.receive("panel.delta", {
    session: "session-a", revision: 7, base_sequence: 1, presentation_sequence: 2, edit_path: ["Group A"],
    sections: { selection: null }
  });
  assert.deepStrictEqual(p.sent, [{ type: "panel.resync", payload: { session: null, base_sequence: 0 } }]);
  assert.strictEqual(p.panel.state.session, null);
  assert.strictEqual(p.panel.state.sections.selection, undefined);
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 3 }));

  var delta = { session: "session-b", revision: 1, base_sequence: 4, presentation_sequence: 5,
    edit_path: ["Group B"], sections: { selection: null } };
  p.receive("panel.delta", delta);
  p.receive("panel.delta", delta);
  assert.deepStrictEqual(p.sent[1], { type: "panel.resync", payload: { session: "session-a", base_sequence: 3 } });
  assert.strictEqual(p.sent.length, 2);
  assert.strictEqual(p.panel.state.session, "session-a");
  assert.strictEqual(p.panel.state.sections.selection, undefined);
  p.receive("panel.snapshot", snapshot("session-b", 1, { presentation_sequence: 6 }));
  p.receive("panel.delta", delta);
  assert.strictEqual(p.panel.state.session, "session-b");
  assert.strictEqual(p.sent.length, 2);
});

test("a lost resync can retry after the recovery interval on a delta or focus", function () {
  var p = page(), now = 5000, wait = p.modules.request.RECOVERY_MS;
  p.context.Date = class extends Date { static now() { return now; } };
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 1 }));
  var before = p.panel.state;
  function gap(base) {
    p.receive("panel.delta", { session: "session-a", revision: 7, base_sequence: base,
      presentation_sequence: base + 1, edit_path: [], sections: { future: null } });
  }
  gap(2);
  now += wait - 1;
  gap(4);
  assert.deepStrictEqual(types(p.sent), ["panel.resync"]);

  now += 1;
  gap(5);
  gap(6);
  assert.deepStrictEqual(types(p.sent), ["panel.resync", "panel.resync"]);
  assert.strictEqual(p.panel.state, before);
  now += wait;
  p.context.dispatchEvent({ type: "focus" });
  assert.deepStrictEqual(types(p.sent), ["panel.resync", "panel.resync", "panel.resync"]);
  assert(p.sent.every(function (message) { return message.payload.base_sequence === 1; }));

  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 8 }));
  p.context.dispatchEvent({ type: "focus" });
  assert.strictEqual(p.sent[3].type, "panel.focus");
  assert.strictEqual(p.panel.state.presentation_sequence, 8);
});

test("visibility changes report the page state and focus can repeat a visible signal", function () {
  var p = page(), document = p.context.document;
  document.visibilityState = "prerender";
  document.dispatchEvent({ type: "visibilitychange" });
  document.visibilityState = "visible";
  p.context.dispatchEvent({ type: "blur" });
  assert.deepStrictEqual(p.sent, []);

  document.visibilityState = "hidden";
  document.dispatchEvent({ type: "visibilitychange" });
  p.context.dispatchEvent({ type: "focus" });
  document.visibilityState = "visible";
  document.dispatchEvent({ type: "visibilitychange" });
  p.context.dispatchEvent({ type: "focus" });
  assert.deepStrictEqual(p.sent, [
    { type: "panel.visibility", payload: { state: "hidden" } },
    { type: "panel.focus", payload: {} },
    { type: "panel.visibility", payload: { state: "visible" } },
    { type: "panel.visibility", payload: { state: "visible" } },
    { type: "panel.focus", payload: {} }
  ]);
});

test("restoring without focus reports an unanswered resync within its retry interval", function () {
  var p = page(), document = p.context.document, now = 5000;
  p.context.Date = class extends Date { static now() { return now; } };
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 1 }));
  p.receive("panel.delta", { session: "session-a", revision: 8, base_sequence: 2,
    presentation_sequence: 3, edit_path: [], sections: {} });

  document.visibilityState = "hidden";
  document.dispatchEvent({ type: "visibilitychange" });
  now += p.modules.request.RECOVERY_MS - 1;
  document.visibilityState = "visible";
  document.dispatchEvent({ type: "visibilitychange" });

  assert.deepStrictEqual(p.sent, [
    { type: "panel.resync", payload: { session: "session-a", base_sequence: 1 } },
    { type: "panel.visibility", payload: { state: "hidden" } },
    { type: "panel.resync", payload: { session: "session-a", base_sequence: 1 } },
    { type: "panel.visibility", payload: { state: "visible" } }
  ]);
  p.receive("panel.snapshot", snapshot("session-a", 8, { presentation_sequence: 4 }));
  document.dispatchEvent({ type: "visibilitychange" });
  assert.deepStrictEqual(p.sent[4], { type: "panel.visibility", payload: { state: "visible" } });
  assert.strictEqual(p.panel.state.revision, 8);
});

test("a lost resync on restore retries once whether focus or visibility arrives first", function () {
  [["focus", "visibilitychange"], ["visibilitychange", "focus"]].forEach(function (events) {
    var p = page(), document = p.context.document, now = 5000;
    p.context.Date = class extends Date { static now() { return now; } };
    p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 1 }));
    p.receive("panel.delta", { session: "session-a", revision: 8, base_sequence: 2,
      presentation_sequence: 3, edit_path: [], sections: {} });
    document.visibilityState = "hidden";
    document.dispatchEvent({ type: "visibilitychange" });
    now += p.modules.request.RECOVERY_MS + 1;
    document.visibilityState = "visible";
    events.forEach(function (type) {
      var target = type === "focus" ? p.context : document;
      target.dispatchEvent({ type: type });
    });

    assert.deepStrictEqual(types(p.sent.slice(0, 4)), ["panel.resync", "panel.visibility",
      "panel.resync", "panel.visibility"]);
    assert.deepStrictEqual(types(p.sent.slice(4)).sort(), ["panel.focus", "panel.visibility"]);
  });
});

test("a replacement below a newer observed delta keeps recovery active", function () {
  var p = page(), now = 5000;
  p.context.Date = class extends Date { static now() { return now; } };
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 1 }));
  p.receive("panel.delta", { session: "session-a", revision: 7, base_sequence: 2,
    presentation_sequence: 3, edit_path: [], sections: {} });
  p.receive("panel.delta", { session: "session-a", revision: 8, base_sequence: 4,
    presentation_sequence: 5, edit_path: ["Current Zone"], sections: {} });
  assert.deepStrictEqual(types(p.sent), ["panel.resync"]);
  p.receive("panel.snapshot", snapshot("session-a", 7, { presentation_sequence: 4, edit_path: ["Older Zone"] }));
  assert.strictEqual(p.panel.state.presentation_sequence, 4);
  assert.strictEqual(p.panel.state.edit_path[0], "Older Zone");

  now += p.modules.request.RECOVERY_MS;
  p.context.dispatchEvent({ type: "focus" });
  assert.deepStrictEqual(p.sent[1], { type: "panel.resync", payload: { session: "session-a", base_sequence: 4 } });
  p.receive("panel.snapshot", snapshot("session-a", 8, { presentation_sequence: 6, edit_path: ["Current Zone"] }));
  now += p.modules.request.RECOVERY_MS;
  p.context.dispatchEvent({ type: "focus" });
  assert.deepStrictEqual(types(p.sent), ["panel.resync", "panel.resync", "panel.focus"]);
  assert.strictEqual(p.panel.state.edit_path[0], "Current Zone");
});

test("query results stay keyed, reject another session and clear on Model switch", function () {
  var p = page(); p.receive("panel.snapshot", snapshot("session-a", 7));
  p.receive("query.result", { request_id: "q1", session: "session-a", outcome: { status: "completed", value: [] } });
  p.receive("query.result", { request_id: "q2", session: "session-b", outcome: { status: "completed" } });
  assert.strictEqual(p.panel.state.ui.queryResults.q1.request_id, "q1");
  assert.strictEqual(p.panel.state.ui.queryResults.q2, undefined);
  assert.strictEqual(p.panel.state.ui.actionResult, null);
  p.receive("panel.snapshot", snapshot("session-b", 1));
  assert.deepStrictEqual(Object.keys(p.panel.state.ui.queryResults), []);
});

test("file export results reject another Model and clear on Model switch", function () {
  var p = page(); p.receive("panel.snapshot", snapshot("session-a", 7));
  p.receive("file_export.result", { request_id: "f1", session: "session-a", outcome: { status: "cancelled" } });
  p.receive("file_export.result", { request_id: "f2", session: "session-b", outcome: { status: "completed" } });
  assert.strictEqual(p.panel.state.ui.fileExportResults.f1.request_id, "f1");
  assert.strictEqual(p.panel.state.ui.fileExportResults.f2, undefined);
  assert.strictEqual(p.panel.state.ui.actionResult, null);
  assert.strictEqual(p.panel.state.revision, 7);
  p.receive("panel.snapshot", snapshot("session-b", 1));
  assert.deepStrictEqual(Object.keys(p.panel.state.ui.fileExportResults), []);
});

test("ready asks for the first snapshot, which fills the status bar", function () {
  var p = page();
  p.panel.ready();
  assert.deepStrictEqual(types(p.sent), ["panel.ready"]);

  p.receive("panel.snapshot", snapshot("session-a", 3, { edit_path: ["Level 1", ""] }));

  var footer = p.query("[data-section='footer']").children;
  assert.deepStrictEqual(footer.map(function (node) {
    return node.children.length ? node.children.map(function (child) { return child.textContent; }).join("") :
      node.textContent;
  }),
    ["PH-Composer 0.1.0-dev · Development build", "Editing: Level 1 / Unnamed group", "Help & Diagnostics"]);
  footer[2].listeners.click({});
  assert.deepStrictEqual(p.sent[p.sent.length - 1], { type: "panel.support", payload: { incident: null } });
});

test("a page loaded while minimized reports its state after asking for the startup snapshot", function () {
  var p = page();
  p.context.document.visibilityState = "hidden";
  p.panel.ready();
  assert.deepStrictEqual(p.sent, [
    { type: "panel.ready", payload: {} },
    { type: "panel.visibility", payload: { state: "hidden" } }
  ]);
});

test("opening Export reads preflight and retained tasks without starting a write", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 1));
  p.query("[data-tab='export']").listeners.click({});

  assert.strictEqual(p.query("[data-pane='export']").hidden, false);
  assert.strictEqual(p.query("[data-pane='overview']").hidden, true);
  assert.strictEqual(p.query("[data-tab='export']").getAttribute("aria-pressed"), "true");
  assert.strictEqual(p.query("[data-section='export']").querySelector("h1").textContent, "Export");
  assert.deepStrictEqual(types(p.sent), ["export.preflight", "export.latest"]);
});

test("the Setup gear opens the Setup view, which lists each entry under its menu and runs it by name", function () {
  var p = page(["sections/setup"]);
  p.receive("panel.snapshot", snapshot("session-a", 1));
  var gear = p.query("[data-tab='setup']");
  assert.strictEqual(gear.getAttribute("aria-label"), "Setup");
  assert.ok(gear.innerHTML.indexOf("<svg") === 0, "the gear is the settings glyph");
  gear.listeners.click({});

  assert.strictEqual(p.query("[data-pane='setup']").hidden, false);
  assert.strictEqual(gear.getAttribute("aria-pressed"), "true");
  assert.strictEqual(p.query("[data-tab='overview']").getAttribute("aria-pressed"), "false");
  assert.deepStrictEqual(types(p.sent), ["panel.setup_entries"]);
  p.receive("panel.setup", { entries: [{ name: "ph_composer.agent_access.open", menu: "Agent Access",
    label: "Agent Access…", summary: "Listening on port 46110 · 1 live token" }] });
  var view = p.query("[data-section='setup']");
  assert.strictEqual(view.querySelector("h1").textContent, "Setup");
  assert.strictEqual(view.querySelector(".phc-setup-scope-head").querySelector("h2").textContent, "This computer");
  assert.strictEqual(view.querySelector(".phc-setup-group").querySelector("h2").textContent, "Agent Access");
  var entry = view.querySelector(".phc-setup-entry");
  assert.strictEqual(entry.querySelector("p").textContent, "Listening on port 46110 · 1 live token");
  entry.querySelector("button").listeners.click({});
  assert.deepStrictEqual(p.sent[p.sent.length - 1],
    { type: "panel.setup_open", payload: { name: "ph_composer.agent_access.open" } });
  p.receive("panel.setup", { entries: [{ name: "x.open", menu: "constructor", label: "Open…", summary: null }] });
  assert.strictEqual(view.querySelector(".phc-setup-group").querySelector("h2").textContent, "constructor",
    "a menu name is prose, never a key");
  p.context.listeners.focus({});
  assert.strictEqual(p.sent[p.sent.length - 1].type, "panel.setup_entries", "focus after the window reads again");
  var asked = types(p.sent).length;
  p.receive("panel.snapshot", snapshot("session-b", 1));
  assert.strictEqual(types(p.sent).slice(asked).indexOf("panel.setup_entries") >= 0, true,
    "another Model shown under Setup reads the entries again");
});

test("an action names the shown session and the revision the panel last rendered", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7));
  var channel = p.modules.request.channel("session-a", p.panel.send, "edit");
  var id = channel.run("example.foundation.update_parts", { edits: [] });

  assert.deepStrictEqual(JSON.parse(JSON.stringify(p.sent)), [{ type: "action.invoke", payload: {
    request_id: id, session: "session-a", name: "example.foundation.update_parts", params: { edits: [] },
    expected_revision: 7 } }]);
});

test("Cmd+Z and Cmd+Shift+Z step SketchUp's Undo and Redo unless a text field is being edited", function () {
  var p = page(), body = p.context.document.body;
  function key(target, init) {
    var event = Object.assign({ type: "keydown", target: target, prevented: false,
      preventDefault: function () { this.prevented = true; } }, init);
    p.context.document.dispatchEvent(event);
    return event;
  }
  key(body, { key: "z", metaKey: true });
  assert.deepStrictEqual(types(p.sent), [], "no Model shown, nothing sent");
  p.receive("panel.snapshot", snapshot("session-a", 7));
  assert.strictEqual(key(body, { key: "z", metaKey: true }).prevented, true);
  key(body, { key: "z", metaKey: true, shiftKey: true });
  key(body, { key: "y", ctrlKey: true });
  assert.deepStrictEqual(JSON.parse(JSON.stringify(p.sent)), [
    { type: "panel.undo", payload: { session: "session-a" } },
    { type: "panel.redo", payload: { session: "session-a" } },
    { type: "panel.redo", payload: { session: "session-a" } }]);
  var field = p.context.document.createElement("input");
  field.type = "text";
  assert.strictEqual(key(field, { key: "z", metaKey: true }).prevented, false, "the field keeps its own undo");
  field.readOnly = true;
  key(field, { key: "z", metaKey: true });
  assert.strictEqual(p.sent.length, 4, "a read-only cell at rest passes the shortcut on");
  var modal = p.context.document.createElement("dialog");
  modal.open = true;
  body.appendChild(modal);
  key(body, { key: "z", metaKey: true });
  assert.strictEqual(p.sent.length, 4, "an open dialog's draft keeps the revision it read");
});

test("a snapshot of no Model hides the panes behind one line, and window focus asks the host to catch up", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7, { edit_path: ["Zone 1"] }));
  assert.strictEqual(p.query(".panel-panes").hidden, false);
  p.receive("panel.snapshot", snapshot(null, null, { file_name: null }));
  var note = p.query(".phc-no-model");
  assert.strictEqual(note.hidden, false);
  assert.strictEqual(note.textContent, "No Model is active. Click a SketchUp document window to show it here.");
  assert.strictEqual(p.query(".panel-panes").hidden, true);
  assert.deepStrictEqual(p.query("[data-section='footer']").children.map(function (span) { return span.textContent; })
    .slice(1, 2), ["Editing: Model"], "the status bar no longer names the closed Model's open group");
  p.receive("panel.snapshot", snapshot("session-b", 2));
  assert.strictEqual(note.hidden, true);
  assert.strictEqual(p.query(".panel-panes").hidden, false);
  p.context.dispatchEvent({ type: "focus" });
  assert.deepStrictEqual(types(p.sent).slice(-1), ["panel.focus"]);
});

test("the first line names the Model the panel shows, and keeps the end of a long name whole", function () {
  var p = page();
  var long = "0412 Maple Street Retrofit - Option B with rear addition and dormer_v12.skp";
  function shown(session, file) {
    p.receive("panel.snapshot", snapshot(session, 1, { file_name: file }));
    var name = p.query("[data-section='model_name']").firstChild;
    return { label: name.getAttribute("aria-label"), hint: name.getAttribute("data-tooltip"),
      parts: name.children.slice(1).map(function (part) { return part.textContent; }), text: name.textContent };
  }
  assert.strictEqual(p.query("[data-section='model_name']").children.length, 0, "nothing is claimed before a snapshot");
  assert.deepStrictEqual(shown("session-a", long).parts,
    ["0412 Maple Street Retrofit - Option B with rear addition and ", "dormer_v12"]);
  assert.strictEqual(shown("session-a", long).label, "Model: " + long);
  assert.strictEqual(shown("session-a", long).hint, long);
  assert.deepStrictEqual(shown("session-a", "House.SKP").parts, ["", "House"], "a save under a new name shows at once");
  assert.deepStrictEqual(shown("session-a", "Maison-e\u0301123456789.skp").parts, ["Maison-", "e\u0301123456789"],
    "an accent stays with its letter");
  var unsaved = shown("session-b", "");
  assert.deepStrictEqual(unsaved.parts, ["", "Untitled", "not saved"]);
  assert.strictEqual(unsaved.label, "Model: Untitled, not saved");
  assert.strictEqual(shown(null, null).text, "No Model open");
});

test("a dialog the closed Model's screen held open closes when no Model is active", function () {
  var p = page(["overlay"]);
  p.receive("panel.snapshot", snapshot("session-a", 7));
  var dialog = p.modules.overlay.formDialog("held-form", function () {});
  p.context.document.body.appendChild(dialog);
  dialog.openModal();
  assert.strictEqual(dialog.hidden, false);
  p.receive("panel.snapshot", snapshot(null, null, { file_name: null }));
  assert.strictEqual(dialog.hidden, true, "its Save could only reach a session that is gone");
});

test("feedback opens and receives answers independently of Model publications and repaint", function () {
  var p, shown, answered, opens = [];
  function FeedbackDialog() {
    this.dialog = p.context.document.createElement("dialog");
    p.context.document.body.appendChild(this.dialog);
    this.dialog.closeModal = function () { assert.fail("closing the Model must preserve the feedback draft"); };
    this.open = function (tab, incident) { opens.push([tab, incident]); };
    this.context = function (payload) { shown = payload; };
    this.result = function (payload) { answered = payload; };
  }
  p = page([], { feedback: { FeedbackDialog: FeedbackDialog } });
  p.receive("feedback.open", { incident: "PHC-3FA9C1" });
  p.receive("panel.snapshot", snapshot("model", 1, { presentation_sequence: 1 }));
  p.receive("panel.snapshot", snapshot(null, null, { presentation_sequence: 2 }));
  var state = p.panel.state;
  var context = { request_id: "feedback:1", about: { version: "preview" } };
  var result = { request_id: "feedback:2", status: "failed" };
  p.receive("feedback.context", context);
  p.receive("feedback.result", result);
  assert.deepStrictEqual(opens, [["overview", "PHC-3FA9C1"]]);
  assert.strictEqual(p.panel.state, state);
  assert.strictEqual(shown, context);
  assert.strictEqual(answered, result);
  assert.deepStrictEqual(p.sent, []);
});

test("a refusal stays on screen as a warning and a failure as an error, until dismissed", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7));
  p.receive("action.result", { request_id: "r1", session: "session-a", outcome: {
    status: "refused", code: "revision.stale", message: "The Model changed. Nothing was written." } });

  var notice = p.notice();
  assert.strictEqual(notice.hidden, false);
  assert.strictEqual(notice.message.textContent, "The Model changed. Nothing was written.");
  assert.strictEqual(notice.getAttribute("data-tone"), "warning");
  assert.strictEqual(notice.getAttribute("data-persistent"), "true");
  assert.strictEqual(p.panel.state.ui.actionResult.request_id, "r1", "the owning view can read the outcome");

  p.receive("action.result", { request_id: "r2", session: "session-a", outcome: {
    status: "failed", code: "operation.failed", message: "The change could not be completed." } });
  assert.strictEqual(notice.getAttribute("data-tone"), "error");
  notice.dismissButton.listeners.click({});
  assert.strictEqual(notice.hidden, true);
});

test("a failure notice names the error and the incident a user can quote", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 4));
  p.receive("action.result", { request_id: "r1", session: "session-a", outcome: {
    status: "failed", code: "operation.failed", message: "The change could not be completed. No changes were retained.",
    detail: { incident: "PHC-7CDF84", error_class: "ArgumentError" } } });
  assert.strictEqual(p.notice().message.textContent,
    "The change could not be completed. No changes were retained. Error: ArgumentError. Incident PHC-7CDF84.");
  p.receive("action.result", { request_id: "r2", session: "session-a", outcome: {
    status: "failed", code: "x.declared", message: "The roof is locked. No changes were retained.",
    detail: { cause: "x.declared", incident: "PHC-AAAAAA" } } });
  assert.strictEqual(p.notice().message.textContent,
    "The roof is locked. No changes were retained. Incident PHC-AAAAAA.");
  p.receive("action.result", { request_id: "r3", session: "session-a", outcome: {
    status: "refused", code: "revision.stale", message: "The Model changed. Nothing was written.",
    detail: { incident: "PHC-BBBBBB" } } });
  assert.strictEqual(p.notice().message.textContent, "The Model changed. Nothing was written.",
    "only a failure carries a reference");
});

function timedPage() {
  var p = page(), timers = [];
  p.context.setTimeout = function (run) { timers.push(run); return timers.length; };
  p.context.clearTimeout = function () {};
  p.timers = timers;
  p.recovery = function () { return p.query(".phc-recovery"); };
  p.receive("panel.snapshot", snapshot("session-a", 4));
  return p;
}
function recoveryButton(p, index) {
  return p.recovery().children[index || 0].children[1];
}

test("an unconfirmed change shows Check status, which asks the host and goes when answered", function () {
  var p = timedPage();
  var channel = p.modules.request.channel("session-a", p.panel.send, "form");
  var id = channel.run("example.create", {});

  p.timers[0]();
  assert.strictEqual(p.recovery().hidden, false);
  assert.match(p.recovery().children[0].children[0].textContent, /not confirmed this change yet/);
  assert.strictEqual(p.recovery().getAttribute("data-tone"), "warning");
  assert.strictEqual(recoveryButton(p).textContent, "Check status");

  recoveryButton(p).listeners.click({});
  assert.deepStrictEqual(types(p.sent), ["action.invoke", "action.status"], "the change is never resent");
  assert.strictEqual(p.sent[1].payload.request_id, id);

  p.receive("action.result", { request_id: id, session: "session-a",
    outcome: { status: "completed", effect: "committed" } });
  assert.strictEqual(channel.consume(p.panel.state).status, "completed");
  p.panel.repaint();
  assert.strictEqual(p.recovery().hidden, true, "the answer takes the way out away");
});

test("the way out survives other notices and stays one per unanswered request", function () {
  var p = timedPage();
  var form = p.modules.request.channel("session-a", p.panel.send, "form");
  var catalog = p.modules.request.channel("session-a", p.panel.send, "catalog", "query.invoke");
  form.run("example.create", {});
  catalog.run("example.catalog", {});
  p.timers[0](); p.timers[1]();

  p.panel.notify("Something else happened.", "warning");
  p.receive("panel.notice", { session: "session-a", message: "And another thing.", tone: "info" });
  assert.strictEqual(p.recovery().hidden, false);
  assert.deepStrictEqual(p.recovery().children.map(function (row) { return row.children[1].textContent; }),
    ["Check status", "Stop waiting"]);
});

test("the way out shows inside an open form, where it can be reached", function () {
  var p = timedPage();
  var form = p.modules.workspace.formDialog("example-form", function () { form.closeModal(); });
  p.context.document.body.appendChild(form);
  form.openModal();
  var channel = p.modules.request.channel("session-a", p.panel.send, "form");
  channel.run("example.create", {});

  p.timers[0]();
  assert.ok(p.recovery().parentNode.parentNode === form);
  form.closeModal();
  assert.ok(p.recovery().parentNode === p.query("[data-notice-layer]"),
    "back above the page as the form closes, with no render");
  form.openModal();
  assert.ok(p.recovery().parentNode.parentNode === form, "and into a form as it opens");
});

test("a warning follows a form that opens or closes, with no render", function () {
  var p = timedPage();
  var form = p.modules.workspace.formDialog("example-form", function () { form.closeModal(); });
  p.context.document.body.appendChild(form);
  p.receive("panel.notice", { session: "session-a", message: "Nothing was written.", tone: "warning" });
  var notice = p.notice(), layer = p.query("[data-notice-layer]");
  assert.ok(notice.parentNode === layer);
  form.openModal();
  assert.ok(notice.parentNode.parentNode === form);
  form.closeModal();
  assert.ok(notice.parentNode === layer);
  assert.strictEqual(notice.message.textContent, "Nothing was written.");
});

test("messages show in the form opened last, whatever its place in the document", function () {
  var p = timedPage();
  var kept = p.modules.workspace.formDialog("kept-form", function () { kept.closeModal(); });
  var later = p.modules.workspace.formDialog("later-form", function () { later.closeModal(); });
  p.context.document.body.appendChild(kept);
  p.context.document.body.appendChild(later);
  p.receive("panel.notice", { session: "session-a", message: "Nothing was written.", tone: "warning" });
  p.modules.request.channel("session-a", p.panel.send, "form").run("example.create", {});
  p.timers[p.timers.length - 1]();

  later.openModal();
  kept.openModal();
  assert.ok(p.notice().parentNode.parentNode === kept);
  assert.ok(p.recovery().parentNode.parentNode === kept);
  kept.closeModal();
  assert.ok(p.notice().parentNode.parentNode === later, "back to the form beneath");
  assert.ok(p.recovery().parentNode.parentNode === later);
});

test("restoring with a pending form keeps the draft and request through catch-up", function () {
  var p = timedPage(), document = p.context.document;
  p.receive("panel.snapshot", snapshot("session-a", 4, { presentation_sequence: 1 }));
  var form = p.modules.workspace.formDialog("example-form", function () { form.closeModal(); });
  var input = document.createElement("input");
  form.appendChild(input);
  document.body.appendChild(form);
  form.openModal();
  input.value = "Current draft";
  input.focus();
  var channel = p.modules.request.channel("session-a", p.panel.send, "form");
  var id = channel.run("example.create", {});

  document.visibilityState = "hidden";
  document.dispatchEvent({ type: "visibilitychange" });
  document.visibilityState = "visible";
  document.dispatchEvent({ type: "visibilitychange" });
  p.receive("panel.snapshot", snapshot("session-a", 5, { presentation_sequence: 2 }));

  assert.strictEqual(input.value, "Current draft");
  assert.strictEqual(document.activeElement, input);
  assert.strictEqual(channel.busy(), true);
  assert.strictEqual(p.panel.state.revision, 5);
  assert.deepStrictEqual(types(p.sent), ["action.invoke", "panel.visibility", "panel.visibility"]);
  p.timers[0]();
  assert.ok(p.recovery().parentNode.parentNode === form);
  recoveryButton(p).listeners.click({});
  assert.deepStrictEqual(p.sent[3], { type: "action.status", payload: { request_id: id, session: "session-a" } });
  p.receive("action.result", { session: "session-a", request_id: id, outcome: { status: "completed" } });
  assert.strictEqual(channel.consume(p.panel.state).status, "completed");
  p.panel.repaint();
  assert.strictEqual(channel.busy(), false);
  assert.strictEqual(p.recovery().hidden, true);
});

test("a way out acts only on the request that raised it", function () {
  var p = timedPage();
  var channel = p.modules.request.channel("session-a", p.panel.send, "catalog", "query.invoke");
  var first = channel.run("example.catalog", {});
  p.timers[0]();
  var stale = recoveryButton(p);

  p.receive("query.result", { request_id: first, session: "session-a", outcome: { status: "completed" } });
  channel.consume(p.panel.state);
  channel.run("example.catalog", {});
  stale.listeners.click({});
  assert.strictEqual(channel.busy(), true, "the old way out never drops the newer request");
});

test("an unconfirmed read offers only to stop waiting, which frees its view", function () {
  var p = timedPage();
  var channel = p.modules.request.channel("session-a", p.panel.send, "catalog", "query.invoke");
  channel.run("example.catalog", {});

  p.timers[0]();
  assert.strictEqual(recoveryButton(p).textContent, "Stop waiting");
  recoveryButton(p).listeners.click({});
  assert.strictEqual(p.recovery().hidden, true);
  assert.strictEqual(channel.consume(p.panel.state).code, "request.abandoned", "its owner settles it as unknown");
  assert.strictEqual(channel.busy(), false);
  assert.deepStrictEqual(types(p.sent), ["query.invoke"]);
});

test("a view result settles in its own slot and says why the viewport did not change", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7));
  p.receive("view.result", { request_id: "v1", session: "session-a", outcome: {
    status: "completed", value: { found: 4, missing: 0 } } });

  assert.strictEqual(p.panel.state.ui.viewResults.v1.request_id, "v1");
  assert.strictEqual(p.panel.state.ui.actionResult, null, "a view command is not an edit");
  assert.strictEqual(p.notice().hidden, true, "a viewport change that worked says nothing");

  p.receive("view.result", { request_id: "v2", session: "session-a", outcome: {
    status: "refused", code: "validation.failed", message: "There is no Colour-by mode named that." } });
  assert.strictEqual(p.notice().message.textContent, "There is no Colour-by mode named that.");
  assert.strictEqual(p.notice().getAttribute("data-tone"), "warning");
});

test("a result or notice for another Model is not painted, and a new Model clears the old one's", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7));
  p.receive("action.result", { request_id: "r1", session: "session-b", outcome: { status: "refused", message: "x" } });
  p.receive("panel.notice", { session: "session-b", message: "Elsewhere.", tone: "warning" });
  assert.strictEqual(p.panel.state.ui.actionResult, null);
  assert.strictEqual(p.notice().hidden, true);

  p.receive("panel.notice", { session: "session-a", message: "Checked 4 parts.", tone: "info" });
  assert.strictEqual(p.notice().hidden, false);
  p.receive("panel.snapshot", snapshot("session-b", 1, { file_name: "other.skp" }));
  assert.strictEqual(p.notice().hidden, true, "the other Model's notice is gone");
  assert.strictEqual(p.panel.state.file_name, "other.skp");
});

test("the unit switch applies at once, is remembered by the host, and never becomes a Model action", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7));
  var seen = [];
  p.modules.unit_preferences.subscribe(function (profile) { seen.push(profile.unitSystem); });

  p.query("[data-unit-system='IP']").listeners.click({});

  assert.deepStrictEqual(seen, ["IP"]);
  assert.strictEqual(p.query("[data-unit-system='IP']").getAttribute("aria-pressed"), "true");
  assert.deepStrictEqual(types(p.sent), ["preferences.set"]);
  assert.deepStrictEqual(JSON.parse(JSON.stringify(p.sent[0].payload)),
    { request_id: "preferences:1", key: "unit_system", value: "IP" });

  p.query("[data-unit-system='IP']").listeners.click({});
  assert.strictEqual(p.sent.length, 1, "choosing the current system sends nothing");
});

test("a refused preference restores the previous value and says why", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 7));
  p.panel.setPreference("dimension_format", "cm", { scope: "example.editor", system: "SI" });
  assert.strictEqual(p.modules.unit_preferences.dimensionFormat("example.editor", "SI"), "cm", "applied at once");

  p.receive("preferences.result", { request_id: "preferences:1", status: "refused",
    message: "Too many dimension formats are remembered.",
    preferences: { unit_system: "SI", dimension_formats: {}, number_format: {} } });

  assert.strictEqual(p.modules.unit_preferences.dimensionFormat("example.editor", "SI"), "mm");
  assert.strictEqual(p.notice().message.textContent, "Too many dimension formats are remembered.");
  assert.strictEqual(p.notice().getAttribute("data-tone"), "error");
});

test("a display profile change renders every section once", function () {
  var p = page();
  var seen = [];
  p.receive("panel.snapshot", snapshot("session-a", 7));
  // Each render records the unit system it paints with, so a render before the change would show as SI.
  p.panel.section("example.counter", function () { seen.push(p.modules.unit_preferences.current().unitSystem); });

  seen = [];
  p.query("[data-unit-system='IP']").listeners.click({});
  assert.deepStrictEqual(seen, ["IP"], "a unit switch");
  p.receive("preferences.result", { request_id: "preferences:1", status: "completed",
    preferences: { unit_system: "IP", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } } });

  seen = [];
  p.receive("panel.snapshot", snapshot("session-a", 8));
  assert.deepStrictEqual(seen, ["SI"], "a snapshot whose stored preferences move the profile back to SI");
});

test("a preference answer renders only when it moves the display or says why it was refused", function () {
  var p = page();
  var seen = [];
  p.receive("panel.snapshot", snapshot("session-a", 7));
  p.panel.section("example.counter", function () { seen.push(p.modules.unit_preferences.current().unitSystem); });
  function stored(system, decimal, locale) {
    return { unit_system: system, dimension_formats: {}, number_format: { decimal: decimal || ".",
      locale: locale || "en-US" } };
  }

  p.panel.setPreference("unit_system", "IP");
  seen = [];
  p.receive("preferences.result", { request_id: "preferences:1", status: "completed", preferences: stored("IP") });
  assert.deepStrictEqual(seen, [], "the confirmation of what is shown changes nothing");

  p.panel.setPreference("unit_system", "SI");
  p.panel.setPreference("unit_system", "IP");
  seen = [];
  p.receive("preferences.result", { request_id: "preferences:2", status: "completed", preferences: stored("SI") });
  assert.deepStrictEqual(seen, [], "an answer to a superseded choice is ignored");
  assert.strictEqual(p.modules.unit_preferences.current().unitSystem, "IP", "the later choice stays shown");
  p.receive("preferences.result", { request_id: "preferences:3", status: "completed", preferences: stored("IP") });
  assert.deepStrictEqual(seen, []);

  p.panel.setPreference("unit_system", "SI");
  seen = [];
  p.receive("preferences.result", { request_id: "preferences:4", status: "completed",
    preferences: stored("SI", ",", "de-DE") });
  assert.deepStrictEqual(seen, ["SI"], "stored preferences that differ from the shown ones repaint once");
  assert.strictEqual(p.modules.unit_preferences.current().numberFormat.decimal, ",");

  p.panel.setPreference("unit_system", "IP");
  seen = [];
  p.receive("preferences.result", { request_id: "preferences:5", status: "refused", message: "Not saved.",
    preferences: stored("SI", ",", "de-DE") });
  assert.deepStrictEqual(seen, ["SI"], "a refusal restores the previous system in one render");
  assert.strictEqual(p.notice().message.textContent, "Not saved.");
});

test("a section registered after start mounts itself in its pane and renders from the current state", function () {
  var p = page();
  var renders = [];
  p.receive("panel.snapshot", snapshot("session-a", 2));
  p.panel.section("example.editor", function (root, state) { renders.push([root.getAttribute("data-section"),
    state.revision]); });

  var root = p.query("[data-section='example.editor']");
  assert.strictEqual(root.parentNode, p.query("[data-pane='overview']"));
  assert.deepStrictEqual(renders, [["example.editor", 2]]);
  p.receive("panel.snapshot", snapshot("session-a", 3));
  assert.deepStrictEqual(renders[1], ["example.editor", 3]);
  assert.throws(function () { p.panel.section("x.y", function () {}, { pane: "nowhere" }); }, /names no pane/);
});

/* REVIEW F02: a render failure went only to the console. */
test("a section that fails to render reports its class and panel frames to the host, never its message", function () {
  var p = page();
  p.panel.section("example.broken", function () {
    var error = new TypeError("Zone North is undefined");
    error.stack = "TypeError: Zone North is undefined\n    at render (file:///Users/example/ph_composer/html/features/x.js:12:3)" +
      "\n    at renderSection (file:///Users/example/ph_composer/html/panel.js:270:13)";
    throw error;
  });
  p.receive("panel.snapshot", snapshot("session-a", 1));
  var reported = p.sent.filter(function (message) { return message.type === "panel.diagnostic"; });
  assert.strictEqual(reported.length, 1);
  assert.deepStrictEqual(JSON.parse(JSON.stringify(reported[0].payload)), {
    event: "panel_render_failed", section: "example.broken", error_class: "TypeError",
    frames: [{ file: "html/features/x.js", line: 12, method: "render" },
      { file: "html/panel.js", line: 270, method: "renderSection" }] });
  assert.ok(JSON.stringify(p.sent).indexOf("Zone North") < 0);
});

test("a blocked load under the page's policy is reported once as a fixed class with no frames", function () {
  var p = page();
  p.context.dispatchEvent({ type: "securitypolicyviolation", violatedDirective: "script-src", blockedURI: "inline" });
  var reported = p.sent.filter(function (message) { return message.type === "panel.diagnostic"; });
  assert.deepStrictEqual(JSON.parse(JSON.stringify(reported)), [{ type: "panel.diagnostic", payload: {
    event: "panel_csp_violation", section: null, error_class: "SecurityPolicyViolation", frames: [] } }]);
});

test("a rejection's own name is never reported as an error class", function () {
  var p = page(), named = new Error("x");
  named.name = "SecretClientHouse";
  var classes = [{ name: "SecretClientHouse", id: "record-1" }, named, new RangeError("y")].map(function (reason) {
    var before = p.sent.length;
    p.panel.section("example.broken" + before, function () { throw reason; });
    p.receive("panel.snapshot", snapshot("session-a", before));
    return p.sent.filter(function (message) { return message.type === "panel.diagnostic"; }).pop().payload.error_class;
  });
  assert.deepStrictEqual(classes, ["NotAnError", "Error", "RangeError"]);
});

test("text in an error's message that looks like a frame is never reported as one", function () {
  var p = page();
  p.panel.section("example.broken", function () {
    var error = new TypeError("bad\n    at secret_model (file:///Users/example/html/client_private.js:12:3)");
    error.stack = String(error) + "\n    at render (file:///Users/example/ph_composer/html/panel.js:5:1)";
    throw error;
  });
  p.receive("panel.snapshot", snapshot("session-a", 1));
  var reported = p.sent.filter(function (message) { return message.type === "panel.diagnostic"; })[0];
  assert.deepStrictEqual(JSON.parse(JSON.stringify(reported.payload.frames)),
    [{ file: "html/panel.js", line: 5, method: "render" }]);
});

test("a failure with an incident reference offers Get help, which opens Help & Diagnostics at it", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 1));
  p.receive("action.result", { request_id: "r1", session: "session-a", outcome: { status: "failed",
    effect: "none", message: "The change could not be prepared. Nothing was written.",
    detail: { incident: "PHC-3FA9C1" } } });

  assert.strictEqual(p.notice().actionButton.textContent, "Get help");
  p.notice().actionButton.listeners.click({});
  assert.deepStrictEqual(p.sent[p.sent.length - 1], { type: "panel.support", payload: { incident: "PHC-3FA9C1" } });
});

test("a failed setup or export with an incident also offers Get help", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 1));
  ["setup.result", "query.result", "file_export.result", "export.result"].forEach(function (type, index) {
    p.panel.notify("", "info"); p.panel.state.ui.notice = null;
    p.receive(type, { request_id: "r" + index, session: "session-a", outcome: { status: "failed", effect: "none",
      message: "That could not be done.", detail: { incident: "PHC-00000" + index } } });
    assert.strictEqual(p.panel.state.ui.notice.action.label, "Get help", type);
  });
});

test("a host failure is shown as an error; an unknown message type changes nothing", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 2));
  var before = p.panel.state;
  p.receive("not.a.type", {});
  assert.strictEqual(p.panel.state, before);
  p.receive("panel.failure", { message: "The panel message is not JSON." });
  assert.strictEqual(p.notice().getAttribute("data-tone"), "error");
});

test("a section that throws does not hide the refusal warning or stop the other sections", function () {
  var p = page(), later = [];
  p.receive("panel.snapshot", snapshot("session-a", 2));
  p.context.console = { error: function () {} };
  p.panel.section("broken.section", function () { throw new Error("render bug"); });
  p.panel.section("later.section", function (root, state) { later.push(state.revision); });
  p.receive("action.result", { request_id: "r1", session: "session-a", outcome: {
    status: "refused", code: "revision.stale", message: "The Model changed. Nothing was written." } });

  assert.strictEqual(p.notice().hidden, false);
  assert.strictEqual(p.notice().getAttribute("data-tone"), "warning");
  assert.deepStrictEqual(later, [2, 2]);
  assert.strictEqual(p.panel.state.ui.actionResult.request_id, "r1");
});

test("an Export report renders inside a fully sandboxed srcdoc iframe", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 4));
  p.panel.showTab("export");
  var init = p.sent.slice(-2);
  p.receive("export.result", { request_id: init[0].payload.request_id, session: "session-a",
    outcome: { status: "completed", value: { findings: [], repairs: [] } } });
  p.receive("export.result", { request_id: init[1].payload.request_id, session: "session-a",
    outcome: { status: "completed", value: null } });
  p.sent.length = 0;
  var pane = p.query("[data-section='export']");
  pane.querySelector("button").listeners.click({});
  var html = "<!doctype html><title>Export not created</title>";
  p.receive("export.result", { request_id: p.sent[0].payload.request_id, session: "session-a", outcome: {
    status: "completed", value: { task_id: "task-1", outcome: { status: "refused", code: "export.blocked",
      message: "Export not created. Resolve the blocking findings.", findings: [],
      value: { result: { findings: [] }, report_html: html } } } } });
  var frame = pane.querySelector("details").querySelector("iframe");
  assert.strictEqual(frame.srcdoc, html);
  assert.strictEqual(frame.getAttribute("sandbox"), "");
});

/* The Export tab: a reply is settled whichever tab is shown, and one that never comes has a way out. */
function exportPage() {
  var p = timedPage();
  p.asked = function (type) { return p.sent.filter(function (message) { return message.type === type; }); };
  p.answer = function (type, value) {
    var asked = p.asked(type), request = asked[asked.length - 1].payload;
    // Parsed afresh, as the host's script delivers it.
    p.receive("export.result", JSON.parse(JSON.stringify({ request_id: request.request_id, session: "session-a",
      outcome: { status: "completed", value: value } })));
  };
  p.button = function (text) {
    return p.query("[data-section='export']").querySelectorAll("button").filter(function (button) {
      return button.textContent === text;
    })[0];
  };
  p.readiness = function () {
    return p.query("[data-section='export']").querySelector(".phc-export-readiness").textContent;
  };
  // Runs the newest timer: the recovery timer of the request sent last.
  p.expire = function () { p.timers[p.timers.length - 1](); };
  p.panel.showTab("export");
  return p;
}
var READY = { findings: [], repairs: [], exporters: [] };
var RUNNING = { task_id: "task-1", stage: "reading", cancellable: true, outcome: null };

test("leaving Export before its replies arrive finds it ready on return", function () {
  var p = exportPage();
  p.panel.showTab("overview");
  p.answer("export.preflight", READY);
  p.answer("export.latest", null);
  p.panel.showTab("export");
  assert.strictEqual(p.readiness(), "Ready to export.");
  assert.strictEqual(p.button("Export HBJSON…").disabled, false);
  assert.strictEqual(p.asked("export.preflight").length, 1, "the check it left is the one it shows");

  p.panel.showTab("overview");
  p.receive("panel.snapshot", snapshot("session-a", 5));
  assert.strictEqual(p.asked("export.preflight").length, 1, "a hidden tab checks nothing");
  p.panel.showTab("export");
  assert.strictEqual(p.asked("export.preflight").length, 2, "an edited Model is checked again");
  assert.strictEqual(p.button("Export HBJSON…").disabled, true);
  p.answer("export.preflight", READY);
  assert.strictEqual(p.button("Export HBJSON…").disabled, false, "a check that finds the same enables it again");
});

test("an Export check that is never answered can be given up and run again", function () {
  var p = exportPage();
  p.answer("export.latest", null);
  p.timers[0]();
  assert.strictEqual(recoveryButton(p).textContent, "Stop waiting");
  recoveryButton(p).listeners.click({});
  assert.strictEqual(p.recovery().hidden, true);
  assert.strictEqual(p.readiness(), "The Model could not be checked.");
  assert.strictEqual(p.button("Export HBJSON…").disabled, true);

  p.button("Check again").listeners.click({});
  assert.strictEqual(p.readiness(), "Checking the Model…");
  p.answer("export.preflight", READY);
  assert.strictEqual(p.button("Export HBJSON…").disabled, false);
  assert.strictEqual(p.button("Check again"), undefined);
});

test("an export whose start is never answered is found again once the user stops waiting", function () {
  var p = exportPage();
  p.answer("export.preflight", READY);
  p.answer("export.latest", null);
  p.button("Export HBJSON…").listeners.click({});
  p.expire();
  p.panel.showTab("overview");
  assert.strictEqual(p.panel.state.ui.activeTab, "export", "a start still awaited holds the tab");
  recoveryButton(p).listeners.click({});
  assert.strictEqual(p.asked("export.start").length, 1, "the export is never started twice");
  assert.strictEqual(p.asked("export.latest").length, 2);
  p.answer("export.latest", RUNNING);
  assert.strictEqual(p.button("Cancel export").disabled, false);
});

test("an export status that is never answered frees the tab and reads the task again", function () {
  var p = exportPage();
  p.answer("export.preflight", READY);
  p.answer("export.latest", RUNNING);
  p.expire();
  assert.strictEqual(p.asked("export.status").length, 1);
  p.expire();
  recoveryButton(p).listeners.click({});
  assert.strictEqual(p.asked("export.latest").length, 2);
  p.panel.showTab("overview");
  assert.strictEqual(p.panel.state.ui.activeTab, "overview");
});

test("a report read of an earlier export asks nothing of the user once another export runs", function () {
  var p = exportPage();
  p.answer("export.preflight", READY);
  p.answer("export.latest", { task_id: "task-0", diagnostics: { report: { bytes: 10 } },
    outcome: { status: "completed", code: "export.complete", message: "Exported.", value: {} } });
  var report = p.query("[data-section='export']").querySelector(".phc-export-blocked-report");
  report.open = true;
  report.listeners.toggle({});
  assert.strictEqual(p.asked("export.status")[0].payload.part, "report");
  var expireRead = p.timers[p.timers.length - 1];
  p.button("Export HBJSON…").listeners.click({});
  p.answer("export.start", RUNNING);
  expireRead();
  assert.strictEqual(p.recovery().hidden, true);
});

test("a status never answered is forgotten once Cancel answers with the finished export", function () {
  var p = exportPage();
  p.answer("export.preflight", READY);
  p.answer("export.latest", RUNNING);
  p.expire();
  var expireStatus = p.timers[p.timers.length - 1];
  p.button("Cancel export").listeners.click({});
  p.answer("export.cancel", { task_id: "task-1", diagnostics: { report: { bytes: 10 } },
    outcome: { status: "completed", code: "export.complete", message: "Exported.", value: {} } });
  var report = p.query("[data-section='export']").querySelector(".phc-export-blocked-report");
  report.open = true;
  report.listeners.toggle({});
  expireStatus();
  assert.strictEqual(p.recovery().hidden, true, "nothing is left to wait for");
  p.answer("export.status", { fragment: { text: JSON.stringify("<p>Report</p>"), total_bytes: 15 } });
  assert.strictEqual(report.querySelector("iframe").srcdoc, "<p>Report</p>");
});

test("a running export found while another tab is shown does not hold that tab", function () {
  var p = exportPage();
  p.panel.showTab("overview");
  p.answer("export.latest", RUNNING);
  p.panel.showTab("windows");
  assert.strictEqual(p.panel.state.ui.activeTab, "windows");
  assert.strictEqual(p.asked("export.status").length, 0, "a hidden tab polls nothing");
  p.panel.showTab("export");
  p.panel.showTab("windows");
  assert.strictEqual(p.panel.state.ui.activeTab, "export", "Export holds its own tab while it runs");
});

/* panel.outcomeText: a contributor translator never stands between a result and its requester. */
var results = {
  completed: function (id, session) {
    return { request_id: id, session: session, outcome: { status: "completed", effect: "committed" } };
  },
  refused: function (id, session, message) {
    return { request_id: id, session: session,
      outcome: { status: "refused", code: "revision.stale", message: message } };
  },
  failed: function (id, session, message) {
    return { request_id: id, session: session,
      outcome: { status: "failed", code: "operation.failed", message: message } };
  }
};

function hookPage(extra) {
  var p = page(extra), logged = [];
  p.receive("panel.snapshot", snapshot("session-a", 7));
  p.context.console = { error: function (message) { logged.push(message); } };
  p.logged = logged;
  return p;
}

function requested(p) {
  var channel = p.modules.request.channel("session-a", p.panel.send, "probe");
  return { channel: channel, id: channel.run("example.probe", {}) };
}

test("a throwing translator is skipped, the result settles and a later translator's text shows", function () {
  var p = hookPage(), r = requested(p);
  p.panel.outcomeText(function () { throw new Error("hook bug"); }, { owner: "test.broken" });
  p.panel.outcomeText(function () { return "Said our way."; });
  p.receive("action.result", results.refused(r.id, "session-a", "Host words."));

  assert.strictEqual(p.panel.state.ui.actionResult.request_id, r.id);
  assert.strictEqual(p.notice().message.textContent, "Said our way.");
  assert.strictEqual(r.channel.consume(p.panel.state).status, "refused");
  assert.strictEqual(r.channel.busy(), false);
  assert.strictEqual(r.channel.consume(p.panel.state), null, "consumed once");
  assert.deepStrictEqual(p.logged, ["panel.outcomeText test.broken threw"]);
});

test("when every translator throws or declines, the host message shows with the outcome's tone", function () {
  var p = hookPage();
  p.panel.outcomeText(function () { throw new Error("hook bug"); });
  p.panel.outcomeText(function () { return null; });
  p.receive("action.result", results.refused("r1", "session-a", "Host words."));
  assert.strictEqual(p.notice().message.textContent, "Host words.");
  assert.strictEqual(p.notice().getAttribute("data-tone"), "warning");
  p.receive("action.result", results.failed("r2", "session-a", "It broke."));
  assert.strictEqual(p.notice().message.textContent, "It broke.");
  assert.strictEqual(p.notice().getAttribute("data-tone"), "error");
  assert.strictEqual(p.panel.state.ui.actionResult.outcome.code, "operation.failed", "the outcome is kept whole");
});

test("with no host message and no translator text the generic sentence shows", function () {
  var p = hookPage();
  p.panel.outcomeText(function () { throw new Error("hook bug"); });
  p.receive("action.result", results.refused("r1", "session-a"));
  assert.strictEqual(p.notice().message.textContent, "The change was not applied.");
});

test("declines fall through and non-string answers are skipped, never shown", function () {
  [null, undefined, "", "   ", 42, Promise.resolve("later"), { text: "object" }].forEach(function (answer) {
    var p = hookPage();
    p.panel.outcomeText(function () { return answer; }, { owner: "test.odd" });
    p.receive("action.result", results.refused("r1", "session-a", "Host words."));
    assert.strictEqual(p.notice().message.textContent, "Host words.", String(answer));
    var declined = answer === null || answer === undefined || (typeof answer === "string" && !answer.trim());
    assert.strictEqual(p.logged.length, declined ? 0 : 1, String(answer));
  });
});

test("the first valid text wins and later translators are not called", function () {
  var p = hookPage(), later = 0;
  p.panel.outcomeText(function () { return "First."; });
  p.panel.outcomeText(function () { later += 1; return "Second."; });
  p.receive("action.result", results.refused("r1", "session-a", "Host words."));
  assert.strictEqual(p.notice().message.textContent, "First.");
  assert.strictEqual(later, 0);
});

test("a translator that edits its input changes neither the kept result nor the next input", function () {
  var p = hookPage(), seen = null;
  p.panel.outcomeText(function (result) {
    result.request_id = "forged"; result.session = "session-b"; result.outcome.status = "completed";
    return null;
  });
  p.panel.outcomeText(function (result) { seen = result; return null; });
  p.receive("action.result", results.refused("r1", "session-a", "Host words."));
  assert.deepStrictEqual([seen.request_id, seen.session, seen.outcome.status], ["r1", "session-a", "refused"]);
  var kept = p.panel.state.ui.actionResult;
  assert.deepStrictEqual([kept.request_id, kept.session, kept.outcome.status], ["r1", "session-a", "refused"]);
});

test("completed outcomes and another Model's results never reach a translator", function () {
  var p = hookPage(), calls = 0;
  p.panel.outcomeText(function () { calls += 1; return "No."; });
  p.receive("action.result", results.completed("r1", "session-a"));
  var before = p.panel.state;
  p.receive("action.result", results.refused("r2", "session-b", "Elsewhere."));
  assert.strictEqual(calls, 0);
  assert.strictEqual(p.panel.state, before);
  assert.strictEqual(p.notice().hidden, true);
});

test("a disposer removes only its own translator, keeps order and is safe to call twice", function () {
  var p = hookPage(), calls = [];
  function hook(name) { return function () { calls.push(name); return null; }; }
  p.panel.outcomeText(hook("a"));
  var disposeB = p.panel.outcomeText(hook("b"));
  p.panel.outcomeText(hook("c"));
  disposeB();
  disposeB();
  p.receive("action.result", results.refused("r1", "session-a", "Host words."));
  assert.deepStrictEqual(calls, ["a", "c"]);
});

test("a translator disposed or added during a call changes the next outcome, not the current one", function () {
  var p = hookPage(), calls = [], disposeSelf;
  disposeSelf = p.panel.outcomeText(function () {
    calls.push("self");
    disposeSelf();
    p.panel.outcomeText(function () { calls.push("late"); return null; });
    return null;
  });
  p.panel.outcomeText(function () { calls.push("next"); return "Next."; });
  p.receive("action.result", results.refused("r1", "session-a", "Host words."));
  assert.deepStrictEqual(calls, ["self", "next"]);
  assert.strictEqual(p.notice().message.textContent, "Next.");

  calls.length = 0;
  p.receive("action.result", results.refused("r2", "session-a", "Host words."));
  assert.deepStrictEqual(calls, ["next"], "the disposed translator is gone and the later one is after the winner");
});

test("a missing or throwing console cannot strand the result", function () {
  [undefined, { error: function () { throw new Error("console bug"); } }].forEach(function (console) {
    var p = hookPage(), r = requested(p);
    p.context.console = console;
    p.panel.outcomeText(function () { throw new Error("hook bug"); });
    p.receive("action.result", results.refused(r.id, "session-a", "Host words."));
    assert.strictEqual(p.notice().message.textContent, "Host words.");
    assert.strictEqual(r.channel.consume(p.panel.state).status, "refused");
  });
});

test("a registration without a function or with an empty owner throws and inserts nothing", function () {
  var p = hookPage(), calls = 0;
  assert.throws(function () { p.panel.outcomeText("not a function"); }, /needs a function/);
  assert.throws(function () { p.panel.outcomeText(function () { calls += 1; return "No."; }, { owner: "" }); },
    /owner must be a nonempty string/);
  p.receive("action.result", results.refused("r1", "session-a", "Host words."));
  assert.strictEqual(calls, 0);
  assert.strictEqual(p.notice().message.textContent, "Host words.");
});

test("PipeTypes Delete queries file-wide usage and enables replacement when only an inactive version uses the type",
  function () {
    var p = page(["features/piping/pipe_types", "line_groups/shared", "inventory_forms"]);
    var section = p.modules["features/piping/pipe_types"];
    var host = p.query("main") || p.context.document.body;
    var view = new section.PipeTypes(host, {
      session: "session-a",
      send: function (type, payload) { p.sent.push({ type: type, payload: payload }); }
    });
    var records = [
      { id: "ppt_111111111111", values: { name: "Unused-In-Active", material: 2, diameter_mm: 12.7,
        insulation_thickness_mm: 12.7, insulation_conductivity_w_mk: 0.04, insulation_reflective: true,
        insulation_quality: 1, color: null, notes: null }, display: { color: "#112233" }, used_length_m: 0 },
      { id: "ppt_222222222222", values: { name: "Alt", material: 2, diameter_mm: 12.7,
        insulation_thickness_mm: 12.7, insulation_conductivity_w_mk: 0.04, insulation_reflective: true,
        insulation_quality: 1, color: null, notes: null }, display: { color: "#445566" }, used_length_m: 0 }
    ];
    p.receive("panel.snapshot", snapshot("session-a", 4, {
      sections: { "ph_composer.piping.pipe_types": { status: "completed", revision: 4, value: { records: records } } }
    }));
    view.render(p.panel.state, true);
    view.table.replacement.open(records[0], records);

    assert.strictEqual(p.sent.length, 1);
    assert.strictEqual(p.sent[0].type, "query.invoke");
    assert.strictEqual(p.sent[0].payload.name, "ph_composer.piping.pipe_types.usage");
    assert.strictEqual(p.sent[0].payload.params.id, "ppt_111111111111");
    assert.strictEqual(view.table.replacement.submitButton.disabled, true);
    assert.strictEqual(view.table.replacement.inUse, false);

    p.receive("query.result", {
      session: "session-a",
      request_id: p.sent[0].payload.request_id,
      outcome: {
        status: "completed",
        revision: 4,
        value: {
          id: "ppt_111111111111",
          count: 1,
          used_length_m: 3.0,
          versions: [{ id: "bvr_222222222222", name: "V2", active: false, count: 1, used_length_m: 3.0 }],
          incomplete: false
        }
      }
    });
    view.render(p.panel.state, true);
    assert.strictEqual(view.table.replacement.inUse, true);
    assert.strictEqual(view.table.replacement.select.parentNode.hidden, false);
    assert.match(view.table.replacement.uses.textContent, /V2 \(inactive\)/);
    assert.strictEqual(view.table.replacement.submitButton.textContent, "Replace and delete");
    assert.strictEqual(view.table.replacement.submitButton.disabled, true);
    view.dispose();
  });

test("closing PipeTypes Delete before usage arrives cancels the pending request without a recovery warning",
  function () {
    var p = page(["features/piping/pipe_types", "line_groups/shared", "inventory_forms"]);
    var timers = [];
    p.context.setTimeout = function (fn) { timers.push(fn); return timers.length; };
    p.context.clearTimeout = function (id) { if (id) timers[id - 1] = null; };
    var section = p.modules["features/piping/pipe_types"];
    var host = p.query("main") || p.context.document.body;
    var view = new section.PipeTypes(host, {
      session: "session-a",
      send: function (type, payload) { p.sent.push({ type: type, payload: payload }); }
    });
    var records = [
      { id: "ppt_111111111111", values: { name: "PEX", material: 2, diameter_mm: 12.7,
        insulation_thickness_mm: 12.7, insulation_conductivity_w_mk: 0.04, insulation_reflective: true,
        insulation_quality: 1, color: null, notes: null }, display: { color: "#112233" }, used_length_m: 0 }
    ];
    p.receive("panel.snapshot", snapshot("session-a", 4, {
      sections: { "ph_composer.piping.pipe_types": { status: "completed", revision: 4, value: { records: records } } }
    }));
    view.render(p.panel.state, true);
    view.table.replacement.open(records[0], records);
    assert.strictEqual(view.fileUsage.channel.busy(), true);
    var reqId = p.sent[0].payload.request_id;

    view.table.replacement.cancel.listeners.click({});
    assert.strictEqual(view.fileUsage.channel.busy(), false);

    p.receive("query.result", {
      session: "session-a", request_id: reqId,
      outcome: { status: "completed", revision: 4,
        value: { id: "ppt_111111111111", count: 0, used_length_m: 0, versions: [], incomplete: false } }
    });
    timers.forEach(function (fn) { if (fn) fn(); });
    assert.strictEqual(p.notice().hidden, true);
    view.dispose();
  });

test("hidden-pane sections skip same-session updates until shown, while global sections still render", function () {
  var p = page();
  var overview = [], assemblies = [], global = [];
  p.panel.section("test.overview", function (_root, state) { overview.push(state.revision); }, { pane: "overview" });
  p.panel.section("test.assemblies", function (_root, state) { assemblies.push(state.revision); },
    { pane: "assemblies" });
  p.panel.section("test.global", function (_root, state) { global.push(state.revision); });
  p.receive("panel.snapshot", snapshot("session-a", 1));
  assert.deepStrictEqual(overview, [1]);
  assert.deepStrictEqual(assemblies, []);
  // Mount global outside any pane to verify global sections always render
  assert.deepStrictEqual(global, [1]);

  var footerRoot = p.query("[data-section='footer']");
  assert.ok(footerRoot, "footer exists outside data-pane");
  var rev2 = snapshot("session-a", 2);
  p.receive("panel.snapshot", rev2);
  assert.deepStrictEqual(overview, [1, 2]);
  assert.deepStrictEqual(assemblies, [], "hidden assemblies pane stays skipped");
  assert.ok(footerRoot.children.length > 0);

  p.panel.showTab("assemblies");
  assert.deepStrictEqual(overview, [1, 2], "leaving overview stops rendering overview");
  assert.deepStrictEqual(assemblies, [2], "switching to assemblies renders immediately with current state");

  p.receive("panel.snapshot", snapshot("session-a", 3));
  assert.deepStrictEqual(overview, [1, 2]);
  assert.deepStrictEqual(assemblies, [2, 3]);

  // Session switch re-renders previously mounted panes so stale session state is disposed/replaced
  p.receive("panel.snapshot", snapshot("session-b", 1));
  assert.deepStrictEqual(overview, [1, 2, 1], "previously mounted overview re-renders on session switch");
  assert.deepStrictEqual(assemblies, [2, 3, 1], "active assemblies re-renders on session switch");
});

test("recovery state renders hidden panes so unanswered channels can settle", function () {
  var p = timedPage(), overview = [], assemblies = [];
  var channel = p.modules.request.channel("session-a", p.panel.send, "hidden-edit");
  p.panel.section("test.overview", function (_root, state) {
    overview.push(state.revision);
    channel.consume(state);
  }, { pane: "overview" });
  p.panel.section("test.assemblies", function (_root, state) { assemblies.push(state.revision); },
    { pane: "assemblies" });
  p.receive("panel.snapshot", snapshot("session-a", 5, { presentation_sequence: 2 }));
  var id = channel.run("example.command", {});
  var beforeSwitch = overview.length;
  p.panel.showTab("assemblies");
  assert.strictEqual(overview.length, beforeSwitch, "switching away does not render hidden overview");
  p.timers[0]();
  assert.ok(overview.length > beforeSwitch, "unconfirmed request triggers hidden pane render");
  p.receive("action.result", { request_id: id, session: "session-a", presentation_sequence: 2,
    outcome: { status: "completed", revision: 5 } });
  assert.strictEqual(channel.busy(), false, "hidden channel settled while assemblies remained active");
  assert.deepStrictEqual(assemblies.slice(-1), [5]);
});

test("late section registration only renders when global or mounted in the active pane", function () {
  var p = page(), hidden = [], active = [];
  p.receive("panel.snapshot", snapshot("session-a", 5));
  p.panel.section("test.late_hidden", function (_root, state) { hidden.push(state.revision); }, { pane: "assemblies" });
  assert.deepStrictEqual(hidden, []);
  p.panel.section("test.late_active", function (_root, state) { active.push(state.revision); }, { pane: "overview" });
  assert.deepStrictEqual(active, [5]);
});

test("a hidden pane still consumes its action result before a second action overwrites the slot", function () {
  var p = timedPage(), overview = [], assemblies = [];
  var hiddenChannel = p.modules.request.channel("session-a", p.panel.send, "overview-edit");
  var activeChannel = p.modules.request.channel("session-a", p.panel.send, "assembly-edit");
  p.panel.section("test.overview", function (_root, state) {
    overview.push(state.revision);
    hiddenChannel.consume(state);
  }, { pane: "overview" });
  p.panel.section("test.assemblies", function (_root, state) {
    assemblies.push(state.revision);
    activeChannel.consume(state);
  }, { pane: "assemblies" });
  p.receive("panel.snapshot", snapshot("session-a", 5, { presentation_sequence: 2 }));

  var firstId = hiddenChannel.run("overview.command", {});
  p.panel.showTab("assemblies");
  var secondId = activeChannel.run("assemblies.command", {});

  p.receive("action.result", { request_id: firstId, session: "session-a", presentation_sequence: 2,
    outcome: { status: "completed", revision: 5 } });
  assert.strictEqual(hiddenChannel.busy(), false, "hidden owner settled on its correlated result");

  var overviewBeforeSecond = overview.length;
  p.receive("action.result", { request_id: secondId, session: "session-a", presentation_sequence: 2,
    outcome: { status: "completed", revision: 5 } });
  assert.strictEqual(activeChannel.busy(), false);
  assert.strictEqual(overview.length, overviewBeforeSecond, "unrelated hidden pane stayed skipped");
  p.timers.forEach(function (fn) { if (fn) fn(); });
  assert.strictEqual(p.recovery().hidden, true, "no recovery warning fires after both results settled");
});

test("a refused first table_view preference rolls back to null when no snapshot preferences arrive", function () {
  var p = page();
  var preferences = p.modules.units.preferences;
  p.receive("panel.snapshot", snapshot("session-a", 1, { presentation_sequence: 1 }));
  assert.strictEqual(preferences.tableView("host.table"), null);

  var requestId = p.panel.setPreference("table_view", "spaces", { scope: "host.table" });
  assert.strictEqual(preferences.tableView("host.table"), "spaces");

  p.receive("preferences.result", {
    request_id: requestId,
    status: "refused",
    message: "View preference refused."
  });
  assert.strictEqual(preferences.tableView("host.table"), null);
  assert.strictEqual(p.panel.state.ui.notice.tone, "error");
});

test("a mounted inactive pane skips a fresh delta and the active pane's result", function () {
  var p = page(), paints = 0;
  p.panel.section("test.overview", function () { paints += 1; }, { pane: "overview" });
  p.receive("panel.snapshot", snapshot("session-a", 5, { presentation_sequence: 1 }));
  p.panel.showTab("assemblies");
  assert.strictEqual(paints, 1);
  p.receive("panel.delta", { session: "session-a", revision: 6, presentation_sequence: 2, base_sequence: 1,
    edit_path: [], authoritative: true, sections: {} });
  assert.strictEqual(p.panel.state.revision, 6);
  assert.strictEqual(paints, 1);
  p.receive("action.result", { request_id: "edit", session: "session-a", presentation_sequence: 2,
    outcome: { status: "completed", revision: 6 } });
  assert.strictEqual(paints, 1);
});

test("an unopened pane can receive a viewport command without rendering for unrelated snapshots", function () {
  var p = page(), seen = [];
  p.panel.section("test.viewport", function (_root, state) { seen.push(state.revision); },
    { pane: "windows", renderWhenHidden: function (state) { return state.revision === 6; } });
  p.receive("panel.snapshot", snapshot("session-a", 5, { presentation_sequence: 1 }));
  p.receive("panel.delta", { session: "session-a", revision: 6, presentation_sequence: 2, base_sequence: 1,
    edit_path: [], authoritative: true, sections: {} });
  p.receive("panel.delta", { session: "session-a", revision: 7, presentation_sequence: 3, base_sequence: 2,
    edit_path: [], authoritative: true, sections: {} });
  assert.deepStrictEqual(seen, [6]);
});

test("a compatibility name follows its inventory through splices, refusals and session replacement", function () {
  var p = page();
  p.receive("panel.snapshot", snapshot("session-a", 1, { presentation_sequence: 1,
    section_aliases: { legacy: "current" },
    sections: { current: { status: "completed", revision: 1, value: { records: [{ id: 1 }] } } } }));
  var first = p.panel.state.sections;
  assert.strictEqual(first.legacy, first.current);
  p.receive("panel.delta", { session: "session-a", revision: 2, presentation_sequence: 2, base_sequence: 1,
    authoritative: true, edit_path: [], sections: {},
    row_splices: { current: { field: "records", start: 0, remove: 1, rows: [{ id: 2 }] } } });
  assert.strictEqual(p.panel.state.sections.legacy.value.records[0].id, 2);
  assert.strictEqual(first.legacy.value.records[0].id, 1);
  p.receive("panel.delta", { session: "session-a", revision: 3, presentation_sequence: 3, base_sequence: 2,
    authoritative: true, edit_path: [], sections: { current: { status: "refused", code: "test.refused" } } });
  assert.strictEqual(p.panel.state.sections.legacy.code, "test.refused");
  p.receive("panel.snapshot", snapshot("session-b", 1, { presentation_sequence: 4 }));
  assert.strictEqual(p.panel.state.sections.legacy, undefined);
});
