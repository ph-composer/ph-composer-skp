"use strict";
/* global Mockup, PhComposerUI */
/* exported JOURNEYS, init, render, STEPS */

PhComposerUI.start();
const overlay = PhComposerUI.get("overlay");
const dom = PhComposerUI.get("dom");
const icons = PhComposerUI.get("icons");
const byId = id => document.getElementById(id);
const tabs = ["Climate", "Zones", "Programs", "Assemblies", "Window Types", "Thermal Bridges",
  "Mechanical", "Library", "Export"];
const incident = "PHC-3FA9C1";
const sample = "When I switch to the Export tab after updating an Assembly, it takes a moment for the readiness checks to refresh.";

const JOURNEYS = [
  { title: "Send", hint: "Open the speech bubble in the header and send a sample message." },
  { title: "Offline", hint: "The first send simulates a connection failure. Try again to complete it." },
  { title: "No Model", hint: "The speech bubble is still available." },
  { title: "Help", hint: "Open Help &amp; Diagnostics for an example incident handoff." }
];

const notice = overlay.floatingNotice(document.body);
byId("notice-layer").append(notice);
overlay.attachTooltip(document.body);
byId("open-help").innerHTML = icons.svgIcon("help", 16);
byId("open-setup").innerHTML = icons.svgIcon("settings", 16);

const dialog = overlay.formDialog("feedback-dialog", closeFeedback);
dialog.append(byId("feedback-content").content.cloneNode(true));
document.body.append(dialog);
const form = byId("feedback-form");
const fields = form.querySelector("fieldset");
const message = byId("message");
const email = byId("reply-to");
const diagnostics = byId("include-diagnostics");
const status = byId("feedback-status");
const failure = byId("send-failure");
const preview = byId("log-preview");
const previewButton = byId("toggle-preview");
const send = dom.button("Send feedback");
send.type = "submit";
dialog.append(overlay.actionRow(dom.button("Cancel", closeFeedback), send));
send.setAttribute("form", form.id);

const help = overlay.formDialog("feedback-dialog", () => help.closeModal());
const helpTitle = dom.element("h2", "", "Help & Diagnostics");
const helpIncident = dom.element("p", "", "Recent incident " + incident);
help.append(helpTitle, helpIncident, overlay.actionRow(dom.button("Done", () => help.closeModal()),
  dom.button("Send feedback…", () => {
    help.closeModal();
    openFeedback(Mockup.journey() === 4 ? incident : "");
  })));
document.body.append(help);

let timer;
let offline;
let activeTab;
let units;

function setStatus(text) {
  status.textContent = text;
  status.hidden = !text;
}

function showPreview(open) {
  preview.hidden = !open;
  previewButton.textContent = open ? "Hide preview" : "Preview…";
  previewButton.setAttribute("aria-expanded", String(open));
}

function selectCategory(name) {
  form.querySelectorAll("[data-category]").forEach(button => {
    button.setAttribute("aria-pressed", String(button.dataset.category === name));
  });
}

function updateSend() {
  const count = byId("message-count");
  count.hidden = message.value.length <= 8000;
  count.textContent = message.value.length.toLocaleString("en-US") + " / 10,000";
  send.disabled = !message.value.trim() || fields.disabled;
}

function setSending(isSending) {
  fields.disabled = isSending;
  dialog.classList.toggle("has-failure", !failure.hidden);
  send.textContent = isSending ? "Sending…" : (failure.hidden ? "Send feedback" : "Try again");
  setStatus(isSending ? "Sending your feedback…" : "");
  updateSend();
}

function closeFeedback() {
  clearTimeout(timer);
  timer = undefined;
  dialog.closeModal();
  form.reset();
  selectCategory("General");
  byId("feedback-details").open = false;
  showPreview(false);
  failure.hidden = true;
  setSending(false);
  dialog.scrollTop = 0;
}

function openFeedback(reference = "") {
  byId("feedback-tab").textContent = activeTab;
  byId("feedback-incident").textContent = reference;
  byId("feedback-incident").hidden = !reference;
  byId("incident-label").hidden = !reference;
  dialog.openModal();
  message.focus({ preventScroll: true });
}

function submit(event) {
  event.preventDefault();
  if (send.disabled) return;
  failure.hidden = true;
  timer = setTimeout(() => {
    timer = undefined;
    if (offline) {
      offline = false;
      failure.hidden = false;
      setSending(false);
      send.focus();
      return;
    }
    complete();
  }, 1200);
  setSending(true);
}

function complete() {
  closeFeedback();
  notice.show("Feedback sent. Thank you.", { tone: "success" });
}

function init(journey) {
  closeFeedback();
  help.closeModal();
  notice.clear();
  offline = journey === 2;
  activeTab = "Zones";
  units = "SI";
}

function renderPanel() {
  byId("pane-title").textContent = activeTab;
  const noModel = Mockup.journey() === 3;
  byId("no-model").hidden = !noModel;
  byId("example-zones").hidden = noModel || activeTab !== "Zones";
  byId("edit-context").textContent = noModel ? "No Model open" : "Editing: Model";
  byId("area-label").textContent = units === "IP" ? "Floor area [ft²]" : "Floor area [m²]";
  document.querySelectorAll("[data-area]").forEach(cell => {
    cell.textContent = (Number(cell.dataset.area) * (units === "IP" ? 10.7639 : 1)).toFixed(1);
  });
  document.querySelectorAll("[data-unit]").forEach(button => {
    button.setAttribute("aria-pressed", String(button.dataset.unit === units));
  });
  document.querySelectorAll("[data-mock-tab]").forEach(button => {
    button.setAttribute("aria-pressed", String(button.dataset.mockTab === activeTab));
  });
}

function render() {
  Mockup.strip();
  byId("app-tabs").replaceChildren(...tabs.map(tab => {
    const button = dom.button(tab, () => {
      activeTab = tab;
      renderPanel();
    });
    button.dataset.mockTab = tab;
    return button;
  }));
  renderPanel();
}

document.querySelectorAll("[data-unit]").forEach(button => button.addEventListener("click", () => {
  units = button.dataset.unit;
  renderPanel();
}));
byId("open-setup").addEventListener("click", () => {
  activeTab = "Setup";
  renderPanel();
});
byId("open-feedback").addEventListener("click", () => openFeedback());
byId("open-help").addEventListener("click", () => {
  helpIncident.hidden = Mockup.journey() !== 4;
  help.openModal();
});
form.querySelectorAll("[data-category]").forEach(button => {
  button.addEventListener("click", () => selectCategory(button.dataset.category));
});
message.addEventListener("input", updateSend);
form.addEventListener("submit", submit);
dialog.addEventListener("keydown", event => {
  if (event.key !== "Enter" || (!event.metaKey && !event.ctrlKey)) return;
  event.preventDefault();
  if (!send.disabled) form.requestSubmit(send);
});
previewButton.addEventListener("click", () => showPreview(preview.hidden));
byId("copy-feedback").addEventListener("click", async () => {
  const category = form.querySelector("[data-category][aria-pressed=true]").dataset.category;
  const copy = [category + " feedback", message.value, "PH-Composer 0.1.0 · SketchUp 26.1.188 · " + activeTab];
  if (byId("feedback-incident").textContent) copy.push(byId("feedback-incident").textContent);
  if (email.value) copy.push("Reply to " + email.value);
  if (diagnostics.checked) copy.push(preview.textContent);
  try {
    await navigator.clipboard.writeText(copy.join("\n\n"));
    if (dialog.open) setStatus("Feedback copied.");
  } catch {
    if (dialog.open) setStatus("Clipboard unavailable. Select and copy your message.");
  }
});
byId("open-email").addEventListener("click", () => {
  setStatus("Preview only. An email draft would open addressed to phtools@bldgtyp.com.");
});

const STEPS = {
  open: () => () => {
    byId("open-feedback").focus();
    openFeedback(Mockup.journey() === 4 ? incident : "");
  },
  filled: () => () => {
    message.value = sample;
    email.value = "tester@example.com";
    selectCategory("Bug");
    updateSend();
  },
  diagnostics: () => () => {
    diagnostics.checked = true;
    showPreview(true);
    byId("feedback-details").open = true;
  },
  sending: () => () => setSending(true),
  offline: () => () => {
    failure.hidden = false;
    setSending(false);
  },
  success: () => complete
};
