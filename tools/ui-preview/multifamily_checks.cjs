/* Multifamily lighting and plug loads in the real panel with synthetic data (context/CONTRACTS.md, "Multifamily
   loads"): the Lighting and plug loads section of a Building Segment's settings on the Multifamily method, with the
   calculated results as placeholders, a typed result and its source, an area and an other load, Save, the read
   running and refused, the single-family and non-residential lines; and the Zones / Common areas view, its amber rows
   and its selection bar. Each in SI and IP units, at every panel size. The panel has no dark theme. The preview host
   answers `multifamily_loads.get` and `common_areas.assign` with its own numbers; native transactions and Undo
   remain SketchUp acceptance gates. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { PANEL_SIZES, setPanelSize } = require("./support/pane_fit.cjs");
const { check } = require("./support/browser_evidence.cjs");
const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-multifamily-"));
fs.mkdirSync(output, { recursive: true });
const NAMESPACE = "ph_composer.programs.multifamily_loads";
const shownTable = ".phc-zone-view:not([hidden])";

function heading(page, name) {
  return page.locator(`${shownTable} tr.is-heading`).filter({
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

function field(section, name) { return section.getByRole("textbox", { name, exact: true }); }

/* The section fits its dialog with nothing scrolling sideways, at every panel size, each captured. */
async function captureSection(page, settings, section, label) {
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    await section.scrollIntoViewIfNeeded();
    assert(await settings.evaluate(node => [node]
      .concat(Array.from(node.querySelectorAll(".phc-segment-settings-body")))
      .every(scroller => scroller.scrollWidth <= scroller.clientWidth)),
    `the Lighting and plug loads section fits at ${width} x ${height} (${label})`);
    await section.screenshot({ path: path.join(output, `section-${label}-${width}.png`) });
  }
  await setPanelSize(page, 1280, 800);
}

/* The view's table scrolls sideways inside its frame, never the page, at every panel size, each captured. */
async function captureView(page, label) {
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= document.documentElement.clientWidth),
      `the page does not scroll sideways at ${width} x ${height} (${label})`);
    await page.screenshot({ path: path.join(output, `view-${label}-${width}.png`) });
  }
  await setPanelSize(page, 1280, 800);
}

check({ name: "multifamily", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);
  await page.goto(`${BASE}?fixture=multifamily`);
  await page.getByRole("heading", { name: "Zones", exact: true }).waitFor();

  step("Apartments is Multifamily by Automatic; each blank result shows the calculation and its parts");
  let { settings, section } = await openSettings(page, "Apartments");
  await section.getByText("Automatic: its Dwellings hold 2 units.", { exact: true }).waitFor();
  assert.equal(await field(section, "Interior lighting").getAttribute("placeholder"), "1386");
  await section.getByText("Dwellings 623, common areas 764, elevator cabs 0.", { exact: true }).waitFor();
  assert.equal(await field(section, "Exterior high-efficacy fixtures").inputValue(), "100");
  await captureSection(page, settings, section, "calculated-si");

  step("a typed result asks for its source and says to save; an area and an other load are added; Save");
  await field(section, "Exterior lighting").fill("120");
  await section.getByText("Save to update the results.", { exact: true }).waitFor();
  assert.equal(await section.getByRole("button", { name: "Copy for the workbook", exact: true }).isDisabled(), true);
  await field(section, "Source of typed results").fill("Workbook v24.0.2");
  await section.getByRole("button", { name: "Add area", exact: true }).click();
  await field(section, "Area 1 name").fill("Entry walk");
  await field(section, "Area 1 area").fill("42");
  await section.getByRole("button", { name: "Add load", exact: true }).click();
  await field(section, "Other load 1 name").fill("Pool pump");
  await field(section, "Other load 1 energy").fill("2400");
  await section.getByRole("checkbox", { name: "Other load 1 in conditioned space", exact: true }).uncheck();
  await captureSection(page, settings, section, "typed-si");
  await settings.getByRole("button", { name: "Save", exact: true }).click();
  await settings.waitFor({ state: "detached" });
  const saved = await page.evaluate(namespace => window.previewHost.zoneOptions.building_segments
    .filter(entry => entry.id === "bsg_apartments")[0].extension_data[namespace].payload, NAMESPACE);
  assert.equal(saved.typed_kwh.exterior_lighting, 120);
  assert.equal(saved.typed_source, "Workbook v24.0.2");
  assert.deepEqual(saved.areas, [{ type: "outdoor_walkway", name: "Entry walk", area_m2: 42 }]);
  assert.deepEqual(saved.other_loads, [{ name: "Pool pump", annual_kwh: 2400, in_conditioned_space: false,
    source: null }]);

  step("in IP units the area reads in ft²; the saved settings match the results again and copy");
  await page.evaluate(() => { window.previewHost.preferences.unit_system = "IP"; window.previewHost.snapshot(); });
  ({ settings, section } = await openSettings(page, "Apartments"));
  await section.getByText("In kWh a year, for the saved settings. A blank result follows the calculation.",
    { exact: true }).waitFor();
  assert.equal(await field(section, "Area 1 area").inputValue(), "452.08");
  assert.equal(await field(section, "Exterior lighting").inputValue(), "120");
  await captureSection(page, settings, section, "saved-ip");
  assert.equal(await section.getByRole("button", { name: "Copy for the workbook", exact: true }).isDisabled(), false);
  await close(settings);
  await page.evaluate(() => { window.previewHost.preferences.unit_system = "SI"; window.previewHost.snapshot(); });

  step("House shows its method and why; School one line");
  ({ settings, section } = await openSettings(page, "House"));
  await section.getByText(/^Automatic: its Dwellings hold one unit\. Each Zone exports the Phius single-family/)
    .waitFor();
  assert.equal(await field(section, "Interior lighting").count(), 0);
  await close(settings);
  ({ settings, section } = await openSettings(page, "School"));
  await section.getByText("For residential Building Segments.", { exact: true }).waitFor();
  await close(settings);

  step("while the read runs the results say Working out; a refused read gives its reason");
  await page.evaluate(() => { window.previewHost.multifamilyHold = true; });
  ({ settings, section } = await openSettings(page, "Apartments"));
  await section.getByText("Working out the Dwellings' units.", { exact: true }).waitFor();
  await close(settings);
  await page.evaluate(() => {
    window.previewHost.multifamilyHold = false;
    window.previewHost.multifamilyRefusal = { status: "refused", code: "session.busy",
      message: "SketchUp is busy with another operation." };
  });
  ({ settings, section } = await openSettings(page, "Apartments"));
  await section.getByText("SketchUp is busy with another operation.", { exact: true }).first().waitFor();
  await close(settings);
  await page.evaluate(() => { window.previewHost.multifamilyRefusal = null; });

  step("the Common areas view lists the corridor's Spaces, flags the stair and the closet, and sums the Segment");
  await page.getByRole("tab", { name: "Common areas", exact: true }).click();
  const stair = page.locator(`${shownTable} tr[data-row-key='["CommonArea",[203,2032]]']`);
  await stair.waitFor();
  assert.match(await stair.getAttribute("class"), /is-flagged|flag/);
  const closet = page.locator(`${shownTable} tr[data-row-key='["CommonArea",[202,2021]]']`);
  await closet.waitFor();
  assert.equal(await page.locator(`${shownTable} tr[data-row-key='["CommonArea",[201,2011]]']`).count(), 0);
  const corridor = page.locator(`${shownTable} tr[data-row-key='["CommonArea",[203,2031]]']`);
  assert.equal(await corridor.getByRole("textbox", { name: "Hours a day in Corridor", exact: true })
    .getAttribute("placeholder"), "24");
  await captureView(page, "si");

  step("the stair and the corridor checked take a sensor, then Indoor corridor with it, one request each");
  await stair.getByRole("checkbox").check();
  await corridor.getByRole("checkbox").check();
  const bar = page.getByRole("region", { name: "Checked Spaces" });
  await bar.getByRole("combobox", { name: "Occupancy sensor for checked Spaces", exact: true }).selectOption("yes");
  const sentBefore = await page.evaluate(() => window.previewHost.sent.length);
  await bar.getByRole("combobox", { name: "Common area for checked Spaces", exact: true })
    .selectOption("indoor_corridor");
  await page.waitForFunction(before => window.previewHost.sent.slice(before).some(message =>
    message.payload && message.payload.name === "ph_composer.programs.common_areas.assign"), sentBefore);
  const assigned = await page.evaluate(() => window.previewHost.sent.filter(message => message.payload &&
    message.payload.name === "ph_composer.programs.common_areas.assign").map(message => message.payload.params));
  assert.equal(assigned.length, 2, "the sensor choice applies at once, then the type with it");
  assert.equal(assigned[1].spaces.length, 2);
  assert.deepEqual(assigned[1].values, { type: "indoor_corridor", occupancy_sensor: true });

  step("in IP units the lighting power and plug loads read per ft²");
  await page.evaluate(() => { window.previewHost.preferences.unit_system = "IP"; window.previewHost.snapshot(); });
  await page.locator(`${shownTable} th`, { hasText: "Lighting power W/ft²" }).first().waitFor();
  assert.equal(await corridor.getByRole("textbox", { name: "Lighting power in Corridor", exact: true })
    .getAttribute("placeholder"), "0.5");
  await captureView(page, "ip");
  return `Multifamily browser checks passed; evidence: ${output}`;
});
