"use strict";

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function createTableHarness(stubs) {
  var context = {
    document: dom.buildDocument("<div></div>"),
    innerWidth: 1280,
    getComputedStyle: dom.getComputedStyle,
    setTimeout: setTimeout,
    clearTimeout: clearTimeout
  };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["table"], stubs);
  var root = context.document.createElement("div");
  context.document.body.appendChild(root);
  return { root: root, table: modules.table, icons: modules.icons };
}

function makeRow(key, name, extra) {
  return Object.assign({
    key: key,
    depth: 0,
    tier: "Item",
    parent: null,
    record: { id: key, name: name, values: { name: name } }
  }, extra || {});
}

test("row-action icons render SVG markup on creation, skip redundant renders, update, and remove", function () {
  var svgCalls = [];
  var harness = createTableHarness();
  var realSvgIcon = harness.icons.svgIcon;
  harness.icons.svgIcon = function (name, size) {
    svgCalls.push(name + ":" + size);
    return realSvgIcon(name, size);
  };
  var columns = [["actions", "Actions"], ["name", "Name"]];
  var row = makeRow("r1", "Wall");
  var actions = [
    { id: "open", label: "Open Wall", icon: "enter" },
    { id: "duplicate", label: "Duplicate Wall", icon: "duplicate", starts: true },
    { id: "delete", label: "Delete Wall", icon: "delete" }
  ];
  function render(items) {
    harness.table.table(harness.root, [row], {
      rows: [row],
      columns: columns,
      value: function (entry, field) { return entry.record.values[field]; },
      actions: function () { return items; },
      empty: "Empty."
    });
  }

  render(actions);
  var buttons = harness.root.querySelectorAll(".row-icon");
  assert.strictEqual(buttons.length, 3);
  assert.deepStrictEqual(svgCalls, ["enter:16", "duplicate:16", "delete:16"]);
  actions.forEach(function (item, index) {
    var button = buttons[index];
    assert.match(button.innerHTML, /^<svg width="16" height="16"[\s\S]*<\/svg>$/);
    assert.strictEqual(button.innerHTML, realSvgIcon(item.icon, 16));
    assert.strictEqual(button.getAttribute("data-row-action"), item.id);
    assert.strictEqual(button.getAttribute("aria-label"), item.label);
    assert.strictEqual(button.getAttribute("data-tooltip"), item.label);
    assert.strictEqual(button.classList.contains("row-icon-starts"), Boolean(item.starts));
  });

  // Same icon with a new action object updates label without re-rendering SVG markup.
  svgCalls.length = 0;
  var relabeled = [
    { id: "open", label: "Open Exterior Wall", icon: "enter" },
    { id: "duplicate", label: "Duplicate Wall", icon: "duplicate", starts: true },
    { id: "delete", label: "Delete Wall", icon: "delete" }
  ];
  render(relabeled);
  assert.deepStrictEqual(svgCalls, []);
  assert.strictEqual(buttons[0].getAttribute("aria-label"), "Open Exterior Wall");
  assert.strictEqual(buttons[0].innerHTML, realSvgIcon("enter", 16));

  // Changing item.icon updates the button SVG markup.
  var swapped = [
    { id: "open", label: "Close Exterior Wall", icon: "close" },
    { id: "duplicate", label: "Duplicate Wall", icon: "duplicate", starts: true }
  ];
  render(swapped);
  assert.deepStrictEqual(svgCalls, ["close:16"]);
  assert.strictEqual(buttons[0].innerHTML, realSvgIcon("close", 16));

  // Removing an action removes its button from the Actions cell.
  var remaining = harness.root.querySelectorAll(".row-icon");
  assert.strictEqual(remaining.length, 2);
  assert.strictEqual(remaining[0].getAttribute("data-row-action"), "open");
  assert.strictEqual(remaining[1].getAttribute("data-row-action"), "duplicate");
});

test("row-action click dispatches the latest item and ignores disabled or unavailable actions", function () {
  var harness = createTableHarness();
  var received = [];
  var columns = [["actions", "Actions"], ["name", "Name"]];
  var row = makeRow("r1", "Wall");
  function render(item) {
    harness.table.table(harness.root, [row], {
      rows: [row],
      columns: columns,
      value: function (entry, field) { return entry.record.values[field]; },
      actions: function () { return [item]; },
      action: function (entry, actionItem, node) {
        received.push({ key: entry.key, label: actionItem.label, action: node.getAttribute("data-row-action") });
      },
      empty: "Empty."
    });
  }

  var first = { id: "open", label: "First", icon: "enter" };
  var second = { id: "open", label: "Second", icon: "enter" };
  render(first);
  render(second);
  var button = harness.root.querySelector(".row-icon");
  button.listeners.click({});
  assert.deepStrictEqual(received, [{ key: "r1", label: "Second", action: "open" }]);

  render({ id: "open", label: "Locked", icon: "enter", unavailable: "Locked" });
  assert.strictEqual(button.getAttribute("aria-disabled"), "true");
  button.listeners.click({});
  assert.strictEqual(received.length, 1);

  render({ id: "open", label: "Disabled", icon: "enter", disabled: true });
  assert.strictEqual(button.disabled, true);
  button.listeners.click({});
  assert.strictEqual(received.length, 1);
});

test("retainCells paints newly created rows while preserving unchanged existing rows", function () {
  var harness = createTableHarness();
  var columns = [["hierarchy", "Hierarchy"], ["name", "Name"]];
  var parent = makeRow("z1", "Living Zone", { depth: 0, tier: "Zone" });
  var child = makeRow("f1", "South Wall", { depth: 1, tier: "Face", parent: "z1" });
  var valueCalls = [];
  var expanded = { z1: false };
  function render(retainCells) {
    harness.table.table(harness.root, [parent, child], {
      rows: [parent, child],
      columns: columns,
      expanded: expanded,
      value: function (entry, field) {
        valueCalls.push(entry.key + ":" + field);
        return entry.record.values[field];
      },
      empty: "Empty."
    }, retainCells);
  }

  render(false);
  var parentRow = harness.root.querySelector("[data-row-key='z1']");
  var parentNameCell = parentRow.querySelector(".col-name");
  assert.strictEqual(parentNameCell.textContent, "Living Zone");
  assert.strictEqual(harness.root.querySelector("[data-row-key='f1']"), null);

  // Expanding with retainCells=true creates the child row for the first time; its cells must paint.
  valueCalls.length = 0;
  expanded.z1 = true;
  render(true);
  var childRow = harness.root.querySelector("[data-row-key='f1']");
  var childNameCell = childRow.querySelector(".col-name");
  assert.strictEqual(childNameCell.textContent, "South Wall");
  assert.deepStrictEqual(valueCalls, ["f1:name"]);
  assert.strictEqual(parentNameCell.textContent, "Living Zone");
});

test("column alignment uses mounted cell references in paint order and updates after sorting", function () {
  var harness = createTableHarness();
  var rows = Array.from({ length: 13 }, function (_, i) { return makeRow("r" + i, String(i)); });
  rows.push(makeRow("text", "Text"));
  function render() {
    harness.table.table(harness.root, rows, { rows: rows, columns: [["value", "Value"]],
      value: function (row) { return row.record.name; } }, true);
  }
  render();
  var table = harness.root._table;
  assert.ok(table.headers.value.classList.contains("is-end"));
  var scans = 0;
  Object.values(table.rows).forEach(function (entry) {
    var query = entry.node.querySelector;
    entry.node.querySelector = function (selector) {
      if (selector === ".col-value") scans += 1;
      return query.call(this, selector);
    };
  });
  rows.reverse();
  render();
  assert.strictEqual(scans, 0);
  assert.ok(!table.headers.value.classList.contains("is-end"));
  assert.ok(table.rows.r0.cells.value.classList.contains("is-start"));
});

test("scroll reads header positions before changing any clipping classes", function () {
  var harness = createTableHarness(), root = harness.root, rows = [makeRow("r1", "Wall")];
  harness.table.table(root, rows, { rows: rows, columns: [["name", "Name"], ["type", "Type"]],
    value: function (row) { return row.record.name; } });
  root.classList.add("is-overflowing");
  var steps = [];
  ["name", "type"].forEach(function (field) {
    var header = root._table.headers[field];
    header._label.getBoundingClientRect = function () { steps.push("read"); return { left: -10 }; };
    var toggle = header.classList.toggle;
    header.classList.toggle = function () { steps.push("write"); return toggle.apply(this, arguments); };
  });
  root.dispatchEvent({ type: "scroll" });
  assert.deepStrictEqual(steps, ["read", "read", "write", "write"]);
});

test("scroll measures validation messages only inside its scroller and document scroll updates all", function () {
  var harness = createTableHarness(), root = harness.root, doc = root.parentNode.ownerDocument;
  function error(parent) {
    var cell = doc.createElement("td"), message = doc.createElement("span");
    cell.className = "has-cell-error"; message.className = "cell-error";
    cell.appendChild(message); parent.appendChild(cell);
    return message;
  }
  var inside = error(root), outside = error(doc.body);
  doc.dispatchEvent({ type: "scroll", target: root });
  assert.ok(inside.style.top);
  assert.strictEqual(outside.style.top, undefined);
  doc.dispatchEvent({ type: "scroll", target: doc });
  assert.ok(outside.style.top);
});
