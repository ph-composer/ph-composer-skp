"use strict";

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function plain(value) { return JSON.parse(JSON.stringify(value)); }

function textOf(node) {
  return (node.textContent || "") + Array.prototype.map.call(node.children || [], textOf).join("");
}

function makePage(modules) {
  var sent = [];
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")),
    Intl: Intl,
    innerWidth: 1280,
    innerHeight: 800,
    setTimeout: function () { return 0; },
    clearTimeout: function () {},
    sketchup: { ph_composer_message: function (message) { sent.push(JSON.parse(message)); } }
  };
  context.window = context;
  dom.attachEvents(context);
  var loaded = panelSource.start(context, modules);
  return { context: context, panel: loaded.panel, modules: loaded, sent: sent };
}

function baseSnapshot(summary, extra) {
  return Object.assign({
    product: "PH-Composer",
    version: "0.1.0-dev",
    build: { build: "development", commit: null },
    session: "s1",
    revision: 1,
    file_name: "Example house.skp",
    edit_path: [],
    preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } },
    sections: {
      "ph_composer.excluded_tags.summary": {
        status: "completed",
        value: summary
      }
    }
  }, extra || {});
}

test("words.pure formats counts, Setup summaries, folder subtext, tree cover and commit labels", function () {
  var ctx = {};
  ctx.window = ctx;
  var words = panelSource.start(ctx, ["features/excluded_tags/words.pure"])["features/excluded_tags/words.pure"];

  assert.strictEqual(words.number(612480), "612,480");
  assert.strictEqual(words.names(["PLANS"]), "PLANS");
  assert.strictEqual(words.names(["PLANS", "SECTIONS"]), "PLANS and SECTIONS");
  assert.strictEqual(words.names(["PLANS", "SECTIONS", "DETAILS"]), "PLANS, SECTIONS and DETAILS");
  assert.strictEqual(words.countWords([{ kind: "folder" }, { kind: "tag" }, { kind: "tag" }]), "1 folder and 2 tags");

  assert.match(words.setupSummary({ entries: [], totals: { excluded_groups: 0, kept_groups: 0 } }),
    /^No tags excluded\./);
  assert.strictEqual(words.setupSummary({
    entries: [{ kind: "tag", persistent_id: 9, name: "OLD", missing: true }],
    totals: { excluded_groups: 0, kept_groups: 0 }
  }), "Nothing is excluded now.");
  assert.strictEqual(words.setupSummary({
    entries: [{ kind: "folder", persistent_id: 1, name: "00_CAD", missing: false }],
    totals: { excluded_groups: 22, kept_groups: 2 }
  }), "1 folder excluded. 22 Groups are not read, 2 still are.");

  assert.strictEqual(words.entrySubtext({
    kind: "folder", name: "00_CAD", missing: false, covered_tags: ["PLANS", "SECTIONS"]
  }).text, "Tag folder. Covers PLANS and SECTIONS, and any tag added later.");
  assert.strictEqual(words.entrySubtext({
    kind: "folder", name: "EMPTY", missing: false, covered_tags: []
  }).text, "Tag folder. Covers any tag added to it.");
  assert.strictEqual(words.entrySubtext({
    kind: "tag", name: "SECTIONS", missing: false, folder_name: "00_CAD"
  }).text, "Tag in 00_CAD");
  assert.strictEqual(words.entrySubtext({
    kind: "tag", name: "OLD_CAD", missing: true
  }).missing, true);

  var tree = [
    {
      kind: "folder", persistent_id: 10, name: "00_CAD", group_count: 12,
      folders: [{
        kind: "folder", persistent_id: 11, name: "ARCHIVE", group_count: 2, folders: [],
        tags: [{ kind: "tag", persistent_id: 21, name: "OLD_SITE", group_count: 2 }]
      }],
      tags: [{ kind: "tag", persistent_id: 20, name: "PLANS", group_count: 10 }]
    },
    { kind: "tag", persistent_id: 30, name: "01_MODEL", group_count: 4 }
  ];
  var index = words.indexTree(tree);
  var ticks = words.toggleTick(index, ["tag:20", "tag:21"], "folder:10", true);
  assert.deepStrictEqual(plain(ticks), ["folder:10"], "ticking a folder subsumes already-ticked descendants");
  assert.strictEqual(words.coveringFolder(index, "tag:21", ticks).name, "00_CAD");
  assert.strictEqual(words.coveringFolder(index, "tag:30", ticks), null);

  var filtered = words.filterTree(tree, "old_site");
  assert.strictEqual(filtered.length, 1);
  assert.strictEqual(filtered[0].name, "00_CAD");
  assert.strictEqual(filtered[0].folders[0].tags[0].name, "OLD_SITE");

  assert.deepStrictEqual(plain(words.pickerCommit([], false)),
    { label: "Exclude tags", hint: "Nothing changed yet.", ready: false });
  assert.deepStrictEqual(plain(words.pickerCommit([], true)),
    { label: "Exclude nothing", hint: "", ready: true });
  assert.deepStrictEqual(plain(words.pickerCommit([{ kind: "folder" }], true)),
    { label: "Exclude 1 folder", hint: "", ready: true });
});

test("panel.tabFor uses aria-label for icon-only Setup tab and Setup mounts Model band above computer band",
  function () {
    var p = makePage(["sections/setup", "features/excluded_tags/section"]);
    assert.deepStrictEqual(plain(p.panel.tabFor("ph_composer.excluded_tags.preflight")),
      { tab: "setup", label: "Setup" });

    p.panel.receive({
      type: "panel.snapshot",
      payload: baseSnapshot({
        entries: [
          { kind: "folder", persistent_id: 1001, stored_name: "00_CAD", name: "00_CAD",
            missing: false, folder_name: null, covered_tags: ["PLANS", "SECTIONS"] },
          { kind: "tag", persistent_id: 9999, stored_name: "OLD_CAD", name: "OLD_CAD",
            missing: true, folder_name: null, covered_tags: [] }
        ],
        totals: { excluded_groups: 22, kept_groups: 1 },
        kept: [{
          container_path: [10], holder_path: [10, 20], kind: "zone", label: "Zone Living",
          group_name: "First floor plan", tag_id: 2001, tag_name: "PLANS",
          message: "Zone Living is inside the Group First floor plan, on PLANS.",
          object_id: "zon_Aa11Bb22Cc33",
          locate: { name: "ph_composer.excluded_tags.locate", params: { path: [10, 20] } }
        }],
        suggestion_dismissed: false
      })
    });
    p.panel.showTab("setup");
    var setup = p.context.document.querySelector("[data-section='setup']");
    var text = textOf(setup);
    assert.ok(text.indexOf("This Model") >= 0 && text.indexOf("Saved in Example house.skp") >= 0);
    assert.ok(text.indexOf("This computer") > text.indexOf("This Model"));
    assert.ok(text.indexOf("1 folder excluded. 22 Groups are not read, 1 still is.") >= 0);
    assert.ok(text.indexOf("OLD_CAD") >= 0 && text.indexOf("Deleted in SketchUp.") >= 0);
    assert.ok(text.indexOf("Zone Living is inside the Group First floor plan, on PLANS.") >= 0);

    var rows = setup.querySelectorAll(".phc-excluded-tags-row");
    assert.strictEqual(rows.length, 2);
    rows[1].querySelector("button").listeners.click({});
    var setMsg = p.sent.filter(function (msg) {
      return msg.type === "action.invoke" && msg.payload.name === "ph_composer.excluded_tags.set";
    })[0];
    assert.ok(setMsg, "Remove sends ph_composer.excluded_tags.set");
    assert.deepStrictEqual(setMsg.payload.params.entries, [{ kind: "folder", persistent_id: 1001 }]);
    assert.deepStrictEqual(setMsg.payload.params.expected_entries, [
      { kind: "folder", persistent_id: 1001 },
      { kind: "tag", persistent_id: 9999 }
    ]);
  });

test("picker preserves missing entries on commit and locks descendants when a folder is ticked", function () {
  var p = makePage(["sections/setup", "features/excluded_tags/section"]);
  p.panel.receive({
    type: "panel.snapshot",
    payload: baseSnapshot({
      entries: [
        { kind: "tag", persistent_id: 9999, stored_name: "OLD_CAD", name: "OLD_CAD",
          missing: true, folder_name: null, covered_tags: [] }
      ],
      totals: { excluded_groups: 0, kept_groups: 0 },
      kept: [],
      suggestion_dismissed: false
    })
  });
  p.panel.showTab("setup");
  var setup = p.context.document.querySelector("[data-section='setup']");
  setup.querySelector(".phc-setup-entry").querySelector("button").listeners.click({});

  var tagsReq = p.sent.filter(function (msg) {
    return msg.type === "query.invoke" && msg.payload.name === "ph_composer.excluded_tags.tags";
  })[0];
  assert.ok(tagsReq, "opening picker queries ph_composer.excluded_tags.tags");

  p.panel.receive({
    type: "query.result",
    payload: {
      request_id: tagsReq.payload.request_id,
      session: "s1",
      outcome: {
        status: "completed",
        value: {
          tree: [{
            kind: "folder", persistent_id: 1001, name: "00_CAD", group_count: 14, folders: [],
            tags: [{ kind: "tag", persistent_id: 2001, name: "PLANS", group_count: 14 }]
          }]
        }
      }
    }
  });

  var dialog = p.context.document.querySelector(".phc-excluded-tags-picker");
  var inputs = dialog.querySelectorAll("input");
  var folderBox = inputs.filter(function (el) { return el.getAttribute("data-node-key") === "folder:1001"; })[0];
  folderBox.checked = true;
  folderBox.listeners.change({});
  var updatedInputs = dialog.querySelectorAll("input");
  var tagBox = updatedInputs.filter(function (el) { return el.getAttribute("data-node-key") === "tag:2001"; })[0];
  assert.strictEqual(tagBox.checked, true);
  assert.strictEqual(tagBox.disabled, true);

  var commitBtn = dialog.querySelector(".phc-action-apply");
  assert.strictEqual(commitBtn.textContent, "Exclude 1 folder");
  commitBtn.listeners.click({});

  var setMsg = p.sent.filter(function (msg) {
    return msg.type === "action.invoke" && msg.payload.name === "ph_composer.excluded_tags.set";
  })[0];
  assert.ok(setMsg, "picker commit invokes ph_composer.excluded_tags.set");
  assert.deepStrictEqual(setMsg.payload.params.entries, [
    { kind: "tag", persistent_id: 9999 },
    { kind: "folder", persistent_id: 1001 }
  ]);
  assert.deepStrictEqual(setMsg.payload.params.expected_entries, [{ kind: "tag", persistent_id: 9999 }]);
});

test("Export suggestion queries lazily on Export, accepts tags and dismisses per Model", function () {
  var p = makePage(["sections/export", "features/excluded_tags/section"]);
  p.panel.receive({
    type: "panel.snapshot",
    payload: baseSnapshot({
      entries: [],
      totals: { excluded_groups: 0, kept_groups: 0 },
      kept: [],
      suggestion_dismissed: false
    })
  });
  assert.strictEqual(p.sent.filter(function (m) {
    return m.type === "query.invoke" && m.payload.name === "ph_composer.excluded_tags.suggest";
  }).length, 0);

  p.panel.showTab("export");
  var suggestReq = p.sent.filter(function (m) {
    return m.type === "query.invoke" && m.payload.name === "ph_composer.excluded_tags.suggest";
  })[0];
  assert.ok(suggestReq, "opening Export queries ph_composer.excluded_tags.suggest");

  p.panel.receive({
    type: "query.result",
    payload: {
      request_id: suggestReq.payload.request_id,
      session: "s1",
      outcome: {
        status: "completed",
        value: {
          dismissed: false,
          threshold_edges: 100000,
          tags: [
            { persistent_id: 2001, name: "PLANS", group_count: 14, edge_count: 612480 },
            { persistent_id: 2002, name: "SECTIONS", group_count: 10, edge_count: 367904 }
          ]
        }
      }
    }
  });

  var exportPane = p.context.document.querySelector("[data-section='export']");
  var suggestBox = exportPane.querySelector(".phc-excluded-tags-suggest");
  assert.ok(suggestBox, "Export renders the suggestion box");
  assert.ok(textOf(suggestBox).indexOf("612,480 Edges") >= 0);

  var buttons = suggestBox.querySelectorAll("button");
  buttons[2].listeners.click({});
  var dismissMsg = p.sent.filter(function (m) {
    return m.type === "action.invoke" && m.payload.name === "ph_composer.excluded_tags.dismiss_suggestion";
  })[0];
  assert.ok(dismissMsg, "Don't suggest again invokes dismiss_suggestion");
  assert.deepStrictEqual(dismissMsg.payload.params, { dismissed: true });
});
