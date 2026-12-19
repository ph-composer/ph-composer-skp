/* The CAD Underlays dialog's guards against stale writes and stale picks (features/underlays/), in the real panel with
   synthetic drawings: a placed row's point 2 miss in millimetres, a 2 mm miss in the Place step, a replacement pick
   holding Place until it ends and Stop picking giving the earlier points back, a value in a hidden field not holding
   Place back, a stop that names its run, and a drawing just imported and placed by another caller, whose Cancel
   then removes nothing. Each state is captured at every panel size under a light and a dark colour scheme. The
   preview host's stand-in (underlays_host.js) answers; picks and the other caller are driven through it. The point
   tool in the viewport and the host's stale refusals are SketchUp acceptance gates. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { PANEL_SIZES, setPanelSize } = require("./support/pane_fit.cjs");
const { check } = require("./support/browser_evidence.cjs");
const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "phc-underlays-review-"));
fs.mkdirSync(output, { recursive: true });

function dialogOf(page) { return page.locator(".phc-underlays-dialog"); }

async function openFromHeader(page) {
  await page.getByRole("button", { name: "CAD underlays", exact: true }).click();
  const dialog = dialogOf(page);
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();
  return dialog;
}

/* Clicks in SketchUp once the tool has the viewport, as the host answers the start on its next turn. */
async function pick(page, points) {
  await page.waitForFunction(() => window.previewHost.underlays.tool.active);
  for (const point of points) {
    await page.evaluate(value => window.previewHost.underlays.pick(value), point);
  }
}

function button(dialog, name) { return dialog.getByRole("button", { name, exact: true }); }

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
        return { sideways: node.scrollWidth > node.clientWidth, inView: footer.bottom <= window.innerHeight + 1 &&
          box.right <= window.innerWidth + 1 && box.left >= -1 };
      });
      assert.deepEqual(facts, { sideways: false, inView: true }, `the dialog fits at ${width} x ${height} (${label})`);
      await dialog.screenshot({ path: path.join(output, `underlays-review-${label}-${scheme}-${width}.png`) });
    }
  }
  await page.emulateMedia({ colorScheme: "light" });
  await setPanelSize(page, 1280, 800);
}

check({ name: "underlays_review", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);

  step("a placed row says how far point 2 landed, in millimetres");
  await page.goto(`${BASE}?fixture=authoring`);
  await page.getByRole("heading", { name: "Zones", exact: true }).waitFor();
  await page.evaluate(() => {
    window.previewHost.underlays.rows[0].placement.point_2_off_m = 0.002;
    window.previewHost.snapshot();
  });
  let dialog = await openFromHeader(page);
  await dialog.getByText("Point 2 off by 2 mm", { exact: true }).waitFor();
  await capture(page, dialog, "list-miss");

  step("in Place again a 2 mm miss reads in millimetres, not as 0 m");
  await button(dialog, "Place First floor again").click();
  await dialog.getByRole("heading", { name: "Place First floor", exact: true }).waitFor();
  await button(dialog, "Pick in the Model").click();
  await pick(page, [[0, 0, 3.2], [9.146, 0, 3.2]]);
  await dialog.getByText("Point 2 lands 2 mm from its target.", { exact: true }).waitFor();
  assert.equal(await button(dialog, "Place").isDisabled(), false);
  await capture(page, dialog, "step-miss");

  step("a replacement pick holds Place from its start, through point 1, until it ends");
  await button(dialog, "Pick on the drawing").click();
  await button(dialog, "Stop picking").waitFor();
  assert.equal(await button(dialog, "Place").isDisabled(), true, "the old fit goes as the pick starts");
  await pick(page, [[1, 1]]);
  assert.equal(await button(dialog, "Place").isDisabled(), true, "one new point does not bring the old pair back");
  await button(dialog, "Why Place is unavailable").waitFor();
  await capture(page, dialog, "step-repicking");

  step("Stop picking names its run and gives the earlier points back to the fit");
  await button(dialog, "Stop picking").click();
  await button(dialog, "Pick on the drawing").waitFor();
  await dialog.getByText("Point 2 lands 2 mm from its target.", { exact: true }).waitFor();
  assert.equal(await button(dialog, "Place").isDisabled(), false);
  assert.equal(await page.evaluate(() => window.previewHost.underlays.tool.active), false);
  await dialog.press("Escape");
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();

  step("a bad value in a field Match in the Model hides does not hold Place back");
  await button(dialog, "Place Section A").click();
  await dialog.getByRole("heading", { name: "Place Section A", exact: true }).waitFor();
  await button(dialog, "Pick on the drawing").click();
  await pick(page, [[0, 0], [9.144, 0]]);
  await button(dialog, "Type it").click();
  await dialog.getByRole("textbox", { name: "X of point 1", exact: true }).fill("abc");
  await button(dialog, "Match in the Model").click();
  await button(dialog, "Pick in the Model").click();
  await pick(page, [[0, 0, 3.2], [9.144, 0, 3.2]]);
  await dialog.getByText("1 to 1", { exact: true }).waitFor();
  assert.equal(await button(dialog, "Place").isDisabled(), false);
  await capture(page, dialog, "step-hidden-field");
  await dialog.press("Escape");
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();

  step("a drawing just imported and placed by another caller restarts the step, and its Cancel removes nothing");
  await button(dialog, "Import drawing…").click();
  await dialog.getByRole("heading", { name: "Place second-floor", exact: true }).waitFor();
  await button(dialog, "Cancel import").waitFor();
  await setPanelSize(page, 360, 520);
  await page.evaluate(() => {
    const host = window.previewHost, row = host.underlays.find("und_Second000001");
    row.placed = true;
    row.fit = { drawing_m: [[0, 0], [9.144, 0]], model_m: [[0, 0, 6.4], [9.144, 0, 6.4]], scale: 1 };
    row.placement = { height_m: 6.4, line_m: null, normal: null, point_2_off_m: null };
    host.revision += 1;
    host.snapshot();
  });
  const restart = dialog.getByText(
    "second-floor was placed by another change. The step starts again from where it stands now.", { exact: true });
  await restart.waitFor();
  await dialog.getByText("1 to 1", { exact: true }).waitFor();
  const shown = await restart.evaluate(node => {
    const box = node.getBoundingClientRect(), scroller = node.closest(".phc-underlays-body");
    const body = scroller.getBoundingClientRect();
    return box.top >= body.top - 1 && box.bottom <= body.bottom + 1;
  });
  assert.equal(shown, true, "the restart message is scrolled into view in a 360 x 520 panel");
  await setPanelSize(page, 1280, 800);
  assert.equal(await button(dialog, "Cancel import").count(), 0);
  assert.equal(await dialog.getByRole("textbox", { name: "Height", exact: true }).inputValue(), "6.4");
  await dialog.getByText("1 to 1", { exact: true }).waitFor();
  await capture(page, dialog, "step-placed-elsewhere");
  const rows = await page.evaluate(() => window.previewHost.underlays.rows.length);
  await button(dialog, "Cancel").click();
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();
  assert.equal(await page.evaluate(() => window.previewHost.underlays.rows.length), rows, "nothing was removed");
  await dialog.getByText("second-floor", { exact: true }).waitFor();

  return `underlays review: residuals, picks, hidden fields and stale cancels hold; captures in ${output}`;
});
