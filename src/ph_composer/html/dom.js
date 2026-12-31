/* DOM and text primitives every panel file builds from. No state, no domain vocabulary. */
PhComposerUI.define("dom", [], function () {
  "use strict";
  var SVG_NS = "http://www.w3.org/2000/svg";

  function element(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  }
  function svg(tag, attrs, text) {
    var node = document.createElementNS(SVG_NS, tag);
    Object.keys(attrs || {}).forEach(function (key) { node.setAttribute(key, String(attrs[key])); });
    if (text !== undefined) node.textContent = text;
    return node;
  }
  function button(label, handler, disabled) {
    var node = element("button", "", label);
    node.type = "button";
    node.disabled = Boolean(disabled);
    if (handler) node.addEventListener("click", handler);
    return node;
  }
  function option(value, text) { var node = element("option", "", text); node.value = value; return node; }
  /* One tooltip source: browser title hints would cover the panel's styled tooltip after a long hover. */
  function tooltip(node, text) {
    node.removeAttribute("title");
    if (text) node.setAttribute("data-tooltip", String(text));
    else node.removeAttribute("data-tooltip");
    return node;
  }
  /* Writes a label whose leading PH symbol takes its subscript: "Uf W/(m² K)" sets U with f, "ψ-install" sets ψ
     with install. Only the window symbols (Uf, Ug, Uw, ψg, ψ-install) qualify; words such as "Used" or
     "U-value" are written as is. One inline run, so a column layout never splits the symbol. */
  function symbolText(node, text) {
    var symbol = /^(U|\u03c8)-?(f|g|w|install)(?=\s|$)(.*)$/.exec(String(text));
    node.textContent = symbol ? "" : text;
    if (!symbol) return node;
    node.appendChild(element("span", "", symbol[1])); node.appendChild(element("sub", "", symbol[2]));
    if (symbol[3]) node.appendChild(element("span", "", symbol[3]));
    return node;
  }
  function titleCase(value) {
    if (value === null || value === undefined) return "";
    return String(value).replace(/_/g, " ").replace(/^./, function (letter) { return letter.toUpperCase(); });
  }
  function number(value, factor) {
    return typeof value === "number" && isFinite(value) ? (factor ? String(value) : value.toFixed(2)) : "-";
  }
  function blank(value) { return value === null || value === undefined || value === ""; }
  function compareText(a, b) {
    return String(a).localeCompare(String(b), undefined, { numeric: true, sensitivity: "base" });
  }
  /* A label/value line, as a details bubble or an inspector shows it. */
  function propertyRow(label, value, unit, prefix) {
    var row = element("div", "phc-property-row"); row.appendChild(element("span", "", label));
    row.appendChild(element("span", "phc-property-value",
      (prefix || "") + (blank(value) ? "—" : String(value)) + (unit ? " " + unit : "")));
    return row;
  }
  /* A short "this changed" pulse: a small rise, then a highlight halo that fades. Used where a surface
     changes under the user without them moving it, so the change is never silent. A host without the Web
     Animations API, or a user who asked for reduced motion, simply gets the new state. */
  function pulse(node) {
    if (!node || !node.animate) return null;
    if (window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches) return null;
    if (node.phcPulse) node.phcPulse.forEach(function (animation) { animation.cancel(); });
    node.phcPulse = [
      node.animate([
        { transform: "translateY(4px)", opacity: 0.55 },
        { transform: "translateY(-1px)", opacity: 1, offset: 0.6 },
        { transform: "none", opacity: 1 }
      ], { duration: 260, easing: "ease-out" }),
      node.animate([
        { boxShadow: "0 0 0 4px var(--interaction-highlight-tint)", offset: 0 },
        { boxShadow: "0 0 0 4px var(--interaction-highlight-tint)", offset: 0.3 },
        { boxShadow: "0 0 0 0 transparent", offset: 1 }
      ], { duration: 620, easing: "ease-out" })
    ];
    return node.phcPulse;
  }

  /* Runs `paint` only when `inputs` differ from the last call for this owner and key, and returns whether they
     differed, so a caller may also guard its own body. The key names one paint of the owner, so one owner can
     memoise several independently. Pass small inputs (a generation, an id list, a profile) where the caller has
     them; the signature is their JSON. */
  function memoPaint(owner, key, inputs, paint) {
    var signature = JSON.stringify(inputs);
    var memo = owner._memoPaint || (owner._memoPaint = Object.create(null));
    if (memo[key] === signature) return false;
    memo[key] = signature;
    if (paint) paint();
    return true;
  }

  /* A filled chip's label: whichever of white and the near-black ink has the higher WCAG contrast against the
     fill, so no fill can carry dark text where white reads better. The two inks cross at relative luminance
     0.19, where each is about 4.3:1, so every colour a chip can take meets that floor; the palette the Zone
     options dialog offers sits at 4.5:1 or better. */
  var CHIP_INK = { light: "#FFFFFF", dark: "#111111" };
  function relativeLuminance(hex) {
    var channels = [1, 3, 5].map(function (start) {
      var value = parseInt(hex.slice(start, start + 2), 16) / 255;
      return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4);
    });
    return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
  }
  function contrastRatio(a, b) {
    var first = relativeLuminance(a) + 0.05, second = relativeLuminance(b) + 0.05;
    return Math.max(first, second) / Math.min(first, second);
  }
  function chipInk(hex) {
    return contrastRatio(hex, CHIP_INK.light) >= contrastRatio(hex, CHIP_INK.dark) ? CHIP_INK.light : CHIP_INK.dark;
  }
  /* Colours a chip from a stored `#rrggbb`: the fill, its label and its choice chevron. Anything else leaves
     the neutral pill. */
  function paintChip(node, hex) {
    var valid = /^#[0-9a-f]{6}$/i.test(hex || ""), ink = valid ? chipInk(hex) : null;
    if (!valid) { node.style.removeProperty("--category-fill"); node.style.removeProperty("--category-ink"); }
    else { node.style.setProperty("--category-fill", hex); node.style.setProperty("--category-ink", ink); }
    if (ink === CHIP_INK.light) node.style.setProperty("--choice-chevron", "var(--choice-chevron-light)");
    else node.style.removeProperty("--choice-chevron");
  }

  /* Keeps keyboard focus across a DOM replacement (`replaceChildren`) and across a transient `disabled = true`
     while a host request is in flight. `options`:
       - `isBusy()`: true while a request that disabled controls is still unanswered; focus memory stays
         pending across Chromium's deferred blur fixup until `!isBusy()`, unless the user moves focus elsewhere.
       - `match(node)`: optional predicate limiting which controls inside `root` are tracked.
       - `keyOf(node)`: optional focus-identity reader (defaults to `data-focus-key`).
       - `find(key)`: optional lookup inside `root` (defaults to matching `data-focus-key`).
       - `fallback(key, node)`: optional function returning a fallback key or element when the original
         control is gone or permanently disabled once `!isBusy()`.
     Never steals focus when the user moved focus to another control, or while `root` is hidden. */
  function focusLost(active) {
    return !active || active === document.body || active === document.documentElement || !active.isConnected;
  }
  function isVisible(node) {
    if (!node || !node.isConnected) return false;
    var previous = null;
    for (var current = node; current; current = current.parentNode) {
      if (current.hidden) return false;
      if ((current.tagName || "").toUpperCase() === "DETAILS" && !current.open &&
          previous && (previous.tagName || "").toUpperCase() !== "SUMMARY") return false;
      previous = current;
    }
    return true;
  }
  function isFocusable(node) {
    return Boolean(node) && !node.disabled && isVisible(node) && typeof node.focus === "function";
  }
  function findByFocusKey(root, key) {
    if (!key) return null;
    var nodes = root.querySelectorAll("[data-focus-key]");
    for (var i = 0; i < nodes.length; i += 1) {
      if (nodes[i].getAttribute("data-focus-key") === key) return nodes[i];
    }
    return null;
  }
  function focusKeeper(root, options) {
    var config = options || {}, pending = null, listening = false;
    var isBusy = typeof config.isBusy === "function" ? config.isBusy : function () { return false; };
    var match = typeof config.match === "function" ? config.match : null;
    var keyOf = typeof config.keyOf === "function" ? config.keyOf : function (node) {
      return node && typeof node.getAttribute === "function" ? node.getAttribute("data-focus-key") : null;
    };
    var find = typeof config.find === "function" ? config.find : function (key) {
      return findByFocusKey(root, key);
    };
    function sameTarget(node, entry) {
      if (!node || !entry) return false;
      if (node === entry.node) return true;
      return Boolean(entry.key) && keyOf(node) === entry.key;
    }
    function onFocusIn(event) {
      var target = event && event.target;
      if (!pending || focusLost(target) || sameTarget(target, pending)) return;
      clear();
    }
    function watchFocus() {
      if (listening || !document.addEventListener) return;
      document.addEventListener("focusin", onFocusIn, true);
      listening = true;
    }
    function stopWatch() {
      if (!listening || !document.removeEventListener) return;
      document.removeEventListener("focusin", onFocusIn, true);
      listening = false;
    }
    function resolve(candidate) {
      if (!candidate) return null;
      return typeof candidate === "string" ? find(candidate) : candidate;
    }
    function capture() {
      var active = document.activeElement;
      if (active && active !== root && root.contains(active) && (!match || match(active))) {
        pending = { node: active, key: keyOf(active) };
        watchFocus();
        return true;
      }
      if (!focusLost(active)) clear();
      return Boolean(pending);
    }
    function restore() {
      if (!pending) return false;
      var active = document.activeElement, busy = Boolean(isBusy());
      if (!focusLost(active)) {
        if (busy && sameTarget(active, pending)) return false;
        if (!sameTarget(active, pending) || isFocusable(active)) {
          clear();
          return false;
        }
      }
      var entry = pending;
      var visible = isVisible(root);
      var target = entry.node && root.contains(entry.node) ? entry.node : (entry.key ? find(entry.key) : null);
      if (visible && isFocusable(target)) {
        clear();
        target.focus({ preventScroll: true });
        return true;
      }
      if (busy) return false;
      clear();
      if (!visible) return false;
      var next = typeof config.fallback === "function" ? resolve(config.fallback(entry.key, entry.node)) : null;
      if (isFocusable(next)) { next.focus({ preventScroll: true }); return true; }
      return false;
    }
    function preserve(fn) {
      capture();
      try { if (fn) fn(); } finally { restore(); }
    }
    function clear() {
      pending = null;
      stopWatch();
    }
    return { capture: capture, restore: restore, preserve: preserve, clear: clear };
  }

  return { element: element, svg: svg, button: button, option: option, titleCase: titleCase,
    number: number, blank: blank, compareText: compareText, propertyRow: propertyRow, memoPaint: memoPaint,
    focusKeeper: focusKeeper, pulse: pulse, tooltip: tooltip, symbolText: symbolText, chipInk: chipInk,
    paintChip: paintChip };
});
