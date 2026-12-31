"use strict";
var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

function setup() {
  var doc = dom.buildDocument("<div></div>");
  var context = { document: doc, Intl: Intl, innerWidth: 1280, innerHeight: 800 };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["dom", "workspace"]);
  var root = doc.createElement("div");
  doc.body.appendChild(root);
  return { doc: doc, dom: modules.dom, ui: modules.workspace, root: root };
}

test("focusKeeper preserves focus by data-focus-key across replaceChildren", function () {
  var o = setup();
  var keeper = o.ui.focusKeeper(o.root);
  var first = o.ui.button("Action");
  first.setAttribute("data-focus-key", "act");
  o.root.appendChild(first);
  first.focus();
  assert.strictEqual(o.doc.activeElement, first);

  var replacement = o.ui.button("Action");
  replacement.setAttribute("data-focus-key", "act");
  keeper.preserve(function () {
    o.root.replaceChildren(replacement);
  });
  assert.strictEqual(o.doc.activeElement, replacement);
});

test("focusKeeper survives transient disable and Chromium deferred blur while isBusy", function () {
  var o = setup();
  var busy = false;
  var keeper = o.ui.focusKeeper(o.root, { isBusy: function () { return busy; } });
  var btn = o.ui.button("Place");
  btn.setAttribute("data-focus-key", "place");
  o.root.appendChild(btn);
  btn.focus();

  // Synchronous turn when request starts: Chromium has not yet blurred the newly disabled button.
  keeper.capture();
  busy = true;
  btn.disabled = true;
  keeper.restore();

  // Next microtask/frame: Chromium blurs the disabled button to body.
  o.doc.activeElement = o.doc.body;

  // Async reply arrives: button re-enables and focus returns.
  keeper.capture();
  busy = false;
  btn.disabled = false;
  assert.strictEqual(keeper.restore(), true);
  assert.strictEqual(o.doc.activeElement, btn);
});

test("focusKeeper never steals focus when the user moved focus elsewhere while busy", function () {
  var o = setup();
  var busy = false;
  var keeper = o.ui.focusKeeper(o.root, { isBusy: function () { return busy; } });
  var first = o.ui.button("First");
  var other = o.ui.button("Other");
  o.root.appendChild(first);
  o.doc.body.appendChild(other);
  first.focus();

  keeper.capture();
  busy = true;
  first.disabled = true;
  keeper.restore();

  // User moves focus to another control before the reply arrives.
  other.focus();

  keeper.capture();
  busy = false;
  first.disabled = false;
  assert.strictEqual(keeper.restore(), false);
  assert.strictEqual(o.doc.activeElement, other);
});

test("focusKeeper uses fallback when the control disappears and skips hidden roots", function () {
  var o = setup();
  var keeper = o.ui.focusKeeper(o.root, {
    fallback: function (key) { return key === "start" ? "cancel" : null; }
  });
  var start = o.ui.button("Start");
  start.setAttribute("data-focus-key", "start");
  o.root.appendChild(start);
  start.focus();

  var cancel = o.ui.button("Cancel");
  cancel.setAttribute("data-focus-key", "cancel");
  keeper.preserve(function () {
    o.root.replaceChildren(cancel);
  });
  assert.strictEqual(o.doc.activeElement, cancel);

  // Hidden root never receives focus.
  var next = o.ui.button("Next");
  next.setAttribute("data-focus-key", "cancel");
  o.root.hidden = true;
  keeper.preserve(function () {
    o.root.replaceChildren(next);
  });
  assert.notStrictEqual(o.doc.activeElement, next);
});

test("focusKeeper discards pending focus if the user focuses and blurs another control while busy", function () {
  var o = setup();
  var busy = false;
  var keeper = o.ui.focusKeeper(o.root, { isBusy: function () { return busy; } });
  var first = o.ui.button("First");
  var other = o.ui.button("Other");
  o.root.appendChild(first);
  o.doc.body.appendChild(other);
  first.focus();

  keeper.capture();
  busy = true;
  first.disabled = true;
  keeper.restore();

  // Focus moves to another control and then leaves it before the reply arrives.
  other.focus();
  o.doc.dispatchEvent({ type: "focusin", target: other });
  other.blur();
  o.doc.activeElement = o.doc.body;

  keeper.capture();
  busy = false;
  first.disabled = false;
  assert.strictEqual(keeper.restore(), false);
  assert.strictEqual(o.doc.activeElement, o.doc.body);
});

test("focusKeeper restores an enabled rebuilt control while busy and never calls custom find with null", function () {
  var o = setup();
  var busy = true;
  var findCalls = [];
  var fallbackTarget = o.ui.button("Fallback");
  o.root.appendChild(fallbackTarget);
  var keeper = o.ui.focusKeeper(o.root, {
    isBusy: function () { return busy; },
    find: function (key) {
      findCalls.push(key);
      return o.root.querySelector("[data-focus-key='" + key + "']");
    },
    fallback: function () { return fallbackTarget; }
  });
  var zoom = o.ui.button("Zoom in");
  zoom.setAttribute("data-focus-key", "zoom-in");
  o.root.appendChild(zoom);
  zoom.focus();

  var rebuiltZoom = o.ui.button("Zoom in");
  rebuiltZoom.setAttribute("data-focus-key", "zoom-in");
  keeper.preserve(function () {
    o.root.replaceChildren(fallbackTarget, rebuiltZoom);
  });
  assert.strictEqual(o.doc.activeElement === rebuiltZoom, true, "enabled control regains focus immediately while busy");

  // Disconnecting an unkeyed control while not busy skips custom find and runs fallback cleanly.
  busy = false;
  findCalls.length = 0;
  var unkeyed = o.ui.button("Temporary");
  o.root.appendChild(unkeyed);
  unkeyed.focus();
  keeper.preserve(function () {
    o.root.replaceChildren(fallbackTarget);
  });
  assert.deepStrictEqual(findCalls, []);
  assert.strictEqual(o.doc.activeElement === fallbackTarget, true);
});

test("focusKeeper runs fallback immediately when a captured control hides before Chromium blurs", function () {
  var o = setup();
  var bar = o.ui.element("div");
  var stop = o.ui.button("Stop placing");
  var place = o.ui.button("Place");
  bar.appendChild(stop);
  o.root.appendChild(bar);
  o.root.appendChild(place);
  var keeper = o.ui.focusKeeper(o.root, {
    fallback: function (_key, node) { return node === stop ? place : null; }
  });
  stop.focus();
  // Synchronous hide leaves document.activeElement pointing at the hidden node until Chromium's next fixup pass.
  keeper.preserve(function () {
    bar.hidden = true;
  });
  assert.strictEqual(o.doc.activeElement === place, true,
    "fallback takes focus immediately when the captured control hides while still activeElement");
});
