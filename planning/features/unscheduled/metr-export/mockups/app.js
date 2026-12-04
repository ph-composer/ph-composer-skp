"use strict";
/* global Mockup */
/* exported JOURNEYS, init, STEPS */
/* METr export mockup: the Export tab with an Export METr button beside Export HBJSON (DM-01), METr's own
   preflight findings (DM-05), the native Save and replace dialogs drawn as stand-ins (DM-03), the running
   stages and the failure message with its report detail (DM-04). A throwaway planning page, not panel code. */
var svg = Mockup.svg, esc = Mockup.esc;

var JOURNEYS = [
  { title: "Ready", hint: "<em>Export METr…</em> runs the whole export: Save, replace, stages, result." },
  { title: "METr blocked", hint: "Two Zones have no Spaces and the Site has no complete Climate. " +
    "<em>Hover the amber mark</em> beside Export METr. Export HBJSON still works." },
  { title: "METr fails", hint: "<em>Export METr…</em>: PHX fails while building the project. " +
    "The HBJSON and report are written; the earlier METr file is kept." }
];

var MODEL = "Townhouse";
var STAGES = [
  ["queued", "Preparing export…"], ["reading", "Reading Model…"], ["translating", "Translating Model…"],
  ["checking", "Checking export…"], ["writing", "Writing HBJSON and report…"],
  ["converting", "Converting to METr…"]
];
var WARNINGS = [
  { text: "Ducting run ‘ERV supply, Level 1’ has quantity 3. METr receives 3 rows of quantity 1.", tab: "Mechanical" },
  { text: "Fan ‘Kitchen hood’ has quantity 2. METr receives one exhaust device.", tab: "Mechanical" },
  { text: "Thermal Bridge ‘Balcony slab’ has quantity 2 and no other bridge to merge with. METr receives quantity 1.",
    tab: "Thermal Bridges" }
];
var BLOCKING = [
  { text: "Zone ‘Level 2 East’ has no Spaces. METr needs Spaces for floor area and iCFA.", tab: "Spaces", locate: 1 },
  { text: "Zone ‘Stair’ has no Spaces. METr needs Spaces for floor area and iCFA.", tab: "Spaces", locate: 1 },
  { text: "The Site has no complete Climate. METr needs the monthly data and peak loads.", tab: "Site" }
];

var S;
function init(journey) {
  S = {
    journey: journey,
    dialog: null,          // "save" | "replace"
    running: null,         // { kind, stage }
    last: null,            // { kind, ok }
    reportOpen: false,
    metrBlocking: journey === 2 ? BLOCKING : [],
    warnings: WARNINGS
  };
}

function button(label, act, opts) {
  opts = opts || {};
  return '<button type="button" data-act="' + act + '"' + (opts.cls ? ' class="' + opts.cls + '"' : "") +
    (opts.disabled ? " disabled" : "") + '>' + label + '</button>';
}

function reason(text) {
  return '<span class="phc-bubble-anchor phc-blocked-reason-anchor">' +
    '<button type="button" class="phc-icon-button phc-blocked-reason" aria-label="Why Export METr is unavailable"' +
    ' data-tip="' + esc(text) + '">' + svg("alert", 16) + '</button></span>';
}

function findingList(title, rows, collapsible) {
  var items = rows.map(function (f) {
    return '<li><span class="phc-export-finding">' + esc(f.text) + '</span>' +
      (f.locate ? button("Locate", "noop") : "") + button("Open " + f.tab, "noop") + '</li>';
  }).join("");
  if (collapsible) {
    return '<details class="phc-export-group phc-export-advisories"' + (S.warningsOpen ? " open" : "") +
      '><summary>' + esc(title) + ' · ' + rows.length + ' findings</summary><ul class="phc-export-findings">' +
      items + '</ul></details>';
  }
  return '<section class="phc-export-group"><h2>' + esc(title) + '</h2><ul class="phc-export-findings">' +
    items + '</ul></section>';
}

function header() {
  return '<div class="phc-heading"><h1>Export</h1></div>';
}

/* DM-08: the export actions sit under the readiness line, centred; while a run is going, Cancel takes their place. */
function actions() {
  if (S.running) return '<div class="mk-actions">' + button("Cancel export", "cancel") + '</div>';
  var busy = Boolean(S.dialog), blocked = S.metrBlocking.length > 0;
  return '<div class="mk-actions">' +
    button("Export HBJSON…", "hbjson", { cls: "primary", disabled: busy }) +
    button("Export METr…", "metr", { disabled: busy || blocked, cls: "mk-metr" }) +
    (blocked ? reason("Finish the " + S.metrBlocking.length + " things under Before exporting METr. " +
      "Export HBJSON is not affected.") : "") + '</div>';
}

function readiness() {
  if (S.running) return "";
  if (S.metrBlocking.length) {
    return '<p class="phc-export-readiness is-blocked">Ready to export HBJSON. Finish ' + S.metrBlocking.length +
      ' things before exporting METr.</p>' + findingList("Before exporting METr", S.metrBlocking);
  }
  return '<p class="phc-export-readiness">Ready to export.</p>';
}

function lastExport() {
  if (!S.last) return "";
  var l = S.last, html = '<section class="phc-export-last">';
  if (l.kind === "hbjson") {
    html += '<p class="phc-export-status" role="status">Last export: Wrote ' + MODEL + '.hbjson and its Export report.</p>';
  } else if (l.ok) {
    html += '<p class="phc-export-status" role="status">Last export: Wrote ' + MODEL + '.metr.json, ' + MODEL +
      '.hbjson and its Export report. 3 METr warnings are in the report.</p>';
  } else {
    html += '<div class="mk-failure" role="alert">' + svg("alert", 16) + '<div>' +
      '<p><strong>METr conversion failed while building the PHX project, on Zone ‘Level 2 East’.</strong> ' +
      'PHX could not find the Building Segment this Zone belongs to.</p>' +
      '<p>' + MODEL + '.hbjson and its Export report were written. Your previous ' + MODEL +
      '.metr.json is unchanged.</p>' +
      '<div class="mk-failure-actions">' + button(svg("duplicate", 14) + " Copy details", "copy") +
      button("Open Zones", "noop") + '</div></div></div>';
  }
  html += '<p>14 Rooms · 212 Faces · 31 Surface pairs</p><p>Written to ~/Projects/' + MODEL + '/model.</p>';
  html += '<details class="phc-export-blocked-report"' + (S.reportOpen ? " open" : "") +
    '><summary data-act="report">Last export report</summary>' + report() + '</details>';
  return html + '</section>';
}

function report() {
  var l = S.last, metr;
  if (l.kind === "hbjson") metr = '<p>Not requested.</p>';
  else if (l.ok) {
    metr = '<p><strong>Written</strong> · ' + MODEL + '.metr.json · PHX 1.60.0</p><h4>Warnings</h4><ul>' +
      WARNINGS.map(function (w) { return '<li>' + esc(w.text) + '</li>'; }).join("") + '</ul>';
  } else {
    metr = '<p><strong>Failed</strong> · stage <em>Build PHX project</em> · subject Zone ‘Level 2 East’ · ' +
      'PHX 1.60.0 · honeybee-ph 1.33.68</p><p>The previous ' + MODEL + '.metr.json was kept.</p>' +
      '<pre class="mk-trace">Traceback (most recent call last):\n' +
      '  File "ph_composer_translation/metr_exporter.py", line 58, in build_project\n' +
      '    project = create_project.convert_hb_model_to_PhxProject(hb_model)\n' +
      '  File "PHX/from_HBJSON/create_project.py", line 96, in convert_hb_model_to_PhxProject\n' +
      '    variant = create_variant.from_hb_rooms(rooms, ...)\n' +
      '  File "PHX/from_HBJSON/create_variant.py", line 412, in from_hb_rooms\n' +
      '    segment = segments_by_id[room.properties.ph.ph_bldg_segment.identifier]\n' +
      "KeyError: 'seg_level2_east'</pre>";
  }
  return '<div class="mk-report"><h3>Export report · ' + MODEL + '</h3><p class="mk-muted">Model, Zones, findings ' +
    'and counts as today…</p><h3>METr</h3>' + metr + '</div>';
}

function dialog() {
  if (S.dialog === "save") {
    return '<div class="mk-backdrop"><div class="phc-dialog mk-native" role="dialog" aria-label="Export METr">' +
      '<p class="mk-native-tag">Native Save dialog (stand-in)</p><h2>Export METr</h2>' +
      '<label class="mk-field">Save As <input value="' + MODEL + '.metr.json"></label>' +
      '<label class="mk-field">Where <input value="~/Projects/' + MODEL + '/model"></label>' +
      '<p class="mk-muted">' + MODEL + '.hbjson and its Export report are written beside it.</p>' +
      '<div class="phc-dialog-actions">' + button("Cancel", "dlg-cancel") +
      button("Save", "dlg-save", { cls: "primary" }) + '</div></div></div>';
  }
  if (S.dialog === "replace") {
    return '<div class="mk-backdrop"><div class="phc-dialog mk-native" role="alertdialog">' +
      '<p class="mk-native-tag">Native confirmation (stand-in)</p>' +
      '<h2>Replace the existing METr file, HBJSON and Export report?</h2>' +
      '<ul class="mk-files"><li>' + MODEL + '.metr.json</li><li>' + MODEL + '.hbjson</li><li>' + MODEL +
      ' report</li></ul><div class="phc-dialog-actions">' + button("Cancel", "dlg-cancel") +
      button("Replace", "dlg-replace", { cls: "primary" }) + '</div></div></div>';
  }
  return "";
}

function render() {
  Mockup.strip();
  document.getElementById("app-tabs").innerHTML = ["Zones", "Spaces", "Mechanical", "Site", "Export"]
    .map(function (t) {
      return '<button type="button"' + (t === "Export" ? ' class="is-active" aria-pressed="true"' : "") + '>' + t +
        '</button>';
    }).join("");
  var stage = S.running ? STAGES.filter(function (s) { return s[0] === S.running.stage; })[0][1] : "";
  document.getElementById("pane").innerHTML = header() +
    '<p>Export creates an HBJSON model and an HTML Export report. Export METr also converts that HBJSON ' +
    'to a METr JSON file.</p>' +
    (S.running ? '<p class="phc-export-status is-running" role="status">' + stage + '</p>' : "") +
    readiness() + actions() +
    (S.running ? "" : findingList("Worth checking for METr", S.warnings, true)) +
    lastExport() + dialog();
}

var timer = null;
function run(kind) {
  var order = STAGES.map(function (s) { return s[0]; }).filter(function (s) {
    return kind === "metr" || s !== "converting";
  });
  var i = 0;
  S.running = { kind: kind, stage: order[0] };
  render();
  clearTimeout(timer);
  (function next() {
    timer = setTimeout(function () {
      i += 1;
      if (i < order.length) { S.running.stage = order[i]; render(); next(); return; }
      finish(kind);
    }, 650);
  })();
}
function finish(kind) {
  S.running = null;
  S.last = { kind: kind, ok: !(kind === "metr" && S.journey === 3) };
  render();
  if (S.last.ok) Mockup.notice(kind === "metr" ? "Exported METr, HBJSON and report." : "Exported HBJSON and report.");
}

document.addEventListener("click", function (e) {
  var el = e.target.closest("[data-act]");
  if (!el || el.disabled) return;
  var act = el.getAttribute("data-act");
  if (act === "metr") { S.dialog = "save"; S.kind = "metr"; }
  else if (act === "hbjson") { S.kind = "hbjson"; run("hbjson"); return; }
  else if (act === "dlg-cancel") { S.dialog = null; }
  else if (act === "dlg-save") { S.dialog = "replace"; }
  else if (act === "dlg-replace") { S.dialog = null; run(S.kind); return; }
  else if (act === "cancel") {
    clearTimeout(timer); S.running = null; render();
    Mockup.notice("Export cancelled. Nothing was written."); return;
  } else if (act === "copy") { Mockup.notice("Copied the METr failure details."); return; }
  else if (act === "report") { e.preventDefault(); S.reportOpen = !S.reportOpen; }
  else return;
  render();
});
document.addEventListener("toggle", function (e) {
  if (e.target.classList && e.target.classList.contains("phc-export-advisories")) S.warningsOpen = e.target.open;
}, true);

// `do=` steps for the gallery.
var STEPS = {
  save: function () { S.dialog = "save"; S.kind = "metr"; },
  replace: function () { S.dialog = "replace"; S.kind = "metr"; },
  converting: function () { S.running = { kind: "metr", stage: "converting" }; },
  done: function () { S.last = { kind: "metr", ok: true }; },
  failed: function () { S.last = { kind: "metr", ok: false }; },
  report: function () { S.reportOpen = true; },
  warnings: function () { S.warningsOpen = true; }
};
