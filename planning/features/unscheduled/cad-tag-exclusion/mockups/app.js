"use strict";
/* global Mockup, S, setState, fresh, node, inside, isCovered, commit, undo, names, kept, header, setupPage,
   exportPage, noticeView, pickerView, suggested */
/* exported init, render, hint, STEPS */
/* The mockup's events, SketchUp stand-in actions and `do=` steps. */
var noticeTimer = null;
function byId(id) { return document.getElementById(id); }
function init(journey) { setState(fresh(journey)); }

function say(text) {
  S.notice = text;
  clearTimeout(noticeTimer);
  noticeTimer = setTimeout(function () { S.notice = ""; byId("notices").innerHTML = ""; }, 5000);
}

function render() {
  Mockup.strip();
  byId("app-header").innerHTML = header();
  byId("notices").innerHTML = noticeView();
  byId("no-model").innerHTML = S.noModel ? '<p class="phc-no-model" role="status">No Model is active. Click a ' +
    "SketchUp document window to show it here.</p>" : "";
  byId("panes").hidden = S.noModel;
  byId("footer-model").textContent = S.noModel ? "" : "Editing: Model";
  byId("pane").innerHTML = S.tab === "export" ? exportPage() : setupPage();
  paintPicker();
}

// ---------------------------------------------------------------- the picker: one dialog, repainted in place
function currentTicks() {
  return S.chosen.map(function (entry) { return entry.id; }).filter(function (id) { return node(id); });
}
function openPicker() { S.picker = { ticks: currentTicks(), closed: [], filter: "" }; }
function paintPicker() {
  var dialog = byId("picker");
  if (!S.picker) { if (dialog.open) dialog.close(); return; }
  if (!dialog.open) {
    dialog.innerHTML = '<button type="button" class="phc-icon-button phc-dialog-close" data-act="cancel" ' +
      'aria-label="Close">' + Mockup.svg("clear", 18) + '</button><h2 id="picker-title">Exclude SketchUp tags</h2>' +
      "<p>PH-Composer does not read the Groups on the tags you choose. Choose a folder to cover every tag in it, now and " +
      'later.</p><input type="search" id="picker-filter" placeholder="Filter tags" aria-label="Filter tags">' +
      '<div class="ct-tree" id="picker-tree"></div><div class="phc-dialog-actions"><span class="cell-error phc-form-hint" ' +
      'role="status" id="picker-hint"></span><button type="button" data-act="cancel">Cancel</button>' +
      '<button type="button" class="primary" data-act="save" id="picker-save"></button></div>';
    dialog.showModal();
    byId("picker-filter").focus();
  }
  var view = pickerView(), focused = document.activeElement;
  var held = focused && focused.getAttribute("data-v"), act = focused && focused.getAttribute("data-act");
  byId("picker-tree").innerHTML = view.list;
  byId("picker-hint").textContent = view.hint;
  byId("picker-save").textContent = view.commit;
  byId("picker-save").disabled = !view.ready;
  var again = held && dialog.querySelector('[data-act="' + act + '"][data-v="' + held + '"]');
  if (again) again.focus();
}
function tick(id, on) {
  var ticks = S.picker.ticks.filter(function (other) { return other !== id; });
  if (on) {
    // A folder takes in the tags inside it, so it replaces any of them chosen one by one.
    var covered = inside(node(id)).map(function (tag) { return tag.id; });
    ticks = ticks.filter(function (other) { return covered.indexOf(other) < 0; }).concat([id]);
  }
  S.picker.ticks = ticks;
}
function exclude(ids) {
  var missing = S.chosen.filter(function (entry) { return !node(entry.id); });
  S.chosen = missing.concat(ids.map(node).map(function (item) {
    return { id: item.id, kind: item.kind, name: item.name };
  }));
  S.suggest = false;
}
function save() {
  var ids = S.picker.ticks;
  commit(function () { exclude(ids); });
  S.picker = null;
  say(ids.length ? names(ids.map(function (id) { return node(id).name; })) + " excluded." : "No tags excluded.");
}

// ---------------------------------------------------------------- actions
var ACTS = {
  tab: function (v) { S.tab = v; },
  pick: openPicker,
  "pick-suggested": function () {
    openPicker();
    suggested().forEach(function (tag) { if (!isCovered(tag.id, S.picker.ticks)) tick(tag.id, true); });
  },
  fold: function (v) {
    var closed = S.picker.closed, at = closed.indexOf(v);
    if (at < 0) closed.push(v); else closed.splice(at, 1);
  },
  cancel: function () { S.picker = null; },
  save: save,
  remove: function (v) {
    var entry = S.chosen.filter(function (row) { return row.id === v; })[0], now = node(v);
    commit(function () { S.chosen = S.chosen.filter(function (row) { return row.id !== v; }); });
    say(now ? now.name + " is no longer excluded." : entry.name + " removed from the list.");
  },
  locate: function (v) { say(kept()[+v].what + " selected in SketchUp."); },
  accept: function () {
    var tags = suggested();
    commit(function () { exclude(tags.map(function (tag) { return tag.id; })); });
    say(names(tags.map(function (tag) { return tag.name; })) + " excluded. Change this in Setup.");
  },
  dismiss: function () {
    commit(function () { S.suggest = false; });
    say("Not suggested again in this Model. You can still exclude tags in Setup.");
  },
  unnotice: function () { S.notice = ""; },
  // What the user would do in SketchUp itself, from the mockup's strip.
  "su-rename": function () {
    commit(function () { var folder = node("f1"); folder.name = folder.name === "00_CAD" ? "DRAWINGS" : "00_CAD"; });
  },
  "su-add": function () {
    if (node("t8")) return;
    commit(function () { node("f1").tags.push({ id: "t8", kind: "tag", name: "DETAILS", groups: 5, edges: 90210 }); });
  },
  "su-delete": function () {
    commit(function () { S.tree = S.tree.filter(function (item) { return item.id !== "f1"; }); });
  },
  "su-move": function () { commit(function () { S.holders = []; }); },
  "su-undo": undo
};
document.addEventListener("click", function (e) {
  var el = e.target.closest("[data-act]");
  if (!el || el.type === "checkbox" || el.disabled) return;
  ACTS[el.getAttribute("data-act")](el.getAttribute("data-v"));
  render();
});
document.addEventListener("change", function (e) {
  if (e.target.getAttribute("data-act") !== "tick") return;
  tick(e.target.getAttribute("data-v"), e.target.checked);
  paintPicker();
});
document.addEventListener("input", function (e) {
  if (e.target.id !== "picker-filter") return;
  S.picker.filter = e.target.value;
  paintPicker();
});
byId("picker").addEventListener("cancel", function (e) { e.preventDefault(); S.picker = null; render(); });

function hint(journey) {
  function su(act, label) { return '<button type="button" data-act="su-' + act + '">' + label + "</button>"; }
  var back = S.past.length ? su("undo", "Undo") : "";
  return {
    1: "<em>Choose tags</em>, tick 00_CAD, then Exclude 1 folder. " + back,
    2: "In SketchUp: " + (node("f1") ? su("rename", "Rename the folder") + su("add", "Add a tag to it") +
      su("delete", "Delete the folder and its tags") : "") + back,
    3: "OLD_CAD was deleted in SketchUp. <em>Remove</em> takes it off the list. " + back,
    4: "<em>Locate</em> each one, or open Export. In SketchUp: " + su("move", "Move both off the tags") + back,
    5: "The panel's page of today, unchanged. It covers Setup too.",
    6: "<em>Exclude 2 tags</em>, <em>Choose tags</em> or <em>Don't suggest again</em>. " + back
  }[journey];
}

// `do=` steps for replay and the gallery.
var STEPS = {
  pick: function () { ACTS.pick(); },
  folder: function () { tick("f1", true); },
  plans: function () { tick("t1", true); },
  none: function () { S.picker.ticks = []; },
  save: function () { save(); S.notice = ""; },
  export: function () { S.tab = "export"; },
  setup: function () { S.tab = "setup"; S.notice = ""; },
  accept: function () { ACTS.accept(); },
  dismiss: function () { ACTS.dismiss(); },
  choose: function () { ACTS["pick-suggested"](); },
  later: function () { ACTS["su-add"](); }
};
