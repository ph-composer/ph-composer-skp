/* The Split step of the CAD Underlays dialog in the real panel (features/underlays/split_step.view.js): from the
   Place step of a sheet just imported, views picked by two corners and named, one that holds no line, a pick in
   progress, Split and the rows it leaves. Each state is captured at every panel size. The preview host's stand-in
   (underlays_host.js) answers, and picks are driven through it. The box in the viewport and the split itself are
   SketchUp acceptance gates. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { PANEL_SIZES, setPanelSize } = require("./support/pane_fit.cjs");
const { check } = require("./support/browser_evidence.cjs");
const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "phc-underlays-split-"));
fs.mkdirSync(output, { recursive: true });

async function capture(page, dialog, label) {
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    const facts = await dialog.evaluate(node => {
      const box = node.getBoundingClientRect();
      const footer = node.querySelector(".phc-underlays-footer .phc-dialog-actions").getBoundingClientRect();
      const cut = Array.from(node.querySelectorAll(".phc-underlays-view")).filter(row =>
        row.scrollWidth > row.clientWidth).length;
      return { sideways: node.scrollWidth > node.clientWidth, cut, inView: footer.bottom <= window.innerHeight + 1 &&
        box.right <= window.innerWidth + 1 && box.left >= -1 };
    });
    assert.deepEqual(facts, { sideways: false, cut: 0, inView: true },
      `the dialog fits at ${width} x ${height} (${label})`);
    await dialog.screenshot({ path: path.join(output, `underlays-split-${label}-${width}.png`) });
  }
  await setPanelSize(page, 1280, 800);
}

async function pickView(page, dialog, label, points) {
  await dialog.getByRole("button", { name: label, exact: true }).click();
  await page.waitForFunction(() => window.previewHost.underlays.tool.active);
  for (const point of points) await page.evaluate(value => window.previewHost.underlays.pick(value), point);
}

check({ name: "underlays-split", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);
  await page.goto(`${BASE}?fixture=authoring`);
  await page.getByRole("button", { name: "CAD underlays", exact: true }).click();
  const dialog = page.locator(".phc-underlays-dialog");

  step("the Place step of a sheet just imported leads to the Split step");
  await dialog.getByRole("button", { name: "Import drawing…", exact: true }).click();
  await dialog.getByRole("heading", { name: "Place second-floor", exact: true }).waitFor();
  await capture(page, dialog, "place-step");
  await dialog.getByRole("button", { name: "Split into views…", exact: true }).click();
  await dialog.getByRole("heading", { name: "Split second-floor", exact: true }).waitFor();
  await dialog.getByRole("button", { name: "Why Split is unavailable", exact: true }).waitFor();
  await capture(page, dialog, "empty");

  step("a picked view takes the focus on its name, ready to type over");
  await pickView(page, dialog, "Pick a view", [[0, 0], [12, 9]]);
  const first = dialog.getByRole("textbox", { name: "Name of view 1", exact: true });
  await first.waitFor();
  assert.equal(await first.evaluate(node => node === document.activeElement && node.selectionEnd > 0), true);
  await page.keyboard.type("South elevation");
  assert.equal(await first.inputValue(), "South elevation");
  await dialog.getByText("1284 lines", { exact: true }).waitFor();

  step("a view with no line reads amber and holds Split");
  await pickView(page, dialog, "Pick another view", [[100, 0], [112, 9]]);
  await dialog.getByText("No line ends inside", { exact: true }).waitFor();
  assert.equal(await dialog.getByRole("button", { name: "Split into 2 views", exact: true }).isDisabled(), true);
  await capture(page, dialog, "no-line");
  await dialog.getByRole("button", { name: "Remove View 2", exact: true }).click();
  await pickView(page, dialog, "Pick another view", [[15, 0], [27, 9]]);
  await dialog.getByRole("textbox", { name: "Name of view 2", exact: true })
    .fill("North elevation with the service yard, bin store and plant enclosure");
  await capture(page, dialog, "two-views");

  step("a pick in progress says so and holds Split; Escape stops it and keeps the views");
  await dialog.getByRole("button", { name: "Pick another view", exact: true }).click();
  await dialog.getByRole("button", { name: "Stop picking", exact: true }).waitFor();
  await dialog.press("Escape");
  await dialog.getByRole("button", { name: "Pick another view", exact: true }).waitFor();
  assert.equal(await dialog.getByRole("list", { name: "Views" }).getByRole("listitem").count(), 2);

  step("Split writes once and lists each view as Not placed");
  await dialog.getByRole("button", { name: "Split into 2 views", exact: true }).click();
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();
  await page.getByText("Split second-floor into 2 views. Not in any view: 4 lines.", { exact: true }).waitFor();
  await dialog.getByText("South elevation", { exact: true }).last().waitFor();
  assert.equal(await dialog.getByText("second-floor", { exact: true }).count(), 0, "the sheet is replaced");
  await capture(page, dialog, "after");
  const splits = await page.evaluate(() => window.previewHost.sent.filter(message =>
    message.payload && message.payload.name === "ph_composer.underlays.split").length);
  assert.equal(splits, 1);
  return `underlays split: ${fs.readdirSync(output).filter(name => name.endsWith(".png")).length} captures in ${output}`;
});
