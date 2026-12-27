/* A scroll's event is delivered on the next frame, so a scroll made just before a press or a focus is reported
   just after the surface it opened. That late event leaves a bubble, the color form and the tooltip open beside
   their control (#1019, #1022); a scroll made once they are open closes them. Each case scrolls and opens in one
   task, so the late event comes every time and not only on a slow machine. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { settle } = require("./support/pane_fit.cjs");
const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-late-scroll-"));
fs.mkdirSync(output, { recursive: true });

/* Scrolls the control's own scroller by `distance`, then runs `then` ("click", "focus" or nothing) on the control
   in the same task. After that, still in the task, `next` scrolls it further ("scroll") or takes the control off
   the page as a repaint that replaces it does ("replace"). Returns how far the scroller moved. */
async function scroll(page, control, distance, then, next) {
  const moved = await control.evaluate((node, request) => {
    let scroller = node.parentElement;
    while (scroller && !(scroller.scrollHeight > scroller.clientHeight &&
      /auto|scroll/.test(getComputedStyle(scroller).overflowY))) scroller = scroller.parentElement;
    const before = scroller.scrollTop;
    scroller.scrollTop += request.distance;
    if (request.then) node[request.then]();
    if (request.next === "scroll") scroller.scrollTop += 15;
    if (request.next === "replace") node.replaceWith(node.cloneNode(true));
    return scroller.scrollTop - before;
  }, { distance, then, next });
  await settle(page);
  return moved;
}

/* The gap between a control and the surface it opened, above or below it: small when the surface sits beside it. */
async function gap(control, surface) {
  const [a, b] = [await control.boundingBox(), await surface.boundingBox()];
  return Math.max(b.y - (a.y + a.height), a.y - (b.y + b.height));
}

check({ name: "late_scroll", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);

  async function survives(control, surface, then, name) {
    assert.equal(await scroll(page, control, 20, then, "scroll"), 35, `the pane scrolled before and after the ${name} opened`);
    assert.equal(await surface.isVisible(), true, `the late scroll leaves the ${name} open`);
    const distance = await gap(control, surface);
    assert(distance >= 0 && distance <= 16, `the ${name} sits beside its control, ${distance} px away`);
    await page.screenshot({ path: path.join(output, `late-scroll-${name.replace(" ", "-")}.png`) });
    assert.notEqual(await scroll(page, control, -10), 0, `the pane scrolled with the ${name} open`);
    assert.equal(await surface.isVisible(), false, `a scroll made with the ${name} open closes it`);
    await page.evaluate(() => document.activeElement.blur());
    await scroll(page, control, -10, then, "replace");
    assert.equal(await surface.isVisible(), false, `the ${name} of a replaced control closes on the late scroll`);
  }

  await page.goto(`${BASE}?fixture=inventories`);
  await page.locator("[data-tab='library']").click();
  const color = page.locator(".phc-record-color:visible").first();
  await color.waitFor();
  // The fixture's few Materials fit the pane, so the pane is made long enough to scroll.
  await page.locator("[data-pane='library']").evaluate(node => {
    node.style.paddingBottom = "1000px"; });

  step("the color form, opened by a press right after a scroll");
  await survives(color, page.locator(".phc-color-form:visible"), "click", "color form");

  step("a bubble, opened by a press right after a scroll");
  const trigger = page.locator(".panel-panes button[aria-controls^='phc-bubble-']:visible").first();
  const bubble = page.locator(`[id='${await trigger.getAttribute("aria-controls")}']`);
  await survives(trigger, bubble, "click", "bubble");

  step("the tooltip, shown by keyboard focus right after a scroll");
  const hinted = page.locator(".panel-panes button[data-tooltip]:visible").first();
  await survives(hinted, page.getByRole("tooltip"), "focus", "tooltip");

  return "late_scroll: a scroll made before a surface opened moves it with its control, and one made after closes it";
});
