"use strict";

/* The amber mark on the Psi-Install Types tab's Default install depth (features/windows/inventory.js): shown, and said
   in the control's name, while the depth is 0; gone once a depth is typed. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");
var panelSource = require("../support/panel_source");

test("the default install depth carries an amber mark until it is above 0", function () {
  var context = { document: dom.buildDocument(panelSource.markup("index.html")), Intl: Intl, innerWidth: 1280,
    innerHeight: 800, setTimeout: function () { return 0; }, clearTimeout: function () {} };
  context.window = context;
  dom.attachEvents(context);
  var modules = panelSource.start(context, ["features/windows/inventory"]);
  var trigger = dom.element("button");
  trigger.appendChild(dom.element("span"));
  var control = { depthBubble: { trigger: trigger }, settings: { default_install_depth_m: 0 } };
  var paint = modules["features/windows/inventory"].Inventory.prototype.paintDepthMark;
  function shown(depth) {
    control.settings.default_install_depth_m = depth;
    trigger.setAttribute("aria-label", "Default install depth: " + depth + " m");
    paint.call(control);
    return trigger.querySelectorAll(".window-default-mark").length;
  }
  assert.strictEqual(shown(0), 1);
  assert.strictEqual(shown(0), 1, "painted once");
  assert.strictEqual(trigger.getAttribute("aria-label"), "Default install depth: 0 m. " +
    "Window Types with no install depth of their own export with 0. Enter a depth.");
  assert.strictEqual(shown(0.1), 0);
  assert.strictEqual(trigger.getAttribute("aria-label"), "Default install depth: 0.1 m");
  assert.strictEqual(trigger.getAttribute("data-tooltip"), null);
});
