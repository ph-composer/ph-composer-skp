/* The installation's feedback draft lives with the panel page. Ruby captures diagnostics and sends it. */
PhComposerUI.define("feedback", ["dom", "overlay"], function (dom, overlay) {
  "use strict";

  const MAX_MESSAGE_LENGTH = 10000;
  const CATEGORIES = { general: "General", bug: "Bug", idea: "Idea", question: "Question" };
  let sequence = 0;

  function nextId() { return "feedback:" + (++sequence); }

  class FeedbackDialog {
    constructor(send) {
      this.send = send;
      this.draft = null;
      this.dialog = overlay.formDialog("phc-feedback-dialog", () => this.close());
      this.dialog.insertAdjacentHTML("beforeend", `
        <h2>Send feedback</h2>
        <form id="phc-feedback-form" novalidate>
          <fieldset class="feedback-body">
            <div class="phc-pill-row feedback-categories" role="group" aria-label="Category"></div>
            <div class="feedback-message">
              <label for="phc-feedback-message">Message
                <span class="phc-required" aria-hidden="true">Required</span>
              </label>
              <textarea id="phc-feedback-message" rows="5" required
                placeholder="Tell us what worked, what felt awkward, or what broke…"></textarea>
              <span class="feedback-count" id="phc-feedback-count" hidden></span>
            </div>
            <label>Your email (optional)
              <input type="email" autocomplete="off" placeholder="If you’d like a reply">
            </label>
            <div class="feedback-diagnostics">
              <label><input type="checkbox"> Include recent diagnostic log (no model data)</label>
              <button type="button" class="feedback-text-button" aria-expanded="false"
                aria-controls="phc-feedback-preview">Preview…</button>
            </div>
            <pre class="feedback-preview" id="phc-feedback-preview" tabindex="0"
              aria-label="Diagnostic log preview" hidden></pre>
            <details>
              <summary>Details included with your feedback</summary>
              <dl></dl>
              <p class="feedback-about-status"></p>
              <p>No Model names, geometry, file paths, or project data are sent.</p>
            </details>
          </fieldset>
          <div class="feedback-failure" hidden>
            <p role="alert"></p>
            <div class="feedback-fallbacks"></div>
          </div>
          <p class="feedback-status" role="status" hidden></p>
        </form>`);

      const find = selector => this.dialog.querySelector(selector);
      this.form = find("form");
      this.fields = find("fieldset");
      this.message = find("textarea");
      this.email = find("input[type=email]");
      this.count = find(".feedback-count");
      this.includeDiagnostics = find("input[type=checkbox]");
      this.previewButton = find(".feedback-text-button");
      this.previewText = find(".feedback-preview");
      this.details = find("details");
      this.aboutList = find("dl");
      this.aboutStatus = find(".feedback-about-status");
      this.failure = find(".feedback-failure");
      this.failureText = find("[role=alert]");
      this.status = find("[role=status]");

      this.categoryButtons = Object.keys(CATEGORIES).map(category => {
        const button = dom.button(CATEGORIES[category], () => this.selectCategory(category));
        button.className = "phc-pill";
        find(".feedback-categories").appendChild(button);
        return button;
      });
      this.copyButton = dom.button("Copy feedback", () => this.copy());
      this.emailButton = dom.button("Open email app", () => this.openEmail());
      find(".feedback-fallbacks").append(this.copyButton, this.emailButton);
      this.sendButton = dom.button("Send feedback");
      this.sendButton.type = "submit";
      this.sendButton.setAttribute("form", this.form.id);
      this.dialog.appendChild(overlay.actionRow(dom.button("Cancel", () => this.close()), this.sendButton));

      this.message.addEventListener("input", event => { if (!event.isComposing) this.updateMessage(); });
      this.message.addEventListener("compositionend", () => this.updateMessage());
      this.email.addEventListener("input", () => this.email.removeAttribute("aria-invalid"));
      this.previewButton.addEventListener("click", () => this.togglePreview());
      this.form.addEventListener("submit", event => {
        event.preventDefault();
        this.submit();
      });
      this.dialog.addEventListener("keydown", event => {
        if (event.key !== "Enter" || event.isComposing || (!event.metaKey && !event.ctrlKey)) return;
        event.preventDefault();
        this.submit();
      });
      document.body.appendChild(this.dialog);
    }

    open(activeTab, incident, tabLabel) {
      if (this.draft) return this.addIncident(incident);
      this.draft = { activeTab, incident: incident || null, tabLabel, context: null, capture: null,
        previewRequired: false, requestId: null, busy: false, about: [] };
      this.selectCategory("general");
      this.aboutStatus.textContent = "Loading installation details…";
      this.aboutStatus.hidden = false;
      this.showFailure("");
      this.setBusy(false);
      this.dialog.openModal();
      this.dialog.scrollTop = 0;
      this.message.focus({ preventScroll: true });
      this.requestContext(false);
    }

    addIncident(incident) {
      const draft = this.draft;
      if (!incident || incident === draft.incident) return;
      this.details.open = true;
      this.aboutStatus.hidden = false;
      if (draft.busy) {
        this.aboutStatus.textContent = "After this send finishes, reopen feedback from Help & Diagnostics to include " +
          incident + ".";
        return;
      }
      draft.incident = incident;
      this.clearPreview(draft.previewRequired || Boolean(draft.capture));
      this.aboutStatus.textContent = "Updating the incident reference…";
      this.say("Incident " + incident + " added.");
      this.requestContext(false);
    }

    close() {
      if (!this.draft) return;
      const requestId = this.draft.requestId;
      this.draft = null;
      this.dialog.closeModal();
      this.form.reset();
      this.email.removeAttribute("aria-invalid");
      this.details.open = false;
      this.aboutList.replaceChildren();
      dom.tooltip(this.emailButton, "");
      this.previewText.textContent = "";
      this.showPreview(false);
      if (requestId) this.send("feedback.cancel", { request_id: requestId });
    }

    selectCategory(category) {
      this.draft.category = category;
      Object.keys(CATEGORIES).forEach((name, index) => {
        this.categoryButtons[index].setAttribute("aria-pressed", String(name === category));
      });
    }

    updateMessage() {
      if (!this.draft) return;
      const characters = Array.from(this.message.value);
      if (characters.length > MAX_MESSAGE_LENGTH) {
        this.message.value = characters.slice(0, MAX_MESSAGE_LENGTH).join("");
      }
      const count = Math.min(characters.length, MAX_MESSAGE_LENGTH);
      this.count.hidden = count <= 8000;
      this.count.textContent = count.toLocaleString("en-US") + " / 10,000";
      if (this.count.hidden) this.message.removeAttribute("aria-describedby");
      else this.message.setAttribute("aria-describedby", this.count.id);
      const valid = Boolean(this.message.value.trim());
      this.sendButton.disabled = this.draft.busy || !valid;
      this.copyButton.disabled = this.emailButton.disabled = !valid;
    }

    say(text) {
      this.status.textContent = text;
      this.status.hidden = !text;
    }

    setBusy(busy) {
      this.draft.busy = busy;
      this.fields.disabled = busy;
      this.sendButton.textContent = busy ? "Sending…" : (this.failure.hidden ? "Send feedback" : "Try again");
      this.say(busy ? "Sending your feedback…" : "");
      this.updateMessage();
    }

    showFailure(text) {
      this.failureText.textContent = text;
      this.failure.hidden = !text;
      this.dialog.classList.toggle("has-failure", Boolean(text));
    }

    requestContext(preview, sendAfter = false) {
      const draft = this.draft;
      const requestId = nextId();
      draft.context = { requestId, preview, sendAfter };
      this.send("feedback.context", {
        request_id: requestId, active_tab: draft.activeTab, incident: draft.incident, preview
      });
    }

    togglePreview() {
      const draft = this.draft;
      if (draft.capture) {
        this.showPreview(this.previewText.hidden);
      } else if (!draft.context?.preview) {
        this.say("Preparing the diagnostic log…");
        this.requestContext(true);
      }
    }

    showPreview(open) {
      this.previewText.hidden = !open;
      this.previewButton.textContent = open ? "Hide preview" : "Preview…";
      this.previewButton.setAttribute("aria-expanded", String(open));
    }

    clearPreview(requireReview) {
      this.draft.capture = null;
      this.draft.previewRequired = requireReview;
      this.previewText.textContent = "";
      this.showPreview(false);
    }

    context(payload) {
      const draft = this.draft;
      const request = draft?.context;
      if (!request || request.requestId !== payload.request_id) return;
      draft.context = null;
      this.showAbout(payload);
      if (!request.preview) return;
      if (!payload.preview_capture) {
        this.contextFailed(request, "Could not prepare the diagnostic log. Try again or uncheck the log.");
        return;
      }
      draft.capture = payload.preview_capture;
      this.previewText.textContent = draft.capture.text;
      if (request.sendAfter) {
        this.sendDraft();
      } else {
        this.say("");
        this.showPreview(true);
        if (draft.previewRequired) this.previewText.focus();
      }
      draft.previewRequired = false;
    }

    showAbout(payload) {
      const draft = this.draft;
      const about = payload.about;
      draft.about = [
        [about.product, [about.version, about.build, about.commit].filter(Boolean).join(" · ")],
        ["SketchUp", [about.sketchup, about.platform, "Ruby " + about.ruby,
          about.supported_host ? "Supported host" : "Unsupported host"].join(" · ")],
        ["Active tab", draft.tabLabel]
      ];
      if (about.incident) draft.about.push(["Incident", about.incident]);
      this.aboutList.replaceChildren(...draft.about.flatMap(([label, value]) =>
        [dom.element("dt", "", label), dom.element("dd", "", value)]));
      this.aboutStatus.hidden = true;
      dom.tooltip(this.emailButton, payload.fallback_email ? "Email " + payload.fallback_email : "");
    }

    contextFailed(request, message) {
      if (request.sendAfter) {
        this.failed(message);
      } else if (request.preview) {
        this.say(message);
      } else {
        this.aboutStatus.textContent = message;
      }
    }

    submit() {
      if (this.sendButton.disabled) return;
      const draft = this.draft;
      const includeDiagnostics = this.includeDiagnostics.checked;
      this.showFailure("");
      const reviewReplacement = includeDiagnostics && draft.previewRequired;
      this.setBusy(!reviewReplacement);
      if (!includeDiagnostics && draft.context?.preview) draft.context = null;
      if (reviewReplacement) {
        this.togglePreview();
      } else if (!includeDiagnostics || draft.capture) {
        this.sendDraft();
      } else if (draft.context?.preview) {
        draft.context.sendAfter = true;
      } else {
        this.requestContext(true, true);
      }
    }

    sendDraft() {
      const draft = this.draft;
      draft.requestId = nextId();
      this.send("feedback.submit", {
        ...this.messagePayload(),
        request_id: draft.requestId, reply_to: this.email.value || null, incident: draft.incident,
        include_diagnostics: this.includeDiagnostics.checked,
        capture_id: this.includeDiagnostics.checked ? draft.capture.capture_id : null
      });
    }

    result(payload) {
      const draft = this.draft;
      if (!draft) return null;
      if (draft.context?.requestId === payload.request_id) {
        const request = draft.context;
        draft.context = null;
        this.contextFailed(request, payload.message);
        return null;
      }
      if (!draft.requestId || draft.requestId !== payload.request_id) return null;
      draft.requestId = null;
      if (payload.status === "sent") {
        this.close();
        return payload.message;
      }
      if (payload.code === "diagnostics_preview_required") {
        this.clearPreview(true);
      }
      this.failed(payload.message);
      if (payload.code === "invalid_email") {
        this.email.setAttribute("aria-invalid", "true");
        this.email.focus();
      }
      return null;
    }

    failed(message) {
      this.showFailure(message);
      this.setBusy(false);
      this.sendButton.focus({ preventScroll: true });
    }

    messagePayload() {
      return { category: this.draft.category, message: this.message.value, active_tab: this.draft.activeTab };
    }

    openEmail() {
      this.send("feedback.mailto", this.messagePayload());
    }

    async copy() {
      const draft = this.draft;
      const text = [CATEGORIES[draft.category] + " feedback", this.message.value];
      if (draft.about.length) text.push(draft.about.map(([label, value]) => label + ": " + value).join("\n"));
      if (this.email.value) text.push("Reply to " + this.email.value);
      if (this.includeDiagnostics.checked && draft.capture) text.push(draft.capture.text);
      try {
        await this.writeClipboard(text.join("\n\n"));
        if (this.draft === draft && !draft.busy) this.say("Feedback copied.");
      } catch {
        if (this.draft !== draft || draft.busy) return;
        this.say("Clipboard unavailable. Select and copy your message.");
        this.message.select();
      }
    }

    writeClipboard(text) {
      // SketchUp's file page can copy a selection even when the Chromium clipboard API is unavailable.
      const field = dom.element("textarea", "feedback-copy-field");
      field.value = text;
      field.readOnly = true;
      this.dialog.appendChild(field);
      field.select();
      try {
        if (document.execCommand?.("copy")) return;
      } finally {
        field.remove();
        this.copyButton.focus({ preventScroll: true });
      }
      return navigator.clipboard.writeText(text);
    }
  }

  return { FeedbackDialog };
});
