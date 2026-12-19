/* The CAD Underlays dialog in the real panel with synthetic drawings (features/underlays/): the Zones header icon,
   the Extensions-menu route (`panel.navigate` with `{ open: "underlays" }`) from another tab, the list, an empty
   Model, Import drawing… into the Place step, picks on the drawing and in the Model, the scale in words (a unit slip
   and an amber measured scale), a typed placement in feet and inches, Place, and Escape unwinding the tool, the step
   and the dialog. Each state is captured at every panel size under a light and a dark colour scheme; the panel has
   no dark theme, so the dark captures show it keeps its light colours. The preview host's stand-in
   (underlays_host.js) answers; picks are driven through it. The file picker, the import, the point tool in the
   viewport and the Undo steps are SketchUp acceptance gates. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { PANEL_SIZES, setPanelSize, paneFacts, assertPaneFits } = require("./support/pane_fit.cjs");
const { check } = require("./support/browser_evidence.cjs");
const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-underlays-"));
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
      await dialog.screenshot({ path: path.join(output, `underlays-${label}-${scheme}-${width}.png`) });
    }
  }
  await page.emulateMedia({ colorScheme: "light" });
  await setPanelSize(page, 1280, 800);
}

check({ name: "underlays", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);

  step("the Zones header carries the icon with no Zone in the Model");
  await page.goto(`${BASE}?fixture=parts`);
  await page.getByRole("heading", { name: "Zones", exact: true }).waitFor();
  await page.getByRole("button", { name: "CAD underlays", exact: true }).waitFor();

  await page.goto(`${BASE}?fixture=authoring`);
  await page.getByRole("heading", { name: "Zones", exact: true }).waitFor();

  step("the icon sits in the header toolbar beside Split walls at grade, at every panel size");
  const toolbar = page.locator(".phc-heading .phc-toolbar",
    { has: page.getByRole("button", { name: "CAD underlays" }) });
  const heading = toolbar.locator("xpath=ancestor::div[contains(@class, \"phc-heading\")][1]");
  for (const scheme of ["light", "dark"]) {
    await page.emulateMedia({ colorScheme: scheme });
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      assertPaneFits(await paneFacts(page, { floating: [".phc-heading .phc-toolbar"] }), "the Zones header",
        { inView: true });
      const boxes = await toolbar.evaluate(node => ["Split walls at grade", "CAD underlays"].map(name => {
        const box = node.querySelector(`button[aria-label="${name}"]`).getBoundingClientRect();
        return { top: Math.round(box.top), height: Math.round(box.height), width: Math.round(box.width) };
      }));
      assert.deepEqual(boxes[1], boxes[0] && { top: boxes[0].top, height: boxes[0].height, width: boxes[0].width },
        `the two header icons line up at ${width} x ${height}`);
      await heading.screenshot({ path: path.join(output, `underlays-header-${scheme}-${width}.png`) });
    }
  }
  await page.emulateMedia({ colorScheme: "light" });
  await setPanelSize(page, 1280, 800);

  step("the header icon opens the list: kind, height, facing, scale, Not placed, and a row it cannot read");
  let dialog = await openFromHeader(page);
  await dialog.getByRole("list", { name: "Underlays" }).getByText("First floor", { exact: true }).waitFor();
  await dialog.getByText("faces south", { exact: true }).waitFor();
  await dialog.getByText("Scale 12", { exact: true }).waitFor();
  await dialog.getByText("Not placed", { exact: true }).waitFor();
  await dialog.getByText("Its mark cannot be read; PH-Composer still passes it by.", { exact: true }).waitFor();
  const background = await dialog.evaluate(node => getComputedStyle(node).backgroundColor);
  await capture(page, dialog, "list");
  await page.emulateMedia({ colorScheme: "dark" });
  assert.equal(await dialog.evaluate(node => getComputedStyle(node).backgroundColor), background,
    "the panel has no dark theme: the dialog keeps its colours under a dark colour scheme");
  await page.emulateMedia({ colorScheme: "light" });
  await dialog.locator(".phc-underlays-row").nth(1).hover();
  await dialog.getByRole("button", { name: "Place South elevation again", exact: true }).waitFor();
  await dialog.screenshot({ path: path.join(output, "underlays-list-hover-light-1280.png") });
  await setPanelSize(page, 360, 520);
  await dialog.locator(".phc-underlays-row").nth(1).hover();
  await dialog.screenshot({ path: path.join(output, "underlays-list-hover-light-360.png") });
  await setPanelSize(page, 1280, 800);
  await dialog.getByRole("button", { name: "Show South elevation", exact: true }).click();
  await dialog.getByRole("button", { name: "Hide South elevation", exact: true }).waitFor();
  await dialog.press("Escape");
  await dialog.waitFor({ state: "hidden" });

  step("Extensions > PH-Composer > CAD Underlays… shows the Zones page from another tab and opens the dialog");
  await page.getByRole("button", { name: "Thermal Bridges", exact: true }).click();
  await page.evaluate(() => window.PhComposerUI.get("panel").receive({ type: "panel.navigate", payload: {
    session: window.previewHost.session, owner: "ph_composer.underlays", intent: { open: "underlays" } } }));
  dialog = dialogOf(page);
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();
  assert.equal(await page.locator("[data-pane='overview']").isVisible(), true, "the Zones page shows");

  step("Import drawing… opens the Place step, matched to the placed plan, at the height last used");
  await dialog.getByRole("button", { name: "Import drawing…", exact: true }).click();
  await dialog.getByRole("heading", { name: "Place second-floor", exact: true }).waitFor();
  assert.equal(await dialog.getByRole("button", { name: "Match in the Model", exact: true })
    .getAttribute("aria-pressed"), "true");
  assert.equal(await dialog.getByRole("textbox", { name: "Height", exact: true }).inputValue(), "3.2");
  await capture(page, dialog, "step-empty");

  step("two points on the drawing and two in the Model read as feet drawn and read as inches");
  await dialog.getByRole("button", { name: "Pick on the drawing", exact: true }).click();
  await dialog.getByRole("button", { name: "Stop picking", exact: true }).waitFor();
  await pick(page, [[0, 0], [0.762, 0]]);
  await dialog.getByRole("button", { name: "Pick in the Model", exact: true }).click();
  await pick(page, [[0, 0, 3.2], [9.144, 0, 3.2]]);
  await dialog.getByText("Drawn in feet, read as inches. Scale 12.", { exact: true }).waitFor();
  assert.equal(await dialog.getByRole("button", { name: "Place", exact: true }).isDisabled(), false);
  await capture(page, dialog, "step-slip");

  step("points that do not give 1 or a unit slip show the measured scale in amber");
  await dialog.getByRole("button", { name: "Pick in the Model", exact: true }).click();
  await pick(page, [[0, 0, 3.2], [0.772, 0, 3.2]]);
  await dialog.getByText("This drawing is scaled by 1.013. Check the two points.", { exact: true }).waitFor();
  await capture(page, dialog, "step-scaled");

  step("typed in feet and inches, an elevation needs its angle before Place");
  await page.evaluate(() => { window.previewHost.preferences.unit_system = "IP"; window.previewHost.snapshot(); });
  await dialog.getByRole("button", { name: "Elevation or section", exact: true }).click();
  await dialog.getByRole("button", { name: "Type it", exact: true }).click();
  await dialog.getByRole("textbox", { name: "X of point 1", exact: true }).fill("0");
  await dialog.getByRole("textbox", { name: "Y of point 1", exact: true }).fill("0");
  await dialog.getByRole("textbox", { name: "Height", exact: true }).fill("10'6\"");
  await dialog.getByRole("textbox", { name: "Distance from 1 to 2", exact: true }).fill("2'6\"");
  assert.equal(await dialog.getByRole("button", { name: "Place", exact: true }).isDisabled(), true);
  await dialog.getByRole("button", { name: "Why Place is unavailable", exact: true }).waitFor();
  await dialog.getByRole("textbox", { name: "Angle from the red axis", exact: true }).fill("0");
  await dialog.getByText("1 to 1", { exact: true }).waitFor();
  await capture(page, dialog, "step-typed-ip");
  await page.evaluate(() => { window.previewHost.preferences.unit_system = "SI"; window.previewHost.snapshot(); });

  step("Place writes it and returns to the list");
  await dialog.getByRole("button", { name: "Place", exact: true }).click();
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();
  await page.getByText("Placed second-floor.", { exact: true }).waitFor();
  await dialog.getByText("second-floor", { exact: true }).waitFor();

  step("Escape stops a pick, then leaves Place again with the drawing kept, then closes the dialog");
  await dialog.getByRole("button", { name: "Place First floor again", exact: true }).click();
  await dialog.getByRole("heading", { name: "Place First floor", exact: true }).waitFor();
  await dialog.getByRole("button", { name: "Pick on the drawing", exact: true }).click();
  await dialog.getByRole("button", { name: "Stop picking", exact: true }).waitFor();
  await dialog.press("Escape");
  await dialog.getByRole("button", { name: "Pick on the drawing", exact: true }).waitFor();
  await dialog.press("Escape");
  await dialog.getByRole("heading", { name: "CAD underlays", exact: true }).waitFor();
  await dialog.getByRole("list", { name: "Underlays" }).getByText("First floor", { exact: true }).waitFor();
  await dialog.press("Escape");
  await dialog.waitFor({ state: "hidden" });
  const removes = await page.evaluate(() => window.previewHost.sent.filter(message =>
    message.payload && message.payload.name === "ph_composer.underlays.remove").length);
  assert.equal(removes, 0, "nothing removed a drawing");

  step("an empty Model names the next step");
  await page.evaluate(() => { window.previewHost.underlays.empty = true; });
  dialog = await openFromHeader(page);
  await dialog.getByText(/^No CAD drawing is in this Model yet/).waitFor();
  await capture(page, dialog, "empty");
  await dialog.press("Escape");
  return `underlays: ${fs.readdirSync(output).filter(name => name.endsWith(".png")).length} captures in ${output}`;
});
