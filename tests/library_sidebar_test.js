"use strict";
var assert = require("assert");
var test = require("node:test");
var dom = require("./support/dom_stub");
var source = require("./support/panel_source");

function setup() {
  var doc = dom.buildDocument("<div></div>");
  var context = { document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800 };
  context.window = context;
  dom.attachEvents(context);
  var modules = source.start(context, ["library/sidebar"]);
  var Sidebar = modules["library/sidebar"];
  var records = [
    { id: "mat_1", values: { name: "Mineral wool", category: "insulation", notes: "" } },
    { id: "mat_2", values: { name: "Wood stud", category: "framing", notes: "" } }
  ];
  var categories = [
    { id: "insulation", label: "Insulation", tone: "warm" },
    { id: "framing", label: "Framing", tone: "wood" }
  ];
  var state = {
    session: "s",
    revision: 1,
    sections: {
      "ph_composer.library.provider_catalogs": { status: "completed", value: [] }
    },
    ui: { setupResults: {}, queryResults: {} }
  };
  var sidebar = new Sidebar({
    session: "s",
    send: function () {},
    changed: function () {},
    adapter: {
      title: "Material Library",
      localLabel: "Materials in this file",
      wireKind: "materials",
      name: function (row) { return row.values.name; },
      read: function () { return records; },
      categories: function () { return categories; },
      properties: [],
      decorate: function () {}
    }
  });
  return {
    sidebar: sidebar,
    state: state,
    setRecords: function (next) { records = next; }
  };
}

test("Sidebar.refresh calls renderList once per change and skips rebuilds when inputs match", function () {
  var o = setup();
  var calls = 0;
  var replaceCalls = 0;
  var origRender = o.sidebar.renderList.bind(o.sidebar);
  var origReplace = o.sidebar.list.replaceChildren.bind(o.sidebar.list);
  o.sidebar.renderList = function (force) { calls += 1; return origRender(force); };
  o.sidebar.list.replaceChildren = function () { replaceCalls += 1; return origReplace.apply(null, arguments); };

  o.sidebar.refresh(o.state, { selection: null }, true);
  assert.strictEqual(calls, 1, "refresh invokes renderList once, not twice through updateRows");
  assert.strictEqual(replaceCalls, 1, "first render builds the list DOM once");

  o.sidebar.refresh(o.state, { selection: { layerId: "lyr_1", segmentId: "seg_1" } }, true);
  assert.strictEqual(calls, 2);
  assert.strictEqual(replaceCalls, 1, "selection-only refresh skips list DOM rebuild");

  var nextRecords = [{ id: "mat_1", values: { name: "Mineral wool updated", category: "insulation", notes: "" } }];
  o.setRecords(nextRecords);
  o.sidebar.refresh(o.state, { selection: { layerId: "lyr_1", segmentId: "seg_1" } }, true);
  assert.strictEqual(replaceCalls, 2, "new records array reference rebuilds the list DOM");
  o.sidebar.dispose();
});

test("Sidebar.updateRows skips rebuilding source options when providers are unchanged", function () {
  var o = setup();
  var sourceReplaces = 0;
  var origReplace = o.sidebar.source.replaceChildren.bind(o.sidebar.source);
  o.sidebar.source.replaceChildren = function () { sourceReplaces += 1; return origReplace.apply(null, arguments); };

  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(sourceReplaces, 1);
  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(sourceReplaces, 1, "unchanged providers preserve source options");
  o.sidebar.dispose();
});

test("Sidebar.renderList skips DOM rebuild when only uses/use_count change on spliced records", function () {
  var o = setup();
  var replaceCalls = 0;
  var origReplace = o.sidebar.list.replaceChildren.bind(o.sidebar.list);
  o.sidebar.list.replaceChildren = function () { replaceCalls += 1; return origReplace.apply(null, arguments); };

  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaceCalls, 1);

  o.setRecords([
    { id: "mat_1", values: { name: "Mineral wool", category: "insulation", notes: "" },
      uses: [{ assembly_id: "asm_1", name: "Wall" }], use_count: 1 },
    { id: "mat_2", values: { name: "Wood stud", category: "framing", notes: "" },
      uses: [], use_count: 0 }
  ]);
  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaceCalls, 1, "uses/use_count-only churn skips list DOM rebuild");

  o.setRecords([
    { id: "mat_1", values: { name: "Mineral wool", category: "insulation", notes: "", color: "#ff0000" },
      uses: [{ assembly_id: "asm_1", name: "Wall" }], use_count: 1 },
    { id: "mat_2", values: { name: "Wood stud", category: "framing", notes: "" },
      uses: [], use_count: 0 }
  ]);
  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaceCalls, 2, "changing a visible material value rebuilds the list DOM");
  o.sidebar.dispose();
});
