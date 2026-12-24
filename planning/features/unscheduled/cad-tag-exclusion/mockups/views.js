"use strict";
/* global Mockup, S, node, inside, chosenRows, isCovered, totals, kept, plural, number, names */
/* exported header, setupPage, exportPage, noticeView, pickerView, suggested */
/* The mockup's screens. Kit classes (phc-) come from the panel's stylesheets; ct- classes are this page's own. */
var svg = Mockup.svg, esc = Mockup.esc;
// Lucide glyphs the kit's registry does not carry yet (ISC licence).
Mockup.icons.folder = '<path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>';
Mockup.icons.tag = '<path d="M12.586 2.586A2 2 0 0 0 11.172 2H4a2 2 0 0 0-2 2v7.172a2 2 0 0 0 .586 1.414l8.704 8.704a2.426 2.426 0 0 0 3.42 0l6.58-6.58a2.426 2.426 0 0 0 0-3.42z"/><circle cx="7.5" cy="7.5" r=".5" fill="currentColor"/>';
Mockup.icons.feedback = '<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>';
var MODEL = "Example house.skp";
var INFO = "PH-Composer does not read the Groups and components on an excluded tag. Everything inside a Zone is " +
  "always read, and so is a Group that holds PH-Composer data. Loose Edges on the tag are still read.";

function button(label, act, attrs) {
  return '<button type="button" data-act="' + act + '" ' + (attrs || "") + ">" + label + "</button>";
}

function header() {
  var tabs = ["Climate", "Zones", "Programs", "Assemblies", "Window Types", "Thermal Bridges", "Mechanical", "Library"];
  return '<span class="phc-app-mark" aria-hidden="true"></span><nav class="phc-tabs" aria-label="Sections">' +
    tabs.map(function (tab) { return '<button type="button" aria-pressed="false">' + tab + "</button>"; }).join("") +
    button("Export", "tab", 'data-v="export" aria-pressed="' + (S.tab === "export") + '"') + "</nav>" +
    '<div class="phc-app-tools"><div class="phc-unit-toggle" role="group" aria-label="Display units">' +
    '<button type="button" aria-pressed="false">IP</button><button type="button" aria-pressed="true">SI</button></div>' +
    '<button type="button" class="phc-icon-button" aria-label="Send feedback">' + svg("feedback", 18) + "</button>" +
    button(svg("settings", 18), "tab", 'class="phc-icon-button phc-app-setup" data-v="setup" aria-label="Setup" ' +
      'aria-pressed="' + (S.tab === "setup") + '"') + "</div>";
}

// ---------------------------------------------------------------- Setup
function countWords(items) {
  var folders = items.filter(function (item) { return item.kind === "folder"; }).length, tags = items.length - folders;
  return names([folders ? plural(folders, "folder") : "", tags ? plural(tags, "tag") : ""].filter(Boolean));
}

function chosenRow(row) {
  var now = row.now, entry = row.entry, name = esc(now ? now.name : entry.name), text, tip;
  if (!now) {
    text = '<span class="ct-missing">Missing</span> Deleted in SketchUp. It excludes nothing now.';
    tip = "Take it off this list.";
  } else {
    text = now.kind === "tag" ? "Tag" + (row.folder ? " in " + esc(row.folder.name) : "") : "Tag folder. Covers " +
      (now.tags.length ? names(now.tags.map(function (tag) { return esc(tag.name); })) + ", and any tag added later." :
        "any tag added to it.");
    tip = "Stop excluding it. The " + now.kind + " stays in SketchUp.";
  }
  return '<li class="ct-row">' + svg(entry.kind, 16) + '<div class="ct-row-text"><b>' + name + "</b><span>" + text +
    "</span></div>" + button("Remove", "remove", 'data-v="' + entry.id + '" aria-label="Remove ' + name +
      ' from the excluded tags" data-tip="' + tip + '"') + "</li>";
}

function keptSentence(holder) {
  var tag = esc(node(holder.tag).name);
  return esc(holder.what) + (holder.group ? " is inside the Group " + esc(holder.group) + ", on " : " is on ") + tag + ".";
}
function keptBlock() {
  var rows = kept(), one = rows.length === 1;
  if (!rows.length) return "";
  return '<div class="ct-kept" role="status"><p>' + svg("alert", 16) + "<span><b>" + plural(rows.length, "Group") +
    " on excluded tags " + (one ? "is" : "are") + " still read and exported.</b> " +
    (one ? "It holds" : "They hold") + " PH-Composer data. To clear a line, move the Zone or shading off the tag." +
    "</span></p><ul>" + rows.map(function (holder, index) {
    return "<li><span>" + keptSentence(holder) + "</span>" + button("Locate", "locate", 'data-v="' + index + '"') + "</li>";
  }).join("") + "</ul></div>";
}

function setupState(rows) {
  var live = rows.filter(function (row) { return row.now; }), sum = totals();
  if (!rows.length) {
    return "No tags excluded. If your CAD drawings have their own SketchUp tags, exclude those tags to keep " +
      "PH-Composer fast.";
  }
  if (!live.length) return "Nothing is excluded now.";
  return countWords(live.map(function (row) { return row.now; })) + " excluded. " + plural(sum.groups, "Group") +
    (sum.groups === 1 ? " is" : " are") + " not read" + (sum.kept ? ", " + number(sum.kept) + " still " +
    (sum.kept === 1 ? "is" : "are") : "") + ".";
}

function setupPage() {
  var rows = chosenRows();
  return '<div class="phc-heading"><h1>Setup</h1></div>' +
    '<section class="ct-scope"><div class="ct-scope-head"><h2>This Model</h2><span>Saved in ' + MODEL + "</span></div>" +
    '<div class="phc-setup-group"><h2>Excluded SketchUp tags <span class="ct-info" tabindex="0" role="img" aria-label="' +
    esc(INFO) + '" data-tip="' + esc(INFO) + '">' + svg("info", 15) + "</span></h2>" +
    '<div class="phc-setup-entry"><p>' + setupState(rows) + "</p>" + button("Choose tags…", "pick") + "</div>" +
    (rows.length ? '<ul class="ct-rows" aria-label="Excluded SketchUp tags">' + rows.map(chosenRow).join("") + "</ul>" : "") +
    keptBlock() + "</div></section>" +
    '<section class="ct-scope"><div class="ct-scope-head"><h2>This computer</h2><span>The same for every Model</span></div>' +
    '<div class="phc-setup-group"><h2>Agent Access</h2><div class="phc-setup-entry"><p>Not listening · no live tokens</p>' +
    '<button type="button">Agent Access…</button></div></div>' +
    '<div class="phc-setup-group"><h2>Climate</h2><div class="phc-setup-entry"><p>1 folder, 12 stations</p>' +
    '<button type="button">Climate Data on This Computer…</button></div></div></section>';
}

// ---------------------------------------------------------------- the tag tree
function pickerRow(item, folder) {
  var ticks = S.picker.ticks, cover = isCovered(item.id, ticks), on = Boolean(cover) || ticks.indexOf(item.id) >= 0;
  var groups = inside(item).reduce(function (sum, tag) { return sum + tag.groups; }, 0);
  var open = item.kind === "folder" && S.picker.closed.indexOf(item.id) < 0;
  return '<li><div class="ct-node' + (folder ? " is-inside" : "") + (cover ? " is-covered" : "") + '"' +
    (cover ? ' data-tip="Covered by ' + esc(cover.name) + '"' : "") + ">" +
    (item.kind === "folder" ? button(svg("chev", 14), "fold", 'class="phc-icon-button ct-fold" data-v="' + item.id +
      '" aria-expanded="' + open + '" aria-label="' + (open ? "Collapse " : "Expand ") + esc(item.name) + '"') :
      '<span class="ct-fold"></span>') +
    '<label><input type="checkbox" data-act="tick" data-v="' + item.id + '"' + (on ? " checked" : "") +
    (cover ? " disabled" : "") + ">" + svg(item.kind, 15) + "<span>" + esc(item.name) + "</span></label>" +
    '<span class="ct-count">' + number(groups) + "</span></div>" +
    (open ? "<ul>" + item.shown.map(function (tag) { return pickerRow(tag, item); }).join("") + "</ul>" : "") + "</li>";
}

function pickerView() {
  var find = S.picker.filter.trim().toLowerCase(), picked = S.picker.ticks.map(node);
  function hit(item) { return item.name.toLowerCase().indexOf(find) >= 0; }
  var list = S.tree.map(function (item) {
    var tags = (item.tags || []).filter(function (tag) { return hit(item) || hit(tag); });
    return hit(item) || tags.length ? Object.assign({}, item, { shown: tags }) : null;
  }).filter(Boolean);
  var before = chosenRows().filter(function (row) { return row.now; }).map(function (row) { return row.entry.id; });
  var changed = before.sort().join() !== S.picker.ticks.slice().sort().join();
  return {
    list: '<div class="ct-tree-head"><span>SketchUp tag</span><span data-tip="Groups and components on the tag, ' +
      'outside every Zone">Groups</span></div>' + (list.length ? "<ul>" + list.map(function (item) {
      return pickerRow(item, null);
    }).join("") + "</ul>" : '<p class="ct-none">No tag matches.</p>'),
    commit: picked.length ? "Exclude " + countWords(picked) : changed ? "Exclude nothing" : "Exclude tags",
    hint: changed ? "" : "Nothing changed yet.",
    ready: changed
  };
}

// ---------------------------------------------------------------- Export
function suggested() { return [node("t1"), node("t2")]; }

function suggestion() {
  if (!S.suggest) return "";
  return '<section class="ct-suggest" aria-label="Suggestion"><h2>PH-Composer may not need these SketchUp tags</h2>' +
    "<ul>" + suggested().map(function (tag) {
    return "<li>" + svg("tag", 15) + "<b>" + esc(tag.name) + "</b><span>" + number(tag.edges) + " Edges</span></li>";
  }).join("") + "</ul><p>They hold no PH-Composer data. Exports, edits and Make Zone are faster without them, and the " +
    "exported model is the same.</p>" +
    '<div class="ct-suggest-actions">' + button("Exclude " + plural(suggested().length, "tag"), "accept") +
    button("Choose tags…", "pick-suggested") + button("Don't suggest again", "dismiss", 'class="ct-quiet"') +
    "</div></section>";
}

function exportPage() {
  var rows = kept();
  return '<div class="phc-heading"><h1>Export</h1></div><p>Export creates an HBJSON model and an HTML Export report. ' +
    "Export METr also converts that HBJSON to a METr JSON file.</p>" +
    '<p class="phc-export-readiness">Ready to export.</p>' + suggestion() +
    '<div class="phc-export-actions"><button type="button" class="primary">Export HBJSON…</button>' +
    '<button type="button">Export METr…</button></div>' +
    (rows.length ? '<section class="phc-export-group"><h2>Worth checking</h2><ul class="phc-export-findings">' +
      rows.map(function (holder, index) {
        return '<li><span class="phc-export-finding">' + keptSentence(holder) + " The tag is excluded, but this is " +
          "still exported.</span>" + button("Locate", "locate", 'data-v="' + index + '"') +
          button("Open Setup", "tab", 'data-v="setup"') + "</li>";
      }).join("") + "</ul></section>" : "");
}

function noticeView() {
  if (!S.notice) return "";
  return '<div class="phc-floating-notice" data-tone="success" role="status"><span class="phc-floating-notice-message">' +
    esc(S.notice) + '</span><button type="button" class="phc-floating-notice-dismiss" data-act="unnotice" ' +
    'aria-label="Dismiss">' + svg("clear", 16) + "</button></div>";
}
