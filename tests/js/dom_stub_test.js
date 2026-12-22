"use strict";

/* The DOM stub dispatches as the floor host's Chromium 137 does: a target's capture listeners run before its
   other listeners, and stopPropagation in one pass skips the passes after it. */

var assert = require("assert");
var test = require("node:test");
var dom = require("../support/dom_stub");

function tree(order, stopIn) {
  var parent = dom.element("div");
  var child = dom.element("button");
  parent.appendChild(child);
  function listener(name) {
    return function (event) {
      order.push(name);
      if (name === stopIn) event.stopPropagation();
    };
  }
  parent.addEventListener("click", listener("parent capture"), true);
  parent.addEventListener("click", listener("parent bubble"));
  child.addEventListener("click", listener("target bubble"));
  child.addEventListener("click", listener("target capture"), true);
  child.addEventListener("click", listener("target capture 2"), true);
  return child;
}

test("a target's capture listeners run first, and stopping in that pass skips its others", function () {
  var order = [];
  dom.dispatch(tree(order, null), { type: "click" });
  assert.deepStrictEqual(order,
    ["parent capture", "target capture", "target capture 2", "target bubble", "parent bubble"]);

  var stopped = [];
  dom.dispatch(tree(stopped, "target capture"), { type: "click" });
  assert.deepStrictEqual(stopped, ["parent capture", "target capture", "target capture 2"]);
});
