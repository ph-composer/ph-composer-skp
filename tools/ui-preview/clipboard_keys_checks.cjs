/* The clipboard keys in every PH-Composer window (html/clipboard_keys.js), in Chromium. A key sent with no editing
   command reaches the page and does nothing more, as in SketchUp 2027; one sent with its command also makes the
   browser's own event, as in SketchUp 2026. Headless Chrome has a clipboard of its own, so the computer's is never
   touched. The Ruby reader is a stand-in here (tests/ruby/clipboard_keys_test.rb), and real keys are a host check. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const PORT = process.env.UI_PREVIEW_PORT || "8765";
const HTML = `http://127.0.0.1:${PORT}/src/ph_composer/html/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-clipboard-"));
fs.mkdirSync(output, { recursive: true });

const NATIVE = { a: "selectAll", c: "copy", x: "cut", v: "paste" };
const SETTLED = 200;
const STATE = { type: "access.state", payload: { state: "readable", tokens: [], offered: ["read"],
  server: { state: "stopped" }, model: null } };

/* A page's keys: `lost` as SketchUp 2027 sends them, `native` as SketchUp 2026 does. */
async function keys(page) {
  const client = await page.context().newCDPSession(page);
  const send = (name, commands) => client.send("Input.dispatchKeyEvent", { type: "keyDown", modifiers: 4, key: name,
    code: "Key" + name.toUpperCase(), windowsVirtualKeyCode: name.toUpperCase().charCodeAt(0), commands });
  return {
    press: async name => { await send(name, []); await page.waitForTimeout(SETTLED); },
    quick: name => send(name, []),
    native: async name => { await send(name, [NATIVE[name]]); await page.waitForTimeout(SETTLED); },
    // The browser's own paste with no other key pressed, as one that arrives late does.
    late: async () => {
      await client.send("Input.dispatchKeyEvent", { type: "keyDown", key: "Meta", commands: ["paste"] });
      await page.waitForTimeout(SETTLED);
    }
  };
}

/* What the page asked Ruby for, and Ruby's answer. With `held`, each answer waits for `reply`. */
async function clipboard(page, text, held) {
  await page.evaluate(([answer, wait]) => {
    window.asked = [];
    window.reply = request => PhComposerUI.get("clipboard_keys").receive(request, answer);
    window.sketchup = Object.assign(window.sketchup || {}, { ph_composer_clipboard: request => {
      window.asked.push(request);
      if (!wait) setTimeout(() => window.reply(request), 10);
    } });
  }, [text, Boolean(held)]);
}
const asked = page => page.evaluate(() => window.asked.length);
const reply = page => page.evaluate(() => window.asked.forEach(window.reply));

/* A field of the check's own, focused, with its input events counted. */
async function field(page, markup, selection) {
  const made = await page.evaluateHandle(([html, range]) => {
    document.querySelector("#probe")?.remove();
    const holder = document.createElement("div");
    holder.id = "probe"; holder.innerHTML = html;
    document.body.appendChild(holder);
    const node = holder.firstElementChild;
    window.inputs = [];
    node.addEventListener("input", event => window.inputs.push(event.inputType));
    node.focus();
    if (range) node.setSelectionRange(range[0], range[1]);
    return node;
  }, [markup, selection]);
  return { node: made, value: () => made.evaluate(node => node.value) };
}

check({ name: "clipboard_keys", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 560, height: 700 },
    permissions: ["clipboard-read", "clipboard-write"] });
  await page.route("**/favicon.ico", route => route.fulfill({ status: 204 }));
  await page.goto(`${HTML}agent_access/index.html`);
  const key = await keys(page);
  const held = () => page.evaluate(() => navigator.clipboard.readText());
  const hold = text => page.evaluate(value => navigator.clipboard.writeText(value), text);
  await clipboard(page, "PASTED");

  step("the four keys work when the browser's own event never comes");
  let probe = await field(page, "<input value='alpha beta'>", [0, 0]);
  await key.press("a");
  assert.deepEqual(await probe.node.evaluate(node => [node.selectionStart, node.selectionEnd]), [0, 10]);
  await key.press("c");
  assert.equal(await held(), "alpha beta");
  assert.equal(await asked(page), 0, "copying reads nothing");
  await probe.node.evaluate(node => node.setSelectionRange(5, 10));
  await key.press("x");
  assert.equal(await held(), " beta");
  assert.equal(await probe.value(), "alpha");
  await key.press("v");
  assert.equal(await probe.value(), "alphaPASTED");
  assert.equal(await asked(page), 1);
  assert.deepEqual(await page.evaluate(() => window.inputs), ["deleteByCut", "insertText"]);
  await page.evaluate(() => document.execCommand("undo"));
  assert.equal(await probe.value(), "alpha", "the paste is one step of the field's own undo");

  step("a copy still waiting runs before the next key");
  probe = await field(page, "<input value='first'>", [0, 5]);
  await key.quick("c");
  await key.press("v");
  assert.equal(await held(), "first");
  assert.equal(await probe.value(), "PASTED");

  step("the browser's own event wins, and nothing happens twice");
  await clipboard(page, "PASTED");
  await hold("native");
  probe = await field(page, "<input value='one'>", [3, 3]);
  await key.native("v");
  assert.equal(await probe.value(), "onenative");
  await key.native("a");
  await key.native("x");
  assert.equal(await probe.value(), "");
  assert.equal(await held(), "onenative");
  assert.equal(await asked(page), 0, "Ruby is not asked");
  await key.press("v");
  await key.late();
  assert.equal(await probe.value(), "PASTED", "a native paste after ours is the same press");
  await page.locator("#probe input").click();
  await key.late();
  assert.equal(await probe.value(), "PASTEDonenative", "one chosen after a click is a new paste");

  await clipboard(page, "PASTED", true);
  probe = await field(page, "<input value='one'>", [3, 3]);
  // The field's own listener keeps the text out, so only the cancelled request can explain an unchanged field.
  await probe.node.evaluate(node => node.addEventListener("paste", event => event.preventDefault(), { once: true }));
  await key.press("v");
  assert.equal(await asked(page), 1);
  await key.late();
  await reply(page);
  assert.equal(await probe.value(), "one", "a native paste while Ruby reads is the only one");

  step("a press after one that found no text asks again");
  await clipboard(page, null);
  await key.press("v");
  assert.equal(await probe.value(), "one");
  await clipboard(page, "PASTED");
  await key.press("v");
  assert.equal(await probe.value(), "onePASTED");

  step("two quick presses paste twice");
  probe = await field(page, "<input>");
  await clipboard(page, "PASTED", true);
  await key.quick("v");
  await key.quick("v");
  await page.waitForTimeout(SETTLED);
  await key.press("v");
  await reply(page);
  assert.equal(await probe.value(), "PASTEDPASTEDPASTED");

  step("the text keeps to the field's own rules");
  await clipboard(page, "one\r\ntwo\rthree");
  probe = await field(page, "<input maxlength='5' value='ab'>", [2, 2]);
  await key.press("v");
  assert.equal(await probe.value(), "abone", "maxlength");
  probe = await field(page, "<input>");
  await key.press("v");
  assert.equal(await probe.value(), "one two three", "one line");
  probe = await field(page, "<textarea></textarea>");
  await key.press("v");
  assert.equal(await probe.value(), "one\ntwo\nthree");
  await clipboard(page, "<b>1</b>");
  probe = await field(page, "<textarea></textarea>");
  await key.press("v");
  assert.equal(await probe.value(), "<b>1</b>", "plain text");

  step("a read-only or disabled field, or anything but a text field, takes and gives nothing");
  await hold("before");
  for (const markup of ["<input readonly value='kept'>", "<input type='checkbox' value='kept'>",
    "<button value='kept'>Save</button>", "<input disabled value='kept'>"]) {
    await clipboard(page, "PASTED");
    probe = await field(page, markup);
    await key.press("a");
    await key.press("x");
    await key.press("v");
    assert.equal(await probe.value(), "kept", markup);
    assert.equal(await asked(page), 0, markup);
    assert.equal(await held(), "before", markup);
  }

  // A focused field that is disabled keeps the focus in Chromium, and one can close while Ruby reads.
  for (const change of ["disabled", "readOnly"]) {
    await clipboard(page, "PASTED", true);
    probe = await field(page, "<input value='kept'>");
    await key.press("v");
    await probe.node.evaluate((node, name) => { node[name] = true; }, change);
    await reply(page);
    assert.equal(await probe.value(), "kept", change);
  }

  step("a password or token never reaches the clipboard by key");
  await clipboard(page, "PASTED");
  probe = await field(page, "<input type='password' value='SYNTHETIC'>");
  for (const name of ["a", "c", "x"]) await key.press(name);
  assert.equal(await held(), "before");
  assert.equal(await probe.value(), "SYNTHETIC");
  await key.press("v");
  assert.equal(await probe.value(), "PASTED", "a password can be pasted in");
  await page.evaluate(state => {
    const shown = PhComposerUI.get("agent_access/page");
    shown.receive(state);
    shown.receive({ type: "access.issued", payload: { token: "SYNTHETIC-NOT-A-CREDENTIAL",
      clients: [{ id: "codex", client: "Codex", check: "codex mcp get", forms: [
        { title: "Without the token", text: "helper" }, { title: "With it", text: "Bearer SYNTHETIC-NOT-A-CREDENTIAL" }] }],
      row: { id: "synthetic", label: "Synthetic", capabilities: ["read"] } } });
  }, STATE);
  const token = page.getByRole("textbox", { name: "token", exact: true });
  await token.focus();
  for (const name of ["a", "c", "x"]) await key.press(name);
  assert.equal(await held(), "before");
  assert.equal(await token.inputValue(), "SYNTHETIC-NOT-A-CREDENTIAL");
  await page.locator("dialog[open] details summary").click();
  const setup = page.getByRole("textbox", { name: "Codex setup", exact: true });
  await setup.last().focus();
  for (const name of ["a", "c"]) await key.press(name);
  assert.equal(await held(), "before", "setup text that holds the token");
  await setup.first().focus();
  for (const name of ["a", "c"]) await key.press(name);
  assert.equal(await held(), "helper", "setup text that does not");
  await hold("before");
  await page.keyboard.press("Escape");

  step("only the user's own key gets the text, and only where it was pressed");
  await clipboard(page, "PASTED");
  probe = await field(page, "<input value='kept'>");
  await page.evaluate(() => {
    window.heard = 0;
    window.addEventListener("paste", () => { window.heard += 1; });
    const node = document.activeElement;
    node.dispatchEvent(new KeyboardEvent("keydown", { key: "v", metaKey: true, bubbles: true, cancelable: true }));
  });
  await page.waitForTimeout(SETTLED);
  assert.equal(await asked(page), 0, "a key made by a script asks for nothing");
  await page.evaluate(() => {
    for (const request of [1, 2, 3, 4, 5, 6, 7, 8, 9]) window.sketchup.ph_composer_clipboard(request);
    try { PhComposerUI.get = () => ({ receive: () => { window.heard += 100; } }); } catch { /* fixed */ }
    try { window.PhComposerUI = null; } catch { /* fixed */ }
  });
  await page.waitForTimeout(SETTLED);
  assert.equal(await page.evaluate(() => window.heard), 0, "a script that asks Ruby itself hears nothing");
  assert.equal(await probe.value(), "kept");
  for (const change of ["blur", "type", "Escape", "expiry"]) {
    await clipboard(page, "PASTED", true);
    probe = await field(page, "<input value='kept'>");
    await key.press("v");
    if (change === "blur") await page.evaluate(() => document.activeElement.blur());
    else if (change === "expiry") await page.waitForTimeout(2100);
    else await page.keyboard.press(change === "type" ? "!" : change);
    await reply(page);
    assert.equal(await probe.value(), change === "type" ? "!kept" : "kept", change);
  }

  step("nothing acts where Ruby offers no clipboard, as on Windows");
  await page.evaluate(() => { delete window.sketchup.ph_composer_clipboard; });
  probe = await field(page, "<input value='kept'>", [0, 0]);
  for (const name of ["a", "c", "x", "v"]) await key.press(name);
  assert.equal(await held(), "before");
  assert.equal(await probe.value(), "kept");
  assert.equal(await probe.node.evaluate(node => node.selectionEnd), 0);

  step("the support report copies from its read-only field");
  await page.goto(`${HTML}support/index.html`);
  await clipboard(page, "PASTED");
  await page.evaluate(() => PhComposerUI.get("support/page").receive({ type: "support.capture", payload: {
    capture_id: "1", captured_at: "2026-12-29T12:00:00Z", text: "synthetic report", purpose: "copy" } }));
  await page.getByRole("textbox", { name: "Support report" }).focus();
  await key.press("a");
  await key.press("c");
  assert.equal(await held(), "synthetic report");

  step("a table copies and pastes a range of cells, and a locked cell takes nothing");
  const panel = await newPage({ viewport: { width: 1280, height: 800 },
    permissions: ["clipboard-read", "clipboard-write"] });
  await panel.goto(`http://127.0.0.1:${PORT}/tools/ui-preview/?fixture=inventories`);
  await panel.locator("[data-tab='library']").click();
  const cell = panel.locator("[data-section='library'] [data-row-key='mat_a'] .col-name input");
  const inPanel = await keys(panel);
  await clipboard(panel, "First\nSecond");
  await cell.focus();
  await inPanel.press("c");
  assert.equal(await panel.evaluate(() => navigator.clipboard.readText()), "Mineral wool");
  await inPanel.press("v");
  assert.deepEqual(await panel.evaluate(() => previewHost.materials.records.slice(0, 2).map(row => row.values.name)),
    ["First", "Second"]);
  assert.equal(await panel.evaluate(() => previewHost.sent.filter(message => message.type === "action.invoke").length), 2,
    "one update for each Material, none sent twice");
  await panel.screenshot({ path: path.join(output, "table-paste.png") });
  await clipboard(panel, "Third", true);
  await cell.focus();
  await panel.keyboard.press("Enter");
  await inPanel.press("v");
  await panel.keyboard.press("Escape");
  await reply(panel);
  assert.equal(await cell.inputValue(), "First", "Escape ends the edit and its paste");
  await clipboard(panel, "Third");
  await cell.evaluate(node => { node._gridCell.status = "pending"; });
  await cell.focus();
  await inPanel.press("v");
  assert.equal(await asked(panel), 0);
});
