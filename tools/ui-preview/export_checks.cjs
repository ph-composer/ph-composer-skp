/* The Export tab with the two declared exporters, METr and WUFI-Passive, on the shipped panel page in Chromium at
   each panel size: findings that block both disable both buttons, each with its reason mark, are listed once under
   one heading and leave Export HBJSON enabled; warnings about both files and about the WUFI-Passive one alone have
   their own headings; a METr run shows its converting stage with only Cancel; a failed conversion shows the
   host's sentence, reads the run's report in fragments, and Copy details copies the report's METr section. A
   stand-in `sketchup` bridge records what the page sends; host answers are delivered as the host's
   execute_script delivers them. Screenshots go to the evidence directory for a design review. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, paneFacts, setPanelSize } = require("./support/pane_fit.cjs");

const BASE = `http://127.0.0.1:${process.env.UI_PREVIEW_PORT || "8765"}/src/ph_composer/html/`;
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE || fs.mkdtempSync(path.join(os.tmpdir(), "phc-export-"));
fs.mkdirSync(output, { recursive: true });

const SNAPSHOT = { product: "PH-Composer", version: "0.1.0-dev", session: "session-a", revision: 1,
  build: { build: "0123456789ab", commit: null }, file_name: "townhouse.skp", edit_path: [], sections: {},
  preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } } };
const METR = { name: "metr", label: "METr", format: "METr JSON" };
const WUFI = { name: "wufi", label: "WUFI-Passive", format: "WUFI-Passive XML",
  note: "Use it for projects already in certification with WUFI-Passive." };
const BOTH = ["metr", "wufi"];
const zone = name => ({ code: "space.zone_without_spaces", section: "ph_composer.spaces.export.spaces",
  object_id: `zon_${name}`, blocks_export: false, blocks: BOTH,
  message: `Zone “${name}” has no Spaces. It exports its geometry, but WUFI-Passive and METr give it no iCFA, ` +
    "net volume or ventilation. Add Spaces before calculating.",
  locate: { name: "ph_composer.zones.faces.locate", params: { zones: [{ zone_id: `zon_${name}`, zone_path: [1] }] } } });
const BLOCKERS = [zone("Level 2 East"), zone("Stair"), { code: "climate.missing", section: "ph_composer.climate.export.site",
  object_id: null, blocks_export: false, blocks: BOTH, exporters: BOTH,
  message: "The Model has no climate. METr and WUFI-Passive need the monthly data and peak loads; add a climate in " +
    "Climate." }];
const WARNINGS = [{ code: "mechanical.fan_quantity_not_in_metr", section: "ph_composer.mechanical.export.fans",
  object_id: "fan_Aa11Bb22Cc33", blocks_export: false, exporters: BOTH,
  message: "Fan “Kitchen hood” has quantity 2. METr and WUFI-Passive receive one range hood and one dryer per " +
    "Building Segment, each at the average flow of one Fan." },
{ code: "certification.program_not_in_wufi", section: "ph_composer.certification.export.segments",
  object_id: "bsg_Aa11Bb22Cc33", blocks_export: false, exporters: ["wufi"],
  message: "Building Segment Townhouse is on Phius 2024 CORE, which WUFI-Passive does not have. The WUFI-Passive " +
    "file says Phius 2021 CORE, so WUFI-Passive checks source energy against the Phius 2021 target, not the Phius " +
    "2024 one." }];
const FAILURE = "METr conversion failed: PHX could not build the PHX project at Zone \"Level 2 East\" (KeyError). The " +
  "HBJSON and Export report were written; any previous METr file is unchanged.";
const TRACE = "PHX 1.61.1, honeybee-ph 1.33.68\nTraceback (most recent call last):\n" +
  "  File \"PHX/from_HBJSON/create_variant.py\", line 412, in from_hb_rooms\nKeyError: 'seg_level2_east'";
// The shape Export::Report renders: sections under h2 headings, the METr section's facts table and detail.
const REPORT = "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><title>Export report</title></head><body>" +
  "<main><h1>Export report</h1><section><h2>Model</h2><p>2 Zones.</p></section><section><h2>METr</h2>" +
  "<p>Not converted. No townhouse.metr.json was written; any previous one is unchanged.</p><table><thead><tr>" +
  "<th>Item</th><th>Value</th></tr></thead><tbody><tr><td>Stage</td><td>build_project</td></tr><tr><td>Subject</td>" +
  `<td>Zone &quot;Level 2 East&quot;</td></tr></tbody></table><pre>${TRACE.replace(/</g, "&lt;")}</pre></section></main></body></html>`;

check({ name: "export_metr", output }, async ({ newPage, step }) => {
  let page, pane;
  const usePage = async () => {
    page = await newPage({ viewport: { width: 1280, height: 800 } });
    pane = page.locator("[data-section='export']");
    await page.route("**/favicon.ico", route => route.fulfill({ status: 204 }));
    await page.addInitScript(() => {
      window.sent = [];
      window.sketchup = { ph_composer_message: message => window.sent.push(JSON.parse(message)) };
    });
  };
  const deliver = (type, payload) => page.evaluate(([kind, body]) => {
    PhComposerUI.get("panel").receive({ type: kind, payload: body });
  }, [type, payload]);
  const sent = type => page.evaluate(kind => window.sent.filter(message => message.type === kind), type);
  // `controls`, the accessible names of the actions row's controls in order, each present at every panel size.
  const shoot = async (name, controls) => {
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `${name} ${width} x ${height}: the pane does not scroll sideways`);
      const row = await pane.locator(".phc-export-actions").boundingBox();
      assert.ok(row.x >= 0 && row.x + row.width <= width, `${name} ${width} x ${height}: the actions row fits`);
      // Every control in the row on one line, in order and clear of the one before. Only Export WUFI-Passive may
      // start a second line, and only below the wide size; its reason mark follows it there.
      const actions = pane.locator(".phc-export-actions");
      assert.equal(await actions.getByRole("button").count(), controls.length,
        `${name} ${width} x ${height}: the actions row holds ${controls.join(", ")}`);
      const boxes = [];
      for (const control of controls) {
        const button = actions.getByRole("button", { name: control, exact: true });
        assert.equal(await button.count(), 1, `${name} ${width} x ${height}: ${control} is in the actions row`);
        const box = await button.boundingBox();
        assert.ok(box && box.width > 0 && box.height > 0 && box.x >= row.x - 0.5 &&
          box.x + box.width <= row.x + row.width + 0.5 && box.y >= row.y - 0.5 &&
          box.y + box.height <= row.y + row.height + 0.5,
          `${name} ${width} x ${height}: ${control} is visible within the actions row`);
        boxes.push(Object.assign({ text: control }, box));
      }
      boxes.slice(1).forEach((box, index) => {
        const before = boxes[index];
        const beside = box.y < before.y + before.height && before.y < box.y + box.height &&
          box.x >= before.x + before.width - 0.5;
        const nextLine = width < 1280 && box.text === "Export WUFI-Passive…" &&
          box.y >= before.y + before.height - 0.5;
        assert.ok(beside || nextLine,
          `${name} ${width} x ${height}: ${box.text} follows ${before.text} without covering it`);
      });
      await page.screenshot({ path: path.join(output, `${name}-${width}x${height}.png`), fullPage: true });
    }
    await setPanelSize(page, 1280, 800);
  };
  const open = async (findings) => {
    await page.goto(`${BASE}index.html`);
    await deliver("panel.snapshot", SNAPSHOT);
    await page.evaluate(() => PhComposerUI.get("panel").showTab("export"));
    const [preflight] = await sent("export.preflight");
    const [latest] = await sent("export.latest");
    await deliver("export.result", { request_id: preflight.payload.request_id, session: "session-a",
      outcome: { status: "completed", value: { findings, exporters: [METR, WUFI],
        repairs: [{ id: "solve", label: "Re-solve adjacencies before export", checked: true }] } } });
    await deliver("export.result", { request_id: latest.payload.request_id, session: "session-a",
      outcome: { status: "completed", value: null } });
  };

  step("leaving before the first check answers finds Export ready on return; a lost check can be run again");
  // The fake clock runs its script in every new frame of its page, and the report's sandboxed frame refuses one
  // with a console error, so this step has a page of its own (#1024).
  await usePage();
  await page.clock.install();
  const visit = async () => {
    await page.goto(`${BASE}index.html`);
    await deliver("panel.snapshot", SNAPSHOT);
    await page.getByRole("button", { name: "Export", exact: true }).click();
  };
  const answerLast = async (type, value) => {
    const request = (await sent(type)).pop();
    await deliver("export.result", { request_id: request.payload.request_id, session: "session-a",
      outcome: { status: "completed", value } });
  };
  const readiness = pane.locator(".phc-export-readiness");
  const READY = { findings: [], exporters: [METR, WUFI], repairs: [] };
  await visit();
  await page.getByRole("button", { name: "Climate", exact: true }).click();
  await answerLast("export.preflight", READY);
  await answerLast("export.latest", null);
  await page.getByRole("button", { name: "Export", exact: true }).click();
  assert.equal(await readiness.innerText(), "Ready to export.");
  assert.equal(await pane.getByRole("button", { name: "Export HBJSON…" }).isEnabled(), true);
  await shoot("returned", ["Export HBJSON…", "Export METr…", "Export WUFI-Passive…"]);
  await visit();
  await answerLast("export.latest", null);
  await page.clock.runFor(21000);
  await page.screenshot({ path: path.join(output, "check-unanswered.png") });
  await page.getByRole("button", { name: "Stop waiting" }).click();
  assert.equal(await readiness.innerText(), "The Model could not be checked.");
  assert.equal(await pane.getByText("PH-Composer did not answer the check.").count(), 1, "the reason is given once");
  await shoot("check-failed", ["Export HBJSON…", "Check again"]);
  await pane.getByRole("button", { name: "Check again" }).click();
  assert.equal(await readiness.innerText(), "Checking the Model…");
  await answerLast("export.preflight", READY);
  assert.equal(await readiness.innerText(), "Ready to export.");

  step("METr blockers disable Export METr with its reason, Export HBJSON stays enabled");
  await usePage();
  await open(BLOCKERS.concat(WARNINGS));
  const hbjson = pane.getByRole("button", { name: "Export HBJSON…" });
  const metr = pane.getByRole("button", { name: "Export METr…" });
  assert.equal(await hbjson.isEnabled(), true);
  assert.equal(await metr.isDisabled(), true);
  assert.equal(await pane.getByRole("button", { name: "Export WUFI-Passive…" }).isDisabled(), true);
  assert.match(await pane.locator(".phc-heading + p").innerText(),
    /converts that HBJSON to a WUFI-Passive XML file\. Use it for projects already in certification with WUFI-Passive\.$/);
  assert.equal(await pane.locator(".phc-heading button").count(), 0, "the header holds the title only");
  assert.equal(await pane.locator(".phc-export-readiness").innerText(),
    "Ready to export HBJSON. Finish 3 things before exporting METr or WUFI-Passive.");
  assert.deepEqual(await pane.locator(".phc-export-group > h2, .phc-export-group > summary").allInnerTexts(),
    ["Before exporting METr or WUFI-Passive", "Worth checking for METr and WUFI-Passive · 1 finding",
      "Worth checking for WUFI-Passive · 1 finding"], "a finding both exporters share is listed once");
  const hb = await hbjson.boundingBox(), mt = await metr.boundingBox(), list = await pane.locator(".phc-export-group").first().boundingBox();
  assert.ok(hb.y > list.y + list.height - 1, "the buttons sit under the attached list");
  assert.equal(await pane.locator(".phc-export-readiness + .phc-export-group").count(), 1,
    "the METr list stays attached to the readiness line with a repair offered");
  assert.ok(Math.abs(hb.y - mt.y) < 1 && hb.x < mt.x, "Export HBJSON and Export METr side by side");
  const reason = pane.getByRole("button", { name: "Why Export METr is unavailable" });
  await reason.click();
  assert.match(await page.getByRole("dialog", { name: "Why Export METr is unavailable" })
    .locator(".phc-blocked-reason-text").innerText(),
    /^Finish the 3 things under Before exporting METr or WUFI-Passive\. Export HBJSON is not affected\.$/);
  await page.screenshot({ path: path.join(output, "blocked-reason.png") });
  await page.keyboard.press("Escape");
  await shoot("blocked", ["Export HBJSON…", "Export METr…", "Why Export METr is unavailable", "Export WUFI-Passive…",
    "Why Export WUFI-Passive is unavailable"]);

  step("a reason mark stays beside its own button at every width the row wraps at");
  for (let width = 360; width <= 640; width += 10) {
    await setPanelSize(page, width, 732);
    for (const label of ["METr", "WUFI-Passive"]) {
      const button = await pane.getByRole("button", { name: `Export ${label}…` }).boundingBox();
      const mark = await pane.getByRole("button", { name: `Why Export ${label} is unavailable` }).boundingBox();
      assert.ok(Math.abs(button.y + button.height / 2 - mark.y - mark.height / 2) < 1 && mark.x > button.x,
        `${width} wide: the mark is beside Export ${label}`);
    }
  }
  await setPanelSize(page, 1280, 800);

  step("with nothing blocking, each exporter is offered and WUFI-Passive's own warning has its own heading");
  await open(WARNINGS);
  assert.equal(await pane.locator(".phc-export-readiness").innerText(), "Ready to export.");
  await shoot("ready", ["Export HBJSON…", "Export METr…", "Export WUFI-Passive…"]);
  await pane.getByRole("button", { name: "Export WUFI-Passive…" }).click();
  assert.equal((await sent("export.start"))[0].payload.exporter, "wufi");

  step("a METr run says Converting to METr and offers only Cancel export");
  await open(WARNINGS);
  await pane.getByRole("button", { name: "Export METr…" }).click();
  const [start] = await sent("export.start");
  assert.equal(start.payload.exporter, "metr");
  await deliver("export.result", { request_id: start.payload.request_id, session: "session-a", outcome: {
    status: "completed", value: { task_id: "task-1", stage: "converting", cancellable: true, exporter: "metr",
      outcome: null } } });
  assert.equal(await pane.locator(".phc-export-status.is-running").innerText(), "Converting to METr…");
  assert.deepEqual(await pane.locator(".phc-export-actions button").allInnerTexts(), ["Cancel export"]);
  await shoot("converting", ["Cancel export"]);

  step("a failed conversion shows the sentence, reads the failure whole for Copy details, the report on opening");
  await page.waitForFunction(() => window.sent.some(message => message.type === "export.status"));
  const poll = (await sent("export.status")).pop();
  await deliver("export.result", { request_id: poll.payload.request_id, session: "session-a", outcome: {
    status: "completed", value: { task_id: "task-1", stage: "finished", cancellable: false, exporter: "metr",
      diagnostics: { report: { bytes: REPORT.length } },
      outcome: { status: "completed", code: "export.exporter_failed", message: FAILURE,
        value: { exporter: { name: "metr", state: "failed", stage: "build_project" },
          location: { label: "~/Projects/Townhouse/townhouse.hbjson" },
          result: { canonical_model: { rooms: 14, faces: 212, surface_pairs: 31 } } } } } } });
  const failure = pane.getByRole("alert");
  assert.equal(await failure.locator("p").first().innerText(), FAILURE);
  assert.equal(await pane.getByRole("button", { name: "Reading details…" }).isDisabled(), true,
    "nothing to copy before the failure is read");
  // The exporter part's whole text, in two fragments.
  const deliverParts = async (part, value) => {
    const text = JSON.stringify(value), cut = Math.floor(text.length / 2);
    for (const [index, piece] of [text.slice(0, cut), text.slice(cut)].entries()) {
      await page.waitForFunction(([kind, count]) => window.sent.filter(message => message.type === "export.status" &&
        message.payload.part === kind).length > count, [part, index]);
      const reads = (await sent("export.status")).filter(message => message.payload.part === part);
      const read = reads[reads.length - 1];
      assert.equal(read.payload.cursor || null, index === 0 ? null : "c2");
      await deliver("export.result", { request_id: read.payload.request_id, session: "session-a", outcome: {
        status: "completed", value: { fragment: { text: piece, total_bytes: Buffer.byteLength(text) },
          next_cursor: index === 0 ? "c2" : null } } });
    }
  };
  await deliverParts("exporter", { name: "metr", stage: "build_project", message: "PHX could not build the PHX project.",
    subject: { kind: "Zone", name: "Level 2 East" }, detail: TRACE });
  const copy = pane.getByRole("button", { name: "Copy details" });
  assert.equal(await copy.isEnabled(), true);
  assert.equal((await sent("export.status")).filter(message => message.payload.part === "report").length, 0,
    "the report is not read before it is opened");
  await page.context().grantPermissions(["clipboard-read", "clipboard-write"]);
  await copy.click();
  assert.match(await page.locator(".phc-floating-notice[data-tone=success]").innerText(),
    /Copied the METr failure details\./);
  const copied = await page.evaluate(() => navigator.clipboard.readText());
  assert.ok(copied.startsWith(FAILURE), "the copy leads with the sentence");
  assert.ok(copied.includes("Stage: build_project") && copied.includes("KeyError: 'seg_level2_east'"), copied);
  await failure.getByText("Details", { exact: true }).click();
  assert.match(await failure.locator("pre").innerText(), /Subject: Zone "Level 2 East"/);
  await shoot("failed", ["Export HBJSON…", "Export METr…", "Export WUFI-Passive…"]);
  await pane.getByText("Last export report").click();
  await deliverParts("report", REPORT);
  await page.frameLocator("iframe[title='Last export report']").getByRole("heading", { name: "METr" }).waitFor();
  await page.screenshot({ path: path.join(output, "failed-report.png"), fullPage: true });
  return `PASS: Export METr and WUFI-Passive at ${PANEL_SIZES.length} panel sizes: blocked with their reasons and Export HBJSON enabled, ` +
    `findings under their own headings, Converting to METr with only Cancel, the failure sentence, the failure read ` +
    `in fragments for Copy details, and the report read when opened; evidence in ${output}`;
});
