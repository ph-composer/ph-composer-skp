"use strict";

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function harness(extraModules) {
  var sent = [], timers = [];
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl,
    innerWidth: 1280, innerHeight: 800,
    setTimeout: function (fn) { timers.push(fn); return timers.length; },
    clearTimeout: function (id) { if (id) timers[id - 1] = null; }
  };
  context.window = context;
  dom.attachEvents(context);
  var names = ["panel", "features/piping/assign_bar", "features/piping/schedule", "line_groups/schedule",
    "line_groups/shared", "features/piping/shared"].concat(extraModules || []);
  var modules = panelSource.start(context, names);
  var send = function (type, payload) { sent.push({ type: type, payload: payload }); };
  return { context: context, modules: modules, sent: sent, send: send };
}

function plain(value) {
  return JSON.parse(JSON.stringify(value));
}

function pipeTypes() {
  return [{ id: "ppt_1", values: { name: "PEX 1/2" } }];
}

function barState(selected, opts) {
  opts = opts || {};
  return {
    revision: opts.revision || 1,
    ui: { actionResult: opts.actionResult || null, viewResults: opts.viewResults || {}, queryResults: {} },
    sections: {
      "ph_composer.piping.pipes.selected": {
        status: "completed",
        value: { edges: selected, ignored: [], ignored_total: 0, make_refusal: null }
      },
      "ph_composer.piping.pipe_tool": {
        status: "completed",
        value: opts.tool || { active: false, pipe_type_id: null, role: "trunk", values: {}, gesture_limit: 250 }
      }
    }
  };
}

function settled(session, reqId, revision) {
  return {
    session: session,
    request_id: reqId,
    outcome: { status: "completed", code: "ok", effect: "committed", revision: revision || 1, value: {} }
  };
}

function selectedEdge(id, values) {
  return {
    path: [500, id],
    reference: { group_path: [500], entity_path: [500, id], entity_id: values.role ? "ppe_" + id : null },
    group: { group_id: "ppg_1", group_path: [500], hot_water_system_id: "hws_1" },
    reason: null,
    values: values,
    copied: false,
    record_problem: null,
    write_refusal: null
  };
}

test("AssignBar shows Tap only for twig, keeps blank default, preserves mixed, clears uniform, and arms tool",
  function () {
    var h = harness();
    var notices = [];
    var Bar = h.modules["features/piping/assign_bar"].AssignBar;
    var bar = new Bar("session-a", h.send, function () { return null; },
      function (message, tone) { notices.push([message, tone]); }, function () {});
    h.context.document.body.appendChild(bar.root);

    bar.render(barState([selectedEdge(1, {})]), pipeTypes());
    assert.strictEqual(bar.fields.tap_name.hidden, true);
    bar.role.value = "twig";
    bar.changed();
    assert.strictEqual(bar.fields.tap_name.hidden, false);
    assert.strictEqual(bar.tap.value, "");
    bar.type.value = "ppt_1";
    bar.chosen = "ppt_1";

    // Blank Tap on armTool omits tap_name so painting does not erase existing tap names.
    bar.armTool();
    var choose = h.sent.pop();
    assert.strictEqual(choose.type, "view.invoke");
    assert.strictEqual(choose.payload.name, "ph_composer.piping.pipe_tool.choose");
    assert.deepStrictEqual(plain(choose.payload.params), { pipe_type_id: "ppt_1", role: "twig" });
    var viewResults = {};
    viewResults[choose.payload.request_id] = settled("session-a", choose.payload.request_id);

    // Mixed twig selection shows Mixed (kept) and omits tap_name unless edited.
    var mixedEdges = [
      selectedEdge(1, { pipe_type_id: "ppt_1", role: "twig", tap_name: "Kitchen sink" }),
      selectedEdge(2, { pipe_type_id: "ppt_1", role: "twig", tap_name: "Shower" })
    ];
    bar.render(barState(mixedEdges, { viewResults: viewResults }), pipeTypes());
    assert.strictEqual(bar.tap.value, "");
    assert.strictEqual(bar.tap.placeholder, "Mixed (kept)");
    // Arming the blank twig tool and stopping it without changing the selection restores Mixed (kept).
    bar.render(barState(mixedEdges, {
      tool: { active: true, pipe_type_id: "ppt_1", role: "twig", values: {}, gesture_limit: 250 }
    }), pipeTypes());
    bar.render(barState(mixedEdges, {
      tool: { active: false, pipe_type_id: "ppt_1", role: "twig", values: {}, gesture_limit: 250 }
    }), pipeTypes());
    assert.strictEqual(bar.tap.placeholder, "Mixed (kept)");
    bar.submit("assign");
    var mixedAssign = h.sent.pop();
    assert.strictEqual("tap_name" in mixedAssign.payload.params, false);

    // Uniform twig selection populates Tap; clearing it sends tap_name: null; Enter submits.
    var uniformEdges = [selectedEdge(3, { pipe_type_id: "ppt_1", role: "twig", tap_name: "Kitchen sink" })];
    bar.render(barState(uniformEdges, {
      revision: 2,
      actionResult: settled("session-a", mixedAssign.payload.request_id, 2)
    }), pipeTypes());
    assert.strictEqual(bar.tap.value, "Kitchen sink");
    bar.tap.value = "";
    bar.tap.listeners.input({});
    bar.tap.listeners.keydown({ key: "Enter", preventDefault: function () {} });
    var clearAssign = h.sent.pop();
    assert.strictEqual(clearAssign.payload.params.tap_name, null);

    // Armed tool with Tap forwards tap_name on choose.
    bar.render(barState(uniformEdges, {
      revision: 3,
      actionResult: settled("session-a", clearAssign.payload.request_id, 3)
    }), pipeTypes());
    bar.tap.value = "  Lavatory ";
    bar.tap.listeners.input({});
    bar.armTool();
    var armedChoose = h.sent.pop();
    assert.strictEqual(armedChoose.payload.params.tap_name, "Lavatory");
    bar.dispose();
  });

test("Piping Schedule edits twig tap inline via pipes.set_tap, cancels on Escape, and preserves Locate",
  function () {
    var h = harness();
    var notices = [], refreshes = 0;
    var root = h.context.document.createElement("div");
    h.context.document.body.appendChild(root);
    var runs = [
      { identifier: "pipe_branch1", display_name: "Unit A Branch 1", role: "branch",
        hot_water_system_id: "hws_1", hot_water_system_name: "HWS-1",
        group: { group_id: "ppg_1", group_path: [500], name: "Unit A" },
        parent: null, parent_name: null, pipe_type_id: "ppt_1", pipe_type_name: "PEX",
        length_m: 3, line_count: 1, values: {}, closed: false, edge_paths: [[500, 10]],
        shared: false, findings: [] },
      { identifier: "pipe_twig1", display_name: "Unit A Twig 1", role: "twig",
        hot_water_system_id: "hws_1", hot_water_system_name: "HWS-1",
        group: { group_id: "ppg_1", group_path: [500], name: "Unit A" },
        parent: "pipe_branch1", parent_name: "Unit A Branch 1", pipe_type_id: "ppt_1", pipe_type_name: "PEX",
        length_m: 1, line_count: 1, values: {}, closed: false, edge_paths: [[500, 11]],
        shared: false, findings: [] }
    ];
    var read = {
      busy: function () { return false; },
      stale: function () { return false; },
      value: function () {
        return {
          runs: runs,
          totals: { by_role: [], run_count: runs.length, line_count: 2,
            distribution_length_m: 4, recirculation_length_m: 0 },
          systems: [], unreadable: [], unreadable_total: 0
        };
      }
    };
    var Schedule = h.modules["line_groups/schedule"].Schedule;
    var viewFactory = h.modules["features/piping/schedule"].createView;
    var schedule = new Schedule(root, "session-a", h.send, h.modules["features/piping/shared"].SPEC,
      viewFactory, read, function () { refreshes += 1; },
      function (message, tone) { notices.push([message, tone]); });
    var state = { revision: 1, ui: { actionResult: null, viewResults: {}, queryResults: {} } };
    schedule.render(state, true);

    var branchCell = schedule.mount._table.rows["pipe_branch1#0"].cells.display_name;
    var twigCell = schedule.mount._table.rows["pipe_twig1#1"].cells.display_name;
    assert.strictEqual(branchCell.querySelector(".piping-tap-button"), null);
    var editButton = twigCell.querySelector(".piping-tap-button");
    assert.ok(editButton);

    // Open inline editor; Escape cancels without sending.
    editButton.listeners.click({ stopPropagation: function () {} });
    var input = twigCell.querySelector("input");
    assert.ok(input);
    input.value = "Wrong tap";
    input.listeners.input({});
    input.listeners.keydown({ key: "Escape", preventDefault: function () {} });
    assert.strictEqual(h.sent.length, 0);
    assert.ok(twigCell.querySelector(".piping-tap-button"));

    // Clicking the twig row label outside controls still triggers runs.locate.
    schedule.mount.listeners.click({ target: twigCell.querySelector(".piping-run-label") });
    assert.strictEqual(h.sent.length, 1);
    assert.strictEqual(h.sent[0].payload.name, "ph_composer.piping.runs.locate");
    var viewResults = {};
    viewResults[h.sent[0].payload.request_id] = settled("session-a", h.sent[0].payload.request_id);
    schedule.render({ revision: 1, ui: { actionResult: null, viewResults: viewResults, queryResults: {} } }, true);

    // Open again, type tap name, press Enter -> sends pipes.set_tap; refusal keeps open; completion refreshes.
    twigCell.querySelector(".piping-tap-button").listeners.click({ stopPropagation: function () {} });
    input = twigCell.querySelector("input");
    input.value = "  Kitchen   sink ";
    input.listeners.input({});
    input.listeners.keydown({ key: "Enter", preventDefault: function () {} });
    assert.strictEqual(h.sent.length, 2);
    assert.strictEqual(h.sent[1].payload.name, "ph_composer.piping.pipes.set_tap");
    assert.deepStrictEqual(plain(h.sent[1].payload.params), { edge_paths: [[500, 11]], tap_name: "Kitchen sink" });
    assert.strictEqual(schedule.guard(), "Wait for the tap name to save.");

    var reqId = h.sent[1].payload.request_id;
    schedule.render({
      revision: 1,
      ui: {
        actionResult: {
          session: "session-a", request_id: reqId,
          outcome: { status: "refused", code: "target.locked", message: "Locked.", effect: "none", revision: 1 }
        },
        viewResults: {}, queryResults: {}
      }
    }, true);
    assert.strictEqual(notices.pop()[0], "Locked.");
    assert.ok(twigCell.querySelector("input"));

    input = twigCell.querySelector("input");
    input.listeners.keydown({ key: "Enter", preventDefault: function () {} });
    var okId = h.sent[2].payload.request_id;
    schedule.render({
      revision: 2,
      ui: {
        actionResult: {
          session: "session-a", request_id: okId,
          outcome: { status: "completed", code: "ok", effect: "committed", revision: 2,
            value: { edge_ids: ["ppe_11"] } }
        },
        viewResults: {}, queryResults: {}
      }
    }, true);
    assert.strictEqual(refreshes, 1);
    assert.strictEqual(notices.pop()[1], "success");
    assert.strictEqual(schedule.guard(), null);

    // Stale read disables pencil, refuses mid-edit submit without discarding draft, and refreshes cleanly.
    var isStale = false;
    read.stale = function () { return isStale; };
    schedule.render({ revision: 2, ui: { actionResult: null, viewResults: {}, queryResults: {} } }, true);
    twigCell.querySelector(".piping-tap-button").listeners.click({ stopPropagation: function () {} });
    input = twigCell.querySelector("input");
    input.value = "Utility sink";
    input.listeners.input({});
    isStale = true;
    schedule.render({ revision: 3, ui: { actionResult: null, viewResults: {}, queryResults: {} } }, true);
    input.listeners.keydown({ key: "Enter", preventDefault: function () {} });
    assert.strictEqual(h.sent.length, 3, "stale submit writes nothing");
    assert.match(notices.pop()[0], /Refresh the schedule/);
    assert.strictEqual(twigCell.querySelector("input").value, "Utility sink");

    // Refresh updates edge_paths and lets the preserved draft submit; interrupted pointerdown still allows blur.
    runs = [runs[0], Object.assign({}, runs[1], { edge_paths: [[500, 99]] })];
    read.value = function () {
      return { runs: runs, totals: { by_role: [], run_count: runs.length, line_count: 2,
        distribution_length_m: 4, recirculation_length_m: 0 },
      systems: [], unreadable: [], unreadable_total: 0 };
    };
    isStale = false;
    schedule.render({ revision: 3, ui: { actionResult: null, viewResults: {}, queryResults: {} } }, true);
    twigCell.querySelectorAll("button")[0].listeners.pointerdown({});
    twigCell.querySelectorAll("button")[0].listeners.mouseleave({});
    input = twigCell.querySelector("input");
    input.listeners.blur({});
    assert.strictEqual(h.sent.length, 4);
    assert.deepStrictEqual(plain(h.sent[3].payload.params), { edge_paths: [[500, 99]], tap_name: "Utility sink" });
    schedule.dispose();
  });

test("line_groups/schedule keeps plain view object compatibility for Ducting", function () {
  var h = harness(["features/ducting/schedule", "features/ducting/shared"]);
  var root = h.context.document.createElement("div");
  h.context.document.body.appendChild(root);
  var runs = [{
    identifier: "duct_1", display_name: "DG-1 Outdoor air 1", direction: "outdoor_air",
    ventilator_id: "vnt_1", ventilator_name: "ERV-1",
    group: { group_id: "dcg_1", group_path: [600], name: "DG-1" },
    duct_type_id: "dct_1", duct_type_name: "DT-1",
    length_m: 4, line_count: 1, quantity: 1, closed: false, edge_paths: [[600, 1]],
    shared: false, findings: []
  }];
  var read = {
    busy: function () { return false; }, stale: function () { return false; },
    value: function () {
      return { runs: runs, totals: { by_direction: [], run_count: 1, line_count: 1, length_m: 4 },
        ventilators: [], unreadable: [], unreadable_total: 0 };
    }
  };
  var Schedule = h.modules["line_groups/schedule"].Schedule;
  var schedule = new Schedule(root, "session-a", h.send, h.modules["features/ducting/shared"].SPEC,
    h.modules["features/ducting/schedule"].VIEW, read, function () {}, function () {});
  schedule.render({ revision: 1, ui: { actionResult: null, viewResults: {}, queryResults: {} } }, true);
  assert.strictEqual(schedule.mount._table.rows["duct_1#0"].cells.display_name.textContent, "DG-1 Outdoor air 1");
  assert.strictEqual(schedule.guard(), null);
  schedule.dispose();
});
