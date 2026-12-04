"use strict";
/* The Climate tab: Climate first in the tab row with the panel still opening on Zones, the source cards
   and their states, Set Location with Read from SketchUp Geolocation, and the design temperatures. The page is
   the shipped index.html with the real panel, so what is sent is what the host would receive. */
var assert = require("assert");
var fs = require("fs");
var path = require("path");
var test = require("node:test");
var dom = require("./support/dom_stub");
var panelSource = require("./support/panel_source");

var P = "ph_composer.climate.";
var SITE_UNSET = { latitude_deg: null, longitude_deg: null, elevation_m: null, climate_zone: null,
  hours_from_utc: null, climate_zone_label: null, state: "not_set" };
var SITE_SET = { latitude_deg: 42.75, longitude_deg: -73.8, elevation_m: 84, climate_zone: 15,
  hours_from_utc: -5, climate_zone_label: "5", state: "set" };
var DESIGN_UNSET = { heating_99_c: null, cooling_1_c: null, design_temperature_source: null, state: "not_set",
  warning: null };
var CLIMATE_NONE = { state: "none", origin: null, verdict: null, edited: false };

function completed(value) { return { status: "completed", value: value }; }
function sections(site, design, summary) {
  var result = {};
  result[P + "site"] = completed(site);
  result[P + "design_temperatures"] = completed(design);
  result[P + "summary"] = completed(summary || { site: site.state, climate: CLIMATE_NONE,
    design_temperatures: { state: design.state, warning: design.warning } });
  return result;
}
function snapshot(session, revision, parts, system, decimal) {
  return { product: "PH-Composer", version: "0.1.0-dev", session: session, revision: revision,
    file_name: "house.skp", edit_path: [], sections: parts,
    preferences: { unit_system: system || "SI", dimension_formats: {},
      number_format: decimal === "," ? { decimal: ",", locale: "de-DE" } : { decimal: ".", locale: "en-US" } } };
}

function page(site, design, options) {
  var sent = [];
  var context = {
    document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl,
    innerWidth: 1280, innerHeight: 800, setTimeout: setTimeout, clearTimeout: clearTimeout,
    sketchup: { ph_composer_message: function (message) { sent.push(JSON.parse(message)); } }
  };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["sections/shell", "sections/export", "features/climate/section"]);
  var p = { context: context, modules: modules, panel: modules.panel, sent: sent, session: "session-a", revision: 1,
    site: site || SITE_UNSET, design: design || DESIGN_UNSET, system: (options && options.system) || "SI",
    decimal: (options && options.decimal) || "." };
  p.receive = function (type, payload) { p.panel.receive({ type: type, payload: payload }); };
  p.publish = function () {
    p.receive("panel.snapshot", snapshot(p.session, p.revision, sections(p.site, p.design, p.summary), p.system,
      p.decimal));
  };
  p.publish();
  return p;
}
function pane(p) { return p.context.document.querySelector("[data-pane='climate']"); }
function all(root, selector) { return root.querySelectorAll(selector); }
function byText(root, selector, text) {
  return all(root, selector).filter(function (node) { return node.textContent === text; })[0] || null;
}
function card(p, id) { return pane(p).querySelector("[data-card='" + id + "']"); }
function chip(p, id) { return card(p, id).querySelector(".phc-source-card-chip"); }
function click(node) { node.listeners.click({ preventDefault: function () {} }); }
function type(input, text) { input.value = text; if (input.listeners.input) input.listeners.input({}); }
function key(input, name) {
  input.listeners.keydown({ key: name, preventDefault: function () {}, stopImmediatePropagation: function () {} });
}
function open(p) { p.panel.showTab("climate"); }
function named(p, name) {
  return p.sent.filter(function (message) { return message.payload && message.payload.name === name; });
}
function answer(p, message, outcome, slot) {
  p.receive(slot || "action.result", { request_id: message.payload.request_id, session: p.session, outcome: outcome });
}
function dialog(p) { return p.context.document.querySelector(".climate-set-location"); }
function field(root, label) { return all(root, "[aria-label='" + label + "']")[0]; }
function setButton(root) { return byText(root, "button", "Set Location"); }

test("the panel opens on Zones with Climate first in the tab row (R1, W7)", function () {
  var p = page();
  var tabs = all(p.context.document.body, "[data-tab]").map(function (node) { return node.getAttribute("data-tab"); });
  assert.deepStrictEqual(tabs.slice(0, 2), ["climate", "overview"]);
  var markup = panelSource.markup("index.html");
  assert.ok(markup.indexOf('data-tab="climate">Climate<') < markup.indexOf('data-tab="overview">Zones<'));
  assert.strictEqual(p.panel.state.ui.activeTab, "overview");
  assert.strictEqual(pane(p).hidden, true);
  open(p);
  assert.strictEqual(pane(p).hidden, false);
  assert.ok(byText(pane(p), "h1", "Climate"), "one page header names the tab");
});

test("each card shows its state from the summary; the Hourly weather file card is Planned and inert", function () {
  var p = page();
  open(p);
  assert.strictEqual(chip(p, "site").textContent, "Not set");
  assert.strictEqual(chip(p, "phius").textContent, "Not set");
  assert.strictEqual(chip(p, "design").textContent, "Not set");
  assert.strictEqual(chip(p, "hourly").textContent, "Planned");
  [["incomplete", null, "Incomplete"], ["complete", "pass", "Pass"], ["complete", "fail", "Outside Phius limits"],
    ["complete", "not_checked", "Not checked"]].forEach(function (row) {
    p.summary = { site: "not_set", design_temperatures: { state: "not_set", warning: null },
      climate: { state: row[0], origin: "station", verdict: row[1], edited: false } };
    p.publish();
    assert.strictEqual(chip(p, "phius").textContent, row[2]);
  });
  p.summary = null; p.site = SITE_SET;
  p.design = { heating_99_c: -17.2, cooling_1_c: 30.1, design_temperature_source: null, state: "set", warning: null };
  p.publish();
  assert.strictEqual(chip(p, "site").hidden, true, "a set site shows its values instead of a chip");
  assert.deepStrictEqual(all(card(p, "site"), ".phc-source-card-line").map(function (n) { return n.textContent; }),
    ["42.750° N, 73.800° W · 84\u00a0m", "Climate zone 5 · UTC −5"]);
  assert.strictEqual(chip(p, "design").textContent, "Set");
  p.design = { heating_99_c: -17.2, cooling_1_c: null, design_temperature_source: null, state: "incomplete",
    warning: null };
  p.publish();
  assert.strictEqual(chip(p, "design").textContent, "Incomplete");

  var hourly = card(p, "hourly"), select = pane(p).querySelector(".phc-source-card-select");
  assert.strictEqual(hourly.disabled, true);
  assert.strictEqual(hourly.getAttribute("aria-disabled"), "true");
  dom.dispatch(hourly, { type: "click" });
  assert.strictEqual(card(p, "site").getAttribute("aria-current"), "true", "a click on it selects nothing");
  assert.strictEqual(pane(p).querySelector(".climate-site").hidden, false);
  assert.strictEqual(all(select, "option").filter(function (o) { return o.value === "hourly"; })[0].disabled, true);
  select.value = "hourly"; select.listeners.change({});
  assert.strictEqual(select.value, "site", "the narrow select refuses the Planned card too");
  assert.strictEqual(card(p, "site").getAttribute("aria-current"), "true");
});

test("the selected card is remembered per Model session, and the select follows the cards", function () {
  var p = page();
  open(p);
  click(card(p, "design"));
  assert.strictEqual(pane(p).querySelector(".climate-design").hidden, false);
  assert.strictEqual(pane(p).querySelector(".climate-site").hidden, true);
  assert.strictEqual(pane(p).querySelector(".phc-source-card-select").value, "design");
  p.session = "session-b"; p.publish();
  assert.strictEqual(card(p, "site").getAttribute("aria-current"), "true", "another Model starts on Site location");
  p.session = "session-a"; p.publish();
  assert.strictEqual(card(p, "design").getAttribute("aria-current"), "true");
});

test("Site location reads Not set on a new Model and offers Set Location in the pane and the header", function () {
  var p = page();
  open(p);
  assert.ok(byText(pane(p), "h2", "The site location is not set"));
  var buttons = all(pane(p), "button").filter(function (b) { return b.textContent === "Set Location…"; });
  assert.strictEqual(buttons.length, 2, "the header's primary and the empty state's own");
  click(card(p, "design"));
  assert.strictEqual(all(pane(p), "button").filter(function (b) {
    return b.textContent === "Set Location…" && b.isConnected && !b.closest("[hidden]");
  }).length, 0, "the header offers Set Location only beside the site");
  p.site = SITE_SET; p.publish();
  click(card(p, "site"));
  var facts = all(pane(p), "dd").map(function (n) { return n.textContent; });
  assert.deepStrictEqual(facts, ["42.750°", "-73.800°", "84\u00a0m", "5", "−5"]);
  p.site = Object.assign({}, SITE_SET, { climate_zone: null, climate_zone_label: null, hours_from_utc: null });
  p.publish();
  facts = all(pane(p), "dd").map(function (n) { return n.textContent; });
  assert.deepStrictEqual(facts.slice(3), ["Not set", "Not set"], "each unset one is shown as such");
});

test("true north can be edited with no site location and guards the angle shown when editing began", function () {
  var p = page(SITE_UNSET, null, { decimal: "," });
  open(p);
  var action = P + "site.true_north.update";
  var edit = byText(pane(p), "button", "Edit True North");
  assert.ok(edit);
  assert.strictEqual(pane(p).querySelector(".climate-north-summary").hidden, false);
  click(edit);
  var form = pane(p).querySelector(".climate-north-form");
  var angle = field(form, "Angle from world green axis (°)");
  var save = byText(form, "button", "Save");
  assert.strictEqual(angle.value, "0");
  type(angle, "180,1");
  assert.strictEqual(save.disabled, true);
  type(angle, "−25,5");
  click(card(p, "design"));
  assert.strictEqual(card(p, "site").getAttribute("aria-current"), "true");
  p.panel.showTab("overview");
  assert.strictEqual(p.panel.state.ui.activeTab, "climate");
  p.site = Object.assign({}, SITE_UNSET, { true_north_deg: 15 });
  p.revision += 1;
  p.publish();
  assert.strictEqual(angle.value, "−25,5");
  form.querySelector("form").listeners.submit({ preventDefault: function () {} });
  var message = named(p, action)[0];
  assert.deepStrictEqual(message.payload.params, { true_north_deg: -25.5, expected_true_north_deg: 0 });
  answer(p, message, { status: "refused", code: "target.changed", message: "True north changed since it was read." });
  assert.strictEqual(angle.value, "15");
  assert.strictEqual(save.disabled, true);

  type(angle, "25,5");
  form.querySelector("form").listeners.submit({ preventDefault: function () {} });
  message = named(p, action)[1];
  assert.deepStrictEqual(message.payload.params, { true_north_deg: 25.5, expected_true_north_deg: 15 });
  p.site = Object.assign({}, SITE_UNSET, { true_north_deg: 25.5 });
  p.revision += 1;
  p.publish();
  answer(p, message, completed({ true_north_deg: 25.5 }));
  assert.strictEqual(form.hidden, true);
  assert.strictEqual(pane(p).querySelector(".climate-north-summary").querySelector("p").textContent,
    "25,5° from world green axis (+Y)");

  click(edit);
  type(angle, "50");
  click(byText(form, "button", "Cancel"));
  assert.strictEqual(form.hidden, true);
  assert.strictEqual(named(p, action).length, 2);
  click(card(p, "design"));
  assert.strictEqual(card(p, "design").getAttribute("aria-current"), "true");
});

test("Set Location waits for latitude, longitude and elevation and sends one site.update", function () {
  var p = page();
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  assert.ok(d && d.open, "the dialog opens");
  assert.strictEqual(setButton(d).disabled, true);
  type(field(d, "Latitude"), "42.3233");
  type(field(d, "Longitude"), "-73.3887");
  assert.strictEqual(setButton(d).disabled, true, "a partial site cannot be set");
  type(field(d, "Elevation"), "300");
  assert.strictEqual(setButton(d).disabled, false);
  assert.strictEqual(field(d, "Climate zone").value, "", "an unset zone is not Not defined");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  var updates = named(p, P + "site.update");
  assert.strictEqual(updates.length, 1);
  assert.deepStrictEqual(updates[0].payload.params, { values: { latitude_deg: 42.3233, longitude_deg: -73.3887,
    elevation_m: 300, climate_zone: null, hours_from_utc: null },
  expected_values: { latitude_deg: null, longitude_deg: null, elevation_m: null, climate_zone: null,
    hours_from_utc: null } });
  assert.strictEqual(setButton(d).disabled, true, "single flight");
  answer(p, updates[0], { status: "completed", value: {} });
  assert.strictEqual(dialog(p), null, "a completed write closes the dialog");
});

test("Set Location sends the zone's code and a typed offset, and Enter in the elevation sets it", function () {
  var p = page();
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  type(field(d, "Latitude"), "40"); type(field(d, "Longitude"), "−105"); type(field(d, "Elevation"), "1655");
  field(d, "Climate zone").value = "141";
  type(field(d, "Hours from UTC"), "-7");
  key(field(d, "Elevation"), "Enter");
  var params = named(p, P + "site.update")[0].payload.params.values;
  assert.deepStrictEqual(params, { latitude_deg: 40, longitude_deg: -105, elevation_m: 1655, climate_zone: 141,
    hours_from_utc: -7 });
});

test("a refused Set keeps the dialog and its draft; a stale site puts the Model's values back", function () {
  var p = page();
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  type(field(d, "Latitude"), "95"); type(field(d, "Longitude"), "10"); type(field(d, "Elevation"), "5");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  var first = named(p, P + "site.update");
  assert.strictEqual(first.length, 1);
  answer(p, first[0], { status: "refused", code: "validation.failed", message: "Latitude must be from -90 to 90." });
  assert.ok(dialog(p) && dialog(p).open, "the dialog stays open");
  assert.strictEqual(field(d, "Latitude").value, "95", "the draft is kept");
  assert.ok(byText(d, "div", "Latitude must be from -90 to 90."), "the refusal shows in the dialog");
  type(field(d, "Latitude"), "45");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  var second = named(p, P + "site.update")[1];
  p.site = SITE_SET; p.revision = 2; p.publish();
  answer(p, second, { status: "refused", code: "target.changed", message: "The site changed." });
  assert.ok(dialog(p).open);
  assert.strictEqual(field(d, "Latitude").value, "42.75", "the Model's values return");
  assert.strictEqual(field(d, "Elevation").value, "84");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  assert.deepStrictEqual(named(p, P + "site.update")[2].payload.params.expected_values, {
    latitude_deg: 42.75, longitude_deg: -73.8, elevation_m: 84, climate_zone: 15, hours_from_utc: -5 },
  "the next Set is guarded by what the Model holds now");
});

test("Read from SketchUp Geolocation fills latitude and longitude, never elevation, and writes nothing", function () {
  var p = page();
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  click(byText(d, "button", "Read from SketchUp Geolocation"));
  var reads = named(p, P + "site.geolocation");
  assert.strictEqual(reads.length, 1);
  assert.strictEqual(reads[0].type, "query.invoke");
  answer(p, reads[0], completed({ geolocated: true, latitude_deg: 42.3233, longitude_deg: -73.3887,
    hours_from_utc: null }), "query.result");
  assert.strictEqual(field(d, "Latitude").value, "42.3233");
  assert.strictEqual(field(d, "Longitude").value, "-73.3887");
  assert.strictEqual(field(d, "Elevation").value, "", "elevation is never filled");
  assert.strictEqual(field(d, "Hours from UTC").value, "");
  assert.strictEqual(named(p, P + "site.update").length, 0, "nothing is written until Set");
  assert.strictEqual(setButton(d).disabled, true, "elevation is still needed");

  click(byText(d, "button", "Read from SketchUp Geolocation"));
  answer(p, named(p, P + "site.geolocation")[1], completed({ geolocated: false, latitude_deg: null,
    longitude_deg: null, hours_from_utc: null }), "query.result");
  assert.ok(byText(d, "p", "This SketchUp model has no geolocation."), "board 22's state");
  assert.strictEqual(field(d, "Latitude").value, "42.3233", "an empty read clears nothing");
});

test("design temperatures commit one field at a time, unset when cleared, and warn without refusing", function () {
  var p = page();
  open(p);
  click(card(p, "design"));
  var root = pane(p).querySelector(".climate-design");
  var heating = field(root, "99% heating dry bulb"), cooling = field(root, "1% cooling dry bulb");
  type(heating, "-17.2"); key(heating, "Enter");
  type(cooling, "30.1"); cooling.listeners.blur({});
  var updates = named(p, P + "design_temperatures.update");
  assert.strictEqual(updates.length, 1, "the second commit waits for the first, which carries this revision");
  assert.deepStrictEqual(updates[0].payload.params, { values: { heating_99_c: -17.2 },
    expected_values: { heating_99_c: null } });
  assert.strictEqual(updates[0].payload.expected_revision, 1);
  assert.strictEqual(heating.readOnly, true, "a field is read only while its write is out");
  assert.strictEqual(cooling.readOnly, true, "and while it waits");
  p.design = { heating_99_c: -17.2, cooling_1_c: null, design_temperature_source: null, state: "incomplete",
    warning: null };
  p.revision = 2; p.publish();
  answer(p, updates[0], completed(p.design));
  updates = named(p, P + "design_temperatures.update");
  assert.strictEqual(updates.length, 2, "then the waiting one goes, against the new revision");
  assert.deepStrictEqual(updates[1].payload.params, { values: { cooling_1_c: 30.1 },
    expected_values: { cooling_1_c: null } });
  assert.strictEqual(updates[1].payload.expected_revision, 2);
  assert.strictEqual(heating.readOnly, false);
  p.design = { heating_99_c: -17.2, cooling_1_c: 30.1, design_temperature_source: null, state: "set", warning: null };
  p.revision = 3; p.publish();
  answer(p, updates[1], completed(p.design));

  type(heating, ""); key(heating, "Enter");
  assert.deepStrictEqual(named(p, P + "design_temperatures.update")[2].payload.params,
    { values: { heating_99_c: null }, expected_values: { heating_99_c: -17.2 } }, "clearing a field unsets it");
  answer(p, named(p, P + "design_temperatures.update")[2], completed(p.design));

  var source = field(root, "Source (optional)");
  type(source, "ASHRAE 2021, Albany"); source.listeners.blur({});
  assert.deepStrictEqual(named(p, P + "design_temperatures.update")[3].payload.params,
    { values: { design_temperature_source: "ASHRAE 2021, Albany" },
      expected_values: { design_temperature_source: null } });

  p.design = { heating_99_c: 31, cooling_1_c: 30.1, design_temperature_source: null, state: "set",
    warning: "climate.heating_not_below_cooling" };
  p.publish();
  var warning = root.querySelector(".climate-design-warning");
  assert.strictEqual(warning.hidden, false);
  assert.ok(/at or above the cooling/.test(warning.textContent));
  assert.strictEqual(heating.value, "31", "the value saved and shows");
});

test("a half-typed design temperature is not sent or lost by a repaint", function () {
  var p = page();
  open(p);
  click(card(p, "design"));
  var root = pane(p).querySelector(".climate-design");
  var heating = field(root, "99% heating dry bulb");
  type(heating, "-1");
  p.revision = 4; p.publish(); p.publish();
  assert.strictEqual(named(p, P + "design_temperatures.update").length, 0);
  assert.strictEqual(heating.value, "-1");
  assert.strictEqual(field(pane(p).querySelector(".climate-design"), "99% heating dry bulb"), heating,
    "the field is the same node");
});

test("IP and SI: elevation in feet and temperatures in Fahrenheit are stored in SI", function () {
  var p = page(null, null, { system: "IP" });
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  type(field(d, "Latitude"), "42"); type(field(d, "Longitude"), "-73"); type(field(d, "Elevation"), "1000");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  var elevation = named(p, P + "site.update")[0].payload.params.values.elevation_m;
  assert.ok(Math.abs(elevation - 304.8) < 1e-9, String(elevation));
  answer(p, named(p, P + "site.update")[0], completed({}));

  click(card(p, "design"));
  var heating = field(pane(p).querySelector(".climate-design"), "99% heating dry bulb");
  type(heating, "5"); key(heating, "Enter");
  var celsius = named(p, P + "design_temperatures.update")[0].payload.params.values.heating_99_c;
  assert.ok(Math.abs(celsius - -15) < 1e-9, String(celsius));

  p.site = SITE_SET;
  p.design = { heating_99_c: -15, cooling_1_c: 30, design_temperature_source: null, state: "set", warning: null };
  p.publish();
  answer(p, named(p, P + "design_temperatures.update")[0], completed(p.design));
  assert.strictEqual(all(card(p, "site"), ".phc-source-card-line")[0].textContent,
    "42.750° N, 73.800° W · 275.59\u00a0ft");
  assert.strictEqual(all(card(p, "design"), ".phc-source-card-line")[0].textContent,
    "99% heating 5\u00a0°F · 1% cooling 86\u00a0°F");
  assert.strictEqual(heating.value, "5");
});

test("an export finding opens the Climate tab at the card that fixes it", function () {
  var p = page();
  p.panel.navigate("climate", { code: "climate.zone_not_set" });
  assert.strictEqual(p.panel.state.ui.activeTab, "climate");
  assert.strictEqual(card(p, "site").getAttribute("aria-current"), "true");
  p.panel.navigate("climate", { code: "climate.incomplete" });
  assert.strictEqual(card(p, "phius").getAttribute("aria-current"), "true");
  assert.strictEqual(pane(p).querySelector(".climate-phius").hidden, false);
  assert.strictEqual(p.panel.tabFor("ph_composer.climate.export.site").tab, "climate",
    "the Export tab's Open Climate reaches this tab");
});

test("the climate zone labels match the Ruby list the Model's codes come from", function () {
  var ruby = fs.readFileSync(path.join(__dirname, "..", "src", "ph_composer", "features", "climate", "site",
    "climate_zones.rb"), "utf8");
  var pairs = [], expression = /(\d+) => "([^"]+)"/g, match;
  while ((match = expression.exec(ruby))) pairs.push([Number(match[1]), match[2]]);
  var p = page();
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var options = all(field(dialog(p), "Climate zone"), "option").slice(1).map(function (option) {
    return [Number(option.value), option.textContent];
  });
  assert.deepStrictEqual(options, pairs);
});

test("the Export tab's Open Climate carries the finding's code to the card that fixes it", function () {
  var p = page();
  p.panel.showTab("export");
  var requests = p.sent.filter(function (m) { return m.type === "export.preflight" || m.type === "export.latest"; });
  p.receive("export.result", { request_id: requests[0].payload.request_id, session: p.session, outcome: {
    status: "completed", value: { repairs: [], findings: [{ code: "climate.utc_offset_not_set", blocks_export: false,
      section: "ph_composer.climate.export.site", object_id: "Site", message: "Hours from UTC is not set." }] } } });
  p.receive("export.result", { request_id: requests[1].payload.request_id, session: p.session,
    outcome: { status: "completed", value: null } });
  click(card(p, "design"));
  var open = all(p.context.document.querySelector("[data-section='export']"), "button").filter(function (b) {
    return b.textContent.indexOf("Open ") === 0;
  })[0];
  assert.ok(open, "the finding offers a way to its tab");
  click(open);
  assert.strictEqual(p.panel.state.ui.activeTab, "climate");
  assert.strictEqual(card(p, "site").getAttribute("aria-current"), "true", "it lands on Site location");
});

test("a design temperature is guarded by its value when typing began; a refusal shows the Model's", function () {
  var p = page(null, { heating_99_c: -10, cooling_1_c: 30, design_temperature_source: "Old note", state: "set",
    warning: null });
  open(p);
  click(card(p, "design"));
  var root = pane(p).querySelector(".climate-design"), heating = field(root, "99% heating dry bulb");
  type(heating, "-12");
  p.design = Object.assign({}, p.design, { heating_99_c: -11 }); p.revision = 2; p.publish();
  assert.strictEqual(heating.value, "-12", "the draft stays while another writer changes the value");
  key(heating, "Enter");
  var update = named(p, P + "design_temperatures.update")[0];
  assert.deepStrictEqual(update.payload.params,
    { values: { heating_99_c: -12 }, expected_values: { heating_99_c: -10 } },
    "guarded by what the user was looking at, so the change elsewhere is not overwritten");
  answer(p, update, { status: "refused", code: "target.changed", message: "The value changed." });
  assert.strictEqual(heating.value, "-11", "the refusal leaves the Model's value in the field");
  assert.strictEqual(heating.readOnly, false);

  var source = field(root, "Source (optional)");
  type(source, "Draft note");
  key(source, "Escape");
  assert.strictEqual(source.value, "Old note", "Escape puts the saved note back");
  source.listeners.blur({});
  assert.strictEqual(named(p, P + "design_temperatures.update").length, 1, "and nothing is sent");
  type(source, "New note"); key(source, "Enter");
  assert.deepStrictEqual(named(p, P + "design_temperatures.update")[1].payload.params,
    { values: { design_temperature_source: "New note" }, expected_values: { design_temperature_source: "Old note" } });
});

test("Set Location says what it cannot read, and a failed geolocation read says so", function () {
  var p = page();
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  type(field(d, "Latitude"), "40"); type(field(d, "Longitude"), "-105"); type(field(d, "Elevation"), "1655");
  type(field(d, "Hours from UTC"), "-5.5");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  assert.strictEqual(named(p, P + "site.update").length, 0);
  assert.ok(byText(d, "div", "Enter hours from UTC as a whole number, such as -5."));
  type(field(d, "Latitude"), "north");
  assert.strictEqual(setButton(d).disabled, true, "a latitude that is not a number is not present");
  click(byText(d, "button", "Read from SketchUp Geolocation"));
  answer(p, named(p, P + "site.geolocation")[0], { status: "failed", message: "SketchUp could not be read." },
    "query.result");
  assert.ok(byText(d, "p", "SketchUp could not be read."));
  d.listeners.cancel({ preventDefault: function () {} });
  assert.strictEqual(dialog(p), null, "Escape closes it with nothing written");
  assert.strictEqual(named(p, P + "site.update").length, 0);
});

test("Set Location takes a site below sea level, in SI and IP", function () {
  ["SI", "IP"].forEach(function (system) {
    var p = page(null, null, { system: system });
    open(p);
    click(byText(pane(p), "button", "Set Location…"));
    var d = dialog(p);
    type(field(d, "Latitude"), "52.4"); type(field(d, "Longitude"), "4.8"); type(field(d, "Elevation"), "-10");
    assert.strictEqual(setButton(d).disabled, false, system + ": a negative elevation is a site");
    d.querySelector("form").listeners.submit({ preventDefault: function () {} });
    var elevation = named(p, P + "site.update")[0].payload.params.values.elevation_m;
    assert.ok(Math.abs(elevation - (system === "SI" ? -10 : -3.048)) < 1e-9, String(elevation));
  });
});

test("coordinates are read and shown in the panel's decimal comma", function () {
  var p = page(null, null, { decimal: "," });
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  type(field(d, "Latitude"), "42,75"); type(field(d, "Longitude"), "-73,8"); type(field(d, "Elevation"), "84");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  var values = named(p, P + "site.update")[0].payload.params.values;
  assert.strictEqual(values.latitude_deg, 42.75);
  assert.strictEqual(values.longitude_deg, -73.8);
  answer(p, named(p, P + "site.update")[0], completed({}));
  click(byText(pane(p), "button", "Set Location…"));
  click(byText(dialog(p), "button", "Read from SketchUp Geolocation"));
  answer(p, named(p, P + "site.geolocation")[0], completed({ geolocated: true, latitude_deg: 42.3233,
    longitude_deg: -73.3887, hours_from_utc: null }), "query.result");
  assert.strictEqual(field(dialog(p), "Latitude").value, "42,3233");
});

test("a design edit that sends nothing lets go of its guard", function () {
  var p = page(null, { heating_99_c: -10, cooling_1_c: 30, design_temperature_source: "Note", state: "set",
    warning: null });
  open(p);
  click(card(p, "design"));
  var root = pane(p).querySelector(".climate-design"), heating = field(root, "99% heating dry bulb");
  type(heating, "-10.0"); key(heating, "Enter");
  assert.strictEqual(named(p, P + "design_temperatures.update").length, 0, "the same value sends nothing");
  p.design = Object.assign({}, p.design, { heating_99_c: -11 }); p.revision = 2; p.publish();
  assert.strictEqual(heating.value, "-11");
  type(heating, "-12"); key(heating, "Enter");
  assert.deepStrictEqual(named(p, P + "design_temperatures.update")[0].payload.params.expected_values,
    { heating_99_c: -11 }, "the next edit is guarded by what the field showed then");
  var source = field(root, "Source (optional)");
  type(source, "Note"); source.listeners.blur({});
  p.design = Object.assign({}, p.design, { design_temperature_source: "Other" }); p.publish();
  answer(p, named(p, P + "design_temperatures.update")[0], completed(p.design));
  type(source, "Third"); key(source, "Enter");
  assert.deepStrictEqual(named(p, P + "design_temperatures.update")[1].payload.params.expected_values,
    { design_temperature_source: "Other" });
});

test("a stale revision after the site changed puts the Model's values back in Set Location", function () {
  var p = page();
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  type(field(d, "Latitude"), "45"); type(field(d, "Longitude"), "10"); type(field(d, "Elevation"), "5");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  p.site = SITE_SET; p.revision = 2; p.publish();
  answer(p, named(p, P + "site.update")[0], { status: "refused", code: "revision.stale", message: "Stale." });
  assert.strictEqual(field(d, "Latitude").value, "42.75");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  assert.strictEqual(named(p, P + "site.update")[1].payload.params.expected_values.latitude_deg, 42.75);
});

test("a design draft cancelled or committed unchanged shows the Model's newer value and is guarded by it", function () {
  ["Escape", "Enter"].forEach(function (ending) {
    var p = page(null, { heating_99_c: -10, cooling_1_c: 30, design_temperature_source: null, state: "set",
      warning: null });
    open(p);
    click(card(p, "design"));
    var heating = field(pane(p).querySelector(".climate-design"), "99% heating dry bulb");
    type(heating, ending === "Escape" ? "-13" : "-10.0");
    p.design = Object.assign({}, p.design, { heating_99_c: -11 }); p.revision = 2; p.publish();
    key(heating, ending);
    assert.strictEqual(named(p, P + "design_temperatures.update").length, 0, ending + " sends nothing");
    assert.strictEqual(heating.value, "-11", ending + " shows the Model's value");
    type(heating, "-12"); key(heating, "Enter");
    assert.deepStrictEqual(named(p, P + "design_temperatures.update")[0].payload.params.expected_values,
      { heating_99_c: -11 }, ending + ": guarded by what the field showed");
  });
});

/* The outline map in Set Location. A test sets the drawing's laid-out rectangle, which the stub otherwise
   reports as empty. */
var MAP_RECT = { left: 0, top: 0, right: 560, bottom: 380, width: 560, height: 380, x: 0, y: 0 };
function mapOf(d) { return d.querySelector(".phc-outline-map-drawing"); }
function pressMap(d, x, y) {
  var svg = mapOf(d);
  svg.rect = MAP_RECT;
  var base = { clientX: x, clientY: y, button: 0, isPrimary: true, pointerId: 7, target: svg,
    preventDefault: function () {} };
  svg.listeners.pointerdown(Object.assign({ type: "pointerdown" }, base));
  svg.listeners.pointerup(Object.assign({ type: "pointerup" }, base));
}
function pinOf(d) {
  var pin = d.querySelector(".phc-outline-map-site");
  return pin ? pin.getAttribute("transform") : null;
}
function station(latitude, longitude) {
  return completed({ state: "complete", missing: [], edited_cells: [], limit_check: null,
    climate: { id: "climate-1", values: { name: "Northfield Regional", station_latitude_deg: latitude,
      station_longitude_deg: longitude, station_elevation_m: 90 } } });
}
/* The summary of a Model holding a climate, so Set Location reads its station. */
function withClimate(p) {
  p.summary = { site: p.site.state, design_temperatures: { state: "not_set", warning: null },
    climate: { state: "complete", origin: "station", verdict: "pass", edited: false } };
  p.publish();
  return p;
}
function passing() {
  return completed({ limit_check: { verdict: "pass", reason: null, distance_km: 8, elevation_difference_m: 6,
    distance_ok: true, elevation_ok: true } });
}
function failing(distance, elevation) {
  return completed({ limit_check: { verdict: "fail", reason: null, distance_km: distance,
    elevation_difference_m: elevation, distance_ok: distance <= 80.4672, elevation_ok: elevation <= 121.92 } });
}

test("a click on the map fills latitude and longitude, and typed values move the pin", function () {
  var p = page();
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  assert.ok(mapOf(d), "the map is in the dialog");
  assert.strictEqual(pinOf(d), null, "no pin before a site");
  pressMap(d, 280, 190);
  var latitude = field(d, "Latitude").value, longitude = field(d, "Longitude").value;
  assert.match(latitude, /^\d{2}(\.\d{1,4})?$/);
  assert.match(longitude, /^-\d{2,3}(\.\d{1,4})?$/);
  assert.ok(Number(latitude) > 24 && Number(latitude) < 52 && Number(longitude) > -126 && Number(longitude) < -66,
    "the map opens on North America with no site");
  var placed = pinOf(d);
  assert.ok(placed, "the click placed the pin");
  assert.strictEqual(named(p, P + "site.update").length, 0, "a click writes nothing");
  type(field(d, "Latitude"), "40.5");
  assert.notStrictEqual(pinOf(d), placed, "typing moved the pin");
  type(field(d, "Longitude"), "");
  assert.strictEqual(pinOf(d), null, "a missing longitude takes the pin away");
});

test("a click on the map fills coordinates in the panel's decimal comma", function () {
  var p = page(SITE_SET, null, { decimal: "," });
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  assert.ok(pinOf(d), "the set site has its pin");
  pressMap(d, 100, 100);
  assert.match(field(d, "Latitude").value, /^\d{2},\d{1,4}$/);
});

test("with an attached station the map shows it and its ring, and warns before a site that fails it", function () {
  var p = withClimate(page(SITE_SET));
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  var reads = named(p, P + "climate.get");
  assert.strictEqual(reads.length, 1);
  assert.strictEqual(reads[0].type, "query.invoke");
  answer(p, reads[0], station(42.8, -73.7), "query.result");
  var marker = d.querySelector("[data-point='station']");
  assert.ok(marker, "the station is a marker");
  assert.strictEqual(d.querySelector(".phc-outline-map-ring").children[1].textContent, "50 mi from the station");
  var previews = named(p, P + "site.preview_limit_check");
  assert.strictEqual(previews.length, 1, "the open site is checked");
  assert.deepStrictEqual(previews[0].payload.params, { latitude_deg: 42.75, longitude_deg: -73.8, elevation_m: 84 });
  answer(p, previews[0], completed({ limit_check: { verdict: "pass", reason: null, distance_km: 8.2,
    elevation_difference_m: 6, distance_ok: true, elevation_ok: true } }), "query.result");
  var warning = d.querySelector(".climate-limit-warning");
  assert.strictEqual(warning.hidden, true, "no warning for a passing site");

  type(field(d, "Latitude"), "43.56");
  type(field(d, "Longitude"), "-72.87");
  previews = named(p, P + "site.preview_limit_check");
  assert.strictEqual(previews.length, 2, "one request while the first is out");
  type(field(d, "Longitude"), "-72.9");
  assert.strictEqual(named(p, P + "site.preview_limit_check").length, 2, "single flight");
  answer(p, previews[1], failing(131, 6), "query.result");
  assert.strictEqual(warning.hidden, true, "an answer for values no longer typed is not shown");
  previews = named(p, P + "site.preview_limit_check");
  assert.strictEqual(previews.length, 3, "the newer values are asked about when the answer lands");
  assert.strictEqual(previews[2].payload.params.longitude_deg, -72.9);
  answer(p, previews[2], failing(131, 6), "query.result");
  assert.strictEqual(warning.hidden, false);
  assert.strictEqual(warning.textContent, "At this site Northfield Regional, the attached station, is outside the " +
    "Phius limits: 131 km away, over 50 mi. The station stays attached and will read Outside Phius limits.");
  assert.strictEqual(d.querySelector("[data-point='station']").getAttribute("data-tone"), "warning");
  assert.strictEqual(setButton(d).disabled, false, "Set still saves");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  assert.strictEqual(named(p, P + "site.update").length, 1);
});

test("an elevation alone outside the limit warns, naming the elevation", function () {
  var p = withClimate(page(SITE_SET));
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  answer(p, named(p, P + "climate.get")[0], station(42.8, -73.7), "query.result");
  answer(p, named(p, P + "site.preview_limit_check")[0], failing(8, 300), "query.result");
  assert.strictEqual(d.querySelector(".climate-limit-warning").textContent, "At this site Northfield Regional, the " +
    "attached station, is outside the Phius limits: 300 m apart in elevation, over 400 ft. The station stays " +
    "attached and will read Outside Phius limits.");
});

test("a climate typed without station coordinates, or none, puts nothing on the map and asks no check", function () {
  [station(null, null), null].forEach(function (outcome) {
      var p = outcome ? withClimate(page(SITE_SET)) : page(SITE_SET);
      open(p);
      click(byText(pane(p), "button", "Set Location…"));
      var d = dialog(p);
      if (outcome) {
        assert.strictEqual(setButton(d).disabled, true, "Set waits for the station read");
        answer(p, named(p, P + "climate.get")[0], outcome, "query.result");
      } else {
        assert.strictEqual(named(p, P + "climate.get").length, 0, "no climate, no read");
      }
      assert.strictEqual(setButton(d).disabled, false);
      type(field(d, "Latitude"), "43.1");
      assert.strictEqual(d.querySelectorAll("[data-point]").length, 0);
      assert.strictEqual(d.querySelectorAll(".phc-outline-map-ring").length, 0);
      assert.strictEqual(named(p, P + "site.preview_limit_check").length, 0);
      assert.strictEqual(d.querySelector(".climate-limit-warning").hidden, true);
    });
});

test("the map's ring is drawn at the limit check's distance", function () {
  var vectors = JSON.parse(fs.readFileSync(path.join(__dirname, "support", "map_ring_vectors.json"), "utf8"));
  var p = page();
  assert.strictEqual(p.modules["features/climate/shared"].DISTANCE_LIMIT_KM, vectors.radius_km);
});

test("a check that fails says so, and a station read after the user moved the map leaves the view alone", function () {
  var p = withClimate(page(SITE_SET));
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  var svg = mapOf(d);
  svg.rect = MAP_RECT;
  var base = { button: 0, isPrimary: true, pointerId: 3, target: svg, preventDefault: function () {} };
  svg.listeners.pointerdown(Object.assign({ type: "pointerdown", clientX: 100, clientY: 100 }, base));
  svg.listeners.pointermove(Object.assign({ type: "pointermove", clientX: 200, clientY: 160 }, base));
  svg.listeners.pointerup(Object.assign({ type: "pointerup", clientX: 200, clientY: 160 }, base));
  var transform = d.querySelector(".phc-outline-map-borders").getAttribute("transform");
  answer(p, named(p, P + "climate.get")[0], station(42.8, -73.7), "query.result");
  assert.strictEqual(d.querySelector(".phc-outline-map-borders").getAttribute("transform"), transform);
  assert.ok(d.querySelector("[data-point='station']"));
  answer(p, named(p, P + "site.preview_limit_check")[0], { status: "failed", message: "The Model could not be read." },
    "query.result");
  var warning = d.querySelector(".climate-limit-warning");
  assert.strictEqual(warning.hidden, false);
  assert.strictEqual(warning.textContent, "The Phius limit check could not be run for this site: The Model could not " +
    "be read.");
});

test("with a station, Set waits for the check at the values typed; a failing site can still be set", function () {
  var p = withClimate(page(SITE_SET));
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  answer(p, named(p, P + "climate.get")[0], station(42.8, -73.7), "query.result");
  assert.strictEqual(setButton(d).disabled, true, "the open site's check is out");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  assert.strictEqual(named(p, P + "site.update").length, 0, "Enter sends nothing before the check");
  answer(p, named(p, P + "site.preview_limit_check")[0], failing(8, 6), "query.result");
  type(field(d, "Latitude"), "44.9");
  assert.strictEqual(setButton(d).disabled, true, "a new site waits for its own check");
  answer(p, named(p, P + "site.preview_limit_check")[1], failing(240, 6), "query.result");
  assert.strictEqual(d.querySelector(".climate-limit-warning").hidden, false);
  assert.strictEqual(setButton(d).disabled, false, "the warning shows, and Set still saves");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  assert.strictEqual(named(p, P + "site.update").length, 1);
});

test("a failed station read is said, and another change to the Model reads the station again", function () {
  var p = withClimate(page(SITE_SET));
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  answer(p, named(p, P + "climate.get")[0], { status: "failed", message: "The record could not be read." },
    "query.result");
  var warning = d.querySelector(".climate-limit-warning");
  assert.strictEqual(warning.hidden, false);
  assert.strictEqual(warning.textContent, "The attached station could not be read, so the Phius limit check is not " +
    "shown: The record could not be read.");
  p.revision += 1;
  p.publish();
  var reads = named(p, P + "climate.get");
  assert.strictEqual(reads.length, 2, "a new revision reads the station again");
  answer(p, reads[1], station(42.8, -73.7), "query.result");
  assert.ok(d.querySelector("[data-point='station']"));
  answer(p, named(p, P + "site.preview_limit_check")[0], passing(), "query.result");
  assert.strictEqual(warning.hidden, true);
  p.revision += 1;
  p.publish();
  assert.strictEqual(setButton(d).disabled, true, "the old station's check no longer counts");
  assert.strictEqual(d.querySelectorAll("[data-point]").length, 0);
});

test("a climate attached as the first change after opening with none is read and checked", function () {
  var p = page(SITE_SET);
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  assert.strictEqual(named(p, P + "climate.get").length, 0, "no climate, no read");
  p.revision += 1;
  withClimate(p);
  var reads = named(p, P + "climate.get");
  assert.strictEqual(reads.length, 1, "the attached station is read");
  answer(p, reads[0], station(42.8, -73.7), "query.result");
  assert.ok(d.querySelector("[data-point='station']"));
  assert.strictEqual(named(p, P + "site.preview_limit_check").length, 1, "the open site is checked against it");
});

test("a climate replaced while Set is out is read again once Set refuses as stale", function () {
  var p = withClimate(page(SITE_SET));
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  answer(p, named(p, P + "climate.get")[0], station(42.8, -73.7), "query.result");
  answer(p, named(p, P + "site.preview_limit_check")[0], passing(), "query.result");
  type(field(d, "Elevation"), "90");
  answer(p, named(p, P + "site.preview_limit_check")[1], passing(), "query.result");
  d.querySelector("form").listeners.submit({ preventDefault: function () {} });
  assert.strictEqual(named(p, P + "site.update").length, 1);
  p.revision += 1; p.publish();
  answer(p, named(p, P + "site.update")[0], { status: "refused", code: "revision.stale", message: "Stale." });
  var reads = named(p, P + "climate.get");
  assert.strictEqual(reads.length, 2, "the replacement's station is read");
  assert.strictEqual(setButton(d).disabled, true, "the old station's check no longer counts");
  assert.strictEqual(d.querySelectorAll("[data-point]").length, 0);
  answer(p, reads[1], station(44.1, -71.2), "query.result");
  var previews = named(p, P + "site.preview_limit_check");
  assert.strictEqual(previews.length, 3, "the typed site is checked against the replacement");
  answer(p, previews[2], failing(190, 6), "query.result");
  assert.strictEqual(d.querySelector(".climate-limit-warning").hidden, false);
});

test("an elevation draft cancelled with Escape repaints the check for the elevation shown", function () {
  var p = withClimate(page(SITE_SET));
  open(p);
  click(byText(pane(p), "button", "Set Location…"));
  var d = dialog(p);
  answer(p, named(p, P + "climate.get")[0], station(42.8, -73.7), "query.result");
  answer(p, named(p, P + "site.preview_limit_check")[0], passing(), "query.result");
  type(field(d, "Elevation"), "500");
  answer(p, named(p, P + "site.preview_limit_check")[1], failing(8, 416), "query.result");
  assert.strictEqual(d.querySelector(".climate-limit-warning").hidden, false);
  key(field(d, "Elevation"), "Escape");
  assert.strictEqual(field(d, "Elevation").value, "84");
  assert.strictEqual(d.querySelector(".climate-limit-warning").hidden, true, "the 500 m warning goes");
  assert.strictEqual(setButton(d).disabled, true, "Set waits for the check at 84 m");
  var previews = named(p, P + "site.preview_limit_check");
  assert.strictEqual(previews[2].payload.params.elevation_m, 84);
  answer(p, previews[2], passing(), "query.result");
  assert.strictEqual(setButton(d).disabled, false);
});

