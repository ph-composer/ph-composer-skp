"use strict";

/* Doors, through-wall equipment and opaque panels in the Window Types tab: the card's Export as and U-value rows, the
   totals, the drawing, the Installs editor, the rail, the U-Values audit and the change each control sends. The Types
   are the answers Ruby writes to tests/fixtures/windows/opaque_panel.json (tests/ruby/window_opaque_panel_test.rb).
   Synthetic records only. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");
var OPAQUE = require("../fixtures/windows/opaque_panel.json");

var SESSION = "session-a";
var PREFIX = "ph_composer.windows.";
var open = [];
test.afterEach(function () { open.splice(0).forEach(function (view) { view.dispose(); }); });

function plain(value) { return JSON.parse(JSON.stringify(value)); }

// A node's text and its shown children's: the stub keeps each node's own.
function words(node) {
  if (node.hidden) return "";
  return [node.textContent || ""].concat(node.children.map(words)).join(" ").replace(/\s+/g, " ").trim();
}

function mount(name, options) {
  var settings = options || {};
  var context = { document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl, innerWidth: 1280,
    innerHeight: 800, setTimeout: function () { return 0; }, clearTimeout: function () {} };
  context.window = context;
  dom.attachEvents(context);
  var notices = [], shown = null;
  // The panel paints its sections again, at once, for each notice it shows or takes down.
  function repaint() { if (shown) api.view.render(shown); }
  var modules = panelSource.start(context, ["features/windows/editor", "unit_preferences"], { panel: {
    notify: function (text, tone, action) { notices.push(text); notices.action = action; repaint(); },
    withdraw: function (text) {
      if (notices[notices.length - 1] !== text) return;
      notices.withdrawn = text;
      repaint();
    },
    repaint: function () {}, navigate: function () {}, setPreference: function () {} } });
  modules.unit_preferences.replace({ unit_system: settings.units || "SI",
    number_format: { decimal: ".", locale: "en-US" } });
  var root = context.document.body.appendChild(dom.element("section"));
  var sent = [];
  var api = { sent: sent, notices: notices, data: plain(OPAQUE), revision: 1, document: context.document,
    preferences: modules.unit_preferences };
  api.view = new modules["features/windows/editor"].View(root, SESSION, function (type, payload) {
    sent.push({ type: type, payload: payload });
  });
  open.push(api.view);
  api.render = function (result) {
    var sections = {};
    ["types", "frames", "glazings", "psi_install_types", "settings"].forEach(function (kind) {
      sections[PREFIX + kind] = { status: "completed", value: api.data[kind] };
    });
    sections[PREFIX + "units"] = { status: "completed", value: { units: [] } };
    shown = { session: SESSION, revision: api.revision, sections: sections, ui: { activeTab: "windows",
      actionResult: result || null, viewResults: {}, queryResults: {}, setupResults: {} } };
    api.view.render(shown);
  };
  api.type = function () {
    return api.data.types.records.filter(function (row) { return row.values.name.indexOf(name) === 0; })[0];
  };
  api.answer = function (outcome) {
    api.revision += 1;
    api.render({ request_id: sent[sent.length - 1].payload.request_id, session: SESSION,
      outcome: Object.assign({ status: "completed", revision: api.revision }, outcome) });
  };
  api.view.active = api.type().id;
  api.render();
  api.cell = function (index) { return api.view.record().elements[index || 0]; };
  api.card = function (index) { return api.view.cards[api.cell(index).id]; };
  api.rows = function (index) {
    return api.card(index).content.children.slice(1).filter(function (row) { return !row.hidden; }).map(words);
  };
  api.metrics = function () {
    return api.view.headerMetrics.children.filter(function (node) { return !node.hidden; }).map(words);
  };
  api.params = function () { return sent[sent.length - 1].payload.params; };
  return api;
}

function choose(select, value) {
  select.value = value;
  select.listeners.change({});
}
function type(input, text) {
  input.value = text;
  input.listeners.input({});
  input.listeners.keydown({ key: "Enter", preventDefault: function () {} });
}

test("the choices, the defaults and the limits are Ruby's", function () {
  var context = {};
  context.window = context;
  var name = "features/windows/element_export.pure";
  var rules = panelSource.start(context, [name])[name];
  function ids(entries) { return plain(entries.map(function (entry) { return entry.id; })); }
  assert.deepStrictEqual({ choices: ids(rules.CHOICES), u_sources: ids(rules.U_SOURCES),
    defaults: plain(rules.DEFAULTS), max_u_w_m2k: rules.MAX_U_W_M2K, r2_u_w_m2k: rules.R2_U_W_M2K }, OPAQUE.rules);
});

test("a door as a window reads Panel and Uw, and as an opaque door adds its worked-out U-value", function () {
  var asWindow = mount("101"), asDoor = mount("102");
  assert.deepStrictEqual(asWindow.rows().map(function (row) { return row.split(" ").slice(0, 2).join(" "); }),
    ["Export as", "Panel Insulated", "Top Frame", "Right Frame", "Bottom Frame", "Left Frame", "Operation Not"]);
  assert.deepStrictEqual(asWindow.metrics(), ["U w W/(m² K) 1.209", "U w,installed W/(m² K) 1.335"]);
  assert.strictEqual(words(asWindow.card().value), "U w 1.209");
  assert.match(asDoor.rows()[1], /1\.209 W\/\(m² K\), worked out from the rows below$/);
  assert.strictEqual(asDoor.rows().length, 8);
  assert.deepStrictEqual(asDoor.metrics(), ["U opaque W/(m² K) 1.209", "U opaque,installed W/(m² K) 1.335"]);
  assert.strictEqual(words(asDoor.card().value), "U opaque 1.209");
});

test("a rated element shows its value and one row an edge, naming the installation, and needs no product", function () {
  var door = mount("103"), sleeve = mount("301");
  assert.deepStrictEqual(door.rows().slice(2).map(function (row) { return row.replace(/ —/g, ""); }),
    ["Top Edge Psi-Install Type: Model default 0.04", "Right Edge Psi-Install Type: Model default 0.04",
      "Bottom Edge Psi-Install Type: Model default 0.04", "Left Edge Psi-Install Type: Model default 0.04"]);
  assert.strictEqual(door.card().exporting.field.input.value, "1.2");
  assert.match(sleeve.rows()[2], /^Top Edge Psi-Install Type: Sleeve edge/);
  assert.deepStrictEqual(sleeve.card().exporting.source.children.map(function (option) { return option.textContent; }),
    ["Rated"]);
  [door, sleeve].forEach(function (api) {
    assert.strictEqual(api.view.root.querySelectorAll(".is-incomplete").length, 0);
    assert.strictEqual(api.card().findings.hidden, true);
  });
});

test("a Type with a door and a sidelight totals each apart and says what the shared edge is", function () {
  var mixed = mount("105");
  assert.deepStrictEqual(mixed.metrics(), ["U w W/(m² K) 0.987", "U w,installed W/(m² K) 1.114",
    "U opaque W/(m² K) 1.209"]);
  assert.strictEqual(words(mixed.card(0).value), "U opaque 1.209");
  assert.strictEqual(words(mixed.card(1).value), "U w 0.987");
  assert.strictEqual(mixed.view.installName(mixed.cell(0), "right", { install: { source: "shared" } }), "Shared edge");
});

test("each U-value an opaque element cannot export is flagged on its own row, with the way out", function () {
  function flag(api) { return api.card().exporting.uRow.flag.getAttribute("aria-label"); }
  var blank = mount("104"), glazed = mount("106"), metal = mount("201"), better = mount("302");
  assert.strictEqual(flag(blank), "Missing: U-value");
  assert.strictEqual(flag(glazed), "The glazing lets sun in (g-value 0.5). Choose a panel with a g-value of 0, or " +
    "enter the rated U-value.");
  assert.deepStrictEqual(glazed.metrics(), ["U opaque W/(m² K) —", "U opaque,installed W/(m² K) —"]);
  assert.strictEqual(words(glazed.card().value), "U opaque —");
  assert.strictEqual(flag(metal), "An opaque element can export a U-value above 0 and up to 5.5 W/(m² K). Choose " +
    "other products, or enter the rated U-value.");
  assert.strictEqual(flag(better), "");
  assert.strictEqual(words(better.card().findings), "Better than R-2 (2.839 W/(m² K)). Phius takes a louver at R-2 " +
    "at most. This does not block Export.");
});

test("the rail marks what blocks export and leaves out the R-2 advice", function () {
  var api = mount("101");
  var flagged = api.view.list.querySelectorAll(".window-type-row").filter(function (row) {
    return row.querySelector(".window-type-flag");
  }).map(function (row) { return row.children[0].textContent.slice(0, 3); });
  assert.deepStrictEqual(flagged, ["104", "106", "201", "303"]);
});

test("a sleeve with no size yet still shows its rated value", function () {
  var api = mount("303");
  assert.strictEqual(api.card().exporting.field.input.value, "2.839");
  assert.match(api.rows()[2], /^Top Edge Psi-Install Type: Sleeve edge/);
});

test("Export as and the U-value source send the choice whole, and never a window's source", function () {
  var api = mount("101"), rows = api.card().exporting;
  choose(rows.choice, "opaque_door");
  assert.strictEqual(api.sent[0].payload.name, PREFIX + "types.grid.set_element_export");
  assert.deepStrictEqual(plain(api.params()), { id: api.type().id, element_id: api.cell().id,
    export_as: "opaque_door", expected_values: api.type().values });
  api.type().values.elements[0].export_as = "opaque_door";
  api.answer({});
  choose(rows.source, "rated");
  assert.strictEqual(api.params().export_as, "opaque_door");
  assert.strictEqual(api.params().u_source, "rated");
});

test("a rated value is sent in SI for the element's own choice, and clearing it sends null", function () {
  var api = mount("301", { units: "IP" }), input = api.card().exporting.field.input;
  assert.strictEqual(input.value, "0.5");
  type(input, "0.4");
  assert.strictEqual(api.params().export_as, "through_wall_equipment");
  assert.ok(Math.abs(api.params().rated_u_w_m2k - 2.2713) < 1e-3);
  assert.strictEqual(Object.prototype.hasOwnProperty.call(api.params(), "u_source"), false);
  api.answer({});
  type(input, "");
  assert.strictEqual(api.params().rated_u_w_m2k, null);
});

test("a value past the limit is refused in the user's units, and the limit it names is accepted", function () {
  [["SI", "5.6", "5.5 W/(m² K)"], ["IP", "0.97", "0.9686 Btu/(h ft² °F)"]].forEach(function (entry) {
    var api = mount("103", { units: entry[0] }), field = api.card().exporting.field;
    type(field.input, entry[1]);
    assert.strictEqual(api.sent.length, 0);
    assert.strictEqual(field.error.textContent, "Enter a U-value above 0 and up to " + entry[2] + ".");
    type(field.input, entry[2].split(" ")[0]);
    assert.ok(api.params().rated_u_w_m2k <= 5.5, entry[0]);
  });
});

test("an open or refused draft holds the screen until it is corrected or cancelled", function () {
  var api = mount("103"), rows = api.card().exporting, field = rows.field;
  type(field.input, "9");
  assert.strictEqual(api.view.guard(), "Finish or cancel the rated U-value.");
  choose(rows.choice, "window");
  assert.strictEqual(api.sent.length, 0);
  assert.strictEqual(rows.choice.value, "opaque_door", "the refused choice is not left on screen");
  api.view.select(api.cell().id);
  assert.deepStrictEqual(plain(api.view.selected), []);
  field.input.listeners.keydown({ key: "Escape", preventDefault: function () {} });
  assert.strictEqual(api.view.guard(), null);
  assert.strictEqual(field.input.value, "1.2");

  type(field.input, "1.4");
  api.answer({ status: "refused", code: "target.changed", message: "The Window Type changed." });
  assert.strictEqual(field.input.value, "1.4", "the refused value stays to be sent again");
  assert.strictEqual(field.error.textContent, "The Window Type changed.");
  assert.strictEqual(api.view.guard(), "Finish or cancel the rated U-value.");
  field.input.listeners.keydown({ key: "Escape", preventDefault: function () {} });
  assert.strictEqual(field.input.value, "1.2");
});

function typing(input, text) {
  input.value = text;
  input.listeners.input({});
}

test("a rated value is sent against the Type it was typed over, so a change in between is refused", function () {
  var api = mount("103"), field = api.card().exporting.field, before = plain(api.type().values);
  typing(field.input, "1.6");
  api.type().values = plain(before);
  api.type().values.elements[0].opaque.rated_u_w_m2k = 1.1;
  api.data.types = plain(api.data.types);
  api.render();
  type(field.input, "1.6");
  assert.deepStrictEqual(plain(api.params().expected_values), before);
  api.answer({ status: "refused", code: "target.changed", message: "The Window Type changed." });
  type(field.input, "1.6");
  assert.deepStrictEqual(plain(api.params().expected_values), api.type().values, "sent again over what is there now");
});

test("leaving a refused value does not send it again; Enter or more typing does", function () {
  var api = mount("103"), field = api.card().exporting.field;
  type(field.input, "1.6");
  api.answer({ status: "refused", code: "target.changed", message: "The Window Type changed." });
  field.input.listeners.blur({});
  assert.strictEqual(api.sent.length, 1);
  assert.strictEqual(field.input.value, "1.6");
  field.input.listeners.keydown({ key: "Enter", preventDefault: function () {} });
  assert.strictEqual(api.sent.length, 2);
  api.answer({ status: "refused", code: "target.changed", message: "The Window Type changed." });
  typing(field.input, "1.7");
  field.input.listeners.blur({});
  assert.strictEqual(api.sent.length, 3);
});

test("a value this screen held back is still sent over what it was typed over", function () {
  var api = twoRated();
  var first = api.card(0).exporting.field, second = api.card(1).exporting.field, before = plain(api.type().values);
  typing(second.input, "1.6");
  type(first.input, "9");
  api.data.types = plain(api.data.types);
  api.type().values.elements[1].opaque.rated_u_w_m2k = 1.1;
  api.render();
  second.input.listeners.blur({});
  assert.strictEqual(api.sent.length, 0, "the first draft holds the screen");
  first.input.listeners.keydown({ key: "Escape", preventDefault: function () {} });
  second.input.listeners.keydown({ key: "Enter", preventDefault: function () {} });
  assert.deepStrictEqual(plain(api.params().expected_values), before);
});

test("a held value shows Cancel, on its row and on the notice it raises", function () {
  var api = mount("103"), rows = api.card().exporting;
  assert.strictEqual(rows.cancel.hidden, true);
  type(rows.field.input, "9");
  assert.strictEqual(rows.cancel.hidden, false);
  rows.cancel.listeners.click({});
  assert.deepStrictEqual([rows.cancel.hidden, rows.field.input.value, api.view.guard()], [true, "1.2", null]);
  type(rows.field.input, "9");
  api.view.choose(api.data.types.records[0].id);
  assert.strictEqual(api.notices.action.label, "Cancel the U-value edit");
  api.notices.action.run();
  assert.strictEqual(api.view.guard(), null);
  assert.strictEqual(api.notices.withdrawn, "Finish or cancel the rated U-value.");
});

// Both elements of the door and sidelight rated at 1.2.
function twoRated() {
  var api = mount("105");
  api.data.types = plain(api.data.types);
  api.type().values.elements.forEach(function (cell) {
    cell.export_as = "opaque_door";
    cell.opaque = { u_source: "rated", rated_u_w_m2k: 1.2, equipment_u_w_m2k: 2.839 };
  });
  api.render();
  return api;
}

test("a value the screen has asked about waits for an answer, so the notice's Cancel cannot send it", function () {
  var api = mount("103"), field = api.card().exporting.field;
  typing(field.input, "1.6");
  api.view.notice.show(api.view.guard());
  typing(field.input, "1.7");
  // Pressing the notice's button takes the focus from the field first.
  field.input.listeners.blur({});
  api.notices.action.run();
  assert.strictEqual(api.sent.length, 0);
  assert.strictEqual(field.input.value, "1.2");
  typing(field.input, "1.8");
  field.input.listeners.blur({});
  assert.strictEqual(api.sent.length, 1, "with the notice gone, leaving the field applies as before");
});

test("a value typed back after a notice asked about it ends the edit on leaving the field", function () {
  var api = mount("103"), field = api.card().exporting.field;
  typing(field.input, "1.6");
  api.view.notice.show(api.view.guard());
  typing(field.input, "1.2");
  field.input.listeners.blur({});
  api.data.types = plain(api.data.types);
  api.type().values.elements[0].opaque.rated_u_w_m2k = 1.9;
  api.render();
  assert.strictEqual(field.input.value, "1.9");
  typing(field.input, "1.8");
  field.input.listeners.blur({});
  assert.deepStrictEqual(plain(api.params().expected_values), api.type().values);
});

test("the notice says how many values its Cancel drops", function () {
  var api = twoRated();
  type(api.card(0).exporting.field.input, "9");
  typing(api.card(1).exporting.field.input, "1.4");
  api.view.notice.show(api.view.guard());
  assert.strictEqual(api.notices.action.label, "Cancel all 2 U-value edits");
  api.notices.action.run();
  assert.strictEqual(api.view.guard(), null);
});

test("a Type removed with several elements says once that an unfinished value was not applied", function () {
  var api = twoRated();
  type(api.card(0).exporting.field.input, "9");
  api.data.types = { records: [], unreadable: [] };
  api.render();
  assert.deepStrictEqual(Object.keys(api.view.cards), []);
  assert.deepStrictEqual(plain(api.notices), ["The element was removed, so its unfinished U-value was not applied."]);
});

test("a refused value is compared with the Model's as a number, not as the text shown", function () {
  function refusedOver(typed, held) {
    var api = mount("103"), field = api.card().exporting.field;
    type(field.input, typed);
    api.data.types = plain(api.data.types);
    api.type().values.elements[0].opaque.rated_u_w_m2k = held;
    api.answer({ status: "refused", code: "target.changed", message: "The Window Type changed." });
    return api;
  }
  assert.strictEqual(refusedOver("1.60", 1.6).view.guard(), null);
  var close = refusedOver("1.6", 1.6004), input = close.card().exporting.field.input;
  assert.strictEqual(close.view.guard(), "Finish or cancel the rated U-value.");
  input.listeners.keydown({ key: "Enter", preventDefault: function () {} });
  assert.strictEqual(close.sent.length, 2, "Enter sends it over 1.6004");
  assert.strictEqual(close.params().rated_u_w_m2k, 1.6);
});

test("a value typed back in place follows a change of Export as, with nothing said", function () {
  var api = mount("103"), field = api.card().exporting.field;
  typing(field.input, "1.6");
  typing(field.input, "1.2");
  api.type().values.elements[0].export_as = "through_wall_equipment";
  api.data.types = plain(api.data.types);
  api.render();
  assert.strictEqual(field.input.value, "2.839");
  assert.strictEqual(api.notices.length, 0);
  type(field.input, "3");
  assert.strictEqual(api.params().export_as, "through_wall_equipment");
});

test("a value refused because the Model came to hold it is no longer a draft", function () {
  var api = mount("103"), field = api.card().exporting.field;
  type(field.input, "1.6");
  api.type().values.elements[0].opaque.rated_u_w_m2k = 1.6;
  api.data.types = plain(api.data.types);
  api.answer({ status: "refused", code: "target.changed", message: "The Window Type changed." });
  assert.deepStrictEqual([field.editing, field.error.hidden, field.input.value], [false, true, "1.6"]);
});

test("a request given up without an answer leaves the Model's value", function () {
  var api = mount("103");
  type(api.card().exporting.field.input, "1.6");
  api.view.requests.reset();
  api.render();
  assert.strictEqual(api.card().exporting.field.input.value, "1.2");
});

test("an edit typed back leaves nothing for the next one", function () {
  var api = mount("103"), field = api.card().exporting.field;
  type(field.input, "1.2");
  api.type().values.elements[0].name = "Service";
  api.data.types = plain(api.data.types);
  api.render();
  type(field.input, "1.3");
  assert.deepStrictEqual(plain(api.params().expected_values), api.type().values);
});

test("a draft goes, with a notice, when its element stops taking it, and lets the screen go", function () {
  [function (cell) { cell.export_as = "through_wall_equipment"; }, function (cell) { delete cell.export_as; },
    function (cell) { cell.opaque.u_source = "frame_and_panel"; }].forEach(function (change) {
    var api = mount("103"), field = api.card().exporting.field;
    type(field.input, "9");
    change(api.type().values.elements[0]);
    api.data.types = plain(api.data.types);
    api.render();
    assert.strictEqual(api.view.guard(), null);
    assert.deepStrictEqual(api.notices.slice(-1), ["The element changed, so its unfinished U-value was not applied."]);
    assert.strictEqual(api.sent.length, 0);
  });
});

test("a value refused after its element stopped taking it is not given back", function () {
  var api = mount("103"), field = api.card().exporting.field;
  type(field.input, "1.4");
  api.type().values.elements[0].export_as = "through_wall_equipment";
  api.data.types = plain(api.data.types);
  api.answer({ status: "refused", code: "target.changed", message: "The Window Type changed." });
  assert.strictEqual(field.input.value, "2.839");
  assert.strictEqual(api.view.guard(), null);
});

test("removing every Window Type lets go of an unfinished value and says so", function () {
  var api = mount("103");
  type(api.card().exporting.field.input, "9");
  api.data.types = { records: [], unreadable: [] };
  api.render();
  assert.strictEqual(api.view.guard(), null);
  assert.deepStrictEqual(api.notices.slice(-1),
    ["The element was removed, so its unfinished U-value was not applied."]);
});

test("a draft kept over a unit switch is refused in the units it is read in", function () {
  var api = mount("103"), field = api.card().exporting.field;
  type(field.input, "9");
  api.preferences.replace({ unit_system: "IP", number_format: { decimal: ".", locale: "en-US" } });
  type(field.input, "8");
  assert.strictEqual(field.error.textContent, "Enter a U-value above 0 and up to 5.5 W/(m² K).");
});

test("a very small g-value is not shown as the 0 it is not", function () {
  var api = mount("106");
  api.data.glazings.records.forEach(function (row) { row.values.g_value = 0.0001; });
  api.data.glazings = plain(api.data.glazings);
  api.render();
  assert.match(api.card().exporting.uRow.flag.getAttribute("aria-label"), /\(g-value 0\.0001\)/);
});

test("painting an edge reads the Glazing inventory once", function () {
  var api = mount("101"), reads = 0;
  api.data.glazings.records.forEach(function (row) {
    var id = row.id;
    Object.defineProperty(row, "id", { get: function () { reads += 1; return id; } });
  });
  api.data.glazings.records = api.data.glazings.records.slice();
  api.render();
  api.view.installEditor.open(api.view.rawRecord());
  var opened = reads;
  ["top", "right", "bottom"].forEach(function (side) { api.view.installEditor.paintEdge(api.cell().id, side); });
  assert.ok(opened > 0);
  assert.strictEqual(reads, opened);
});

test("nothing can be changed while a request is out, and a refused choice returns to the stored one", function () {
  function disabled(api) {
    var rows = api.card().exporting;
    return [rows.choice.disabled, rows.source.disabled, rows.field.input.disabled];
  }
  var api = mount("103");
  assert.deepStrictEqual(disabled(api), [false, false, false]);
  choose(api.card().exporting.choice, "opaque_panel");
  assert.deepStrictEqual(disabled(api), [true, true, true], "at once, before any repaint");
  api.render();
  assert.deepStrictEqual(disabled(api), [true, true, true]);
  assert.strictEqual(api.card().exporting.choice.value, "opaque_panel", "the choice made stays while it is out");
  api.answer({ status: "refused", message: "Refused." });
  assert.deepStrictEqual(disabled(api), [false, false, false]);
  assert.strictEqual(api.card().exporting.choice.value, "opaque_door");
});

test("the drawing is solid for a panel or an opaque element, and a rated one has no frames", function () {
  function drawn(name) {
    var api = mount(name), root = api.view.canvas.root;
    return { solid: root.querySelectorAll(".window-solid").length, glass: root.querySelectorAll(".window-glass").length,
      frames: root.querySelectorAll(".window-frame").length, lines: root.querySelectorAll(".window-operation").length,
      marks: root.querySelectorAll(".window-state-mark").map(words) };
  }
  assert.deepStrictEqual(drawn("101"), { solid: 1, glass: 0, frames: 4, lines: 1, marks: [] });
  assert.deepStrictEqual(drawn("103"), { solid: 1, glass: 0, frames: 0, lines: 0, marks: ["Opaque"] });
  assert.deepStrictEqual(drawn("105"), { solid: 1, glass: 1, frames: 8, lines: 1, marks: ["Opaque"] });
});

test("a Glazing that becomes a panel redraws the element", function () {
  var api = mount("105");
  api.data.glazings.records.forEach(function (row) { row.values.g_value = 0; });
  api.data.glazings = plain(api.data.glazings);
  api.render();
  assert.strictEqual(api.view.canvas.root.querySelectorAll(".window-glass").length, 0);
});

test("Interior view names the visible side on a rated element's edges", function () {
  var api = mount("103");
  api.view.interior = true;
  api.view.paint();
  assert.match(words(api.card().rows.left.row), /^Right Edge/);
});

test("Installs paints a rated element's edges as it does a window's", function () {
  var api = mount("301");
  api.view.installEditor.open(api.view.rawRecord());
  var editor = api.view.installEditor;
  assert.strictEqual(editor.drawing.querySelectorAll(".window-solid").length, 1);
  assert.deepStrictEqual(editor.drawing.querySelectorAll(".window-state-mark").map(words), ["Opaque"]);
  assert.strictEqual(editor.paintEdge(api.cell().id, "top"), true);
});

test("a Frame or Glazing from the library is not offered to a rated element", function () {
  var context = { document: dom.buildDocument("") };
  context.window = context;
  var library = panelSource.start(context, ["features/windows/library"])["features/windows/library"];
  function target(name) {
    var record = OPAQUE.types.records.filter(function (row) { return row.values.name.indexOf(name) === 0; })[0];
    return library.elementTarget("glazings", { record: record,
      selection: { element_id: record.values.elements[0].id } });
  }
  assert.strictEqual(target("103").hint, "This element has a rated U-value, so it takes no Frame or Glazing.");
  assert.strictEqual(target("102").hint, undefined);
});

test("the eyedropper pastes onto an opaque element", function () {
  var api = mount("105");
  api.view.togglePick();
  api.view.select(api.cell(1).id);
  api.view.select(api.cell(0).id);
  assert.strictEqual(api.sent[0].payload.name, PREFIX + "types.grid.paste");
  assert.deepStrictEqual(plain(api.params().ids), [api.cell(0).id]);
});

test("U-Values gives the opaque elements a line of their own and a rated one its area and loss", function () {
  var api = mount("105");
  api.view.surface = "audit";
  api.view.paintAudit();
  var groups = api.view.audit.querySelectorAll(".window-audit-type");
  function summary(name) {
    return words(groups.filter(function (group) { return words(group).indexOf(name) === 0; })[0].children[0]);
  }
  assert.strictEqual(summary("101"), "101 Door as a window 1.209 1.335");
  assert.strictEqual(summary("105"), "105 Door, sidelight 0.987 1.114 U opaque 1.209 1.291");
  assert.strictEqual(summary("106"), "106 Glazed door — — U opaque — —");
  var sleeve = words(groups.filter(function (group) { return words(group).indexOf("301") === 0; })[0]);
  assert.match(sleeve, /Sleeve · Uopaque 2\.839 W\/\(m² K\) Rated, whole element with air films · A 0\.4387 m² · H /);
  assert.strictEqual(/Unavailable/.test(sleeve), false);
});
