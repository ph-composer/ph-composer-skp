/* What the panel says when a view's command does not complete (#964). An unexpected failure keeps the panel's own
   notice, with its incident reference and Get help, which a second notice from the view would replace; a refusal
   gives its reason; a view command the user stops waiting for still says so. One entry per call site that raises a
   notice of its own; the Spaces view's are in spaces_checks.cjs. Browser evidence; not host acceptance. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { settle } = require("./support/pane_fit.cjs");
const { FAILED, REFUSED, answerNext } = require("./support/host_answers.cjs");
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "phc-failure-notice-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });

/* A press on a control a table scrolls to: the scroll settles first, since a scroll closes an open bubble. */
async function press(page, locator) {
  await locator.scrollIntoViewIfNeeded();
  await settle(page);
  await locator.click();
}

/* Each call site: its name, the fixture and tab, the command it sends, the tone of its refusal, and how a user
   sends the command. `view` marks a view command, the kind the user can stop waiting for. */
const SITES = [
  { label: "an inventory's row action", fixture: "builder", tab: "assemblies",
    name: "ph_composer.assemblies.assemblies.duplicate", refusal: "info",
    send: page => press(page, page.getByRole("button", { name: "Duplicate Wall", exact: true })) },
  { label: "an inventory's range edit", fixture: "inventories", tab: "library",
    name: "ph_composer.assemblies.materials.update", refusal: "info",
    send: async page => {
      await page.locator("[data-section='library'] [data-row-key='mat_a'] .col-name input").focus();
      await page.evaluate(() => {
        const data = new DataTransfer();
        data.setData("text/plain", "First\nSecond");
        document.activeElement.dispatchEvent(new ClipboardEvent("paste",
          { clipboardData: data, bubbles: true, cancelable: true }));
      });
    } },
  { label: "a Mechanical choice", fixture: "mechanical", tab: "mechanical",
    name: "ph_composer.mechanical.hot_water_systems.update", refusal: "warning",
    send: async page => {
      const pane = page.locator("[data-pane='mechanical']");
      await pane.getByRole("tab", { name: "Hot Water" }).click();
      await pane.locator(".col-fixture_effectiveness select").first().selectOption("standard_flow");
    } },
  { label: "a Window default", fixture: "windows", tab: "library",
    name: "ph_composer.windows.settings.update", refusal: "warning",
    send: async page => {
      await page.getByRole("tab", { name: "Psi-Install Types", exact: true }).click();
      await press(page, page.getByRole("button", { name: /^Default Psi-Install: / }));
      await page.getByRole("dialog", { name: "Default Psi-Install", exact: true })
        .locator("button[aria-pressed=false]").first().click();
    } },
  { label: "a climate write", fixture: "climatereplace", tab: "climate",
    name: "ph_composer.climate.climate.restore_original", refusal: "error",
    send: async page => {
      await page.locator("[data-pane='climate'] [data-card='phius']").click();
      await press(page, page.getByRole("button", { name: "Restore Original Values" }));
    } },
  { label: "the viewport filter", fixture: "authoring", tab: "overview", view: true,
    name: "ph_composer.colour_by.filter", refusal: "warning",
    send: async page => {
      await press(page, page.locator(".phc-overview th.col-level").getByRole("button", { name: /column menu/i }));
      await page.locator(".phc-column-menu:visible .phc-column-filter-value").filter({ hasText: /^Upper$/ })
        .locator("input").uncheck();
    } },
  { label: "the Assembly editor", fixture: "builder", tab: "assemblies",
    name: "ph_composer.assemblies.assemblies.layers.set_air_barrier", refusal: "info",
    send: async page => {
      await page.getByRole("button", { name: "Open Wall", exact: true }).click();
      const editor = page.locator(".assembly-editor");
      await editor.locator("[data-layer-tools-trigger='lyr_board_0']").focus();
      await page.keyboard.press("Enter");
      await editor.getByRole("button", { name: "Interior face air barrier", exact: true }).click();
    } },
  { label: "the thermal bridge edge tool", fixture: "thermalbridges", tab: "thermal_bridges", view: true,
    name: "ph_composer.thermal_bridges.edge_tool.choose", refusal: "warning",
    send: async page => {
      const bar = page.locator(".tb-assign-bar");
      await bar.getByRole("combobox", { name: "Thermal Bridge Type for selected Edges" })
        .selectOption("tbt_Dd44Ee55Ff66");
      await bar.getByRole("button", { name: "Assign by clicking Edges", exact: true }).click();
    } }
];

check({ name: "failure_notice", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(10000);
  const open = async (target, site) => {
    await target.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=${site.fixture}`);
    await target.locator(`[data-tab='${site.tab}']`).click();
  };
  const notice = target => target.locator("[data-notice-layer] .phc-floating-notice:not(.phc-recovery)");
  for (const site of SITES) {
    step(`${site.label}: failed, then refused`);
    for (const outcome of [FAILED, REFUSED]) {
      await open(page, site);
      await answerNext(page, site.name, outcome);
      await site.send(page);
      const said = notice(page).filter({ hasText: outcome.message });
      await said.waitFor();
      await settle(page);
      const failed = outcome === FAILED;
      assert.equal(await said.getAttribute("data-tone"), failed ? "error" : site.refusal,
        `${site.label}, ${outcome.status}: the notice's tone`);
      assert.equal((await said.textContent()).includes("Incident PHC-3FA9C1."), failed,
        `${site.label}, ${outcome.status}: the incident reference`);
      assert.equal(await said.getByRole("button", { name: "Get help" }).count(), failed ? 1 : 0,
        `${site.label}, ${outcome.status}: Get help`);
      if (failed) await page.screenshot({ path: path.join(output, `${site.name.split(".").slice(1).join("-")}.png`) });
    }
  }

  // The panel has no notice of its own for a request the user stops waiting for, so the view says so.
  const patient = await newPage({ viewport: { width: 1280, height: 800 } });
  await patient.clock.install();
  for (const site of SITES.filter(entry => entry.view)) {
    step(`${site.label}: the user stops waiting`);
    await open(patient, site);
    await answerNext(patient, site.name, null);
    await site.send(patient);
    await patient.clock.runFor(21000);
    await patient.getByRole("button", { name: "Stop waiting" }).click();
    await notice(patient).filter({ hasText: "PH-Composer stopped waiting for this" }).waitFor();
  }
  return `Failure notice checks passed; evidence in ${output}`;
});
