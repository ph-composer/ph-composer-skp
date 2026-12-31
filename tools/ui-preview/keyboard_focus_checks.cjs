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
    const openColumnSort = async (field, item) => {
      const trigger = zones.locator(`.phc-overview .phc-zone-view:not([hidden]) th.col-${field}`)
        .getByRole("button", { name: /column menu/i });
      await trigger.focus();
      await trigger.press("Enter");
      await zones.locator(".phc-column-menu:visible").getByRole("button", { name: item, exact: true }).click();
    };
    await openColumnSort("name", "Sort Z to A");
    assert.equal(await zoneSortStatus.textContent(), "Ordered by Name, descending.");
    // Switching to Spaces clears the shared status so applying Name Z to A there writes a fresh announcement.
    await zones.locator(".phc-view-tabs").getByRole("tab", { name: "Spaces", exact: true }).click();
    assert.equal(await zoneSortStatus.textContent(), "", "switching Zone views clears the prior sort announcement");
    await openColumnSort("name", "Sort Z to A");
    assert.equal(await zoneSortStatus.textContent(), "Ordered by Name, descending.");
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(zones, width, height);
      const facts = await paneFacts(zones, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K6 Zones ${width}x${height}: no horizontal scroll`);
    }
    await zones.close();
  }

  step("K7: Library sidebar count announces through an always-exposed role=status live region");
  {
    const page = await newPage({ viewport: { width: 1280, height: 800 } });
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=libraries`);
    await page.evaluate(() => { window.previewHost.holdLibraryLoads = true; });
    await page.locator("[data-tab='library']").click();
    const sidebar = page.locator("[data-section='library']")
      .getByRole("tabpanel", { name: "Materials", exact: true })
      .locator(".library-sidebar-root");
    const countStatus = sidebar.locator(".library-sidebar-content > .phc-sr-only[role='status']");
    await sidebar.getByLabel("Library source", { exact: true }).selectOption("synthetic");
    await sidebar.locator(".library-sidebar-list").getByText("Loading library…", { exact: true }).waitFor();
    assert.equal(await countStatus.evaluate(node => !node.hidden), true,
      "live region stays exposed while the first catalog page loads");
    assert.equal(await countStatus.textContent(), "");
    await page.evaluate(() => window.previewHost.finishLibraryLoad("synthetic"));
    await sidebar.locator("small.muted").getByText("2 shown · 2 in library", { exact: true }).waitFor();
    assert.equal(await countStatus.textContent(), "2 shown · 2 in library");
    await sidebar.getByLabel("Search material library", { exact: true }).fill("fiber");
    assert.equal(await countStatus.textContent(), "1 shown · 2 in library");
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
