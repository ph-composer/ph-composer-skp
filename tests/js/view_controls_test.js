"use strict";
var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function setup(options) {
  var doc = dom.buildDocument("<div></div>");
  var context = { document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800 };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["view_controls", "column_menu"]);
  var changes = 0;
  var controls = new modules.view_controls.ViewControls(Object.assign({
    label: "Assemblies",
    placeholder: "Name or notes",
    fields: [["name", "Name"], ["total_thickness_mm", "Thickness (mm)"]],
    initialOrder: "name"
  }, options || {}), function () { changes += 1; });
  doc.body.appendChild(controls.root);
  return {
    controls: controls,
    ColumnMenu: modules.column_menu.ColumnMenu,
    changes: function () { return changes; }
  };
}

test("directionToggle announces the new sort order through a status live region", function () {
  var o = setup();
  var status = o.controls.sortStatus;
  assert.ok(status, "ViewControls exposes a sort status element");
  assert.strictEqual(status.getAttribute("role"), "status");
  assert.strictEqual(status.getAttribute("aria-atomic"), "true");
  assert.strictEqual(status.textContent, "", "silent until the user changes sort order");

  o.controls.directionToggle.listeners.click({});
  assert.strictEqual(o.controls.direction.value, "desc");
  assert.strictEqual(status.textContent, "Ordered by Name, descending.");

  o.controls.orderBy.value = "total_thickness_mm";
  o.controls.directionToggle.listeners.click({});
  assert.strictEqual(o.controls.direction.value, "asc");
  assert.strictEqual(status.textContent, "Ordered by Thickness (mm), ascending.");
});

test("columnSort sortBy announces the column label and direction", function () {
  var o = setup({ columnSort: true });
  var status = o.controls.sortStatus;
  assert.strictEqual(status.textContent, "");

  var menu = new o.ColumnMenu({
    label: "Type",
    sort: {
      current: function () { return o.controls.columnDirection("face_type"); },
      choose: function (direction, label) { o.controls.sortBy("face_type", direction, label); }
    }
  });
  menu.fill();
  var buttons = menu.bubble.content.querySelectorAll("button");
  buttons[1].listeners.click({});
  assert.strictEqual(o.controls.sortField(), "face_type");
  assert.strictEqual(o.controls.sortDirection(), "desc");
  assert.strictEqual(status.textContent, "Ordered by Type, descending.");

  buttons[0].listeners.click({});
  assert.strictEqual(o.controls.sortDirection(), "asc");
  assert.strictEqual(status.textContent, "Ordered by Type, ascending.");

  // Switching views clears the shared status so choosing the same sort in another view writes a fresh update.
  o.controls.clearSortStatus();
  assert.strictEqual(status.textContent, "");
  buttons[0].listeners.click({});
  assert.strictEqual(status.textContent, "Ordered by Type, ascending.");
});
