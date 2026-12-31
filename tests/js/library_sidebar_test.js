"use strict";
var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var source = require("../support/panel_source");

function setup(options) {
  var opts = options || {};
  var doc = dom.buildDocument("<div></div>");
  var context = { document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800 };
  context.window = context;
  dom.attachEvents(context);
  var modules = source.start(context, ["library/sidebar"]);
  var Sidebar = modules["library/sidebar"];
  var records = opts.records || [
    { id: "mat_1", values: { name: "Mineral wool", category: "insulation", notes: "" } },
    { id: "mat_2", values: { name: "Wood stud", category: "framing", notes: "" } }
  ];
  var categories = opts.categories || [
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
  var adapter = Object.assign({
    title: "Material Library",
    localLabel: "Materials in this file",
    wireKind: "materials",
    name: function (row) { return row.values.name; },
    read: function () { return records; },
    categories: function () { return categories; },
    properties: [],
    decorate: function () {}
  }, opts.adapter || {});
  var sidebar = new Sidebar({
    session: "s",
    send: function () {},
    changed: function () {},
    localOnly: Boolean(opts.localOnly),
    adapter: adapter
  });
  return {
    doc: doc,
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

test("Sidebar.renderList skips Material splice rebuild on uses/use_count-only churn", function () {
  var initial = [
    { id: "mat_1",
      values: { name: "Mineral wool", category: "insulation", notes: "", color: "#cccccc",
        datasheet_links: [{ label: "Spec", url: "https://example.test/spec" }], source: { kind: "manual" } },
      uses: [], use_count: 0 },
    { id: "mat_2",
      values: { name: "Wood stud", category: "framing", notes: "", color: "#aa8866",
        datasheet_links: [], source: { kind: "manual" } },
      uses: [], use_count: 0 }
  ];
  var o = setup({
    records: initial,
    adapter: {
      sameRow: function (a, b, same) {
        return a.id === b.id && a.display_label === b.display_label &&
          same(a.library, b.library) && same(a.resolution, b.resolution) &&
          same(a.values, b.values);
      }
    }
  });
  var replaceCalls = 0;
  var origReplace = o.sidebar.list.replaceChildren.bind(o.sidebar.list);
  o.sidebar.list.replaceChildren = function () { replaceCalls += 1; return origReplace.apply(null, arguments); };

  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaceCalls, 1);

  var spliced = JSON.parse(JSON.stringify(initial));
  spliced[0].uses = [{ assembly_id: "asm_1", name: "Wall" }];
  spliced[0].use_count = 1;
  o.setRecords(spliced);
  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaceCalls, 1, "freshly parsed Material splice with only uses/use_count churn skips rebuild");
  assert.strictEqual(o.sidebar.entries.mat_1.row.use_count, 1, "cached entry.row refreshes on skip hit");

  var colorChanged = JSON.parse(JSON.stringify(spliced));
  colorChanged[0].values.color = "#ff0000";
  o.setRecords(colorChanged);
  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaceCalls, 2, "changing a visible scalar value rebuilds the list DOM");

  var linkChanged = JSON.parse(JSON.stringify(colorChanged));
  linkChanged[0].values.datasheet_links.push({ label: "SDS", url: "https://example.test/sds" });
  o.setRecords(linkChanged);
  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaceCalls, 3, "changing a nested Material field rebuilds the list DOM");
  o.sidebar.dispose();
});

test("Sidebar.renderList updates Programs-style use_count decoration with default row comparison", function () {
  var initial = [
    { id: "pgm_1", display_label: "Residential", use_count: 0,
      values: { category: "a-default", notes: "" } }
  ];
  var o = setup({
    localOnly: true,
    records: initial,
    categories: [{ id: "a-default", label: "Default" }],
    adapter: {
      title: "Program Library",
      localLabel: "Programs in this file",
      wireKind: null,
      name: function (row) { return row.display_label || row.id; },
      decorate: function (node, row) {
        var span = o.doc.createElement("span");
        span.className = "pgm-sidebar-count";
        span.textContent = String(row.use_count);
        span.setAttribute("title", "Used by " + row.use_count + " Zones");
        node.appendChild(span);
      }
    }
  });
  var replaceCalls = 0;
  var origReplace = o.sidebar.list.replaceChildren.bind(o.sidebar.list);
  o.sidebar.list.replaceChildren = function () { replaceCalls += 1; return origReplace.apply(null, arguments); };

  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaceCalls, 1);
  assert.strictEqual(o.sidebar.entries.pgm_1.decoration.children[0].textContent, "0");

  o.setRecords([
    { id: "pgm_1", display_label: "Residential", use_count: 2,
      values: { category: "a-default", notes: "" } }
  ]);
  o.sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaceCalls, 2, "default comparator rebuilds when use_count changes");
  assert.strictEqual(o.sidebar.entries.pgm_1.decoration.children[0].textContent, "2");
  assert.strictEqual(o.sidebar.entries.pgm_1.decoration.children[0].getAttribute("title"), "Used by 2 Zones");
  o.sidebar.dispose();
});

test("Catalog age updates the status without rebuilding rows, while a new generation repaints", function () {
  var o = setup(), sidebar = o.sidebar, store = sidebar.store;
  var catalog = { kind: "materials", state: "failed", generation: 1, age_seconds: 12,
    failure: { message: "Read failed." } };
  o.state.sections["ph_composer.library.provider_catalogs"].value = [
    { id: "p", label: "Products", kinds: ["materials"], catalogs: [catalog] }
  ];
  sidebar.refresh(o.state, {}, true);
  store.select("p");
  function answer() {
    var id = store.queries.pending;
    o.state.ui.queryResults[id] = { session: "s", request_id: id, outcome: { status: "completed",
      value: { generation: catalog.generation, state: "failed", total: 1, rows: [
        { library_id: "l", record_id: "r", snapshot: { name: "Wood", category: "framing" },
          resolution: { candidates: [] } }
      ] } } };
    sidebar.refresh(o.state, {}, true);
  }
  answer();
  var replaces = 0, replace = sidebar.list.replaceChildren;
  sidebar.list.replaceChildren = function () { replaces += 1; return replace.apply(this, arguments); };
  catalog.age_seconds += 1;
  sidebar.refresh(o.state, {}, true);
  assert.strictEqual(replaces, 0);
  assert.strictEqual(store.page.age_seconds, 13);
  catalog.generation += 1;
  sidebar.refresh(o.state, {}, true);
  answer();
  assert.ok(replaces > 0);
  assert.strictEqual(sidebar.visible[0].row.library.generation, 2);
  sidebar.dispose();
});

test("Sidebar countStatus stays exposed during a delayed catalog load and announces updates", function () {
  var o = setup();
  var sidebar = o.sidebar;
  var store = sidebar.store;
  assert.strictEqual(sidebar.countStatus.getAttribute("role"), "status");
  assert.strictEqual(sidebar.countStatus.getAttribute("aria-atomic"), "true");
  assert.strictEqual(sidebar.countStatus.hidden, false);

  o.state.sections["ph_composer.library.provider_catalogs"].value = [
    { id: "p", label: "Products", kinds: ["materials"],
      catalogs: [{ kind: "materials", state: "ready", generation: 1 }] }
  ];
  sidebar.refresh(o.state, {}, true);
  assert.strictEqual(sidebar.count.textContent, "2 shown · 2 in this file");
  assert.strictEqual(sidebar.countStatus.textContent, "2 shown · 2 in this file");

  // Selecting a provider whose first page is pending hides the visible count while keeping the live region exposed.
  store.select("p");
  sidebar.refresh(o.state, {}, true);
  assert.strictEqual(sidebar.count.hidden, true);
  assert.strictEqual(sidebar.countStatus.hidden, false);
  assert.strictEqual(sidebar.countStatus.textContent, "");

  var reqId = store.queries.pending;
  o.state.ui.queryResults[reqId] = { session: "s", request_id: reqId, outcome: { status: "completed",
    value: { generation: 1, state: "ready", total: 2, rows: [
      { library_id: "l", record_id: "r1", snapshot: { name: "Mineral wool", category: "insulation" },
        resolution: { candidates: [] } },
      { library_id: "l", record_id: "r2", snapshot: { name: "Wood stud", category: "framing" },
        resolution: { candidates: [] } }
    ] } } };
  sidebar.refresh(o.state, {}, true);
  assert.strictEqual(sidebar.count.hidden, false);
  assert.strictEqual(sidebar.countStatus.textContent, "2 shown · 2 in library");

  sidebar.search.value = "Mineral";
  sidebar.renderList();
  assert.strictEqual(sidebar.countStatus.textContent, "1 shown · 2 in library");
  sidebar.dispose();
});
