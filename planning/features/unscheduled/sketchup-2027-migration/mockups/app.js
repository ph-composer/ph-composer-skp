"use strict";
/* global Mockup */
/* exported JOURNEYS, init, render, STEPS */
/* Which Model the panel shows (#1054). The dark bar and the grey SketchUp tab bar are stand-ins; the panel
   starts below them. A throwaway planning page, not panel code. */
var svg = Mockup.svg, esc = Mockup.esc;
var LONG = "0412 Maple Street Retrofit - Phius CORE REVIVE - Option B with rear addition and dormer_v12.skp";
var FILE = "M6 2h8l5 5v15H6ZM14 2v6h5";

var JOURNEYS = [
  { title: "Line above the tabs", hint: "<em>Click the SketchUp tabs</em> below: the panel follows. Hover the name for all of it. Narrow the window to see small panels." },
  { title: "In the tab row", hint: "The name sits beside the units switch and takes no extra height. On a narrow panel it drops to its own line." },
  { title: "In the footer", hint: "The name joins the line at the bottom of the panel." }
];

var S;
function init(journey) {
  S = { layout: ["line", "row", "foot"][journey - 1], active: 0, models: [
    { file: "Maple Street.skp", zones: [["Living", 48], ["Bedroom", 14], ["Attic", 22]] },
    { file: LONG, zones: [["Ground floor", 96], ["Second floor", 91]] },
    { file: "", zones: [["Zone 1", 40]] }
  ] };
}

function label(m) { return m.file || "Untitled"; }

// The end of a long name often tells two files apart (_v12), so the middle gives way, never the end.
function nameHtml(m) {
  var text = label(m), stem = text.replace(/\.skp$/, ""), cut = Math.max(0, stem.length - 10);
  var tip = m.file ? text : "This Model has not been saved yet";
  return '<span class="mn" data-tip="' + esc(tip) + '"><svg width="14" height="14" viewBox="0 0 24 24" fill="none"' +
    ' stroke="currentColor" stroke-width="1.6" stroke-linejoin="round" aria-hidden="true"><path d="' + FILE + '"/></svg>' +
    '<span class="mn-start">' + esc(stem.slice(0, cut)) + '</span><span class="mn-end">' + esc(stem.slice(cut)) + '</span>' +
    (m.file ? "" : '<span class="mn-note">not saved</span>') + '</span>';
}

function render() {
  Mockup.strip();
  var m = S.models[S.active];
  document.body.setAttribute("data-layout", S.layout);
  document.getElementById("su-tabs").innerHTML = '<span class="su-label">SketchUp</span>' + S.models.map(function (x, i) {
    return '<button type="button" role="tab" data-model="' + i + '" aria-selected="' + (i === S.active) + '">' +
      esc(label(x)) + '</button>';
  }).join("") + '<button type="button" data-model="-1" aria-selected="' + !m + '">Close all</button>';
  document.getElementById("app-tabs").innerHTML = ["Climate", "Zones", "Programs", "Assemblies", "Window Types",
    "Thermal Bridges", "Mechanical", "Library", "Export"].map(function (t) {
    return '<button type="button" aria-pressed="' + (t === "Zones") + '">' + t + '</button>'; }).join("");
  document.getElementById("setup").innerHTML = svg("settings", 18);
  var name = m ? nameHtml(m) : '<span class="mn mn-none">No Model open</span>';
  document.getElementById("line").innerHTML = S.layout === "line" ? name : "";
  document.getElementById("inrow").innerHTML = S.layout === "row" ? name : "";
  document.getElementById("foot").innerHTML = '<span class="phc-footer-product">PH-Composer 0.2.0a5</span>' +
    (S.layout === "foot" ? name : "") + (m ? '<span>Editing: Model</span>' : "") +
    '<button type="button" class="phc-footer-link">Help &amp; Diagnostics</button>';
  document.getElementById("pane").innerHTML = !m ?
    '<p class="phc-no-model">No Model is active. Click a Model tab to show it here.</p>' :
    '<div class="phc-heading"><h1>Zones</h1></div><table class="phc-table"><thead><tr><th class="mk-name">Name</th>' +
    '<th>Floor area [m\u00b2]</th></tr></thead><tbody>' + m.zones.map(function (z) {
      return '<tr class="tier-0"><td class="mk-name">' + esc(z[0]) + '</td><td>' + z[1].toFixed(1) + '</td></tr>';
    }).join("") + '</tbody></table>';
}

document.addEventListener("click", function (e) {
  var b = e.target.closest("[data-model]"); if (!b) return;
  S.active = Number(b.getAttribute("data-model")); render();
});

var STEPS = {
  long: function () { S.active = 1; },
  unsaved: function () { S.active = 2; },
  none: function () { S.active = -1; }
};
