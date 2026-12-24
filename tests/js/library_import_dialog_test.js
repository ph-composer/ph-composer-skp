"use strict";

/* Import from library (library/import.dialog.js and the row, session and pure modules it uses, with the kinds the
   Assemblies and Windows features register), driven with the panel's real kit on the comparison Ruby writes to
   tests/fixtures/library/import_review.json: every state with its default, the group tick boxes, the disabled
   reason, differences in the user's units, the default installation, the items sent, a refusal on its row with
   Locate, a catalog loaded again and an edit while the review is open, a newer file, and closing or disposing while
   a request is out. Synthetic records only. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");
var REVIEW = require("../fixtures/library/import_review.json");
// What the dialog sends for one set of answers; tests/ruby/library_import_review_test.rb imports the same items.
var ITEMS = require("../support/library_import_items.json");

var SESSION = "session-a";
var L = "ph_composer.library.";
var CATALOGS = L + "provider_catalogs";
var SETTINGS = "ph_composer.windows.settings";
var LIBRARY = "synthetic.project";
var opened = [];
test.afterEach(function () { opened.splice(0).forEach(function (api) { api.dialog.dispose(); }); });

function plain(value) { return JSON.parse(JSON.stringify(value)); }

// A node's text and all its shown children's: the stub keeps each node's own.
function text(node) {
  if (node.hidden) return "";
  return (node.textContent || "") + Array.prototype.map.call(node.children || [], text).join(" ");
}

function words(node) { return text(node).replace(/\s+/g, " ").trim(); }

function harness(options) {
  var settings = options || {};
  var context = { document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl, innerWidth: 1280,
    innerHeight: 800, setTimeout: function () { return 0; }, clearTimeout: function () {} };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["library/import.dialog", "features/assemblies/library_import",
    "features/windows/library_import", "unit_preferences"]);
  modules.unit_preferences.replace({ unit_system: settings.units || "SI",
    number_format: { decimal: ".", locale: "en-US" } });
  var Dialog = modules["library/import.dialog"];
  var api = { sent: [], notices: [], withdrawn: [], results: {}, revision: 4, generation: 0,
    generations: {}, sections: {}, installations: REVIEW.installations,
    rows: plain(settings.rows || REVIEW.comparison.rows), action: null,
    settings: Object.assign(plain(REVIEW.settings), settings.settings), providers: settings.providers ||
      [REVIEW.provider], rules: modules["library/import.pure"] };
  api.dialog = new Dialog(SESSION, function (type, payload) { api.sent.push({ type: type, payload: payload }); },
    { notify: function (message, tone) { api.notices.push([message, tone]); },
      withdraw: function (message) { api.withdrawn.push(message); } },
    function () { api.refresh(); });
  context.document.body.appendChild(api.dialog.root);
  api.root = api.dialog.root;

  api.state = function () {
    var sections = Object.assign({}, api.sections);
    sections[CATALOGS] = { status: "completed", value: api.providers.map(function (provider) {
      return Object.assign({}, provider, { catalogs: provider.kinds.map(function (kind) {
        return { kind: kind, generation: api.generations[kind] || null,
          state: api.catalogState || (api.generations[kind] ? "loaded" : api.unread || "unloaded") };
      }) });
    }) };
    sections[SETTINGS] = { status: "completed", value: plain(api.settings) };
    return { session: SESSION, revision: api.revision, sections: sections,
      ui: { actionResult: api.action, setupResults: api.results, queryResults: api.results,
        viewResults: api.results } };
  };
  api.refresh = function () { api.dialog.refresh(api.state()); };
  api.asked = function (name) {
    return api.sent.filter(function (entry) { return entry.payload.name === L + name; })
      .map(function (entry) { return entry.payload; });
  };
  api.last = function (name) { return api.asked(name).slice(-1)[0]; };
  api.answer = function (payload, outcome) {
    var result = { request_id: payload.request_id, session: SESSION,
      outcome: Object.assign({ status: "completed", revision: api.revision }, outcome) };
    if (payload.name === L + "import") api.action = result;
    else api.results[payload.request_id] = result;
    api.refresh();
  };
  // Answers every load, comparison and catalog read sent so far, and those they lead to.
  api.settle = function () {
    var at = api.answered || 0;
    while (at < api.sent.length) {
      var payload = api.sent[at++].payload;
      api.answered = at;
      if (payload.name === L + "load") {
        api.generations[payload.params.kind] = ++api.generation;
        api.answer(payload, { value: { generation: api.generation, state: "loaded", failure: null } });
      }
      if (payload.name === L + "compare") api.answer(payload, { value: { rows: plain(api.rows), next_cursor: null } });
      if (payload.name === L + "catalog") {
        api.answer(payload, { value: { rows: plain(api.installations), next_cursor: null } });
      }
    }
  };
  api.open = function () {
    api.refresh();
    api.dialog.open();
    api.button("Synthetic project").listeners.click();
    api.settle();
    return api;
  };
  api.buttons = function (label) {
    return api.root.querySelectorAll("button").filter(function (node) {
      return node.textContent === label || node.getAttribute("aria-label") === label;
    });
  };
  api.button = function (label) { return api.buttons(label)[0]; };
  api.row = function (kind, id) {
    var key = api.rules.key({ kind: kind, library_id: LIBRARY, record_id: id });
    return api.root.querySelectorAll("[data-import-row]").filter(function (node) {
      return node.getAttribute("data-import-row") === key;
    })[0];
  };
  api.pick = function (row, value, which) {
    var select = row.querySelectorAll("select").slice(which === undefined ? -1 : which)[0];
    select.value = value;
    select.listeners.change();
  };
  api.box = function (label) {
    return api.root.querySelectorAll("input").filter(function (node) {
      return node.getAttribute("aria-label") === label;
    })[0];
  };
  api.tick = function (label, on) {
    var box = api.box(label);
    box.checked = on;
    box.listeners.change();
  };
  // Answers every row that has no default, so the import can run.
  api.decide = function (choice) {
    api.button((choice === "keep_local" ? "Keep all mine" : "Use all from library") + " in Assemblies")
      .listeners.click();
  };
  api.items = function () {
    var items = api.last("import").params.items;
    return items.reduce(function (found, item) { found[item.record_id] = item; return found; }, {});
  };
  opened.push(api);
  return api;
}

test("the user picks a library, every kind is loaded, and the comparison is read", function () {
  var api = harness();
  api.refresh();
  api.dialog.open();
  assert.strictEqual(api.root.hidden, false);
  assert.match(words(api.root), /Choose the library to import from, or add a file\. Synthetic project Add a file…/);
  api.button("Synthetic project").listeners.click();
  assert.match(words(api.root), /Reading the library…/);
  api.settle();
  assert.deepStrictEqual(api.asked("load").map(function (sent) { return sent.params.kind; }),
    REVIEW.provider.kinds);
  assert.deepStrictEqual(plain(api.last("compare").params.generations),
    { materials: 1, frames: 2, glazings: 3, psi_install_types: 4, assemblies: 5, window_types: 6 });
  assert.match(words(api.root), /5 records already match\. 1 will be linked\./);
});

test("every state shows its words, its uses and its default choice", function () {
  var api = harness().open();
  function facts(kind, id) {
    var row = api.row(kind, id);
    var select = row.querySelectorAll("select").slice(-1)[0];
    return [words(row.querySelector(".library-import-state")), words(row.querySelector(".library-import-uses")),
      select ? select.value : null,
      select ? select.children.map(function (option) { return option.textContent; }) : []];
  }
  assert.deepStrictEqual(facts("assemblies", "roof"), ["New", "", "create", ["Add", "Skip"]]);
  assert.deepStrictEqual(facts("assemblies", "wall"),
    ["Changed in library", "1 Face", "use_library", ["Use library's", "Keep mine"]]);
  assert.deepStrictEqual(facts("materials", "cellulose"),
    ["Edited here", "1 Assembly", "keep_local", ["Keep mine", "Use library's"]]);
  assert.deepStrictEqual(facts("materials", "plywood"),
    ["Changed in both", "1 Assembly", "", ["Choose…", "Keep mine", "Use library's"]]);
  assert.deepStrictEqual(facts("materials", "cork"),
    ["Same name", "Not used", "", ["Choose…", "Keep mine", "Use library's"]]);
  assert.deepStrictEqual(facts("materials", "mineral-wool").slice(0, 3), ["Two matches", "", ""]);
  assert.deepStrictEqual(facts("materials", "fiberboard"), ["No longer in library", "1 Assembly", null, []]);
  assert.deepStrictEqual(facts("window_types", "window-a").slice(0, 2), ["Changed in library", "2 Windows"]);
  assert.match(words(api.row("assemblies", "lost")), /Cannot import It uses a Material that is not in the library\./);
  assert.match(words(api.row("window_types", "window-bad")),
    /Record window-bad Cannot import It was left out because its values are not valid\./);
  assert.strictEqual(api.row("materials", "gypsum"), undefined, "a matching record is only counted");
  assert.strictEqual(api.row("materials", "felt"), undefined, "so is one that is only linked");
});

test("Import waits for every choice and says how many are left", function () {
  var api = harness().open();
  var submit = api.button("Import");
  assert.strictEqual(submit.disabled, true);
  assert.match(words(api.root), /3 records still need a choice\./);
  assert.match(words(api.root), /3 records need a choice/);
  submit.listeners.click();
  assert.strictEqual(api.asked("import").length, 0);
  api.pick(api.row("materials", "plywood"), "use_library");
  api.pick(api.row("materials", "cork"), "keep_local");
  api.pick(api.row("materials", "mineral-wool"), "use_library");
  assert.match(words(api.root), /1 record still needs a choice\./, "which record here it is has to be said too");
  var wool = REVIEW.comparison.rows.filter(function (row) { return row.record_id === "mineral-wool"; })[0];
  api.pick(api.row("materials", "mineral-wool"), wool.candidates[1].id, 0);
  assert.strictEqual(submit.disabled, false);
  submit.listeners.click();
  assert.strictEqual(api.items()["mineral-wool"].local_id, wool.candidates[1].id);
  assert.strictEqual(submit.disabled, true, "one import at a time");
});

test("the items follow each row's answer, and a kept product is sent only where a new record uses it", function () {
  var api = harness().open();
  api.decide("keep_local");
  var wool = REVIEW.comparison.rows.filter(function (row) { return row.record_id === "mineral-wool"; })[0];
  api.pick(api.row("materials", "mineral-wool"), wool.candidates[0].id, 0);
  api.button("Import").listeners.click();
  var items = api.items();
  assert.deepStrictEqual(Object.keys(items).sort(), ["brick", "cellulose", "cork", "facade", "felt", "glass-double",
    "glass-triple", "install-default", "mineral-wool", "plywood", "roof", "wall", "window-a", "window-c"]);
  assert.deepStrictEqual(plain(items.facade), { kind: "assemblies", library_id: LIBRARY, record_id: "facade",
    choice: "create", expected_digest: REVIEW.comparison.rows.filter(function (row) {
      return row.record_id === "facade";
    })[0].expected_digest });
  assert.strictEqual(items.felt.choice, "use_library", "a matching record is linked");
  assert.strictEqual(items.cork.choice, "keep_local", "the new Roof uses the one here");
  assert.strictEqual(items["mineral-wool"].local_id, wool.candidates[0].id);
  api.dialog.source.actions.reset();
  api.pick(api.row("assemblies", "roof"), "skip");
  api.button("Import").listeners.click();
  assert.strictEqual(api.items().cork, undefined, "nothing written names it now");
});

test("the items for the library's side of every row are the ones Ruby is shown to import", function () {
  var api = harness().open();
  var rows = REVIEW.comparison.rows;
  var wool = rows.filter(function (row) { return row.record_id === "mineral-wool"; })[0];
  api.decide("use_library");
  api.pick(api.row("materials", "mineral-wool"), wool.candidates[0].id, 0);
  api.button("Import").listeners.click();
  var sent = api.last("import").params.items.map(function (item) {
    var row = rows.filter(function (each) { return each.kind === item.kind && each.record_id === item.record_id; })[0];
    var here = row.candidates.filter(function (candidate) { return candidate.id === item.local_id; })[0];
    return { kind: item.kind, record_id: item.record_id, choice: item.choice,
      record_here: here ? here.display_label : null, default_installation: Boolean(item.assignment) };
  });
  assert.deepStrictEqual(plain(sent), ITEMS);
});

test("a new product comes in with the record that uses it, and its row says so", function () {
  var api = harness().open();
  var brick = api.row("materials", "brick");
  var choice = brick.querySelector("select");
  assert.deepStrictEqual([choice.value, choice.disabled], ["create", true]);
  assert.strictEqual(brick.querySelector(".library-import-answer").getAttribute("data-tooltip"),
    "Comes in with Brick facade.");
  api.pick(api.row("assemblies", "facade"), "skip");
  assert.strictEqual(choice.disabled, false);
  api.pick(brick, "skip");
  assert.strictEqual(choice.value, "skip");
  api.pick(api.row("assemblies", "facade"), "create");
  assert.deepStrictEqual([choice.value, choice.disabled], ["create", true]);
});

test("a group's tick box takes all of it or none, and one group imports alone", function () {
  var api = harness().open();
  var assemblies = api.box("Assemblies");
  assert.deepStrictEqual([assemblies.checked, assemblies.indeterminate], [true, false]);
  api.pick(api.row("assemblies", "roof"), "skip");
  assert.deepStrictEqual([assemblies.checked, assemblies.indeterminate], [false, true]);
  api.tick("Assemblies", false);
  assert.deepStrictEqual([assemblies.checked, assemblies.indeterminate], [false, false]);
  assert.strictEqual(api.row("materials", "plywood").querySelector("select").value, "keep_local");
  assert.strictEqual(api.button("Keep all mine in Assemblies").hidden, true);
  assert.match(words(api.root), /5 records already match\. Assemblies/, "nothing in it is linked either");
  var submit = api.button("Import");
  assert.strictEqual(submit.disabled, false, "nothing in it needs a choice now");
  submit.listeners.click();
  assert.deepStrictEqual(Object.keys(api.items()).sort(),
    ["glass-double", "glass-triple", "install-default", "window-a", "window-c"]);
  api.dialog.source.actions.reset();
  api.tick("Assemblies", true);
  assert.match(words(api.root), /3 records still need a choice\./);
});

test("products the project does not use are folded and start unticked", function () {
  var api = harness().open();
  var fold = api.root.querySelector(".library-import-unused");
  assert.match(words(fold), /^Not used in the project \(1\)/);
  assert.strictEqual(api.row("materials", "slate").querySelector("select").value, "skip");
  api.tick("Import these too", true);
  assert.strictEqual(api.row("materials", "slate").querySelector("select").value, "create");
  var wall = api.row("assemblies", "wall");
  api.pick(wall, "keep_local");
  api.decide("keep_local");
  api.button("Import").listeners.click();
  assert.strictEqual(api.items().slate.choice, "create");
  assert.strictEqual(api.items()["mineral-wool"], undefined, "the wall it goes into is not written");
});

test("clearing a group leaves out the unused products ticked before", function () {
  var api = harness().open();
  api.tick("Import these too", true);
  api.tick("Assemblies", false);
  assert.strictEqual(api.box("Import these too").checked, false);
  api.button("Import").listeners.click();
  assert.strictEqual(api.items().slate, undefined);
  api.dialog.source.actions.reset();
  api.tick("Import these too", true);
  assert.deepStrictEqual([api.box("Assemblies").checked, api.box("Assemblies").indeterminate], [false, true]);
  api.tick("Import these too", false);
  api.tick("Assemblies", true);
  assert.strictEqual(api.box("Import these too").checked, false, "they keep their own box");
});

test("a library of products alone has nothing unused, and a kind no feature registered still imports", function () {
  var rows = REVIEW.comparison.rows.filter(function (row) { return row.record_id === "slate"; });
  rows.push(Object.assign({}, rows[0], { kind: "example_parts", record_id: "part", display_label: "Part" }));
  var api = harness({ rows: rows }).open();
  assert.strictEqual(api.root.querySelector(".library-import-unused"), null);
  assert.deepStrictEqual([api.box("Materials").checked, api.box("Example parts").checked], [true, true]);
  api.button("Import").listeners.click();
  assert.deepStrictEqual(Object.keys(api.items()), ["slate", "part"]);
});

function openRow(api, kind, id) {
  var row = api.row(kind, id);
  row.querySelector("button").listeners.click();
  return row;
}

function column(row, index) {
  return row.querySelectorAll("[data-column]").filter(function (cell, at) { return at % 3 === index; }).map(words);
}

test("a row opens on what differs here, in the library and when imported", function () {
  var api = harness().open();
  var wall = openRow(api, "assemblies", "wall");
  assert.deepStrictEqual(column(wall, 0),
    ["1 Plywood 12.5 mm 2 Cellulose 140 mm 3 Gypsum board 12.5 mm", "None"]);
  assert.deepStrictEqual(column(wall, 1), ["1 Plywood 12.5 mm 2 Mineral wool 60 mm " +
    "3 Cellulose 140 mm 1000 mm wide Plywood 38 mm wide", "Service cavity left out."]);
  assert.deepStrictEqual(column(wall, 2), column(wall, 1));
  assert.match(words(wall), /The library no longer has Layer 3 as it is here\. The user data on it goes too\./);
  api.pick(wall, "keep_local");
  assert.deepStrictEqual(column(wall, 2), column(wall, 0));
  assert.doesNotMatch(words(wall), /no longer has/);
  var window = openRow(api, "window_types", "window-a");
  assert.deepStrictEqual(column(window, 0),
    ["Pane Fixed Position Row 1, column 1 Glazing Double glazing Frames Wood frame Installs Default", "1500 mm"]);
  assert.match(column(window, 1)[0], /Glazing Triple glazing/);
  var plywood = openRow(api, "materials", "plywood");
  assert.deepStrictEqual(column(plywood, 2), ["Not chosen yet"]);
});

test("the third column names the product this import leaves, and follows that product's own answer", function () {
  var api = harness().open();
  var wool = REVIEW.comparison.rows.filter(function (row) { return row.record_id === "mineral-wool"; })[0];
  var wall = openRow(api, "assemblies", "wall");
  assert.match(column(wall, 2)[0], /2 Mineral wool 60 mm/);
  api.pick(api.row("materials", "mineral-wool"), "keep_local");
  api.pick(api.row("materials", "mineral-wool"), wool.candidates[1].id, 0);
  assert.match(column(wall, 2)[0], /2 Mineral wool, north wing 60 mm/);
  assert.match(column(wall, 1)[0], /2 Mineral wool 60 mm/);
  api.pick(api.row("materials", "mineral-wool"), "use_library");
  assert.match(column(wall, 2)[0], /2 Mineral wool 60 mm/);
});

test("a kept record names a product this import renames", function () {
  var rows = plain(REVIEW.comparison.rows);
  rows.filter(function (row) { return row.record_id === "plywood"; })[0].display_label = "New plywood";
  var api = harness({ rows: rows }).open();
  var wall = openRow(api, "assemblies", "wall");
  api.pick(wall, "keep_local");
  assert.match(column(wall, 2)[0], /^1 Plywood 12\.5 mm/);
  api.pick(api.row("materials", "plywood"), "use_library");
  assert.match(column(wall, 2)[0], /^1 New plywood 12\.5 mm/);
  assert.match(column(wall, 0)[0], /^1 Plywood 12\.5 mm/);
});

test("a kept record names a product another library renames", function () {
  var rows = plain(REVIEW.comparison.rows);
  var plywood = rows.filter(function (row) { return row.record_id === "plywood"; })[0];
  var local = plywood.candidates[0].id;
  // The wall here holds a Material the second library brought in, so its own library has no record of it.
  rows.splice(rows.indexOf(plywood), 1, Object.assign(plain(plywood), { library_id: "synthetic.second",
    record_id: "sheet", display_label: "New plywood", needed_by: [] }));
  var wall = rows.filter(function (row) { return row.record_id === "wall"; })[0];
  wall.candidates[0].differences[0].local[0].segments[0].material_id = local;
  var api = harness({ rows: rows }).open();
  var row = openRow(api, "assemblies", "wall");
  api.pick(row, "keep_local");
  assert.match(column(row, 2)[0], /^1 Plywood 12\.5 mm/);
  var sheet = api.dialog.entries.filter(function (entry) { return entry.row.record_id === "sheet"; })[0];
  Object.assign(sheet, { out: false, choice: "use_library", localId: local });
  api.dialog.paint();
  assert.match(column(row, 2)[0], /^1 New plywood 12\.5 mm/);
  assert.match(column(row, 0)[0], /^1 Plywood 12\.5 mm/);
  sheet.choice = "keep_local";
  api.dialog.paint();
  assert.match(column(row, 2)[0], /^1 Plywood 12\.5 mm/);
});

test("an empty slot of a kept record stays empty while a product's record here is not chosen", function () {
  var rows = plain(REVIEW.comparison.rows);
  var wall = rows.filter(function (row) { return row.record_id === "wall"; })[0];
  wall.candidates[0].differences[0].local[0].segments[0].material_id = null;
  var api = harness({ rows: rows }).open();
  var row = openRow(api, "assemblies", "wall");
  api.pick(row, "keep_local");
  api.pick(api.row("materials", "mineral-wool"), "use_library");
  assert.match(column(row, 2)[0], /^1 None 12\.5 mm/);
});

test("a change inside a Layer or an element shows, and one no words cover says so", function () {
  var rows = plain(REVIEW.comparison.rows);
  function only(id, field, change) {
    var candidate = rows.filter(function (row) { return row.record_id === id; })[0].candidates[0];
    var difference = candidate.differences.filter(function (each) { return each.field === field; })[0];
    difference.incoming = plain(difference.local);
    change(difference.incoming);
    candidate.differences = [difference];
  }
  only("wall", "layers", function (layers) {
    layers[1].segments[0].steel_stud_spacing_mm = 600;
    layers[2].segments[0].is_continuous_insulation = true;
  });
  only("window-a", "elements", function (elements) { elements[0].column_span = [0, 1]; });
  var api = harness({ rows: rows }).open();
  var wall = openRow(api, "assemblies", "wall");
  assert.match(column(wall, 1)[0], /2 Cellulose 140 mm steel studs at 600 mm 3 Gypsum board 12\.5 mm continuous/);
  assert.doesNotMatch(column(wall, 0)[0], /studs|continuous/);
  assert.match(column(openRow(api, "window_types", "window-a"), 1)[0], /Position Row 1, columns 1 to 2/);
  only("wall", "layers", function (layers) { layers[0].id = "lyr_Other0000001"; });
  var other = harness({ rows: rows }).open();
  assert.match(words(openRow(other, "assemblies", "wall")), /Layers\s*Differs in a detail not shown here/);
});

test("an element that exports as something else says so in words, on both sides", function () {
  function elements(here, library) {
    var rows = plain(REVIEW.comparison.rows);
    var candidate = rows.filter(function (row) { return row.record_id === "window-a"; })[0].candidates[0];
    var difference = candidate.differences.filter(function (each) { return each.field === "elements"; })[0];
    difference.incoming = plain(difference.local);
    Object.assign(difference.local[0], here);
    Object.assign(difference.incoming[0], library);
    candidate.differences = [difference];
    var row = openRow(harness({ rows: rows }).open(), "window_types", "window-a");
    return [0, 1].map(function (index) { return / (Export as .*) Glazing/.exec(column(row, index)[0])[1]; });
  }
  var rated = { u_source: "rated", rated_u_w_m2k: 1.2, equipment_u_w_m2k: 2.839 };
  assert.deepStrictEqual(elements({}, { export_as: "opaque_door", opaque: rated }),
    ["Export as Window", "Export as Opaque door Opaque U-value Rated, 1.2 W/(m² K)"]);
  var equipment = { export_as: "through_wall_equipment", opaque: rated };
  assert.deepStrictEqual(elements({ export_as: "opaque_panel" }, equipment),
    ["Export as Opaque panel Opaque U-value From frame and panel",
      "Export as Through-wall equipment Opaque U-value Rated, 2.839 W/(m² K)"]);
  assert.deepStrictEqual(elements({ export_as: "through_wall_equipment" }, {}),
    ["Export as Through-wall equipment Opaque U-value Rated, the default for equipment", "Export as Window"]);
});

test("differences read in the user's units", function () {
  var api = harness({ units: "IP" }).open();
  var window = openRow(api, "window_types", "window-a");
  assert.strictEqual(column(window, 0)[1], "59.055 in");
  var glazing = openRow(api, "glazings", "glass-double");
  assert.match(column(glazing, 0).join(" "), /0\.1937 Btu/);
});

test("the library's default installation is ticked where the Model has none", function () {
  var api = harness().open();
  var label = "Set as the Model's default installation: Default";
  assert.strictEqual(api.box(label).checked, true);
  assert.match(words(api.root), /The default install depth is 0\. Set Depth on the Psi-Install Types tab/);
  api.tick("Assemblies", false);
  api.button("Import").listeners.click();
  var item = plain(api.items()["install-default"]);
  assert.deepStrictEqual([item.choice, item.assignment], ["keep_local",
    { mode: "model_default", expected_settings: REVIEW.settings }]);
  api.dialog.source.actions.reset();
  api.tick(label, false);
  api.button("Import").listeners.click();
  assert.strictEqual(api.items()["install-default"], undefined);
});

test("the default installation starts unticked beside the Model's own, and is not offered as itself", function () {
  var installed = "ph_composer.windows.psi_install_types";
  var own = { id: "psi_Own000000001", values: { name: "Our sill" } };
  var records = { status: "completed", value: { records: [own] } };
  var settings = { default_psi_install_id: "psi_Own000000001", default_install_depth_m: 0.1 };
  var api = harness({ settings: settings });
  api.sections[installed] = records;
  api.open();
  var label = "Set as the Model's default installation: Default";
  assert.strictEqual(api.box(label).checked, false);
  assert.match(words(api.root), /Now: Our sill/);
  assert.doesNotMatch(words(api.root), /install depth is 0/);
  var here = REVIEW.comparison.rows.filter(function (row) { return row.record_id === "install-default"; })[0];
  var same = harness({ settings: { default_psi_install_id: here.candidates[0].id } }).open();
  assert.strictEqual(same.box(label), undefined);
});

test("an answer to the default installation goes when its record changes", function () {
  var installed = { status: "completed", value: { records: [{ id: "psi_Own000000001", values: { name: "Ours" } }] } };
  var api = harness({ settings: { default_psi_install_id: "psi_Own000000001" } });
  api.sections["ph_composer.windows.psi_install_types"] = installed;
  api.open();
  var label = "Set as the Model's default installation: Default";
  api.tick(label, true);
  api.revision += 1;
  api.refresh();
  api.settle();
  assert.strictEqual(api.box(label).checked, true, "nothing about the record changed");
  var row = api.rows.filter(function (each) { return each.record_id === "install-default"; })[0];
  row.expected_digest = "e".repeat(64);
  row.candidates[0].id = "psi_111111111111";
  api.revision += 1;
  api.refresh();
  api.settle();
  assert.strictEqual(api.box(label).checked, false);
});

test("the installation the user picked of two projects stands when the other one changes", function () {
  var rows = plain(REVIEW.comparison.rows);
  var first = rows.filter(function (row) { return row.record_id === "install-default"; })[0];
  var second = Object.assign(plain(first), { library_id: "synthetic.second", display_label: "Second",
    expected_digest: "a".repeat(64) });
  second.candidates[0].id = "psi_Second000001";
  rows.push(second);
  var api = harness({ rows: rows });
  api.installations = REVIEW.installations.concat(REVIEW.installations.map(function (row) {
    return Object.assign({}, row, { library_id: "synthetic.second" });
  }));
  api.open();
  var label = "Set as the Model's default installation: ";
  function boxes() { return [api.box(label + "Default").checked, api.box(label + "Second").checked]; }
  assert.deepStrictEqual(boxes(), [true, false]);
  api.tick(label + "Default", false);
  assert.deepStrictEqual(boxes(), [false, false], "clearing one does not tick the other");
  api.tick(label + "Second", true);
  api.rows.filter(function (row) { return row.record_id === "install-default"; })[0].expected_digest = "b".repeat(64);
  api.revision += 1;
  api.refresh();
  api.settle();
  assert.deepStrictEqual(boxes(), [false, true]);
});

test("an installation left out and brought back does not become a second default", function () {
  var rows = plain(REVIEW.comparison.rows);
  var first = rows.filter(function (row) { return row.record_id === "install-default"; })[0];
  rows.push(Object.assign(plain(first), { library_id: "synthetic.second", display_label: "Second", state: "new",
    choices: ["create"], default_choice: "create", candidates: [], needed_by: [], expected_digest: "a".repeat(64) }));
  var api = harness({ rows: rows });
  api.installations = REVIEW.installations.concat(REVIEW.installations.map(function (row) {
    return Object.assign({}, row, { library_id: "synthetic.second" });
  }));
  api.open();
  var label = "Set as the Model's default installation: ";
  var second = api.dialog.entries.filter(function (entry) { return entry.row.library_id === "synthetic.second"; })[0];
  function leaveOut(out) {
    second.out = out;
    api.dialog.paint();
  }
  leaveOut(false);
  api.tick(label + "Second", true);
  leaveOut(true);
  assert.strictEqual(api.box(label + "Second"), undefined);
  api.tick(label + "Default", true);
  leaveOut(false);
  assert.deepStrictEqual([api.box(label + "Default").checked, api.box(label + "Second").checked], [true, false]);
  api.tick("Assemblies", false);
  api.button("Import").listeners.click();
  assert.strictEqual(api.last("import").params.items.filter(function (item) { return item.assignment; }).length, 1);
});

test("a finished import closes with what it did", function () {
  var api = harness().open();
  api.tick("Assemblies", false);
  api.button("Import").listeners.click();
  assert.strictEqual(api.button("Cancel").disabled, true, "an import under way is not closed over");
  api.answer(api.last("import"), { value: { created: 12, updated: 5, linked: 0, kept: 1, items: [] } });
  assert.strictEqual(api.root.hidden, true);
  assert.deepStrictEqual(api.notices, [["Added 12, updated 5.", "success"]]);
});

test("a refused import marks its row, offers Locate and keeps every answer", function () {
  var api = harness().open();
  api.decide("use_library");
  var wool = REVIEW.comparison.rows.filter(function (row) { return row.record_id === "mineral-wool"; })[0];
  api.pick(api.row("materials", "mineral-wool"), wool.candidates[0].id, 0);
  api.button("Import").listeners.click();
  var reference = { instance_id: "unit-1", entity_path: [1, 2] };
  api.answer(api.last("import"), { status: "refused", code: "window.overlap",
    message: "The Type edit does not fit every Window host. Nothing was written.",
    detail: { item: { kind: "window_types", library_id: LIBRARY, record_id: "window-a" },
      blocked_units: [{ reference: reference, code: "window.overlap", message: "Overlaps." }] } });
  var row = api.row("window_types", "window-a");
  assert.strictEqual(api.root.hidden, false);
  assert.match(words(row), /The Type edit does not fit every Window host\. Nothing was written\. Locate/);
  assert.match(words(api.root), /Nothing was imported\. See Window A\./);
  assert.strictEqual(api.row("materials", "plywood").querySelector("select").value, "use_library");
  assert.deepStrictEqual(api.withdrawn, ["The Type edit does not fit every Window host. Nothing was written."],
    "said once, on the row");
  api.button("Locate what stops Window A").listeners.click();
  var located = api.sent.slice(-1)[0];
  assert.deepStrictEqual([located.type, located.payload.name, plain(located.payload.params)],
    ["view.invoke", "ph_composer.windows.units.locate", { units: [reference] }]);
  api.dialog.source.viewport.reset();
  api.pick(row, "keep_local");
  assert.doesNotMatch(words(row), /does not fit/, "a new answer clears the refusal");
  assert.strictEqual(api.button("Import").disabled, false);
});

test("a refusal with no Windows to show has no Locate, and one that names no row shows beside Import", function () {
  var api = harness().open();
  api.tick("Assemblies", false);
  api.button("Import").listeners.click();
  api.answer(api.last("import"), { status: "refused", code: "validation.failed",
    message: "A change is not possible. Nothing was written.",
    detail: { item: { kind: "window_types", library_id: LIBRARY, record_id: "window-c" } } });
  assert.strictEqual(api.button("Locate what stops Window C").hidden, true);
  api.button("Import").listeners.click();
  api.answer(api.last("import"), { status: "refused", code: "session.busy", message: "SketchUp is busy.",
    detail: null });
  assert.match(words(api.root), /SketchUp is busy\./);
  assert.doesNotMatch(words(api.row("window_types", "window-c")), /not possible/);
});

test("a refused link is listed so it can be left as it is, and a matching record is named", function () {
  var api = harness().open();
  api.decide("keep_local");
  var wool = REVIEW.comparison.rows.filter(function (row) { return row.record_id === "mineral-wool"; })[0];
  api.pick(api.row("materials", "mineral-wool"), wool.candidates[0].id, 0);
  function refuse(kind, id) {
    api.button("Import").listeners.click();
    api.answer(api.last("import"), { status: "refused", code: "target.changed", message: "It changed.",
      detail: { item: { kind: kind, library_id: LIBRARY, record_id: id } } });
  }
  refuse("materials", "felt");
  var felt = api.row("materials", "felt");
  assert.match(words(felt), /^Roofing felt Matches .*It changed\./);
  api.pick(felt, "skip");
  assert.strictEqual(felt.querySelector("select").value, "use_library", "the new Roof uses it");
  assert.strictEqual(felt.querySelector("select").disabled, true);
  api.pick(api.row("assemblies", "roof"), "skip");
  api.pick(felt, "skip");
  assert.match(words(api.root), /5 records already match\. Assemblies/);
  refuse("psi_install_types", "install-default");
  assert.strictEqual(api.items().felt, undefined);
  assert.match(words(api.root), /Default: It changed\./);
});

test("an import refused because a record changed since compares again and says so", function () {
  var api = harness().open();
  api.tick("Assemblies", false);
  api.button("Import").listeners.click();
  var message = "Window C changed here or in the library since it was compared. Compare again. Nothing was written.";
  api.answer(api.last("import"), { status: "refused", code: "library.comparison_changed", message: message,
    detail: { item: { kind: "window_types", library_id: LIBRARY, record_id: "window-c" } } });
  assert.strictEqual(api.asked("compare").length, 2);
  api.settle();
  assert.strictEqual(api.button("Import").disabled, false);
  assert.ok(words(api.root).indexOf(message) >= 0, "the reason stays beside Import");
  api.button("Import").listeners.click();
  api.answer(api.last("import"), { status: "refused", code: "library.catalog_stale", message: "Loaded again.",
    detail: null });
  assert.strictEqual(api.button("Import").disabled, true);
  api.generations.materials = ++api.generation;
  api.refresh();
  assert.strictEqual(api.asked("compare").length, 3);
});

test("an edit in the Model compares again and keeps the answers whose rows did not change", function () {
  var api = harness().open();
  api.pick(api.row("materials", "plywood"), "use_library");
  api.pick(api.row("materials", "cork"), "keep_local");
  api.revision += 1;
  api.rows.filter(function (row) { return row.record_id === "cork"; })[0].expected_digest = "f".repeat(64);
  api.refresh();
  assert.strictEqual(api.asked("compare").length, 2);
  assert.strictEqual(api.button("Import").disabled, true);
  assert.match(words(api.root), /Comparing with this Model…/);
  assert.strictEqual(api.row("materials", "plywood").querySelector("select").disabled, true);
  api.settle();
  assert.strictEqual(api.row("materials", "plywood").querySelector("select").value, "use_library");
  assert.strictEqual(api.row("materials", "cork").querySelector("select").value, "",
    "a record that changed since is asked again");
  api.refresh();
  assert.strictEqual(api.asked("compare").length, 2, "nothing moved, so nothing is read again");
});

test("a catalog loaded again elsewhere compares again at its new generation", function () {
  var api = harness().open();
  Object.keys(api.generations).forEach(function (kind) { api.generations[kind] = ++api.generation; });
  api.refresh();
  assert.deepStrictEqual(plain(api.last("compare").params.generations), plain(api.generations));
  api.answer(api.last("compare"), { status: "refused", code: "library.catalog_stale", message: "Stale." });
  assert.strictEqual(api.asked("compare").length, 2, "it waits for the snapshot that names the next one");
  api.generations.materials = ++api.generation;
  api.refresh();
  assert.strictEqual(api.asked("compare").length, 3);
});

test("a comparison is read page by page, and starts again when the Model moves between pages", function () {
  var api = harness();
  api.refresh();
  api.dialog.open();
  api.button("Synthetic project").listeners.click();
  REVIEW.provider.kinds.forEach(function (kind) {
    api.generations[kind] = ++api.generation;
    api.answer(api.last("load"), { value: { generation: api.generation, state: "loaded", failure: null } });
  });
  api.answer(api.last("compare"), { value: { rows: api.rows.slice(0, 5), next_cursor: "5" } });
  assert.strictEqual(api.last("compare").params.cursor, "5");
  api.answer(api.last("compare"), { status: "refused", code: "query.cursor_expired", message: "Expired." });
  assert.strictEqual(api.last("compare").params.cursor, undefined);
  api.answer(api.last("compare"), { value: { rows: api.rows.slice(0, 5), next_cursor: "5" } });
  api.answer(api.last("compare"), { value: { rows: api.rows.slice(5), next_cursor: null } });
  api.answer(api.last("catalog"), { value: { rows: plain(REVIEW.installations), next_cursor: null } });
  assert.strictEqual(api.root.querySelectorAll("[data-import-row]").length,
    api.rows.filter(function (row) { return row.state !== "same" && row.state !== "link"; }).length);
});

test("a library that cannot be read says why and is tried again", function () {
  var api = harness();
  api.refresh();
  api.dialog.open();
  api.button("Synthetic project").listeners.click();
  api.answer(api.last("load"), { value: { generation: null, state: "failed",
    failure: { code: "library.file_unreadable", message: "The library file could not be read." } } });
  assert.match(words(api.root), /The library file could not be read\./);
  assert.strictEqual(api.button("Import").hidden, true);
  api.button("Try again").listeners.click();
  api.answered = api.sent.length - 1;
  api.settle();
  assert.strictEqual(api.button("Import").hidden, false);
});

test("a hosted library's load is followed until it ends", function () {
  var hosted = Object.assign({}, REVIEW.provider, { kinds: ["materials"], replaceable: undefined,
    connection: { state: "connected" } });
  var api = harness({ providers: [hosted] });
  api.refresh();
  api.dialog.open();
  api.button("Synthetic project").listeners.click();
  // The host's snapshot that shows the load running comes before its answer.
  api.unread = "loading";
  api.answer(api.last("load"), { value: { generation: null, state: "loading", failure: null } });
  assert.strictEqual(api.button("Use a newer file").hidden, true);
  assert.match(words(api.root), /Reading the library…/);
  assert.strictEqual(api.asked("compare").length, 0);
  api.generations.materials = 1;
  api.refresh();
  assert.deepStrictEqual(plain(api.last("compare").params.generations), { materials: 1 });
});

test("a hosted refresh that is cancelled is not taken for the new catalog, however soon it ends", function () {
  var hosted = Object.assign({}, REVIEW.provider, { kinds: ["materials"], connection: { state: "connected" } });
  var api = harness({ providers: [hosted] });
  api.generations.materials = 7;
  api.refresh();
  api.dialog.open();
  api.button("Synthetic project").listeners.click();
  // It ended before any snapshot showed it running.
  api.catalogState = "cancelled";
  api.answer(api.last("load"), { value: { generation: 7, state: "loading", failure: null } });
  assert.strictEqual(api.asked("compare").length, 0);
  assert.match(words(api.root), /Loading was cancelled\./);
  api.button("Try again").listeners.click();
  api.catalogState = "loading";
  api.answer(api.last("load"), { value: { generation: 7, state: "loading", failure: null } });
  assert.strictEqual(api.asked("compare").length, 0, "generation 7 is the one it had");
  api.generations.materials = 8;
  api.catalogState = "ready";
  api.refresh();
  assert.deepStrictEqual(plain(api.last("compare").params.generations), { materials: 8 });
});

test("only a library added from one file offers a newer one", function () {
  var folder = Object.assign({}, REVIEW.provider, { replaceable: undefined });
  assert.strictEqual(harness({ providers: [folder] }).open().button("Use a newer file").hidden, true);
  assert.strictEqual(harness().open().button("Use a newer file").hidden, false);
});

test("the installation catalog is read once while its generation stands", function () {
  var api = harness().open();
  api.revision += 1;
  api.refresh();
  api.settle();
  assert.deepStrictEqual([api.asked("compare").length, api.asked("catalog").length], [2, 1]);
  assert.ok(api.box("Set as the Model's default installation: Default"));
  api.generations.psi_install_types = ++api.generation;
  api.refresh();
  api.settle();
  assert.strictEqual(api.asked("catalog").length, 2);
});

test("a newer file is read in place of the old one, and another project's file changes nothing", function () {
  var api = harness().open();
  api.pick(api.row("materials", "plywood"), "use_library");
  api.button("Use a newer file").listeners.click();
  assert.deepStrictEqual(plain(api.last("providers.replace_file").params), { provider_id: LIBRARY });
  api.answer(api.last("providers.replace_file"), { status: "refused", code: "library.identity_conflict",
    message: "The newer file holds a different library." });
  assert.match(words(api.root), /The newer file holds a different library\./);
  assert.strictEqual(api.asked("compare").length, 1);
  api.button("Use a newer file").listeners.click();
  api.generations = {};
  api.refresh();
  assert.strictEqual(api.asked("load").length, 6, "the dropped catalogs wait for the file's answer");
  api.answer(api.last("providers.replace_file"), { value: [] });
  api.settle();
  assert.strictEqual(api.asked("load").length, 12);
  assert.strictEqual(api.asked("compare").length, 2);
  assert.strictEqual(api.row("materials", "plywood").querySelector("select").value, "use_library");
});

test("a file added here opens, and one already in the list says so", function () {
  var api = harness({ providers: [] });
  api.refresh();
  api.dialog.open();
  assert.match(words(api.root), /Add the library file to import from\./);
  api.button("Add a file…").listeners.click();
  assert.strictEqual(api.button("Cancel").disabled, true, "the file dialog is open");
  api.answer(api.last("providers.add_file"), { value: [REVIEW.provider] });
  assert.strictEqual(api.asked("load").length, 0, "the snapshot has not listed it yet");
  api.providers = [REVIEW.provider];
  api.refresh();
  api.settle();
  assert.strictEqual(api.button("Import").hidden, false);
  var closed = harness({ providers: [] });
  closed.refresh();
  closed.dialog.open();
  closed.button("Add a file…").listeners.click();
  closed.answer(closed.last("providers.add_file"), { value: [REVIEW.provider] });
  closed.button("Cancel").listeners.click();
  closed.providers = [REVIEW.provider];
  closed.refresh();
  assert.strictEqual(closed.asked("load").length, 0, "a closed dialog reads nothing");
  var twice = harness();
  twice.refresh();
  twice.dialog.open();
  twice.button("Add a file…").listeners.click();
  twice.answer(twice.last("providers.add_file"), { value: [REVIEW.provider] });
  assert.match(words(twice.root), /That library is already in the list\./);
});

test("Cancel forgets the review, and a late answer or a dispose while a request is out changes nothing", function () {
  var api = harness();
  api.refresh();
  api.dialog.open();
  api.button("Synthetic project").listeners.click();
  var pending = api.last("load");
  api.button("Cancel").listeners.click();
  assert.strictEqual(api.root.hidden, true);
  api.answer(pending, { value: { generation: 1, state: "loaded", failure: null } });
  assert.strictEqual(api.asked("load").length, 1);
  api.dialog.open();
  assert.match(words(api.root), /Choose the library to import from/);
  api.button("Synthetic project").listeners.click();
  api.settle();
  api.tick("Assemblies", false);
  api.button("Import").listeners.click();
  var sent = api.sent.length;
  api.dialog.dispose();
  api.answer(api.last("import"), { value: { created: 1, updated: 0, linked: 0, kept: 0, items: [] } });
  assert.deepStrictEqual([api.sent.length, api.notices.length, api.root.hidden], [sent, 0, true]);
});

test("one import takes 500 records", function () {
  var row = REVIEW.comparison.rows.filter(function (each) { return each.record_id === "slate"; })[0];
  var rows = [];
  for (var index = 0; index < 501; index += 1) {
    rows.push(Object.assign({}, row, { record_id: "new-" + index, display_label: "New " + index }));
  }
  var api = harness({ rows: rows }).open();
  assert.strictEqual(api.button("Import").disabled, true);
  assert.match(words(api.root), /One import takes up to 500 records\./);
  api.pick(api.row("materials", "new-0"), "skip");
  assert.strictEqual(api.button("Import").disabled, false);
  var felt = REVIEW.comparison.rows.filter(function (each) { return each.record_id === "felt"; })[0];
  var links = harness({ rows: rows.map(function (each) {
    return Object.assign({}, felt, { record_id: each.record_id, display_label: each.display_label });
  }) }).open();
  assert.strictEqual(links.button("Import").disabled, true);
  links.pick(links.row("materials", "new-0"), "skip");
  assert.strictEqual(links.button("Import").disabled, false, "records to be linked are listed when there are too many");
});
