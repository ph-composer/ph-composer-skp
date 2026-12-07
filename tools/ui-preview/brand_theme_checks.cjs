/* Rendered palette check: SketchUp grey checked rows, custom-painted green checkboxes
   (Chromium 88 safe), green menu checkmarks, and two-color keyboard focus on filled primary buttons. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");

const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "ph-composer-brand-theme-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });

check({ name: "brand_theme", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 900 } });
  page.setDefaultTimeout(5000);

  step("open authoring fixture and verify header mark, checked row + checkbox");
  await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=authoring`);
  const appMark = await page.locator(".phc-app-header .phc-app-mark").evaluate(node => {
    const cs = getComputedStyle(node);
    const box = node.getBoundingClientRect();
    const tabsBox = document.querySelector(".phc-tabs").getBoundingClientRect();
    return {
      width: box.width,
      height: box.height,
      leftOfTabs: box.right <= tabsBox.left + 0.5,
      bgImage: cs.backgroundImage
    };
  });
  assert.equal(appMark.width, 22, "header brand mark is 22px wide");
  assert.equal(appMark.height, 22, "header brand mark is 22px tall");
  assert.equal(appMark.leftOfTabs, true, "header brand mark sits left of the tab row");
  assert(appMark.bgImage.includes("brand/mark.svg"), "header brand mark loads brand/mark.svg");
  const row = page.locator(".phc-overview tbody tr:has(input[type='checkbox'].row-check)").first();
  const checkbox = row.locator("input[type='checkbox'].row-check");
  await row.hover();
  await checkbox.check();

  const rowBg = await row.locator("td.col-name").evaluate(node => getComputedStyle(node).backgroundColor);
  assert.equal(rowBg, "rgb(243, 243, 247)", "checked table row uses SketchUp grey #f3f3f7");

  const checkboxStyle = await checkbox.evaluate(node => {
    const cs = getComputedStyle(node);
    return { appearance: cs.appearance, bg: cs.backgroundColor, bgImage: cs.backgroundImage };
  });
  assert.equal(checkboxStyle.appearance, "none", "checkbox uses custom paint for Chromium 88");
  assert.equal(checkboxStyle.bg, "rgb(125, 148, 21)", "checked checkbox uses chosen green #7d9415");
  assert(checkboxStyle.bgImage.includes("data:image/svg+xml"), "checked checkbox draws white check glyph");

  step("verify menu checkmark uses chosen green");
  const columnsBtn = page.getByRole("button", { name: "Columns", exact: true });
  await columnsBtn.click();
  await page.locator(".phc-action-menu-item.phc-setting-choice").first().click();
  await columnsBtn.click();
  const pressedChoice = page.locator(".phc-action-menu-item.phc-setting-choice[aria-pressed='true']").first();
  await pressedChoice.waitFor();
  const markBg = await pressedChoice.evaluate(node => getComputedStyle(node, "::before").backgroundColor);
  assert.equal(markBg, "rgb(107, 128, 16)", "enabled menu choice checkmark uses --chosen-accent-dark #6b8010");
  await page.keyboard.press("Escape");

  step("verify keyboard focus on filled primary button has high-contrast two-color ring");
  await page.getByRole("button", { name: "Assemblies" }).click();
  const primary = page.locator(".phc-heading-actions button.primary:visible").first();
  await primary.waitFor();
  await primary.focus();
  await page.keyboard.press("Shift+Tab");
  await page.keyboard.press("Tab");
  const focusStyle = await primary.evaluate(node => {
    const cs = getComputedStyle(node);
    return {
      isFocusVisible: node.matches(":focus-visible"),
      bg: cs.backgroundColor,
      outlineColor: cs.outlineColor,
      boxShadow: cs.boxShadow
    };
  });
  assert.equal(focusStyle.isFocusVisible, true, "Tab moves keyboard focus-visible to primary button");
  assert.equal(focusStyle.outlineColor, "rgb(51, 38, 29)", "outer focus outline is espresso");
  assert(focusStyle.boxShadow.includes("rgb(255, 255, 255)"), "inner inset focus ring is white");

  await page.screenshot({ path: path.join(output, "brand-theme-primary-focus.png") });
  return `Brand theme checks passed; evidence: ${output}`;
});
