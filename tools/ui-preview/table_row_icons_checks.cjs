/* Verifies table row-action .row-icon buttons render non-empty visible SVG icons across key tables.
   Catches regressions where button hitboxes and tooltips paint while SVG markup is omitted. */
"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");

const PORT = process.env.UI_PREVIEW_PORT || "8765";
const BASE = `http://127.0.0.1:${PORT}/tools/ui-preview/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "ph-composer-table-row-icons-"));
fs.mkdirSync(output, { recursive: true });

async function assertRowIconsRendered(container, label) {
  await container.locator("tbody tr:not([hidden]) .row-icon:not([hidden])").first().waitFor({ state: "attached" });
  const report = await container.evaluate(node => {
    const buttons = Array.from(node.querySelectorAll("tbody tr:not([hidden]) .row-icon")).filter(btn => {
      return !btn.closest("[hidden]");
    });
    const failures = [];
    buttons.forEach((btn, index) => {
      const action = btn.getAttribute("data-row-action") || btn.getAttribute("aria-label") || `index-${index}`;
      const svg = btn.querySelector("svg");
      if (!svg) {
        failures.push(`${action}: missing <svg>`);
        return;
      }
      const shape = svg.querySelector("path, circle, rect, line, polyline, polygon, ellipse");
      if (!shape) {
        failures.push(`${action}: <svg> has no shape child`);
        return;
      }
      const box = svg.getBoundingClientRect();
      if (!(box.width > 0 && box.height > 0)) {
        failures.push(`${action}: <svg> has zero size (${box.width}x${box.height})`);
      }
    });
    return { count: buttons.length, failures };
  });
  assert.ok(report.count > 0, `${label}: expected at least one rendered .row-icon button`);
  assert.deepEqual(report.failures, [], `${label}: invalid row-action icons: ${report.failures.join("; ")}`);
  return report.count;
}

check({ name: "table_row_icons", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 900 } });
  page.setDefaultTimeout(5000);
  const counts = {};

  step("rich fixture: Zones, Assemblies, Library, Windows, Thermal Bridges");
  await page.goto(`${BASE}?fixture=rich`);

  const overview = page.locator("[data-pane='overview']");
  counts.zones = await assertRowIconsRendered(overview, "Zones");
  const firstZoneRow = overview.locator("tbody tr:not([hidden])").filter({ has: page.locator(".row-icon") }).first();
  await firstZoneRow.hover();
  const zoneHovered = await firstZoneRow.locator(".row-icon").first().evaluate(btn => {
    const svg = btn.querySelector("svg");
    const box = svg ? svg.getBoundingClientRect() : { width: 0, height: 0 };
    return { opacity: getComputedStyle(btn).opacity, width: box.width, height: box.height };
  });
  assert.equal(zoneHovered.opacity, "1", "hovered Zone row reveals its .row-icon button");
  assert.ok(zoneHovered.width > 0 && zoneHovered.height > 0, "hovered Zone row .row-icon SVG is visible");

  await page.locator("[data-tab='assemblies']").click();
  counts.assemblies = await assertRowIconsRendered(page.locator("[data-section='assemblies']"), "Assemblies");

  await page.locator("[data-tab='library']").click();
  const library = page.locator("[data-section='library']");
  for (const subtab of ["Materials", "Frames", "Glazings", "Psi-Install Types"]) {
    await library.getByRole("tab", { name: subtab, exact: true }).click();
    const panel = library.getByRole("tabpanel", { name: subtab, exact: true });
    counts[`library:${subtab}`] = await assertRowIconsRendered(panel, `Library > ${subtab}`);
  }

  await page.locator("[data-tab='windows']").click();
  const windows = page.locator("[data-pane='windows']");
  await windows.getByRole("tab", { name: "Schedule", exact: true }).click();
  counts.windows = await assertRowIconsRendered(windows, "Windows > Schedule");

  await page.locator("[data-tab='thermal_bridges']").click();
  const thermal = page.locator("[data-pane='thermal_bridges']");
  await thermal.getByRole("tab", { name: "Types", exact: true }).click();
  counts.thermalTypes = await assertRowIconsRendered(thermal, "Thermal Bridges > Types");

  step("mechanical fixture: Programs (Equipment Sets) and Mechanical");
  await page.goto(`${BASE}?fixture=mechanical`);

  await page.locator("[data-tab='programs']").click();
  const programs = page.locator("[data-pane='programs']");
  await programs.getByRole("tab", { name: "Equipment Sets", exact: true }).click();
  counts.programs = await assertRowIconsRendered(programs.locator(".pgm-layout:not([hidden])"),
    "Programs > Equipment Sets");

  await page.locator("[data-tab='mechanical']").click();
  counts.mechanical = await assertRowIconsRendered(page.locator("[data-pane='mechanical']"), "Mechanical");

  const summary = Object.entries(counts).map(([name, count]) => `${name}=${count}`).join(", ");
  return `table row icons passed (${summary}); evidence in ${output}`;
});
