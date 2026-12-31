"use strict";
var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

test("K3: Window placement restores anchorButton after async re-arm and moves to Place after Stop", function () {
  var doc = dom.buildDocument("<div></div>");
  var context = { document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800 };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["features/windows/placement"]);
  var Controls = modules["features/windows/placement"].Controls;
  var sent = [];
  var root = doc.createElement("div");
  var placeButton = doc.createElement("button");
  placeButton.type = "button";
  doc.body.appendChild(root);
  root.appendChild(placeButton);

  var owner = {
    root: root,
    session: "s1",
    page: {},
    active: "wnt_1",
    placeButton: placeButton,
    send: function (type, payload) { sent.push({ type: type, payload: payload }); },
    guard: function () { return null; },
    notice: { show: function () {} },
    rawRecord: function () {
      return { id: "wnt_1", values: { name: "Window 1", rows_m: [1.5], columns_m: [1.0] } };
    }
  };
  var controls = new Controls(owner);
  root.appendChild(controls.anchorRoot);
  root.appendChild(controls.root);

  function stateWith(tool, viewResults) {
    return {
      session: "s1",
      revision: 1,
      sections: { "ph_composer.windows.place_tool": { status: "completed", value: tool } },
      ui: { viewResults: viewResults || {} }
    };
  }
  controls.render(stateWith({ active: true, type_id: "wnt_1", anchor: "sill_center" }));
  controls.anchorButton.focus();
  controls.anchorBubble.open();
  controls.anchors.head_right.listeners.click({});

  // Request in flight: anchorButton disabled, Chromium blurs it to body.
  assert.strictEqual(controls.anchorButton.disabled, true);
  doc.activeElement = doc.body;
  var reqId = sent[sent.length - 1].payload.request_id;
  var done = {};
  done[reqId] = { session: "s1", request_id: reqId, outcome: { status: "completed", value: {} } };
  controls.render(stateWith({ active: true, type_id: "wnt_1", anchor: "head_right" }, done));
  assert.strictEqual(controls.anchorButton.disabled, false);
  assert.strictEqual(doc.activeElement === controls.anchorButton, true,
    "anchorButton regains focus after async re-arm");

  // Stop placing disables Stop, then hides the placement row and moves focus to Place.
  controls.stop.focus();
  controls.stop.listeners.click({});
  assert.strictEqual(controls.stop.disabled, true);
  doc.activeElement = doc.body;
  var stopId = sent[sent.length - 1].payload.request_id;
  var stopped = {};
  stopped[stopId] = { session: "s1", request_id: stopId, outcome: { status: "completed", value: {} } };
  controls.render(stateWith({ active: false, type_id: null, anchor: "head_right" }, stopped));
  assert.strictEqual(controls.root.hidden, true);
  assert.strictEqual(doc.activeElement === placeButton, true,
    "Stop placing moves focus to Place when the placement bar hides");
  controls.dispose();
});

test("K4: Assemblies + New Assembly regains focus after a refused create", function () {
  var doc = dom.buildDocument(
    "<main><div class=\"panel-panes\"><div data-pane=\"assemblies\">" +
    "<section data-section=\"assemblies\"></section></div></div></main>"
  );
  var context = { document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800 };
  context.window = context;
  dom.attachEvents(context);
  var sent = [];
  context.sketchup = {
    ph_composer_message: function (raw) { sent.push(JSON.parse(raw)); }
  };
  var modules = panelSource.start(context, ["panel", "features/assemblies/section"]);
  var panel = modules.panel;
  var root = doc.querySelector("[data-section='assemblies']");

  panel.receive({
    type: "panel.snapshot",
    payload: {
      session: "s1",
      revision: 1,
      sections: {
        "ph_composer.assemblies.assemblies": {
          status: "completed",
          revision: 1,
          value: { records: [], unreadable: [] }
        },
        "ph_composer.assemblies.materials": {
          status: "completed",
          revision: 1,
          value: { records: [], categories: [] }
        }
      },
      preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
    }
  });
  panel.showTab("assemblies");
  var view = root._view;
  view.create.focus();
  view.create.listeners.click({});
  assert.strictEqual(view.create.disabled, true);
  doc.activeElement = doc.body;

  var createReq = sent.filter(function (msg) { return msg.type === "action.invoke"; }).pop();
  assert.ok(createReq);
  panel.receive({
    type: "action.result",
    payload: {
      request_id: createReq.payload.request_id,
      session: "s1",
      outcome: { status: "refused", code: "validation.failed", message: "Refused." }
    }
  });
  assert.strictEqual(view.create.disabled, false);
  assert.strictEqual(doc.activeElement === view.create, true,
    "+ New Assembly regains focus after a refused create");

  // Empty-state "+ New Assembly" button also regains focus after a refusal.
  var emptyAction = root.querySelector(".phc-empty-action");
  assert.ok(emptyAction && !emptyAction.hidden);
  emptyAction.focus();
  emptyAction.listeners.click({});
  assert.strictEqual(emptyAction.disabled, true);
  doc.activeElement = doc.body;
  var emptyReq = sent.filter(function (msg) { return msg.type === "action.invoke"; }).pop();
  panel.receive({
    type: "action.result",
    payload: {
      request_id: emptyReq.payload.request_id,
      session: "s1",
      outcome: { status: "refused", code: "validation.failed", message: "Refused again." }
    }
  });
  assert.strictEqual(emptyAction.disabled, false);
  assert.strictEqual(doc.activeElement === emptyAction, true,
    "empty-state + New Assembly regains focus after a refused create");
});

test("K5: Zones / Geometry Show all moves focus to the first newly revealed unclassified Face", function () {
  var doc = dom.buildDocument("<div></div>");
  var panes = doc.createElement("div");
  panes.className = "panel-panes";
  var pane = doc.createElement("div");
  pane.setAttribute("data-pane", "overview");
  var section = doc.createElement("section");
  section.setAttribute("data-section", "ph_composer.overview");
  pane.appendChild(section);
  panes.appendChild(pane);
  doc.body.appendChild(panes);
  var context = { document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800,
    getComputedStyle: dom.getComputedStyle };
  context.window = context;
  dom.attachEvents(context);
  context.sketchup = { ph_composer_message: function () {} };
  var modules = panelSource.start(context, ["panel", "features/zones/overview", "features/zones/faces_view"]);
  var panel = modules.panel;
  var faces = [];
  for (var i = 0; i < 55; i += 1) {
    faces.push({
      state: "unclassified",
      area_m2: 2.0,
      reference: { zone_id: "zon_1", zone_path: [10], entity_id: 500 + i, entity_path: [500 + i] },
      values: { face_type: null, boundary_condition: null, assembly_id: null }
    });
  }
  panel.receive({
    type: "panel.snapshot",
    payload: {
      session: "s1",
      revision: 1,
      sections: {
        "ph_composer.zones.overview": {
          status: "completed",
          value: {
            zones: [{
              state: "valid",
              face_area_m2: 110,
              unclassified_face_area_m2: 110,
              reference: { zone_id: "zon_1", zone_path: [10] },
              values: { name: "Zone 1", building_segment: null, level: null, ground_depth_mm: null }
            }],
            building_segments: [],
            findings: []
          }
        },
        "ph_composer.zones.faces.faces": { status: "completed", value: { faces: faces } },
        "ph_composer.zones.faces.palette": { status: "completed", value: {
          face_types: ["Wall"], boundary_conditions: ["Outdoors"], gesture_face_limit: 250, palette: {}
        } },
        "ph_composer.zones.faces.assemblies": { status: "completed", value: { records: [] } },
        "ph_composer.zones.options": { status: "completed", value: { building_segments: [], levels: [] } }
      },
      preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
    }
  });
  var root = doc.querySelector("[data-section='ph_composer.overview']");
  // Expand the unclassified summary row (55 > 10 starts collapsed).
  var summaryRow = root.querySelectorAll("tr").filter(function (tr) {
    return (tr.getAttribute("data-row-key") || "").indexOf("Unclassified") >= 0;
  })[0];
  assert.ok(summaryRow);
  summaryRow.querySelector(".row-chevron").listeners.click({});

  var moreRow = root.querySelectorAll("tr").filter(function (tr) {
    return (tr.getAttribute("data-row-key") || "").indexOf("More") >= 0;
  })[0];
  assert.ok(moreRow);
  var showAllBtn = moreRow.querySelector(".row-target");
  showAllBtn.focus();
  showAllBtn.listeners.click({});

  // The 51st face (index 50, entity_id 550) should now hold focus.
  var expectedKey = JSON.stringify(["Face", [10], [550]]);
  var targetRow = root.querySelectorAll("tr").filter(function (tr) {
    return tr.getAttribute("data-row-key") === expectedKey;
  })[0];
  assert.ok(targetRow, "51st unclassified Face row is now painted");
  assert.strictEqual(doc.activeElement === targetRow.querySelector(".row-target"), true,
    "focus moves to the first newly revealed unclassified Face");
});
