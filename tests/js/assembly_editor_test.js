"use strict";
var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var source = require("../support/panel_source");

function fixtureState() {
  var materials = {
    records: [
      { id: "mat_a", values: { name: "Mineral wool", category: "insulation", conductivity_w_mk: 0.036,
        density_kg_m3: 40, specific_heat_j_kgk: 1000, emissivity: 0.9, color: "#e0c097", notes: "" } },
      { id: "mat_b", values: { name: "Wood stud", category: "framing", conductivity_w_mk: 0.13,
        density_kg_m3: 500, specific_heat_j_kgk: 1600, emissivity: 0.9, color: "#b08968", notes: "" } }
    ],
    categories: [
      { id: "insulation", label: "Insulation", tone: "warm" },
      { id: "framing", label: "Framing", tone: "wood" }
    ]
  };
  var record = {
    id: "asm_1",
    values: {
      name: "Wall", type: "Wall", exterior_condition: "Outdoors", ventilated_cladding: false,
      orientation: "first_layer_outside", air_barrier: null, notes: "", color: "#cccccc",
      layers: [
        { id: "lyr_1", thickness_mm: 140, segments: [
          { id: "seg_1", width_mm: 550, material_id: "mat_a", is_continuous_insulation: false,
            steel_stud_spacing_mm: null },
          { id: "seg_2", width_mm: 50, material_id: "mat_b", is_continuous_insulation: false,
            steel_stud_spacing_mm: null }
        ] }
      ]
    },
    display: { color: "#cccccc", layer_count: 1, total_thickness_mm: 140,
      thermal: { complete: true, flags: [], warnings: [], message_parts: [], u_effective_w_m2k: 0.25,
        u_construction_w_m2k: 0.26, r_construction_m2k_w: 3.8, rsi_m2k_w: 0.13, rse_m2k_w: 0.04,
        direction: "horizontal" } },
    findings: []
  };
  return {
    session: "session-a",
    revision: 1,
    sections: {
      "ph_composer.assemblies.assemblies": { status: "completed", revision: 1,
        value: { records: [record], unreadable: [] } },
      "ph_composer.assemblies.materials": { status: "completed", revision: 1, value: materials },
      "ph_composer.library.provider_catalogs": { status: "completed", revision: 1, value: [] }
    },
    ui: { actionResult: null, viewResults: {}, setupResults: {}, queryResults: {},
      fileExportResults: {}, exportResult: null, notice: null }
  };
}

function setup() {
  var doc = dom.buildDocument("<div></div>");
  var context = { document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800 };
  context.window = context;
  dom.attachEvents(context);
  var modules = source.start(context, ["features/assemblies/editor", "features/assemblies/canvas"]);
  var Editor = modules["features/assemblies/editor"].Editor;
  var sent = [];
  var state = fixtureState();
  var editor = new Editor("session-a", function (type, payload) {
    sent.push({ type: type, payload: payload });
  }, function () {}, function () {}, function () {});
  doc.body.appendChild(editor.root);
  editor.refresh(state, "asm_1");
  return { doc: doc, editor: editor, canvas: modules["features/assemblies/canvas"], state: state, sent: sent };
}

test("Editor.select updates only hit-target selection, SVG class, toolbar selection tools, and width row", function () {
  var o = setup();
  var editor = o.editor;
  var headerNode = editor.main.querySelector(".assembly-header");
  var toolbarNode = editor.main.querySelector(".assembly-toolbar");
  var stageNode = editor.main.querySelector(".assembly-stage");
  var hit1 = editor._stage.hitTargets["lyr_1:seg_1"];
  var hit2 = editor._stage.hitTargets["lyr_1:seg_2"];
  var svgSeg1 = editor.svg._phcKeyed["segment:lyr_1:seg_1"];
  var svgSeg2 = editor.svg._phcKeyed["segment:lyr_1:seg_2"];

  assert.strictEqual(editor.select({ layerId: "lyr_1", segmentId: "seg_1" }), true);
  assert.strictEqual(editor.main.querySelector(".assembly-header"), headerNode);
  assert.strictEqual(editor.main.querySelector(".assembly-toolbar"), toolbarNode);
  assert.strictEqual(editor.main.querySelector(".assembly-stage"), stageNode);
  assert.strictEqual(editor._stage.hitTargets["lyr_1:seg_1"], hit1);
  assert.strictEqual(hit1.getAttribute("aria-pressed"), "true");
  assert.strictEqual(hit2.getAttribute("aria-pressed"), "false");
  assert.ok(svgSeg1.classList.contains("is-selected"));
  assert.ok(!svgSeg2.classList.contains("is-selected"));
  assert.ok(editor.dimensions["width:lyr_1:seg_1"]);
  assert.ok(editor.dimensions["spacing:lyr_1:seg_1"]);

  assert.strictEqual(editor.select({ layerId: "lyr_1", segmentId: "seg_2" }), true);
  assert.strictEqual(editor.main.querySelector(".assembly-header"), headerNode);
  assert.strictEqual(editor.main.querySelector(".assembly-stage"), stageNode);
  assert.strictEqual(hit1.getAttribute("aria-pressed"), "false");
  assert.strictEqual(hit2.getAttribute("aria-pressed"), "true");
  assert.ok(!svgSeg1.classList.contains("is-selected"));
  assert.ok(svgSeg2.classList.contains("is-selected"));
  assert.strictEqual(editor.dimensions["width:lyr_1:seg_1"], undefined, "previous width dimension disposed");
  assert.strictEqual(editor.dimensions["spacing:lyr_1:seg_1"], undefined, "previous spacing dimension disposed");
  assert.ok(editor.dimensions["width:lyr_1:seg_2"]);
  assert.ok(editor.dimensions["spacing:lyr_1:seg_2"]);
  editor.dispose();
});

test("Editor.refresh fast-path skips DOM rebuild on action.result and restores disabled states", function () {
  var o = setup();
  var editor = o.editor;
  editor.select({ layerId: "lyr_1", segmentId: "seg_1" });
  var headerNode = editor.main.querySelector(".assembly-header");
  var stageNode = editor.main.querySelector(".assembly-stage");
  var deleteBtn = editor._selectionTools.querySelector("[data-builder-action='segments.remove']");
  var disabledBtn = editor.main.querySelector("[data-layer-tools-trigger='lyr_1']");
  deleteBtn.disabled = true;
  deleteBtn._baseDisabled = true;

  assert.strictEqual(editor.action("layers.update", { layer_id: "lyr_1", thickness_mm: 140 }, null,
    "thickness:lyr_1"), true);
  var reqId = editor.requests.pending;
  assert.ok(reqId);
  assert.strictEqual(disabledBtn.disabled, true);
  editor.dimensions["thickness:lyr_1"].submitted = 140;
  editor.dimensions["thickness:lyr_1"].field.editing = true;

  var resultState = Object.assign({}, o.state, {
    ui: Object.assign({}, o.state.ui, {
      actionResult: { request_id: reqId, session: "session-a", outcome: { status: "completed", revision: 1 } }
    })
  });
  assert.strictEqual(editor.refresh(resultState, "asm_1"), true);
  assert.strictEqual(editor.main.querySelector(".assembly-header"), headerNode, "header preserved on fast-path");
  assert.strictEqual(editor.main.querySelector(".assembly-stage"), stageNode, "stage preserved on fast-path");
  assert.strictEqual(disabledBtn.disabled, false, "non-local button re-enabled when request settles");
  assert.strictEqual(deleteBtn.disabled, true, "intrinsically disabled button stays disabled");
  assert.strictEqual(editor.dimensions["thickness:lyr_1"].field.editing, false, "accepted dimension settled");
  editor.dispose();
});

test("canvas.render swaps a segment tag at the cursor position without detaching insertBefore reference", function () {
  var doc = dom.buildDocument("<div></div>");
  function defineNextSibling(node) {
    if (!node || Object.getOwnPropertyDescriptor(node, "nextSibling")) return node;
    Object.defineProperty(node, "nextSibling", {
      configurable: true,
      get: function () {
        if (!node.parentNode) return null;
        var i = node.parentNode.children.indexOf(node);
        return i >= 0 && i + 1 < node.parentNode.children.length ? node.parentNode.children[i + 1] : null;
      }
    });
    return node;
  }
  var origCreateNS = doc.createElementNS.bind(doc);
  doc.createElementNS = function (ns, tag) {
    var node = defineNextSibling(origCreateNS(ns, tag));
    var origInsertBefore = node.insertBefore.bind(node);
    node.insertBefore = function (child, before) {
      defineNextSibling(child);
      if (before !== null && before !== undefined && node.children.indexOf(before) < 0) {
        var err = new Error("The node before which the new node is to be inserted is not a child of this node.");
        err.name = "NotFoundError";
        throw err;
      }
      return origInsertBefore(child, before);
    };
    return node;
  };
  var context = { document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800 };
  context.window = context;
  dom.attachEvents(context);
  var modules = source.start(context, ["features/assemblies/canvas"]);
  var canvas = modules["features/assemblies/canvas"];
  var svg = doc.createElementNS("http://www.w3.org/2000/svg", "svg");
  var assembly = {
    layers: [
      { id: "lyr_1", thickness_mm: 12, segments: [
        { id: "seg_1", width_mm: 600, material_id: "mat_a", is_continuous_insulation: false,
          steel_stud_spacing_mm: null }
      ] },
      { id: "lyr_2", thickness_mm: 100, segments: [
        { id: "seg_2", width_mm: 600, material_id: "mat_b", is_continuous_insulation: false,
          steel_stud_spacing_mm: null }
      ] }
    ]
  };
  var solidMaterials = {
    mat_a: { name: "Board", category: "sheathing", color: "#cccccc" },
    mat_b: { name: "Wool", category: "insulation", color: "#e0c097" }
  };
  var membraneMaterials = {
    mat_a: { name: "Membrane", category: "membrane", color: "#222222" },
    mat_b: { name: "Wool", category: "insulation", color: "#e0c097" }
  };
  canvas.render(svg, canvas.geometry(assembly, solidMaterials), solidMaterials, { zoom: 1 });
  var oldRect = svg._phcKeyed["segment:lyr_1:seg_1"];
  var secondRect = svg._phcKeyed["segment:lyr_2:seg_2"];
  assert.strictEqual(oldRect.tagName.toLowerCase(), "rect");
  assert.strictEqual(svg.children[0].nextSibling, oldRect, "cursor starts at first segment after defs");
  canvas.render(svg, canvas.geometry(assembly, membraneMaterials), membraneMaterials, { zoom: 1 });
  var newLine = svg._phcKeyed["segment:lyr_1:seg_1"];
  assert.strictEqual(newLine.tagName.toLowerCase(), "line");
  assert.strictEqual(oldRect.parentNode, null, "replaced rect is detached");
  assert.deepStrictEqual(svg.children.map(function (child) {
    return child.getAttribute("data-phc-canvas-key") || "defs";
  }), ["defs", "segment:lyr_1:seg_1", "segment:lyr_2:seg_2"], "sibling order preserved after cursor swap");
  assert.strictEqual(svg.children[2], secondRect, "trailing segment node reused in place");
});

test("a reused thickness editor follows the Layer position through a move, Undo and Redo", function () {
  var o = setup();
  var editor = o.editor;
  var state = fixtureState();
  var layers = state.sections["ph_composer.assemblies.assemblies"].value.records[0].values.layers;
  layers.push({ id: "lyr_2", thickness_mm: 50, segments: [
    { id: "seg_3", width_mm: 600, material_id: null, is_continuous_insulation: false, steel_stud_spacing_mm: null }
  ] });
  editor.refresh(state, "asm_1");
  var entry = editor.dimensions["thickness:lyr_2"];
  var input = entry.field.input;
  assert.strictEqual(input.getAttribute("aria-label"), "Layer 2 thickness");
  entry.inlineControl.trigger.listeners.click({});
  input.value = "0";
  input.listeners.input({});
  assert.strictEqual(editor.commitDimension("thickness:lyr_2"), false);
  var bubble = entry.errorBubble;
  [1, 2, 1].forEach(function (position) {
    state = JSON.parse(JSON.stringify(state));
    state.revision += 1;
    state.sections["ph_composer.assemblies.assemblies"].value.records[0].values.layers.reverse();
    editor.refresh(state, "asm_1");
    var label = "Layer " + position + " thickness";
    assert.strictEqual(editor.dimensions["thickness:lyr_2"].field.input, input);
    assert.strictEqual(input.getAttribute("aria-label"), label);
    assert.strictEqual(input.value, "0");
    assert.ok(entry.field.parse().message.includes(label));
    assert.strictEqual(bubble.panel.getAttribute("aria-label"), label);
    assert.strictEqual(bubble.heading.querySelector("strong").textContent, label);
    assert.strictEqual(bubble.closeButton.getAttribute("aria-label"), "Close " + label);
    if (position === 2) {
      // Undo restores the original order, but the draft still predates the move.
      input.value = "55";
      input.listeners.input({});
      assert.ok(entry.field.parse().ok);
      assert.strictEqual(editor.commitDimension("thickness:lyr_2"), false);
      assert.strictEqual(input.value, "55");
      assert.ok(entry.inlineOpen);
      input.value = "0";
      input.listeners.input({});
    }
  });
  assert.strictEqual(o.sent.length, 0);
  editor.dispose();
});

test("dimension onCancel with unavailableReason bypasses the refresh fast-path", function () {
  var o = setup();
  var editor = o.editor;
  var stageNode = editor.main.querySelector(".assembly-stage");
  var entry = editor.dimensions["thickness:lyr_1"];
  assert.ok(entry);
  entry.spec = Object.assign({}, entry.spec, { unavailableReason: "Membranes cannot edit thickness." });
  entry.returnFocus = false;
  entry.field.onCancel();
  assert.notStrictEqual(editor.main.querySelector(".assembly-stage"), stageNode,
    "onCancel with unavailableReason rebuilds stage even when record and materials match");
  editor.dispose();
});

test("refused segment update bypasses fast-path and restores Continuous insulation checkbox", function () {
  var o = setup();
  var editor = o.editor;
  editor.select({ layerId: "lyr_1", segmentId: "seg_1" });
  var checkbox = editor._selectionTools.querySelector("[aria-label='Continuous insulation']");
  assert.ok(checkbox);
  assert.strictEqual(checkbox.checked, false);
  checkbox.checked = true;
  assert.strictEqual(editor.action("segments.update", {
    layer_id: "lyr_1", segment_id: "seg_1", values: { is_continuous_insulation: true }
  }), true);
  var reqId = editor.requests.pending;
  assert.ok(reqId);
  var refusedState = Object.assign({}, o.state, {
    ui: Object.assign({}, o.state.ui, {
      actionResult: { request_id: reqId, session: "session-a",
        outcome: { status: "refused", revision: 1, code: "validation.failed", message: "Refused." } }
    })
  });
  assert.strictEqual(editor.refresh(refusedState, "asm_1"), true);
  assert.strictEqual(editor.busy(), false);
  var restored = editor._selectionTools.querySelector("[aria-label='Continuous insulation']");
  assert.ok(restored);
  assert.strictEqual(restored.checked, false, "checkbox restored to stored Model value after refusal");
  editor.dispose();
});

test("Assembly Builder keeps focus on Zoom in and returns focus to More drawing actions after Flip orientation",
  function () {
    var o = setup();
    var editor = o.editor;
    var doc = o.doc;
    var zoomIn = editor.main.querySelector("[aria-label='Zoom in']");
    assert.ok(zoomIn);
    zoomIn.focus();
    zoomIn.listeners.click({});
    var zoomInAfter = editor.main.querySelector("[aria-label='Zoom in']");
    assert.strictEqual(doc.activeElement === zoomInAfter, true, "Zoom in keeps focus across rebuild");

    var more = editor.main.querySelector("[aria-label='More drawing actions']");
    assert.ok(more);
    more.focus();
    more.listeners.click({});
    var flip = editor.main.querySelector("[data-builder-action='layers.flip_orientation']");
    assert.ok(flip);
    flip.listeners.click({});
    var reqId = editor.requests.pending;
    assert.ok(reqId);
    // Simulate Chromium blurring the disabled trigger while the action is in flight.
    doc.activeElement = doc.body;

    var nextState = JSON.parse(JSON.stringify(o.state));
    nextState.revision = 2;
    nextState.sections["ph_composer.assemblies.assemblies"].value.records[0].values.orientation = "last_layer_outside";
    nextState.ui.actionResult = { request_id: reqId, session: "session-a",
      outcome: { status: "completed", revision: 2 } };
    editor.refresh(nextState, "asm_1");
    var moreAfter = editor.main.querySelector("[aria-label='More drawing actions']");
    assert.strictEqual(doc.activeElement === moreAfter, true,
      "More drawing actions regains focus after Assembly rebuild");
    editor.dispose();
  });

test("Assembly Builder moves focus to a remaining hit target after deleting a Layer-Segment", function () {
  var o = setup();
  var editor = o.editor;
  var doc = o.doc;
  // Unassign seg_2 so deleting it applies immediately without confirmation.
  var segs = o.state.sections["ph_composer.assemblies.assemblies"].value.records[0].values.layers[0].segments;
  segs[1].material_id = null;
  editor.refresh(o.state, "asm_1");
  editor.select({ layerId: "lyr_1", segmentId: "seg_2" });
  var remove = editor._selectionTools.querySelector("[data-builder-action='segments.remove']");
  assert.ok(remove);
  remove.focus();
  remove.listeners.click({});
  var reqId = editor.requests.pending;
  assert.ok(reqId);
  doc.activeElement = doc.body;

  var nextState = JSON.parse(JSON.stringify(o.state));
  nextState.revision = 2;
  nextState.sections["ph_composer.assemblies.assemblies"].value.records[0].values.layers[0].segments.pop();
  nextState.ui.actionResult = { request_id: reqId, session: "session-a",
    outcome: { status: "completed", revision: 2 } };
  editor.refresh(nextState, "asm_1");
  assert.strictEqual(doc.activeElement === editor._stage.hitTargets["lyr_1:seg_1"], true,
    "deleting the selected Layer-Segment moves focus to a remaining hit target");
  editor.dispose();
});

test("Assembly Builder deletion fallback chooses the nearest surviving Layer and scrolls it into view", function () {
  var o = setup();
  var editor = o.editor;
  var doc = o.doc;
  var multi = JSON.parse(JSON.stringify(o.state));
  var layers = multi.sections["ph_composer.assemblies.assemblies"].value.records[0].values.layers;
  layers.push(
    { id: "lyr_2", thickness_mm: 50, segments: [{ id: "seg_3", width_mm: 600, material_id: null,
      is_continuous_insulation: false, steel_stud_spacing_mm: null }] },
    { id: "lyr_3", thickness_mm: 25, segments: [{ id: "seg_4", width_mm: 600, material_id: null,
      is_continuous_insulation: false, steel_stud_spacing_mm: null }] }
  );
  editor.refresh(multi, "asm_1");
  var gear3 = editor.main.querySelector("[data-layer-tools-trigger='lyr_3']");
  assert.ok(gear3);
  gear3.focus();
  assert.strictEqual(editor.remove("layers.remove", { layer_id: "lyr_3" }, "Delete Layer", null), true);
  var reqId = editor.requests.pending;
  doc.activeElement = doc.body;

  var scrolled = [];
  var after = JSON.parse(JSON.stringify(multi));
  after.revision = 2;
  after.sections["ph_composer.assemblies.assemblies"].value.records[0].values.layers.pop();
  after.ui.actionResult = { request_id: reqId, session: "session-a",
    outcome: { status: "completed", revision: 2 } };
  var origStage = editor.stage.bind(editor);
  editor.stage = function () {
    var result = origStage.apply(editor, arguments);
    var hit = editor._stage.hitTargets["lyr_2:seg_3"];
    hit.scrollIntoView = function (opts) { scrolled.push(opts); };
    return result;
  };
  editor.refresh(after, "asm_1");
  assert.strictEqual(doc.activeElement === editor._stage.hitTargets["lyr_2:seg_3"], true,
    "deleting the last Layer focuses the nearest surviving Layer");
  assert.strictEqual(scrolled.length, 1);
  assert.strictEqual(scrolled[0].block, "nearest");
  assert.strictEqual(scrolled[0].inline, "nearest");
  editor.dispose();
});
