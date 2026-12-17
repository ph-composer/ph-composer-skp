/* The Foundation section of the Building Segment settings dialog in the real panel with synthetic data
   (context/EXTENSIBILITY.md, "Building Segment settings"): the line a Segment with no interface shows, a Heated
   basement added on a Segment with Ground Walls and its numbers from the Model, the read running and refused, a
   typed value, the limit of three, Save, and the section in SI and IP units, under a light and a dark colour
   scheme, at every panel size. The preview host answers `segment.suggest` with synthetic numbers; the panel has no
   dark theme, so the dark captures show it keeps its light colours. Native transactions and Undo remain SketchUp
   acceptance gates. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { PANEL_SIZES, setPanelSize } = require("./support/pane_fit.cjs");
const { check } = require("./support/browser_evidence.cjs");
const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-foundation-"));
fs.mkdirSync(output, { recursive: true });
const NAMESPACE = "ph_composer.foundation_interface.segment";

function heading(page, name) {
  return page.locator(".phc-zone-view:not([hidden]) tr.is-heading").filter({
    has: page.locator(".phc-segment-name", { hasText: new RegExp(`^${name}$`) }) });
}

async function openSettings(page, name) {
  const row = heading(page, name);
  await row.hover();
  await row.getByRole("button", { name: `Settings for ${name}`, exact: true }).click();
  const settings = page.getByRole("dialog", { name: "Building Segment settings", exact: true });
  await settings.waitFor();
  const section = settings.locator(`[data-namespace='${NAMESPACE}']`);
  await section.scrollIntoViewIfNeeded();
  return { settings, section };
}

async function close(settings) {
  await settings.press("Escape");
  await settings.waitFor({ state: "detached" });
}

function placeholder(section, name) {
  return section.getByRole("textbox", { name, exact: true }).getAttribute("placeholder");
}

/* The section fits its dialog with nothing scrolling sideways, at every panel size, each captured. */
async function capture(page, settings, section, label) {
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    await section.scrollIntoViewIfNeeded();
    assert(await settings.evaluate(node => [node]
      .concat(Array.from(node.querySelectorAll(".phc-segment-settings-body")))
      .every(scroller => scroller.scrollWidth <= scroller.clientWidth)),
    `the Foundation section fits at ${width} x ${height} (${label})`);
    const lines = await section.locator(".phc-segment-settings-value").evaluateAll(rows => rows.map(row =>
      Array.from(row.children).map(part => {
        const box = part.getBoundingClientRect();
        return box.top + box.height / 2;
      })));
    lines.forEach(parts => assert(Math.max(...parts) - Math.min(...parts) <= 2,
      `a number and its unit share one line at ${width} x ${height} (${label})`));
    await section.screenshot({ path: path.join(output, `foundation-${label}-${width}.png`) });
  }
  await setPanelSize(page, 1280, 800);
}

check({ name: "foundation_interface", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);
  await page.goto(`${BASE}?fixture=zoneoptions`);
  await page.getByRole("heading", { name: "Zones", exact: true }).waitFor();

  step("a Segment with nothing against the ground says so, and one with a Ground floor gives its area");
  let { settings, section } = await openSettings(page, "Annex");
  await section.getByText("No Face in this Segment is Ground.", { exact: true }).waitFor();
  await close(settings);
  ({ settings, section } = await openSettings(page, "House"));
  await section.getByText("This Segment has 40 m² of Ground floor and no foundation interface.", { exact: true })
    .waitFor();
  await capture(page, settings, section, "none-si-light");

  step("the first interface is a Heated basement, its blank values the Model's numbers inside its Walls");
  await section.getByRole("button", { name: "Add foundation interface", exact: true }).click();
  assert.equal(await section.getByRole("combobox", { name: "Heated basement type", exact: true }).inputValue(),
    "heated_basement");
  await section.getByText("From 1 Ground floor in 1 Zone. Measured to the inside of the basement walls, 0.3 m thick.",
    { exact: true }).waitFor();
  assert.deepEqual(await Promise.all(["floor area", "exposed perimeter", "mean depth below grade"].map(label =>
    placeholder(section, `Heated basement ${label}`))), ["32.56", "23.6", "2.5"]);
  await capture(page, settings, section, "basement-si-light");
  await page.emulateMedia({ colorScheme: "dark" });
  const background = await settings.evaluate(node => getComputedStyle(node).backgroundColor);
  await capture(page, settings, section, "basement-si-dark");
  await page.emulateMedia({ colorScheme: "light" });
  assert.equal(await settings.evaluate(node => getComputedStyle(node).backgroundColor), background,
    "the panel has no dark theme: the dialog keeps its colours under a dark colour scheme");

  step("a typed depth is entered; a second interface is a Slab on grade; three hold the add button with the reason");
  await section.getByRole("textbox", { name: "Heated basement mean depth below grade", exact: true }).fill("2.75");
  await section.getByRole("button", { name: "Add foundation interface", exact: true }).click();
  assert.equal(await section.getByRole("combobox", { name: "Slab on grade type", exact: true }).inputValue(),
    "slab_on_grade");
  await section.getByText("The Heated basement covers every Ground floor in this Segment.", { exact: true }).waitFor();
  await section.getByRole("button", { name: "Add foundation interface", exact: true }).click();
  const add = section.getByRole("button", { name: "Add foundation interface", exact: true });
  assert.equal(await add.isDisabled(), true);
  await section.getByRole("button", { name: "Why Add foundation interface is unavailable", exact: true }).click();
  await page.getByText("METr takes up to three foundation interfaces.", { exact: true }).waitFor();
  await capture(page, settings, section, "three-si-light");
  await section.locator("h4").first().click();
  await section.getByRole("button", { name: "Remove Suspended floor", exact: true }).click();
  assert.equal(await add.isDisabled(), false);
  await settings.getByRole("button", { name: "Save", exact: true }).click();
  await settings.waitFor({ state: "detached" });
  const saved = await page.evaluate(namespace => window.previewHost.zoneOptions.building_segments
    .filter(entry => entry.id === "bsg_house")[0].extension_data[namespace].payload, NAMESPACE);
  assert.deepEqual(saved, { interfaces: [
    { type: "heated_basement", values: { floor_area_m2: null, floor_u_w_m2k: null, exposed_perimeter_m: null,
      depth_below_grade_m: 2.75, wall_u_w_m2k: null } },
    { type: "slab_on_grade", values: { floor_area_m2: null, floor_u_w_m2k: null, exposed_perimeter_m: null } }] });

  step("in IP units the numbers and the typed depth show in feet, light and dark");
  await page.evaluate(() => { window.previewHost.preferences.unit_system = "IP"; window.previewHost.snapshot(); });
  ({ settings, section } = await openSettings(page, "House"));
  const inside = /^From 1 Ground floor in 1 Zone\. Measured to the inside of the basement walls, [\d.]+ ft thick\.$/;
  await section.getByText(inside).first().waitFor();
  assert.equal(await placeholder(section, "Heated basement floor area"), "350.47");
  assert.equal(await section.getByRole("textbox", { name: "Heated basement mean depth below grade", exact: true })
    .inputValue(), "9.02");
  await capture(page, settings, section, "saved-ip-light");
  await page.emulateMedia({ colorScheme: "dark" });
  await capture(page, settings, section, "saved-ip-dark");
  await page.emulateMedia({ colorScheme: "light" });
  await close(settings);
  await page.evaluate(() => { window.previewHost.preferences.unit_system = "SI"; window.previewHost.snapshot(); });

  step("while the read runs the blanks read Working out and stay editable; a refused read gives its reason");
  await page.evaluate(() => { window.previewHost.foundationHold = true; });
  ({ settings, section } = await openSettings(page, "House"));
  assert.equal(await placeholder(section, "Heated basement floor area"), "Working out");
  assert.equal(await section.getByRole("textbox", { name: "Heated basement floor area", exact: true }).isEditable(),
    true);
  await capture(page, settings, section, "working-si-light");
  await close(settings);
  await page.evaluate(() => {
    window.previewHost.foundationHold = false;
    window.previewHost.foundationRefusal = { status: "refused", code: "session.busy",
      message: "SketchUp is busy with another operation." };
  });
  ({ settings, section } = await openSettings(page, "House"));
  await section.getByText("SketchUp is busy with another operation.", { exact: true }).first().waitFor();
  assert.equal(await placeholder(section, "Heated basement floor area"), "Enter");
  await close(settings);
  return `Foundation section browser checks passed; evidence: ${output}`;
});
