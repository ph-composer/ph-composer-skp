/* Excluded SketchUp tags across Setup, the picker dialog and the Export tab on the shipped panel with the
   preview host: Setup's This Model / This computer bands, choosing a folder (locking nested tags and subfolders),
   missing entries, kept PH-Composer holders with Locate, Worth checking Open Setup on Export, and the Export
   suggestion card (Exclude, Choose tags pre-ticked, Don't suggest again). Checks layout fit at every panel size
   and saves screenshots for review. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, setPanelSize, paneFacts } = require("./support/pane_fit.cjs");

const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "phc-excluded-tags-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });

check({ name: "excluded_tags", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);

  const checkSizes = async (label) => {
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `${label} ${width} x ${height}: no horizontal panel scroll`);
      await page.screenshot({ path: path.join(output, `${label}-${width}x${height}.png`) });
    }
    await setPanelSize(page, 1280, 800);
  };

  step("open Setup on excludedtags fixture and verify This Model / This computer bands");
  await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=excludedtags`);
  await page.getByRole("button", { name: "Setup", exact: true }).click();
  const setup = page.locator("[data-section='setup']");
  await setup.getByRole("heading", { name: "This Model", level: 2 }).waitFor();
  await setup.getByRole("heading", { name: "This computer", level: 2 }).waitFor();
  assert.match(await setup.innerText(), /Saved in preview\.skp/);
  assert.match(await setup.innerText(), /The same for every Model/);
  assert.match(await setup.innerText(), /No tags excluded\. If your CAD drawings have their own SketchUp tags/);
  const info = setup.locator(".phc-excluded-tags-info");
  assert.match(await info.getAttribute("data-tooltip"), /Loose Edges on the tag are still read\./);
  await checkSizes("setup-none");

  step("open picker dialog, filter, tick 00_CAD folder locking nested tags, and commit");
  await setup.getByRole("button", { name: "Choose tags…", exact: true }).click();
  const dialog = page.locator("dialog.phc-excluded-tags-picker");
  await dialog.getByRole("heading", { name: "Exclude SketchUp tags", level: 2 }).waitFor();
  await dialog.getByText("00_CAD", { exact: true }).waitFor();
  assert.equal(await dialog.getByRole("button", { name: "Exclude tags" }).isDisabled(), true);
  assert.equal(await dialog.locator(".phc-form-hint").textContent(), "Nothing changed yet.");

  const filter = dialog.getByRole("searchbox", { name: "Filter tags" });
  await filter.fill("OLD_SITE");
  await dialog.getByText("OLD_SITE", { exact: true }).waitFor();
  assert.equal(await dialog.getByText("01_MODEL", { exact: true }).count(), 0);
  await filter.fill("");

  const cadBox = dialog.locator('input[data-node-key="folder:1001"]');
  const plansBox = dialog.locator('input[data-node-key="tag:2001"]');
  const archiveBox = dialog.locator('input[data-node-key="folder:1002"]');
  const oldSiteBox = dialog.locator('input[data-node-key="tag:2003"]');
  await cadBox.check();
  assert.equal(await plansBox.isChecked(), true);
  assert.equal(await plansBox.isDisabled(), true);
  assert.equal(await archiveBox.isChecked(), true);
  assert.equal(await archiveBox.isDisabled(), true);
  assert.equal(await oldSiteBox.isChecked(), true);
  assert.equal(await oldSiteBox.isDisabled(), true);
  const saveBtn = dialog.getByRole("button", { name: "Exclude 1 folder", exact: true });
  assert.equal(await saveBtn.isEnabled(), true);
  await page.screenshot({ path: path.join(output, "picker-folder-1280x800.png") });
  await saveBtn.click();
  await dialog.waitFor({ state: "hidden" });

  step("verify folder state in Setup, missing entry state, and kept-holder warning with Locate");
  await setup.getByText(/1 folder excluded\. 26 Groups are not read\./).waitFor();
  assert.match(await setup.innerText(), /Tag folder\. Covers OLD_SITE, PLANS and SECTIONS, and any tag added later\./);
  await checkSizes("setup-folder");

  await page.evaluate(() => {
    window.previewHost.excludedTags.applyExternal(ex => {
      ex.entries.push({ kind: "tag", persistent_id: 9999, name: "OLD_CAD" });
      ex.keptHolders = [
        {
          container_path: [401], holder_path: [401, 501], kind: "zone", label: "Zone Living",
          group_name: "First floor plan", tag_id: 2001, tag_name: "PLANS", object_id: "zon_Aa11Bb22Cc33",
          locate: { name: "ph_composer.excluded_tags.locate", params: { path: [401, 501] } }
        },
        {
          container_path: [402], holder_path: [402], kind: "shading", label: "Shading Neighbor house",
          group_name: null, tag_id: 2002, tag_name: "SECTIONS", object_id: "shd_Aa11Bb22Cc33",
          locate: { name: "ph_composer.excluded_tags.locate", params: { path: [402] } }
        }
      ];
    });
  });
  await setup.getByText(/1 folder excluded\. 24 Groups are not read, 2 still are\./).waitFor();
  assert.match(await setup.innerText(), /OLD_CAD/);
  assert.match(await setup.innerText(), /Deleted in SketchUp\. It excludes nothing now\./);
  assert.match(await setup.innerText(), /2 Groups on excluded tags are still read and exported\./);
  assert.match(await setup.innerText(), /Zone Living is inside the Group First floor plan, on PLANS\./);
  await checkSizes("setup-kept-and-missing");

  await setup.locator(".phc-excluded-tags-kept").getByRole("button", { name: "Locate" }).first().click();
  await page.waitForFunction(() => window.previewHost.excludedTags.locatedPaths.length === 1);
  assert.deepEqual(await page.evaluate(() => window.previewHost.excludedTags.locatedPaths[0]), [401, 501]);

  step("open Export tab and verify Worth checking Open Setup navigates to Setup");
  await page.getByRole("button", { name: "Export", exact: true }).click();
  const exportPane = page.locator("[data-section='export']");
  await exportPane.getByText(/The tag is excluded, but this is still exported\./).first().waitFor();
  const openSetup = exportPane.getByRole("button", { name: "Open Setup", exact: true }).first();
  await openSetup.waitFor();
  await page.screenshot({ path: path.join(output, "export-kept-1280x800.png") });
  await openSetup.click();
  await setup.getByRole("heading", { name: "Setup", level: 1 }).waitFor();

  step("remove entries in Setup and verify only-missing state, then clear all");
  await setup.getByRole("button", { name: "Remove 00_CAD from the excluded tags" }).click();
  await setup.getByText("Nothing is excluded now.").waitFor();
  await setup.getByRole("button", { name: "Remove OLD_CAD from the excluded tags" }).click();
  await setup.getByText(/No tags excluded\./).waitFor();

  step("open Export tab and exercise suggestion card: Choose tags pre-ticked, Exclude, Don't suggest again");
  await page.getByRole("button", { name: "Export", exact: true }).click();
  const suggest = exportPane.locator(".phc-excluded-tags-suggest");
  await suggest.getByRole("heading", { name: "PH-Composer may not need these SketchUp tags" }).waitFor();
  assert.match(await suggest.innerText(), /PLANS\s*612,480 Edges/);
  assert.match(await suggest.innerText(), /SECTIONS\s*367,904 Edges/);
  assert.match(await suggest.innerText(), /Edits and Make Zone are faster without them/);
  await checkSizes("export-suggest");

  await suggest.getByRole("button", { name: "Choose tags…", exact: true }).click();
  await dialog.getByRole("button", { name: "Exclude 2 tags", exact: true }).waitFor();
  assert.equal(await dialog.locator('input[data-node-key="tag:2001"]').isChecked(), true);
  assert.equal(await dialog.locator('input[data-node-key="tag:2002"]').isChecked(), true);
  await dialog.getByRole("button", { name: "Cancel", exact: true }).click();
  await dialog.waitFor({ state: "hidden" });

  await suggest.getByRole("button", { name: "Exclude 2 tags", exact: true }).click();
  await suggest.waitFor({ state: "hidden" });
  await page.locator(".phc-floating-notice[data-tone=success]")
    .getByText("PLANS and SECTIONS excluded. Change this in Setup.").waitFor();

  // Reset to unexcluded and verify Don't suggest again hides the card and shows confirmation.
  await page.evaluate(() => {
    window.previewHost.excludedTags.applyExternal(ex => { ex.entries = []; });
  });
  await suggest.getByRole("button", { name: "Don't suggest again", exact: true }).waitFor();
  await suggest.getByRole("button", { name: "Don't suggest again", exact: true }).click();
  await suggest.waitFor({ state: "hidden" });
  await page.locator(".phc-floating-notice[data-tone=success]")
    .getByText("Not suggested again in this Model. You can still exclude tags in Setup.").waitFor();

  return `Excluded SketchUp tags browser checks passed at all ${PANEL_SIZES.length} panel sizes; evidence: ${output}`;
});
