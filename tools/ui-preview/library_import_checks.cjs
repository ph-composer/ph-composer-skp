/* Import from library in a real browser, on the comparison Ruby writes (library_import_host.js): the review at the
   panel's sizes in SI and IP, a row that needs a choice, the differences in three columns, a refused import on its
   row, an edit and a reload while it is open, 300 rows, and the import itself. Native file pickers, Undo and the
   real writes are SketchUp's. The panel has one theme (`color-scheme: light` in base.css), so there is no dark run. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { answerNext } = require("./support/host_answers.cjs");
const { PANEL_SIZES } = require("./support/pane_fit.cjs");
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-import-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });

async function openPage(newPage, size) {
  const page = await newPage({ viewport: { width: size[0], height: size[1] } });
  await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=libraryimport`);
  await page.locator("[data-tab='library']").click();
  return page;
}

/* The review of the synthetic project, compared and ready to answer. */
async function openReview(page) {
  await page.getByRole("button", { name: "Import from library", exact: true }).click();
  const dialog = page.getByRole("dialog", { name: "Import from library", exact: true });
  await dialog.getByRole("button", { name: "Synthetic project", exact: true }).click();
  await dialog.getByText(/^\d+ records already match\./).waitFor();
  return dialog;
}

function choice(dialog, name) { return dialog.getByLabel(`What to do with ${name}`, { exact: true }); }
function row(dialog, name) {
  return dialog.locator(".library-import-row").filter({ has: dialog.page().getByText(name, { exact: true }) }).first();
}

/* Answers the three rows that have no default. */
async function decide(dialog) {
  await dialog.getByRole("button", { name: "Use all from library in Assemblies", exact: true }).click();
  await dialog.getByLabel("Which record here is Mineral wool", { exact: true }).selectOption({ index: 1 });
}

async function sent(page, name) {
  return page.evaluate(wanted => previewHost.sent.filter(item => item.payload && item.payload.name === wanted)
    .map(item => item.payload.params), name);
}

async function shot(page, name) {
  await page.screenshot({ path: path.join(output, `${name}.png`) });
}

/* The dialog keeps inside the window and scrolls down only; its footer stays in view. */
async function assertFits(page, dialog, label) {
  const facts = await dialog.evaluate((node) => {
    const box = node.getBoundingClientRect();
    const footer = node.querySelector(".phc-dialog-actions").getBoundingClientRect();
    const wide = Array.from(node.querySelectorAll(".library-import-line > *")).filter((part) => {
      const cell = part.getBoundingClientRect();
      return cell.width && (cell.right > box.right + 0.5 || cell.left < box.left - 0.5);
    }).length;
    // A value's lines end inside their column's padding, so two columns never run together.
    const spilled = Array.from(node.querySelectorAll(".library-import-lines")).filter((lines) => {
      const cell = lines.parentNode;
      const edge = cell.getBoundingClientRect().right - parseFloat(getComputedStyle(cell).paddingRight);
      return lines.getBoundingClientRect().right > edge + 0.5;
    }).length;
    return { inside: box.left >= 0 && box.right <= innerWidth && box.top >= 0 && box.bottom <= innerHeight,
      sideways: node.scrollWidth > node.clientWidth, footer: footer.bottom <= box.bottom + 0.5, wide,
      spilled };
  });
  assert.deepEqual(facts, { inside: true, sideways: false, footer: true, wide: 0, spilled: 0 }, label);
  assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true, label);
}

check({ name: "library_import_review", output }, async ({ newPage, step }) => {
  for (const size of PANEL_SIZES) {
    const label = size.join("x");
    step(`review ${label}`);
    const page = await openPage(newPage, size);
    const header = page.locator("[data-section='library'] .phc-heading");
    assert.equal(await header.evaluate(node => node.scrollWidth <= node.clientWidth), true, `header at ${label}`);
    const dialog = await openReview(page);
    await dialog.getByText("5 records already match. 1 will be linked.", { exact: true }).waitFor();
    await assertFits(page, dialog, `review at ${label}`);
    await shot(page, `library-import-review-${size[0]}`);
    assert.equal(await dialog.getByRole("button", { name: "Import", exact: true }).isDisabled(), true);
    await dialog.getByText("3 records still need a choice.", { exact: true }).waitFor();
    await choice(dialog, "Plywood").scrollIntoViewIfNeeded();
    await shot(page, `library-import-choices-${size[0]}`);

    step(`differences ${label}`);
    for (const name of ["Exterior wall", "Window A"]) {
      await dialog.getByRole("button", { name, exact: true }).click();
      await row(dialog, name).scrollIntoViewIfNeeded();
      await assertFits(page, dialog, `${name} open at ${label}`);
      await shot(page, `library-import-${name === "Window A" ? "window" : "wall"}-${size[0]}`);
    }
    await page.close();
  }
});

check({ name: "library_import_units", output }, async ({ newPage }) => {
  const page = await openPage(newPage, [1280, 800]);
  await page.locator("[data-unit-system='IP']").click();
  const dialog = await openReview(page);
  await dialog.getByRole("button", { name: "Plywood", exact: true }).click();
  await row(dialog, "Plywood").getByText("0.081 Btu/(h ft °F)", { exact: true }).first().waitFor();
  await dialog.getByRole("button", { name: "Exterior wall", exact: true }).click();
  await row(dialog, "Exterior wall").getByText("5.512 in", { exact: true }).first().waitFor();
  await assertFits(page, dialog, "IP");
  await shot(page, "library-import-ip-1280");
  await page.close();
});

check({ name: "library_import_refusal", output }, async ({ newPage, step }) => {
  for (const size of [[1280, 800], [420, 732]]) {
    step(`refused ${size[0]}`);
    const page = await openPage(newPage, size);
    const dialog = await openReview(page);
    await decide(dialog);
    const message = "The Type edit does not fit every Window host. Nothing was written.";
    const reference = { entity_path: [1, 2], instance_id: "unit-preview" };
    await answerNext(page, "ph_composer.library.import", { status: "refused", code: "window.overlap", message,
      detail: { item: { kind: "window_types", library_id: "synthetic.project", record_id: "window-a" },
        blocked_units: [{ reference, code: "window.overlap", message: "Overlaps another Window." }] } });
    await dialog.getByRole("button", { name: "Import", exact: true }).click();
    await row(dialog, "Window A").getByText(message, { exact: true }).waitFor();
    assert.equal(await page.getByText(message, { exact: true }).count(), 1, "the refusal is said once");
    await dialog.getByText("Nothing was imported. See Window A.", { exact: true }).waitFor();
    assert.equal(await row(dialog, "Window A").evaluate((node) => {
      const box = node.getBoundingClientRect(), dialog = node.closest("dialog");
      return box.top >= dialog.getBoundingClientRect().top &&
        box.bottom <= dialog.querySelector(".phc-dialog-actions").getBoundingClientRect().top;
    }), true, "the refused row is in view, clear of the footer");
    await assertFits(page, dialog, `refused at ${size[0]}`);
    await shot(page, `library-import-refused-${size[0]}`);
    await dialog.getByRole("button", { name: "Locate what stops Window A", exact: true }).click();
    assert.deepEqual(await sent(page, "ph_composer.windows.units.locate"), [{ units: [reference] }]);
    await choice(dialog, "Window A").selectOption("keep_local");
    assert.equal(await page.getByText(message, { exact: true }).isVisible(), false);
    await page.close();
  }
});

check({ name: "library_import_import", output }, async ({ newPage, step }) => {
  const page = await openPage(newPage, [1280, 800]);
  const dialog = await openReview(page);

  step("a choice keeps the focus");
  await choice(dialog, "Plywood").focus();
  await choice(dialog, "Plywood").selectOption("use_library");
  assert.equal(await choice(dialog, "Plywood").evaluate(node => document.activeElement === node), true);

  step("an edit in the Model and a reload elsewhere");
  await page.evaluate(() => previewHost.libraryImport.edit());
  await page.waitForFunction(() => previewHost.sent.filter(item => item.payload &&
    item.payload.name === "ph_composer.library.compare").length === 2);
  await page.evaluate(() => previewHost.libraryImport.reload());
  await page.waitForFunction(() => previewHost.sent.filter(item => item.payload &&
    item.payload.name === "ph_composer.library.compare").length === 3);
  await dialog.getByText("2 records still need a choice.", { exact: true }).waitFor();
  assert.equal(await choice(dialog, "Plywood").inputValue(), "use_library", "an answer that still fits is kept");

  step("import, then nothing is left to change");
  await decide(dialog);
  const installation = dialog.getByRole("checkbox", { name: "Set as the Model's default installation: Default" });
  assert.equal(await installation.isChecked(), true);
  await dialog.getByRole("button", { name: "Import", exact: true }).click();
  await dialog.waitFor({ state: "hidden" });
  await page.getByText(/^Added 5, updated 6, linked 1\.$/).waitFor();
  assert.equal((await sent(page, "ph_composer.library.import")).length, 1);
  await openReview(page);
  await dialog.getByText("Nothing is chosen to import.", { exact: true }).waitFor();
  assert.equal(await dialog.getByRole("checkbox", { name: /default installation/ }).count(), 0,
    "the Model's default is that product now");
  await page.keyboard.press("Escape");
  await dialog.waitFor({ state: "hidden" });

  step("the install depth mark");
  await page.getByRole("tab", { name: "Psi-Install Types", exact: true }).click();
  const depth = page.getByRole("button", { name: /^Default install depth: 0 m\. Window Types with no install depth/ });
  await depth.waitFor();
  assert.equal(await depth.locator(".window-default-mark").isVisible(), true);
  await shot(page, "library-install-depth-1280");
  await page.evaluate(() => {
    previewHost.windows.settings.default_install_depth_m = 0.1;
    previewHost.libraryImport.edit();
  });
  await page.getByRole("button", { name: "Default install depth: 0.1 m", exact: true }).waitFor();
  assert.equal(await page.locator(".window-default-mark").count(), 0);
  await page.close();
});

check({ name: "library_import_300_rows", output }, async ({ newPage }) => {
  const page = await openPage(newPage, [1280, 800]);
  await page.evaluate(() => {
    const rows = previewHost.libraryImport.rows;
    const template = rows.find(one => one.record_id === "roof");
    for (let index = 0; index < 300; index += 1) {
      rows.push(Object.assign({}, template, { record_id: `more-${index}`, display_label: `Assembly ${index}` }));
    }
  });
  const dialog = await openReview(page);
  assert.equal(await dialog.locator(".library-import-row").count(), 317);
  const milliseconds = await dialog.evaluate((node) => {
    const select = node.querySelector("[aria-label='What to do with Assembly 150']");
    const start = performance.now();
    select.value = "skip";
    select.dispatchEvent(new Event("change", { bubbles: true }));
    node.getBoundingClientRect();
    return performance.now() - start;
  });
  assert.ok(milliseconds < 200, `one answer among 300 rows took ${Math.round(milliseconds)} ms`);
  await assertFits(page, dialog, "300 rows");
  await page.close();
  return `Import from library: 300 rows answered in ${Math.round(milliseconds)} ms; evidence: ${output}`;
});
