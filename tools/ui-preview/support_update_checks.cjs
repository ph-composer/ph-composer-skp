/* Check for updates in the shipped Help & Diagnostics page: the page sends nothing for it until the click,
   asks Ruby by message (never by request; the policy blocks one anyway), shows Ruby's four answers with
   their links inline, and fits the dialog's default and minimum sizes (shell/support_dialog.rb) without
   scrolling sideways. A stand-in `sketchup` bridge records what the page sends; answers arrive as the
   host's execute_script delivers them. This is not the host case: that sends the real request. The same page's
   report of files left from an older build is checked here too, and what it says of a SketchUp nobody has tested,
   since both are in the installation section. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { settle, setPanelSize } = require("./support/pane_fit.cjs");

const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/src/ph_composer/html/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-update-"));
fs.mkdirSync(output, { recursive: true });

const DIALOG_SIZES = [[560, 640], [360, 420]];
const INCIDENT = "PHC-3FA9C1";
const STATE = { about: { version: "0.2.0a1", build: "0123456789ab", commit: "0123456789ab", development: false,
  host: { sketchup: "26.1.188", platform: "macOS", supported: true }, log: { writing: true } },
  problems: [], incident: null, retention_days: 7, resettable: [] };
const ANSWERS = {
  checking: { outcome: "checking", message: "Checking for updates…", links: [] },
  newest: { outcome: "newest", message: "You have the newest build, 0.2.0a1.", links: [] },
  available: { outcome: "available", message: "0.2.0a2 is available. You have 0.2.0a1.",
    links: [{ name: "download", label: "Download" }, { name: "notes", label: "Release notes" }] },
  needs_sketchup: { outcome: "needs_sketchup",
    message: "0.3.0 is available, but it needs SketchUp 2027 or newer. Keep 0.2.0a1 in this SketchUp.",
    links: [{ name: "notes", label: "Release notes" }] },
  unavailable: { outcome: "unavailable", message: "Could not check. Open the releases page.",
    links: [{ name: "releases", label: "Open releases page" }] }
};

check({ name: "support_update", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 560, height: 640 } });
  await page.route("**/favicon.ico", route => route.fulfill({ status: 204 }));
  await page.addInitScript(() => {
    window.sent = [];
    window.sketchup = { ph_composer_support: message => window.sent.push(JSON.parse(message)) };
  });
  const requests = [];
  page.on("request", request => { if (!request.url().startsWith(BASE)) requests.push(request.url()); });
  const deliver = (type, payload) => page.evaluate(([kind, body]) => {
    PhComposerUI.get("support/page").receive({ type: kind, payload: body });
  }, [type, payload]);
  const sent = () => page.evaluate(() => window.sent.map(message => message.type));
  const lastSent = () => page.evaluate(() => window.sent[window.sent.length - 1]);
  const button = page.getByRole("button", { name: "Check for updates" });
  const feedback = page.getByRole("button", { name: "Send feedback…", exact: true });
  const answer = page.locator(".support-update-answer");

  step("the page opens and asks for nothing about updates");
  await page.goto(`${BASE}support/index.html`);
  assert.equal(await feedback.isDisabled(), true, "feedback waits for the initial incident selection");
  await deliver("support.state", STATE);
  await settle(page);
  assert.deepEqual(await sent(), ["support.ready"]);
  assert.equal(await answer.isVisible(), false, "no answer before a check");

  step("the click asks Ruby once and the button waits for the answer");
  await button.click();
  assert.deepEqual(await sent(), ["support.ready", "support.check_updates"]);
  await deliver("support.update", ANSWERS.checking);
  assert.equal(await button.isDisabled(), true);
  assert.equal(await answer.innerText(), ANSWERS.checking.message);

  for (const outcome of ["newest", "available", "needs_sketchup", "unavailable"]) {
    step(`the ${outcome} answer, with its links, at the dialog's sizes`);
    await deliver("support.update", ANSWERS[outcome]);
    assert.equal(await button.isDisabled(), false);
    assert.equal(await answer.innerText(), ANSWERS[outcome].message);
    assert.equal(await answer.getAttribute("role"), "status");
    const labels = await page.locator(".support-update .support-links button").allInnerTexts();
    assert.deepEqual(labels, ANSWERS[outcome].links.map(link => link.label));
    for (const [width, height] of DIALOG_SIZES) {
      await setPanelSize(page, width, height);
      const sideways = await page.evaluate(() => {
        const root = document.querySelector(".support");
        return root.scrollWidth > root.clientWidth || document.documentElement.scrollWidth > innerWidth;
      });
      assert.equal(sideways, false, `${outcome} at ${width} x ${height}: the window scrolls sideways`);
      await page.screenshot({ path: path.join(output, `update-${outcome}-${width}x${height}.png`), fullPage: true });
    }
  }

  step("a long version wraps at the minimum size");
  await deliver("support.update", { ...ANSWERS.available, message: `0.2.0a${"9".repeat(100)} is available. You have 0.2.0a1.` });
  await setPanelSize(page, 360, 420);
  assert.equal(await page.evaluate(() => {
    const root = document.querySelector(".support");
    return root.scrollWidth > root.clientWidth || document.documentElement.scrollWidth > innerWidth;
  }), false, "a long version scrolls the window sideways");
  await deliver("support.update", ANSWERS.unavailable);

  step("a link asks Ruby by name, never by address");
  await page.getByRole("button", { name: "Open releases page" }).click();
  assert.deepEqual(await lastSent(), { type: "support.open_update_link", payload: { name: "releases" } });
  assert.deepEqual(requests, [], "the page itself requested nothing outside the extension's files");

  step("files left from an older build show as a warning row with what to do, and only when there are some");
  const leftoverRow = page.locator(".support-row", { hasText: "Files from an older build" });
  assert.equal(await leftoverRow.count(), 0, "no leftover row when the load skipped nothing");
  const files = ["core/rv05_probe_extra.rb", `core/${"long_name_".repeat(8)}.rb`];
  await deliver("support.state", { ...STATE, about: { ...STATE.about, leftover: { count: 3, files,
    text: "These files are left from an older build and were not loaded. To remove them, uninstall PH-Composer " +
      "in Extension Manager, restart SketchUp and install it again." } } });
  assert.equal(await leftoverRow.locator(".support-row-value").innerText(), "3 not loaded");
  assert.equal(await leftoverRow.locator(".support-row-value").getAttribute("data-tone"), "warning");
  assert.match(await page.locator(".support-inline", { hasText: "older build" }).innerText(), /uninstall PH-Composer/);
  assert.equal(await page.getByText(`${files.join(", ")}, 1 more`).count(), 1);
  for (const [width, height] of DIALOG_SIZES) {
    await setPanelSize(page, width, height);
    assert.equal(await page.evaluate(() => {
      const root = document.querySelector(".support");
      return root.scrollWidth > root.clientWidth || document.documentElement.scrollWidth > innerWidth;
    }), false, `leftover files at ${width} x ${height}: the window scrolls sideways`);
    await page.screenshot({ path: path.join(output, `leftover-${width}x${height}.png`), fullPage: true });
  }
  await deliver("support.state", STATE);
  assert.equal(await leftoverRow.count(), 0, "the row goes when a later state has none");

  step("a SketchUp that is not in the list is called not tested, with the ones that are");
  const hostRow = page.locator(".support-row", { hasText: "SketchUp 9" }).locator(".support-row-value");
  const untested = { sketchup: "99.0.1", platform: "macOS", supported: false, supported_text: "SketchUp 2026 on macOS" };
  await deliver("support.state", { ...STATE, about: { ...STATE.about, host: untested } });
  assert.equal(await hostRow.innerText(), "Not tested. PH-Composer is tested on SketchUp 2026 on macOS.");
  assert.equal(await hostRow.getAttribute("data-tone"), "warning");
  for (const [width, height] of DIALOG_SIZES) {
    await setPanelSize(page, width, height);
    assert.equal(await page.evaluate(() => {
      const root = document.querySelector(".support");
      return root.scrollWidth > root.clientWidth || document.documentElement.scrollWidth > innerWidth;
    }), false, `a host not tested at ${width} x ${height}: the window scrolls sideways`);
    await page.screenshot({ path: path.join(output, `not-tested-${width}x${height}.png`), fullPage: true });
  }

  step("Send feedback asks the host with the incident shown in this window");
  for (const [index, [width, height]] of DIALOG_SIZES.entries()) {
    await setPanelSize(page, width, height);
    const incident = index === 0 ? INCIDENT : null;
    const problems = incident ? [{ time: "2026-09-08T12:00:00Z", label: "A fixture failed", incident }] : [];
    await deliver("support.state", { ...STATE, incident, problems });
    assert.deepEqual(await page.locator(".support-problem.is-selected .support-problem-incident").allInnerTexts(),
      incident ? [incident] : []);
    await feedback.click();
    assert.deepEqual(await lastSent(), { type: "support.send_feedback", payload: { incident } });
    assert.equal(await page.evaluate(() => {
      const root = document.querySelector(".support");
      return root.scrollWidth > root.clientWidth || document.documentElement.scrollWidth > innerWidth;
    }), false, `Get help at ${width} x ${height}: the window scrolls sideways`);
  }

  return `PASS: Check for updates sends nothing before the click, shows the four answers and their links, and ` +
    `fits 560 x 640 and 360 x 420; leftover files show only when present; an untested SketchUp is named; Send feedback passes the current ` +
    `incident at both sizes; evidence in ${output}`;
});
