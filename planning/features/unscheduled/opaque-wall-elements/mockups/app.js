"use strict";
/* global Mockup */
/* exported JOURNEYS, init, STEPS */
/* Doors and sleeves on the Window Types tab: one state variable, one render, delegated events and the `do=`
   steps. The heat loss arithmetic repeats features/windows/types/thermal.rb so the numbers are real. A
   throwaway planning page, not panel code. */
var svg = Mockup.svg, esc = Mockup.esc;
var SIDES = ["top", "right", "bottom", "left"];
var R2 = 1 / (2 * 0.176110);          // R-2 (h·ft²·°F/Btu) as W/m²K
var OPENING_WALL = 12;                // the synthetic host Wall, m²

var JOURNEYS = [
  { title: "Door: frame and panel", hint: "Entered as today. <em>Change Export as</em> to Opaque door and back: nothing is entered twice." },
  { title: "Door: rated U-value", hint: "Only a whole-door value is known. <em>Switch U-value</em> between Rated and From frame and panel." },
  { title: "Door with a sidelight", hint: "One Type, two ways out. <em>Click either element</em>, then try Opaque door on the sidelight." },
  { title: "Sleeve: same element", hint: "A through-wall unit as an element of a Window Type. <em>Enter a U-value</em> below 2.839 to see the check." },
  { title: "Sleeve: its own list", hint: "The alternative to journey 4: sleeves apart from Window Types. <em>Compare</em> the two." }
];

var EXPORTS = {
  window: { label: "Window", name: "Window" },
  door: { label: "Opaque door", name: "Opaque door", flag: true },
  equipment: { label: "Through-wall equipment", name: "Equipment" },
  panel: { label: "Opaque panel", name: "Panel" }
};
var FRAMES = { door: { name: "Door frame 120", w: 0.12, u: 1.6, psi: 0.05 }, fix: { name: "Fixed frame 90", w: 0.09, u: 1.1, psi: 0.035 } };
var PANELS = { panel: { name: "Insulated door panel", u: 0.8, g: 0 }, glass: { name: "Triple glazing", u: 0.6, g: 0.5 } };

var S;
function element(id, name, w, values) {
  return Object.assign({ id: id, name: name, w: w, h: 2.13, frame: "door", panel: "panel", operation: "Swing",
    out: "window", from: "parts", rated: null, louver: R2, psi: 0.04, install: "Model default" }, values);
}
function init(journey) {
  var types = [
    { id: "t1", name: "D-01 Entry door", cells: [element("e1", "Door", 0.91)] },
    { id: "t2", name: "D-02 Service door", cells: [element("e2", "Door", 0.91, { out: "door", from: "rated", rated: 1.2, frame: null, panel: null })] },
    { id: "t3", name: "D-03 Door, sidelight", cells: [element("e3", "Door", 0.91, { out: "door" }),
      element("e4", "Sidelight", 0.45, { frame: "fix", panel: "glass", operation: "Fixed" })] }
  ];
  if (journey !== 5) types.push({ id: "t4", name: "S-01 Heat pump sleeve", cells: [element("e5", "Sleeve", 1.07,
    { h: 0.41, out: "equipment", frame: null, panel: null, psi: 0.1, install: "Sleeve edge" })] });
  S = { types: types, sub: journey === 5 ? "Sleeves" : "Types", type: ["t1", "t2", "t3", "t4", "t1"][journey - 1], selected: null, sleeves: journey === 5 };
}
function type() { return S.types.filter(function (t) { return t.id === S.type; })[0]; }
function cellById(id) { return type().cells.filter(function (c) { return c.id === id; })[0]; }

// ---------------------------------------------------------------- arithmetic
function opaque(c) { return c.out !== "window"; }
/* Equipment is always rated and keeps its own value, so trying it on a door loses nothing the door had. */
function sleeve(c) { return c.out === "equipment"; }
function isRated(c) { return sleeve(c) || opaque(c) && c.from === "rated"; }
function ratedValue(c) { return sleeve(c) ? c.louver : c.rated; }
function setRated(c, u) { c[sleeve(c) ? "louver" : "rated"] = u; }
/* Top and bottom run the width. A mulled edge between two elements carries no installation loss. */
function edges(c) {
  var cells = type().cells, i = cells.indexOf(c);
  return SIDES.map(function (side) {
    var shared = side === "right" && i < cells.length - 1 || side === "left" && i > 0;
    return { side: side, length: side === "top" || side === "bottom" ? c.w : c.h, shared: shared, psi: shared ? 0 : c.psi };
  });
}
function fromParts(c) {
  var f = FRAMES[c.frame], p = PANELS[c.panel];
  if (!f || !p) return null;
  var gw = c.w - 2 * f.w, gh = c.h - 2 * f.w, glass = gw * gh;
  return ((c.w * c.h - glass) * f.u + glass * p.u + 2 * (gw + gh) * f.psi) / (c.w * c.h);
}
function blocked(c) {
  return opaque(c) && !isRated(c) && PANELS[c.panel] && PANELS[c.panel].g > 0;
}
function uValue(c) { return isRated(c) ? ratedValue(c) : fromParts(c); }
function loss(c) {
  var u = uValue(c), area = c.w * c.h;
  return { area: area, u: u, h: u == null ? null : u * area,
    install: edges(c).reduce(function (sum, e) { return sum + e.length * e.psi; }, 0) };
}
function blend(cells) {
  var total = cells.map(loss);
  if (!total.length || total.some(function (t) { return t.u == null; })) return null;
  var area = total.reduce(function (n, t) { return n + t.area; }, 0);
  return { area: area, u: total.reduce(function (n, t) { return n + t.h; }, 0) / area,
    installed: total.reduce(function (n, t) { return n + t.h + t.install; }, 0) / area };
}
function n(value, digits) { return value == null ? "—" : value.toFixed(digits == null ? 3 : digits); }

// ---------------------------------------------------------------- views
function btn(label, act, v, cls) {
  return '<button type="button" data-act="' + act + '"' + (v ? ' data-v="' + v + '"' : "") + (cls ? ' class="' + cls + '"' : "") + ">" + label + "</button>";
}
function iconBtn(label, icon) {
  return '<button type="button" class="phc-icon-button" aria-label="' + label + '" data-tip="' + label + '">' + svg(icon, 16) + "</button>";
}
function tabs() {
  document.getElementById("app-tabs").innerHTML = ["Zones", "Climate", "Programs", "Assemblies", "Window Types", "Thermal Bridges", "Mechanical", "Library", "Export"].map(function (name) {
    var on = name === "Window Types";
    return '<button type="button"' + (on ? ' class="is-active"' : "") + ' aria-pressed="' + on + '">' + name + "</button>";
  }).join("");
}
function subtabs() {
  var names = ["Types"].concat(S.sleeves ? ["Sleeves"] : [], ["U-Values", "Schedule"]);
  return '<div class="phc-subtabs" role="tablist" aria-label="Window Types sections">' + names.map(function (name) {
    return '<button type="button" role="tab" data-act="sub" data-v="' + name + '" aria-selected="' + (name === S.sub) + '">' + name + "</button>";
  }).join("") + "</div>";
}
function sizeLine(t) {
  var w = t.cells.reduce(function (sum, c) { return sum + c.w; }, 0);
  return n(w, 2) + " × " + n(t.cells[0].h, 2) + " m";
}
function rail() {
  return '<aside class="window-rail"><div class="window-rail-content"><div class="window-rail-tools">' + iconBtn("Add Window Type", "add") +
    '</div><div class="window-type-list">' + S.types.map(function (t) {
    return '<div class="window-type-row' + (t.id === S.type ? " selected" : "") + '">' + btn(esc(t.name), "type", t.id) + "</div>";
  }).join("") + "</div></div></aside>";
}
function metric(label, sub, value, tip) {
  return '<div class="window-header-metric"' + (tip ? ' data-tip="' + tip + '"' : "") + "><small>" + label + "<sub>" + sub + '</sub> <span class="window-metric-unit">W/m²K</span></small><strong>' + value + "</strong></div>";
}
function heading(t) {
  var glazed = t.cells.filter(function (c) { return !opaque(c); }), solid = t.cells.filter(opaque), g = blend(glazed), o = blend(solid);
  var bad = solid.some(blocked);
  return '<div class="window-heading"><div class="window-identity"><button type="button" class="window-title">' + esc(t.name) + '</button><div class="ow-size">' + sizeLine(t) +
    '</div></div><div class="window-header-metrics">' +
    (glazed.length ? metric("U", "w", n(g && g.u), "Elements that export as windows") + metric("U", "w,installed", n(g && g.installed)) : "") +
    (solid.length ? metric("U", "opaque", bad ? "—" : n(o && o.u), "Elements that export as opaque, with air films") + (glazed.length ? "" : metric("U", "opaque,installed", bad ? "—" : n(o && o.installed))) : "") +
    '</div><div class="window-type-actions"><button type="button" class="primary">Place</button></div></div>';
}
function drawing(t) {
  var scale = 80, x = 20, parts = "", h = t.cells[0].h * scale, total = 0;
  t.cells.forEach(function (c) {
    var w = c.w * scale, f = FRAMES[c.frame], hidden = isRated(c), fw = f && !hidden ? f.w * scale : 0, solid = opaque(c) || !PANELS[c.panel] || PANELS[c.panel].g === 0;
    parts += '<g data-act="pick" data-v="' + c.id + '" role="button" aria-label="' + esc(c.name) + '"><rect class="window-frame" x="' + x + '" y="20" width="' + w + '" height="' + h + '"/>' +
      '<rect class="' + (solid ? "ow-solid" : "window-glass") + '" x="' + (x + fw) + '" y="' + (20 + fw) + '" width="' + (w - 2 * fw) + '" height="' + (h - 2 * fw) + '"/>' +
      (c.operation === "Swing" && !hidden && c.out !== "equipment" ? '<path class="window-operation" d="M' + (x + w - fw) + " " + (20 + fw) + "L" + (x + fw) + " " + (20 + h / 2) + "L" + (x + w - fw) + " " + (20 + h - fw) + '"/>' : "") +
      '<rect class="window-element-outline" x="' + x + '" y="20" width="' + w + '" height="' + h + '"/>' +
      (S.selected === c.id ? '<rect class="window-selection-fill" x="' + x + '" y="20" width="' + w + '" height="' + h + '"/><rect class="window-selection-outline" x="' + x + '" y="20" width="' + w + '" height="' + h + '"/>' : "") +
      '<text class="ow-label" text-anchor="middle" x="' + (x + w / 2) + '" y="' + (20 + h / 2 - 2) + '">' + esc(c.name) + "</text>" +
      (opaque(c) ? '<text class="ow-label ow-label-sub" text-anchor="middle" x="' + (x + w / 2) + '" y="' + (20 + h / 2 + 12) + '">opaque</text>' : "") + "</g>";
    x += w; total += w;
  });
  return '<div class="window-drawing"><svg class="window-canvas" width="' + (total + 40) + '" height="' + (h + 40) + '" role="img" aria-label="Exterior elevation"><rect class="window-unit-outline" x="20" y="20" width="' + total + '" height="' + h + '"/>' + parts + "</svg></div>";
}
function row(label, middle, cells, flag, wide) {
  return '<div class="window-element-row' + (flag ? " is-incomplete" : "") + '"><span class="window-element-label"><span>' + label + "</span>" +
    (flag ? '<span class="ow-flag" data-tip="' + esc(flag) + '">' + svg("alert", 14) + "</span>" : "") + "</span>" +
    (wide ? '<span class="window-operation-controls">' + middle + "</span>" :
      '<span class="window-element-product">' + middle + "</span>" + cells.map(function (v) { return '<span class="window-element-metric">' + v + "</span>"; }).join("")) + "</div>";
}
function product(name) { return '<button type="button" class="window-product-select' + (name ? "" : " is-unset") + '">' + esc(name || "Choose product") + "</button>"; }
function select(act, id, value, options) {
  return '<select class="phc-select-arrow" data-act="' + act + '" data-v="' + id + '" aria-label="' + { out: "Export as", from: "U-value", op: "Operation" }[act] + '">' + options.map(function (o) {
    return '<option value="' + o[0] + '"' + (o[0] === value ? " selected" : "") + ">" + o[1] + "</option>";
  }).join("") + "</select>";
}
function card(c) {
  var rated = isRated(c), value = ratedValue(c), l = loss(c), p = PANELS[c.panel], f = FRAMES[c.frame], bad = blocked(c), rows = "";
  rows += row("Export as", select("out", c.id, c.out, Object.keys(EXPORTS).map(function (k) { return [k, EXPORTS[k].label]; })), [], "", true);
  if (opaque(c)) {
    rows += row("U-value", select("from", c.id, rated ? "rated" : "parts", (sleeve(c) ? [] : [["parts", "From frame and panel"]]).concat([["rated", "Rated"]])) +
      (rated ? '<input class="ow-rated" type="text" inputmode="decimal" data-act="rated" data-v="' + c.id + '" value="' + (value == null ? "" : n(value)) + '" aria-label="Rated U-value"> <span class="ow-unit">W/m²K, whole element with air films</span>' :
        '<strong class="ow-derived">' + (bad ? "—" : n(l.u)) + '</strong> <span class="ow-unit">W/m²K, worked out from the rows below</span>'), [],
    rated && value == null ? "Missing: U-value" : bad ? "The glazing lets sun in (g " + p.g + "). Choose a g 0 panel, or enter the rated U-value" : "", true);
  }
  if (!rated) {
    rows += row(p && p.g === 0 ? "Panel" : "Glazing", product(p && p.name), [n(p && p.u), "—", n(p && p.g), "—"], p ? "" : "Missing: Product");
  }
  edges(c).forEach(function (e) {
    var name = e.side.charAt(0).toUpperCase() + e.side.slice(1), psi = e.shared ? '<span class="ow-muted" data-tip="Shared edge">0.000</span>' : n(e.psi);
    rows += rated ? row(name + " Edge", '<span class="ow-muted">' + (e.shared ? "Shared edge" : "Psi-Install Type: " + esc(c.install)) + "</span>", ["—", "—", "—", psi]) :
      row(name + " Frame", product(f && f.name), [n(f && f.u), n(f && f.w), "—", psi], f ? "" : "Missing: Product");
  });
  if (!rated && c.out !== "equipment") rows += row("Operation", select("op", c.id, c.operation, [["Fixed", "Fixed"], ["Swing", "Swing"], ["Slide", "Slide"]]), [], "", true);
  var warn = c.out === "equipment" && l.u != null && l.u < R2 - 5e-4 ?
    '<div class="window-findings">' + svg("alert", 14) + "<ul><li>Better than R-2 (2.839 W/m²K). Phius takes a louver at R-2 at most. This does not block Export.</li></ul></div>" : "";
  return '<section class="window-card' + (S.selected === c.id ? " selected" : "") + '"><div class="window-card-heading"><button type="button">' + esc(c.name) + '</button><span class="window-card-uw">U<sub>' +
    (opaque(c) ? "opaque" : "w") + "</sub><strong>" + (bad ? "—" : n(l.u)) + '</strong></span></div><div class="window-element-table"><div class="window-element-row window-element-head"><span></span><span></span>' +
    [["U-Value", "[W/m²K]"], ["Width", "[m]"], ["g-Value", ""], ["ψ-install", "[W/mK]"]].map(function (h) { return "<span><span>" + h[0] + '</span><small class="window-element-unit">' + h[1] + "</small></span>"; }).join("") +
    "</div>" + rows + "</div>" + warn + "</section>";
}
/* Not a panel part: what each element becomes, so the two routes can be compared while clicking. */
function outcome(t) {
  var taken = 0, h = 0, unknown = false;
  var body = t.cells.map(function (c) {
    var l = loss(c), bad = blocked(c); taken += l.area; if (bad || l.h == null) unknown = true; else h += l.h + l.install;
    return "<tr><td>" + esc(c.name) + "</td><td>" + (opaque(c) ? "Door (honeybee), opaque component" : "Aperture, window component") + "</td><td>" + (EXPORTS[c.out].flag ? "Yes" : "No") + "</td><td>" + n(l.area, 2) + "</td><td>" + (bad ? "—" : n(l.u)) + "</td><td>" + (bad ? "—" : n(l.h, 2)) + "</td><td>" + n(l.install, 2) +
      "</td><td>" + (opaque(c) ? "Thermal bridges" : "On the window") + "</td></tr>";
  }).join("");
  return '<aside class="ow-outcome"><b>Mockup only: what this Type becomes in the export</b><div class="ow-scroll"><table><thead><tr><th>Element</th><th>Goes out as</th><th>Exterior door</th><th>Area m²</th><th>U W/m²K</th><th>U·A W/K</th><th>Σψ·L W/K</th><th>Installation goes</th></tr></thead><tbody>' + body +
    '</tbody></table></div><p>One Unit in a ' + OPENING_WALL + " m² Wall leaves " + n(OPENING_WALL - taken, 2) + " m² of Wall. Element loss with installation: <strong>" + (unknown ? "—" : n(h, 2) + " W/K") + "</strong>." +
    (t.cells.some(opaque) ? " Needs a PHX change first: PHX 2.0.10 leaves an opaque Door out of METr and keeps its area as Wall." : "") + "</p></aside>";
}
function builder() {
  var t = type(), shown = t.cells.filter(function (c) { return !S.selected || c.id === S.selected; });
  return '<div class="window-layout">' + rail() + '<div class="window-main">' + heading(t) + '<div class="window-toolbar"><div class="window-tool-group"><select class="phc-choice-pill" aria-label="Viewing side"><option>Exterior view</option></select></div></div>' + drawing(t) +
    (S.selected ? '<div class="window-card-filter"><span>Showing 1 of ' + t.cells.length + " elements</span>" + btn("Show all elements", "all") + "</div>" : "") +
    '<div class="window-cards">' + shown.map(card).join("") + "</div>" + outcome(t) + "</div></div>";
}
function sleeves() {
  return '<div class="ow-pane"><div class="phc-table-mount"><table class="phc-table"><thead><tr><th class="mk-name">Name</th><th>Width [m]</th><th>Height [m]</th><th>U-value [W/m²K]</th><th>ψ-install [W/mK]</th><th>Placed</th></tr></thead><tbody>' +
    '<tr><td class="mk-name">S-01 Heat pump sleeve</td><td>1.07</td><td>0.41</td><td>2.839</td><td>0.100</td><td>15</td></tr>' +
    '<tr><td class="mk-name">S-02 Louver, stair</td><td>0.60</td><td>0.60</td><td>2.839</td><td>0.100</td><td>2</td></tr></tbody></table></div>' +
    '<aside class="ow-outcome"><b>Mockup only: what this choice costs</b><p>One row per sleeve and no builder to open. It also needs its own record, Place tool, copy and re-host handling, Library kind and Schedule, which a Window Type already has. A sleeve beside a window in one opening would need both lists.</p></aside></div>';
}
function render() {
  Mockup.strip(); tabs();
  document.getElementById("pane").innerHTML = '<section class="window-workspace"><div class="phc-heading"><h1>Window Types</h1></div>' + subtabs() +
    (S.sub === "Types" ? builder() : S.sub === "Sleeves" ? sleeves() : '<p class="ow-pane ow-muted">Not drawn in this mockup.</p>') + "</section>";
}

// ---------------------------------------------------------------- events
document.addEventListener("click", function (e) {
  var el = e.target.closest("[data-act]"); if (!el || /SELECT|INPUT/.test(el.tagName)) return;
  var act = el.getAttribute("data-act"), v = el.getAttribute("data-v");
  if (act === "type") { S.type = v; S.selected = null; }
  else if (act === "sub") S.sub = v;
  else if (act === "pick") S.selected = S.selected === v ? null : v;
  else if (act === "all") S.selected = null;
  else return;
  render();
});
document.addEventListener("change", function (e) {
  var el = e.target, act = el.getAttribute("data-act"); if (!act) return;
  var c = cellById(el.getAttribute("data-v"));
  if (act === "out") c.out = el.value;
  else if (act === "from") c.from = el.value;
  else if (act === "op") c.operation = el.value;
  else if (act === "rated") {
    var u = parseFloat(el.value);
    if (el.value.trim() === "") setRated(c, null);
    else if (u > 0 && u <= 5.5) setRated(c, u);
    else Mockup.notice("Enter a U-value above 0 and up to 5.5 W/m²K.");
  }
  render();
});

// `do=` steps change S before the first render.
var STEPS = {
  opaque: function () { type().cells[0].out = "door"; },
  parts: function () { type().cells[0].from = "parts"; },
  blank: function () { type().cells[0].rated = null; },
  sidelight: function () { S.selected = "e4"; cellById("e4").out = "door"; },
  better: function () { setRated(type().cells[0], 1.5); }
};
