/* Seeded Playwright UI fuzzer on tools/ui-preview/. Walks tabs, subtabs, pills, unit toggles,
   menus/dialogs, filter inputs, and Escape/blur/outside-click teardown across fixtures and panel
   sizes with deterministic seed replay. Kept outside `make ci` (run via `make ui-fuzz`). */
"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, setPanelSize, settle } = require("./support/pane_fit.cjs");
const { createRng, parseConfig, replayCommand } = require("./support/fuzz_rng.cjs");

const port = process.env.UI_PREVIEW_PORT || "8765";
const BASE = `http://127.0.0.1:${port}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-fuzz-"));
const EXCLUDED_TRIGGER = /\b(delete|clear|discard|remove|reset|export|locate|check for updates)\b/i;

async function hideDevOnly(page) {
  await page.evaluate(() => {
    Array.prototype.forEach.call(document.querySelectorAll("h2"), h => {
      if (h.textContent === "Example parts") {
        const section = h.closest("section") || h.parentElement.parentElement;
        if (section) section.style.display = "none";
      }
    });
    Array.prototype.forEach.call(document.querySelectorAll("[role=tab]"), tab => {
      if (tab.textContent.trim() === "Areas") tab.style.display = "none";
    });
    window.dispatchEvent(new Event("resize"));
  });
}

async function openSurfaceCounts(page) {
  return page.evaluate(() => {
    const isVisible = el => {
      if (!el || el.closest("[hidden]")) return false;
      const style = getComputedStyle(el);
      if (style.display === "none" || style.visibility === "hidden") return false;
      const rect = el.getBoundingClientRect();
      return rect.width > 0 && rect.height > 0;
    };
    const dialogs = Array.from(document.querySelectorAll("dialog[open], .phc-dialog:not(dialog):not([hidden]), " +
      "[role='dialog']:not(dialog):not([hidden])")).filter(isVisible).length;
    const bubbles = Array.from(document.querySelectorAll(".phc-bubble:not([hidden])")).filter(isVisible).length;
    return { dialogs, bubbles };
  });
}

async function unwindOverlays(page) {
  for (let i = 0; i < 4; i += 1) {
    const open = await openSurfaceCounts(page);
    if (open.dialogs === 0 && open.bubbles === 0) return open;
    await page.keyboard.press("Escape");
    await settle(page);
  }
  // If a modal close/cancel button exists because Escape didn't dismiss it, record final state for assertion.
  return openSurfaceCounts(page);
}

async function collectActions(page) {
  return page.evaluate(() => {
    const isVisible = el => {
      if (!el || el.disabled || el.getAttribute("aria-disabled") === "true") return false;
      if (el.closest("[hidden]")) return false;
      const style = getComputedStyle(el);
      if (style.display === "none" || style.visibility === "hidden") return false;
      const rect = el.getBoundingClientRect();
      return rect.width > 0 && rect.height > 0;
    };
    const labelOf = el => (el.getAttribute("aria-label") || el.textContent || el.getAttribute("data-tooltip") ||
      el.getAttribute("placeholder") || el.tagName).replace(/\s+/g, " ").trim().slice(0, 60);
    const items = [];
    document.querySelectorAll(".phc-tabs button[data-tab], .phc-app-setup[data-tab]").forEach((el, idx) => {
      if (isVisible(el)) items.push({ kind: "tab", selector: `[data-tab="${el.dataset.tab}"]`, label: labelOf(el), idx });
    });
    document.querySelectorAll("[data-pane]:not([hidden]) [role='tab']").forEach((el, idx) => {
      const label = labelOf(el);
      if (isVisible(el) && label !== "Areas") items.push({ kind: "subtab", index: idx, label });
    });
    document.querySelectorAll("[data-pane]:not([hidden]) .phc-pill-row button").forEach((el, idx) => {
      if (isVisible(el)) items.push({ kind: "pill", index: idx, label: labelOf(el) });
    });
    document.querySelectorAll(".phc-unit-toggle button[data-unit-system]").forEach(el => {
      if (isVisible(el)) {
        items.push({ kind: "units", selector: `[data-unit-system="${el.dataset.unitSystem}"]`, label: labelOf(el) });
      }
    });
    document.querySelectorAll(".phc-app-feedback, [data-pane]:not([hidden]) button").forEach((el, idx) => {
      if (!isVisible(el)) return;
      if (el.closest("[role='tab'], .phc-pill-row, .phc-tabs, .phc-unit-toggle")) return;
      const isSafeTrigger = el.classList.contains("phc-app-feedback") ||
        el.hasAttribute("aria-haspopup") ||
        el.classList.contains("phc-icon-button") ||
        /\b(new|setup|settings|options|columns|colour by)\b/i.test(labelOf(el));
      if (isSafeTrigger) items.push({ kind: "trigger", index: idx, label: labelOf(el) });
    });
    document.querySelectorAll("[data-pane]:not([hidden]) input[type='search'], " +
      "[data-pane]:not([hidden]) input[placeholder*='Filter'], " +
      "[data-pane]:not([hidden]) input[placeholder*='Search']").forEach((el, idx) => {
      if (isVisible(el) && !el.readOnly) items.push({ kind: "filter", index: idx, label: labelOf(el) });
    });
    return items;
  });
}

async function performAction(page, action, rng) {
  if (action.kind === "tab" || action.kind === "units") {
    await page.locator(action.selector).first().click({ timeout: 2000 }).catch(() => {});
  } else if (action.kind === "subtab") {
    await page.locator("[data-pane]:not([hidden]) [role='tab']").nth(action.index)
      .click({ timeout: 2000 }).catch(() => {});
  } else if (action.kind === "pill") {
    await page.locator("[data-pane]:not([hidden]) .phc-pill-row button").nth(action.index)
      .click({ timeout: 2000 }).catch(() => {});
  } else if (action.kind === "filter") {
    const input = page.locator("[data-pane]:not([hidden]) input[type='search'], " +
      "[data-pane]:not([hidden]) input[placeholder*='Filter'], " +
      "[data-pane]:not([hidden]) input[placeholder*='Search']").nth(action.index);
    await input.fill("a").catch(() => {});
    await settle(page);
    await input.fill("").catch(() => {});
    await input.evaluate(node => node.blur()).catch(() => {});
  } else if (action.kind === "trigger") {
    const loc = page.locator(".phc-app-feedback, [data-pane]:not([hidden]) button").nth(action.index);
    await loc.click({ timeout: 2000 }).catch(() => {});
    await settle(page);
    if (rng.next() < 0.5) {
      await page.mouse.click(2, 2).catch(() => {});
      await settle(page);
    }
  }
  await settle(page);
  await hideDevOnly(page);
}

async function assertCleanRestState(page, contextLabel) {
  const open = await unwindOverlays(page);
  assert.equal(open.dialogs, 0, `${contextLabel}: dialog remained open after Escape teardown`);
  assert.equal(open.bubbles, 0, `${contextLabel}: bubble/menu remained open after Escape teardown`);
  const pane = await page.evaluate(() => {
    const scroller = document.querySelector(".panel-panes");
    const activeTab = document.querySelector(".phc-tabs button[aria-selected='true'], [data-tab='setup'][aria-pressed='true']");
    return {
      tab: activeTab ? activeTab.dataset.tab : "unknown",
      scrollWidth: scroller ? scroller.scrollWidth : 0,
      clientWidth: scroller ? scroller.clientWidth : 0
    };
  });
  assert.ok(pane.scrollWidth <= pane.clientWidth + 1,
    `${contextLabel} (tab=${pane.tab}): sideways pane overflow ${pane.scrollWidth} > ${pane.clientWidth}`);
}

const config = parseConfig(process.env, PANEL_SIZES);
const replay = replayCommand(config);

check({ name: "fuzz_checks", output }, async ({ newPage, step }) => {
  const rng = createRng(config.seed);
  const history = [];
  let totalSteps = 0;

  try {
    for (const fixture of config.fixtures) {
      for (const [width, height] of config.sizes) {
        step(`fixture=${fixture} size=${width}x${height}`);
        const page = await newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
        await page.goto(`${BASE}?fixture=${encodeURIComponent(fixture)}`);
        await page.waitForSelector("[data-tab=overview]");
        await setPanelSize(page, width, height);
        await hideDevOnly(page);
        await assertCleanRestState(page, `${fixture}@${width}x${height} initial`);

        for (let i = 0; i < config.steps; i += 1) {
          const allActions = await collectActions(page);
          const safeActions = allActions.filter(item => item.kind !== "trigger" || !EXCLUDED_TRIGGER.test(item.label));
          if (!safeActions.length) break;
          const chosen = rng.pick(safeActions);
          const entry = `${fixture}@${width}x${height}#${i + 1}:${chosen.kind}(${chosen.label})`;
          history.push(entry);
          if (history.length > 10) history.shift();
          step(entry);
          await performAction(page, chosen, rng);
          await assertCleanRestState(page, entry);
          totalSteps += 1;
        }
        await page.close();
      }
    }
  } catch (error) {
    const tail = history.map(line => `  - ${line}`).join("\n");
    error.message = `${error.message}\nReplay: ${replay}\nLast actions:\n${tail}`;
    throw error;
  }

  return `PASS: ui-fuzz seed=${config.seed} steps=${totalSteps} fixtures=${config.fixtures.join(",")} ` +
    `sizes=${config.sizes.map(s => s.join("x")).join(",")}`;
});
