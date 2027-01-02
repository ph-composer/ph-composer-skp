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

function answerPreflight(p) {
  var preflights = p.sent.filter(function (m) { return m.type === "export.preflight"; });
  var req = preflights[preflights.length - 1];
  assert.ok(req, "export.preflight was sent");
  p.panel.receive({
    type: "export.result",
    payload: {
      request_id: req.payload.request_id,
      session: "s1",
      outcome: { status: "completed", value: { findings: [], exporters: [], repairs: [] } }
    }
  });
}

function suggestRequests(p) {
  return p.sent.filter(function (m) {
    return m.type === "query.invoke" && m.payload.name === "ph_composer.excluded_tags.suggest";
  });
}

test("words.pure formats counts, Setup summaries, folder subtext, tree cover, commit and remove notices", function () {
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

  // Removing a tag still covered by an excluded folder says so instead of claiming it is no longer excluded.
  assert.strictEqual(words.removedNotice(
    { kind: "tag", name: "PLANS", missing: false },
    [{ kind: "folder", name: "00_CAD", missing: false, covered_tags: ["PLANS", "SECTIONS"] }]
  ), "PLANS removed from the list. It is still covered by 00_CAD.");
  assert.strictEqual(words.removedNotice(
    { kind: "tag", name: "PLANS", missing: false },
    []
  ), "PLANS is no longer excluded.");
  assert.strictEqual(words.removedNotice(
    { kind: "tag", name: "OLD_CAD", missing: true },
    []
  ), "OLD_CAD removed from the list.");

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

test("panel.tabFor uses aria-label for Setup, kept warning uses kept_groups, and Setup refreshes on re-entry",
  function () {
    var p = makePage(["sections/setup", "features/excluded_tags/section"]);
    assert.deepStrictEqual(plain(p.panel.tabFor("ph_composer.excluded_tags.preflight")),
      { tab: "setup", label: "Setup" });

    // One wrapper Group holding two Zones: summary and kept warning both say "1 Group" while listing both lines.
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
        kept: [
          {
            container_path: [10], holder_path: [10, 20], kind: "zone", label: "Zone Living",
            group_name: "First floor plan", tag_id: 2001, tag_name: "PLANS",
            message: "Zone Living is inside the Group First floor plan, on PLANS.",
            object_id: "zon_Aa11Bb22Cc33",
            locate: { name: "ph_composer.excluded_tags.locate", params: { path: [10, 20] } }
          },
          {
            container_path: [10], holder_path: [10, 21], kind: "zone", label: "Zone Kitchen",
            group_name: "First floor plan", tag_id: 2001, tag_name: "PLANS",
            message: "Zone Kitchen is inside the Group First floor plan, on PLANS.",
            object_id: "zon_Dd44Ee55Ff66",
            locate: { name: "ph_composer.excluded_tags.locate", params: { path: [10, 21] } }
          }
        ],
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
    assert.ok(text.indexOf("1 Group on excluded tags is still read and exported.") >= 0);
    assert.ok(text.indexOf("Zone Living is inside the Group First floor plan, on PLANS.") >= 0);
    assert.ok(text.indexOf("Zone Kitchen is inside the Group First floor plan, on PLANS.") >= 0);

    // Leaving and re-entering Setup in the same session refreshes machine entries.
    var entriesBefore = p.sent.filter(function (m) { return m.type === "panel.setup_entries"; }).length;
    p.panel.showTab("overview");
    p.panel.showTab("setup");
    var entriesAfter = p.sent.filter(function (m) { return m.type === "panel.setup_entries"; }).length;
    assert.strictEqual(entriesAfter, entriesBefore + 1, "reopening Setup asks for machine entries again");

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

test("picker preserves newly deleted entries, restores revived entries, collapses while filtered, and keeps focus",
  function () {
    var p = makePage(["sections/setup", "features/excluded_tags/section"]);
    // Summary thinks tag 3001 is live and tag 9999 is missing; when tags read returns, 3001 was deleted
    // in SketchUp and 9999 was restored in SketchUp!
    p.panel.receive({
      type: "panel.snapshot",
      payload: baseSnapshot({
        entries: [
          { kind: "tag", persistent_id: 3001, stored_name: "GONE_NOW", name: "GONE_NOW",
            missing: false, folder_name: null, covered_tags: [] },
          { kind: "tag", persistent_id: 9999, stored_name: "REVIVED", name: "REVIVED",
            missing: true, folder_name: null, covered_tags: [] }
        ],
        totals: { excluded_groups: 2, kept_groups: 0 },
        kept: [],
        suggestion_dismissed: false
      })
    });
    p.panel.showTab("setup");
    var setup = p.context.document.querySelector("[data-section='setup']");
    var chooseBtn = setup.querySelector(".phc-setup-entry").querySelector("button");
    var focused = false;
    chooseBtn.isConnected = true;
    chooseBtn.focus = function () { focused = true; p.context.document.activeElement = chooseBtn; };
    p.context.document.activeElement = chooseBtn;
    chooseBtn.listeners.click({});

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
            tree: [
              {
                kind: "folder", persistent_id: 1001, name: "00_CAD", group_count: 14, folders: [],
                tags: [{ kind: "tag", persistent_id: 2001, name: "PLANS", group_count: 14 }]
              },
              { kind: "tag", persistent_id: 9999, name: "REVIVED", group_count: 3 }
            ]
          }
        }
      }
    });

    var dialog = p.context.document.querySelector(".phc-excluded-tags-picker");
    // Collapse while filtered works visibly and preserves unfiltered expansion state when filter clears.
    var filterInput = dialog.querySelector(".phc-excluded-tags-filter");
    filterInput.value = "PLANS";
    filterInput.listeners.input({});
    var foldBtn = dialog.querySelector(".phc-excluded-tags-fold");
    assert.strictEqual(foldBtn.getAttribute("aria-expanded"), "true");
    foldBtn.listeners.click({});
    var foldAfter = dialog.querySelector(".phc-excluded-tags-fold");
    assert.strictEqual(foldAfter.getAttribute("aria-expanded"), "false", "Collapse works while filtered");
    assert.strictEqual(dialog.querySelectorAll("input").filter(function (el) {
      return el.getAttribute("data-node-key") === "tag:2001";
    }).length, 0, "collapsed folder hides child tag while filtered");
    filterInput.value = "";
    filterInput.listeners.input({});
    assert.strictEqual(dialog.querySelector(".phc-excluded-tags-fold").getAttribute("aria-expanded"), "true",
      "clearing filter preserves unfiltered open state");

    // Restored tag 9999 is ticked; ticking folder 1001 locks PLANS and saves 3001 (newly missing) + 9999 + 1001.
    var inputs = dialog.querySelectorAll("input");
    var revivedBox = inputs.filter(function (el) { return el.getAttribute("data-node-key") === "tag:9999"; })[0];
    assert.strictEqual(revivedBox.checked, true, "restored entry starts ticked");
    var folderBox = inputs.filter(function (el) { return el.getAttribute("data-node-key") === "folder:1001"; })[0];
    folderBox.checked = true;
    folderBox.listeners.change({});
    var tagBox = dialog.querySelectorAll("input").filter(function (el) {
      return el.getAttribute("data-node-key") === "tag:2001";
    })[0];
    assert.strictEqual(tagBox.checked, true);
    assert.strictEqual(tagBox.disabled, true);

    var commitBtn = dialog.querySelector(".phc-action-apply");
    assert.strictEqual(commitBtn.textContent, "Exclude 1 folder and 1 tag");
    commitBtn.listeners.click({});

    var setMsg = p.sent.filter(function (msg) {
      return msg.type === "action.invoke" && msg.payload.name === "ph_composer.excluded_tags.set";
    })[0];
    assert.ok(setMsg, "picker commit invokes ph_composer.excluded_tags.set");
    assert.deepStrictEqual(setMsg.payload.params.entries, [
      { kind: "tag", persistent_id: 3001 },
      { kind: "tag", persistent_id: 9999 },
      { kind: "folder", persistent_id: 1001 }
    ], "newly deleted tag 3001 is preserved as missing alongside restored 9999 and newly chosen 1001");
    assert.deepStrictEqual(setMsg.payload.params.expected_entries, [
      { kind: "tag", persistent_id: 3001 },
      { kind: "tag", persistent_id: 9999 }
    ], "picker save sends ordered expected_entries concurrency guard");

    // Snapshot updates Setup summary BEFORE action.result closes picker: opener stays connected and regains focus.
    p.panel.receive({
      type: "panel.snapshot",
      payload: baseSnapshot({
        entries: [
          { kind: "tag", persistent_id: 3001, stored_name: "GONE_NOW", name: "GONE_NOW",
            missing: true, folder_name: null, covered_tags: [] },
          { kind: "tag", persistent_id: 9999, stored_name: "REVIVED", name: "REVIVED",
            missing: false, folder_name: null, covered_tags: [] },
          { kind: "folder", persistent_id: 1001, stored_name: "00_CAD", name: "00_CAD",
            missing: false, folder_name: null, covered_tags: ["PLANS"] }
        ],
        totals: { excluded_groups: 17, kept_groups: 0 },
        kept: [],
        suggestion_dismissed: false
      }, { revision: 2 })
    });
    assert.strictEqual(setup.querySelector(".phc-setup-entry").querySelector("button"), chooseBtn,
      "Choose tags button stays mounted across summary update");
    assert.strictEqual(chooseBtn.disabled, false, "Choose tags button stays focusable when modal closes");
    // Mirror Chromium closing a modal dialog (clearing activeElement inside the closed top-layer dialog).
    p.context.document.activeElement = p.context.document.body;
    focused = false;
    p.panel.receive({
      type: "action.result",
      payload: { request_id: setMsg.payload.request_id, session: "s1",
        outcome: { status: "completed", value: {} } }
    });
    assert.strictEqual(focused, true, "closing picker after save returns focus to Choose tags button");
  });

test("Export suggestion runs after preflight, skips unrelated edits, refreshes on entry change, and retries busy",
  function () {
    var p = makePage(["sections/export", "sections/setup", "features/excluded_tags/section"]);
    var emptySummary = { entries: [], totals: { excluded_groups: 0, kept_groups: 0 },
      kept: [], suggestion_dismissed: false };
    p.panel.receive({ type: "panel.snapshot", payload: baseSnapshot(emptySummary, { revision: 1 }) });
    assert.strictEqual(suggestRequests(p).length, 0);

    // Opening Export sends preflight first and waits for preflight before sending optional suggest.
    p.panel.showTab("export");
    assert.strictEqual(suggestRequests(p).length, 0, "suggest waits until preflight settles");
    answerPreflight(p);
    assert.strictEqual(suggestRequests(p).length, 1, "suggest runs after preflight completes");

    // Temporary session.busy refusal clears offer and retries on leaving and re-entering Export at same revision.
    p.panel.receive({
      type: "query.result",
      payload: {
        request_id: suggestRequests(p)[0].payload.request_id,
        session: "s1",
        outcome: { status: "busy", code: "session.busy", message: "Busy." }
      }
    });
    assert.strictEqual(suggestRequests(p).length, 1, "does not loop on same visit");
    p.panel.showTab("setup");
    p.panel.showTab("export");
    assert.strictEqual(suggestRequests(p).length, 2, "re-entering Export retries temporary refusal at same revision");

    // Leaving Export while suggest is pending and receiving a reply does not paint the hidden slot.
    p.panel.showTab("setup");
    var exportPane = p.context.document.querySelector("[data-section='export']");
    var hiddenSlot = exportPane.querySelector("[data-export-suggestion='excluded_tags']");
    assert.strictEqual(hiddenSlot, null, "no suggestion mounted while hidden");
    p.panel.receive({
      type: "query.result",
      payload: {
        request_id: suggestRequests(p)[1].payload.request_id,
        session: "s1",
        outcome: {
          status: "completed",
          value: {
            dismissed: false, threshold_edges: 100000,
            tags: [{ persistent_id: 2001, name: "PLANS", group_count: 14, edge_count: 612480 }]
          }
        }
      }
    });
    assert.strictEqual(exportPane.querySelector(".phc-excluded-tags-suggest"), null,
      "hidden Export pane does not paint on offscreen reply");

    // Returning to Export paints the settled suggestion with zero new suggest queries.
    p.panel.showTab("export");
    assert.strictEqual(suggestRequests(p).length, 2);
    var suggestBox = exportPane.querySelector(".phc-excluded-tags-suggest");
    assert.ok(suggestBox, "Export renders the settled suggestion box");
    assert.ok(textOf(suggestBox).indexOf("612,480 Edges") >= 0);

    // Unrelated record edit (same excluded_tags summary, revision 2) triggers ZERO extra CAD Edge scans.
    p.panel.receive({ type: "panel.snapshot", payload: baseSnapshot(emptySummary, { revision: 2 }) });
    answerPreflight(p);
    assert.strictEqual(suggestRequests(p).length, 2, "unrelated record edit does not rescan CAD Edges");

    // An exclusion change (adding REF at revision 3) invalidates the stale card immediately and refreshes.
    var withRef = {
      entries: [{ kind: "tag", persistent_id: 5001, stored_name: "REF", name: "REF",
        missing: false, folder_name: null, covered_tags: [] }],
      totals: { excluded_groups: 3, kept_groups: 0 }, kept: [], suggestion_dismissed: false
    };
    p.panel.receive({ type: "panel.snapshot", payload: baseSnapshot(withRef, { revision: 3 }) });
    assert.strictEqual(exportPane.querySelector(".phc-excluded-tags-suggest"), null,
      "stale suggestion hides while refreshing after exclusion change");
    answerPreflight(p);
    assert.strictEqual(suggestRequests(p).length, 3, "exclusion change triggers a fresh suggest query");
    p.panel.receive({
      type: "query.result",
      payload: {
        request_id: suggestRequests(p)[2].payload.request_id,
        session: "s1",
        outcome: {
          status: "completed",
          value: {
            dismissed: false, threshold_edges: 100000,
            tags: [{ persistent_id: 2001, name: "PLANS", group_count: 14, edge_count: 612480 }]
          }
        }
      }
    });

    // Clicking Exclude uses the FRESH revision-3 entries (REF + PLANS), never stale revision-1 entries.
    var refreshedBox = exportPane.querySelector(".phc-excluded-tags-suggest");
    refreshedBox.querySelectorAll("button")[0].listeners.click({});
    var acceptMsg = p.sent.filter(function (m) {
      return m.type === "action.invoke" && m.payload.name === "ph_composer.excluded_tags.set";
    })[0];
    assert.ok(acceptMsg);
    assert.deepStrictEqual(acceptMsg.payload.params.expected_entries, [{ kind: "tag", persistent_id: 5001 }]);
    assert.deepStrictEqual(acceptMsg.payload.params.entries, [
      { kind: "tag", persistent_id: 5001 },
      { kind: "tag", persistent_id: 2001 }
    ]);

    // Dismiss sends dismiss_suggestion with { dismissed: true }.
    p.panel.receive({
      type: "action.result",
      payload: { request_id: acceptMsg.payload.request_id, session: "s1",
        outcome: { status: "refused", code: "target.changed", message: "Changed." } }
    });
    exportPane.querySelector(".phc-excluded-tags-suggest").querySelectorAll("button")[2].listeners.click({});
    var dismissMsg = p.sent.filter(function (m) {
      return m.type === "action.invoke" && m.payload.name === "ph_composer.excluded_tags.dismiss_suggestion";
    })[0];
    assert.ok(dismissMsg, "Don't suggest again invokes dismiss_suggestion");
    assert.deepStrictEqual(dismissMsg.payload.params, { dismissed: true });

    // Reopening Export after a revision change while hidden hides any stale offer during preflight and refreshes.
    p.panel.showTab("overview");
    p.panel.receive({ type: "panel.snapshot", payload: baseSnapshot(withRef, { revision: 4 }) });
    p.panel.showTab("export");
    assert.strictEqual(exportPane.querySelector(".phc-excluded-tags-suggest"), null,
      "stale offer from earlier revision stays hidden during preflight on re-entry");
    answerPreflight(p);
    assert.strictEqual(suggestRequests(p).length, 4,
      "reopening Export after a hidden revision change refreshes a populated cached suggestion");
    p.panel.receive({
      type: "query.result",
      payload: {
        request_id: suggestRequests(p)[3].payload.request_id,
        session: "s1",
        outcome: { status: "completed", value: { dismissed: false, threshold_edges: 100000, tags: [] } }
      }
    });
    p.panel.showTab("overview");
    p.panel.receive({ type: "panel.snapshot", payload: baseSnapshot(withRef, { revision: 5 }) });
    p.panel.showTab("export");
    answerPreflight(p);
    assert.strictEqual(suggestRequests(p).length, 5,
      "reopening Export after a hidden revision change also refreshes an empty cached suggestion");
  });

test("faulty setupModelSection and exportSuggestion contributions are isolated from Setup and Export", function () {
  var p = makePage(["sections/setup", "sections/export"]);
  p.panel.setupModelSection("broken_setup", function () { throw new Error("boom setup"); });
  p.panel.exportSuggestion("broken_export", function () { throw new Error("boom export"); });
  p.panel.receive({
    type: "panel.snapshot",
    payload: baseSnapshot({ entries: [], totals: { excluded_groups: 0, kept_groups: 0 },
      kept: [], suggestion_dismissed: false })
  });

  p.panel.showTab("setup");
  assert.ok(p.sent.some(function (m) { return m.type === "panel.setup_entries"; }),
    "Setup still requests machine entries when a Model section throws");
  assert.ok(p.sent.some(function (m) {
    return m.type === "panel.diagnostic" && m.payload.section === "setup:broken_setup";
  }), "Setup reports the failing contribution");

  p.panel.showTab("export");
  assert.ok(p.sent.some(function (m) { return m.type === "export.preflight"; }),
    "Export still sends preflight when a suggestion throws");
  assert.ok(p.sent.some(function (m) {
    return m.type === "panel.diagnostic" && m.payload.section === "export_suggestion:broken_export";
  }), "Export reports the failing suggestion");
  var exportPane = p.context.document.querySelector("[data-section='export']");
  assert.ok(exportPane.querySelector(".phc-export-actions"), "Export still paints its action buttons");
});
