/* The Mechanical tab in the preview: the Ventilation subtab and its Ventilators pill, in-place edits, electric
   efficiency in both unit systems, the Zone picker with its replace route, By ventilator from the Serves header,
   the optional values, the Columns menu and the record forms; then the Hot Water subtab's Systems, Heaters and
   Tanks: the recirculation piping contributes, the method badge and the pooling note, the fixtures and their number, Serves and By hot water system, a Heater's
   Type change, litres in US gallons, the export slot, the System delete and New Tank; then the Heat Pumps subtab's
   five pills: capacities in kBtu/h, a rating mode chosen in place, a lacking value, the indoor units grouped by
   outdoor unit with their list Serves slot and New with two parents, and the Blended result with its copy action;
   then the Electric Heating subtab's Heaters: coverage in percent, a heater added beside a Zone's others, New and
   the delete with clearing; then the Pumps subtab: a type chosen in place, the internal heat gains behind the row's
   disclosure with the profile following the type, Serves beside a Zone's others, New and the delete with clearing;
   then the Fans subtab: a type chosen in place, a blank Power, the electric values behind the row's disclosure with
   the operation following the runtime, Serves beside a Zone's others, New and the delete with clearing; each at the
   panel's three sizes. Browser evidence; not host acceptance. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, setPanelSize, paneFacts } = require("./support/pane_fit.cjs");
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "ph-composer-mechanical-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });
const PREFIX = "ph_composer.mechanical.";
const ERV1 = "vnt_Aa11Bb22Cc33", ERV2 = "vnt_Dd44Ee55Ff66", ERV3 = "vnt_Gg77Hh88Ii99";

/* Scrolls a cell into the table's view and lets the scroll settle before clicking it: a scroll closes an open
   bubble, and Playwright's own scroll-before-click lands after the click opened one. */
async function clickSettled(page, locator) {
  await locator.scrollIntoViewIfNeeded();
  await page.evaluate(() => new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done))));
  await locator.click();
}

check({ name: "mechanical", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  const host = expression => page.evaluate(expression);
  const sent = name => host(`window.previewHost.sent.filter(m => m.payload && m.payload.name === ${
    JSON.stringify(name)})`);
  const served = zone => host(`window.previewHost.mechanical.serves[${JSON.stringify(zone)}] || null`);
  const ventilator = id => host(`window.previewHost.mechanical.ventilators.filter(r => r.id === ${
    JSON.stringify(id)})[0].values`);

  step("open the tab: the Ventilation subtab, the Ventilators pill and the table");
  await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=mechanical`);
  const tabs = await page.locator(".phc-tabs button").allTextContents();
  assert.deepEqual(tabs.slice(tabs.indexOf("Thermal Bridges"), tabs.indexOf("Thermal Bridges") + 3),
    ["Thermal Bridges", "Mechanical", "Library"], "Mechanical sits after Thermal Bridges, before Library");
  await page.locator("[data-tab='mechanical']").click();
  const pane = page.locator("[data-pane='mechanical']");
  await pane.getByRole("heading", { name: "Mechanical", exact: true }).waitFor();
  await pane.getByRole("tab", { name: "Ventilation", selected: true }).waitFor();
  await pane.getByRole("group", { name: "Ventilation tables" }).getByRole("button", { name: "Ventilators",
    pressed: true }).waitFor();
  const table = pane.locator(".mech-ventilators-table");
  const rowOf = id => table.locator(`[data-row-key='${id}']`);
  await rowOf(ERV1).waitFor();
  assert.equal(await rowOf(ERV1).locator(".col-supply_m3h").textContent(), "60");
  assert.match(await rowOf(ERV1).locator(".col-supply_m3h").getAttribute("class"), /is-imbalanced/);
  assert.equal(await rowOf(ERV2).locator(".col-extract_m3h").textContent(), "40");
  assert.equal(await rowOf(ERV3).locator(".col-supply_m3h").textContent(), "—");
  await page.screenshot({ path: path.join(output, "ventilators.png") });

  step("edit a value in place, and see electric efficiency in W/cfm under IP");
  const efficiency = id => rowOf(id).locator("[data-record-field='electric_efficiency_wh_m3']");
  await efficiency(ERV3).dblclick();
  await efficiency(ERV3).fill("0.3");
  await efficiency(ERV3).press("Enter");
  await page.waitForFunction(id => window.previewHost.mechanical.ventilators.filter(r => r.id === id)[0]
    .values.electric_efficiency_wh_m3 === 0.3, ERV3);
  const update = (await sent(PREFIX + "ventilators.update")).pop().payload.params;
  assert.deepEqual(update.expected_values, { electric_efficiency_wh_m3: 0.24 });
  await page.getByRole("button", { name: "Set display units to IP", exact: true }).click();
  assert.equal(await efficiency(ERV1).inputValue(), "0.76");
  assert.match(await table.locator("th.col-electric_efficiency_wh_m3").textContent(), /W\/cfm/);
  await page.screenshot({ path: path.join(output, "ventilators-ip.png") });
  await page.getByRole("button", { name: "Set display units to SI", exact: true }).click();
  assert.equal(await efficiency(ERV1).inputValue(), "0.45");

  step("a Ventilator with no summer bypass entered reads Yes (default), takes a No and is cleared again");
  const bypass = id => rowOf(id).locator("[data-record-field='has_summer_bypass']");
  const chosenBypass = id => bypass(id).evaluate(node => node.options[node.selectedIndex].textContent);
  assert.deepEqual([await chosenBypass(ERV1), await chosenBypass(ERV2), await chosenBypass(ERV3)],
    ["Yes", "No", "Yes (default)"]);
  for (const [choice, stored, expected] of [["false", false, null], ["", undefined, false]]) {
    await bypass(ERV3).selectOption(choice);
    await page.waitForFunction(([id, value]) => window.previewHost.mechanical.ventilators.filter(r => r.id === id)[0]
      .values.has_summer_bypass === value, [ERV3, stored]);
    const params = (await sent(PREFIX + "ventilators.update")).pop().payload.params;
    assert.deepEqual([params.values, params.expected_values],
      [{ has_summer_bypass: stored === undefined ? null : stored }, { has_summer_bypass: expected }]);
  }
  await page.screenshot({ path: path.join(output, "ventilators-summer-bypass.png") });

  step("the Zone picker: assign, refused naming the Ventilator, then Replace and assign");
  await clickSettled(page, rowOf(ERV3).locator(".mech-serves-cell"));
  const picker = page.getByRole("dialog", { name: "Zones served by ERV-3 Spare" });
  await picker.waitFor();
  assert.deepEqual(await picker.locator(".mech-zone-group span").allTextContents(),
    ["Apartments", "House", "School"]);
  await picker.locator(".mech-zone-row").filter({ hasText: "Apt 1" }).locator("input").check();
  await picker.getByText("ERV-1, will be replaced").waitFor();
  await page.screenshot({ path: path.join(output, "zone-picker.png") });
  await picker.getByRole("button", { name: "Assign 1 Zone", exact: true }).click();
  await picker.locator(".mech-zone-status").getByText(/served by ERV-1/).waitFor();
  assert.equal(await served("zon_apt1"), ERV1, "a refused assign writes nothing");
  await page.screenshot({ path: path.join(output, "zone-picker-refused.png") });
  await picker.getByRole("button", { name: "Replace and assign", exact: true }).click();
  await picker.waitFor({ state: "hidden" });
  assert.equal(await served("zon_apt1"), ERV3);
  assert.equal((await sent(PREFIX + "serves.assign")).pop().payload.params.replace, true);
  await rowOf(ERV1).locator(".mech-zone-chip.is-empty").waitFor();

  step("a Segment heading takes all its Zones, and unchecking clears");
  await clickSettled(page, rowOf(ERV2).locator(".mech-serves-cell"));
  const second = page.getByRole("dialog", { name: "Zones served by ERV-2" });
  await second.locator(".mech-zone-row").filter({ hasText: "Corridor" }).locator("input").uncheck();
  await second.getByRole("button", { name: "Clear 1 Zone", exact: true }).click();
  await second.waitFor({ state: "hidden" });
  assert.equal(await served("zon_corridor"), null);

  step("Colour by Ventilator from the Serves header, and off again");
  const servesHeader = table.locator("th.col-serves");
  await servesHeader.hover();
  const byVentilator = servesHeader.getByRole("button", { name: "Colour by Ventilator", exact: true });
  await byVentilator.click();
  await page.waitForFunction(() => window.previewHost.colourBy.mode === "ph_composer.mechanical.by_ventilator");
  await byVentilator.click();
  await page.waitForFunction(() => !window.previewHost.colourBy.mode);

  step("the optional values open from the row's disclosure and apply on Enter");
  await rowOf(ERV1).hover();
  await clickSettled(page, rowOf(ERV1).getByRole("button", { name: /^Optional values of ERV-1/ }));
  const values = page.getByRole("dialog", { name: "Optional values of ERV-1" });
  await values.getByRole("textbox", { name: "Subsoil heat exchanger" }).fill("0.3");
  await values.getByRole("textbox", { name: "Subsoil heat exchanger" }).press("Enter");
  await page.waitForFunction(id => window.previewHost.mechanical.ventilators.filter(r => r.id === id)[0]
    .values.subsoil_heat_exchange_efficiency === 0.3, ERV1);
  await page.screenshot({ path: path.join(output, "optional-values.png") });
  await page.keyboard.press("Escape");
  await values.waitFor({ state: "hidden" });
  assert.equal(await rowOf(ERV1).getByRole("button", { name: /^Optional values of ERV-1/ })
    .getAttribute("aria-pressed"), "true");

  step("Columns hides Manufacturer");
  await pane.getByRole("button", { name: "Columns", exact: true }).click();
  await page.locator(".phc-action-menu:visible").getByRole("button", { name: "Manufacturer", exact: true }).click();
  await table.locator("th.col-manufacturer").waitFor({ state: "hidden" });
  await pane.getByRole("button", { name: "Columns", exact: true }).click();
  await page.locator(".phc-action-menu:visible").getByRole("button", { name: "Manufacturer", exact: true }).click();
  await table.locator("th.col-manufacturer").waitFor();

  step("create, duplicate and delete in the form dialog");
  await pane.getByRole("button", { name: "+ New Ventilator", exact: true }).click();
  const create = page.getByRole("dialog", { name: "New Ventilator" });
  await create.getByRole("textbox", { name: "Tag", exact: true }).fill("HRV-5");
  await create.getByRole("button", { name: "Create Ventilator", exact: true }).click();
  await create.waitFor({ state: "hidden" });
  assert.equal(await host("window.previewHost.mechanical.ventilators.length"), 5);
  await table.getByRole("button", { name: "Duplicate HRV-5", exact: true }).click();
  const duplicate = page.getByRole("dialog", { name: "Duplicate Ventilator" });
  assert.equal(await duplicate.getByRole("textbox").inputValue(), "HRV-5 (copy)");
  assert.equal(await duplicate.getByRole("checkbox").count(), 0, "no datasheet choice for a Ventilator");
  await duplicate.getByRole("button", { name: "Duplicate Ventilator", exact: true }).click();
  await duplicate.waitFor({ state: "hidden" });
  await table.getByRole("button", { name: "Delete ERV-2", exact: true }).click();
  const remove = page.getByRole("dialog", { name: /ERV-2$/ });
  await remove.getByRole("combobox").selectOption("__clear__");
  await remove.getByRole("button", { name: /delete$/i }).click();
  await remove.waitFor({ state: "hidden" });
  assert.equal(await served("zon_apt2"), null, "the Zones it served are cleared");
  assert.equal((await ventilator(ERV1)).name, "ERV-1");

  step("the tab fits the panel's sizes, the picker open at each");
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    assert.equal((await paneFacts(page, { floating: [], header: null })).sideways, false,
      `Mechanical does not scroll sideways at ${width} x ${height}`);
    await page.screenshot({ path: path.join(output, `ventilators-${width}x${height}.png`) });
    await clickSettled(page, rowOf(ERV3).locator(".mech-serves-cell"));
    const open = page.getByRole("dialog", { name: "Zones served by ERV-3 Spare" });
    await open.waitFor();
    const box = await open.boundingBox();
    assert.ok(box.x >= 0 && box.x + box.width <= width, `the picker stays inside ${width} px`);
    await page.screenshot({ path: path.join(output, `zone-picker-${width}x${height}.png`) });
    await page.keyboard.press("Escape");
    await open.waitFor({ state: "hidden" });
  }
  step("Hot Water › Systems: piping's recirculation read only, the method badge and the pooling note");
  await setPanelSize(page, 1280, 800);
  const hotWater = id => host(`JSON.parse(JSON.stringify(window.previewHost.mechanical.hotWater.${id}))`);
  await pane.getByRole("tab", { name: "Hot Water" }).click();
  const pills = pane.getByRole("group", { name: "Hot Water tables" });
  await pills.getByRole("button", { name: "Systems", pressed: true }).waitFor();
  const systems = pane.locator(".mech-hot-water-systems");
  const systemRow = id => systems.locator(`[data-row-key='${id}']`);
  const DHW1 = "hws_Aa11Bb22Cc33", DHW3 = "hws_Gg77Hh88Ii99";
  await systemRow(DHW1).waitFor();
  assert.equal(await systemRow(DHW1).locator(".col-recirculation_temperature_c").textContent(), "54.1");
  assert.equal(await systemRow(DHW1).locator(".col-recirculation_temperature_c input").count(), 0, "read only");
  assert.match(await systemRow(DHW1).locator(".col-piping_calc_method .mech-cell-badge").getAttribute("aria-label"),
    /DHW-1 Central \(2\), DHW-2 Retail \(3\) serve Building Segment Apartments with different piping/);
  assert.match(await systems.locator("xpath=..").locator(".mech-table-note").textContent(),
    /DHW-1 Central, DHW-2 Retail serve Building Segment Apartments/);
  await page.screenshot({ path: path.join(output, "hot-water-systems.png") });
  const taps = systemRow(DHW1).locator("[data-record-field='number_tap_points']");
  await taps.dblclick();
  await taps.fill("30");
  await taps.press("Enter");
  await page.waitForFunction(() => window.previewHost.mechanical.hotWater.systems[0].values.number_tap_points === 30);
  assert.deepEqual((await sent(PREFIX + "hot_water_systems.update")).pop().payload.params.expected_values,
    { number_tap_points: 24 });

  step("Fixture route allowances accept independent lengths, show validation, and reopen for editing");
  const routeCell = systemRow(DHW1).locator(".col-fixture_route_allowances_m");
  const routes = page.getByRole("dialog", { name: "Fixture route allowances" });
  await routeCell.getByRole("button", { name: /Add lengths/ }).click();
  const routeLengths = routes.getByRole("textbox", { name: "Lengths (m)" });
  const saveRoutes = routes.getByRole("button", { name: "Save allowances" });
  await routeLengths.fill("3.5\n0");
  await saveRoutes.click();
  await routes.getByRole("status").getByText("Enter a positive length for route 2.").waitFor();
  await routeLengths.fill("3.5\n10 ft");
  await saveRoutes.click();
  await routes.waitFor({ state: "hidden" });
  const editRoutes = routeCell.getByRole("button", { name: /2 routes/ });
  const hasFocus = button => button.evaluate(node => node === node.ownerDocument.activeElement);
  assert.equal(await hasFocus(editRoutes), true, "Save returns focus to the allowance cell");
  assert.deepEqual((await sent(PREFIX + "hot_water_systems.update")).pop().payload.params, {
    id: DHW1, values: { fixture_route_allowances_m: [3.5, 3.048] },
    expected_values: { fixture_route_allowances_m: null }
  });
  for (const [width, height] of PANEL_SIZES.slice(1)) {
    await setPanelSize(page, width, height);
    await editRoutes.click();
    assert.equal(await routeLengths.inputValue(), "3.5\n3.048");
    await page.screenshot({ path: path.join(output, `fixture-route-allowances-${width}x${height}.png`) });
    if (width === 360) await page.keyboard.press("Escape");
    else await routes.getByRole("button", { name: "Cancel", exact: true }).click();
    await routes.waitFor({ state: "hidden" });
    assert.equal(await hasFocus(editRoutes), true, "Closing the dialog returns focus to the allowance cell");
  }
  await setPanelSize(page, 1280, 800);
  await routeCell.getByRole("button", { name: /2 routes/ }).click();
  await routeLengths.fill("");
  await saveRoutes.click();
  await routes.waitFor({ state: "hidden" });
  assert.deepEqual((await sent(PREFIX + "hot_water_systems.update")).pop().payload.params.values,
    { fixture_route_allowances_m: null });

  step("Fixtures are chosen in place, User defined asks for its number, and a method without them says so");
  const fixtures = systemRow(DHW1).locator(".col-fixture_effectiveness select");
  const effectivenessCell = systemRow(DHW1).locator("td.col-fixture_effectiveness_value");
  const effectiveness = effectivenessCell.locator("[data-record-field='fixture_effectiveness_value']");
  const lastUpdate = async () => (await sent(PREFIX + "hot_water_systems.update")).pop().payload.params;
  assert.equal(await fixtures.locator("option:checked").textContent(), "Low flow (default)");
  assert.equal(await effectiveness.evaluate(node => node.readOnly), true, "a fixed choice has its own number");
  assert.match(await effectivenessCell.getAttribute("data-tooltip"), /^Low flow \(default\) is 0\.95/);
  await fixtures.selectOption("standard_flow");
  await page.waitForFunction(() => window.previewHost.mechanical.hotWater.systems[0].values.fixture_effectiveness ===
    "standard_flow");
  assert.deepEqual(await lastUpdate(), { id: DHW1, values: { fixture_effectiveness: "standard_flow" },
    expected_values: { fixture_effectiveness: null } });
  const lost = systemRow(DHW1).locator(".col-fixture_effectiveness .mech-cell-badge");
  await lost.waitFor();
  const pill = await fixtures.boundingBox(), mark = await lost.boundingBox();
  assert.ok(mark.x + mark.width <= pill.x + pill.width - 22, "the badge leaves the choice's chevron clear");
  assert.match(await lost.getAttribute("aria-label"), /get low flow \(0\.95\)\. Choose Piping per unit/);
  await fixtures.selectOption("user_defined");
  const fixtureDialog = page.getByRole("dialog", { name: "Change DHW-1 Central to User defined" });
  const typed = fixtureDialog.getByRole("textbox", { name: "Fixture effectiveness" });
  await typed.fill("1.2");
  await fixtureDialog.getByRole("button", { name: "Change Fixtures", exact: true }).click();
  await fixtureDialog.getByText(/between 0 and 1/).waitFor();
  await typed.fill("0.9");
  await page.screenshot({ path: path.join(output, "hot-water-fixtures-user-defined.png") });
  await fixtureDialog.getByRole("button", { name: "Change Fixtures", exact: true }).click();
  await fixtureDialog.waitFor({ state: "hidden" });
  assert.deepEqual(await lastUpdate(), { id: DHW1,
    values: { fixture_effectiveness: "user_defined", fixture_effectiveness_value: 0.9 },
    expected_values: { fixture_effectiveness: "standard_flow" } });
  assert.equal(await effectiveness.inputValue(), "0.9");
  assert.equal(await effectiveness.evaluate(node => node.closest("td").classList.contains("mech-inactive")), false);
  await fixtures.scrollIntoViewIfNeeded();
  await page.screenshot({ path: path.join(output, "hot-water-fixtures.png") });
  await fixtures.selectOption("");
  await page.waitForFunction(() =>
    window.previewHost.mechanical.hotWater.systems[0].values.fixture_effectiveness === undefined);
  assert.deepEqual(await lastUpdate(), { id: DHW1,
    values: { fixture_effectiveness: null, fixture_effectiveness_value: null },
    expected_values: { fixture_effectiveness: "user_defined", fixture_effectiveness_value: 0.9 } });

  step("Serves on a System assigns on the hot water slot, and By hot water system colours from its header");
  await clickSettled(page, systemRow(DHW3).locator(".mech-serves-cell"));
  const hwPicker = page.getByRole("dialog", { name: "Zones served by DHW-3 Spare" });
  await hwPicker.locator(".mech-zone-row").filter({ hasText: "Classroom" }).locator("input").check();
  await hwPicker.getByRole("button", { name: "Assign 1 Zone", exact: true }).click();
  await hwPicker.waitFor({ state: "hidden" });
  assert.equal((await hotWater("serves")).zon_classroom, DHW3);
  assert.equal((await sent(PREFIX + "serves.assign")).pop().payload.params.slot, "hot_water_system_id");
  const hwServes = systems.locator("th.col-serves");
  await hwServes.hover();
  const byHotWater = hwServes.getByRole("button", { name: "Colour by Hot Water System", exact: true });
  await byHotWater.click();
  await page.waitForFunction(() =>
    window.previewHost.colourBy.mode === "ph_composer.mechanical.by_hot_water_system");
  await byHotWater.click();
  await page.waitForFunction(() => !window.previewHost.colourBy.mode);

  step("a System that Heaters and Tanks name offers no clearing on delete");
  await systems.getByRole("button", { name: "Delete DHW-1 Central", exact: true }).click();
  const removeSystem = page.getByRole("dialog", { name: /DHW-1 Central$/ });
  const choices = await removeSystem.getByRole("combobox").locator("option").evaluateAll(nodes =>
    nodes.map(node => node.value));
  assert.ok(choices.indexOf("__clear__") < 0, "Heaters and Tanks need a System");
  await removeSystem.getByRole("button", { name: "Cancel", exact: true }).click();
  await removeSystem.waitFor({ state: "hidden" });

  step("Hot Water › Heaters: only the Type's efficiency cells are live; a Type change asks for its values");
  await pills.getByRole("button", { name: "Heaters" }).click();
  const heaters = pane.locator(".mech-hot-water-heaters");
  const heaterRow = id => heaters.locator(`[data-row-key='${id}']`);
  const HPWH1 = "hwh_Aa11Bb22Cc33";
  await heaterRow(HPWH1).waitFor();
  const inactive = heaterRow(HPWH1).locator("[data-record-field='cop_1']");
  assert.equal(await inactive.inputValue(), "");
  assert.equal(await inactive.getAttribute("placeholder"), "—");
  assert.equal(await inactive.evaluate(node => node.readOnly), true, "a value its Type does not take is read only");
  assert.equal(await heaterRow(HPWH1).locator("[data-record-field='annual_energy_factor']").inputValue(), "3.75");
  assert.equal(await heaterRow(HPWH1).locator("[data-record-field='percent_coverage']").inputValue(), "85",
    "coverage reads as a percentage");
  await page.screenshot({ path: path.join(output, "hot-water-heaters.png") });
  await heaterRow(HPWH1).locator(".col-variant select").selectOption("heat_pump_annual");
  const typeDialog = page.getByRole("dialog", { name: "Change HPWH-1 to Heat pump · annual" });
  await typeDialog.getByText("Removes its Energy factor.").waitFor();
  await typeDialog.getByRole("textbox", { name: "Performance ratio" }).fill("2.8");
  await page.screenshot({ path: path.join(output, "heater-type-change.png") });
  await typeDialog.getByRole("button", { name: "Change Type", exact: true }).click();
  await typeDialog.waitFor({ state: "hidden" });
  const changed = (await hotWater("heaters")).filter(row => row.id === HPWH1)[0].values;
  assert.equal(changed.variant, "heat_pump_annual");
  assert.equal(changed.total_system_perf_ratio, 2.8);
  assert.equal(changed.annual_energy_factor, undefined, "the old Type's value went with it");
  assert.match(await heaterRow(HPWH1).locator(".col-annual_energy_factor").getAttribute("class"), /mech-inactive/);

  step("Hot Water › Heaters: an electric heater's Rating asks for its EF or UEF, and other Types take none");
  const EWH1 = "hwh_Dd44Ee55Ff66";
  const rating = id => heaterRow(id).locator("td.col-efficiency_rating");
  const ratedCell = heaterRow(EWH1).locator("td.col-efficiency_rating_value");
  const ratedInput = ratedCell.locator("[data-record-field='efficiency_rating_value']");
  const heaterUpdate = async () => (await sent(PREFIX + "hot_water_heaters.update")).pop().payload.params;
  assert.deepEqual([await rating(HPWH1).textContent(), await rating(HPWH1).getAttribute("data-tooltip")],
    ["—", "Heat pump · annual takes no Rating."]);
  assert.equal(await rating(EWH1).locator("select option:checked").textContent(), "None");
  assert.equal(await ratedInput.evaluate(node => node.readOnly), true);
  await rating(EWH1).locator("select").selectOption("uef_tank");
  const ratingDialog = page.getByRole("dialog", { name: "Change EWH-1 to UEF, tank" });
  const typedRating = ratingDialog.getByRole("textbox", { name: "EF or UEF" });
  await typedRating.fill("3.5");
  await ratingDialog.getByRole("button", { name: "Change Rating", exact: true }).click();
  await ratingDialog.getByText(/between 0 and 1/).waitFor();
  await typedRating.fill("0.93");
  await page.screenshot({ path: path.join(output, "hot-water-heater-rating-form.png") });
  await typedRating.press("Enter");
  await ratingDialog.waitFor({ state: "hidden" });
  assert.deepEqual(await heaterUpdate(), { id: EWH1,
    values: { efficiency_rating: "uef_tank", efficiency_rating_value: 0.93 },
    expected_values: { efficiency_rating: null } });
  assert.equal(await ratedInput.inputValue(), "0.93");
  assert.match(await ratedCell.getAttribute("data-tooltip"), /^Exports a performance ratio of 1\.052, from an EF of 0\.95\.$/);
  await ratedCell.hover();
  await page.screenshot({ path: path.join(output, "hot-water-heater-rating.png") });
  await rating(EWH1).locator("select").selectOption("ef");
  const toEf = page.getByRole("dialog", { name: "Change EWH-1 to EF" });
  await toEf.getByRole("textbox", { name: "EF or UEF" }).fill("0.9");
  await page.evaluate(id => { window.previewHost.mechanical.hotWater.heaters
    .find(row => row.id === id).values.efficiency_rating_value = 0.94; }, EWH1);
  await toEf.getByRole("button", { name: "Change Rating", exact: true }).click();
  await toEf.getByText(/Hot Water Heater changed/).waitFor();
  assert.deepEqual((await heaterUpdate()).expected_values,
    { efficiency_rating: "uef_tank", efficiency_rating_value: 0.93 }, "a number changed meanwhile is not overwritten");
  await page.keyboard.press("Escape");
  await toEf.waitFor({ state: "hidden" });
  assert.equal(await ratedInput.inputValue(), "0.94");
  await heaterRow(EWH1).locator(".col-variant select").selectOption("heat_pump_inside");
  const toHeatPump = page.getByRole("dialog", { name: "Change EWH-1 to Heat pump · inside" });
  await toHeatPump.getByText("Removes its Rating, EF or UEF.").waitFor();
  await page.keyboard.press("Escape");
  await toHeatPump.waitFor({ state: "hidden" });
  await rating(EWH1).locator("select").selectOption("");
  await page.waitForFunction(id => window.previewHost.mechanical.hotWater.heaters
    .find(row => row.id === id).values.efficiency_rating === undefined, EWH1);
  assert.deepEqual(await heaterUpdate(), { id: EWH1,
    values: { efficiency_rating: null, efficiency_rating_value: null },
    expected_values: { efficiency_rating: "uef_tank", efficiency_rating_value: 0.94 } });

  step("Hot Water › Heaters: create a linked annual draft and complete its performance ratio");
  await pane.getByRole("button", { name: "+ New Hot Water Heater", exact: true }).click();
  const newAnnualHeater = page.getByRole("dialog", { name: "New Hot Water Heater" });
  await newAnnualHeater.getByRole("textbox", { name: "Tag" }).fill("Annual draft");
  await newAnnualHeater.getByRole("combobox", { name: "Hot Water System" }).selectOption("hws_Aa11Bb22Cc33");
  const newType = newAnnualHeater.getByRole("combobox", { name: "Type" });
  assert.equal(await newType.inputValue(), "electric");
  await newType.selectOption("heat_pump_annual");
  await newAnnualHeater.getByRole("button", { name: "Create Hot Water Heater", exact: true }).click();
  await newAnnualHeater.waitFor({ state: "hidden" });
  const draft = (await hotWater("heaters")).find(row => row.values.name === "Annual draft");
  assert.deepEqual(await sent(PREFIX + "hot_water_heaters.create").then(messages => messages.at(-1).payload.params),
    { values: { name: "Annual draft", hot_water_system_id: "hws_Aa11Bb22Cc33", variant: "heat_pump_annual" } });
  const ratioCell = heaterRow(draft.id).locator("td.col-total_system_perf_ratio");
  const ratio = ratioCell.locator("[data-record-field='total_system_perf_ratio']");
  assert.match(await ratioCell.getAttribute("class"), /mech-missing/);
  assert.match(await ratioCell.getAttribute("data-tooltip"), /Enter the performance ratio/);
  assert.equal(await ratio.inputValue(), "");
  await page.screenshot({ path: path.join(output, "hot-water-annual-draft.png") });
  await ratio.dblclick();
  assert.equal(await ratio.evaluate(node => node.readOnly), false);
  await ratio.fill("2.5");
  await ratio.press("Enter");
  await page.waitForFunction(id => window.previewHost.mechanical.hotWater.heaters
    .find(row => row.id === id).values.total_system_perf_ratio === 2.5, draft.id);
  await heaterRow(draft.id).locator("td.col-total_system_perf_ratio:not(.mech-missing)").waitFor();

  step("Hot Water › Tanks: litres in US gallons under IP, the export slot from Role, New Tank with its System");
  await pills.getByRole("button", { name: "Tanks" }).click();
  const tanks = pane.locator(".mech-hot-water-tanks");
  const tankRow = id => tanks.locator(`[data-row-key='${id}']`);
  const T3 = "hwt_Gg77Hh88Ii99";
  await tankRow(T3).waitFor();
  assert.equal(await tankRow(T3).locator(".col-slot").textContent(), "No slot left");
  await page.getByRole("button", { name: "Set display units to IP", exact: true }).click();
  assert.equal(await tankRow("hwt_Aa11Bb22Cc33").locator("[data-record-field='storage_capacity_l']").inputValue(),
    "118.9");
  assert.match(await tanks.locator("th.col-storage_capacity_l").textContent(), /gal/);
  await page.screenshot({ path: path.join(output, "hot-water-tanks-ip.png") });
  await page.getByRole("button", { name: "Set display units to SI", exact: true }).click();
  await tankRow(T3).locator("[data-record-field='role']").selectOption("solar");
  await page.waitForFunction(id => window.previewHost.mechanical.hotWater.tanks.filter(r => r.id === id)[0]
    .values.role === "solar", T3);
  await tankRow(T3).locator(".col-slot").getByText("Solar tank").waitFor();
  await pane.getByRole("button", { name: "+ New Hot Water Tank", exact: true }).click();
  const newTank = page.getByRole("dialog", { name: "New Hot Water Tank" });
  await newTank.getByRole("textbox", { name: "Tag", exact: true }).fill("T-4");
  await newTank.getByRole("combobox", { name: "Hot Water System" }).selectOption("hws_Dd44Ee55Ff66");
  await newTank.getByRole("button", { name: "Create Hot Water Tank", exact: true }).click();
  await newTank.waitFor({ state: "hidden" });
  assert.equal((await hotWater("tanks")).filter(row => row.values.name === "T-4")[0].values.hot_water_system_id,
    "hws_Dd44Ee55Ff66");

  step("each Hot Water table fits the panel's sizes");
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    for (const pill of ["Systems", "Heaters", "Tanks"]) {
      await pills.getByRole("button", { name: pill }).click();
      assert.equal((await paneFacts(page, { floating: [], header: null })).sideways, false,
        `Hot Water ${pill} does not scroll sideways at ${width} x ${height}`);
      await page.screenshot({ path: path.join(output, `hot-water-${pill.toLowerCase()}-${width}x${height}.png`) });
    }
  }

  step("Heat Pumps › Equipment · Outdoor: capacities in kBtu/h under IP, a rating mode in place, a lacking value amber");
  await setPanelSize(page, 1280, 800);
  await pane.getByRole("tab", { name: "Heat Pumps" }).click();
  const hpPills = pane.getByRole("group", { name: "Heat Pumps tables" });
  assert.deepEqual(await hpPills.locator("button").allTextContents(), ["Equipment · Outdoor", "Equipment · Indoor",
    "Units · Outdoor", "Units · Indoor", "Blended result"]);
  const outdoor = pane.locator(".mech-heat-pump-outdoor");
  const outdoorRow = id => outdoor.locator(`[data-row-key='${id}']`);
  const ODU_A = "hpo_Aa11Bb22Cc33", ODU_B = "hpo_Dd44Ee55Ff66", ODU_D = "hpo_Jj00Kk11Ll22";
  const heatPumps = key => host(`window.previewHost.mechanical.heatPumps[${JSON.stringify(key)}]`);
  await outdoorRow(ODU_A).waitFor();
  assert.equal(await outdoorRow(ODU_A).locator("[data-record-field='heating_cap_17f_kw']").inputValue(), "6.4");
  assert.match(await outdoorRow(ODU_B).locator(".col-cop_17f").getAttribute("class"), /mech-inactive/,
    "an HSPF2 model reads no COP");
  assert.match(await outdoorRow(ODU_D).locator(".col-heating_cap_17f_kw").getAttribute("class"), /mech-missing/);
  await page.screenshot({ path: path.join(output, "heat-pumps-outdoor.png") });
  await page.getByRole("button", { name: "Set display units to IP", exact: true }).click();
  assert.equal(await outdoorRow(ODU_A).locator("[data-record-field='heating_cap_17f_kw']").inputValue(), "21.8");
  assert.match(await outdoor.locator("th.col-heating_cap_17f_kw").textContent(), /kBtu\/h/);
  await page.screenshot({ path: path.join(output, "heat-pumps-outdoor-ip.png") });
  await page.getByRole("button", { name: "Set display units to SI", exact: true }).click();
  await outdoorRow(ODU_A).locator(".col-cooling_data select").selectOption("ieer");
  await page.waitForFunction(id => window.previewHost.mechanical.heatPumps.outdoor_equipment.filter(r => r.id === id)[0]
    .values.cooling_rating_mode === "ieer", ODU_A);
  assert.deepEqual((await sent(PREFIX + "heat_pumps.outdoor_equipment.update")).pop().payload.params.values,
    { cooling_rating_mode: "ieer" });
  assert.match(await outdoorRow(ODU_A).locator(".col-ieer").getAttribute("class"), /mech-missing/,
    "IEER is now read, and lacking");

  step("Units · Indoor: grouped by outdoor unit, Serves keeps a Zone's other indoor units");
  await hpPills.getByRole("button", { name: "Units · Indoor" }).click();
  const indoor = pane.locator(".mech-heat-pump-indoor-units");
  const indoorRow = id => indoor.locator(`[data-row-key='${id}']`);
  const HP32 = "hiu_Pp66Qq77Rr88";
  await indoorRow(HP32).waitFor();
  assert.ok((await indoor.locator("tr").allTextContents()).some(text => /HP-1 · ODU-A/.test(text)),
    "the units sit under their outdoor unit");
  assert.match(await indoor.locator("xpath=..").locator(".mech-table-note").textContent(), /HP-3\.2 serves no Zone/);
  await page.screenshot({ path: path.join(output, "heat-pumps-units-indoor.png") });
  await clickSettled(page, indoorRow(HP32).locator(".mech-serves-cell"));
  const hpPicker = page.getByRole("dialog", { name: "Zones served by HP-3.2" });
  await hpPicker.locator(".mech-zone-row").filter({ hasText: "Apt 2" }).locator("input").check();
  assert.equal(await hpPicker.getByText("will be replaced").count(), 0, "a list slot replaces nothing");
  await hpPicker.getByRole("button", { name: "Assign 1 Zone", exact: true }).click();
  await hpPicker.waitFor({ state: "hidden" });
  assert.deepEqual((await heatPumps("serves")).zon_apt2, ["hiu_Dd44Ee55Ff66", HP32]);
  await clickSettled(page, indoorRow(HP32).locator(".mech-serves-cell"));
  await hpPicker.locator(".mech-zone-row").filter({ hasText: "Apt 2" }).locator("input").uncheck();
  await hpPicker.getByRole("button", { name: "Clear 1 Zone", exact: true }).click();
  await hpPicker.waitFor({ state: "hidden" });
  const cleared = (await sent(PREFIX + "serves.clear")).pop().payload.params;
  assert.deepEqual([cleared.slot, cleared.item_id], ["hp_indoor_unit_ids", HP32]);
  assert.deepEqual((await heatPumps("serves")).zon_apt2, ["hiu_Dd44Ee55Ff66"]);
  await pane.getByRole("button", { name: "+ New Heat Pump Indoor Unit", exact: true }).click();
  const newUnit = page.getByRole("dialog", { name: "New Heat Pump Indoor Unit" });
  await newUnit.getByRole("textbox", { name: "Tag", exact: true }).fill("HP-3.3");
  await newUnit.getByRole("combobox", { name: "Indoor equipment" }).selectOption("hpi_Jj00Kk11Ll22");
  await newUnit.getByRole("combobox", { name: "Outdoor unit" }).selectOption("hou_Gg77Hh88Ii99");
  await newUnit.getByRole("button", { name: "Create Heat Pump Indoor Unit", exact: true }).click();
  await newUnit.waitFor({ state: "hidden" });
  assert.equal((await heatPumps("indoor_units")).filter(row => row.values.name === "HP-3.3")[0].values
    .outdoor_unit_id, "hou_Gg77Hh88Ii99");

  step("Blended result: each Segment in the estimator's sections, and the header copies the rows");
  await hpPills.getByRole("button", { name: "Blended result" }).click();
  const blocks = pane.locator(".mech-blend-segment");
  await blocks.first().waitFor();
  assert.deepEqual(await blocks.locator(".mech-blend-title").allTextContents(), ["Apartments", "House"]);
  assert.deepEqual(await blocks.first().locator(".mech-blend-section").allTextContents(), ["Inputs for Energy Model",
    "Climate Information", "Pumps or Fans", "Performance Data", "Weighted Value Calculations"]);
  assert.deepEqual(await blocks.locator(".mech-blend-lede").filter({ hasText: "Space heating" }).allTextContents(), [
    "Space heating: heat pump 70 % (automatic), electric heaters 30 %, 100 % in all. Set the heat pump's share in the " +
      "Building Segment's settings on the Zones tab.",
    "Space heating: heat pump 50 % (entered), electric heaters 0 %, 50 % in all. Set the heat pump's share in the " +
      "Building Segment's settings on the Zones tab."]);
  assert.deepEqual(await blocks.locator(".mech-blend-lede").filter({ hasText: "Dehumidification" }).allTextContents(), [
    "Dehumidification: on, COP 1.2 (Phius default). Set it in the same settings.",
    "Dehumidification: on, COP 1.5 (entered). Set it in the same settings."]);
  assert.deepEqual(await blocks.locator("tr").filter({ hasText: "Space Heating Coverage" }).locator("td.is-number")
    .allTextContents(), ["70 %", "50 %"]);
  await pane.locator(".mech-blend-note").filter({ hasText: "House has 50% of its space heating covered" }).waitFor();
  await page.screenshot({ path: path.join(output, "heat-pumps-blended.png"), fullPage: true });
  await pane.getByRole("button", { name: "Copy the blended result's rows for the Phius estimator" }).click();
  await page.getByText("Copied the blended result for the Phius estimator.").waitFor();

  step("each Heat Pumps pill fits the panel's sizes");
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    for (const pill of ["Equipment · Outdoor", "Equipment · Indoor", "Units · Outdoor", "Units · Indoor",
      "Blended result"]) {
      await hpPills.getByRole("button", { name: pill }).click();
      assert.equal((await paneFacts(page, { floating: [], header: null })).sideways, false,
        `Heat Pumps ${pill} does not scroll sideways at ${width} x ${height}`);
      const slug = pill.toLowerCase().replace(/[^a-z]+/g, "-");
      await page.screenshot({ path: path.join(output, `heat-pumps-${slug}-${width}x${height}.png`) });
    }
  }
  step("Electric Heating › Heaters: coverage in percent, Serves beside a Zone's others, New, delete with clearing");
  await setPanelSize(page, 1280, 800);
  await pane.getByRole("tab", { name: "Electric Heating" }).click();
  const ehPills = pane.getByRole("group", { name: "Electric Heating tables" });
  assert.deepEqual(await ehPills.locator("button").allTextContents(), ["Heaters"]);
  const ehTable = pane.locator(".mech-electric-heaters");
  const ehRow = id => ehTable.locator(`[data-row-key='${id}']`);
  const EH1 = "ehr_Aa11Bb22Cc33", EH3 = "ehr_Gg77Hh88Ii99";
  const electric = key => host(`window.previewHost.mechanical.electricHeaters[${JSON.stringify(key)}]`);
  await ehRow(EH1).waitFor();
  const ehCoverage = ehRow(EH1).locator("[data-record-field='percent_coverage']");
  assert.equal(await ehCoverage.inputValue(), "25", "coverage reads as a percentage");
  await ehCoverage.dblclick();
  await ehCoverage.fill("40");
  await ehCoverage.press("Enter");
  await page.waitForFunction(id => window.previewHost.mechanical.electricHeaters.heaters.filter(r => r.id === id)[0]
    .values.percent_coverage === 0.4, EH1);
  assert.deepEqual((await sent(PREFIX + "electric_heaters.update")).pop().payload.params,
    { id: EH1, values: { percent_coverage: 0.4 }, expected_values: { percent_coverage: 0.25 } });
  assert.match(await ehRow(EH3).locator(".mech-serves-cell").textContent(), /Serves no Zone/);
  await page.screenshot({ path: path.join(output, "electric-heaters.png") });
  await clickSettled(page, ehRow(EH3).locator(".mech-serves-cell"));
  const ehPicker = page.getByRole("dialog", { name: "Zones served by EH-3 Spare" });
  await ehPicker.locator(".mech-zone-row").filter({ hasText: "Apt 1" }).locator("input").check();
  assert.equal(await ehPicker.getByText("will be replaced").count(), 0, "a list slot replaces nothing");
  await ehPicker.getByRole("button", { name: "Assign 1 Zone", exact: true }).click();
  await ehPicker.waitFor({ state: "hidden" });
  assert.deepEqual((await electric("serves")).zon_apt1, [EH1, "ehr_Dd44Ee55Ff66", EH3]);
  const stale = await host(`window.previewHost.mechanicalAction({ name: "${PREFIX}serves.assign", params: {
    zones: [{ reference: window.previewHost.zones.filter(z => z.id === "zon_apt2")[0].reference,
      expected_values: { heater_ids: [] } }], slot: "heater_ids", item_id: "${EH3}" } }).code`);
  assert.equal(stale, "target.changed", "a stale heater list refuses");
  const staleOther = await host(`window.previewHost.mechanicalAction({ name: "${PREFIX}serves.assign", params: {
    zones: [{ reference: window.previewHost.zones.filter(z => z.id === "zon_apt2")[0].reference,
      expected_values: { heater_ids: ["${EH1}"], ventilator_id: "vnt_Gg77Hh88Ii99" } }], slot: "heater_ids",
    item_id: "${EH3}" } }).code`);
  assert.equal(staleOther, "target.changed", "a stale guard on another slot refuses too");
  assert.deepEqual((await electric("serves")).zon_apt2, [EH1], "and writes nothing");
  const apt2 = `window.previewHost.zones.filter(z => z.id === "zon_apt2")[0].reference`;
  const apt2Ventilator = await host("window.previewHost.mechanical.serves.zon_apt2 || null");
  const staleList = await host(`window.previewHost.mechanicalAction({ name: "${PREFIX}serves.clear", params: {
    zones: [{ reference: ${apt2}, expected_values: { ventilator_id: ${JSON.stringify(apt2Ventilator)}, heater_ids: [] } }],
    slot: "ventilator_id" } }).code`);
  assert.equal(staleList, "target.changed", "a single slot's write refuses a stale list guard, as the host does");
  assert.equal(await host("window.previewHost.mechanical.serves.zon_apt2 || null"), apt2Ventilator,
    "and clears nothing");
  await host(`window.previewHost.mechanicalAction({ name: "${PREFIX}serves.assign", params: {
    zones: [{ reference: window.previewHost.zones.filter(z => z.id === "zon_apt1")[0].reference,
      expected_values: {} }], slot: "heater_ids", item_id: "${EH1}" } }); window.previewHost.snapshot()`);
  assert.deepEqual((await electric("serves")).zon_apt1, [EH1, "ehr_Dd44Ee55Ff66", EH3],
    "assigning a heater a Zone already lists keeps its place");
  await pane.getByRole("button", { name: "+ New Electric Heater", exact: true }).click();
  const newHeater = page.getByRole("dialog", { name: "New Electric Heater" });
  await newHeater.getByRole("textbox", { name: "Tag", exact: true }).fill("EH-4");
  await newHeater.getByRole("button", { name: "Create Electric Heater", exact: true }).click();
  await newHeater.waitFor({ state: "hidden" });
  assert.equal((await electric("heaters")).filter(row => row.values.name === "EH-4")[0].values.percent_coverage, 1,
    "a new heater covers the whole load");
  await ehTable.getByRole("button", { name: "Delete EH-1", exact: true }).click();
  const ehDelete = page.getByRole("dialog", { name: /EH-1$/ });
  await ehDelete.getByRole("combobox").selectOption("__clear__");
  await ehDelete.getByRole("button", { name: /delete$/i }).click();
  await ehDelete.waitFor({ state: "hidden" });
  assert.equal((await sent(PREFIX + "electric_heaters.delete")).pop().payload.params.replacement_id, null);
  assert.deepEqual((await electric("serves")).zon_apt1, ["ehr_Dd44Ee55Ff66", EH3], "clearing takes it off its Zones");

  step("Electric Heating fits the panel's sizes");
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    assert.equal((await paneFacts(page, { floating: [], header: null })).sideways, false,
      `Electric Heating does not scroll sideways at ${width} x ${height}`);
    await page.screenshot({ path: path.join(output, `electric-heaters-${width}x${height}.png`) });
  }

  step("Pumps › Pumps: a type in place, the internal heat gains, Serves beside a Zone's others, New, delete");
  await setPanelSize(page, 1280, 800);
  await pane.getByRole("tab", { name: "Pumps", exact: true }).click();
  const pumpPills = pane.getByRole("group", { name: "Pumps tables", exact: true });
  assert.deepEqual(await pumpPills.locator("button").allTextContents(), ["Pumps"]);
  const pumpTable = pane.locator(".mech-pumps");
  const pumpRow = id => pumpTable.locator(`[data-row-key='${id}']`);
  const PHW = "pmp_Aa11Bb22Cc33", PHC = "pmp_Dd44Ee55Ff66", PSPARE = "pmp_Gg77Hh88Ii99";
  const pumps = key => host(`window.previewHost.mechanical.pumps[${JSON.stringify(key)}]`);
  const pumpValues = id => host(`window.previewHost.mechanical.pumps.pumps.filter(r => r.id === ${
    JSON.stringify(id)})[0].values`);
  await pumpRow(PHW).waitFor();
  assert.equal(await pumpRow(PHC).locator("[data-record-field='norm_energy_demand_w']").inputValue(), "40");
  await pumpRow(PHC).locator("[data-record-field='device_type']").selectOption("10");
  await page.waitForFunction(id => window.previewHost.mechanical.pumps.pumps.filter(r => r.id === id)[0]
    .values.device_type === 10, PHC);
  assert.deepEqual((await sent(PREFIX + "pumps.update")).pop().payload.params,
    { id: PHC, values: { device_type: 10 }, expected_values: { device_type: 4 } });
  await page.screenshot({ path: path.join(output, "pumps.png") });
  assert.equal(await pumpRow(PHW).getByRole("button", { name: /^Internal heat gains of P-HW/ })
    .getAttribute("aria-pressed"), "false", "both at their defaults");
  await pumpRow(PHW).hover();
  await clickSettled(page, pumpRow(PHW).getByRole("button", { name: /^Internal heat gains of P-HW/ }));
  const gains = page.getByRole("dialog", { name: "Internal heat gains of P-HW" });
  const profile = gains.getByRole("combobox", { name: "Usage profile" });
  assert.equal(await profile.inputValue(), "", "no profile chosen: it follows the type");
  assert.equal((await profile.locator("option").allTextContents())[0], "From type (None (hot water))");
  await profile.selectOption("1");
  await page.waitForFunction(id => window.previewHost.mechanical.pumps.pumps.filter(r => r.id === id)[0]
    .values.ihg_usage_profile === 1, PHW);
  await page.screenshot({ path: path.join(output, "pumps-internal-heat-gains.png") });
  await profile.selectOption("");
  await page.waitForFunction(id => window.previewHost.mechanical.pumps.pumps.filter(r => r.id === id)[0]
    .values.ihg_usage_profile === undefined, PHW);
  assert.deepEqual((await sent(PREFIX + "pumps.update")).pop().payload.params,
    { id: PHW, values: { ihg_usage_profile: null }, expected_values: { ihg_usage_profile: 1 } });
  await page.keyboard.press("Escape");
  await gains.waitFor({ state: "hidden" });
  await clickSettled(page, pumpRow(PSPARE).locator(".mech-serves-cell"));
  const pumpPicker = page.getByRole("dialog", { name: "Zones served by P-Spare" });
  await pumpPicker.locator(".mech-zone-row").filter({ hasText: "Apt 1" }).locator("input").check();
  assert.equal(await pumpPicker.getByText("will be replaced").count(), 0, "a list slot replaces nothing");
  await pumpPicker.getByRole("button", { name: "Assign 1 Zone", exact: true }).click();
  await pumpPicker.waitFor({ state: "hidden" });
  assert.deepEqual((await pumps("serves")).zon_apt1, [PHW, PHC, PSPARE]);
  await pane.getByRole("button", { name: "+ New Pump", exact: true }).click();
  const newPump = page.getByRole("dialog", { name: "New Pump" });
  await newPump.getByRole("textbox", { name: "Tag", exact: true }).fill("P-4");
  await newPump.getByRole("button", { name: "Create Pump", exact: true }).click();
  await newPump.waitFor({ state: "hidden" });
  const made = (await pumps("pumps")).filter(row => row.values.name === "P-4")[0].values;
  assert.deepEqual([made.device_type, made.norm_energy_demand_w], [6, 0], "a new pump circulates hot water at 0 W");
  await pumpTable.getByRole("button", { name: "Delete P-HW", exact: true }).click();
  const pumpDelete = page.getByRole("dialog", { name: /P-HW$/ });
  await pumpDelete.getByRole("combobox").selectOption("__clear__");
  await pumpDelete.getByRole("button", { name: /delete$/i }).click();
  await pumpDelete.waitFor({ state: "hidden" });
  assert.equal((await sent(PREFIX + "pumps.delete")).pop().payload.params.replacement_id, null);
  assert.deepEqual((await pumps("serves")).zon_apt1, [PHC, PSPARE], "clearing takes it off its Zones");
  assert.equal((await pumpValues(PHC)).device_type, 10);

  step("Pumps fits the panel's sizes");
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    assert.equal((await paneFacts(page, { floating: [], header: null })).sideways, false,
      `Pumps does not scroll sideways at ${width} x ${height}`);
    await page.screenshot({ path: path.join(output, `pumps-${width}x${height}.png`) });
  }

  step("Fans › Fans: a type in place, a blank Power, the electric values, Serves beside a Zone's others, New, delete");
  await setPanelSize(page, 1280, 800);
  await pane.getByRole("tab", { name: "Fans", exact: true }).click();
  const fanPills = pane.getByRole("group", { name: "Fans tables", exact: true });
  assert.deepEqual(await fanPills.locator("button").allTextContents(), ["Fans"]);
  const fanTable = pane.locator(".mech-fans");
  const fanRow = id => fanTable.locator(`[data-row-key='${id}']`);
  const FHOOD = "fan_Aa11Bb22Cc33", FDRYER = "fan_Dd44Ee55Ff66", FBATH = "fan_Gg77Hh88Ii99";
  const fans = key => host(`window.previewHost.mechanical.fans[${JSON.stringify(key)}]`);
  const fanValues = id => host(`window.previewHost.mechanical.fans.fans.filter(r => r.id === ${
    JSON.stringify(id)})[0].values`);
  await fanRow(FHOOD).waitFor();
  assert.equal(await fanRow(FHOOD).locator("[data-record-field='norm_energy_demand_w']").inputValue(), "120");
  assert.equal(await fanRow(FDRYER).locator("[data-record-field='norm_energy_demand_w']").inputValue(), "",
    "no Power reads blank");
  await fanRow(FDRYER).locator("[data-record-field='exhaust_type']").selectOption("user_defined");
  await page.waitForFunction(id => window.previewHost.mechanical.fans.fans.filter(r => r.id === id)[0]
    .values.exhaust_type === "user_defined", FDRYER);
  assert.deepEqual((await sent(PREFIX + "fans.update")).pop().payload.params,
    { id: FDRYER, values: { exhaust_type: "user_defined" }, expected_values: { exhaust_type: "dryer" } });
  const hoodPower = fanRow(FHOOD).locator("[data-record-field='norm_energy_demand_w']");
  await hoodPower.dblclick();
  await hoodPower.fill("");
  await hoodPower.press("Enter");
  await page.waitForFunction(id => window.previewHost.mechanical.fans.fans.filter(r => r.id === id)[0]
    .values.norm_energy_demand_w === undefined, FHOOD);
  assert.deepEqual((await sent(PREFIX + "fans.update")).pop().payload.params,
    { id: FHOOD, values: { norm_energy_demand_w: null }, expected_values: { norm_energy_demand_w: 120 } });
  await page.screenshot({ path: path.join(output, "fans.png") });
  assert.equal(await fanRow(FHOOD).getByRole("button", { name: /^Electric values of F-Hood/ })
    .getAttribute("aria-pressed"), "false", "both at their defaults");
  assert.equal(await fanRow(FBATH).getByRole("button", { name: /^Electric values of F-Bath/ })
    .getAttribute("aria-pressed"), "true", "outside the envelope, its operation named");
  await fanRow(FHOOD).hover();
  await clickSettled(page, fanRow(FHOOD).getByRole("button", { name: /^Electric values of F-Hood/ }));
  const fanElectric = page.getByRole("dialog", { name: "Electric values of F-Hood" });
  const operation = fanElectric.getByRole("textbox", { name: "Operation" });
  assert.equal(await operation.inputValue(), "", "no operation named: it follows the runtime");
  assert.equal(await operation.getAttribute("placeholder"), "From runtime (0.18 kh/yr)");
  await operation.fill("2.5");
  await operation.press("Enter");
  await page.waitForFunction(id => window.previewHost.mechanical.fans.fans.filter(r => r.id === id)[0]
    .values.annual_period_operation_khrs === 2.5, FHOOD);
  await fanElectric.getByRole("combobox", { name: "In conditioned space" }).selectOption("false");
  await page.waitForFunction(id => window.previewHost.mechanical.fans.fans.filter(r => r.id === id)[0]
    .values.in_conditioned_space === false, FHOOD);
  await page.screenshot({ path: path.join(output, "fans-electric-values.png") });
  await page.keyboard.press("Escape");
  await fanElectric.waitFor({ state: "hidden" });
  await clickSettled(page, fanRow(FBATH).locator(".mech-serves-cell"));
  const fanPicker = page.getByRole("dialog", { name: "Zones served by F-Bath" });
  await fanPicker.locator(".mech-zone-row").filter({ hasText: "Apt 1" }).locator("input").check();
  assert.equal(await fanPicker.getByText("will be replaced").count(), 0, "a list slot replaces nothing");
  await fanPicker.getByRole("button", { name: "Assign 1 Zone", exact: true }).click();
  await fanPicker.waitFor({ state: "hidden" });
  assert.deepEqual((await fans("serves")).zon_apt1, [FHOOD, FDRYER, FBATH]);
  await pane.getByRole("button", { name: "+ New Fan", exact: true }).click();
  const newFan = page.getByRole("dialog", { name: "New Fan" });
  await newFan.getByRole("textbox", { name: "Tag", exact: true }).fill("F-4");
  await newFan.getByRole("button", { name: "Create Fan", exact: true }).click();
  await newFan.waitFor({ state: "hidden" });
  const madeFan = (await fans("fans")).filter(row => row.values.name === "F-4")[0].values;
  assert.deepEqual([madeFan.exhaust_type, madeFan.norm_energy_demand_w], ["user_defined", undefined],
    "a new fan is a user-defined exhaust with no Power");
  await fanTable.getByRole("button", { name: "Delete F-Hood", exact: true }).click();
  const fanDelete = page.getByRole("dialog", { name: /F-Hood$/ });
  await fanDelete.getByRole("combobox").selectOption("__clear__");
  await fanDelete.getByRole("button", { name: /delete$/i }).click();
  await fanDelete.waitFor({ state: "hidden" });
  assert.equal((await sent(PREFIX + "fans.delete")).pop().payload.params.replacement_id, null);
  assert.deepEqual((await fans("serves")).zon_apt1, [FDRYER, FBATH], "clearing takes it off its Zones");
  assert.equal((await fanValues(FDRYER)).exhaust_type, "user_defined");

  step("Fans fits the panel's sizes");
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    assert.equal((await paneFacts(page, { floating: [], header: null })).sideways, false,
      `Fans does not scroll sideways at ${width} x ${height}`);
    await page.screenshot({ path: path.join(output, `fans-${width}x${height}.png`) });
  }
  return `mechanical browser checks passed; screenshots: ${output}`;
});
