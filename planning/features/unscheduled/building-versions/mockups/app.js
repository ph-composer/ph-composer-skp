"use strict";
/* global Mockup */
/* exported JOURNEYS, init, render, STEPS */
/* Versions mockup: several versions of the building in one SketchUp file. A throwaway planning page, not
   panel code. The drawing under each table stands in for the SketchUp window. */
var svg = Mockup.svg, esc = Mockup.esc;

var JOURNEYS = [
  { title: "First Zone", hint: "A new file has no building yet. <em>Make Zone</em> creates it, as the first version." },
  { title: "Switch", hint: "<em>Open the version name</em> and pick another. Watch the Version row, the table and the drawing. Then try it from Assemblies, which is shared." },
  { title: "At the root", hint: "The user pressed Escape and is at the Model root. <em>Make Zone</em> still lands in the version." },
  { title: "Shared type", hint: "Wall-01 is used by three versions, and Existing is Locked, so it is read-only. <em>Make a copy for v1-big-glazing</em>, or unlock Existing in Manage versions and come back." },
  { title: "Equipment", hint: "Equipment belongs to the version; heat pump models are shared. <em>Open the version name</em> and pick Existing, then try the other sub-tabs." },
  { title: "Manage", hint: "<em>Manage versions</em>: rename in the row, reorder, lock, mark as existing, delete. Try to delete Existing while it is Locked." },
  { title: "Exploded", hint: "The version's Group was exploded in SketchUp. <em>Undo Explode</em> or <em>Rebuild</em> brings it back. <em>Other versions</em> leaves it unrecovered." },
  { title: "Segment settings", hint: "A Building Segment belongs to its version. <em>Open House's settings</em>, then pick Existing and open them again." },
  { title: "Zones outside", hint: "Two Zones were pasted at the Model root. Nothing moves by itself: <em>Move into v1-big-glazing</em>. Then see <a href=\"?journey=9&do=old\" style=\"color:#ffd66b\">a file made before versions</a>, with no building yet." },
  { title: "Native copy", hint: "At the Model root the user Option-Moves the Building Group. <em>Copy the Building Group</em> stands in for it. Read the line, then open the version name." }
];
/* The real panel's nine tabs in two rows (BV-39). PROJECT tabs hold what every version shares and sit in the
   tab bar; VERSION tabs hold one version's building and sit in the Version row under it. */
var PROJECT = ["Climate", "Programs", "Assemblies", "Window Types", "Thermal Bridges", "Library"];
var VERSION = ["Zones", "Mechanical", "Export"];
var UNITS = "SI";
var ABOUT = "A version is one complete building in this file: the existing building and its retrofit, or design options. " +
  "One version is active at a time. Zones, Mechanical and Export show the active version. The tabs in the row above are shared by every version.";
/* The real sub-tabs. PER_VERSION names the sub-tab of a shared tab that lists one version's objects. */
var SUBS = { Zones: ["Geometry", "Spaces", "Programs"], Programs: ["Programs", "Schedules", "Equipment Sets"],
  "Window Types": ["Types", "U-Values", "Schedule"], "Thermal Bridges": ["Types", "Schedule"],
  Mechanical: ["Ventilation", "Heat Pumps", "Hot Water", "Pumps", "Fans", "Electric Heating"] };
var PER_VERSION = { "Window Types": "Schedule", "Thermal Bridges": "Schedule" };
var MECH = { Ventilation: ["Ventilator", "Ventilators", "Ventilator"], "Heat Pumps": ["Heat pump indoor unit", "heat pump units", "Indoor Unit"],
  "Hot Water": ["Hot Water Heater", "Hot Water Heaters", "Hot Water Heater"], Pumps: ["Pump", "pumps", "Pump"], Fans: ["Fan", "fans", "Fan"],
  "Electric Heating": ["Electric heater", "electric heaters", "Electric Heater"] };
var FEEDBACK = '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>';

var S;
function init(journey) {
  var none = journey === 1;
  var old = [["Boiler", "Hot Water Heater", "Level 1, Level 2"], ["Bath fan", "Fan", "Level 2"]];
  var plant = [["ERV-1", "Ventilator", "Level 1, Level 2, Addition"], ["HPWH-1", "Hot Water Heater", "Level 1, Level 2, Addition"],
    ["HP-1", "Heat pump indoor unit", "Level 1"]];
  S = {
    tab: journey === 4 ? "Assemblies" : journey === 5 ? "Mechanical" : "Zones", view: journey === 6 ? "manage" : "tab",
    sub: journey === 5 ? { Mechanical: "Heat Pumps" } : {},
    journey: journey, active: none ? null : "v1", outside: journey === 3 || journey === 10, exploded: journey === 7,
    loose: journey === 9 ? [["Garage", 38.0], ["Porch", 12.4]] : [], menu: false, dialog: null, copied: false, next: 3,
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
function sub(tab) { return S.sub[tab] || (SUBS[tab] || [])[0]; }
function live() { return current() && !S.exploded; }
function subtabs(tab) {
  return '<div class="phc-subtabs" role="tablist" aria-label="' + tab + '">' + SUBS[tab].map(function (name) {
    return '<button type="button" role="tab" data-act="sub" data-v="' + name + '" aria-selected="' + (name === sub(tab)) + '">' + name +
      (PER_VERSION[tab] === name && live() ? ' <span class="mk-badge mk-vchip">' + esc(current().name) + "</span>" : "") + "</button>";
  }).join("") + "</div>";
}
function none() { return current() ? "No version is active." : "No building yet. Make the first Zone to begin."; }
function marks(v) {
  return (v.existing ? '<span class="mk-badge">Existing</span>' : "") + (v.locked ? svg("lock", 14) : "");
}

/* Zones at the Model root, outside every version (BV-35). Nothing moves until the user asks. */
function looseRow() {
  var v = current(), n = S.loose.length;
  if (!n || S.exploded) return "";
  return '<div class="vb is-lost">' + svg("alert", 16) + '<span class="vb-where">' + (n === 1 ? "1 Zone is" : n + " Zones are") +
    (v ? " outside the building" : " outside a building") + " and " + (n === 1 ? "is" : "are") + " not listed or exported." +
    (v && v.locked ? " " + esc(v.name) + " is Locked, so nothing can be moved into it." : "") + "</span>" +
    (!v ? btn("Group them as the building", "adopt", { cls: "primary" }) : v.locked ? "" : btn("Move into " + esc(v.name), "adopt", { cls: "primary" })) + "</div>";
}

function tabBtn(t) {
  return '<button type="button" data-act="tab" data-v="' + t + '" aria-pressed="' + (S.view === "tab" && t === S.tab) + '">' + t + "</button>";
}
/* The version's name, as the control that opens the list. A lost version has no list here: the notice has it. */
function versionSwitch() {
  var v = current();
  if (!v) return '<span class="vg-none">No building yet</span>';
  if (S.exploded) return '<span class="vg-lost">' + svg("alert", 14) + esc(v.name) + "</span>";
  return btn(esc(v.name) + " " + svg("chev", 12), "menu", { cls: "vb-switch" }) + marks(v);
}
/* The Version row's lead: the label and its hint, the name, then the tabs that belong to the version. */
function versionGroup() {
  return '<div class="vg' + (S.exploded ? " is-lost" : "") + '"><span class="vb-label">Version</span>' +
    btn(svg("info", 14), "noop", { cls: "phc-icon-button vb-info", tip: ABOUT }) + versionSwitch() +
    '<span class="vg-tabs phc-tabs">' + VERSION.map(tabBtn).join("") + "</span></div>";
}
function header() {
  return '<span class="phc-app-mark" aria-hidden="true"></span><nav class="phc-tabs" aria-label="Sections">' +
    PROJECT.map(tabBtn).join("") + "</nav>" +
    '<div class="phc-app-tools"><div class="phc-unit-toggle" role="group" aria-label="Display units">' +
    ["IP", "SI"].map(function (u) { return '<button type="button" data-act="units" data-v="' + u + '" aria-pressed="' + (UNITS === u) + '">' + u + "</button>"; }).join("") +
    '</div><button type="button" class="phc-icon-button" data-act="noop" data-tip="Send feedback" aria-label="Send feedback">' + FEEDBACK + "</button>" +
    '<button type="button" class="phc-icon-button" data-act="noop" data-tip="Setup" aria-label="Setup">' + svg("settings", 18) + "</button></div>";
}
function lostRow(v) {
  return '<div class="vb is-lost">' + svg("alert", 16) + '<span class="vb-where"><b>' + esc(v.name) + "</b> was exploded in SketchUp. Its Building Segment, " +
    "2 Levels and " + v.plant.length + " equipment records went with its Group. Its Zones are loose at the Model root.</span>" +
    btn("Undo Explode", "undo-explode", { cls: "primary" }) + btn("Rebuild", "rebuild", { tip: "Group its Zones again and put its records back, without Undo" }) +
    (S.versions.length > 1 ? btn("Other versions " + svg("chev", 12), "menu", { cls: "vb-switch" }) : "") + "</div>";
}
/* Something PH-Composer did by itself, said in a line that stays until the next action (BV-37's native copy). */
function noteRow() {
  return S.note ? '<div class="vb is-note">' + svg("info", 16) + '<span class="vb-where">' + S.note.text + "</span>" +
    btn("Switch to it", "switch", { v: S.note.to }) + "</div>" : "";
}
/* The Version row, on every tab, then any notice: a lost version, or Zones outside the building. */
function bar() {
  var v = current(), row = '<div class="vb vrow' + (v && S.outside && !S.exploded ? " is-root" : "") + '" id="vrow">' + versionGroup();
  if (!v) return row + "</div>" + looseRow();
  if (S.exploded) return row + "</div>" + lostRow(v);
  var where = S.outside ? "At the Model root. A new Zone joins this version; shading marked here is shared by every version." :
    v.locked ? "Locked. You can look and export, not edit." : "Drawing in this version";
  return row + '<span class="vb-status"><span class="vb-where">' + where + "</span>" + (S.outside ? btn("Open " + esc(v.name), "return") : "") + "</span></div>" + noteRow() + looseRow();
}

function menu() {
  if (!S.menu) return "";
  var anchor = document.querySelector(".vb-switch"), box = anchor.getBoundingClientRect();
  return '<div class="mk-menu" role="group" aria-label="Versions" style="left:' + Math.max(12, Math.min(box.left, window.innerWidth - 336)) +
    "px;top:" + (box.bottom + window.scrollY + 6) + 'px">' +
    S.versions.filter(function (v) { return !S.exploded || v.id !== S.active; }).map(function (v) {
      return btn('<span class="mk-grow">' + esc(v.name) + "</span>" + marks(v), S.exploded ? "leave" : "switch",
        { v: v.id, pressed: S.exploded ? undefined : v.id === S.active });
    }).join("") + (S.exploded ? "" : "<hr>" + btn(svg("duplicate", 16) + "Duplicate " + esc(current().name) + "…", "dup", { v: S.active }) +
    btn(svg("settings", 16) + "Manage versions", "manage")) + "</div>";
}

/* The building's bounding box in the stand-in drawing, set a little outside it: four front corners, four back.
   At the root (and for a Locked version, which is never opened) PH-Composer's overlay marks the corners with
   ticks and names the version (BV-43). Inside the version SketchUp draws its own dotted edit box. */
function container(v, open) {
  var x0 = 250, x1 = (v.add ? 540 : 440) + 10, y0 = 80, y1 = 220, d = 32, t = 13, k = 9;
  var front = [[x0, y0, 1, 1], [x1, y0, -1, 1], [x0, y1, 1, -1], [x1, y1, -1, -1]];
  if (open) {
    return '<g fill="none" stroke="#5b6168" stroke-width=".9" stroke-dasharray="2 3"><path d="M' + x0 + " " + y0 + "H" + x1 + "V" + y1 + "H" + x0 + "Z M" +
      (x0 + d) + " " + (y0 - d) + "H" + (x1 + d) + "V" + (y1 - d) + "H" + (x0 + d) + "Z" +
      front.map(function (c) { return " M" + c[0] + " " + c[1] + "l" + d + " -" + d; }).join("") + '"/></g>';
  }
  function tick(x, y, sx, sy, back) {
    return "M" + (x + sx * t) + " " + y + "H" + x + "V" + (y + sy * t) + " M" + x + " " + y + "l" + (back ? -k : k) + " " + (back ? k : -k);
  }
  return '<g class="mk-ticks"><path fill="none" stroke="#2a211b" stroke-width="1.8" stroke-linecap="round" d="' +
    front.map(function (c) { return tick(c[0], c[1], c[2], c[3], false) + " " + tick(c[0] + d, c[1] - d, c[2], c[3], true); }).join(" ") + '"/>' +
    '<text x="' + (x0 + d + 4) + '" y="' + (y0 - d - 7) + '" font-size="12" font-weight="600" fill="#2a211b">' + esc(v.name) + (v.locked ? " · Locked" : "") + "</text></g>";
}

/* A stand-in for the SketchUp window: the neighbour is shared by every version, the house is the active one. */
function drawing() {
  var blank = !current(), v = current() || { win: .5, name: "", add: S.loose.length > 2 ? 1 : 0 }, w = 26 * v.win, h = 30 * v.win;
  function pane(x, y) { return '<rect x="' + (x - w / 2) + '" y="' + (y - h / 2) + '" width="' + w + '" height="' + h + '" fill="#b8d2df" stroke="#2a211b"/>'; }
  function block(x, y, bw, bh, d, fill) {
    return '<g stroke="#2a211b" stroke-width="1.2"><path d="M' + x + " " + y + "h" + bw + "v" + bh + "h-" + bw + 'z" fill="' + fill + '"/>' +
      '<path d="M' + x + " " + y + "l" + d + " -" + d + "h" + bw + "l-" + d + " " + d + 'z" fill="#fff"/>' +
      '<path d="M' + (x + bw) + " " + y + "l" + d + " -" + d + "v" + bh + "l-" + d + " " + d + 'z" fill="#d5d8dc"/></g>';
  }
  var stray = S.journey === 9 && !blank && S.loose.length;
  var cap = blank && S.loose.length ? "SketchUp window: " + S.loose.length + " Zones at the Model root, in no building" :
    blank ? "SketchUp window: loose geometry, no building yet" :
    S.exploded ? "SketchUp window: the Zones of " + esc(v.name) + ", loose at the Model root" :
    S.outside ? "SketchUp window: at the Model root. Corner ticks and the name mark " + esc(v.name) + ", which is closed" :
    "SketchUp window: " + esc(v.name) + (v.locked ? " (locked)" : " open for editing") +
      (S.versions.length > 1 ? ". Other versions are hidden and locked" : "");
  if (stray) cap += ". " + S.loose.length + " Zones are outside it";
  return '<figure class="mk-view"><figcaption>' + cap + '</figcaption><svg viewBox="0 0 640 240" role="img" aria-label="' + cap + '">' +
    '<g opacity=".3">' + block(40, 100, 110, 110, 24, "#c7cbd0") + '<text x="95" y="160" text-anchor="middle" font-size="13">Neighbor</text></g>' +
    (blank || S.exploded ? '<g opacity=".5">' : "<g>") +
    (v.add ? block(440, 150, 100, 60, 24, "#f7f3ea") + pane(490, 182) : "") + block(260, 90, 180, 120, 24, "#f1eee8") +
    [305, 350, 395].map(function (x) { return pane(x, 125) + pane(x, 180); }).join("") + "</g>" +
    (live() ? container(v, !S.outside && !v.locked) : "") +
    (stray ? '<g stroke-dasharray="4 3">' + block(590, 160, 34, 50, 14, "#fff") + '</g><text x="614" y="228" text-anchor="middle" font-size="12">outside</text>' : "") +
    "</svg></figure>";
}

function zonesTab() {
  var v = current(), zones = v && !S.exploded ? v.zones : [];
  return '<div class="mk-head"><div class="phc-heading"><h1>Zones</h1></div>' +
    "<span>" + (S.journey === 10 && S.outside ? btn("Copy the Building Group", "nativecopy", { tip: "Stands in for Option-Move, or Copy and Paste, of the Building Group in SketchUp" }) + " " : "") +
    (S.exploded ? '<span class="mk-muted mk-reason">Take Undo or Rebuild, or pick a version, before making a Zone.</span> ' + btn("Make Zone", "noop", { disabled: true }) : "") +
    (!v || S.outside ? btn("Make Zone", "makezone", { tip: "Stands in for Make Zone on the selected Faces" }) : "") + "</span></div>" + subtabs("Zones") +
    (sub("Zones") !== "Geometry" ? '<p class="mk-muted">Not drawn in this mockup.</p>' : zones.length ? '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Name</th>' +
    "<th>Floor area [m²]</th></tr></thead><tbody>" +
    '<tr class="mk-seg"><td class="mk-name"><div class="phc-segment-line"><span class="phc-segment-name">House</span>' +
    btn(svg("settings", 14), "seg", { tip: "Building Segment settings" }) + "</div></td><td>" +
    zones.reduce(function (sum, z) { return sum + z[1]; }, 0).toFixed(1) + "</td></tr>" +
    zones.map(function (z) {
      return '<tr class="tier-1"><td class="mk-name">' + z[0] + "</td><td>" + z[1].toFixed(1) + "</td></tr>";
    }).join("") + "</tbody></table></div>" :
    '<p class="mk-muted">' + (S.exploded ? "No version is active." : S.loose.length ? "No Zones are in a building yet." : "No Zones yet. Select Faces in SketchUp, then Make Zone.") + "</p>") + drawing();
}

function names(list) {
  var n = list.map(function (o) { return "<b>" + esc(o.name) + "</b>"; });
  return n.length < 3 ? n.join(" and ") : n.slice(0, -1).join(", ") + " and " + n[n.length - 1];
}
/* A shared Type's page. A Type that a Locked version uses is read-only (BV-45): the page names the version that
   holds it and offers a copy for the active version, or the way to unlock. Sharing with nothing Locked is a
   plain caution with the same copy. In this mockup every version uses Wall-01 until a copy is made. */
function assembliesTab() {
  var v = live() ? current() : null, mine = v && S.copied;
  var users = S.versions.filter(function (o) { return !(S.exploded && o.id === S.active); });
  var locked = mine ? [] : users.filter(function (o) { return o.locked; });
  var others = users.filter(function (o) { return !v || o.id !== v.id; });
  var copy = v && !v.locked ? btn("Make a copy for " + esc(v.name), "copy", { cls: "primary" }) : "";
  var unlock = locked.length ? btn("Unlock in Manage versions", "manage") : "";
  var note = mine ? '<p class="mk-muted">Used only in ' + esc(v.name) + ", on 6 Faces. A copy of Wall-01, with the same layers until you change one.</p>" :
    locked.length ? '<div class="mk-used is-locked">' + svg("lock", 16) + "<span>" +
      (v && v.locked ? names([v]) + " is Locked, so the Assemblies it uses cannot be changed." :
        names(locked) + (locked.length > 1 ? " use" : " uses") + " this Assembly and " + (locked.length > 1 ? "are" : "is") + " Locked, so it cannot be changed here." +
        (copy ? " To change it in " + esc(v.name) + " only, make a copy." : "")) + "</span>" + copy + unlock + "</div>" :
    others.length ? '<div class="mk-used">' + svg("alert", 16) + "<span>Also used in " + names(others) + ". An edit here changes " +
      (others.length === 1 ? "both" : "all " + (others.length + 1)) + " versions.</span>" + copy + "</div>" : "";
  return '<div class="mk-head"><div class="phc-heading"><h1>' + (mine ? "Wall-01 (" + esc(v.name) + ")" : "Wall-01") + "</h1></div>" +
    (locked.length ? '<span class="mk-badge">' + "Read-only</span>" : "") + "</div>" + note +
    '<div class="phc-table-mount' + (locked.length ? " is-readonly" : "") + '"><table class="phc-table"><thead><tr><th class="mk-name">Layer</th><th>Thickness [mm]</th></tr></thead><tbody>' +
    [["Cedar siding", 19], ["Wood fiber", 60], ["Cellulose", 140], ["Gypsum board", 13]].map(function (l) {
      return '<tr class="tier-0"><td class="mk-name">' + l[0] + "</td><td>" + l[1] + "</td></tr>";
    }).join("") + "</tbody></table></div>";
}

function mechanicalTab() {
  var v = current(), system = sub("Mechanical"), kind = MECH[system], rows = live() ? v.plant.filter(function (e) { return e[1] === kind[0]; }) : [];
  return '<div class="mk-head"><div class="phc-heading"><h1>Mechanical</h1></div>' +
    (live() ? btn("+ New " + kind[2], "noop", { cls: "primary", disabled: !!v.locked }) : "") + "</div>" + subtabs("Mechanical") +
    (!live() ? '<p class="mk-muted">' + (v ? "No version is active." : "Equipment belongs to a building. Make the first Zone to begin.") + "</p>" :
    !rows.length ? '<p class="mk-muted">No ' + kind[1] + " in <b>" + esc(v.name) + "</b>.</p>" :
    '<p class="mk-muted">Equipment of <b>' + esc(v.name) + "</b>. Every version has its own.</p>" +
    '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Tag</th><th>Kind</th><th>Serves</th></tr></thead><tbody>' +
    rows.map(function (e) {
      return '<tr class="tier-0"><td class="mk-name">' + e[0] + "</td><td>" + (system === "Heat Pumps" ? "Indoor unit, model HP wall unit" : e[1]) + "</td><td>" + e[2] + "</td></tr>";
    }).join("") + "</tbody></table></div>") + (system === "Heat Pumps" ? modelsTable() : "");
}
/* A shared tab with one sub-tab that lists the active version's objects: placed windows, thermal-bridge Edges. */
function scheduleTab(tab, cols, rowsOf) {
  var v = current(), mine = PER_VERSION[tab] === sub(tab);
  return '<div class="phc-heading"><h1>' + tab + "</h1></div>" + subtabs(tab) +
    (!mine ? '<p class="mk-muted">Not drawn in this mockup. ' + tab + " are shared by every version.</p>" :
    !live() ? '<p class="mk-muted">' + none() + "</p>" :
    '<p class="mk-muted">In <b>' + esc(v.name) + "</b>. Every version has its own.</p>" +
    '<div class="phc-table-mount"><table class="phc-table"><thead><tr>' + cols.map(function (c, i) { return "<th" + (i ? "" : ' class="mk-name"') + ">" + c + "</th>"; }).join("") +
    "</tr></thead><tbody>" + rowsOf(v).map(function (r) {
      return '<tr class="tier-0">' + r.map(function (c, i) { return "<td" + (i ? "" : ' class="mk-name"') + ">" + c + "</td>"; }).join("") + "</tr>";
    }).join("") + "</tbody></table></div>");
}
function windowsTab() {
  return scheduleTab("Window Types", ["Window", "Window Type", "Zone"], function (v) {
    var type = v.existing ? "Double-hung, existing" : v.win >= 1 ? "Tilt-turn 1500 × 1800" : "Tilt-turn 900 × 1200";
    return v.zones.map(function (z, i) { return ["W-0" + (i + 1), type, z[0]]; });
  });
}
function bridgesTab() {
  return scheduleTab("Thermal Bridges", ["Edge", "Thermal Bridge Type", "Length [m]"], function (v) {
    return [["Slab edge", "TB-01 Slab edge", (36.2 + (v.add ? 14.8 : 0)).toFixed(1)], ["Window install", "TB-02 Install", (v.zones.length * 22.4 * v.win).toFixed(1)]];
  });
}
function sharedTab() {
  return '<div class="phc-heading"><h1>' + S.tab + "</h1></div>" + (SUBS[S.tab] ? subtabs(S.tab) : "") +
    '<p class="mk-muted">Not drawn in this mockup. ' + S.tab + (S.tab === "Climate" || S.tab === "Library" ? " is" : " are") + " shared by every version.</p>";
}
/* Heat pump equipment models are shared Types (BV-34): the same list in every version. */
function modelsTable() {
  var n = S.versions.filter(function (o) { return !(S.exploded && o.id === S.active) && o.plant.some(function (e) { return e[1].indexOf("Heat pump") === 0; }); }).length;
  var used = n === 0 ? "Not used" : n === 1 ? "1 version" : n + " versions";
  return '<div class="mk-head mk-sub"><h2>Heat pump models</h2><span class="mk-badge">Shared by every version</span></div>' +
    '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Model</th><th>Kind</th><th>Used in</th></tr></thead><tbody>' +
    [["HP-18 outdoor", "Outdoor model"], ["HP wall unit", "Indoor model"]].map(function (m) {
      return '<tr class="tier-0"><td class="mk-name">' + m[0] + "</td><td>" + m[1] + "</td><td>" + used + "</td></tr>";
    }).join("") + "</tbody></table></div>";
}

function exportTab() {
  var v = current();
  if (!v || S.exploded) return '<div class="phc-heading"><h1>Export</h1></div><p class="mk-muted">' + (v ? "No version is active." : "Nothing to export yet.") + "</p>";
  return '<div class="phc-heading"><h1>Export</h1></div><p>Exports <b>' + esc(v.name) + "</b> only" +
    (S.versions.length > 1 ? ". Nothing from the other versions is included" : "") + '.</p><p class="mk-muted">File: house-' + esc(v.name) + ".hbjson</p>" +
    btn("Export HBJSON…", "noop", { cls: "primary" });
}

function managePage() {
  return '<div class="mk-head"><div class="phc-heading"><h1>Versions</h1></div>' + btn("Duplicate " + esc(current().name) + "…", "dup", { v: S.active, cls: "primary" }) + "</div>" +
    '<div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Name</th><th>Zones</th><th>Size [MB]</th><th>Copied from</th><th class="mk-tools"></th></tr></thead><tbody>' +
    S.versions.map(function (v, i) {
      var name = S.renaming === v.id ? '<span class="mk-rename"><input id="rn" type="text" aria-label="Version name" value="' + esc(v.name) + '">' +
        btn(svg("check", 14), "do-rename", { tip: "Apply" }) + btn(svg("clear", 14), "cancel-rename", { tip: "Cancel" }) + "</span>" :
        esc(v.name) + " " + (v.id === S.active ? '<span class="mk-badge is-active">Active</span> ' : "") + marks(v);
      return '<tr class="tier-0' + (v.id === S.active ? " is-current" : "") + '"><td class="mk-name">' + name +
        "</td><td>" + v.zones.length + "</td><td>" + (v.zones.length * 1.4).toFixed(1) + "</td><td>" + (v.from || "—") +
        '</td><td class="mk-cell-tools">' +
        btn("↑", "up", { v: v.id, tip: "Move up", disabled: i === 0 }) + " " + btn("↓", "down", { v: v.id, tip: "Move down", disabled: i === S.versions.length - 1 }) + " " +
        btn(svg("lock", 14), "lock", { v: v.id, pressed: !!v.locked, tip: v.locked ? "Unlock" : "Lock" }) + " " +
        btn(svg("home", 14), "existing", { v: v.id, pressed: !!v.existing, tip: v.existing ? "Remove the existing mark" : "Mark as the existing building" }) + " " +
        btn(svg("pencil", 14), "rename", { v: v.id, tip: "Rename" }) + " " + btn(svg("del", 14), "del", { v: v.id, tip: "Delete" }) + "</td></tr>";
    }).join("") + "</tbody></table></div><p>" + btn("Back to " + S.tab, "back") + "</p>";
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
  } else if (d.kind === "leave") {
    var lost = current(), n = lost.zones.length;
    function choice(keep, words) {
      return '<label class="mk-choice"><input type="radio" name="loose" data-act="loose-pick" data-v="' + (keep ? "keep" : "delete") + '"' +
        (!!d.keep === keep ? " checked" : "") + "><span>" + words + "</span></label>";
    }
    body = "<h2>Leave " + esc(lost.name) + " unrecovered?</h2><p>Switching to " + esc(v.name) + " ends the Undo Explode and Rebuild offer. The Building Segment, Levels and " +
      lost.plant.length + " equipment records of " + esc(lost.name) + " are not put back.</p>" +
      '<fieldset class="mk-choices"><legend>Its ' + n + " Zones are loose at the Model root</legend>" +
      choice(false, "Delete them. They sit where " + esc(v.name) + " has its own Zones.") +
      choice(true, "Keep them at the Model root, outside the building.") + "</fieldset>" +
      (d.keep ? actions("Switch to " + esc(v.name), "do-leave") : actions("Delete Zones and switch", "do-leave", "primary phc-action-delete"));
  } else if (d.kind === "del") {
    body = "<h2>Delete " + esc(v.name) + "?</h2><p>Its " + v.zones.length + " Zones and everything in them go, along with its Building Segments, Levels, Dwellings and " + v.plant.length + " equipment records. Shared Assemblies, Window Types and Programs stay. Undo brings it back.</p>" +
      actions("Delete version", "do-del", "primary phc-action-delete");
  } else {
    body = "<h2>Lock " + esc(v.name) + "?</h2><p>Locking stops accidental edits to the existing building. You can unlock it at any time.</p>" +
      '<div class="phc-dialog-actions">' + btn("Not now", "cancel") + btn("Lock", "do-lock", { cls: "primary" }) + "</div>";
  }
  return '<div class="mk-backdrop"><div class="phc-dialog" role="dialog" aria-modal="true">' + body + "</div></div>";
}

function render() {
  Mockup.strip();
  document.getElementById("app-header").innerHTML = header();
  document.getElementById("version-bar").innerHTML = bar();
  var pages = { Zones: zonesTab, Assemblies: assembliesTab, Mechanical: mechanicalTab, Export: exportTab, "Window Types": windowsTab, "Thermal Bridges": bridgesTab };
  document.getElementById("pane").classList.remove("is-changed");
  document.getElementById("pane").innerHTML = S.view === "manage" ? managePage() : (pages[S.tab] || sharedTab)();
  document.getElementById("footer").innerHTML = '<span class="phc-footer-build"><span class="phc-footer-product">PH-Composer </span>mockup · Versions</span>' +
    "<span>Editing: " + (!current() || S.outside || S.exploded || current().locked ? "Model" : esc(current().name)) + "</span>" +
    '<button type="button" class="phc-footer-link" data-act="noop">Help &amp; Diagnostics</button>';
  document.getElementById("layer").innerHTML = menu() + dialog();
}
/* The version changed: pulse the Version row, and fade the page in too when it shows that version's content. */
function flash() {
  var shows = S.view === "tab" && (VERSION.indexOf(S.tab) >= 0 || (!!PER_VERSION[S.tab] && PER_VERSION[S.tab] === sub(S.tab)));
  var marks = [document.getElementById("vrow"), shows ? document.getElementById("pane") : null]
    .concat([].slice.call(document.querySelectorAll(".mk-vchip")));
  marks.forEach(function (el) {
    if (!el) return;
    el.classList.remove("is-changed"); void el.offsetWidth; el.classList.add("is-changed");
  });
}

function activate(id) { S.active = id; S.outside = false; S.exploded = false; S.copied = false; }
var ACTS = {
  noop: function () {},
  tab: function (v) { S.tab = v; S.view = "tab"; },
  sub: function (v) { S.sub[S.tab] = v; },
  units: function (v) { UNITS = v; },
  menu: function () { S.menu = !S.menu; },
  "switch": function (v) { activate(v); Mockup.notice("Now in " + esc(current().name) + "."); },
  "return": function () { S.outside = false; },
  manage: function () { S.view = "manage"; },
  back: function () { S.view = "tab"; },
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
  leave: function (v) { S.dialog = { kind: "leave", v: v, keep: false }; },
  "loose-pick": function (v) { S.dialog.keep = v === "keep"; },
  "do-leave": function () {
    var lost = current(), to = S.dialog.v;
    S.versions = S.versions.filter(function (o) { return o.id !== lost.id; });
    S.loose = S.dialog.keep ? lost.zones.slice() : []; S.dialog = null; activate(to);
    Mockup.notice("Now in " + esc(current().name) + "." + (S.loose.length ? "" : " The " + lost.zones.length + " loose Zones of " + esc(lost.name) + " were deleted."));
  },
  adopt: function () {
    var n = S.loose.length, words = n === 1 ? "1 Zone" : n + " Zones";
    if (!current()) {
      S.versions = [{ id: "b1", name: "Building", zones: S.loose, win: .5, add: n > 2 ? 1 : 0, plant: [] }];
      S.loose = []; S.next = 2; activate("b1"); S.outside = true;
      return Mockup.notice(words + " grouped as “Building”, the first version. One Undo.");
    }
    current().zones = current().zones.concat(S.loose); S.loose = [];
    Mockup.notice(words + " moved into " + esc(current().name) + ". One Undo.");
  },
  nativecopy: function () {
    var src = current(), name = src.name + " copy", n = 2;
    while (S.versions.some(function (o) { return o.name === name; })) { name = src.name + " copy " + n; n += 1; }
    S.versions.push({ id: "c" + S.next, name: name, zones: src.zones.slice(), win: src.win, add: src.add, plant: src.plant.slice(), from: src.name });
    S.note = { to: "c" + S.next, text: "The copy you made in SketchUp is a new version, <b>" + esc(name) + "</b>. It is hidden, and you are still in " + esc(src.name) + "." };
    S.next += 1;
  },
  rebuild: function () { S.exploded = false; Mockup.notice("Rebuilt " + esc(current().name) + " from its records. One Undo."); },
  "undo-explode": function () { S.exploded = false; Mockup.notice("Restored " + esc(current().name) + " with its records."); },
  dup: function (v) { S.dialog = { kind: "dup", v: v }; },
  rename: function (v) { S.renaming = v; },
  "cancel-rename": function () { S.renaming = null; },
  del: function (v) {
    if (S.versions.length === 1) return Mockup.notice("The last version cannot be deleted.");
    if (version(v).locked) return Mockup.notice(esc(version(v).name) + " is Locked. Unlock it to delete it.");
    S.dialog = { kind: "del", v: v };
  },
  cancel: function () { S.dialog = null; },
  seg: function () { S.dialog = { kind: "seg" }; },
  "save-seg": function () { S.dialog = null; Mockup.notice("House settings saved in " + esc(current().name) + "."); },
  copy: function () { S.copied = true; Mockup.notice("Copied. 6 Faces in " + esc(current().name) + " now use it. One Undo."); },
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
  "do-rename": function () {
    var row = version(S.renaming), name = document.getElementById("rn").value.trim();
    if (!name || S.versions.some(function (o) { return o !== row && o.name === name; })) return Mockup.notice("Enter a name no other version has.");
    row.name = name; S.renaming = null;
  },
  down: function (v) {
    var i = S.versions.findIndex(function (o) { return o.id === v; });
    S.versions.splice(i + 1, 0, S.versions.splice(i, 1)[0]);
  },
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
  var act = el.getAttribute("data-act"), before = S.active;
  if (act !== "menu") S.menu = false;
  if (act !== "do-rename") S.renaming = null;
  if (act !== "menu") S.note = null;
  ACTS[act](el.getAttribute("data-v"));
  render();
  var rn = document.getElementById("rn");
  if (rn) { rn.focus(); rn.select(); }
  if (S.active && S.active !== before) flash();
});
document.addEventListener("keydown", function (e) {
  if (e.key === "Enter" && S.renaming) { ACTS["do-rename"](); return render(); }
  if (e.key !== "Escape") return;
  if (S.renaming) S.renaming = null; else if (S.dialog) S.dialog = null; else S.menu = false;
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
  unlocked: function () { version("ex").locked = false; },
  "export": function () { S.tab = "Export"; },
  leave: function () { ACTS.leave("v2"); },
  doleave: function () { ACTS["do-leave"](); },
  keep: function () { S.dialog.keep = true; },
  adopt: function () { ACTS.adopt(); },
  old: function () { S.versions = []; S.active = null; S.loose = [["Level 1", 82.0], ["Level 2", 64.5], ["Addition", 31.2]]; },
  nativecopy: function () { ACTS.nativecopy(); },
  rename: function () { S.renaming = "v2"; },
  mech: function () { S.tab = "Mechanical"; S.sub.Mechanical = "Heat Pumps"; },
  windows: function () { S.tab = "Window Types"; S.sub["Window Types"] = "Schedule"; }
};
