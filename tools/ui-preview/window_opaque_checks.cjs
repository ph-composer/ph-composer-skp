"use strict";
/* Doors, through-wall equipment and opaque panels in the Window Types tab, on `?fixture=windowsopaque`: each card at
   the panel's sizes in SI and IP, a change of Export as and of the rated value, an invalid and a refused value, and the
   Schedule's area columns. Its Types are Ruby's own answers (tests/ruby/window_opaque_panel_test.rb). */
const assert = require("assert"), fs = require("fs"), os = require("os"), path = require("path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, paneFacts, settle } = require("./support/pane_fit.cjs");
const { answerNext } = require("./support/host_answers.cjs");
const port = process.env.UI_PREVIEW_PORT || "8765";
const directory = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-window-opaque-"));
const EXPORT = "ph_composer.windows.types.grid.set_element_export";
console.log("Evidence: " + directory);

async function open(newPage, width, height) {
  const page = await newPage({ viewport: { width, height }, colorScheme: "light" });
  await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=windowsopaque`);
  await page.locator("[data-tab=windows]").click();
  return { page, pane: page.locator("[data-pane=windows]") };
}
async function chooseType(page, pane, name) {
  const strip = pane.getByRole("button", { name: "Expand Window Types sidebar" });
  if (await strip.isVisible()) await strip.click();
  // The row's hover actions lie over its right end.
  await pane.locator(".window-type-list").getByRole("button", { name, exact: true }).click({ position: { x: 20, y: 8 } });
  await pane.locator(".window-title", { hasText: name }).waitFor();
  await page.mouse.move(0, 0);
  await settle(page);
}
const sent = page => page.evaluate(name => previewHost.sent.filter(message => message.type === "action.invoke" &&
  message.payload.name === name).map(message => message.payload.params), EXPORT);
const shownRows = card => card.locator(".window-element-row:not(.window-element-head)").evaluateAll(rows =>
  rows.filter(row => !row.hidden).map(row => row.querySelector(".window-element-label").textContent));

const SCENES = [["102 Entry door", 8], ["103 Service door", 6], ["105 Door, sidelight", 8],
  ["106 Glazed door", 8], ["201 Sheet metal panel", 8], ["302 Tested sleeve", 6]];

check({ name: "window_opaque", output: directory }, async ({ newPage, step }) => {
  for (const [width, height] of PANEL_SIZES) for (const system of ["SI", "IP"]) {
    step(`cards: ${width} x ${height}, ${system}`);
    const { page, pane } = await open(newPage, width, height);
    if (system === "IP") await page.getByText("IP", { exact: true }).click();
    for (const [name, count] of SCENES) {
      await chooseType(page, pane, name);
      const card = pane.locator(".window-card").first();
      assert.strictEqual((await shownRows(card)).length, count, `${name}'s rows`);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert(!facts.sideways, `${name} stays inside the pane at ${width}, ${system}`);
      assert.deepStrictEqual(await pane.locator(".window-heading").evaluate(heading => {
        const frame = heading.getBoundingClientRect();
        return Array.from(heading.querySelectorAll(".window-header-metric:not([hidden]) :is(small, strong)"))
          .filter(node => node.scrollWidth > node.clientWidth + 1 && getComputedStyle(node).display !== "inline" ||
            node.getBoundingClientRect().right > frame.right + 1).map(node => node.textContent);
      }), [], `${name}'s results fit the heading at ${width}, ${system}`);
      const stripes = await card.locator(".window-element-row:not(.window-element-head)").evaluateAll(rows => rows
        .filter(row => !row.hidden).map(row => getComputedStyle(row).backgroundColor !== "rgba(0, 0, 0, 0)" &&
          !row.classList.contains("is-incomplete")));
      stripes.forEach((striped, index) => assert(!(striped && stripes[index + 1]), `${name}'s stripes alternate`));
      await page.screenshot({ path: path.join(directory, `${name.slice(0, 3)}-${width}-${system}.png`) });
    }
    await pane.getByRole("tab", { name: "U-Values", exact: true }).click();
    assert.strictEqual(await pane.locator(".window-audit-list").evaluate(list => list.scrollWidth - list.clientWidth), 0,
      `the audit fits its list at ${width}`);
    await page.close();
  }

  step("Export as, then the rated value");
  const { page, pane } = await open(newPage, 1280, 1300);
  await chooseType(page, pane, "101 Door as a window");
  const card = pane.locator(".window-card").first();
  assert.deepStrictEqual((await shownRows(card)).slice(0, 2), ["Export as", "Panel"]);
  await card.getByRole("combobox", { name: "Export as for Door" }).selectOption({ label: "Opaque door" });
  const source = card.getByRole("combobox", { name: "U-value source for Door" });
  await source.selectOption({ label: "Rated" });
  const value = card.getByRole("textbox", { name: "Rated U-value for Door" });
  await value.waitFor();
  assert.deepStrictEqual(await shownRows(card),
    ["Export as", "U-value", "Top Edge", "Right Edge", "Bottom Edge", "Left Edge"]);
  await card.getByRole("img", { name: "Missing: U-value" }).waitFor();
  await value.fill("1.2");
  await value.press("Enter");
  await page.waitForFunction(() => previewHost.windows.types.records[0].values.elements[0].opaque.rated_u_w_m2k === 1.2);
  assert.deepStrictEqual((await sent(page)).map(({ export_as, u_source, rated_u_w_m2k }) =>
    [export_as, u_source, rated_u_w_m2k]), [["opaque_door", undefined, undefined], ["opaque_door", "rated", undefined],
    ["opaque_door", undefined, 1.2]]);
  await page.waitForFunction(() => document.activeElement.getAttribute("aria-label") === "Rated U-value for Door");

  step("a value past the limit holds the screen");
  await value.fill("9");
  await value.press("Enter");
  const message = card.getByRole("alert");
  await message.getByText("Enter a U-value above 0 and up to 5.5 W/(m² K).").waitFor();
  assert(await message.evaluate(node => {
    const box = node.getBoundingClientRect();
    return node.contains(document.elementFromPoint(box.left + 6, box.top + box.height / 2));
  }), "the message lies over the rows beneath");
  await page.screenshot({ path: path.join(directory, "rated-invalid.png") });
  await pane.getByRole("tab", { name: "Schedule", exact: true }).click();
  await page.getByText("Finish or cancel the rated U-value.").waitFor();
  assert.strictEqual(await value.isVisible(), true, "the tab stays while the value is unfinished");
  await page.getByRole("button", { name: "Cancel the U-value edit" }).filter({ hasText: "Cancel" }).click();
  assert.strictEqual(await value.inputValue(), "1.2");
  await page.getByText("Finish or cancel the rated U-value.").waitFor({ state: "hidden" });
  const before = (await sent(page)).length;
  await value.fill("1.6");
  await pane.getByRole("tab", { name: "Schedule", exact: true }).click();
  await page.getByRole("button", { name: "Cancel the U-value edit" }).filter({ hasText: "Cancel" }).click();
  assert.strictEqual(await value.inputValue(), "1.2");
  assert.strictEqual((await sent(page)).length, before, "the notice's Cancel does not send a valid value");
  await value.fill("9");
  await value.press("Enter");
  await page.getByRole("button", { name: "Assemblies", exact: true }).click();
  await page.getByText("Finish or cancel the rated U-value.").waitFor();
  await card.getByRole("button", { name: "Cancel the U-value edit" }).click();
  assert.strictEqual(await value.inputValue(), "1.2");

  step("a refused value stays to be corrected");
  await answerNext(page, EXPORT, { status: "refused", code: "target.changed", message: "The Window Type changed." });
  await value.fill("1.4");
  await value.blur();
  await message.getByText("The Window Type changed.").waitFor();
  assert.strictEqual(await value.inputValue(), "1.4");
  const attempts = (await sent(page)).length;
  await value.focus();
  await value.blur();
  assert.strictEqual((await sent(page)).length, attempts, "leaving a refused value does not send it again");
  await page.screenshot({ path: path.join(directory, "rated-refused.png") });
  await value.press("Enter");
  await page.waitForFunction(() => previewHost.windows.types.records[0].values.elements[0].opaque.rated_u_w_m2k === 1.4);

  step("equipment keeps the door's value");
  await card.getByRole("combobox", { name: "Export as for Door" }).selectOption({ label: "Through-wall equipment" });
  await page.waitForFunction(() => document.querySelector(".window-rated-value input").value === "2.839");
  assert.deepStrictEqual(await source.locator("option").allTextContents(), ["Rated"]);
  await card.getByRole("combobox", { name: "Export as for Door" }).selectOption({ label: "Opaque door" });
  await page.waitForFunction(() => document.querySelector(".window-rated-value input").value === "1.4");

  step("Schedule");
  await pane.getByRole("tab", { name: "Schedule", exact: true }).click();
  const unit = pane.locator("[data-row-key='[100,300]']");
  await unit.waitFor();
  assert.deepStrictEqual([await unit.locator(".col-opaque_area").textContent(),
    await unit.locator(".col-net_area").textContent()], ["2.38", "8.66"]);
  await page.screenshot({ path: path.join(directory, "schedule.png") });
  return "Evidence: " + directory;
});
