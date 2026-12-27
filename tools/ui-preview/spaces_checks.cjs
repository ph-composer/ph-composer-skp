/* The Spaces view on the real panel with the synthetic Spaces fixtures: the reference model's rows, sums,
   airflow states and selection bar at representative widths; the Weighting factor column's paint; the
   Spaces modes' header toggles; the control row's Collapse all / Expand all toggle and its Columns, Colour by,
   Labels and Spaces view settings menus at every panel size; Spaces outside the building; an empty
   Model; and the unit-switch cost on 300 Spaces (units U1-F1), whose median it prints. SketchUp pixels and
   HtmlDialog remain host checks. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { PANEL_SIZES, settle, setPanelSize, paneFacts, assertPaneFits } = require("./support/pane_fit.cjs");
const { check } = require("./support/browser_evidence.cjs");
const { FAILED, REFUSED, answerNext } = require("./support/host_answers.cjs");
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "phc-spaces-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });

async function open(page, fixture) {
  await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=${fixture}`);
  await page.locator(".phc-overview .phc-table").first().waitFor();
  await page.getByRole("tab", { name: "Spaces" }).click();
  await page.locator(".phc-zone-view:not([hidden]) .phc-table").waitFor();
}

/* Opens every row through the one Collapse all / Expand all toggle, which offers Collapse all while anything
   is open, so the partly open table the fixture starts with takes two presses. */
async function expandAll(page) {
  const toggle = page.locator(".phc-overview .phc-view-expansion");
  if (await toggle.getAttribute("aria-label") === "Collapse all") await toggle.click();
  await page.getByRole("button", { name: "Expand all", exact: true }).click();
}

function visibleRows(page) {
  return page.locator(".phc-zone-view:not([hidden]) tr[data-row-key]:not([hidden])");
}

check({ name: "spaces", output }, async ({ newPage, step }) => {
    step("a narrow view opens on identity and preserves a later horizontal pan");
    const narrow = await newPage({ viewport: { width: 360, height: 520 } });
    await open(narrow, "spaces");
    const narrowTable = narrow.locator(".phc-zone-view:not([hidden]) .phc-table-mount");
    assert(await narrowTable.evaluate(node => {
      const frame = node.getBoundingClientRect(), name = node.querySelector("th.col-name").getBoundingClientRect();
      return node.scrollLeft > 0 && name.left >= frame.left && name.right <= frame.right;
    }), "Space names are in the initial viewport");
    await narrow.screenshot({ path: path.join(output, "spaces-narrow-identity.png") });
    await narrowTable.evaluate(node => { node.scrollLeft = 0; });
    await narrow.getByRole("tab", { name: "Geometry", exact: true }).click();
    await narrow.getByRole("tab", { name: "Spaces", exact: true }).click();
    assert.equal(await narrowTable.evaluate(node => node.scrollLeft), 0, "returning preserves the user's pan");
    await narrow.close();
    const page = await newPage({ viewport: { width: 1280, height: 900 } });
    page.setDefaultTimeout(5000);

    step("reference model");
    // The reference model: Zone rows with sums, Spaces beneath, and no marker on Living Zone's differing sums.
    await open(page, "spaces");
    assert.equal(await page.locator(".phc-overview .phc-view-count").textContent(), "2 Zones · 4 Spaces");
    await expandAll(page);
    assert.equal(await visibleRows(page).count(), 16, "2 Zones, 4 Spaces, 5 Volumes and 5 Floor Segments");
    const living = page.locator('.phc-zone-view:not([hidden]) tr[data-row-key=\'["Zone",[100]]\']');
    assert.equal(await living.locator(".phc-row-marker:not([hidden])").count(), 0, "no supply and extract marker on a Zone");
    const loft = page.getByRole("textbox", { name: "Loft supply" });
    assert.equal(await loft.getAttribute("placeholder"), "By Program", "a Space in a By Program Zone reads By Program");

    step("detailed airflows per Zone");
    // The Zone's airflow mode (context/UBIQUITOUS_LANGUAGE.md, "By Program"): Attic Zone's sums dash while By
    // Program; a rate typed on Loft makes the Zone detailed with a notice; From Program on its row clears it again
    // after a confirmation.
    const view = page.locator(".phc-zone-view:not([hidden])");
    const zoneB = view.locator('tr[data-row-key=\'["Zone",[200]]\']');
    assert.equal((await zoneB.locator("td.col-v_sup_m3h").textContent()).trim(), "—", "a By Program Zone's sums dash");
    assert.match(await view.locator("th.col-v_tran_m3h .phc-th-label").getAttribute("data-tooltip"),
      /^Transfer air reaches PHPP only/);
    await loft.click();
    await page.keyboard.type("30");
    await page.keyboard.press("Enter");
    const notice = page.locator("[data-notice-layer] .phc-floating-notice:not(.phc-recovery)");
    await notice.filter({ hasText: "Attic Zone now uses detailed airflows." }).waitFor();
    assert.equal(await page.getByRole("textbox", { name: "Loft extract" }).getAttribute("placeholder"), "0",
      "a blank in a detailed Zone reads 0");
    await page.screenshot({ path: path.join(output, "spaces-detailed-notice.png") });
    await zoneB.hover();
    await zoneB.getByRole("button", { name: "From Program: clear every Space's airflows in Attic Zone" }).click();
    const confirm = page.locator("dialog[open]");
    assert.match(await confirm.textContent(), /rates of 1 Space in Attic Zone will be cleared/);
    await page.screenshot({ path: path.join(output, "spaces-from-program.png") });
    await confirm.getByRole("button", { name: "Clear airflows" }).click();
    await page.waitForFunction(() => document.querySelector(
      '.phc-zone-view:not([hidden]) input[aria-label="Loft supply"]').placeholder === "By Program");
    assert.equal(await loft.inputValue(), "", "From Program cleared Loft's rate");
    step("Spaces at panel widths");
    for (const width of [1280, 900, 420, 365]) {
      await page.setViewportSize({ width, height: 900 });
      await settle(page);
      assert(await page.evaluate(() => document.body.scrollWidth <= innerWidth), `no page overflow at ${width}`);
      assert.equal((await paneFacts(page, { floating: [] })).sideways, false, `the tab does not scroll sideways at ${width} (#179)`);
      if (width <= 420) {
        assert(await page.evaluate(() => {
          const mount = document.querySelector(".phc-zone-view:not([hidden]) .phc-table-mount");
          return mount.scrollWidth > mount.clientWidth;
        }), `the table scrolls inside its own mount at ${width}`);
      }
      await page.screenshot({ path: path.join(output, `spaces-${width}.png`) });
    }
    await page.setViewportSize({ width: 1280, height: 900 });
    await page.getByRole("checkbox", { name: "Check Hall" }).check();
    const bar = page.locator(".phc-selection-bar:visible");
    await bar.waitFor();
    assert.equal(await bar.locator(".phc-selection-bar-count").textContent(),
      "1 Space, 2 Volumes, 2 Floor Segments checked");
    assert.equal(await page.getByRole("textbox", { name: "Weighting factor for checked Floor Segments" })
      .getAttribute("placeholder"), "Mixed");
    await page.screenshot({ path: path.join(output, "spaces-checked.png") });
    step("shared bar at real panel sizes");
    // The shared bar at real panel sizes (#188): never over the table's header, always within reach of the
    // pane's scroll, docked beneath the table at the panel minimum.
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      assertPaneFits(await paneFacts(page), "the checked Spaces bar");
      if (width === 360 && height === 520) {
        assert(await bar.evaluate(node => node.classList.contains("is-docked")), "the bar docks at the panel minimum");
      }
    }
    await page.setViewportSize({ width: 1280, height: 900 });

    step("Weighting factor paint");
    // The Weighting factor column's paint: an icon beside 0, 1 and each factor in use starts Mark floor, and
    // while it runs the header shows a pressed glyph that stops it.
    await page.getByRole("checkbox", { name: "Check Hall" }).uncheck();
    await page.getByRole("button", { name: "Weighting factor column menu" }).click();
    const icons = page.locator(".phc-column-menu:visible button[aria-label^='Mark floor at weighting factor']");
    assert(await icons.count() >= 2, "0 and 1 are always offered");
    // The menu fades in once it is placed, a frame after it opens.
    await page.evaluate(async () => {
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
      await Promise.all(document.getAnimations().map(animation => animation.finished));
    });
    await page.screenshot({ path: path.join(output, "spaces-paint-menu.png") });
    await page.locator(".phc-column-menu:visible button[aria-label^='Mark floor at weighting factor 1.']").click();
    assert.equal(await page.locator(".phc-column-menu:visible").count(), 0, "choosing a factor closes the menu");
    const glyph = page.getByRole("button", { name: "Mark floor at Weighting factor 1. Click to stop marking" });
    assert.equal(await glyph.getAttribute("aria-pressed"), "true");
    await page.screenshot({ path: path.join(output, "spaces-marking.png") });
    // Escape unwinds one layer at a time: an open menu first, then the tool.
    await page.getByRole("button", { name: "Weighting factor column menu" }).click();
    await page.locator(".phc-column-menu:visible").waitFor();
    await page.keyboard.press("Escape");
    assert.equal(await page.locator(".phc-column-menu:visible").count(), 0, "Escape closes the menu");
    assert.equal(await glyph.getAttribute("aria-pressed"), "true", "and leaves the tool running");
    await glyph.click();
    await glyph.waitFor({ state: "hidden" });

    step("Spaces modes and the control-row menus");
    // The Spaces modes from their column headers; every mode again in the Colour by menu, pressed while one is on.
    await open(page, "spaces");
    assert.equal(await page.getByRole("button", { name: "Colour by Ventilation" }).count(), 3);
    await page.getByRole("button", { name: "Colour by Height" }).click();
    await page.locator(".phc-zone-view:not([hidden]) button[aria-label='Colour by Height'][aria-pressed='true']")
      .waitFor();
    const colourMenu = page.getByRole("button", { name: "Colour by", exact: true });
    await page.locator(".phc-overview .phc-control-menu button[aria-label='Colour by'][aria-pressed='true']").waitFor();
    const items = page.locator(".phc-action-menu:visible .phc-action-menu-item");
    async function menuTexts(trigger) {
      await trigger.click();
      await items.first().waitFor();
      const texts = await items.allTextContents();
      await page.keyboard.press("Escape");
      return texts;
    }
    const modes = await menuTexts(colourMenu);
    for (const mode of ["Space", "Ventilation", "Weighting factor", "Height"]) {
      assert(modes.includes(mode), `the Colour by menu lists ${mode}`);
    }
    const columnsMenu = page.getByRole("button", { name: "Columns", exact: true });
    assert.deepEqual(await menuTexts(columnsMenu), ["Level", "Net area factor"]);
    await columnsMenu.click();
    await items.filter({ hasText: "Level" }).click();
    await page.locator(".phc-zone-view:not([hidden]) th.col-level:not([hidden])").waitFor();
    assert.deepEqual(await menuTexts(colourMenu), modes, "showing a column leaves the Colour by list as it was");
    await columnsMenu.click();
    await items.filter({ hasText: "Level" }).click();
    // Labels opens while Show Spaces is on, and waits, with its reason as the tooltip, while it is off.
    const settingsMenu = page.getByRole("button", { name: "Spaces view settings", exact: true });
    assert.deepEqual(await menuTexts(settingsMenu), ["Show Spaces", "Selection totals"]);
    assert.deepEqual(await menuTexts(page.getByRole("button", { name: "Labels", exact: true })),
      ["Weighted area (iCFA)", "Net volume", "Supply and extract"]);
    await page.getByRole("button", { name: "Labels", exact: true }).click();
    await items.first().waitFor();
    await page.evaluate(async () => {
      await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
      await Promise.all(document.getAnimations().map(animation => animation.finished));
    });
    await page.screenshot({ path: path.join(output, "spaces-labels-menu.png") });
    await page.keyboard.press("Escape");
    await settingsMenu.click();
    await items.filter({ hasText: "Show Spaces" }).click();
    const waiting = page.locator(".phc-overview .phc-control-menu button[data-icon='tag'][aria-disabled='true']");
    await waiting.waitFor();
    assert.match(await waiting.getAttribute("data-tooltip"), /^Turn on Show Spaces/);
    await waiting.click({ force: true });
    assert.equal(await items.count(), 0, "Labels opens nothing while Show Spaces is off");
    await page.screenshot({ path: path.join(output, "spaces-labels-waiting.png") });
    await settingsMenu.click();
    await items.filter({ hasText: "Show Spaces" }).click();
    await page.locator(".phc-overview .phc-control-menu button[data-icon='tag']:not([aria-disabled])").waitFor();
    await page.getByRole("button", { name: "Colour by Height" }).click();

    step("the control row at panel sizes");
    // The one expansion toggle and the four menus fit the control row at every panel size, on both tabs.
    for (const tab of ["Spaces", "Geometry"]) {
      await page.getByRole("tab", { name: tab, exact: true }).click();
      for (const [width, height] of PANEL_SIZES) {
        await setPanelSize(page, width, height);
        assert.equal((await paneFacts(page, { floating: [] })).sideways, false,
          `${tab} at ${width} x ${height}: the pane does not scroll sideways`);
        const misplaced = await page.evaluate(() => {
          const row = document.querySelector(".phc-overview > .phc-inventory-controls").getBoundingClientRect();
          return [...document.querySelectorAll(".phc-overview .phc-view-expansion, .phc-overview .phc-control-menu")]
            .filter(node => node.offsetParent).filter(node => {
              const box = node.getBoundingClientRect();
              return box.left < row.left || box.right > row.right || box.right > innerWidth;
            }).map(node => node.querySelector("button")?.getAttribute("aria-label") || "Collapse all toggle");
        });
        assert.deepEqual(misplaced, [], `${tab} at ${width} x ${height}: every control stays inside the row`);
        await page.locator(".phc-overview > .phc-inventory-controls").screenshot({
          path: path.join(output, `control-row-${tab.toLowerCase()}-${width}x${height}.png`) });
      }
    }
    await page.setViewportSize({ width: 1280, height: 900 });

    step("Height from solid");
    // Height from solid from a Volume row: the confirmation shows the solid's volume, the floor area and the height.
    await open(page, "spaces");
    await expandAll(page);
    await page.getByRole("button", { name: "Height of Volume 1 from a solid" }).first().click();
    const height = page.locator("dialog:visible");
    await height.waitFor();
    assert.match(await height.textContent(), /becomes 3 m\./);
    await page.screenshot({ path: path.join(output, "spaces-height-from-solid.png") });
    await height.getByRole("button", { name: "Cancel" }).click();

    step("Create Space review");
    // Create Space's review from SketchUp's context menu: it shows the Spaces view under the shared dialog,
    // says what is accepted and why the rest is left out, and Create closes it.
    for (const width of [1280, 420]) {
      await page.setViewportSize({ width, height: 900 });
      await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=spacescreate`);
      const review = page.locator("dialog.phc-create-space");
      await review.waitFor();
      assert.match(await review.textContent(), /A Space is defined by its floor surface plus a height/);
      assert.equal(await review.getByRole("combobox", { name: "Zone" }).inputValue(), "0",
        "the preselected Zone is the first choice");
      assert.match(await review.textContent(), /2 Faces: The Face is one of the Zone's own Faces\./);
      assert(await page.evaluate(() => document.body.scrollWidth <= innerWidth), `no page overflow at ${width}`);
      await page.screenshot({ path: path.join(output, `spaces-create-${width}.png`) });
    }
    await page.setViewportSize({ width: 1280, height: 900 });
    const name = page.locator("dialog.phc-create-space").getByRole("textbox", { name: "Name", exact: true });
    await name.fill("Kitchen");
    await name.press("Enter");
    await page.locator("dialog.phc-create-space").waitFor({ state: "hidden" });

    step("Zones without Spaces");
    // Zones with no Spaces yet: each Zone with one amber No Spaces row beneath it.
    await open(page, "spacesnone");
    assert.equal(await page.locator(".phc-overview .phc-view-count").textContent(), "2 Zones · 0 Spaces");
    assert.equal(await visibleRows(page).count(), 4);
    const noSpaces = page.locator('.phc-zone-view:not([hidden]) tr[data-row-key^=\'["NoSpaces"\'] td.col-name');
    assert.equal(await noSpaces.count(), 2);
    assert.equal(await noSpaces.first().textContent(), "No Spaces");
    assert(await noSpaces.first().evaluate(node => node.parentNode.classList.contains("is-flagged")), "the row is amber");
    // Amber across the whole row: the sticky Actions and Hierarchy cells take the Name cell's amber.
    const backgrounds = await noSpaces.first().evaluate(node => ["col-actions", "col-hierarchy", "col-name"]
      .map(name => getComputedStyle(node.parentNode.querySelector(`td.${name}`)).backgroundColor));
    assert.notEqual(backgrounds[2], "rgba(0, 0, 0, 0)", "the amber shows");
    assert.deepEqual(backgrounds, [backgrounds[2], backgrounds[2], backgrounds[2]], "the amber spans the row");
    await page.screenshot({ path: path.join(output, "spaces-no-spaces.png") });
    step("Spaces outside the building");
    // Spaces outside the Building Group are in no row (#804): each is named under the table with Locate and a
    // command that moves it in, whatever the export's findings are.
    await open(page, "spaces");
    const outside = page.locator(".phc-zone-view:not([hidden]) .phc-space-outside");
    assert.equal(await outside.count(), 0, "a Model with none shows nothing");
    await open(page, "spacesoutside");
    await outside.first().waitFor();
    assert.equal(await outside.count(), 2);
    const kitchen = outside.filter({ hasText: "Space 104 Kitchen is outside the Building Group" });
    const study = outside.filter({ hasText: "Space 202 Study is outside the Building Group" });
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      assert.equal((await paneFacts(page, { floating: [] })).sideways, false,
        `the pane does not scroll sideways at ${width} x ${height}`);
      assert(await outside.evaluateAll(nodes => nodes.every(node => node.scrollWidth <= node.clientWidth)),
        `each line keeps its buttons inside it at ${width} x ${height}`);
      assert(await outside.evaluateAll(nodes => nodes.every(node => new Set([...node.querySelectorAll("button")]
        .map(button => button.getBoundingClientRect().top)).size === 1)),
        `Locate and the move stay side by side at ${width} x ${height}`);
      await page.screenshot({ path: path.join(output, `spaces-outside-${width}x${height}.png`) });
    }
    // At the narrowest size an unbroken name wraps inside its line.
    assert(await study.evaluate(node => {
      const words = node.querySelector("span"), message = words.textContent;
      words.textContent = `Space ${"W".repeat(64)} is outside the Building Group`;
      const fits = node.parentNode.scrollWidth <= node.parentNode.clientWidth;
      words.textContent = message;
      return fits;
    }), "a long unbroken name wraps");
    await page.setViewportSize({ width: 1280, height: 900 });
    const sent = name => page.evaluate(wanted => previewHost.sent.filter(message => message.payload &&
      message.payload.name === wanted).map(message => message.payload), name);
    // Both commands wait while Locate runs, and the pressed button then has its focus back.
    await page.evaluate(() => {
      const answer = previewHost.viewCommand;
      previewHost.viewCommand = function (payload) {
        window.releaseLocate = () => { previewHost.viewCommand = answer; previewHost.viewCommand(payload); };
      };
    });
    const commands = outside.locator("button");
    const stopped = () => commands.evaluateAll(nodes => nodes.map(node => node.disabled));
    await kitchen.getByRole("button", { name: "Locate" }).click();
    assert.deepEqual(await stopped(), [true, true, true, true], "every command waits while one runs");
    await page.evaluate(() => window.releaseLocate());
    await page.waitForFunction(() => !document.querySelector(".phc-space-outside button").disabled);
    assert.deepEqual(await stopped(), [false, false, false, false]);
    assert(await commands.first().evaluate(node => node === document.activeElement), "Locate keeps the focus");
    assert.deepEqual((await sent("ph_composer.spaces.locate")).map(payload => payload.params),
      [{ reference: { space_id: "spc_104", entity_path: [1300] } }]);
    // A held edit stops the move, as it stops a row's own actions.
    const factor = page.getByRole("textbox", { name: "Loft supply" });
    await factor.click();
    await page.keyboard.type("x");
    await page.keyboard.press("Enter");
    await study.getByRole("button", { name: "Move into the building" }).click();
    assert.equal((await sent("ph_composer.spaces.adopt_outside")).length, 0, "nothing is sent over a held edit");
    await factor.press("Escape");
    // A refusal says why and leaves the Space listed.
    await study.getByRole("button", { name: "Move into the building" }).click();
    await page.locator("[data-notice-layer] .phc-floating-notice").filter({ hasText: "Group above it is locked" }).waitFor();
    assert.equal(await outside.count(), 2);
    const revision = await page.evaluate(() => previewHost.revision);
    await kitchen.getByRole("button", { name: "Move into the building" }).click();
    await page.waitForFunction(() => document.querySelectorAll(
      ".phc-zone-view:not([hidden]) .phc-space-outside").length === 1);
    const move = (await sent("ph_composer.spaces.adopt_outside")).pop();
    assert.deepEqual([move.params, move.expected_revision],
      [{ space: { space_id: "spc_104", entity_path: [1300] } }, revision]);
    assert.equal(await page.locator(".phc-overview .phc-view-count").textContent(), "2 Zones · 5 Spaces");
    await page.getByRole("checkbox", { name: "Check Kitchen" }).waitFor();
    await page.screenshot({ path: path.join(output, "spaces-outside-moved.png") });
    step("refused, failed and abandoned commands");
    // Each way the view sends a command (#962): a failure keeps the panel's own notice, with its incident reference
    // and Get help; a refusal gives its reason as a warning. The host's next answer to `name` is replaced.
    await open(page, "spacesoutside");
    const answer = (name, outcome, target = page) => answerNext(target, name, outcome);
    const P = "ph_composer.spaces.";
    const checkedFactor = page.getByRole("textbox", { name: "Weighting factor for checked Floor Segments" });
    const markFloor = async target => {
      await target.getByRole("button", { name: "Weighting factor column menu" }).click();
      await target.locator(".phc-column-menu:visible button[aria-label^='Mark floor at weighting factor 1.']").click();
    };
    const heightFromSolid = async target => {
      await expandAll(target);
      await target.getByRole("button", { name: "Height of Volume 1 from a solid" }).first().click();
    };
    const senders = [
      ["a list command", `${P}adopt_outside`,
        () => kitchen.getByRole("button", { name: "Move into the building" }).click()],
      ["a range edit", `${P}batch_update`, async () => {
        await page.getByRole("textbox", { name: "Living number" }).focus();
        await page.evaluate(() => {
          const data = new DataTransfer();
          data.setData("text/plain", "301\n302");
          document.activeElement.dispatchEvent(new ClipboardEvent("paste",
            { clipboardData: data, bubbles: true, cancelable: true }));
        });
      }],
      ["a selection bar field", `${P}batch_update`, async () => {
        const hall = page.getByRole("checkbox", { name: "Check Hall" });
        if (!await hall.isChecked()) await hall.check();
        await checkedFactor.fill("0.5");
        await checkedFactor.press("Enter");
      }],
      ["Mark floor", `${P}mark_tool.start`, () => markFloor(page)],
      ["Height from solid", `${P}selected_solid`, () => heightFromSolid(page)]
    ];
    const said = page.locator("[data-notice-layer] .phc-floating-notice:not(.phc-recovery)");
    for (const [label, name, press] of senders) {
      for (const outcome of [FAILED, REFUSED]) {
        await answer(name, outcome);
        await press();
        const shown = said.filter({ hasText: outcome.message });
        await shown.waitFor();
        await settle(page);
        const failed = outcome === FAILED;
        assert.equal(await shown.getAttribute("data-tone"), failed ? "error" : "warning",
          `${label}, ${outcome.status}: the notice's tone`);
        assert.equal((await shown.textContent()).includes("Incident PHC-3FA9C1."), failed,
          `${label}, ${outcome.status}: the incident reference`);
        assert.equal(await shown.getByRole("button", { name: "Get help" }).count(), failed ? 1 : 0,
          `${label}, ${outcome.status}: Get help`);
        if (failed && label === "a list command") await page.screenshot({ path: path.join(output, "spaces-failed.png") });
        await shown.getByRole("button", { name: "Dismiss message" }).click();
        await shown.waitFor({ state: "hidden" });
        // A refused bar field keeps what was typed; Escape gives it up before the next command.
        if (label === "a selection bar field") await checkedFactor.press("Escape");
      }
    }
    step("a refused Mark floor stop");
    // A refused stop leaves the tool running: Escape sends another, and a view that is left sends only one (#981).
    // The host's own record, which leaves out a request `answer` took.
    const stops = async () => (await sent(`${P}mark_tool.stop`)).length;
    const marking = page.getByRole("button", { name: /Click to stop marking$/ });
    const refusal = said.filter({ hasText: REFUSED.message });
    await markFloor(page);
    await marking.waitFor();
    const before = await stops();
    await answer(`${P}mark_tool.stop`, REFUSED);
    await page.keyboard.press("Escape");
    await refusal.waitFor();
    assert.equal(await marking.isVisible(), true, "the tool is still running");
    await page.screenshot({ path: path.join(output, "spaces-mark-stop-refused.png") });
    // The warning takes one Escape to close, as every notice does; the next is the tool's.
    await page.keyboard.press("Escape");
    await refusal.waitFor({ state: "hidden" });
    await page.keyboard.press("Escape");
    await marking.waitFor({ state: "hidden" });
    assert.equal(await stops(), before + 1, "Escape sends the stop again");
    await markFloor(page);
    await marking.waitFor();
    await answer(`${P}mark_tool.stop`, REFUSED);
    await page.getByRole("tab", { name: "Geometry", exact: true }).click();
    await refusal.waitFor();
    for (let publication = 0; publication < 3; publication += 1) await page.evaluate(() => previewHost.snapshot());
    await settle(page);
    assert.equal(await stops(), before + 1, "a hidden view does not repeat a refused stop");
    await page.getByRole("tab", { name: "Spaces", exact: true }).click();
    await marking.click();
    await marking.waitFor({ state: "hidden" });
    // Leaving the Zones tab stops the tool as leaving the view does (#1018).
    await markFloor(page);
    await marking.waitFor();
    const running = await stops();
    await page.getByRole("button", { name: "Climate", exact: true }).click();
    await page.waitForFunction(() => !previewHost.markTool.active);
    await page.evaluate(() => previewHost.snapshot());
    assert.equal(await stops(), running + 1, "one stop on leaving the Zones tab");
    await page.getByRole("button", { name: "Zones", exact: true }).click();
    assert.equal(await marking.isVisible(), false, "nothing is marking on return");
    await page.screenshot({ path: path.join(output, "spaces-mark-left.png") });
    // A request the user stops waiting for has no notice of the panel's own, so the view says so.
    const patient = await newPage({ viewport: { width: 1280, height: 900 } });
    await patient.clock.install();
    await open(patient, "spacesoutside");
    const outsideLocate = patient.locator(".phc-space-outside").first().getByRole("button", { name: "Locate" });
    const unknown = patient.locator("[data-notice-layer] .phc-floating-notice:not(.phc-recovery)")
      .filter({ hasText: "PH-Composer stopped waiting for this" });
    for (const [label, name, press] of [["Locate", `${P}locate`, () => outsideLocate.click()],
      ["Mark floor", `${P}mark_tool.start`, () => markFloor(patient)],
      ["Height from solid", `${P}selected_solid`, () => heightFromSolid(patient)]]) {
      await answer(name, null, patient);
      await press();
      await patient.clock.runFor(21000);
      await patient.getByRole("button", { name: "Stop waiting" }).click();
      await unknown.waitFor();
      assert.equal(await unknown.getAttribute("data-tone"), "warning", `${label}: the abandoned request's notice`);
      assert.equal(await outsideLocate.isEnabled(), true, `${label}: the view's commands are ready again`);
      await unknown.getByRole("button", { name: "Dismiss message" }).click();
      await unknown.waitFor({ state: "hidden" });
    }
    await patient.close();

    step("empty Model");
    // An empty Model: no rows, and the empty table says what to do first.
    await open(page, "spacesempty");
    assert.equal(await visibleRows(page).count(), 0);
    assert.match(await page.locator(".phc-zone-view:not([hidden]) .phc-empty").textContent(), /^No Zones yet\./);

    step("300 Spaces unit switch");
    // 300 Spaces: the median of five unit switches, each from the press to the repainted header, with the
    // Zones open (the default) and with every row open.
    await open(page, "spaceslarge");
    const measure = async label => {
      const times = [];
      for (let run = 0; run < 5; run += 1) {
        // Each run switches to the other system from the one shown, and stops once the changed table has had a
        // frame to paint in; a header that never changes fails within ten seconds rather than hanging the run.
        times.push(await page.evaluate(async () => {
          const header = () => document.querySelector(".phc-zone-view:not([hidden]) th.col-v_sup_m3h");
          const system = header().textContent.includes("cfm") ? "SI" : "IP";
          const unit = system === "IP" ? "cfm" : "m³/h";
          const frame = () => new Promise(resolve => requestAnimationFrame(() => resolve()));
          const start = performance.now();
          document.querySelector(`[data-unit-system="${system}"]`).click();
          while (!header().textContent.includes(unit)) {
            if (performance.now() - start > 10000) throw new Error("The unit header did not change.");
            await new Promise(resolve => setTimeout(resolve, 0));
          }
          await frame();
          await frame();
          return performance.now() - start;
        }));
      }
      times.sort((a, b) => a - b);
      console.log(`Spaces unit switch, 300 Spaces, ${label}: median ${times[2].toFixed(0)} ms ` +
        `(runs ${times.map(time => time.toFixed(0)).join(", ")} ms)`);
    };
    await measure("Zones open");
    await expandAll(page);
    await measure("every row open");
    return `Spaces browser checks passed; evidence in ${output}`;
});
