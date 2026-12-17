/* Split walls at grade's dialog in the real panel with synthetic walls (features/zones/grade_split.js): opened from the
   Zones page header on the grade used last, the summary and the two lists, a surface taken from the selection, and
   nothing to change, in SI and IP units, under a light and a dark colour scheme, at every panel size. The preview
   host answers the grade reads with synthetic walls; the panel has no dark theme, so the dark captures show it keeps
   its light colours. The split itself, its Undo step and the line in the viewport are SketchUp acceptance gates. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { PANEL_SIZES, setPanelSize } = require("./support/pane_fit.cjs");
const { check } = require("./support/browser_evidence.cjs");
const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-grade-split-"));
fs.mkdirSync(output, { recursive: true });

async function open(page) {
  await page.getByRole("button", { name: "Split walls at grade", exact: true }).click();
  const dialog = page.getByRole("dialog", { name: "Split walls at grade", exact: true });
  await dialog.waitFor();
  return dialog;
}

async function close(dialog) {
  await dialog.press("Escape");
  await dialog.waitFor({ state: "hidden" });
}

/* The dialog fits the panel with nothing scrolling sideways and its footer in view, at every size, each captured. */
async function capture(page, dialog, label) {
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    const facts = await dialog.evaluate(node => {
      const box = node.getBoundingClientRect(), footer = node.querySelector(".phc-dialog-actions").getBoundingClientRect();
      return { sideways: node.scrollWidth > node.clientWidth, inView: footer.bottom <= window.innerHeight + 1 &&
        box.right <= window.innerWidth + 1 };
    });
    assert.deepEqual(facts, { sideways: false, inView: true }, `the dialog fits at ${width} x ${height} (${label})`);
    await dialog.screenshot({ path: path.join(output, `grade-split-${label}-${width}.png`) });
  }
  await setPanelSize(page, 1280, 800);
}

check({ name: "grade_split", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);
  await page.goto(`${BASE}?fixture=authoring`);
  await page.getByRole("heading", { name: "Zones", exact: true }).waitFor();

  step("the dialog opens on the height used last and reads the walls");
  let dialog = await open(page);
  await dialog.getByText("14 walls will be cut. 22 are wholly Ground. 61 are wholly Outdoors. 9 change boundary.",
    { exact: true }).waitFor();
  assert.equal(await dialog.getByRole("textbox", { name: "Grade height", exact: true }).inputValue(), "0.9");
  await dialog.getByText("Ground wall area 184.2 m².", { exact: true }).waitFor();
  await dialog.getByText("Living Zone", { exact: true }).waitFor();
  await dialog.getByText("Kitchen Zone", { exact: true }).waitFor();
  assert.equal(await dialog.getByRole("button", { name: "Split walls", exact: true }).isDisabled(), false);
  await capture(page, dialog, "height-si-light");
  await page.emulateMedia({ colorScheme: "dark" });
  const background = await dialog.evaluate(node => getComputedStyle(node).backgroundColor);
  await capture(page, dialog, "height-si-dark");
  await page.emulateMedia({ colorScheme: "light" });
  assert.equal(await dialog.evaluate(node => getComputedStyle(node).backgroundColor), background,
    "the panel has no dark theme: the dialog keeps its colours under a dark colour scheme");

  step("Drawn surface asks for a selection, and Use selection holds the surface by name");
  await dialog.getByRole("button", { name: "Drawn surface", exact: true }).click();
  await dialog.getByText("Select the grade surface in SketchUp, then Use selection.", { exact: true }).waitFor();
  await dialog.getByRole("button", { name: "Use selection", exact: true }).click();
  await dialog.getByText("Terrain", { exact: true }).waitFor();
  await dialog.getByText("Ground wall area 184.2 m².", { exact: true }).waitFor();
  assert.equal(await dialog.getByRole("button", { name: "Drawn surface", exact: true }).getAttribute("aria-pressed"),
    "true");
  await capture(page, dialog, "surface-si-light");
  await close(dialog);

  step("in IP units the height and the area show in feet, light and dark");
  await page.evaluate(() => { window.previewHost.preferences.unit_system = "IP"; window.previewHost.snapshot(); });
  dialog = await open(page);
  await dialog.getByText(/^Ground wall area 1,?98[23](\.\d+)? ft²\.$/).waitFor();
  assert.match(await dialog.getByRole("textbox", { name: "Grade height", exact: true }).inputValue(), /^2\.95/);
  await capture(page, dialog, "height-ip-light");
  await page.emulateMedia({ colorScheme: "dark" });
  await capture(page, dialog, "height-ip-dark");
  await page.emulateMedia({ colorScheme: "light" });
  await close(dialog);
  await page.evaluate(() => { window.previewHost.preferences.unit_system = "SI"; window.previewHost.snapshot(); });

  step("with nothing to change Split walls is disabled and says why");
  await page.evaluate(() => { window.previewHost.gradeNothing = true; });
  dialog = await open(page);
  await dialog.getByText("Every wall already matches this grade.", { exact: true }).first().waitFor();
  assert.equal(await dialog.getByRole("button", { name: "Split walls", exact: true }).isDisabled(), true);
  await dialog.getByRole("button", { name: "Why Split walls is unavailable", exact: true }).click();
  await capture(page, dialog, "nothing-si-light");
  await close(dialog);
  const hides = await page.evaluate(() => window.previewHost.sent.filter(message =>
    message.type === "view.invoke" && message.payload.name === "ph_composer.zones.grade.hide").length);
  assert.ok(hides >= 3, "every close clears the grade line");
  return `grade_split: ${fs.readdirSync(output).filter(name => name.endsWith(".png")).length} captures in ${output}`;
});
