/* The line that names the Model the panel shows, on the real page with the preview host, at every panel size: a
   long name gives way in the middle and keeps its end, the tab row below does not move when the name changes, and
   an unsaved Model and no Model each say so. That the host sends the right name is a host check. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, setPanelSize } = require("./support/pane_fit.cjs");
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-model-name-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });

const LONG = "0412 Maple Street Retrofit - Phius CORE REVIVE - Option B with rear addition and dormer_v12.skp";
const NAMES = [["named", "Maple Street.skp"], ["long", LONG], ["unsaved", ""], ["none", null]];

check({ name: "model_name", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  page.setDefaultTimeout(5000);
  await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=rich`);
  const line = page.locator(".phc-model-line");
  await line.getByRole("img", { name: "Model: preview.skp", exact: true }).waitFor();
  const base = await page.evaluate(() => {
    const { ui: _ui, presentation_sequence: _sequence, ...shown } = PhComposerUI.get("panel").state;
    return shown;
  });
  const show = file => page.evaluate(({ base, file }) => {
    PhComposerUI.get("panel").receive({ type: "panel.snapshot", payload: Object.assign({}, base,
      file === null ? { session: null, revision: null, file_name: null, sections: {} } : { file_name: file }) });
  }, { base, file });
  for (const [width, height] of PANEL_SIZES) {
    await setPanelSize(page, width, height);
    const tops = [];
    for (const [state, file] of NAMES) {
      step(`${state} at ${width} x ${height}`);
      await show(file);
      const facts = await page.evaluate(() => {
        const box = selector => document.querySelector(selector)?.getBoundingClientRect().toJSON();
        const start = document.querySelector(".phc-model-name-start");
        return { name: box(".phc-model-name"), end: box(".phc-model-name-end"), note: box(".phc-model-name-note"),
          header: box(".phc-app-header"), line: box(".phc-model-line"), text: document.querySelector(".phc-model-line").textContent,
          cut: Boolean(start && start.scrollWidth > start.clientWidth), overflow: document.body.scrollWidth > innerWidth };
      });
      tops.push(facts.header.top);
      assert.equal(facts.overflow, false, "the page does not scroll sideways");
      assert.ok(facts.name.right <= width && facts.line.height < 32, "the name keeps to one slim line");
      if (state === "named") assert.equal(facts.cut, false, "a short name is whole");
      if (state === "long") {
        assert.equal(facts.cut, width < 600, "only a narrow panel shortens it");
        assert.ok(facts.end.right <= facts.name.right + 0.5 && facts.end.width > 40, "the end of the name is in view");
        await line.getByRole("img", { name: `Model: ${LONG}`, exact: true }).hover();
        await page.getByRole("tooltip").filter({ hasText: LONG }).waitFor();
        await page.mouse.move(width / 2, height / 2);
        await page.getByRole("tooltip").waitFor({ state: "hidden" });
      }
      if (state === "unsaved") {
        assert.equal(facts.text, "Untitlednot saved");
        assert.ok(facts.note.left > facts.end.right, "the note stands apart from the name");
      }
      if (state === "none") assert.equal(facts.text, "No Model open");
      await page.screenshot({ path: path.join(output, `model-name-${state}-${width}x${height}.png`) });
    }
    assert.equal(new Set(tops).size, 1, `the tab row stays put as the name changes at ${width}`);
  }
  return `Model name checks passed; evidence: ${output}`;
});
