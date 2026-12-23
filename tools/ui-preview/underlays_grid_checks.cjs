/* The CAD Underlays dialog's Grid tab in the real panel with synthetic drawings (features/underlays/): the grid
   lines and height lines, an empty grid, a grid line typed and one picked in the Model, a taken label, Check drawings
   with each result on the Grid tab and the worst on each drawing's row, Check again after a grid change and after a
   drawing moved outside PH-Composer with its Locate disabled, a grid that cannot be read with Read again, and Locate
   cleared when the dialog closes. Each state is captured at every panel size under a light and a dark colour scheme;
   the panel has no dark theme, so the dark captures show it keeps its light colours. The preview host's stand-in
   (underlays_host.js) answers with a synthetic check; Ruby's sums are tests/ruby/underlay_grid_check_test.rb and the
   viewport lines are a SketchUp acceptance gate. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { PANEL_SIZES, setPanelSize } = require("./support/pane_fit.cjs");
const { check } = require("./support/browser_evidence.cjs");
const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-underlays-grid-"));
fs.mkdirSync(output, { recursive: true });

function dialogOf(page) { return page.locator(".phc-underlays-dialog"); }

/* The dialog fits the panel with nothing scrolling sideways and its footer in view, at every size, each captured in
   light and dark. */
async function capture(page, dialog, label) {
  for (const scheme of ["light", "dark"]) {
    await page.emulateMedia({ colorScheme: scheme });
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await dialog.evaluate(node => {
        const box = node.getBoundingClientRect();
        const footer = node.querySelector(".phc-underlays-footer .phc-dialog-actions").getBoundingClientRect();
        const body = node.querySelector(".phc-underlays-body");
        return { sideways: node.scrollWidth > node.clientWidth || body.scrollWidth > body.clientWidth,
          inView: footer.bottom <= window.innerHeight + 1 && box.right <= window.innerWidth + 1 && box.left >= -1 };
      });
      assert.deepEqual(facts, { sideways: false, inView: true }, `the dialog fits at ${width} x ${height} (${label})`);
      await dialog.screenshot({ path: path.join(output, `underlays-grid-${label}-${scheme}-${width}.png`) });
    }
  }
  await page.emulateMedia({ colorScheme: "light" });
  await setPanelSize(page, 1280, 800);
}

function sentNamed(page, name) {
  return page.evaluate(wanted => window.previewHost.sent.filter(message =>
    message.payload && message.payload.name === wanted).map(message => message.payload.params), name);
}

check({ name: "underlays-grid", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);
  await page.goto(`${BASE}?fixture=authoring`);
  await page.getByRole("heading", { name: "Zones", exact: true }).waitFor();

  step("the Grid tab lists the grid lines and height lines, and its footer holds Done alone");
  await page.getByRole("button", { name: "CAD underlays", exact: true }).click();
  const dialog = dialogOf(page);
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();
  await dialog.getByRole("tab", { name: "Grid", exact: true }).click();
  const grid = dialog.locator(".phc-underlays-grid");
  await grid.getByRole("list", { name: "Grid lines" }).waitFor();
  await grid.getByRole("list", { name: "Height lines" }).getByText("First floor", { exact: true }).waitFor();
  assert.deepEqual(await dialog.locator(".phc-underlays-footer button").allTextContents(), ["Done"]);
  await capture(page, dialog, "lines");
  await grid.locator(".phc-underlays-row").first().hover();
  await dialog.getByRole("button", { name: "Edit Grid line A", exact: true }).waitFor();
  await dialog.screenshot({ path: path.join(output, "underlays-grid-lines-hover-light-1280.png") });

  step("a grid line typed with the next free letter; a taken label holds Add and says why");
  await dialog.getByRole("button", { name: "Add grid line", exact: true }).click();
  await dialog.getByRole("heading", { name: "New grid line", exact: true }).waitFor();
  assert.equal(await dialog.getByRole("textbox", { name: "Label", exact: true }).inputValue(), "C");
  await capture(page, dialog, "step-empty");
  await dialog.getByRole("textbox", { name: "Label", exact: true }).fill("A");
  for (const [name, value] of [["X of point 1", "12"], ["Y of point 1", "0"], ["X of point 2", "12"],
    ["Y of point 2", "9"]]) {
    await dialog.getByRole("textbox", { name, exact: true }).fill(value);
  }
  assert.equal(await dialog.getByRole("button", { name: "Add grid line", exact: true }).isDisabled(), true);
  const why = dialog.getByRole("button", { name: "Why Add grid line is unavailable", exact: true });
  const reason = page.getByText("Another grid line is labelled A. Labels are used once.", { exact: true });
  await why.click();
  await reason.waitFor();
  await page.keyboard.press("Escape");
  await reason.waitFor({ state: "hidden" });
  assert.equal(await dialog.getByRole("heading", { name: "New grid line", exact: true }).isVisible(), true,
    "Escape closes the reason bubble first and leaves the step open");
  await why.click();
  await reason.waitFor();
  await capture(page, dialog, "step-taken");
  // The reason bubble floats over the page, outside the dialog's own box: the page shows it whole.
  for (const [width, height] of [[1280, 800], [360, 520]]) {
    await setPanelSize(page, width, height);
    if (!(await reason.isVisible())) await why.click();
    await reason.waitFor();
    const box = await reason.boundingBox();
    assert.ok(box && box.y >= 0 && box.y + box.height <= height && box.x >= 0 && box.x + box.width <= width,
      `the reason reads whole in the panel at ${width} x ${height}`);
    await page.screenshot({ path: path.join(output, `underlays-grid-step-taken-page-light-${width}.png`) });
  }
  await setPanelSize(page, 1280, 800);
  await dialog.getByRole("textbox", { name: "Label", exact: true }).click();
  await dialog.getByRole("textbox", { name: "Label", exact: true }).fill("C");
  await dialog.getByRole("button", { name: "Add grid line", exact: true }).click();
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();
  await page.getByText("Saved C.", { exact: true }).waitFor();
  await grid.getByText("C", { exact: true }).waitFor();

  step("a grid line picked in the Model takes its two points in plan");
  await dialog.getByRole("button", { name: "Edit Grid line C", exact: true }).click();
  // A value still being typed in X of point 1 gives way to the point picked.
  await dialog.getByRole("textbox", { name: "X of point 1", exact: true }).fill("14");
  await dialog.getByRole("button", { name: "Pick in the Model", exact: true }).click();
  await dialog.getByRole("button", { name: "Stop picking", exact: true }).waitFor();
  await page.waitForFunction(() => window.previewHost.underlays.tool.active);
  await page.evaluate(() => window.previewHost.underlays.pick([12.5, 0, 3.2]));
  await dialog.getByText("Pick point 2 in SketchUp. Point 1 is at 12.5 m, 0 m.", { exact: true }).waitFor();
  await capture(page, dialog, "step-picking");
  await page.evaluate(() => window.previewHost.underlays.pick([12.5, 9, 3.2]));
  await dialog.getByRole("button", { name: "Pick in the Model", exact: true }).waitFor();
  assert.equal(await dialog.getByRole("textbox", { name: "X of point 2", exact: true }).inputValue(), "12.5");
  assert.equal(await dialog.getByRole("textbox", { name: "X of point 1", exact: true }).inputValue(), "12.5",
    "the typed draft gave way to the point picked");
  await capture(page, dialog, "step-picked-over-draft");
  await dialog.getByRole("button", { name: "Save grid line", exact: true }).click();
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();
  const updates = await sentNamed(page, "ph_composer.underlays.grid.update");
  assert.deepEqual(updates[updates.length - 1].grid.lines[2], { label: "C", points_m: [[12.5, 0], [12.5, 9]] });

  step("points picked before a Model change ask for a fresh pick, and say why beside Save");
  await dialog.getByRole("button", { name: "Edit Grid line C", exact: true }).click();
  await dialog.getByRole("button", { name: "Pick in the Model", exact: true }).click();
  await page.waitForFunction(() => window.previewHost.underlays.tool.active);
  await page.evaluate(() => window.previewHost.underlays.pick([12.5, 0, 3.2]));
  await page.evaluate(() => window.previewHost.underlays.pick([12.5, 9, 3.2]));
  await dialog.getByRole("button", { name: "Pick in the Model", exact: true }).waitFor();
  await page.evaluate(() => window.previewHost.underlays.moveDrawing("und_Section00001"));
  const stalePick = page.getByText("The Model changed after the points were picked. Pick them again, or type them.",
    { exact: true });
  const whySave = dialog.getByRole("button", { name: "Why Save grid line is unavailable", exact: true });
  await whySave.waitFor();
  assert.equal(await dialog.getByRole("button", { name: "Save grid line", exact: true }).isDisabled(), true);
  for (const [width, height] of [[1280, 800], [360, 520]]) {
    await setPanelSize(page, width, height);
    if (!(await stalePick.isVisible())) await whySave.click();
    await stalePick.waitFor();
    const box = await stalePick.boundingBox();
    assert.ok(box && box.y >= 0 && box.y + box.height <= height && box.x >= 0 && box.x + box.width <= width,
      `the reason reads whole in the panel at ${width} x ${height}`);
    await page.screenshot({ path: path.join(output, `underlays-grid-step-stale-pick-page-light-${width}.png`) });
  }
  await setPanelSize(page, 1280, 800);
  if (await stalePick.isVisible()) await page.keyboard.press("Escape");
  await stalePick.waitFor({ state: "hidden" });
  const cancel = dialog.getByRole("button", { name: "Cancel", exact: true });
  if (await cancel.isVisible()) await cancel.click();
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();

  step("Check drawings shows every line on the Grid tab, and the worst on each drawing's row");
  await dialog.getByRole("button", { name: "Check drawings", exact: true }).click();
  await grid.getByRole("list", { name: "Lines checked on First floor" }).waitFor();
  await grid.getByText("Off by 24 mm", { exact: true }).waitFor();
  await grid.getByText("Agrees", { exact: true }).first().waitFor();
  await capture(page, dialog, "checked");
  await dialog.getByRole("tab", { name: "Drawings", exact: true }).click();
  const drawings = dialog.getByRole("list", { name: "Underlays" });
  await drawings.getByText("Grid line B off by 24 mm", { exact: true }).waitFor();
  await drawings.getByText("No line found for Grid line A", { exact: true }).waitFor();
  await capture(page, dialog, "rows-checked");

  step("Locate draws a checked line and its run; closing the dialog clears it");
  await dialog.getByRole("tab", { name: "Grid", exact: true }).click();
  await grid.getByRole("list", { name: "Lines checked on First floor" }).locator(".phc-underlays-row").nth(1).hover();
  await dialog.getByRole("button", { name: "Locate Grid line B on First floor", exact: true }).click();
  await page.waitForFunction(() => window.previewHost.underlays.located !== null);
  assert.deepEqual(await page.evaluate(() => window.previewHost.underlays.located.line_m),
    [[6, 0, 3.2], [6, 9, 3.2]]);
  await dialog.screenshot({ path: path.join(output, "underlays-grid-locate-hover-light-1280.png") });

  step("a grid change puts the check out of date: Check again, on the tab and on the rows");
  await dialog.getByRole("button", { name: "Remove Grid line C", exact: true }).click();
  await page.getByText("Removed Grid line C.", { exact: true }).waitFor();
  await grid.getByText("A drawing or the grid changed since. Check again.", { exact: true }).waitFor();
  await capture(page, dialog, "stale");
  await dialog.getByRole("tab", { name: "Drawings", exact: true }).click();
  await drawings.getByText("Check again", { exact: true }).first().waitFor();
  await dialog.getByRole("tab", { name: "Grid", exact: true }).click();
  await dialog.getByRole("button", { name: "Done", exact: true }).click();
  await dialog.waitFor({ state: "hidden" });
  await page.waitForFunction(() => window.previewHost.underlays.located === null);
  assert.equal((await sentNamed(page, "ph_composer.underlays.grid.clear_locate")).length, 1,
    "closing the dialog leaves nothing drawn in the viewport");

  step("a drawing moved outside PH-Composer puts its check out of date and its Locate out of reach");
  await page.getByRole("button", { name: "CAD underlays", exact: true }).click();
  await dialog.getByRole("tab", { name: "Grid", exact: true }).click();
  await dialog.getByRole("button", { name: "Check drawings", exact: true }).click();
  // The last check, from before the grid changed, stays listed as out of date until this one answers.
  await grid.getByText("A drawing or the grid changed since. Check again.", { exact: true })
    .waitFor({ state: "detached" });
  await grid.getByText("Off by 24 mm", { exact: true }).waitFor();
  const locateB = dialog.getByRole("button", { name: "Locate Grid line B on First floor", exact: true });
  assert.equal(await locateB.isDisabled(), false);
  await page.evaluate(() => window.previewHost.underlays.moveDrawing("und_Plan00000001"));
  await grid.getByText("A drawing or the grid changed since. Check again.", { exact: true }).waitFor();
  await page.waitForFunction(() => document.querySelector(
    "[aria-label='Locate Grid line B on First floor']").disabled);
  const locates = (await sentNamed(page, "ph_composer.underlays.grid.locate")).length;
  await locateB.click({ force: true });
  assert.equal((await sentNamed(page, "ph_composer.underlays.grid.locate")).length, locates,
    "a stale line is never drawn");
  await capture(page, dialog, "moved");

  step("a grid that cannot be read drops the last check and offers Read again");
  await page.evaluate(() => { window.previewHost.underlays.gridUnreadable = true; });
  await page.evaluate(() => window.previewHost.underlays.moveDrawing("und_South0000001"));
  await grid.getByText("Grid settings cannot be used: the stored grid is null.", { exact: true }).waitFor();
  assert.equal(await grid.getByText("Last check", { exact: true }).count(), 0);
  assert.equal(await dialog.getByRole("button", { name: "Check drawings", exact: true }).isDisabled(), true);
  assert.equal(await dialog.getByRole("button", { name: "Add grid line", exact: true }).isDisabled(), true);
  await capture(page, dialog, "unreadable");
  await page.evaluate(() => { window.previewHost.underlays.gridUnreadable = false; });
  await dialog.getByRole("button", { name: "Read again", exact: true }).click();
  await grid.getByRole("list", { name: "Grid lines" }).waitFor();
  await dialog.getByRole("button", { name: "Done", exact: true }).click();
  await dialog.waitFor({ state: "hidden" });

  step("an empty grid names the next step and says why Check drawings waits");
  await page.evaluate(() => { window.previewHost.underlays.grid = { lines: [], heights: [] }; });
  await page.getByRole("button", { name: "CAD underlays", exact: true }).click();
  await dialog.getByRole("tab", { name: "Grid", exact: true }).click();
  await dialog.getByText(/^No grid yet/).waitFor();
  assert.equal(await dialog.getByRole("button", { name: "Check drawings", exact: true }).isDisabled(), true);
  await capture(page, dialog, "empty");
  await dialog.press("Escape");
  await dialog.waitFor({ state: "hidden" });
  return `underlays-grid: ${fs.readdirSync(output).filter(name => name.endsWith(".png")).length} captures in ${output}`;
});
