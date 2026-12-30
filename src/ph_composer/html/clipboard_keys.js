/* Command-A, C, X and V in a text field of any PH-Composer window, for a SketchUp that does not pass them to the
   page (context/SKETCHUP_HOST_BEHAVIOR.md). It acts only when no native event follows the key within WAIT, so a
   SketchUp that handles the keys behaves as it always did. There is no version test.

   Copy and cut run as the browser's own commands. For a paste the page asks Ruby (shell/clipboard_keys.rb), and
   `receive` takes the text only for the press that is waiting: a real key press, in the field that still holds
   the focus, unchanged since. The request and the text stay in this closure, so no other page code can ask for
   the clipboard. A page's own paste listeners run first, as they do for a native paste; the text then goes in as
   typed text, which keeps the field's length limit, its input events and its undo.

   Ruby offers the callback on macOS only. Without it nothing here acts. */
PhComposerUI.define("clipboard_keys", [], function () {
  "use strict";
  // The native event came 2 to 7 ms after the page finished with the key, on a busy page too.
  var WAIT = 50;
  // A paste still unanswered after this is dropped, and a native one within it is the same press as ours.
  var ONE_PRESS = 2000;
  var COMMANDS = { c: "copy", x: "cut", v: "paste" };
  var press = null, sequence = 0, running = false, inserted = null;

  function textField(node) {
    return Boolean(node) && (/^textarea$/i.test(node.tagName || "") || /^input$/i.test(node.tagName || "") &&
      !/^(checkbox|radio|button|submit|reset|range|color|file|image|hidden)$/i.test(node.type || ""));
  }
  /* What the key may do in the field. A password, or a field marked as holding a secret, never reaches the
     clipboard by key. A table cell at rest is read-only and takes a paste through its grid (inventory_grid.js). */
  function allowed(command, field) {
    if (field.disabled) return false;
    if (command === "paste") return !field.readOnly || Boolean(field.phcTakesPaste && field.phcTakesPaste());
    if (/^password$/i.test(field.type) || field.hasAttribute("data-phc-secret")) return false;
    return command === "copy" || !field.readOnly;
  }
  function contents(field) {
    return [field.readOnly, field.selectionStart, field.selectionEnd, field.value].join("\n");
  }
  function forget() {
    if (press) clearTimeout(press.timer);
    press = null;
  }
  function run() {
    var now = press;
    if (document.activeElement !== now.field || !allowed(now.command, now.field)) { forget(); return; }
    if (now.command === "paste") {
      now.request = sequence += 1;
      now.timer = setTimeout(forget, ONE_PRESS);
      window.sketchup.ph_composer_clipboard(now.request);
      return;
    }
    forget();
    running = true;
    try { document.execCommand(now.command); } finally { running = false; }
  }
  function commandKey(event) {
    return event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey && String(event.key).toLowerCase();
  }
  /* Before the next key is handled, a waiting copy or cut runs, so Command-C then Command-V keeps its order. A
     waiting paste is dropped, so nothing arrives after Escape or Tab; another Command-V only adds to it. */
  function settle(event) {
    if (!event.isTrusted || !press || /^(Meta|Shift|Control|Alt|CapsLock)$/.test(event.key)) return;
    if (press.command !== "paste") { clearTimeout(press.timer); run(); }
    else if (commandKey(event) !== "v") forget();
  }
  function key(event) {
    var field = event.target, name = commandKey(event), command = COMMANDS[name];
    if (!name || !event.isTrusted || event.defaultPrevented || event.repeat || !textField(field)) return;
    if (!window.sketchup || !window.sketchup.ph_composer_clipboard) return;
    // Selecting everything twice is the same as once, so this one needs no wait.
    if (name === "a" && !field.disabled) field.select();
    if (!command || !allowed(command, field)) return;
    inserted = null;
    if (press && press.field === field && press.contents === contents(field)) { press.times += 1; return; }
    forget();
    press = { command: command, field: field, contents: contents(field), request: null, times: 1,
      timer: setTimeout(run, WAIT) };
  }
  /* The browser's own copy, cut or paste. It answers the waiting press. A paste that arrives after ours, from a
     page too busy to hear it in time, is the same press again and goes no further. */
  function native(event) {
    if (running || !event.isTrusted) return;
    if (press && press.command === event.type) forget();
    else if (event.type === "paste" && inserted && inserted.field === event.target &&
        performance.now() - inserted.at < ONE_PRESS) {
      inserted = null;
      event.preventDefault();
      event.stopImmediatePropagation();
    }
  }
  function receive(request, text) {
    var now = press;
    if (!now || now.request === null || now.request !== request) return;
    forget();
    if (text === null) return;
    var field = now.field;
    if (document.activeElement !== field || !allowed("paste", field) || contents(field) !== now.contents) return;
    inserted = { field: field, at: performance.now() };
    var data = new DataTransfer();
    data.setData("text/plain", text);
    if (!field.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }))) {
      return;
    }
    if (!field.readOnly) document.execCommand("insertText", false, text.replace(/\r\n?/g, "\n").repeat(now.times));
  }
  /* Each page calls this once, before it builds anything. */
  function listen() {
    if (!window.addEventListener || !document.addEventListener) return;
    window.addEventListener("keydown", settle, true);
    document.addEventListener("keydown", key);
    // A paste chosen from the field's own menu is a new one, not a late answer to the key.
    window.addEventListener("pointerdown", function () { inserted = null; }, true);
    Object.keys(COMMANDS).forEach(function (name) { window.addEventListener(COMMANDS[name], native, true); });
  }

  return Object.freeze({ listen: listen, receive: receive, textField: textField });
});
