"use strict";
/* global Mockup */
/* exported JOURNEYS, init, render, STEPS */
/* Versions mockup: several versions of the building in one SketchUp file. A throwaway planning page, not
   panel code. The drawing under each table stands in for the SketchUp window. */
var svg = Mockup.svg, esc = Mockup.esc;

var JOURNEYS = [
  { title: "Start", hint: "A file with no versions looks as it does today. <em>Use versions…</em> begins." },
  { title: "Switch", hint: "<em>Open the version name</em> under the tabs. Watch the drawing and the table change." },
  { title: "Outside", hint: "The user pressed Escape and left the version's Group. <em>Return to v1</em>." },
  { title: "Shared edit", hint: "Wall-01 is used by three versions. <em>Make a copy for this version</em>." },
  { title: "Manage", hint: "<em>Manage versions</em>: rename, reorder, lock, mark as existing, delete." }
];
var TABS = ["Climate", "Zones", "Programs", "Assemblies", "Window Types", "Mechanical", "Export"];

var S;
function init(journey) {
  var none = journey === 1;
  S = {
    tab: journey === 4 ? "Assemblies" : "Zones", view: journey === 5 ? "manage" : "tab",
    active: none ? null : "v1", outside: journey === 3, menu: false, dialog: null, copied: false, next: 3,
    versions: none ? [] : [
      { id: "ex", name: "Existing", existing: true, locked: true, zones: [["Level 1", 82.0], ["Level 2", 64.5]], win: .5 },
      { id: "v1", name: "v1-big-glazing", zones: [["Level 1", 82.0], ["Level 2", 64.5], ["Addition", 31.2]], win: 1, add: 1 },
      { id: "v2", name: "v2-small-glazing", zones: [["Level 1", 82.0], ["Level 2", 64.5], ["Addition", 31.2]], win: .6, add: 1 }
    ]
  };
}
function current() { return S.versions.find(function (v) { return v.id === S.active; }); }
function version(id) { return S.versions.find(function (v) { return v.id === id; }); }
function btn(label, act, opts) {
  opts = opts || {};
  return '<button type="button" data-act="' + act + '"' + (opts.v ? ' data-v="' + esc(opts.v) + '"' : "") +
    (opts.cls ? ' class="' + opts.cls + '"' : "") + (opts.pressed === undefined ? "" : ' aria-pressed="' + opts.pressed + '"') +
    (opts.tip ? ' data-tip="' + esc(opts.tip) + '" aria-label="' + esc(opts.tip) + '"' : "") +
    (opts.disabled ? " disabled" : "") + ">" + label + "</button>";
}
function marks(v) {
  return (v.existing ? '<span class="mk-badge">Existing</span>' : "") + (v.locked ? svg("lock", 14) : "");
}

function bar() {
  var v = current();
  if (!v) return "";
  var where = S.outside ? "You are outside this version. What you draw now belongs to every version." :
    v.locked ? "Locked. You can look and export, not edit." : "Drawing in this version";
  return '<div class="vb' + (S.outside ? " is-outside" : "") + '"><span class="vb-label">Version</span>' +
    btn(esc(v.name) + " " + svg("chev", 12), "menu", { cls: "vb-switch" }) + marks(v) +
    '<span class="vb-where">' + where + "</span>" +
    (S.outside ? btn("Return to " + esc(v.name), "return", { cls: "primary" }) : "") + "</div>";
}

function menu() {
  if (!S.menu) return "";
  var anchor = document.querySelector(".vb-switch"), box = anchor.getBoundingClientRect();
  return '<div class="mk-menu" role="group" aria-label="Versions" style="left:' + Math.max(12, Math.min(box.left, window.innerWidth - 336)) +
    "px;top:" + (box.bottom + window.scrollY + 6) + 'px">' +
    S.versions.map(function (v) {
      return btn('<span class="mk-grow">' + esc(v.name) + "</span>" + marks(v), "switch", { v: v.id, pressed: v.id === S.active });
    }).join("") + "<hr>" + btn(svg("duplicate", 16) + "Duplicate " + esc(current().name) + "…", "dup", { v: S.active }) +
    btn(svg("settings", 16) + "Manage versions", "manage") + "</div>";
}

/* A stand-in for the SketchUp window: the neighbour is shared by every version, the house is the active one. */
function drawing() {
  var v = current() || { win: .5, name: "" }, w = 26 * v.win, h = 30 * v.win;
  function pane(x, y) { return '<rect x="' + (x - w / 2) + '" y="' + (y - h / 2) + '" width="' + w + '" height="' + h + '" fill="#b8d2df" stroke="#2a211b"/>'; }
  function block(x, y, bw, bh, d, fill) {
    return '<g stroke="#2a211b" stroke-width="1.2"><path d="M' + x + " " + y + "h" + bw + "v" + bh + "h-" + bw + 'z" fill="' + fill + '"/>' +
      '<path d="M' + x + " " + y + "l" + d + " -" + d + "h" + bw + "l-" + d + " " + d + 'z" fill="#fff"/>' +
      '<path d="M' + (x + bw) + " " + y + "l" + d + " -" + d + "v" + bh + "l-" + d + " " + d + 'z" fill="#d5d8dc"/></g>';
  }
  var cap = S.outside ? "SketchUp window: at the Model root, outside every version" :
    v.name ? "SketchUp window: " + esc(v.name) + (v.locked ? " (locked)" : " open for editing") + ". Other versions are hidden" : "SketchUp window";
  return '<figure class="mk-view"><figcaption>' + cap + '</figcaption><svg viewBox="0 0 640 240" role="img" aria-label="' + cap + '">' +
    '<g opacity=".3">' + block(40, 100, 110, 110, 24, "#c7cbd0") + '<text x="95" y="160" text-anchor="middle" font-size="13">Neighbor</text></g>' +
    (S.outside ? '<g opacity=".5">' : "<g>") +
    (v.add ? block(440, 150, 100, 60, 24, "#f7f3ea") + pane(490, 182) : "") + block(260, 90, 180, 120, 24, "#f1eee8") +
    [305, 350, 395].map(function (x) { return pane(x, 125) + pane(x, 180); }).join("") + "</g></svg></figure>";
}

function zonesTab() {
  var v = current(), zones = v ? v.zones : [["Level 1", 82.0], ["Level 2", 64.5]];
  return '<div class="mk-head"><div class="phc-heading"><h1>Zones</h1></div>' +
    (v ? "" : btn("Use versions…", "setup")) + "</div>" +
    '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Name</th>' +
    "<th>Building Segment</th><th>Floor area [m²]</th></tr></thead><tbody>" +
    zones.map(function (z) {
      return '<tr class="tier-0"><td class="mk-name">' + z[0] + "</td><td>House</td><td>" + z[1].toFixed(1) + "</td></tr>";
    }).join("") + "</tbody></table></div>" + drawing();
}

function assembliesTab() {
  return '<div class="phc-heading"><h1>' + (S.copied ? "Wall-01 (v1-big-glazing)" : "Wall-01") + "</h1></div>" +
    (S.copied ? '<p class="mk-muted">Used in v1-big-glazing, on 6 Faces.</p>' :
      '<div class="mk-used">' + svg("alert", 16) + "<span>Used in 3 versions, the existing building included. An edit here changes all of them.</span>" +
      btn("Make a copy for this version", "copy") + "</div>") +
    '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Layer</th><th>Thickness [mm]</th></tr></thead><tbody>' +
    [["Cedar siding", 19], ["Wood fiber", S.copied ? 120 : 60], ["Cellulose", 140], ["Gypsum board", 13]].map(function (l) {
      return '<tr class="tier-0"><td class="mk-name">' + l[0] + "</td><td>" + l[1] + "</td></tr>";
    }).join("") + "</tbody></table></div>";
}

function exportTab() {
  var v = current();
  return '<div class="phc-heading"><h1>Export</h1></div><p>' + (v ? "Exports <b>" + esc(v.name) + "</b> only. Nothing from the other versions is included." :
    "Exports the building.") + "</p>" + btn("Export HBJSON…", "noop", { cls: "primary" });
}

function managePage() {
  return '<div class="mk-head"><div class="phc-heading"><h1>Versions</h1></div>' + btn("Duplicate " + esc(current().name) + "…", "dup", { v: S.active, cls: "primary" }) + "</div>" +
    '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Name</th><th>Zones</th><th>Copied from</th><th></th></tr></thead><tbody>' +
    S.versions.map(function (v, i) {
      return '<tr class="tier-0' + (v.id === S.active ? " is-current" : "") + '"><td class="mk-name">' + esc(v.name) + " " +
        (v.id === S.active ? '<span class="mk-badge is-active">Active</span> ' : "") + (v.existing ? '<span class="mk-badge">Existing</span>' : "") +
        "</td><td>" + v.zones.length + "</td><td>" + (v.from || (v.id === "ex" ? "—" : v.id === "v1" ? "Existing" : "v1-big-glazing")) +
        '</td><td class="mk-cell-tools">' +
        btn("↑", "up", { v: v.id, tip: "Move up", disabled: i === 0 }) + " " +
        btn(svg("lock", 14), "lock", { v: v.id, pressed: !!v.locked, tip: v.locked ? "Unlock" : "Lock" }) + " " +
        btn(svg("home", 14), "existing", { v: v.id, pressed: !!v.existing, tip: v.existing ? "Remove the existing mark" : "Mark as the existing building" }) + " " +
        btn(svg("pencil", 14), "rename", { v: v.id, tip: "Rename" }) + " " + btn(svg("del", 14), "del", { v: v.id, tip: "Delete" }) + "</td></tr>";
    }).join("") + "</tbody></table></div><p>" + btn("Back to Zones", "back") + "</p>";
}

function dialog() {
  var d = S.dialog, body = "", v = d && version(d.v);
  if (!d) return "";
  function field(label, value) { return '<label class="mk-field">' + label + '<input id="dlg" type="text" value="' + esc(value) + '"></label>'; }
  function actions(label, act, cls) {
    return '<div class="phc-dialog-actions">' + btn("Cancel", "cancel") + btn(label, act, { cls: cls || "primary" }) + "</div>";
  }
  if (d.kind === "setup") {
    body = "<h2>Use versions</h2><p>Your building becomes the first version. You can then duplicate it to try another design.</p>" +
      field("Name of this version", "Existing") + '<label class="mk-check"><input type="checkbox" id="mark-existing" checked> This is the existing building</label>' +
      '<p>Goes into the version:</p><ul class="mk-list"><li>2 Zones, 5 Spaces and their windows</li><li>1 ducting group</li></ul>' +
      '<p>Stays outside, shared by every version:</p><ul class="mk-list"><li>Neighbor (shading)</li></ul>' + actions("Create version", "do-setup");
  } else if (d.kind === "dup") {
    body = "<h2>Duplicate " + esc(v.name) + "</h2>" + field("Name", "v" + S.next + "-") +
      '<p class="mk-muted">Copies its Zones, Spaces, windows, pipes, ducts, shading and Building Segments. Assemblies, Window Types, Programs and equipment stay shared.</p>' +
      actions("Duplicate", "do-dup");
  } else if (d.kind === "rename") {
    body = "<h2>Rename version</h2>" + field("Name", v.name) + actions("Rename", "do-rename");
  } else if (d.kind === "del") {
    body = "<h2>Delete " + esc(v.name) + "?</h2><p>Its " + v.zones.length + " Zones and everything in them go, along with its Building Segments. Shared Assemblies, Window Types, Programs and equipment stay. Undo brings it back.</p>" +
      actions("Delete version", "do-del", "phc-action-delete");
  } else {
    body = "<h2>Lock " + esc(v.name) + "?</h2><p>Locking stops accidental edits to the existing building. You can unlock it at any time.</p>" +
      '<div class="phc-dialog-actions">' + btn("Not now", "cancel") + btn("Lock", "do-lock", { cls: "primary" }) + "</div>";
  }
  return '<div class="mk-backdrop"><div class="phc-dialog" role="dialog" aria-modal="true">' + body + "</div></div>";
}

function render() {
  Mockup.strip();
  document.getElementById("app-tabs").innerHTML = TABS.map(function (t) {
    var on = S.view === "tab" && t === S.tab;
    return '<button type="button" data-act="tab" data-v="' + t + '" class="' + (on ? "is-active" : "") + '" aria-pressed="' + on + '">' + t + "</button>";
  }).join("");
  document.getElementById("version-bar").innerHTML = bar();
  var pages = { Zones: zonesTab, Assemblies: assembliesTab, Export: exportTab };
  document.getElementById("pane").innerHTML = S.view === "manage" ? managePage() :
    (pages[S.tab] || function () { return '<div class="phc-heading"><h1>' + S.tab + '</h1></div><p class="mk-muted">Not drawn in this mockup.</p>'; })();
  document.getElementById("editing").textContent = "Editing: " + (!current() || S.outside || current().locked ? "Model" : current().name);
  document.getElementById("layer").innerHTML = menu() + dialog();
}

function activate(id) { S.active = id; S.outside = false; S.copied = false; }
var ACTS = {
  noop: function () {},
  tab: function (v) { S.tab = v; S.view = "tab"; },
  menu: function () { S.menu = !S.menu; },
  "switch": function (v) { activate(v); Mockup.notice("Now in " + esc(current().name) + "."); },
  "return": function () { S.outside = false; },
  manage: function () { S.view = "manage"; },
  back: function () { S.view = "tab"; S.tab = "Zones"; },
  setup: function () { S.dialog = { kind: "setup" }; },
  dup: function (v) { S.dialog = { kind: "dup", v: v }; },
  rename: function (v) { S.dialog = { kind: "rename", v: v }; },
  del: function (v) {
    if (S.versions.length === 1) return Mockup.notice("The last version cannot be deleted.");
    S.dialog = { kind: "del", v: v };
  },
  cancel: function () { S.dialog = null; },
  copy: function () { S.copied = true; Mockup.notice("Copied. 6 Faces in v1-big-glazing now use it. One Undo."); },
  lock: function (v) { version(v).locked = !version(v).locked; },
  existing: function (v) {
    var row = version(v), on = !row.existing;
    S.versions.forEach(function (o) { o.existing = false; });
    row.existing = on;
    if (on && !row.locked) S.dialog = { kind: "lock", v: v };
  },
  up: function (v) {
    var i = S.versions.findIndex(function (o) { return o.id === v; });
    S.versions.splice(i - 1, 0, S.versions.splice(i, 1)[0]);
  },
  "do-lock": function () { version(S.dialog.v).locked = true; S.dialog = null; },
  "do-setup": function () {
    var ex = document.getElementById("mark-existing").checked;
    S.versions = [{ id: "ex", name: document.getElementById("dlg").value.trim() || "Existing", existing: ex, zones: [["Level 1", 82.0], ["Level 2", 64.5]], win: .5 }];
    S.next = 1; S.dialog = null; activate("ex");
  },
  "do-dup": function () {
    var src = version(S.dialog.v), id = "n" + S.next, name = document.getElementById("dlg").value.trim();
    if (!name || S.versions.some(function (o) { return o.name === name; })) return Mockup.notice("Enter a name no other version has.");
    S.versions.push({ id: id, name: name, zones: src.zones.slice(), win: src.win, add: src.add, from: src.name });
    S.next += 1; S.dialog = null; activate(id); Mockup.notice("Duplicated. Now in " + esc(name) + ".");
  },
  "do-rename": function () { version(S.dialog.v).name = document.getElementById("dlg").value.trim() || version(S.dialog.v).name; S.dialog = null; },
  "do-del": function () {
    var id = S.dialog.v;
    S.versions = S.versions.filter(function (o) { return o.id !== id; });
    if (S.active === id) activate(S.versions[0].id);
    S.dialog = null;
  }
};
document.addEventListener("click", function (e) {
  var el = e.target.closest("[data-act]");
  if (e.target.closest("[data-mk]")) return;
  if (!el) { if (S.menu && !e.target.closest(".mk-menu")) { S.menu = false; render(); } return; }
  var act = el.getAttribute("data-act");
  if (act !== "menu") S.menu = false;
  ACTS[act](el.getAttribute("data-v"));
  render();
});
document.addEventListener("keydown", function (e) {
  if (e.key !== "Escape") return;
  if (S.dialog) S.dialog = null; else S.menu = false;
  render();
});

var STEPS = {
  menu: function () { S.menu = true; },
  setup: function () { ACTS.setup(); },
  existing: function () { activate("ex"); },
  v2: function () { activate("v2"); },
  dup: function () { ACTS.dup("v1"); },
  del: function () { ACTS.del("v2"); },
  copy: function () { S.copied = true; },
  "export": function () { S.tab = "Export"; }
};
