/* The shipping form and its host messages, driven with synthetic replies and no network delivery. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, paneFacts, setPanelSize } = require("./support/pane_fit.cjs");

const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "ph-composer-feedback-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
const BASE = `http://127.0.0.1:${port}/tools/ui-preview/`;
const DRAFT = "  The readiness checks took a moment to refresh.\n";
const EMAIL = "reply@example.com";
const INCIDENT = "PHC-3FA9C1";
const OFFLINE = "Could not reach the feedback service. Check your connection and try again, or copy your message.";

async function sent(page, type) {
  return page.evaluate(name => window.previewHost.sent.filter(message => message.type === name)
    .map(message => message.payload), type);
}

async function reply(page, requestId, status, code, message) {
  await page.evaluate(payload => window.previewHost.publish("feedback.result", payload),
    { request_id: requestId, status, code, message });
}

async function assertExposed(locator) {
  const reachable = await locator.evaluate(node => {
    const bounds = node.getBoundingClientRect();
    return bounds.top >= 0 && bounds.bottom <= innerHeight && bounds.left >= 0 && bounds.right <= innerWidth &&
      node.contains(document.elementFromPoint(bounds.left + bounds.width / 2, bounds.top + bounds.height / 2));
  });
  assert.equal(reachable, true, "control is inside the viewport and unobscured");
}

check({ name: "feedback", output }, async ({ newPage, step }) => {
  const page = await newPage({ permissions: ["clipboard-read", "clipboard-write"] });
  page.setDefaultTimeout(5000);
  const warnings = [];
  const external = [];
  page.on("console", message => { if (message.type() === "warning") warnings.push(message.text()); });
  page.on("request", request => {
    if (new URL(request.url()).origin !== new URL(BASE).origin) external.push(request.url());
  });
  await page.goto(BASE);
  await page.evaluate(message => {
    const host = window.previewHost;
    host.feedbackSubmit = payload => host.publish("feedback.result", {
      request_id: payload.request_id, status: "failed", code: "unavailable", message
    });
  }, OFFLINE);
  const trigger = page.locator(".phc-app-tools").getByRole("button", { name: "Send feedback", exact: true });
  const dialog = page.getByRole("dialog", { name: "Send feedback" });
  const message = dialog.getByRole("textbox", { name: "Message", exact: true });
  const email = dialog.getByRole("textbox", { name: "Your email (optional)" });
  const diagnostics = dialog.getByRole("checkbox", { name: "Include recent diagnostic log (no model data)" });
  const send = dialog.getByRole("button", { name: "Send feedback", exact: true });
  const retry = dialog.getByRole("button", { name: "Try again" });
  const cancel = dialog.getByRole("button", { name: "Cancel" });
  const copy = dialog.getByRole("button", { name: "Copy feedback" });
  const mail = dialog.getByRole("button", { name: "Open email app" });

  for (const [width, height] of PANEL_SIZES) {
    step(`the header and recovery fit at ${width}×${height}`);
    await setPanelSize(page, width, height);
    const pane = await paneFacts(page, { floating: [], header: null });
    assert.equal(pane.sideways, false);
    const header = await page.locator(".phc-app-header").evaluate(node => {
      const tools = node.querySelector(".phc-app-tools").getBoundingClientRect();
      const tabs = Array.from(node.querySelectorAll(".phc-tabs button")).map(tab => tab.getBoundingClientRect());
      const controls = Array.from(node.querySelector(".phc-app-tools").children).map(control => control.className);
      return { overlap: tabs.some(tab => tab.bottom > tools.top && tab.top < tools.bottom && tab.right > tools.left),
        width: node.scrollWidth, controls };
    });
    assert.equal(header.overlap, false);
    assert.ok(header.width <= width);
    assert.deepEqual(header.controls, ["phc-unit-toggle", "phc-icon-button phc-app-feedback",
      "phc-icon-button phc-app-setup"]);
    await assertExposed(trigger);
    await page.screenshot({ path: path.join(output, `header-${width}.png`) });
    await trigger.click();
    assert.equal(await message.evaluate(node => node === document.activeElement), true);
    assert.equal(await diagnostics.isChecked(), false);
    assert.equal(await send.isDisabled(), true);
    if (width === 1280) await page.screenshot({ path: path.join(output, "empty-1280.png") });
    await message.fill("  \t  ");
    assert.equal(await send.isDisabled(), true);
    await message.fill(DRAFT);
    await email.fill(EMAIL);
    await dialog.getByRole("button", { name: "Bug" }).click();
    await message.press("Control+Enter");
    await retry.waitFor();
    assert.equal(await dialog.getByRole("alert").textContent(), OFFLINE);
    assert.equal(await message.inputValue(), DRAFT);
    assert.equal(await email.inputValue(), EMAIL);
    const payload = (await sent(page, "feedback.submit")).at(-1);
    assert.deepEqual(payload, { category: "bug", message: DRAFT, active_tab: "overview",
      request_id: payload.request_id, reply_to: EMAIL, incident: null, include_diagnostics: false, capture_id: null });
    for (const action of [retry, cancel, copy, mail]) await assertExposed(action);
    assert.equal(await dialog.evaluate(node => node.scrollWidth > node.clientWidth), false);
    await page.screenshot({ path: path.join(output, `recovery-${width}.png`) });
    await copy.click();
    await dialog.getByRole("status").getByText("Feedback copied.").waitFor();
    assert.match(await page.evaluate(() => navigator.clipboard.readText()), /Bug feedback\n\n  The readiness checks/);
    assert.equal((await sent(page, "feedback.mailto")).length, PANEL_SIZES.findIndex(size => size[0] === width));
    await mail.click();
    assert.deepEqual((await sent(page, "feedback.mailto")).at(-1),
      { category: "bug", message: DRAFT, active_tab: "overview" });
    await page.keyboard.press("Escape");
    await dialog.waitFor({ state: "hidden" });
    assert.equal(await trigger.evaluate(node => node === document.activeElement), true);
  }

  step("the exact diagnostic text and related context are visible before the same capture is sent");
  await setPanelSize(page, 420, 732);
  await page.evaluate(() => {
    window.previewHost.feedbackSubmit = () => {};
    PhComposerUI.get("panel").showTab("export");
  });
  await trigger.click();
  await dialog.locator("summary").click();
  await dialog.getByText("0.1.0 · preview · abcdef123456").waitFor();
  await dialog.getByText("Export", { exact: true }).waitFor();
  await message.fill("🙂".repeat(10001));
  assert.equal(Array.from(await message.inputValue()).length, 10000);
  assert.equal(await dialog.locator(".feedback-count").textContent(), "10,000 / 10,000");
  await message.fill(DRAFT);
  await email.fill(EMAIL);
  const category = dialog.getByRole("button", { name: "Idea", exact: true });
  await category.click();
  await dialog.getByRole("button", { name: "Preview…" }).click();
  assert.equal(await diagnostics.isChecked(), false, "reviewing the log does not consent to send it");
  await diagnostics.check();

  step("Help & Diagnostics adds its incident to an idle draft and invalidates the old preview");
  await page.evaluate(incident => window.previewHost.publish("feedback.open", { incident }), INCIDENT);
  await dialog.getByText(INCIDENT, { exact: true }).waitFor();
  assert.equal(await email.inputValue(), EMAIL);
  assert.equal(await category.getAttribute("aria-pressed"), "true");
  assert.equal(await diagnostics.isChecked(), true);
  assert.equal(await dialog.locator(".feedback-preview").isVisible(), false);
  const beforeReopen = (await sent(page, "feedback.context")).length;
  await page.evaluate(() => window.previewHost.publish("feedback.open", { incident: null }));
  assert.equal(await message.inputValue(), DRAFT);
  assert.equal((await sent(page, "feedback.context")).length, beforeReopen, "a second entry keeps the active draft");
  const beforeAttach = (await sent(page, "feedback.submit")).length;
  await send.click();
  await dialog.locator(".feedback-preview").waitFor();
  assert.equal((await sent(page, "feedback.submit")).length, beforeAttach);
  assert.equal(await dialog.locator(".feedback-preview").textContent(),
    "PH-Composer support report\nINFO [panel] Panel ready\n");
  const preview = (await sent(page, "feedback.context")).at(-1);
  assert.deepEqual(preview, { request_id: preview.request_id, preview: true, active_tab: "export", incident: INCIDENT });
  await page.screenshot({ path: path.join(output, "diagnostics-420.png") });
  await send.click();
  const first = (await sent(page, "feedback.submit")).at(-1);
  assert.equal(first.capture_id, "preview:" + preview.request_id);
  assert.equal(first.include_diagnostics, true);
  assert.equal(first.incident, INCIDENT);
  assert.equal(await message.isDisabled(), true);
  assert.equal(await dialog.getByRole("button", { name: "Sending…" }).isDisabled(), true);
  await page.evaluate(() => window.previewHost.publish("feedback.open", { incident: "PHC-B51EE1" }));
  await dialog.getByText(/After this send finishes.*PHC-B51EE1/).waitFor();
  assert.equal((await sent(page, "feedback.submit")).length, beforeAttach + 1);
  await assertExposed(cancel);
  await page.screenshot({ path: path.join(output, "sending-420.png") });
  await reply(page, first.request_id, "refused", "diagnostics_preview_required",
    "Preview the diagnostic report again or uncheck it.");
  await retry.waitFor();
  assert.equal(await message.inputValue(), DRAFT);
  assert.equal(await dialog.locator(".feedback-preview").isVisible(), false);

  step("retry displays the replacement preview and waits for another Send gesture");
  const beforeRetry = (await sent(page, "feedback.submit")).length;
  await retry.click();
  await dialog.locator(".feedback-preview").waitFor();
  assert.equal(await dialog.locator(".feedback-preview").evaluate(node => node === document.activeElement), true);
  assert.equal((await sent(page, "feedback.submit")).length, beforeRetry);
  const newPreview = (await sent(page, "feedback.context")).at(-1);
  await send.click();
  const second = (await sent(page, "feedback.submit")).at(-1);
  assert.notEqual(second.request_id, first.request_id);
  assert.equal(second.capture_id, "preview:" + newPreview.request_id);
  assert.notEqual(second.capture_id, first.capture_id);
  step("no-Model publication does not discard the draft");
  await page.evaluate(() => window.previewHost.publish("panel.snapshot", {
    product: "PH-Composer", version: "preview", session: null, edit_path: [], sections: {}, preferences: {}
  }));
  assert.equal(await message.inputValue(), DRAFT);
  await cancel.click();
  assert.deepEqual((await sent(page, "feedback.cancel")).at(-1), { request_id: second.request_id });
  await trigger.click();
  assert.equal(await message.inputValue(), "");
  assert.equal(await diagnostics.isChecked(), false);
  await reply(page, second.request_id, "sent", "accepted", "This old result must be ignored.");
  assert.equal(await dialog.isVisible(), true);
  assert.equal(await page.getByText("This old result must be ignored.", { exact: true }).count(), 0);

  step("checking diagnostics before sending preflights the log even without opening Preview");
  await message.fill(DRAFT);
  await diagnostics.check();
  await send.click();
  const last = (await sent(page, "feedback.submit")).at(-1);
  const autoPreview = (await sent(page, "feedback.context")).at(-1);
  assert.equal(autoPreview.preview, true);
  assert.equal(last.capture_id, "preview:" + autoPreview.request_id);
  await reply(page, last.request_id, "refused", "invalid_email", "Enter a single email address or leave it blank.");
  assert.equal(await email.getAttribute("aria-invalid"), "true");
  assert.equal(await email.evaluate(node => node === document.activeElement), true);
  assert.equal(await message.inputValue(), DRAFT);
  await email.fill(EMAIL);
  await retry.click();
  const corrected = (await sent(page, "feedback.submit")).at(-1);
  assert.equal(corrected.reply_to, EMAIL);
  assert.equal(corrected.capture_id, last.capture_id, "retry uses the same capture after correcting the email");
  await reply(page, corrected.request_id, "sent", "accepted", "Feedback sent. Thank you.");
  await dialog.waitFor({ state: "hidden" });
  await page.locator("[data-notice-layer]").getByText("Feedback sent. Thank you.").waitFor();
  await page.screenshot({ path: path.join(output, "success-420.png") });

  step("closing during a preview drops late replies; opening a draft asks for fresh context once");
  await page.evaluate(() => {
    const host = window.previewHost;
    const respond = host.feedbackContext.bind(host);
    host.feedbackContext = payload => { if (!payload.preview) respond(payload); };
    window.respondToPreview = respond;
  });
  await trigger.click();
  await dialog.getByRole("button", { name: "Preview…" }).click();
  const oldContext = (await sent(page, "feedback.context")).at(-1);
  await dialog.getByRole("button", { name: "Close", exact: true }).click();
  await trigger.click();
  const newContext = (await sent(page, "feedback.context")).at(-1);
  assert.notEqual(newContext.request_id, oldContext.request_id);
  assert.equal(newContext.preview, false);
  await reply(page, oldContext.request_id, "failed", "unavailable", "This old context must be ignored.");
  assert.equal(await page.getByText("This old context must be ignored.", { exact: true }).count(), 0);
  assert.equal((await sent(page, "feedback.context")).at(-1).request_id, newContext.request_id);
  assert.equal(await dialog.locator(".feedback-preview").isVisible(), false);

  step("sending without diagnostics keeps its sending state when a preview reply arrives");
  await dialog.getByRole("button", { name: "Preview…" }).click();
  const latePreview = (await sent(page, "feedback.context")).at(-1);
  await message.fill(DRAFT);
  await send.click();
  const withoutLog = (await sent(page, "feedback.submit")).at(-1);
  assert.equal(withoutLog.include_diagnostics, false);
  assert.equal(withoutLog.capture_id, null);
  await page.evaluate(payload => window.respondToPreview(payload), latePreview);
  assert.equal(await dialog.locator(".feedback-preview").isVisible(), false);
  await dialog.getByRole("status").getByText("Sending your feedback…").waitFor();
  await cancel.click();
  assert.deepEqual(external, []);
  assert.deepEqual(warnings, []);
  return `Feedback checks passed at all three panel sizes with no browser warnings. Screenshots in ${output}`;
});
