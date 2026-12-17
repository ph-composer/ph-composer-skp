/* Project details on the Climate tab: the contributed card, the pane with none and with many entered, and the
   dialog, which sends only the fields changed, the year as a number and Owner = Client as true or null, and keeps what was typed when the Model changed first. At the panel's
   three sizes. Browser evidence, not host acceptance. */
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { check } = require("./support/browser_evidence.cjs");
const { PANEL_SIZES, setPanelSize, paneFacts } = require("./support/pane_fit.cjs");
const output = process.env.PH_COMPOSER_PREVIEW_EVIDENCE ||
  fs.mkdtempSync(path.join(os.tmpdir(), "ph-composer-project-"));
const port = process.env.UI_PREVIEW_PORT || "8765";
fs.mkdirSync(output, { recursive: true });
const UPDATE = "ph_composer.project.details.update";

check({ name: "project-details", output }, async ({ newPage, step }) => {
  const page = await newPage({ viewport: { width: 1280, height: 800 } });
  const pane = page.locator("[data-pane='climate']");
  const card = pane.locator("[data-card='project']");
  const details = pane.locator(".project-details");
  const dialog = page.locator("dialog.project-details-dialog");
  const field = name => dialog.getByLabel(name, { exact: true });
  const save = dialog.getByRole("button", { name: "Save", exact: true });
  const sent = () => page.evaluate(n => window.previewHost.sent.filter(m => m.payload && m.payload.name === n)
    .map(m => m.payload.params), UPDATE);
  const open = async fixture => {
    await page.goto(`http://127.0.0.1:${port}/tools/ui-preview/?fixture=${fixture}`);
    await page.locator("[data-tab='climate']").click();
    await card.waitFor();
    await card.click();
  };
  const everySize = async (name, look) => {
    for (const [width, height] of PANEL_SIZES) {
      await setPanelSize(page, width, height);
      await look(width, height);
      await page.screenshot({ path: path.join(output, `${name}-${width}.png`) });
    }
    await setPanelSize(page, 1280, 800);
  };
  const paneFits = async width => {
    const facts = await paneFacts(page, { floating: [], header: null });
    assert.equal(facts.sideways, false, `the pane scrolls sideways at ${width}`);
  };
  const dialogFits = async width => {
    const box = await dialog.boundingBox();
    assert.ok(box.x >= 0 && box.x + box.width <= width + 0.5, `the dialog fits at ${width}`);
    assert.equal(await dialog.evaluate(node => node.scrollWidth > node.clientWidth), false,
      `the dialog scrolls sideways at ${width}`);
  };

  step("the card follows Site location; with none entered the pane says where the details go");
  await open("climateset");
  assert.deepEqual(await pane.locator(".phc-source-card").evaluateAll(cards =>
    cards.slice(0, 2).map(node => node.getAttribute("data-card"))), ["site", "project"]);
  assert.equal(await card.locator(".phc-source-card-chip").textContent(), "None entered");
  await details.getByText("leave with every export").waitFor();
  await everySize("project-empty", paneFits);

  step("one Save sends only the fields typed, trimmed, guarded by what they held");
  await pane.locator(".phc-heading").getByRole("button", { name: "Edit Project Details…" }).click();
  await dialog.waitFor();
  assert.equal(await save.isDisabled(), true);
  await field("Building name").fill("  Example House ");
  await field("Client email").fill("alder@example.com");
  await everySize("project-dialog", dialogFits);
  await field("Client email").press("Enter");
  await dialog.waitFor({ state: "detached" });
  assert.deepEqual(await sent(), [{ values: { building_name: "Example House", client_email: "alder@example.com" },
    expected_values: { building_name: null, client_email: null } }]);
  await card.getByText("Example House").waitFor();
  await details.getByText("alder@example.com").waitFor();

  step("Cancel writes nothing, and a cleared field is sent as null");
  await pane.getByRole("button", { name: "Edit Project Details…" }).click();
  await field("Owner name").fill("Nobody");
  await dialog.getByRole("button", { name: "Cancel" }).click();
  await dialog.waitFor({ state: "detached" });
  await pane.getByRole("button", { name: "Edit Project Details…" }).click();
  assert.equal(await field("Owner name").inputValue(), "");
  await field("Client email").fill("");
  await save.click();
  await dialog.waitFor({ state: "detached" });
  assert.deepEqual((await sent()).slice(1), [{ values: { client_email: null },
    expected_values: { client_email: "alder@example.com" } }]);

  step("a save refused because the Model changed keeps the typing and can be sent again");
  await pane.getByRole("button", { name: "Edit Project Details…" }).click();
  await field("Building city").fill("Northfield");
  // SketchUp answers after the send returns; the preview host would answer inside it.
  await page.evaluate(() => {
    const now = window.sketchup.ph_composer_message;
    window.sketchup.ph_composer_message = text => setTimeout(() => now(text), 0);
    window.previewHost.project.building_name = "Renamed House";
    window.previewHost.project.building_city = "Elsewhere";
  });
  await save.click();
  await dialog.getByText("What you typed is kept.").waitFor();
  assert.equal(await field("Building city").inputValue(), "Northfield");
  await page.evaluate(() => {
    window.previewHost.revision += 1;
    window.previewHost.snapshot();
  });
  await page.waitForFunction(() =>
    document.querySelector("[aria-label='Building name']").value === "Renamed House");
  assert.equal(await field("Building city").inputValue(), "Northfield");
  await page.screenshot({ path: path.join(output, "project-dialog-refused.png") });

  step("a second change after that is refused again, never written over");
  await page.evaluate(() => {
    window.previewHost.project.building_city = "Third Town";
    window.previewHost.revision += 1;
    window.previewHost.snapshot();
  });
  await save.click();
  await dialog.getByText("What you typed is kept.").waitFor();
  assert.equal(await page.evaluate(() => window.previewHost.project.building_city), "Third Town");
  await page.evaluate(() => window.previewHost.snapshot());
  await page.waitForFunction(() => document.querySelector(".project-details-dialog .cell-error").textContent
    .includes("What you typed is kept."));
  await save.click();
  await dialog.waitFor({ state: "detached" });
  assert.deepEqual((await sent()).at(-1), { values: { building_city: "Northfield" },
    expected_values: { building_city: "Third Town" } });

  step("a value an agent stored with spaces around it is not rewritten by an unrelated save");
  await page.evaluate(() => {
    window.previewHost.project.owner_name = "  Padded Owner ";
    window.previewHost.revision += 1;
    window.previewHost.snapshot();
  });
  await pane.getByRole("button", { name: "Edit Project Details…" }).click();
  assert.equal(await save.isDisabled(), true);
  await field("Owner city").fill("Northfield");
  await save.click();
  await dialog.waitFor({ state: "detached" });
  assert.deepEqual((await sent()).at(-1), { values: { owner_city: "Northfield" },
    expected_values: { owner_city: null } });

  step("the project name, a four-digit year and the Owner = Client box are sent as METr takes them");
  await pane.getByRole("button", { name: "Edit Project Details…" }).click();
  await field("Project name").fill("Example Project");
  await field("Building year of construction").fill("193");
  assert.equal(await save.isDisabled(), true, "a year that is not four digits cannot be saved");
  await field("Building year of construction").fill("0999");
  assert.equal(await save.isDisabled(), true, "a year before 1000 cannot be saved");
  await field("Building year of construction").fill("");
  await field("Building year of construction").pressSequentially("1e");
  assert.equal(await save.isDisabled(), true, "text that is not a number cannot be saved");
  await field("Building year of construction").fill("1931");
  await field("Owner = Client").check();
  await page.screenshot({ path: path.join(output, "project-dialog-year-owner.png") });
  await save.click();
  await dialog.waitFor({ state: "detached" });
  assert.deepEqual((await sent()).at(-1), {
    values: { project_name: "Example Project", building_year_constructed: 1931, owner_is_client: true },
    expected_values: { project_name: null, building_year_constructed: null, owner_is_client: null } });
  await card.getByText("Example Project").waitFor();
  await pane.getByRole("button", { name: "Edit Project Details…" }).click();
  assert.equal(await field("Building year of construction").inputValue(), "1931");
  await field("Owner = Client").uncheck();
  await save.click();
  await dialog.waitFor({ state: "detached" });
  assert.deepEqual((await sent()).at(-1), { values: { owner_is_client: null },
    expected_values: { owner_is_client: true } });

  step("long names and addresses wrap at the three sizes");
  await open("climateproject");
  await details.getByText("555-0101").waitFor();
  assert.equal(await details.getByText("Nothing entered").count(), 1);
  await everySize("project-entered", paneFits);
});
