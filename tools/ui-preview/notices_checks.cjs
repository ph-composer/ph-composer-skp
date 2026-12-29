/* Notices close on Escape, popovers and cell messages clear a table's overflow, tooltips keep one size and
   column-header icons line up (issue #367). A message inside an open dialog stays whole, on screen and clear of
   the footer (issue #1043). Layout claims, so they run in a browser. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, setPanelSize } = require("./support/pane_fit.cjs");
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "ph-composer-notices-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
const BASE = `http://127.0.0.1:${port}/tools/ui-preview/`;
fs.mkdirSync(output, { recursive: true });

/* Every corner and the middle of the box is the box, and nothing else, on screen. */
async function fullyVisible(locator, label) {
  const result = await locator.evaluate(node => {
    const box = node.getBoundingClientRect();
    const points = [[box.left + 6, box.top + 6], [box.right - 6, box.top + 6], [box.left + 6, box.bottom - 6],
      [box.right - 6, box.bottom - 6], [(box.left + box.right) / 2, (box.top + box.bottom) / 2]];
    return { inside: box.left >= 0 && box.top >= 0 && box.right <= innerWidth && box.bottom <= innerHeight,
      hits: points.map(point => node.contains(document.elementFromPoint(point[0], point[1]))) };
  });
  assert.equal(result.inside, true, `${label} is inside the viewport`);
  assert.deepEqual(result.hits, [true, true, true, true, true], `${label} is not covered`);
}

/* A dialog of each layout: one that scrolls whole, one that scrolls its body above a nested footer, one whose
   form scrolls with the footer inside it, and one whose footer is static. */
const DIALOGS = [
  { name: "New Material", fixture: "rich", open: async page => {
    await page.locator("[data-tab='library']").click();
    await page.getByRole("button", { name: /New Material/ }).filter({ visible: true }).first().click();
  } },
  { name: "CAD underlays", fixture: "authoring", open: page =>
    page.getByRole("button", { name: "CAD underlays", exact: true }).click() },
  { name: "Add device", fixture: "programs", open: async page => {
    await page.locator("[data-tab='programs']").click();
    await page.getByRole("tab", { name: "Equipment Sets" }).click();
    await page.locator(".pgm-add-device:visible:enabled").click();
  } },
  { name: "Manage Levels", fixture: "zoneoptions", open: async page => {
    await page.getByRole("button", { name: "Level column menu", exact: true }).click();
    await page.getByRole("button", { name: "Manage Levels…", exact: true }).click();
  } }
];

/* The panel's notice, then a request the host never answers. The recovery timer is the only one shortened. */
function raise(page, kind) {
  return page.evaluate(wanted => {
    const panel = PhComposerUI.get("panel"), request = PhComposerUI.get("request"), session = panel.state.session;
    if (wanted === "notice") {
      panel.receive({ type: "panel.notice", payload: { session, tone: "warning",
        message: "Split second-floor into 2 views. Not in any view: 4 lines." } });
      return;
    }
    const timer = window.setTimeout;
    window.setTimeout = (run, delay) => timer(run, delay === request.RECOVERY_MS ? 0 : delay);
    request.channel(session, () => {}, "unanswered").run("example.create", {});
    window.setTimeout = timer;
  }, kind);
}

/* The rectangles alone would pass a message pushed below the fold, so each must also be on screen. */
async function clearOfFooter(page, dialog, count, label) {
  const messages = dialog.locator(".phc-floating-notice:visible");
  assert.equal(await messages.count(), count, `${label}: ${count} shown`);
  for (const end of ["top", "bottom"]) {
    await dialog.evaluate((node, to) => { node.scrollTop = to === "top" ? 0 : node.scrollHeight; }, end);
    await setPanelSize(page, page.viewportSize().width, page.viewportSize().height);
    const footer = await dialog.locator(".phc-dialog-actions:visible").boundingBox();
    const button = await dialog.locator(".phc-dialog-actions:visible button").last().boundingBox();
    const gap = (await messages.first().boundingBox()).y - (button.y + button.height);
    assert.ok(gap <= 24.5, `${label}, scrolled to the ${end}: the buttons sit just above the message (${gap})`);
    const frame = await dialog.boundingBox();
    let above = footer.y + footer.height;
    for (let index = 0; index < count; index += 1) {
      const where = `${label}, message ${index + 1}, scrolled to the ${end}`;
      const box = await messages.nth(index).boundingBox();
      assert.ok(box.y >= above - 0.5, `${where} starts below what is above it (${box.y} against ${above})`);
      assert.ok(box.y + box.height <= frame.y + frame.height, `${where} ends inside the dialog`);
      await fullyVisible(messages.nth(index), where);
      above = box.y + box.height;
    }
  }
}

check({ name: "notices", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);
  const notice = page.locator("[data-notice-layer] .phc-floating-notice:not(.phc-recovery)");

  step("a warning closes on its close control and on Escape");
  await page.goto(`${BASE}?fixture=windows`);
  await page.locator("[data-tab='windows']").click();
  async function warn() {
    await page.evaluate(() => {
      const panel = PhComposerUI.get("panel");
      panel.receive({ type: "panel.notice", payload: { session: panel.state.session, tone: "warning",
        message: "Installation topology differs. Nothing was written." } });
    });
    await notice.waitFor();
  }
  await warn();
  await notice.getByRole("button", { name: "Dismiss message", exact: true }).click();
  await notice.waitFor({ state: "hidden" });
  await warn();
  await page.keyboard.press("Escape");
  await notice.waitFor({ state: "hidden" });

  step("the Used by popover clears the rows beneath it");
  await page.goto(`${BASE}?fixture=inventories`);
  await page.locator("[data-tab='library']").click();
  const library = page.locator("[data-section='library']");
  await library.locator("[data-material-use-count]").click();
  const used = library.getByRole("dialog", { name: "Used by Assemblies" });
  await used.waitFor();
  await fullyVisible(used, "the Used by popover");
  await page.screenshot({ path: path.join(output, "used-by.png") });
  await page.keyboard.press("Escape");

  step("a validation message on the last row clears the table's scroller");
  for (const size of [{ width: 1280, height: 800 }, { width: 420, height: 732 }]) {
    await page.setViewportSize(size);
    await page.goto(`${BASE}?fixture=windows`);
    await page.locator("[data-tab='library']").click();
    const pane = page.locator("[data-section='library']");
    await pane.getByRole("tab", { name: "Glazings", exact: true }).click();
    const table = pane.locator(".phc-table:visible");
    const field = table.locator("tbody tr").last().locator("td.col-g_value input");
    await field.click();
    await page.keyboard.type("37");
    await page.keyboard.press("Enter");
    const message = table.locator(".cell-error").filter({ hasText: /./ }).first();
    await message.waitFor({ state: "attached" });
    await field.focus();
    await fullyVisible(message, `the g-value message at ${size.width} wide`);
    await page.screenshot({ path: path.join(output, `cell-error-${size.width}.png`) });
    await page.keyboard.press("Escape");
  }

  step("a tooltip keeps one size however the pointer moves over its icon");
  // The table's help sits near the right edge, where a tooltip would otherwise shrink against the viewport.
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto(`${BASE}?fixture=inventories`);
  await page.locator("[data-tab='library']").click();
  const help = page.locator("[data-section='library'] .phc-grid-toolbar .phc-help:visible").first();
  const tip = page.getByRole("tooltip");
  await help.waitFor();
  // The last tooltip's position is still set when the next one is measured, so start from one at the far edge.
  await page.getByRole("button", { name: "Setup", exact: true }).hover();
  await tip.waitFor();
  const icon = await help.boundingBox();
  await page.mouse.move(icon.x + 2, icon.y + 2);
  await tip.waitFor();
  const first = await tip.boundingBox();
  await page.mouse.move(icon.x + icon.width / 2, icon.y + icon.height / 2);
  await page.mouse.move(icon.x + icon.width - 2, icon.y + icon.height - 2);
  const second = await tip.boundingBox();
  assert.deepEqual([second.width, second.height], [first.width, first.height], "the tooltip keeps one size");
  await page.mouse.move(0, 0);

  step("column-header icons line up whatever the column holds, with room under the label");
  await page.goto(`${BASE}?fixture=authoring`);
  const heading = page.locator(".phc-overview table.has-header-action-row").first();
  const layout = await heading.locator("th.has-header-actions:not([hidden])").evaluateAll(cells => cells.map(cell => {
    const band = cell.querySelector(".phc-header-actions");
    const action = Array.from(band.querySelectorAll("button")).find(node =>
      !node.closest(".phc-bubble") && node.getBoundingClientRect().width);
    const label = cell.querySelector(".phc-th-label");
    return { name: cell.textContent.trim(), inset: action.getBoundingClientRect().left - cell.getBoundingClientRect().left,
      gap: action.getBoundingClientRect().top - label.getBoundingClientRect().bottom };
  }));
  assert.ok(layout.length > 1, "several columns carry header actions");
  layout.forEach(item => {
    assert.ok(item.inset <= 12, `${item.name}: the first icon starts the band (${item.inset})`);
    assert.ok(item.gap >= 2, `${item.name}: the icon clears the label (${item.gap})`);
  });
  step("a message in a dialog is whole, on screen and clear of the footer");
  for (const { name, fixture, open } of DIALOGS) {
    for (const kinds of [["notice"], ["unanswered"], ["notice", "unanswered"]]) {
      await setPanelSize(page, 1280, 800);
      await page.goto(`${BASE}?fixture=${fixture}`);
      await open(page);
      const dialog = page.locator("dialog[open]");
      await dialog.waitFor();
      for (const kind of kinds) await raise(page, kind);
      await dialog.locator(".phc-floating-notice:visible").nth(kinds.length - 1).waitFor();
      for (const [width, height] of PANEL_SIZES) {
        await setPanelSize(page, width, height);
        const label = `${name}, ${kinds.join(" and ")} at ${width} x ${height}`;
        await clearOfFooter(page, dialog, kinds.length, label);
        await page.screenshot({ path: path.join(output,
          `dialog-${name.replace(/ /g, "-").toLowerCase()}-${kinds.join("-")}-${width}.png`) });
      }
    }
  }
  step("a warning follows the dialog on top as dialogs open and close");
  await setPanelSize(page, 1280, 800);
  await page.goto(`${BASE}?fixture=authoring`);
  const feedback = () => page.evaluate(() => PhComposerUI.get("panel").openFeedback());
  // Send feedback keeps one element, so once opened it comes before any dialog added later.
  await feedback();
  await page.locator(".phc-feedback-dialog[open]").press("Escape");
  await page.getByRole("button", { name: "CAD underlays", exact: true }).click();
  await page.locator(".phc-underlays-dialog[open]").waitFor();
  await raise(page, "notice");
  const warning = page.locator(".phc-floating-notice:not(.phc-recovery)");
  await fullyVisible(warning, "a warning in CAD underlays");
  await feedback();
  await fullyVisible(warning, "a warning once Send feedback opens on top");
  await page.locator(".phc-feedback-dialog[open]").press("Escape");
  await fullyVisible(warning, "a warning once Send feedback closes");
  await page.locator(".phc-underlays-dialog").getByRole("button", { name: "Done", exact: true }).click();
  await fullyVisible(warning, "a warning once every dialog closes");
  // Send feedback can open from SketchUp's menu, so a control of the warning may hold the focus as it opens.
  const dismiss = warning.getByRole("button", { name: "Dismiss message", exact: true });
  await dismiss.focus();
  await feedback();
  await page.locator(".phc-feedback-dialog[open]").press("Escape");
  assert.equal(await dismiss.evaluate(node => node === document.activeElement), true,
    "focus goes back to the warning's Dismiss button");
  return "notices: dismissal, popover, cell message, tooltip, header icons and messages in dialogs";
});
