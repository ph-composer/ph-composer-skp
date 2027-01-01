/* Synthetic browser evidence for Face opaque_shading_factor in Geometry table and selection bar (#1103). */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { setPanelSize, paneFacts, assertPaneFits } = require("./support/pane_fit.cjs");

const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "ph-composer-opaque-shading-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });

check({ name: "opaque_shading", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 900 } });
  step("open the opaqueshading fixture");
  await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=opaqueshading`);
  const bar = page.locator(".phc-selection-bar");
  await bar.locator(".phc-selection-bar-count").getByText("2 Faces selected", { exact: true }).waitFor();
  if (process.env.PH_COMPOSER_OPAQUE_SHADING_SHOT) {
    await page.screenshot({ path: process.env.PH_COMPOSER_OPAQUE_SHADING_SHOT, fullPage: false });
  }

  step("verify table states: 0, 0.4, explicit 1 distinct from Default (1.0), ineligible em-dash, and ignored badge");
  const w1 = page.getByRole("textbox", { name: "Wall 1 shading factor", exact: true });
  const w2 = page.getByRole("textbox", { name: "Wall 2 shading factor", exact: true });
  const w3 = page.getByRole("textbox", { name: "Wall 3 shading factor", exact: true });
  const w4 = page.getByRole("textbox", { name: "Wall 4 shading factor", exact: true });
  assert.equal(await w1.inputValue(), "0");
  assert.equal(await w2.inputValue(), "0.4");
  assert.equal(await w3.inputValue(), "1");
  assert.equal(await w4.inputValue(), "");
  assert.equal(await w4.getAttribute("placeholder"), "Default (1.0)");
  // Explicit 1 has an active Reset button and non-muted cell; unset Wall 4 is muted with Reset hidden.
  assert.equal(await page.getByRole("button", { name: "Reset Wall 3 shading factor to Default (1.0)", exact: true })
    .isVisible(), true);
  assert.equal(await page.getByRole("button", { name: "Reset Wall 4 shading factor to Default (1.0)", exact: true })
    .isVisible(), false);
  assert.equal(await w3.locator("..").evaluate(el => el.classList.contains("is-muted")), false);
  assert.equal(await w4.locator("..").evaluate(el => el.classList.contains("is-muted")), true);

  // Ineligible Floor shows em-dash and no textbox; Ground Wall 5 shows amber ignored badge + Clear button.
  const floorRow = page.getByRole("row", { name: /Floor 1/ });
  assert.equal(await floorRow.locator("td.col-opaque_shading_factor").innerText(), "\u2014");
  const ignoredRow = page.getByRole("row", { name: /Wall 5/ });
  assert.match(await ignoredRow.locator("td.col-opaque_shading_factor").innerText(), /0\.3 \(ignored\)/);
  assert.equal(await ignoredRow.locator("td.col-opaque_shading_factor").evaluate(el => el.classList.contains("is-flagged")),
    true);

  step("selection bar shows Mixed for Wall 1 (0) + Wall 4 (unset) and Mixed for explicit 1 + unset");
  const barInput = page.getByRole("textbox", { name: "Shading factor for selected Faces", exact: true });
  const barReset = page.getByRole("button", { name: "Reset shading factor for selected Faces", exact: true });
  assert.equal(await barInput.inputValue(), "");
  assert.equal(await barInput.getAttribute("placeholder"), "Mixed");
  assert.equal(await barReset.isVisible(), true);

  // Select explicit 1 (Wall 3) + unset (Wall 4) -> still Mixed, and untouched Enter writes nothing!
  const writes = () => page.evaluate(() => window.previewHost.sent.filter(m => m.type === "action.invoke").length);
  await page.evaluate(() => {
    window.previewHost.selectedFaces = [window.previewHost.faces[2].reference, window.previewHost.faces[3].reference];
    window.previewHost.snapshot();
  });
  await page.waitForFunction(() => document.querySelector(".phc-selection-shading-input").placeholder === "Mixed");
  assert.equal(await barInput.inputValue(), "");
  const beforeUntouchedEnter = await writes();
  await barInput.focus();
  await barInput.press("Enter");
  assert.equal(await writes(), beforeUntouchedEnter);
  assert.equal(await page.evaluate(() => window.previewHost.faces[2].values.opaque_shading_factor), 1);

  step("invalid bar draft clears when selection empties so navigation is never stuck");
  await barInput.fill("2.5");
  await barInput.press("Enter");
  assert.equal(await barInput.getAttribute("aria-invalid"), "true");
  await page.evaluate(() => {
    window.previewHost.selectedFaces = [];
    window.previewHost.snapshot();
  });
  await page.locator("[data-tab='assemblies']").click();
  await page.locator("[data-pane='assemblies']").waitFor({ state: "visible" });
  await page.locator("[data-tab='overview']").click();
  await page.evaluate(() => {
    window.previewHost.selectedFaces = [window.previewHost.faces[2].reference, window.previewHost.faces[3].reference];
    window.previewHost.snapshot();
  });
  await page.waitForFunction(() => document.querySelector(".phc-selection-shading-input").placeholder === "Mixed");

  step("concurrent model change invalidates open inline draft rather than overwriting newer value");
  await w2.click();
  await w2.fill("0.6");
  const beforeConcurrent = await writes();
  await page.evaluate(() => {
    window.previewHost.faces[1].values.opaque_shading_factor = 0.8;
    window.previewHost.revision += 1;
    window.previewHost.snapshot();
  });
  await w2.press("Enter");
  assert.equal(await w2.getAttribute("aria-invalid"), "true");
  assert.equal(await writes(), beforeConcurrent);
  assert.equal(await page.evaluate(() => window.previewHost.faces[1].values.opaque_shading_factor), 0.8);
  await w2.press("Escape");
  assert.equal(await w2.inputValue(), "0.8");

  step("text search finds Default (1.0)");
  const filterBox = page.getByRole("searchbox", { name: "Filter Zones", exact: true });
  await filterBox.fill("Default (1.0)");
  await page.getByRole("textbox", { name: "Living Zone name", exact: true }).waitFor();
  await filterBox.fill("");

  step("invalid input in cell holds value, marks aria-invalid, writes nothing, and Escape restores");
  const beforeInvalid = await writes();
  await w4.click();
  await w4.fill("1.5");
  await w4.press("Enter");
  assert.equal(await w4.getAttribute("aria-invalid"), "true");
  assert.equal(await w4.inputValue(), "1.5");
  assert.equal(await writes(), beforeInvalid);
  await w4.press("Escape");
  assert.equal(await w4.getAttribute("aria-invalid"), "false");
  assert.equal(await w4.inputValue(), "");

  step("valid cell edit sets 0.25 and inline Reset clears back to Default (1.0)");
  await w4.click();
  await w4.fill("0.25");
  await w4.press("Enter");
  await page.waitForFunction(() => window.previewHost.faces[3].values.opaque_shading_factor === 0.25);
  assert.equal(await w4.inputValue(), "0.25");
  await page.getByRole("button", { name: "Reset Wall 4 shading factor to Default (1.0)", exact: true }).click();
  await page.waitForFunction(() => !("opaque_shading_factor" in window.previewHost.faces[3].values));
  assert.equal(await w4.inputValue(), "");

  step("Clear button removes ignored override on Ground Wall 5");
  await page.getByRole("button", { name: "Clear ignored shading factor on Wall 5", exact: true }).click();
  await page.waitForFunction(() => !("opaque_shading_factor" in window.previewHost.faces[6].values));
  assert.equal(await ignoredRow.locator("td.col-opaque_shading_factor").innerText(), "\u2014");

  step("selection bar batch-sets two eligible Walls in one write and resets both in one write");
  const beforeBatch = await writes();
  await barInput.click();
  await barInput.fill("0.6");
  await barInput.press("Enter");
  await page.waitForFunction(() => window.previewHost.faces[2].values.opaque_shading_factor === 0.6 &&
    window.previewHost.faces[3].values.opaque_shading_factor === 0.6);
  assert.equal(await writes(), beforeBatch + 1);
  assert.equal(await barInput.inputValue(), "0.6");
  await barReset.click();
  await page.waitForFunction(() => !("opaque_shading_factor" in window.previewHost.faces[2].values) &&
    !("opaque_shading_factor" in window.previewHost.faces[3].values));
  assert.equal(await writes(), beforeBatch + 2);
  assert.equal(await barInput.inputValue(), "");
  assert.equal(await barInput.getAttribute("placeholder"), "Default (1.0)");

  step("selection including an ineligible Ground floor disables setting while keeping Reset when an override exists");
  await page.evaluate(() => {
    window.previewHost.selectedFaces = [window.previewHost.faces[0].reference, window.previewHost.faces[5].reference];
    window.previewHost.snapshot();
  });
  await page.waitForFunction(() => document.querySelector(".phc-selection-shading-input").disabled === true);
  assert.equal(await barReset.isVisible(), true);
  assert.equal(await barReset.isDisabled(), false);

  step("pane fit across standard and narrow widths");
  await page.evaluate(() => {
    window.previewHost.selectedFaces = [window.previewHost.faces[0].reference, window.previewHost.faces[3].reference];
    window.previewHost.snapshot();
  });
  for (const [width, height] of [[1280, 900], [900, 700], [420, 732], [360, 520]]) {
    await setPanelSize(page, width, height);
    const facts = await paneFacts(page);
    assertPaneFits(facts, "opaque shading Geometry view");
  }
});
