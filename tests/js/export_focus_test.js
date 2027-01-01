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

test("Export tab keeps focus on the matching list Locate button when two lists share a finding sentence", function () {
  var o = setup();
  o.deliver("export.result", {
    request_id: o.lastSent("export.preflight").payload.request_id,
    session: "s1",
    outcome: { status: "completed", value: { findings: [], exporters: [], repairs: [] } }
  });
  // Trigger a new preflight by advancing the revision.
  o.deliver("panel.snapshot", {
    session: "s1",
    revision: 2,
    sections: {},
    preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
  });
  var pre = o.lastSent("export.preflight");
  var shared = {
    code: "space.volume_empty",
    section: "ph_composer.spaces.export.spaces",
    message: "Space has no floor area.",
    locate: { name: "ph_composer.zones.faces.locate", params: { zones: [{ zone_id: "zon_a", zone_path: [1] }] } }
  };
  o.deliver("export.result", {
    request_id: pre.payload.request_id,
    session: "s1",
    outcome: {
      status: "completed",
      value: {
        exporters: [{ name: "metr", label: "METr", format: "METr JSON" }],
        repairs: [],
        findings: [
          Object.assign({}, shared, { object_id: "spc_1", blocks_export: false, blocks: ["metr"] }),
          Object.assign({}, shared, { object_id: "spc_2", blocks_export: false })
        ]
      }
    }
  });
  var locateButtons = o.root.querySelectorAll("button").filter(function (node) {
    return node.textContent === "Locate";
  });
  assert.strictEqual(locateButtons.length, 2);
  assert.notStrictEqual(locateButtons[0].getAttribute("data-focus-key"),
    locateButtons[1].getAttribute("data-focus-key"));
  locateButtons[1].focus();

  // Trigger a repaint (failed export.latest clears nothing else) and confirm focus stays on the second Locate.
  o.deliver("export.result", {
    request_id: o.lastSent("export.latest").payload.request_id,
    session: "s1",
    outcome: { status: "refused", message: "Busy." }
  });
  var locateAfter = o.root.querySelectorAll("button").filter(function (node) {
    return node.textContent === "Locate";
  });
  assert.strictEqual(o.doc.activeElement === locateAfter[1], true, "second list Locate button keeps focus");
});

test("Check again resolving to a global blocker moves focus to readiness when Export is disabled", function () {
  var o = setup();
  o.deliver("panel.snapshot", {
    session: "s1",
    revision: 2,
    sections: {},
    preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
  });
  var failedPre = o.lastSent("export.preflight");
  o.deliver("export.result", {
    request_id: failedPre.payload.request_id,
    session: "s1",
    outcome: { status: "refused", code: "request.abandoned", message: "Timed out." }
  });
  var retry = buttonNamed(o.root, "Check again");
  assert.ok(retry);
  retry.focus();
  retry.listeners.click({});
  o.doc.activeElement = o.doc.body;

  var retriedPre = o.lastSent("export.preflight");
  o.deliver("export.result", {
    request_id: retriedPre.payload.request_id,
    session: "s1",
    outcome: {
      status: "completed",
      value: {
        exporters: [{ name: "metr", label: "METr", format: "METr JSON" }],
        repairs: [],
        findings: [
          { code: "project.missing", section: "ph_composer.project.export.details",
            message: "Project details are missing.", blocks_export: true },
          { code: "mechanical.fan_quantity_not_in_metr", section: "ph_composer.mechanical.export.fans",
            message: "Fan quantity note.", blocks_export: false, exporters: ["metr"],
            locate: { name: "ph_composer.mechanical.fans.locate", params: { ids: ["fan_1"] } } }
        ]
      }
    }
  });
  var readiness = o.root.querySelector(".phc-export-readiness");
  assert.strictEqual(o.doc.activeElement === readiness, true,
    "focus lands on readiness line instead of a collapsed advisory Locate button");
});

function deliverPreflight(o, revision, repairs) {
  o.deliver("panel.snapshot", {
    session: "s1",
    revision: revision,
    sections: {},
    preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
  });
  var pre = o.lastSent("export.preflight");
  o.deliver("export.result", {
    request_id: pre.payload.request_id,
    session: "s1",
    outcome: {
      status: "completed",
      value: { findings: [], exporters: [{ name: "metr", label: "METr", format: "METr JSON" }], repairs: repairs }
    }
  });
}

function repairInput(root, id) {
  return root.querySelectorAll("input").filter(function (node) {
    return node.getAttribute("data-focus-key") === "repair:" + id;
  })[0] || null;
}

test("Export tab drops vanished repair IDs and resets them to their default if they reappear", function () {
  var o = setup();
  var restoreId = "ph_composer.zones.restore.zon_BBBBBBBBBBBB";
  var solveId = "ph_composer.zones.solve_all";
  deliverPreflight(o, 2, [
    { id: restoreId, label: "Restore exploded Zone", checked: false },
    { id: solveId, label: "Re-solve adjacencies before export", checked: false }
  ]);
  var box = repairInput(o.root, restoreId);
  assert.ok(box);
  assert.strictEqual(box.checked, false);
  box.checked = true;
  box.listeners.change({});

  // Preflight updates after Undo or Restore: restoreId disappears.
  deliverPreflight(o, 3, [
    { id: solveId, label: "Re-solve adjacencies before export", checked: true }
  ]);
  buttonNamed(o.root, "Export HBJSON…").listeners.click({});
  var start = o.lastSent("export.start");
  assert.deepStrictEqual(start.payload.repairs, [solveId]);

  // Cancel start so another preflight can run, then restoreId reappears unchecked.
  o.deliver("export.result", {
    request_id: start.payload.request_id,
    session: "s1",
    outcome: { status: "cancelled", message: "Export cancelled." }
  });
  deliverPreflight(o, 4, [
    { id: restoreId, label: "Restore exploded Zone", checked: false },
    { id: solveId, label: "Re-solve adjacencies before export", checked: false }
  ]);
  assert.strictEqual(repairInput(o.root, restoreId).checked, false);
});

test("Export tab updates untouched repair defaults across preflights while preserving user toggles", function () {
  var o = setup();
  var solveId = "ph_composer.zones.solve_all";
  var otherId = "ph_composer.spaces.restore_position.vol_1";
  deliverPreflight(o, 2, [
    { id: solveId, label: "Re-solve adjacencies before export", checked: true },
    { id: otherId, label: "Restore Volume position", checked: true }
  ]);
  assert.strictEqual(repairInput(o.root, solveId).checked, true);

  // User explicitly unchecks otherId, leaves solveId untouched.
  var otherBox = repairInput(o.root, otherId);
  otherBox.checked = false;
  otherBox.listeners.change({});

  // Next preflight flips solveId default to false while keeping otherId default true.
  deliverPreflight(o, 3, [
    { id: solveId, label: "Re-solve adjacencies before export (exploded Zone)", checked: false },
    { id: otherId, label: "Restore Volume position", checked: true }
  ]);
  assert.strictEqual(repairInput(o.root, solveId).checked, false);
  assert.strictEqual(repairInput(o.root, otherId).checked, false);

  buttonNamed(o.root, "Export HBJSON…").listeners.click({});
  assert.deepStrictEqual(o.lastSent("export.start").payload.repairs, []);
});

test("Export tab keeps explicit repair opt-outs across a failed preflight and preserves declared repair order",
  function () {
    var o = setup();
    var restoreId = "ph_composer.zones.restore.zon_BBBBBBBBBBBB";
    var solveId = "ph_composer.zones.solve_all";
    deliverPreflight(o, 2, [
      { id: restoreId, label: "Restore exploded Zone", checked: false },
      { id: solveId, label: "Re-solve adjacencies before export", checked: true }
    ]);
    var solveBox = repairInput(o.root, solveId);
    solveBox.checked = false;
    solveBox.listeners.change({});

    // A busy preflight failure must not wipe the user's opt-out.
    o.deliver("panel.snapshot", {
      session: "s1",
      revision: 3,
      sections: {},
      preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
    });
    o.deliver("export.result", {
      request_id: o.lastSent("export.preflight").payload.request_id,
      session: "s1",
      outcome: { status: "refused", code: "session.busy", message: "Busy." }
    });
    buttonNamed(o.root, "Check again").listeners.click({});
    o.deliver("export.result", {
      request_id: o.lastSent("export.preflight").payload.request_id,
      session: "s1",
      outcome: {
        status: "completed",
        value: {
          findings: [],
          exporters: [{ name: "metr", label: "METr", format: "METr JSON" }],
          repairs: [
            { id: restoreId, label: "Restore exploded Zone", checked: false },
            { id: solveId, label: "Re-solve adjacencies before export", checked: true }
          ]
        }
      }
    });
    assert.strictEqual(repairInput(o.root, solveId).checked, false);
    buttonNamed(o.root, "Export HBJSON…").listeners.click({});
    assert.deepStrictEqual(o.lastSent("export.start").payload.repairs, []);

    // Cancel start, check both repairs in reverse order, and confirm declared order is sent.
    o.deliver("export.result", {
      request_id: o.lastSent("export.start").payload.request_id,
      session: "s1",
      outcome: { status: "cancelled", message: "Export cancelled." }
    });
    var second = repairInput(o.root, solveId);
    second.checked = true;
    second.listeners.change({});
    var first = repairInput(o.root, restoreId);
    first.checked = true;
    first.listeners.change({});
    buttonNamed(o.root, "Export HBJSON…").listeners.click({});
    assert.deepStrictEqual(o.lastSent("export.start").payload.repairs, [restoreId, solveId]);
  });
