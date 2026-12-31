/* Keyboard focus and screen-reader status checks across panel surfaces (K1–K7, #1008). */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, paneFacts, setPanelSize } = require("./support/pane_fit.cjs");

const port = process.env.UI_PREVIEW_PORT || "8765";
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "phc-keyboard-focus-"));
fs.mkdirSync(output, { recursive: true });

check({ name: "keyboard_focus", output }, async ({ newPage, step }) => {
  step("K6: table sort toggle and column-menu sort announce the new order");
  {
    const page = await newPage({ viewport: { width: 1280, height: 800 } });
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=inventories`);
    await page.locator("[data-tab='assemblies']").click();
    const assemblies = page.locator("[data-section='assemblies']");
    const sortStatus = assemblies.locator(".phc-inventory-controls .phc-sr-only[role='status']");
    assert.equal(await sortStatus.textContent(), "", "sort live region starts empty");
    const toggle = assemblies.locator(".phc-view-direction");
    await toggle.focus();
    await toggle.press("Enter");
    assert.equal(await sortStatus.textContent(), "Ordered by Name, descending.");
    await toggle.press("Enter");
    assert.equal(await sortStatus.textContent(), "Ordered by Name, ascending.");
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K6 Assemblies ${width}x${height}: no horizontal scroll`);
    }
    await setPanelSize(page, 1280, 800);
    await page.screenshot({ path: path.join(output, "k6-assemblies-sort.png") });
    await page.close();

    const zones = await newPage({ viewport: { width: 1280, height: 800 } });
    await zones.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=authoring`);
    const zoneSortStatus = zones.locator(".phc-overview .phc-inventory-controls .phc-sr-only[role='status']");
    assert.equal(await zoneSortStatus.textContent(), "");
    const trigger = zones.locator(".phc-overview th.col-face_type").getByRole("button", { name: /column menu/i });
    await trigger.focus();
    await trigger.press("Enter");
    await zones.locator(".phc-column-menu:visible").getByRole("button", { name: "Sort Z to A", exact: true }).click();
    assert.equal(await zoneSortStatus.textContent(), "Ordered by Type, descending.");
    await zones.close();
  }

  step("K7: Library sidebar count announces through role=status");
  {
    const page = await newPage({ viewport: { width: 1280, height: 800 } });
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=libraries`);
    await page.locator("[data-tab='library']").click();
    const sidebar = page.locator("[data-section='library']")
      .getByRole("tabpanel", { name: "Materials", exact: true })
      .locator(".library-sidebar-root");
    await sidebar.getByLabel("Library source", { exact: true }).selectOption("synthetic");
    const count = sidebar.locator(".library-sidebar-content > small[role='status']").filter({ hasText: /in library/ });
    await count.waitFor();
    assert.equal(await count.textContent(), "2 shown · 2 in library");
    await sidebar.getByLabel("Search material library", { exact: true }).fill("fiber");
    assert.equal(await count.textContent(), "1 shown · 2 in library");
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K7 Library ${width}x${height}: no horizontal scroll`);
    }
    await setPanelSize(page, 1280, 800);
    await page.screenshot({ path: path.join(output, "k7-library-sidebar.png") });
    await page.close();
  }

  return `Keyboard focus and announcement checks passed (K6, K7); evidence: ${output}`;
});
