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

test("the stub refuses to load outside the memory guard and names the command that has it", function () {
  var env = Object.assign({}, process.env);
  var load = function () {
    return require("child_process").spawnSync(process.execPath, ["-e", "require('./tests/support/dom_stub.js')"],
      { cwd: require("path").resolve(__dirname, "..", ".."), env: env, encoding: "utf8" });
  };
  assert.strictEqual(load().status, 0);
  delete env.PHC_JS_TEST_GUARD;
  var refused = load();
  assert.notStrictEqual(refused.status, 0);
  assert.match(refused.stderr, /make test-js T=/);
});
