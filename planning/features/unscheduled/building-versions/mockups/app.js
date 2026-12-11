"use strict";
/* global Mockup */
/* exported JOURNEYS, init, render, STEPS */
/* Versions mockup: several versions of the building in one SketchUp file. A throwaway planning page, not
   panel code. The drawing under each table stands in for the SketchUp window. */
var svg = Mockup.svg, esc = Mockup.esc;

var JOURNEYS = [
  { title: "First Zone", hint: "A new file has no building yet. <em>Make Zone</em> creates it, as the first version." },
  { title: "Switch", hint: "<em>Open the version name</em> under the tabs. Watch the drawing and the table change." },
  { title: "At the root", hint: "The user pressed Escape and is at the Model root. <em>Make Zone</em> still lands in the version." },
  { title: "Shared type", hint: "Wall-01 is a Type, used by three versions. <em>Make a copy for this version</em>." },
  { title: "Equipment", hint: "Equipment belongs to the version. <em>Open the version name</em> and pick Existing." },
  { title: "Manage", hint: "<em>Manage versions</em>: rename, reorder, lock, mark as existing, delete." },
  { title: "Exploded", hint: "The version's Group was exploded in SketchUp. <em>Undo Explode</em> or <em>Rebuild</em> brings it back." },
  { title: "Segment settings", hint: "A Building Segment belongs to its version. <em>Open House's settings</em>, then pick Existing and open them again." }
];
var TABS = ["Climate", "Zones", "Programs", "Assemblies", "Window Types", "Mechanical", "Export"];

var S;
function init(journey) {
  var none = journey === 1;
  var old = [["Boiler", "Hot Water Heater", "Level 1, Level 2"], ["Bath fan", "Fan", "Level 2"]];
  var plant = [["ERV-1", "Ventilator", "Level 1, Level 2, Addition"], ["HPWH-1", "Hot Water Heater", "Level 1, Level 2, Addition"],
    ["HP-1", "Heat pump indoor unit", "Level 1"]];
  S = {
    tab: journey === 4 ? "Assemblies" : journey === 5 ? "Mechanical" : "Zones", view: journey === 6 ? "manage" : "tab",
    active: none ? null : "v1", outside: journey === 3, exploded: journey === 7, menu: false, dialog: null, copied: false, next: 3,
    versions: none ? [] : [
      { id: "ex", name: "Existing", existing: true, locked: true, zones: [["Level 1", 82.0], ["Level 2", 64.5]], win: .5, plant: old,
        seg: { status: "Complete", n50: "9.5", cooling: false, bedrooms: 3 } },
      { id: "v1", name: "v1-big-glazing", zones: [["Level 1", 82.0], ["Level 2", 64.5], ["Addition", 31.2]], win: 1, add: 1, plant: plant, from: "Existing" },
      { id: "v2", name: "v2-small-glazing", zones: [["Level 1", 82.0], ["Level 2", 64.5], ["Addition", 31.2]], win: .6, add: 1, plant: plant, from: "v1-big-glazing" }
    ]
  };
}
/* One Building Segment per version in this mockup. A copy keeps its source's settings until one is edited. */
var SEG = { status: "In planning", n50: "1.0", cooling: true, bedrooms: 4 };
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
  if (S.exploded) {
    return '<div class="vb is-lost">' + svg("alert", 16) + '<span class="vb-where"><b>' + esc(v.name) + "</b> was exploded in SketchUp. Its Building Segment, " +
      "2 Levels and " + v.plant.length + " equipment records went with its Group. Its Zones are loose at the Model root.</span>" +
      btn("Undo Explode", "undo-explode", { cls: "primary" }) + btn("Rebuild", "rebuild", { tip: "Group its Zones again and put its records back, without Undo" }) + "</div>";
  }
  var where = S.outside ? "At the Model root. A new Zone joins this version; shading marked here is shared by every version." :
    v.locked ? "Locked. You can look and export, not edit." : "Drawing in this version";
  return '<div class="vb' + (S.outside ? " is-root" : "") + '"><span class="vb-label">Version</span>' +
    btn(esc(v.name) + " " + svg("chev", 12), "menu", { cls: "vb-switch" }) + marks(v) +
    '<span class="vb-where">' + where + "</span>" +
    (S.outside ? btn("Open " + esc(v.name), "return") : "") + "</div>";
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
  var blank = !current(), v = current() || { win: .5, name: "" }, w = 26 * v.win, h = 30 * v.win;
  function pane(x, y) { return '<rect x="' + (x - w / 2) + '" y="' + (y - h / 2) + '" width="' + w + '" height="' + h + '" fill="#b8d2df" stroke="#2a211b"/>'; }
  function block(x, y, bw, bh, d, fill) {
    return '<g stroke="#2a211b" stroke-width="1.2"><path d="M' + x + " " + y + "h" + bw + "v" + bh + "h-" + bw + 'z" fill="' + fill + '"/>' +
      '<path d="M' + x + " " + y + "l" + d + " -" + d + "h" + bw + "l-" + d + " " + d + 'z" fill="#fff"/>' +
      '<path d="M' + (x + bw) + " " + y + "l" + d + " -" + d + "v" + bh + "l-" + d + " " + d + 'z" fill="#d5d8dc"/></g>';
  }
  var cap = blank ? "SketchUp window: loose geometry, no building yet" :
    S.exploded ? "SketchUp window: the Zones of " + esc(v.name) + ", loose at the Model root" :
    S.outside ? "SketchUp window: at the Model root. " + esc(v.name) + " is shown, closed" :
    "SketchUp window: " + esc(v.name) + (v.locked ? " (locked)" : " open for editing") +
      (S.versions.length > 1 ? ". Other versions are hidden and locked" : "");
  return '<figure class="mk-view"><figcaption>' + cap + '</figcaption><svg viewBox="0 0 640 240" role="img" aria-label="' + cap + '">' +
    '<g opacity=".3">' + block(40, 100, 110, 110, 24, "#c7cbd0") + '<text x="95" y="160" text-anchor="middle" font-size="13">Neighbor</text></g>' +
    (S.outside || blank || S.exploded ? '<g opacity=".5">' : "<g>") +
    (v.add ? block(440, 150, 100, 60, 24, "#f7f3ea") + pane(490, 182) : "") + block(260, 90, 180, 120, 24, "#f1eee8") +
    [305, 350, 395].map(function (x) { return pane(x, 125) + pane(x, 180); }).join("") + "</g></svg></figure>";
}

function zonesTab() {
  var v = current(), zones = v && !S.exploded ? v.zones : [];
  return '<div class="mk-head"><div class="phc-heading"><h1>Zones</h1></div>' +
    (!v || S.outside ? btn("Make Zone", "makezone", { tip: "Stands in for Make Zone on the selected Faces" }) : "") + "</div>" +
    (zones.length ? '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Name</th>' +
    "<th>Floor area [m²]</th></tr></thead><tbody>" +
    '<tr class="mk-seg"><td class="mk-name"><div class="phc-segment-line"><span class="phc-segment-name">House</span>' +
    btn(svg("settings", 14), "seg", { tip: "Building Segment settings" }) + "</div></td><td>" +
    zones.reduce(function (sum, z) { return sum + z[1]; }, 0).toFixed(1) + "</td></tr>" +
    zones.map(function (z) {
      return '<tr class="tier-1"><td class="mk-name">' + z[0] + "</td><td>" + z[1].toFixed(1) + "</td></tr>";
    }).join("") + "</tbody></table></div>" :
    '<p class="mk-muted">' + (S.exploded ? "No Zones are in a version." : "No Zones yet. Select Faces in SketchUp, then Make Zone.") + "</p>") + drawing();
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

function mechanicalTab() {
  var v = current(), others = S.versions.filter(function (o) { return o.id !== S.active; }).map(function (o) { return esc(o.name); });
  if (!v) return '<div class="phc-heading"><h1>Mechanical</h1></div><p class="mk-muted">Equipment belongs to a building. Make the first Zone to begin.</p>';
  return '<div class="mk-head"><div class="phc-heading"><h1>Mechanical</h1></div>' + btn("+ New Ventilator", "noop", { cls: "primary", disabled: !!v.locked }) + "</div>" +
    '<p class="mk-muted">Equipment of <b>' + esc(v.name) + "</b>." + (others.length ? " " + others.join(" and ") + (others.length > 1 ? " have" : " has") + " their own." : "") + "</p>" +
    '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Tag</th><th>Kind</th><th>Serves</th></tr></thead><tbody>' +
    v.plant.map(function (e) {
      return '<tr class="tier-0"><td class="mk-name">' + e[0] + "</td><td>" + e[1] + "</td><td>" + e[2] + "</td></tr>";
    }).join("") + "</tbody></table></div>";
}

function exportTab() {
  var v = current();
  if (!v) return '<div class="phc-heading"><h1>Export</h1></div><p class="mk-muted">Nothing to export yet.</p>';
  return '<div class="phc-heading"><h1>Export</h1></div><p>Exports <b>' + esc(v.name) + "</b> only" +
    (S.versions.length > 1 ? ". Nothing from the other versions is included" : "") + '.</p><p class="mk-muted">File: house-' + esc(v.name) + ".hbjson</p>" +
    btn("Export HBJSON…", "noop", { cls: "primary" });
}

function managePage() {
  return '<div class="mk-head"><div class="phc-heading"><h1>Versions</h1></div>' + btn("Duplicate " + esc(current().name) + "…", "dup", { v: S.active, cls: "primary" }) + "</div>" +
    '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Name</th><th>Zones</th><th>Copied from</th><th></th></tr></thead><tbody>' +
    S.versions.map(function (v, i) {
      return '<tr class="tier-0' + (v.id === S.active ? " is-current" : "") + '"><td class="mk-name">' + esc(v.name) + " " +
        (v.id === S.active ? '<span class="mk-badge is-active">Active</span> ' : "") + (v.existing ? '<span class="mk-badge">Existing</span>' : "") +
        "</td><td>" + v.zones.length + "</td><td>" + (v.from || "—") +
        '</td><td class="mk-cell-tools">' +
        btn("↑", "up", { v: v.id, tip: "Move up", disabled: i === 0 }) + " " +
        btn(svg("lock", 14), "lock", { v: v.id, pressed: !!v.locked, tip: v.locked ? "Unlock" : "Lock" }) + " " +
        btn(svg("home", 14), "existing", { v: v.id, pressed: !!v.existing, tip: v.existing ? "Remove the existing mark" : "Mark as the existing building" }) + " " +
        btn(svg("pencil", 14), "rename", { v: v.id, tip: "Rename" }) + " " + btn(svg("del", 14), "del", { v: v.id, tip: "Delete" }) + "</td></tr>";
    }).join("") + "</tbody></table></div><p>" + btn("Back to Zones", "back") + "</p>";
}

/* The Building Segment settings dialog, with the sections the panel has today. It edits the Segment of the
   active version only; a Locked version shows it read-only. */
function segmentDialog() {
  var v = current(), seg = v.seg || SEG, off = v.locked ? " disabled" : "";
  var others = S.versions.filter(function (o) { return o.id !== v.id; }).map(function (o) { return esc(o.name); });
  function row(label, control) {
    return '<div class="phc-segment-settings-row"><span class="phc-segment-settings-label">' + label + "</span>" + control + "</div>";
  }
  function part(title, rows) { return '<div class="phc-segment-settings-section"><h3>' + title + "</h3>" + rows + "</div>"; }
  function text(label, value) { return row(label, '<input type="text" aria-label="' + label + '" value="' + esc(value) + '"' + off + ">"); }
  function pick(label, value) { return row(label, '<select aria-label="' + label + '"' + off + "><option>" + value + "</option></select>"); }
  function check(label, on, words) {
    return row(label, '<label class="phc-segment-joins"><input type="checkbox" aria-label="' + label + '"' + (on ? " checked" : "") + off + "><span>" + words + "</span></label>");
  }
  return '<div class="mk-backdrop"><div class="phc-dialog phc-form-dialog phc-segment-settings-dialog" role="dialog" aria-modal="true">' +
    "<h2>Building Segment settings</h2>" +
    '<p class="mk-muted">House in <b>' + esc(v.name) + "</b>." + (others.length ? " " + others.join(" and ") +
      (others.length > 1 ? " each have" : " has") + " a House of " + (others.length > 1 ? "their" : "its") + " own, with its own settings." : "") + "</p>" +
    '<div class="phc-segment-settings-body"><fieldset class="phc-segment-settings-fields">' +
    part("General", text("Name", "House") + text("Colour", "#C8500E") +
      check("New Zones join this Segment", true, "To change it, make another Segment the default.") + row("Zones", "<span>" + v.zones.length + "</span>")) +
    part("Occupancy", check("Single dwelling", true, "One household lives in this Segment.") + text("Bedrooms in House", String(seg.bedrooms)) +
      pick("Equipment Set", "Model default") + row("Dwelling units", "<span>1</span>")) +
    part("Phius certification", pick("Certification program", "Phius 2021 CORE") + pick("Building status", seg.status) + pick("Building type", "Retrofit")) +
    part("Airtightness", row("Test result", '<span><select aria-label="Test result basis"' + off + '><option>n50</option></select> ' +
      '<input type="text" size="6" aria-label="Test result" value="' + seg.n50 + '"' + off + "> 1/h</span>")) +
    part("Comfort", row("Heating set point", "<span>20 °C</span>") + row("Cooling set point", "<span>25 °C</span>")) +
    part("Mechanical", check("Mechanical cooling", seg.cooling, "The building has mechanical cooling.") + pick("Summer bypass", "Always")) +
    "</fieldset></div>" +
    '<div class="phc-form-status" role="alert">' + (v.locked ? esc(v.name) + " is Locked. Unlock it in Manage versions to change these settings." : "") + "</div>" +
    '<div class="phc-dialog-actions">' + (v.locked ? btn("Close", "cancel") : btn("Cancel", "cancel") + btn("Save", "save-seg", { cls: "primary" })) + "</div></div></div>";
}

function dialog() {
  var d = S.dialog, body = "", v = d && version(d.v);
  if (!d) return "";
  if (d.kind === "seg") return segmentDialog();
  function field(label, value) { return '<label class="mk-field">' + label + '<input id="dlg" type="text" value="' + esc(value) + '"></label>'; }
  function actions(label, act, cls) {
    return '<div class="phc-dialog-actions">' + btn("Cancel", "cancel") + btn(label, act, { cls: cls || "primary" }) + "</div>";
  }
  if (d.kind === "dup") {
    body = "<h2>Duplicate " + esc(v.name) + "</h2>" + field("Name", "v" + S.next + "-") +
      '<p class="mk-muted">Copies the whole building: its Zones, Spaces, windows, pipes, ducts and shading, with its Building Segments, Levels, Dwellings and equipment. ' +
      "Assemblies, Window Types and Programs stay shared.</p>" +
      actions("Duplicate", "do-dup");
  } else if (d.kind === "rename") {
    body = "<h2>Rename version</h2>" + field("Name", v.name) + actions("Rename", "do-rename");
  } else if (d.kind === "del") {
    body = "<h2>Delete " + esc(v.name) + "?</h2><p>Its " + v.zones.length + " Zones and everything in them go, along with its Building Segments, Levels, Dwellings and " + v.plant.length + " equipment records. Shared Assemblies, Window Types and Programs stay. Undo brings it back.</p>" +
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
  var pages = { Zones: zonesTab, Assemblies: assembliesTab, Mechanical: mechanicalTab, Export: exportTab };
  document.getElementById("pane").innerHTML = S.view === "manage" ? managePage() :
    (pages[S.tab] || function () { return '<div class="phc-heading"><h1>' + S.tab + '</h1></div><p class="mk-muted">Not drawn in this mockup.</p>'; })();
  document.getElementById("editing").textContent = "Editing: " + (!current() || S.outside || S.exploded || current().locked ? "Model" : current().name);
  document.getElementById("layer").innerHTML = menu() + dialog();
}

function activate(id) { S.active = id; S.outside = false; S.exploded = false; S.copied = false; }
var ACTS = {
  noop: function () {},
  tab: function (v) { S.tab = v; S.view = "tab"; },
  menu: function () { S.menu = !S.menu; },
  "switch": function (v) { activate(v); Mockup.notice("Now in " + esc(current().name) + "."); },
  "return": function () { S.outside = false; },
  manage: function () { S.view = "manage"; },
  back: function () { S.view = "tab"; S.tab = "Zones"; },
  makezone: function () {
    if (!current()) {
      S.versions = [{ id: "b1", name: "Building", zones: [["Level 1", 82.0]], win: .5, plant: [] }];
      S.next = 2; activate("b1"); S.outside = true;
      return Mockup.notice("Zone “Level 1” made. Your building is the Group “Building”, the first version.");
    }
    var taken = current().zones.some(function (z) { return z[0] === "Level 3"; });
    current().zones.push([taken ? "Zone " + (current().zones.length + 1) : "Level 3", 58.0]);
    Mockup.notice("Zone “" + current().zones[current().zones.length - 1][0] + "” added to " + esc(current().name) + ".");
  },
  rebuild: function () { S.exploded = false; Mockup.notice("Rebuilt " + esc(current().name) + " from its records. One Undo."); },
  "undo-explode": function () { S.exploded = false; Mockup.notice("Restored " + esc(current().name) + " with its records."); },
  dup: function (v) { S.dialog = { kind: "dup", v: v }; },
  rename: function (v) { S.dialog = { kind: "rename", v: v }; },
  del: function (v) {
    if (S.versions.length === 1) return Mockup.notice("The last version cannot be deleted.");
    S.dialog = { kind: "del", v: v };
  },
  cancel: function () { S.dialog = null; },
  seg: function () { S.dialog = { kind: "seg" }; },
  "save-seg": function () { S.dialog = null; Mockup.notice("House settings saved in " + esc(current().name) + "."); },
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
  "do-dup": function () {
    var src = version(S.dialog.v), id = "n" + S.next, name = document.getElementById("dlg").value.trim();
    if (!name || S.versions.some(function (o) { return o.name === name; })) return Mockup.notice("Enter a name no other version has.");
    S.versions.push({ id: id, name: name, zones: src.zones.slice(), win: src.win, add: src.add, plant: src.plant.slice(), from: src.name });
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
  first: function () { ACTS.makezone(); },
  seg: function () { ACTS.seg(); },
  zone: function () { ACTS.makezone(); },
  undo: function () { ACTS["undo-explode"](); },
  existing: function () { activate("ex"); },
  v2: function () { activate("v2"); },
  dup: function () { ACTS.dup("v1"); },
  del: function () { ACTS.del("v2"); },
  copy: function () { S.copied = true; },
  "export": function () { S.tab = "Export"; }
};
