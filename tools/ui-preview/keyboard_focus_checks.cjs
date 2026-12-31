/* Keyboard focus and screen-reader status checks across panel surfaces (K1–K7, #1008). */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, paneFacts, setPanelSize } = require("./support/pane_fit.cjs");

const port = process.env.UI_PREVIEW_PORT || "8765";
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "phc-keyboard-focus-"));
fs.mkdirSync(output, { recursive: true });

check({ name: "keyboard_focus", output }, async ({ newPage, step }) => {
  step("K1: Export tab preserves focus across start, status repaints, and completion");
  {
    const page = await newPage({ viewport: { width: 1280, height: 800 } });
    await page.route("**/favicon.ico", route => route.fulfill({ status: 204 }));
    await page.addInitScript(() => {
      window.sent = [];
      window.sketchup = { ph_composer_message: message => window.sent.push(JSON.parse(message)) };
    });
    await page.goto(`http://127.0.0.1:${port}/src/ph_composer/html/index.html`);
    const deliver = (type, payload) => page.evaluate(([kind, body]) => {
      PhComposerUI.get("panel").receive({ type: kind, payload: body });
    }, [type, payload]);
    const sent = type => page.evaluate(kind => window.sent.filter(message => message.type === kind), type);
    await deliver("panel.snapshot", {
      product: "PH-Composer", version: "0.1.0-dev", session: "session-k1", revision: 1,
      build: { build: "0123456789ab", commit: null }, file_name: "model.skp", edit_path: [], sections: {},
      preferences: { unit_system: "SI", dimension_formats: {}, number_format: { decimal: ".", locale: "en-US" } }
    });
    await page.evaluate(() => PhComposerUI.get("panel").showTab("export"));
    const preflight = (await sent("export.preflight")).pop();
    const latest = (await sent("export.latest")).pop();
    await deliver("export.result", {
      request_id: preflight.payload.request_id, session: "session-k1",
      outcome: { status: "completed", value: {
        findings: [], exporters: [{ name: "metr", label: "METr", format: "METr JSON" }], repairs: []
      } }
    });
    await deliver("export.result", {
      request_id: latest.payload.request_id, session: "session-k1",
      outcome: { status: "completed", value: null }
    });
    const pane = page.locator("[data-section='export']");
    // Cancelled destination picker returns focus to the pressed Export button.
    const metr = pane.getByRole("button", { name: "Export METr…", exact: true });
    await metr.focus();
    await metr.press("Enter");
    await page.waitForTimeout(20);
    const cancelledStart = (await sent("export.start")).pop();
    await deliver("export.result", {
      request_id: cancelledStart.payload.request_id, session: "session-k1",
      outcome: { status: "cancelled", message: "Export cancelled." }
    });
    assert.equal(await page.evaluate(() => document.activeElement?.textContent), "Export METr…",
      "K1: cancelled start returns focus to Export METr…");

    // Starting an export moves focus to Cancel export, which survives status poll repaints.
    const hbjson = pane.getByRole("button", { name: "Export HBJSON…", exact: true });
    await hbjson.focus();
    await hbjson.press("Enter");
    await page.waitForTimeout(20);
    const start = (await sent("export.start")).pop();
    await deliver("export.result", {
      request_id: start.payload.request_id, session: "session-k1",
      outcome: { status: "completed", value: { task_id: "task-k1", stage: "reading", cancellable: true, outcome: null } }
    });
    assert.equal(await page.evaluate(() => document.activeElement?.textContent), "Cancel export",
      "K1: active export moves focus to Cancel export");

    await page.waitForFunction(() => window.sent.some(message => message.type === "export.status"));
    const poll = (await sent("export.status")).pop();
    await deliver("export.result", {
      request_id: poll.payload.request_id, session: "session-k1",
      outcome: {
        status: "completed",
        value: { task_id: "task-k1", stage: "translating", cancellable: true, outcome: null }
      }
    });
    assert.equal(await page.evaluate(() => document.activeElement?.textContent), "Cancel export",
      "K1: Cancel export keeps focus across status poll repaint");
    await page.screenshot({ path: path.join(output, "k1-export-cancel.png") });

    // Cancelling returns focus to Export HBJSON… once the task ends.
    await page.keyboard.press("Enter");
    await page.waitForTimeout(20);
    const cancelReq = (await sent("export.cancel")).pop();
    await deliver("export.result", {
      request_id: cancelReq.payload.request_id, session: "session-k1",
      outcome: {
        status: "completed",
        value: { task_id: "task-k1", stage: "finished", cancellable: false,
          outcome: { status: "cancelled", message: "Export cancelled." } }
      }
    });
    assert.equal(await page.evaluate(() => document.activeElement?.textContent), "Export HBJSON…",
      "K1: cancelling returns focus to Export HBJSON…");
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K1 Export ${width}x${height}: no horizontal scroll`);
    }
    await page.close();
  }

  step("K2: Assembly Builder keeps focus on toolbar actions across Assembly changes");
  {
    const page = await newPage({ viewport: { width: 1280, height: 900 } });
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=builder`);
    await page.locator("[data-tab='assemblies']").click();
    await page.getByRole("button", { name: "Open Wall", exact: true }).click();
    const editor = page.locator(".assembly-editor");
    await editor.getByRole("button", { name: "Back to Assemblies", exact: true }).waitFor();

    // Delay Assembly actions by 20 ms so Chromium runs its deferred blur on disabled toolbar buttons.
    await page.evaluate(() => {
      const orig = window.sketchup.ph_composer_message;
      window.sketchup.ph_composer_message = function (raw) {
        const message = JSON.parse(raw);
        if (message.type === "action.invoke") {
          setTimeout(() => orig(raw), 20);
          return;
        }
        return orig(raw);
      };
    });

    const zoomIn = editor.getByRole("button", { name: "Zoom in", exact: true });
    await zoomIn.focus();
    await zoomIn.press("Enter");
    assert.equal(await page.evaluate(() => document.activeElement?.getAttribute("aria-label")), "Zoom in",
      "K2: Zoom in keeps focus across stage rebuild");

    const more = editor.getByRole("button", { name: "More drawing actions", exact: true });
    await more.focus();
    await more.press("Enter");
    const flip = editor.locator("[data-builder-action='layers.flip_orientation']");
    await flip.waitFor();
    await flip.focus();
    await flip.press("Enter");
    await page.waitForFunction(() => window.previewHost.assemblies.records[0].values.orientation === "last_layer_outside");
    assert.equal(await page.evaluate(() => document.activeElement?.getAttribute("aria-label")), "More drawing actions",
      "K2: More drawing actions regains focus after async Assembly mutation");
    await page.screenshot({ path: path.join(output, "k2-builder-toolbar.png") });

    // Layer tools handoffs under delayed replies: Move Layer stays in reopened bubble, Air barrier returns
    // to the Layer gear, and confirmed Delete Layer moves focus to a surviving hit target.
    const gear = editor.locator("[data-layer-tools-trigger='lyr_studs_0']");
    await gear.focus();
    await gear.press("Enter");
    const moveOut = editor.getByRole("button", { name: "Move outward", exact: true });
    await moveOut.waitFor();
    await moveOut.focus();
    await moveOut.press("Enter");
    // Orientation was flipped to last_layer_outside above, so Move outward moves lyr_studs_0 to the last index.
    await page.waitForFunction(() => window.previewHost.assemblies.records[0].values.layers[2].id === "lyr_studs_0");
    assert.equal(await page.evaluate(() => document.activeElement?.getAttribute("aria-label")), "Move outward",
      "K2: Move outward keeps focus inside the reopened Layer tools bubble");

    const barrier = editor.getByRole("button", { name: "Exterior face air barrier", exact: true });
    await barrier.focus();
    await barrier.press("Enter");
    await page.waitForFunction(() => window.previewHost.assemblies.records[0].values.air_barrier?.layer_id === "lyr_studs_0");
    assert.equal(await page.evaluate(() => document.activeElement?.getAttribute("data-layer-tools-trigger")),
      "lyr_studs_0", "K2: setting Air barrier returns focus to the Layer tools gear");

    await page.keyboard.press("Enter");
    const deleteLayer = editor.getByRole("button", { name: "Delete Layer", exact: true });
    await deleteLayer.waitFor();
    await deleteLayer.focus();
    await deleteLayer.press("Enter");
    const confirm = editor.getByRole("dialog", { name: "Delete Layer", exact: true });
    await confirm.waitFor();
    const confirmDelete = confirm.getByRole("button", { name: "Delete Layer", exact: true });
    await confirmDelete.focus();
    await confirmDelete.press("Enter");
    await page.waitForFunction(() => window.previewHost.assemblies.records[0].values.layers.length === 2);
    assert.equal(await page.evaluate(() => document.activeElement?.classList.contains("assembly-hit-target")), true,
      "K2: confirmed Delete Layer moves focus to a surviving hit target");

    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K2 Builder ${width}x${height}: no horizontal scroll`);
    }
    await page.close();
  }

  step("K3: Window Types placement anchor regains focus after async re-arm; Stop placing returns to Place");
  {
    const page = await newPage({ viewport: { width: 1280, height: 900 } });
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=windows`);
    await page.getByRole("button", { name: "Window Types", exact: true }).click();
    const pane = page.locator("[data-pane=windows]");
    await pane.getByRole("button", { name: "Place", exact: true }).click();
    await pane.getByRole("button", { name: "Stop placing", exact: true }).waitFor();

    // Hold place_tool replies deterministically so the check observes the disabled button and Chromium's blur
    // before releasing the reply.
    await page.evaluate(() => {
      const orig = window.sketchup.ph_composer_message;
      window.__heldPlacementReplies = [];
      window.__releasePlacementReply = () => {
        const next = window.__heldPlacementReplies.shift();
        if (next) next();
      };
      window.sketchup.ph_composer_message = function (raw) {
        const message = JSON.parse(raw);
        if (message.type === "view.invoke" && message.payload.name.startsWith("ph_composer.windows.place_tool.")) {
          window.__heldPlacementReplies.push(() => orig(raw));
          return;
        }
        return orig(raw);
      };
    });

    const anchorBtn = pane.getByRole("button", { name: "Placement anchor: Sill center", exact: true });
    await anchorBtn.focus();
    await anchorBtn.press("Enter");
    const headRight = pane.getByRole("dialog", { name: "Placement anchor", exact: true })
      .getByRole("button", { name: "Head right", exact: true });
    await headRight.focus();
    await headRight.press("Enter");
    await page.waitForFunction(() => window.__heldPlacementReplies.length === 1 &&
      document.querySelector("[aria-label='Placement anchor: Head right']")?.disabled === true &&
      document.activeElement !== document.querySelector("[aria-label='Placement anchor: Head right']"));
    await page.evaluate(() => window.__releasePlacementReply());
    await page.waitForFunction(() => document.querySelector("[aria-label='Placement anchor: Head right']")?.disabled === false);
    assert.equal(await page.evaluate(() => document.activeElement?.getAttribute("aria-label")),
      "Placement anchor: Head right", "K3: anchor button regains focus after async re-arm");
    await page.screenshot({ path: path.join(output, "k3-windows-anchor.png") });

    const stopBtn = pane.getByRole("button", { name: "Stop placing", exact: true });
    await stopBtn.focus();
    await stopBtn.press("Enter");
    await page.waitForFunction(() => window.__heldPlacementReplies.length === 1 &&
      document.querySelector(".window-placement button")?.disabled === true &&
      document.activeElement !== document.querySelector(".window-placement button"));
    await page.evaluate(() => window.__releasePlacementReply());
    await stopBtn.waitFor({ state: "hidden" });
    assert.equal(await page.evaluate(() => document.activeElement?.textContent), "Place",
      "K3: Stop placing moves focus to Place");

    // Starting placement from the Schedule subtab, scrolling the row out of view, and stopping returns focus
    // to that row's Place action and scrolls it back into view.
    await pane.getByRole("tab", { name: "Schedule", exact: true }).click();
    const schedPlace = pane.getByRole("button", { name: "Place Three elements", exact: true });
    await schedPlace.waitFor();
    await schedPlace.focus();
    await schedPlace.press("Enter");
    await page.waitForFunction(() => window.__heldPlacementReplies.length === 1);
    await page.evaluate(() => window.__releasePlacementReply());
    await stopBtn.waitFor();
    const scrolledAway = await page.evaluate(() => {
      const scroller = document.querySelector("[data-pane=windows] .window-schedule .phc-table-mount");
      const table = scroller && scroller.querySelector("table");
      const btn = document.querySelector("[aria-label='Place Three elements']");
      if (!scroller || !table || !btn) return false;
      scroller.style.maxHeight = "124px";
      table.style.marginBottom = "400px";
      scroller.scrollTop = scroller.scrollHeight;
      return btn.getBoundingClientRect().bottom <= scroller.getBoundingClientRect().top;
    });
    assert.equal(scrolledAway, true, "K3: originating Schedule Place button scrolled out of view before Stop");
    await stopBtn.focus();
    await stopBtn.press("Enter");
    await page.waitForFunction(() => window.__heldPlacementReplies.length === 1);
    await page.evaluate(() => window.__releasePlacementReply());
    await stopBtn.waitFor({ state: "hidden" });
    const schedRestored = await page.evaluate(() => {
      const active = document.activeElement;
      const scroller = document.querySelector("[data-pane=windows] .window-schedule .phc-table-mount");
      const thead = scroller && scroller.querySelector("thead");
      const box = active && active.getBoundingClientRect();
      const view = scroller && scroller.getBoundingClientRect();
      const headerBottom = thead ? thead.getBoundingClientRect().bottom : (view ? view.top : 0);
      return {
        label: active ? active.getAttribute("aria-label") : null,
        inView: Boolean(box && view && box.top >= headerBottom - 1 && box.bottom <= view.bottom + 1)
      };
    });
    assert.equal(schedRestored.label, "Place Three elements",
      "K3: Stop placing on Schedule returns focus to the originating Place action");
    assert.equal(schedRestored.inView, true,
      "K3: Stop placing on Schedule scrolls an offscreen originating Place button back into view");
    await page.evaluate(() => {
      const scroller = document.querySelector("[data-pane=windows] .window-schedule .phc-table-mount");
      const table = scroller && scroller.querySelector("table");
      if (scroller) scroller.style.maxHeight = "";
      if (table) table.style.marginBottom = "";
    });
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K3 Windows ${width}x${height}: no horizontal scroll`);
    }
    await page.close();
  }

  step("K4: Assemblies + New Assembly regains focus after a refused create");
  {
    const page = await newPage({ viewport: { width: 1280, height: 900 } });
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=inventories`);
    await page.locator("[data-tab='assemblies']").click();
    const assemblies = page.locator("[data-section='assemblies']");
    await page.evaluate(() => {
      const orig = window.sketchup.ph_composer_message;
      window.sketchup.ph_composer_message = function (raw) {
        const message = JSON.parse(raw);
        if (message.type === "action.invoke" && message.payload.name === "ph_composer.assemblies.assemblies.create") {
          setTimeout(() => {
            PhComposerUI.get("panel").receive({
              type: "action.result",
              payload: {
                request_id: message.payload.request_id,
                session: window.previewHost.session,
                outcome: { status: "refused", code: "validation.failed", message: "Refused for test." }
              }
            });
          }, 20);
          return;
        }
        return orig(raw);
      };
    });
    const createBtn = assemblies.getByRole("button", { name: "+ New Assembly", exact: true });
    await createBtn.focus();
    await createBtn.press("Enter");
    await page.locator(".phc-floating-notice").getByText("Refused for test.").waitFor();
    await page.waitForFunction(() => !document.querySelector("[data-section='assemblies'] .phc-heading button").disabled);
    assert.equal(await page.evaluate(() => document.activeElement?.textContent), "+ New Assembly",
      "K4: + New Assembly regains focus after refusal");
    await page.screenshot({ path: path.join(output, "k4-assemblies-refused.png") });
    await page.close();
  }

  step("K5: Zones / Geometry Show all moves focus to the first newly revealed unclassified Face");
  {
    const page = await newPage({ viewport: { width: 1280, height: 900 } });
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=authoring`);
    await page.evaluate(() => {
      const z = window.previewHost.zones[0];
      for (let i = 0; i < 60; i += 1) {
        window.previewHost.faces.push({
          state: "unclassified",
          area_m2: 1.5,
          reference: {
            zone_id: z.reference.zone_id,
            zone_path: z.reference.zone_path,
            entity_id: 9000 + i,
            entity_path: [9000 + i]
          },
          values: { face_type: null, boundary_condition: null, assembly_id: null }
        });
      }
      window.previewHost.snapshot();
    });
    const table = page.locator(".phc-overview .phc-table");
    const showAll = table.locator("tr[data-row-key*='More'] .row-target");
    await showAll.waitFor();
    await showAll.focus();
    await showAll.press("Enter");
    await showAll.waitFor({ state: "detached" });
    const focused = await page.evaluate(() => {
      const el = document.activeElement;
      const tr = el && el.closest ? el.closest("tr[data-row-key]") : null;
      return {
        isRowTarget: Boolean(el && el.classList.contains("row-target")),
        rowKey: tr ? tr.getAttribute("data-row-key") : null
      };
    });
    assert.equal(focused.isRowTarget, true, "K5: Show all moves focus to a Face row target");
    assert.ok(focused.rowKey && focused.rowKey.includes("9049"),
      `K5: expected focus on the 51st unclassified Face (entity 9049), got ${focused.rowKey}`);
    await page.screenshot({ path: path.join(output, "k5-zones-show-all.png") });
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K5 Zones ${width}x${height}: no horizontal scroll`);
    }
    await page.close();
  }

  step("K6: table sort toggle and column-menu sort announce the new order");
  {
    const page = await newPage({ viewport: { width: 1280, height: 800 } });
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=inventories`);
    await page.locator("[data-tab='assemblies']").click();
    const assemblies = page.locator("[data-section='assemblies']");
    const sortStatus = assemblies.locator(".phc-inventory-controls .phc-sr-only[role='status']");
    assert.equal(await sortStatus.textContent(), "", "sort live region starts empty");
    const toggle = assemblies.locator(".phc-view-direction");
    await toggle.focus();
    await toggle.press("Enter");
    assert.equal(await sortStatus.textContent(), "Ordered by Name, descending.");
    await toggle.press("Enter");
    assert.equal(await sortStatus.textContent(), "Ordered by Name, ascending.");
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K6 Assemblies ${width}x${height}: no horizontal scroll`);
    }
    await setPanelSize(page, 1280, 800);
    await page.screenshot({ path: path.join(output, "k6-assemblies-sort.png") });
    await page.close();

    const zones = await newPage({ viewport: { width: 1280, height: 800 } });
    await zones.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=authoring`);
    const zoneSortStatus = zones.locator(".phc-overview .phc-inventory-controls .phc-sr-only[role='status']");
    assert.equal(await zoneSortStatus.textContent(), "");
    const openColumnSort = async (field, item) => {
      const trigger = zones.locator(`.phc-overview .phc-zone-view:not([hidden]) th.col-${field}`)
        .getByRole("button", { name: /column menu/i });
      await trigger.focus();
      await trigger.press("Enter");
      await zones.locator(".phc-column-menu:visible").getByRole("button", { name: item, exact: true }).click();
    };
    await openColumnSort("name", "Sort Z to A");
    assert.equal(await zoneSortStatus.textContent(), "Ordered by Name, descending.");
    // Switching to Spaces clears the shared status so applying Name Z to A there writes a fresh announcement.
    await zones.locator(".phc-view-tabs").getByRole("tab", { name: "Spaces", exact: true }).click();
    assert.equal(await zoneSortStatus.textContent(), "", "switching Zone views clears the prior sort announcement");
    await openColumnSort("name", "Sort Z to A");
    assert.equal(await zoneSortStatus.textContent(), "Ordered by Name, descending.");
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(zones, width, height);
      const facts = await paneFacts(zones, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K6 Zones ${width}x${height}: no horizontal scroll`);
    }
    await zones.close();
  }

  step("K7: Library sidebar count announces through an always-exposed role=status live region");
  {
    const page = await newPage({ viewport: { width: 1280, height: 800 } });
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=libraries`);
    await page.evaluate(() => { window.previewHost.holdLibraryLoads = true; });
    await page.locator("[data-tab='library']").click();
    const sidebar = page.locator("[data-section='library']")
      .getByRole("tabpanel", { name: "Materials", exact: true })
      .locator(".library-sidebar-root");
    const countStatus = sidebar.locator(".library-sidebar-content > .phc-sr-only[role='status']");
    await sidebar.getByLabel("Library source", { exact: true }).selectOption("synthetic");
    await sidebar.locator(".library-sidebar-list").getByText("Loading library…", { exact: true }).waitFor();
    assert.equal(await countStatus.evaluate(node => !node.hidden), true,
      "live region stays exposed while the first catalog page loads");
    assert.equal(await countStatus.textContent(), "");
    await page.evaluate(() => window.previewHost.finishLibraryLoad("synthetic"));
    await sidebar.locator("small.muted").getByText("2 shown · 2 in library", { exact: true }).waitFor();
    assert.equal(await countStatus.textContent(), "2 shown · 2 in library");
    await sidebar.getByLabel("Search material library", { exact: true }).fill("fiber");
    assert.equal(await countStatus.textContent(), "1 shown · 2 in library");
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      const facts = await paneFacts(page, { floating: [], header: null });
      assert.equal(facts.sideways, false, `K7 Library ${width}x${height}: no horizontal scroll`);
    }
    await setPanelSize(page, 1280, 800);
    await page.screenshot({ path: path.join(output, "k7-library-sidebar.png") });
    await page.close();
  }

  return `Keyboard focus and announcement checks passed (K1–K7); evidence: ${output}`;
});
