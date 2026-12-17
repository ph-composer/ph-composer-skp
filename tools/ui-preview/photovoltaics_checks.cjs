/* The Mechanical tab's Photovoltaics subtab in the preview: the Arrays table after Electric Heating and Fans, the
   Building Segment chosen in place through assign and its refusal, capacity in kW and production in kWh/yr in both
   unit systems, the factor in percent, blank, 0 and typed values with their amber findings, the credited column read
   only, the column help, the Location and Utilization chosen in place with the factor kept and locked while METr works
   it out, a program check's amber cell, Locate, New in the default Segment, Duplicate and Delete; screenshots with the page asking
   for a light and a dark scheme (the panel has one theme), and at the panel's three sizes. Browser evidence; not host
   acceptance. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, setPanelSize, paneFacts } = require("./support/pane_fit.cjs");
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "ph-composer-photovoltaics-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });
const PREFIX = "ph_composer.mechanical.photovoltaics.";
const ROOF = "pva_Aa11Bb22Cc33", CARPORT = "pva_Dd44Ee55Ff66", ANNEX = "pva_Gg77Hh88Ii99";
const SPARE = "pva_Jj00Kk11Ll22";

check({ name: "photovoltaics", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  const host = expression => page.evaluate(expression);
  const sent = name => host(`window.previewHost.sent.filter(m => m.payload && m.payload.name === ${
    JSON.stringify(name)})`);
  const stored = id => host(`window.previewHost.mechanical.photovoltaics.arrays.filter(r => r.id === ${
    JSON.stringify(id)})[0].values`);
  const segments = () => host("window.previewHost.mechanical.photovoltaics.segments");

  step("open the Photovoltaics subtab: one Arrays pill, after Electric Heating, Fans and Pumps");
  await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=mechanical`);
  await page.locator("[data-tab='mechanical']").click();
  const pane = page.locator("[data-pane='mechanical']");
  const systems = await pane.getByRole("tablist", { name: "Mechanical systems" }).getByRole("tab").allTextContents();
  assert.equal(systems[systems.length - 1], "Photovoltaics", systems.join(", "));
  await pane.getByRole("tab", { name: "Photovoltaics", exact: true }).click();
  const pills = pane.getByRole("group", { name: "Photovoltaics tables", exact: true });
  assert.deepEqual(await pills.locator("button").allTextContents(), ["Arrays"]);
  await pane.getByRole("button", { name: "+ New Array", exact: true }).waitFor();
  const table = pane.locator(".mech-photovoltaics");
  const row = id => table.locator(`[data-row-key='${id}']`);
  const cell = (id, field) => row(id).locator(`td.col-${field}`);
  const input = (id, field) => row(id).locator(`[data-record-field='${field}']`);
  await row(ROOF).waitFor();
  const headers = await table.locator("thead th .phc-th-label").allTextContents();
  assert.deepEqual(headers.slice(1, 9), ["Tag", "Building Segment", "Capacity kW", "Annual production kWh/yr",
    "Location", "Utilization", "Utilization factor %", "Credited kWh/yr"], headers.join(" | "));

  step("values as stored: kW, kWh/yr and percent; a blank is a dash; the credited production is the host's");
  assert.equal(await input(ROOF, "capacity_kw").inputValue(), "8.4");
  assert.equal(await input(ROOF, "annual_production_kwh").inputValue(), "10200");
  assert.equal(await input(ROOF, "utilization_factor").inputValue(), "75");
  assert.equal(await cell(ROOF, "credited_kwh").textContent(), "7650");
  assert.equal(await input(ANNEX, "capacity_kw").inputValue(), "");
  assert.equal(await input(ANNEX, "capacity_kw").getAttribute("placeholder"), "—");
  assert.equal(await cell(ANNEX, "credited_kwh").textContent(), "—");
  assert.equal(await cell(ANNEX, "credited_kwh").getAttribute("data-tooltip"),
    "Enter its annual production and utilization factor.");

  step("the credited column is read only, and the help sits on its headers");
  assert.equal(await cell(ROOF, "credited_kwh").locator("input, select").count(), 0, "credited is read only");
  assert.match(await table.locator("th.col-annual_production_kwh .phc-th-label").getAttribute("data-tooltip"),
    /^The yearly total from PVWatts.*Phius asks for it\.$/);
  assert.match(await table.locator("th.col-utilization_factor .phc-th-label").getAttribute("data-tooltip"),
    /CORE non-residential: 75%.*ZERO on-site: 100%\.$/);

  step("what the export needs is amber with the host's finding: a blank factor, no production, no Segment");
  assert.match(await cell(ANNEX, "utilization_factor").getAttribute("class"), /mech-missing/);
  assert.match(await cell(ANNEX, "annual_production_kwh").getAttribute("class") || "", /^(?!.*mech-missing)/,
    "a typed production is not flagged");
  assert.match(await cell(ANNEX, "utilization_factor").getAttribute("data-tooltip"),
    /Annex roof” needs its utilization factor, so the export leaves it out\./);
  assert.match(await cell(SPARE, "building_segment_id").getAttribute("class"), /mech-missing/);
  assert.match(await cell(SPARE, "building_segment_id").getAttribute("data-tooltip"), /Choose its Building Segment/);
  assert.doesNotMatch(await cell(ROOF, "building_segment_id").getAttribute("class"), /mech-missing/);
  await page.screenshot({ path: path.join(output, "photovoltaics.png") });

  step("typed values send the stored units: a percentage as a fraction, a blank as null, 0 flagged");
  await input(ANNEX, "utilization_factor").dblclick();
  await input(ANNEX, "utilization_factor").fill("50");
  await input(ANNEX, "utilization_factor").press("Enter");
  await page.waitForFunction(id => window.previewHost.mechanical.photovoltaics.arrays.filter(r => r.id === id)[0]
    .values.utilization_factor === 0.5, ANNEX);
  assert.deepEqual((await sent(PREFIX + "update")).pop().payload.params,
    { id: ANNEX, values: { utilization_factor: 0.5 }, expected_values: { utilization_factor: null } });
  await page.waitForFunction(() => document.querySelector(
    "[data-row-key='pva_Gg77Hh88Ii99'] td.col-credited_kwh").textContent === "1500");
  assert.match(await cell(ANNEX, "capacity_kw").getAttribute("class"), /mech-missing/,
    "once complete, a blank capacity is noted");
  assert.match(await cell(ANNEX, "capacity_kw").getAttribute("data-tooltip"), /has no capacity/);
  await input(ANNEX, "annual_production_kwh").dblclick();
  await input(ANNEX, "annual_production_kwh").fill("0");
  await input(ANNEX, "annual_production_kwh").press("Enter");
  await page.waitForFunction(id => window.previewHost.mechanical.photovoltaics.arrays.filter(r => r.id === id)[0]
    .values.annual_production_kwh === 0, ANNEX);
  await page.waitForFunction(() => /mech-missing/.test(document.querySelector(
    "[data-row-key='pva_Gg77Hh88Ii99'] td.col-annual_production_kwh").className));
  assert.equal(await cell(ANNEX, "credited_kwh").textContent(), "0");
  await input(ROOF, "capacity_kw").dblclick();
  await input(ROOF, "capacity_kw").fill("");
  await input(ROOF, "capacity_kw").press("Enter");
  await page.waitForFunction(id => !("capacity_kw" in window.previewHost.mechanical.photovoltaics.arrays
    .filter(r => r.id === id)[0].values), ROOF);
  assert.deepEqual((await sent(PREFIX + "update")).pop().payload.params.values, { capacity_kw: null });
  await input(ROOF, "capacity_kw").dblclick();
  await input(ROOF, "capacity_kw").fill("0");
  await input(ROOF, "capacity_kw").press("Enter");
  await row(ROOF).getByText("Enter a number above 0, or leave it blank.").waitFor({ state: "attached" });
  await input(ROOF, "capacity_kw").press("Escape");
  await input(ROOF, "utilization_factor").dblclick();
  await input(ROOF, "utilization_factor").fill("120");
  await input(ROOF, "utilization_factor").press("Enter");
  await row(ROOF).getByText("Enter a percentage from 0 to 100.").waitFor({ state: "attached" });
  await input(ROOF, "utilization_factor").press("Escape");
  assert.equal((await stored(ROOF)).utilization_factor, 0.75, "refused values send nothing");

  step("Location and Utilization in place: one guarded update each; the factor is kept, muted and locked while " +
    "METr works it out");
  const choice = (id, field) => cell(id, field).locator("select");
  const lastUpdate = async () => (await sent(PREFIX + "update")).pop().payload.params;
  const holds = (id, field, value) => page.waitForFunction(([key, name, wanted]) => window.previewHost.mechanical
    .photovoltaics.arrays.filter(r => r.id === key)[0].values[name] === wanted, [id, field, value]);
  assert.equal(await choice(ROOF, "location").inputValue(), "on_site", "a record with no location is on site");
  assert.equal(await choice(ROOF, "utilization").inputValue(), "entered");
  assert.deepEqual(await choice(CARPORT, "utilization").locator("option").allTextContents(),
    ["Enter a factor", "PV utilization calculator"]);
  await choice(CARPORT, "utilization").selectOption("calculator");
  await holds(CARPORT, "onsite_method", "calculator");
  assert.deepEqual(await lastUpdate(), { id: CARPORT, values: { onsite_method: "calculator" },
    expected_values: { onsite_method: "entered" } });
  await page.waitForFunction(() => document.querySelector(
    "[data-row-key='pva_Dd44Ee55Ff66'] td.col-credited_kwh").textContent === "—");
  assert.equal(await cell(CARPORT, "credited_kwh").getAttribute("data-tooltip"),
    "METr works out the production credited.");
  assert.equal(await input(CARPORT, "utilization_factor").inputValue(), "100", "the typed factor is kept");
  assert.match(await cell(CARPORT, "utilization_factor").getAttribute("class"), /mech-muted/);
  assert.match(await cell(CARPORT, "utilization_factor").getAttribute("data-tooltip"), /PV utilization calculator/);
  await input(CARPORT, "utilization_factor").dblclick();
  assert.equal(await input(CARPORT, "utilization_factor").evaluate(node => node.readOnly), true,
    "a factor METr works out takes no edit");
  await input(CARPORT, "utilization_factor").press("Escape");
  await choice(CARPORT, "location").selectOption("off_site");
  await holds(CARPORT, "location", "off_site");
  assert.deepEqual(await lastUpdate(), { id: CARPORT, values: { location: "off_site" },
    expected_values: { location: "on_site" } });
  await page.waitForFunction(() => /mech-missing/.test(document.querySelector(
    "[data-row-key='pva_Dd44Ee55Ff66'] td.col-utilization").className));
  assert.deepEqual(await choice(CARPORT, "utilization").locator("option").allTextContents(), ["Choose a kind",
    "Owned by the project", "Community", "Virtual power purchase agreement", "Renewable energy certificates"]);
  assert.match(await cell(CARPORT, "utilization").getAttribute("data-tooltip"), /needs its off-site kind/);
  await page.screenshot({ path: path.join(output, "photovoltaics-off-site.png") });
  await choice(CARPORT, "utilization").selectOption("community");
  await holds(CARPORT, "offsite_kind", "community");
  assert.deepEqual(await lastUpdate(), { id: CARPORT, values: { offsite_kind: "community" },
    expected_values: { offsite_kind: null } });
  await page.waitForFunction(() => !/mech-missing/.test(document.querySelector(
    "[data-row-key='pva_Dd44Ee55Ff66'] td.col-utilization").className));
  await choice(CARPORT, "location").selectOption("on_site");
  await holds(CARPORT, "location", "on_site");
  assert.equal(await choice(CARPORT, "utilization").inputValue(), "calculator", "the method is kept off site");
  await choice(CARPORT, "utilization").selectOption("entered");
  await holds(CARPORT, "onsite_method", "entered");
  await page.waitForFunction(() => document.querySelector(
    "[data-row-key='pva_Dd44Ee55Ff66'] td.col-credited_kwh").textContent === "7000");
  assert.equal(await input(CARPORT, "utilization_factor").inputValue(), "100", "switching back keeps the factor");

  step("a program check marks the cell it is about: the method on Utilization, CORE off site on Location");
  await host(`(() => { const h = window.previewHost; h.mechanical.photovoltaics.programFindings = {
    "${CARPORT}": [{ code: "mechanical.pv_utilization_method", severity: "warning", blocks_export: false,
      message: "Array \u201CCarport 6 kW\u201D has an entered utilization factor." }],
    "${ANNEX}": [{ code: "mechanical.pv_offsite_core", severity: "warning", blocks_export: false,
      message: "Array \u201CAnnex roof\u201D is off site." }] }; h.snapshot(); })()`);
  await page.waitForFunction(() => /mech-missing/.test(document.querySelector(
    "[data-row-key='pva_Dd44Ee55Ff66'] td.col-utilization").className));
  assert.match(await cell(CARPORT, "utilization").getAttribute("data-tooltip"), /has an entered utilization factor/);
  assert.match(await cell(ANNEX, "location").getAttribute("class"), /mech-missing/);
  assert.match(await cell(ANNEX, "location").getAttribute("data-tooltip"), /is off site/);
  await host("(() => { const h = window.previewHost; h.mechanical.photovoltaics.programFindings = null; " +
    "h.snapshot(); })()");

  step("under IP capacity stays kW and production kWh/yr");
  await page.getByRole("button", { name: "Set display units to IP", exact: true }).click();
  assert.equal(await input(CARPORT, "capacity_kw").inputValue(), "6");
  assert.match(await table.locator("th.col-capacity_kw").textContent(), /kW/);
  assert.equal(await input(CARPORT, "annual_production_kwh").inputValue(), "7000");
  await page.screenshot({ path: path.join(output, "photovoltaics-ip.png") });
  await page.getByRole("button", { name: "Set display units to SI", exact: true }).click();

  step("the Building Segment in place: one assign moves the Array; a refusal is a notice and the cell goes back");
  const segmentSelect = id => cell(id, "building_segment_id").locator("select");
  assert.deepEqual(await segmentSelect(ROOF).locator("option").allTextContents(),
    ["None", "Apartments", "House", "School"]);
  assert.equal(await segmentSelect(ROOF).inputValue(), "bsg_house");
  await segmentSelect(SPARE).selectOption("bsg_school");
  await page.waitForFunction(() => (window.previewHost.mechanical.photovoltaics.segments.bsg_school || [])
    .indexOf("pva_Jj00Kk11Ll22") >= 0);
  assert.deepEqual((await sent(PREFIX + "assign")).pop().payload.params,
    { id: SPARE, building_segment_id: "bsg_school" });
  await page.waitForFunction(() => !/mech-missing/.test(document.querySelector(
    "[data-row-key='pva_Jj00Kk11Ll22'] td.col-building_segment_id").className));
  await segmentSelect(CARPORT).selectOption("bsg_house");
  await page.waitForFunction(() => window.previewHost.mechanical.photovoltaics.segments.bsg_house.length === 2);
  assert.deepEqual((await segments()).bsg_apartments, [ANNEX], "it leaves its old Segment in the same step");
  await segmentSelect(CARPORT).selectOption("");
  await page.waitForFunction(() => window.previewHost.mechanical.photovoltaics.segments.bsg_house.length === 1);
  assert.equal((await sent(PREFIX + "assign")).pop().payload.params.building_segment_id, null, "None sends null");
  await host("window.previewHost.mechanical.photovoltaics.refuseAssign = " +
    "'The Arrays of Building Segment “School” are invalid, so no Array can be put there.'");
  await segmentSelect(ROOF).selectOption("bsg_school");
  const notice = page.locator("[data-notice-layer] .phc-floating-notice").filter({ hasText: "are invalid" });
  await notice.waitFor();
  assert.equal(await notice.getAttribute("data-tone"), "warning");
  assert.equal(await segmentSelect(ROOF).inputValue(), "bsg_house", "the cell shows the Model's Segment again");
  assert.deepEqual((await segments()).bsg_house, [ROOF], "a refused assign writes nothing");
  await page.screenshot({ path: path.join(output, "photovoltaics-assign-refused.png") });
  await host("window.previewHost.mechanical.photovoltaics.refuseAssign = null");
  await notice.getByRole("button", { name: /Dismiss/ }).click();

  step("an Array a metadata write left in two Segments shows neither, so choosing the first one resolves it");
  await host(`(() => { const h = window.previewHost; h.mechanical.photovoltaics.segments.bsg_school.push("${ROOF}");
    h.snapshot(); })()`);
  await page.waitForFunction(() => /mech-missing/.test(document.querySelector(
    "[data-row-key='pva_Aa11Bb22Cc33'] td.col-building_segment_id").className));
  assert.equal(await segmentSelect(ROOF).evaluate(node => node.options[node.selectedIndex].textContent),
    "Several Building Segments");
  assert.match(await cell(ROOF, "building_segment_id").getAttribute("data-tooltip"), /would count twice/);
  await segmentSelect(ROOF).selectOption("bsg_house");
  await page.waitForFunction(() => window.previewHost.mechanical.photovoltaics.segments.bsg_school
    .indexOf("pva_Aa11Bb22Cc33") < 0);
  assert.deepEqual((await sent(PREFIX + "assign")).pop().payload.params,
    { id: ROOF, building_segment_id: "bsg_house" });
  assert.deepEqual((await segments()).bsg_house, [ROOF]);

  step("Locate opens the table narrowed to the Array an export finding names");
  await host(`(() => { const h = window.previewHost; h.publish("panel.navigate", { session: h.session,
    owner: "ph_composer.mechanical", intent: { photovoltaic_ids: ["${CARPORT}"] } }); })()`);
  await page.waitForFunction(() => document.querySelectorAll(
    ".mech-photovoltaics tbody tr[data-row-key]:not([hidden])").length === 1);
  await row(CARPORT).waitFor();
  await page.screenshot({ path: path.join(output, "photovoltaics-located.png") });
  await table.locator("th.col-name").getByRole("button", { name: /Tag/ }).click();
  await page.getByRole("button", { name: /Clear filter|Show all/ }).first().click();
  await page.waitForFunction(() => document.querySelectorAll(
    ".mech-photovoltaics tbody tr[data-row-key]:not([hidden])").length === 4);

  step("New goes to the default Segment; Duplicate to its original's; Delete takes it out of its Segment");
  await pane.getByRole("button", { name: "+ New Array", exact: true }).click();
  const created = page.getByRole("dialog", { name: "New Array" });
  await created.getByRole("textbox", { name: "Tag", exact: true }).fill("Garage roof");
  await created.getByRole("button", { name: "Create Array", exact: true }).click();
  await created.waitFor({ state: "hidden" });
  const made = (await sent(PREFIX + "create")).pop().payload.params;
  assert.deepEqual(made, { values: { name: "Garage roof" } }, "the host chooses the default Segment");
  const garage = await host(`window.previewHost.mechanical.photovoltaics.arrays.filter(r => r.values.name ===
    "Garage roof")[0].id`);
  assert.ok((await segments()).bsg_house.indexOf(garage) >= 0);
  await row(garage).waitFor();
  assert.match(await cell(garage, "annual_production_kwh").getAttribute("class"), /mech-missing/);
  await table.getByRole("button", { name: "Duplicate Roof south", exact: true }).click();
  const duplicate = page.getByRole("dialog", { name: /Duplicate/ });
  await duplicate.getByRole("button", { name: /^Duplicate/ }).click();
  await duplicate.waitFor({ state: "hidden" });
  assert.equal((await segments()).bsg_house.length, 3, "a duplicate goes to the original's Segment");
  await table.getByRole("button", { name: "Delete Annex roof", exact: true }).click();
  const remove = page.getByRole("dialog", { name: "Delete Annex roof" });
  assert.equal(await remove.getByRole("combobox").isVisible(), false, "no replacement is asked for");
  await remove.getByRole("button", { name: "Delete", exact: true }).click();
  await remove.waitFor({ state: "hidden" });
  const deleted = (await sent(PREFIX + "delete")).pop().payload.params;
  assert.deepEqual(deleted, { id: ANNEX, expected_values: { name: "Annex roof" } });
  assert.deepEqual((await segments()).bsg_apartments, [], "the delete takes it out of its Segment");

  step("a light and a dark scheme give the panel's one theme");
  const ink = () => page.evaluate(() => {
    const td = document.querySelector("[data-row-key='pva_Aa11Bb22Cc33'] td.col-credited_kwh");
    const style = getComputedStyle(td);
    return [style.color, getComputedStyle(td.closest(".phc-workspace")).backgroundColor];
  });
  const light = await ink();
  await page.emulateMedia({ colorScheme: "dark" });
  assert.deepEqual(await ink(), light, "the panel has no dark theme");
  await page.screenshot({ path: path.join(output, "photovoltaics-dark-scheme.png") });
  await page.emulateMedia({ colorScheme: "light" });

  step("the Arrays table fits the panel's sizes");
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    assert.equal((await paneFacts(page, { floating: [], header: null })).sideways, false,
      `Photovoltaics does not scroll sideways at ${width} x ${height}`);
    await page.screenshot({ path: path.join(output, `photovoltaics-${width}x${height}.png`) });
  }
  return `photovoltaics browser checks passed; screenshots: ${output}`;
});
