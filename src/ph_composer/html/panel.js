// @ts-check
/* The panel page's one state and its message loop. The host sends the shown Model's snapshot, action
 * results, preference results and notices; a reducer folds each into the state and, when the state or the
 * display profile moved, the visible pane and sections with pending work render. Presentation-only changes (the active
 * tab) never touch the host.
 *
 * Sections register through section(name, render, options). A section whose mount node is not in the page
 * is created in its pane, so a feature, or a development script, adds a section without editing index.html.
 * A section owns its local editing state and resets it when `state.session` changes.
 *
 * The panel acts only on the Model it shows: `action.invoke` carries the shown session and the revision the
 * panel last rendered. View updates have their own sequence, so selection can change at the same revision.
 */
PhComposerUI.define("panel", ["unit_preferences", "workspace", "table_views", "request", "snapshot", "feedback",
  "clipboard_keys"],
  function (preferences, ui, tableViews, request, snapshot, feedback, clipboardKeys) {
  "use strict";

  /**
   * @type {Array<{
   *   name: string, render: (root: HTMLElement, state: PanelState, send: PanelSendFn) => void,
   *   pane: string, region: string, when?: (state: PanelState) => boolean | "hold", tier?: string,
   *   order: number, onNavigate?: (root: HTMLElement, intent: Record<string, any>) => void,
   *   renderWhenHidden?: (state: PanelState) => boolean, withoutModel: boolean, registered: number
   * }>}
   */
  var sections = [];
  /** @type {Record<string, { guard: (tab: string) => string | null, refused?: () => void }>} */
  var navigationGuards = {};
  var DEFAULT_ORDER = 100;
  var state = initialState();
  var preferenceSequence = 0;
  // Preference choices the host has not confirmed yet, by name. Bookkeeping, not shown state: confirming one
  // changes nothing on screen unless the display profile moves.
  /**
   * @type {Record<string, {
   *   requestId: string, key: string, value: string,
   *   extra: { scope?: string, system?: string }, previous: string | null
   * }>}
   */
  var pendingPreferences = {};
  /** @type {string | null | undefined} */
  var lastRenderedSession;
  /** @type {PanelRequestResultPayload | null} */
  var lastRenderedActionResult = null;
  /** @type {Record<string, string>} */
  var actionPanes = Object.create(null);
  var MAX_ACTION_PANES = 64;
  var actionPanesOverflowed = false;
  /** @type {Record<string, boolean>} */
  var mountedPanes = Object.create(null);
  /** @type {PanelFloatingNoticeElement | null} */
  var notice = null;
  /** @type {PanelNoticeState | null} */
  var shownNotice = null;
  /** @type {number | null} */
  var snapshotResyncAt = null;
  var snapshotResyncThrough = 0;
  /** @type {Map<string, any>} */
  var heldResults = new Map();
  /** @type {string | undefined} */
  var lastVisibility;
  /** @type {PhComposerUITypedModules["panel"]} */
  var api;
  /** @type {InstanceType<PhComposerUITypedModules["feedback"]["FeedbackDialog"]> | undefined} */
  var feedbackDialog;

  /** @type {Record<string, (previous: PanelState, payload: any) => PanelState>} */
  var HANDLERS = {
    "panel.snapshot": reduceSnapshot,
    "panel.delta": reduceDelta,
    "action.result": reduceActionResult,
    "view.result": reduceViewResult,
    "setup.result": reduceSetupResult,
    "query.result": reduceQueryResult,
    "file_export.result": reduceFileExportResult,
    "preferences.result": reducePreferenceResult,
    "panel.notice": reduceNotice,
    "panel.failure": reduceFailure,
    "export.result": reduceExportResult,
    "panel.setup": reduceSetupEntries,
    "panel.navigate": reduceNavigate
  };

  // Feedback belongs to the panel window, independent of Model publication.
  /** @type {Record<string, (payload: any) => void>} */
  var SHELL_HANDLERS = {
    "feedback.open": function (payload) { openFeedback(payload.incident); },
    "feedback.context": function (payload) { if (feedbackDialog) feedbackDialog.context(payload); },
    "feedback.result": function (payload) {
      var message = feedbackDialog && feedbackDialog.result(payload);
      if (message) notify(message, "success");
    }
  };

  /** @returns {PanelState} */
  function initialState() {
    return { session: null, revision: null, sections: {},
      ui: { activeTab: "overview", tabVisit: 0, actionResult: null, viewResults: {}, setupResults: {},
        queryResults: {}, fileExportResults: {}, exportResult: null, notice: null } };
  }

  /**
   * @template {Record<string, any>} T
   * @param {T | null | undefined} object
   * @returns {T}
   */
  function copy(object) {
    /** @type {Record<string, any>} */
    var result = {};
    Object.keys(object || {}).forEach(function (key) { result[key] = /** @type {any} */ (object)[key]; });
    return /** @type {T} */ (result);
  }

  /**
   * @param {PanelState} previous
   * @param {Partial<PanelUIState>} changes
   * @returns {PanelState}
   */
  function withUI(previous, changes) {
    var result = copy(previous);
    result.ui = copy(previous.ui);
    Object.keys(changes).forEach(function (key) {
      /** @type {Record<string, any>} */ (result.ui)[key] = /** @type {Record<string, any>} */ (changes)[key];
    });
    return result;
  }

  /** @param {any} value */
  function presentationSequence(value) { return Number.isSafeInteger(value) && value > 0; }

  // Resolve old names after each splice or replacement so no alias holds a stale inventory.
  /** @param {PanelState} next */
  function resolveAliases(next) {
    if (!next.section_aliases) return;
    var aliases = next.section_aliases;
    var sections = Object.assign(Object.create(null), next.sections);
    Object.keys(aliases).forEach(function (name) { sections[name] = sections[aliases[name]]; });
    next.sections = sections;
  }

  /* A snapshot for another Model drops the previous Model's result and notice; the tab stays. */
  /**
   * @param {PanelState} previous
   * @param {PanelSnapshotPayload} payload
   * @returns {PanelState}
   */
  function reduceSnapshot(previous, payload) {
    var sequence = payload.presentation_sequence, published = presentationSequence(previous.presentation_sequence);
    if (sequence !== undefined && !presentationSequence(sequence)) return previous;
    // The offline preview can still supply an unsequenced initial snapshot.
    if (published && (sequence === undefined ||
      sequence <= /** @type {number} */ (previous.presentation_sequence))) return previous;
    if (!completesRecovery(previous, payload)) return previous;
    if ((sequence || 0) >= snapshotResyncThrough) {
      snapshotResyncAt = null;
      snapshotResyncThrough = 0;
    }
    /** @type {PanelState} */
    var next = Object.assign({}, payload, { ui: copy(previous.ui) });
    resolveAliases(next);
    if (previous.session !== next.session) {
      actionPanes = Object.create(null);
      actionPanesOverflowed = false;
      next.ui.actionResult = null;
      next.ui.viewResults = {};
      next.ui.setupResults = {};
      next.ui.queryResults = {};
      next.ui.fileExportResults = {};
      next.ui.exportResult = null;
      next.ui.notice = null;
    }
    // A snapshot of no Model: the one shown closed and no other is active (PanelPresence).
    next.ui.noModel = next.session === null;
    preferences.replace(next.preferences, pendingPreferences);
    return next;
  }

  /* A delta applies only on the publication it extends. Its sequence can skip numbers, which Ruby reserved for
     builds it discarded and never sent. The displayed state stays usable while a
     replacement is queued. Further activity can retry an unanswered request after the recovery interval. */
  /**
   * @param {PanelState} previous
   * @param {PanelDeltaPayload} payload
   * @returns {PanelState}
   */
  function reduceDelta(previous, payload) {
    var base = payload.base_sequence, sequence = payload.presentation_sequence;
    var published = previous.presentation_sequence || 0;
    if (typeof payload.session !== "string" || !payload.session) return previous;
    if (!presentationSequence(base) || !presentationSequence(sequence) ||
        sequence <= base || sequence <= published) return previous;
    var sameSession = payload.session === previous.session;
    if (!Number.isSafeInteger(payload.revision) || payload.revision < 0 ||
        (sameSession && previous.revision !== null && payload.revision < previous.revision) ||
        !Array.isArray(payload.edit_path) || !payload.sections ||
        typeof payload.sections !== "object" || Array.isArray(payload.sections)) return previous;
    // Another Model needs an intervening replacement. Its forward base can show that replacement was lost.
    if (!sameSession && base <= published) return previous;
    var revision = payload.authoritative === true ? payload.revision : undefined;
    var sections = snapshotResyncAt === null && published && base === published &&
      snapshot.applySectionChanges(previous.sections, payload.sections, payload.row_splices, revision);
    if (!sections) {
      snapshotResyncThrough = Math.max(snapshotResyncThrough, sequence);
      markSnapshotResync();
      return previous;
    }

    var next = copy(previous);
    next.presentation_sequence = sequence;
    next.revision = payload.revision;
    next.edit_path = payload.edit_path;
    next.sections = sections;
    resolveAliases(next);
    return next;
  }

  function markSnapshotResync() {
    var now = Date.now();
    if (snapshotResyncAt !== null && now - snapshotResyncAt < request.RECOVERY_MS) return false;
    snapshotResyncAt = now;
    return true;
  }

  function requestSnapshot() {
    send("panel.resync", { session: state.session, base_sequence: state.presentation_sequence || 0 });
  }

  /**
   * @param {PanelState} previous
   * @param {PanelSnapshotPayload} payload
   */
  function completesRecovery(previous, payload) {
    if (!heldResults.size || payload.session !== previous.session) return true;
    return !Object.values(payload.sections || {}).some(function (outcome) {
      return outcome && outcome.code === "session.busy";
    });
  }

  // The result names the publication it follows. A same-revision delta can be lost too.
  var COMMAND_RESULTS = ["action.result", "view.result", "setup.result"], MAX_HELD_RESULTS = 64;
  /**
   * @param {{ type: string, payload?: any }} envelope
   * @param {any} payload
   */
  function holdResult(envelope, payload) {
    var sequence = payload.presentation_sequence;
    if (COMMAND_RESULTS.indexOf(envelope.type) < 0 || !presentationSequence(sequence) ||
        payload.session !== state.session) return false;
    if (snapshotResyncAt === null && sequence <= (state.presentation_sequence || 0)) return false;

    heldResults.set(envelope.type + ":" + payload.request_id, envelope);
    if (heldResults.size > MAX_HELD_RESULTS) {
      var oldest = heldResults.keys().next().value;
      if (oldest !== undefined) heldResults.delete(oldest);
    }
    snapshotResyncThrough = Math.max(snapshotResyncThrough, sequence);
    markSnapshotResync();
    return true;
  }

  function releaseResults() {
    heldResults.forEach(function (envelope, key) {
      if (envelope.payload.session !== state.session) {
        heldResults.delete(key);
      } else if (snapshotResyncAt === null &&
        envelope.payload.presentation_sequence <= (state.presentation_sequence || 0)) {
        heldResults.delete(key);
        receive(envelope);
      }
    });
  }

  /* The owning view reads the outcome; a refusal or failure also stays on screen as a warning until the
     user dismisses it (context/CONTRACTS.md, "Public interface": the client shows the message). */
  /**
   * @param {PanelState} previous
   * @param {PanelRequestResultPayload} payload
   * @returns {PanelState}
   */
  function reduceActionResult(previous, payload) {
    var outcome = payload.outcome || /** @type {PanelOutcome} */ ({});
    /** @type {Partial<PanelUIState>} */
    var changes = { actionResult: payload };
    if (payload.session !== previous.session) return previous;
    if (outcome.status !== "completed") {
      changes.notice = { message: failureWords(outcome,
        outcomeWords(payload) || outcome.message || "The change was not applied."),
        tone: outcome.status === "failed" ? "error" : "warning", action: helpFor(outcome) };
    }
    return withUI(previous, changes);
  }

  /* A failure's notice names the kind of error and the log's reference, so it can be quoted. The error's
     own message stays in the log. */
  /**
   * @param {PanelOutcome} outcome
   * @param {string} words
   */
  function failureWords(outcome, words) {
    var detail = outcome.detail || {}, text = words;
    if (outcome.status !== "failed") return text;
    if (typeof detail.error_class === "string") text += " Error: " + detail.error_class + ".";
    if (typeof detail.incident === "string") text += " Incident " + detail.incident + ".";
    return text;
  }

  /* An unexpected failure carries the log's incident reference; Get help opens Help & Diagnostics at it. */
  /**
   * @param {PanelOutcome} outcome
   * @returns {PanelNoticeAction | null}
   */
  function helpFor(outcome) {
    var incident = outcome.detail && outcome.detail.incident;
    if (typeof incident !== "string") return null;
    var ref = incident;
    return { label: "Get help", run: function () { send("panel.support", { incident: ref }); } };
  }

  /* A viewport-state command changes what the host shows and never the Model, so a refusal is a warning
     about the view, never about an edit the user should check. Results are kept by request id, because
     several views send them independently; the oldest are dropped once the page is clearly done with
     them, which is a bound on the map rather than a promise about any one entry. */
  /**
   * @param {PanelState} previous
   * @param {PanelRequestResultPayload} payload
   * @returns {PanelState}
   */
  function reduceViewResult(previous, payload) {
    var outcome = payload.outcome || /** @type {PanelOutcome} */ ({});
    /** @type {Partial<PanelUIState>} */
    var changes = { viewResults: recentResults(previous.ui.viewResults, payload) };
    if (payload.session !== previous.session) return previous;
    if (outcome.status !== "completed") {
      changes.notice = { message: failureWords(outcome, outcome.message || "The viewport did not change."),
        tone: outcome.status === "failed" ? "error" : "warning", action: helpFor(outcome) };
    }
    return withUI(previous, changes);
  }

  /* Session and machine setup answers the view that asked, which shows its own refusal. */
  /**
   * @param {PanelState} previous
   * @param {PanelRequestResultPayload} payload
   */
  function reduceSetupResult(previous, payload) {
    if (payload.session !== previous.session) return previous;
    return withUI(previous, { setupResults: recentResults(previous.ui.setupResults, payload) });
  }

  /* Reads answer their owner without republishing a snapshot or changing the Model. */
  /**
   * @param {PanelState} previous
   * @param {PanelRequestResultPayload} payload
   */
  function reduceQueryResult(previous, payload) {
    if (payload.session !== previous.session) return previous;
    return withUI(previous, { queryResults: recentResults(previous.ui.queryResults, payload) });
  }

  /**
   * @param {PanelState} previous
   * @param {PanelRequestResultPayload} payload
   */
  function reduceFileExportResult(previous, payload) {
    if (payload.session !== previous.session) return previous;
    return withUI(previous, { fileExportResults: recentResults(previous.ui.fileExportResults, payload) });
  }

  /* The Setup view's entries (sections/setup.js): machine setup, the same whichever Model is shown. */
  /**
   * @param {PanelState} previous
   * @param {PanelOutboundMessages["panel.setup"]} payload
   */
  function reduceSetupEntries(previous, payload) {
    return withUI(previous, { setupEntries: payload.entries || [] });
  }

  /* The Export pane reads it; Export writes nothing to the Model, so no notice is raised. */
  /**
   * @param {PanelState} previous
   * @param {PanelRequestResultPayload} payload
   */
  function reduceExportResult(previous, payload) {
    if (payload.session !== previous.session) return previous;
    return withUI(previous, { exportResult: payload });
  }

  /* A confirmation leaves the state as it was: it shows only if the host's stored preferences move the display
     profile (receive). A refusal or failure restores the previous value and says why. */
  /**
   * @param {PanelState} previous
   * @param {PanelOutboundMessages["preferences.result"]} payload
   */
  function reducePreferenceResult(previous, payload) {
    var name = Object.keys(pendingPreferences).filter(function (key) {
      return pendingPreferences[key].requestId === payload.request_id;
    })[0];
    var item;
    if (!name) return previous;
    item = pendingPreferences[name];
    delete pendingPreferences[name];
    preferences.replace(payload.preferences, pendingPreferences);
    if (payload.status === "completed") return previous;
    preferences.set(item.key, item.previous, item.extra);
    return withUI(previous, { notice: { message: payload.message || "The display preference could not be saved.",
      tone: "error" } });
  }

  /**
   * @param {PanelState} previous
   * @param {PanelOutboundMessages["panel.notice"]} payload
   */
  function reduceNotice(previous, payload) {
    if (payload.session !== previous.session) return previous;
    return withUI(previous, { notice: { message: payload.message, tone: payload.tone || "info" } });
  }

  /**
   * @param {PanelState} previous
   * @param {PanelOutboundMessages["panel.failure"]} payload
   */
  function reduceFailure(previous, payload) {
    return withUI(previous, { notice: { message: payload.message || "The panel request failed.", tone: "error" } });
  }

  var MAX_VIEW_RESULTS = 8;
  /**
   * @param {Record<string, PanelRequestResultPayload>} previous
   * @param {PanelRequestResultPayload} payload
   * @returns {Record<string, PanelRequestResultPayload>}
   */
  function recentResults(previous, payload) {
    var kept = copy(previous), ids = Object.keys(kept);
    kept[payload.request_id] = payload;
    ids.slice(0, Math.max(0, ids.length + 1 - MAX_VIEW_RESULTS)).forEach(function (id) { delete kept[id]; });
    return kept;
  }

  /* A message that leaves the state and the display profile as they were has nothing to show, so it renders
     nothing: a confirmed preference, a result for another Model. */
  /** @param {PanelOutboundEnvelope} envelope */
  function receive(envelope) {
    var handler = envelope && HANDLERS[envelope.type], payload = (envelope && envelope.payload) || {};
    var shellHandler = envelope && SHELL_HANDLERS[envelope.type];
    if (shellHandler) {
      shellHandler(payload);
      return;
    }
    var before = state, lastResync = snapshotResyncAt, moved;
    if (!handler) return;
    if (!holdResult(envelope, payload)) {
      moved = holdingProfileRepaint(function () { state = handler(state, payload); });
      offerHelp(before, payload);
      if (state !== before || moved) render();
      if (state !== before && envelope.type === "panel.snapshot") releaseResults();
    }
    if (snapshotResyncAt !== null && snapshotResyncAt !== lastResync) requestSnapshot();
  }

  /* A native route (a menu item, a Setup entry) asks for the page where an owner's operations are worked on,
     with an intent for it (Panel.open_at). The page finds the tab itself, so the host names none; a route for
     a Model this page does not show is dropped. Navigating moves the state itself, so the moved state is the
     answer. */
  /**
   * @param {PanelState} previous
   * @param {PanelOutboundMessages["panel.navigate"]} payload
   */
  function reduceNavigate(previous, payload) {
    var target = payload.session === previous.session && api.tabFor(payload.owner);
    if (target) navigate(target.tab, payload.intent || {});
    return state;
  }

  /* An unexpected failure from any request carries its incident reference. Views show their own refusals,
     so where the answer raised no notice of its own, one with Get help is added for the failure. */
  /**
   * @param {PanelState} before
   * @param {any} payload
   */
  function offerHelp(before, payload) {
    var outcome = payload.outcome, action;
    if (!outcome || outcome.status !== "failed" || payload.session !== state.session) return;
    if (state.ui.notice !== before.ui.notice || !(action = helpFor(outcome))) return;
    state = withUI(state, { notice: { message: failureWords(outcome,
      outcome.message || "PH-Composer could not complete that request."),
      tone: "error", action: action } });
  }

  /* A pane's regions. `main` is the work surface and every section that names no region. `inspector` is
     a column beside it that shows one section at a time. `tools` is a group of small controls the work
     surface places in its own control row (`region(pane, "tools")`): view controls such as Colour by.
     `actions` is the same for the page header's authoring toolbar (`region(pane, "actions")`): tools that
     change the Model, such as Classify faces. A pane that offers either must place it, and until it does
     it leads the main region. A pane with only `main` sections is laid out exactly as before. The regions
     are marked `data-phc-region`, a name no section's content uses. */
  var REGIONS = ["main", "inspector", "tools", "actions"];
  /* Which inspector section shows when several want to: a tool in use, then what is selected, then the
     record in hand, then ambient reference. `order` breaks a tie inside a tier. */
  var TIERS = ["tool", "selection", "record", "ambient"];

  /**
   * @param {string} paneName
   * @param {string} name
   * @returns {HTMLElement}
   */
  function region(paneName, name) {
    var pane = /** @type {HTMLElement | null} */ (document.querySelector("[data-pane='" + paneName + "']"));
    /** @type {HTMLElement | null} */
    var node;
    /** @type {HTMLElement | null} */
    var main;
    if (!pane) throw new Error("no pane \"" + paneName + "\"");
    if (REGIONS.indexOf(name) < 0) throw new Error("no pane region \"" + name + "\"");
    node = /** @type {HTMLElement | null} */ (pane.querySelector("[data-phc-region='" + name + "']"));
    if (node || name === "main" && !pane.querySelector("[data-phc-region]")) return node || pane;
    // The first region a pane asks for wraps what is already in it as `main`.
    main = /** @type {HTMLElement | null} */ (pane.querySelector("[data-phc-region='main']"));
    if (!main) {
      main = ui.element("div", "phc-pane-main");
      main.setAttribute("data-phc-region", "main");
      while (pane.firstChild) main.appendChild(pane.firstChild);
      pane.appendChild(main);
    }
    if (name === "main") return main;
    node = name === "inspector" ? ui.element("aside", "phc-pane-inspector") :
      ui.element("div", name === "actions" ? "phc-pane-actions" : "phc-pane-tools");
    node.setAttribute("data-phc-region", name);
    if (name === "inspector") {
      node.hidden = true;
      node.setAttribute("aria-label", "Inspector");
      pane.classList.add("has-inspector");
      pane.appendChild(node);
    } else main.insertBefore(node, main.firstChild);
    return node;
  }

  /**
   * @param {{ name: string, pane: string, region: string }} entry
   * @returns {HTMLElement}
   */
  function mount(entry) {
    var root = /** @type {HTMLElement | null} */ (document.querySelector("[data-section='" + entry.name + "']"));
    if (root) return root;
    if (!document.querySelector("[data-pane='" + entry.pane + "']")) {
      throw new Error("panel section \"" + entry.name + "\" names no pane \"" + entry.pane + "\"");
    }
    root = ui.element("section");
    root.setAttribute("data-section", entry.name);
    if (entry.region === "inspector") root.tabIndex = -1;
    region(entry.pane, entry.region).appendChild(root);
    return root;
  }

  /* An inspector shows one section. Each section's `when(state)` answers false, true or "hold": the
     first to hold wins, because it has a draft the user must not lose sight of; otherwise the first to
     answer true, by tier and then order. `when` runs after every section has rendered, so it may read
     what its own render just worked out. If the section that had the focus is hidden, the focus moves
     to the one now shown. */
  /** @param {{ name: string, when?: (state: PanelState) => boolean | "hold" }} entry */
  function wants(entry) {
    try { return entry.when ? entry.when(state) : true; } catch (error) {
      if (window.console) window.console.error("panel section \"" + entry.name + "\" failed its when", error);
      return false;
    }
  }

  /**
   * @param {Node | null} root
   * @param {Node | null} node
   */
  function within(root, node) {
    for (; node; node = node.parentNode) if (node === root) return true;
    return false;
  }

  /* Whether a section is holding the pane's inspector. A control that would open another section there
     asks first, and says why it cannot, rather than opening something the user will not see. */
  /** @param {string} paneName */
  function inspectorHeld(paneName) {
    return sections.some(function (entry) {
      return entry.region === "inspector" && entry.pane === paneName && wants(entry) === "hold";
    });
  }

  /** @param {Node | null} node */
  function insidePane(node) {
    /** @type {any} */
    var current = node;
    for (; current; current = current.parentNode) {
      if (typeof current.getAttribute === "function" && current.getAttribute("data-pane") !== null) return true;
    }
    return false;
  }

  /** @param {Record<string, boolean>=} renderedPanes */
  function showInspectors(renderedPanes) {
    /**
     * @type {Record<string, Array<{
     *   entry: typeof sections[number], root: HTMLElement, want: boolean | "hold"
     * }>>}
     */
    var byPane = Object.create(null);
    sections.forEach(function (entry) {
      if (renderedPanes && !renderedPanes[entry.pane]) return;
      var root = entry.region === "inspector" ?
        /** @type {HTMLElement | null} */ (document.querySelector("[data-section='" + entry.name + "']")) : null;
      if (root) (byPane[entry.pane] = byPane[entry.pane] || []).push({ entry: entry, root: root, want: wants(entry) });
    });
    Object.keys(byPane).forEach(function (paneName) {
      var candidates = byPane[paneName].slice().sort(function (left, right) {
        return TIERS.indexOf(left.entry.tier || "") - TIERS.indexOf(right.entry.tier || "") ||
          left.entry.order - right.entry.order || left.entry.registered - right.entry.registered;
      });
      var chosen = candidates.filter(function (item) { return item.want === "hold"; })[0] ||
        candidates.filter(function (item) { return item.want; })[0] || null;
      var active = document.activeElement, lostFocus = false;
      candidates.forEach(function (item) {
        var hide = item !== chosen;
        if (hide && !item.root.hidden && within(item.root, active)) lostFocus = true;
        item.root.hidden = hide;
      });
      region(paneName, "inspector").hidden = !chosen;
      if (lostFocus && chosen) chosen.root.focus();
    });
  }

  /* One section's failure stays in that section: the shell, the notices and every other section still
     paint, so a refusal warning is never hidden by an unrelated error. The host log records it. */
  /** @param {typeof sections[number]} entry */
  function renderSection(entry) {
    try {
      entry.render(mount(entry), state, send);
    } catch (error) {
      if (window.console) window.console.error("panel section \"" + entry.name + "\" failed to render", error);
      report("panel_render_failed", entry.name, error);
    }
  }

  /* A page failure the host log records: the event, the section it happened in, the error's class and the
     panel's own frames, never the message, which can carry Model content. A page caught in a failure loop
     reports its first MAX_REPORTS and then stays quiet. Reporting never throws. */
  var MAX_REPORTS = 20, reports = 0;
  var JS_FRAME = /^\s+at (?:(\S+) \()?\S*?\/html\/([\w\/.-]+\.js):(\d+):\d+\)?$/;
  /* `fixedClass`, when given, is the class to name in place of the error's, with no frames: an event that is
     not an error, such as a Content-Security-Policy violation. */
  /**
   * @param {string} event
   * @param {string | null} sectionName
   * @param {any} error
   * @param {string=} fixedClass
   */
  function report(event, sectionName, error, fixedClass) {
    if (reports >= MAX_REPORTS) return;
    reports += 1;
    try {
      send("panel.diagnostic", { event: event, section: sectionName || null,
        error_class: fixedClass || errorClass(error), frames: fixedClass ? [] : stackFrames(error) });
    } catch (ignored) { /* the report itself failed; the page carries on */ }
  }
  /* A rejection can be any value and an error's name can be set by anyone, so only the language's own error
     types are named; any other Error is "Error" and anything else "NotAnError". */
  var ERROR_TYPES = ["Error", "TypeError", "RangeError", "ReferenceError", "SyntaxError", "URIError", "EvalError"];
  /** @param {any} error */
  function errorClass(error) {
    if (Object.prototype.toString.call(error) !== "[object Error]") return "NotAnError";
    return ERROR_TYPES.indexOf(error.name) >= 0 ? error.name : "Error";
  }
  /* Chromium starts a stack with the error's own "Name: message", which may span lines or look like a frame;
     only the lines after it are frames. A stack that does not start that way gives none. */
  /**
   * @param {any} error
   * @returns {PanelDiagnosticFrame[]}
   */
  function stackFrames(error) {
    var stack = String(error && error.stack || ""), head = String(error);
    if (!error || !error.stack || stack.indexOf(head) !== 0) return [];
    return /** @type {PanelDiagnosticFrame[]} */ (stack.slice(head.length).split("\n").map(function (line) {
      var match = JS_FRAME.exec(line);
      return match && { file: "html/" + match[2], line: Number(match[3]), method: match[1] || "?" };
    }).filter(Boolean).slice(0, 20));
  }
  /* Cmd+Z and Cmd+Shift+Z (Ctrl+Z, Ctrl+Shift+Z and Ctrl+Y on Windows) step SketchUp's own Undo and Redo for the
     shown Model, as they do in the model window. A text field being edited keeps the keys for its own text; a
     grid cell at rest is read-only, so it passes them on. Nothing is sent while no Model is shown, or while a
     dialog is open: a held form's draft stays on the revision it read. */
  /** @param {any} node */
  function textEditing(node) {
    return Boolean(node) && (Boolean(node.isContentEditable) || clipboardKeys.textField(node) && !node.readOnly);
  }
  /** @param {KeyboardEvent} event */
  function historyKey(event) {
    var key = String(event.key || "").toLowerCase();
    if (!(event.metaKey || event.ctrlKey) || event.altKey || event.defaultPrevented) return;
    var redo = (key === "z" && event.shiftKey) || (key === "y" && event.ctrlKey && !event.metaKey && !event.shiftKey);
    if (!(key === "z" || redo) || state.session === null || textEditing(event.target) || openModal()) return;
    if (event.preventDefault) event.preventDefault();
    if (redo) send("panel.redo", { session: state.session });
    else send("panel.undo", { session: state.session });
  }
  if (document.addEventListener) document.addEventListener("keydown", historyKey);
  clipboardKeys.listen();
  function reportVisibility() {
    var visibility = document.visibilityState;
    if (visibility !== "hidden" && visibility !== "visible") return;
    var restored = visibility === "visible" && lastVisibility === "hidden";
    lastVisibility = visibility;
    // Send the resync first so its full snapshot can also cover the refresh queued on restore.
    if (restored && snapshotResyncAt !== null) {
      snapshotResyncAt = Date.now();
      requestSnapshot();
    }
    send("panel.visibility", { state: visibility });
  }
  if (document.addEventListener) document.addEventListener("visibilitychange", reportVisibility);
  // Closing the active document tells the host nothing; the panel's window gaining focus lets it catch up.
  if (window.addEventListener) window.addEventListener("focus", function () {
    if (document.visibilityState === "visible") reportVisibility();
    if (snapshotResyncAt !== null && markSnapshotResync()) requestSnapshot();
    else send("panel.focus", {});
  });
  if (window.addEventListener) {
    window.addEventListener("error", function (event) { report("panel_uncaught_error", null, event && event.error); });
    window.addEventListener("unhandledrejection", function (event) {
      report("panel_unhandled_rejection", null, event && event.reason);
    });
    /* Something the page's Content-Security-Policy blocked. The violated directive and URL stay in the page:
       the log takes no free text. */
    window.addEventListener("securitypolicyviolation", function () {
      report("panel_csp_violation", null, null, "SecurityPolicyViolation");
    });
  }

  function render() {
    ui.attachTooltip(document.body);
    api.state = state;
    renderNotice();
    renderUnitToggle();
    applyTab();
    renderNoModel();
    if (state.session !== null) {
      var sessionChanged = state.session !== lastRenderedSession;
      var actionResult = state.ui.actionResult;
      var actionResultChanged = actionResult !== lastRenderedActionResult;
      var forceAll = unanswered.length > 0;
      /** @type {string | undefined} */
      var actionOwnerPane;
      if (actionResultChanged && actionResult && typeof actionResult.request_id === "string") {
        if (Object.prototype.hasOwnProperty.call(actionPanes, actionResult.request_id)) {
          actionOwnerPane = actionPanes[actionResult.request_id];
          delete actionPanes[actionResult.request_id];
        } else if (actionPanesOverflowed) {
          forceAll = true;
        }
      }
      var activeTab = state.ui.activeTab;
      /** @type {Record<string, boolean>} */
      var renderedPanes = Object.create(null);
      /** @type {Record<string, boolean>} */
      var nextMounted = sessionChanged ? Object.create(null) : mountedPanes;
      sections.forEach(function (entry) {
        var existing = document.querySelector("[data-section='" + entry.name + "']");
        var isPane = existing ? insidePane(existing) : true;
        var shouldRender = !isPane || entry.pane === activeTab || forceAll ||
          entry.pane === actionOwnerPane || (sessionChanged && Boolean(mountedPanes[entry.pane]));
        if (!shouldRender && entry.renderWhenHidden) {
          try { shouldRender = entry.renderWhenHidden(state); } catch (error) {
            report("panel_render_failed", entry.name, error);
          }
        }
        if (!shouldRender) return;
        renderSection(entry);
        if (isPane) {
          nextMounted[entry.pane] = true;
          renderedPanes[entry.pane] = true;
        }
      });
      mountedPanes = nextMounted;
      lastRenderedSession = state.session;
      lastRenderedActionResult = actionResult;
      showInspectors(renderedPanes);
    } else if (state.ui.noModel) {
      lastRenderedSession = null;
      lastRenderedActionResult = null;
      sections.filter(function (entry) { return entry.withoutModel; }).forEach(renderSection);
    }
    renderRecovery();
    var body = /** @type {PanelElement} */ (document.body);
    if (body._checkTooltip) body._checkTooltip();
  }

  /* With no Model active the panes would keep the closed Model's last screen; they hide behind one line that
     says how to show a Model. The host sends such a snapshot when it learns the Model it showed has closed. */
  /** @type {HTMLParagraphElement | null} */
  var noModelNote = null;
  function renderNoModel() {
    var none = Boolean(state.ui.noModel);
    var panes = /** @type {HTMLElement | null} */ (document.querySelector(".panel-panes"));
    if (!panes) return;
    // A dialog the closed Model's screen held open (a form, a review) can only send to a session that is gone,
    // so it closes with it; a Model shown later is a new session and builds its screens afresh.
    if (none && !panes.hidden) {
      Array.prototype.forEach.call(document.querySelectorAll("dialog"),
        /** @param {PanelDialogElement} dialog */ function (dialog) {
          if (feedbackDialog && dialog === feedbackDialog.dialog) return;
          if (dialog.closeModal) dialog.closeModal();
          else if (dialog.open && dialog.close) dialog.close();
        });
    }
    if (none && !noModelNote && panes.parentNode) {
      noModelNote = ui.element("p", "phc-no-model", "No Model is active. Click a SketchUp document window to show " +
        "it here.");
      noModelNote.setAttribute("role", "status");
      panes.parentNode.insertBefore(noModelNote, panes);
    }
    if (noModelNote) noModelNote.hidden = !none;
    panes.hidden = none;
  }

  /* One floating notice above the panes, so a late message never reflows the page. Warnings and errors stay
     until dismissed; information fades on the next interaction; a success confirmation also fades by itself. */
  function renderNotice() {
    var layer = document.querySelector("[data-notice-layer]");
    var current = state.ui.notice;
    if (!layer) return;
    if (!notice) notice = ui.floatingNotice(document.body);
    var host = messageHost(layer);
    if (notice.parentNode !== host) host.appendChild(notice);
    if (current === shownNotice) return;
    shownNotice = current;
    if (!current) { notice.clear(); return; }
    notice.show(current.message, { tone: current.tone, action: current.action,
      persistent: current.tone === "warning" || current.tone === "error" });
  }

  /* The open modal on top: the one opened last, whatever its place in the document. */
  /** @returns {PanelDialogElement | null} */
  function openModal() {
    /** @type {PanelDialogElement | null} */
    var top = null;
    Array.prototype.forEach.call(document.querySelectorAll("dialog"),
      /** @param {PanelDialogElement} node */ function (node) {
        if (node.open && (!top || (node.modalOrder || 0) >= (top.modalOrder || 0))) top = node;
      });
    return top;
  }

  /* Where a message shows. An open modal makes the page behind it inert, so a message, and any way out it offers,
     sits in the modal, in one holder that moves to whichever modal is on top. Two sticky boxes do not stack, so the
     footer above the holder is raised by its height (overlay.css); that is set on the page because an observer
     hears of no change when the holder moves between two modals at one height. */
  /** @type {HTMLDivElement | null} */
  var modalMessages = null;
  /** @param {Element} layer */
  function messageHost(layer) {
    var modal = openModal();
    if (!modal) return layer;
    if (!modalMessages) {
      var holder = modalMessages = ui.element("div", "phc-dialog-messages");
      if (window.ResizeObserver) {
        new window.ResizeObserver(function () {
          document.documentElement.style.setProperty("--dialog-messages-height", holder.offsetHeight + "px");
        }).observe(holder);
      }
    }
    if (modalMessages.parentNode !== modal) modal.appendChild(modalMessages);
    return modalMessages;
  }

  function applyTab() {
    var name = state.ui.activeTab;
    Array.prototype.forEach.call(document.querySelectorAll("[data-pane]"),
      /** @param {HTMLElement} pane */ function (pane) {
        pane.hidden = pane.getAttribute("data-pane") !== name;
      });
    Array.prototype.forEach.call(document.querySelectorAll("[data-tab]"),
      /** @param {HTMLElement} tab */ function (tab) {
        var current = tab.getAttribute("data-tab") === name;
        tab.setAttribute("aria-pressed", String(current));
        // A tab row narrower than its tabs scrolls; the current tab stays in view.
        if (current && tab.scrollIntoView) tab.scrollIntoView({ block: "nearest", inline: "nearest" });
      });
  }

  /** @param {string} name */
  function showTab(name) {
    if (!document.querySelector("[data-pane='" + name + "']")) return;
    if (name !== state.ui.activeTab) {
      var refusing = Object.keys(navigationGuards).filter(function (key) {
        return Boolean(navigationGuards[key].guard(name));
      })[0];
      if (refusing) {
        var entry = navigationGuards[refusing];
        var reason = entry.guard(name);
        if (reason) notify(reason, "warning");
        if (entry.refused) entry.refused();
        return;
      }
    }
    var changed = name !== state.ui.activeTab;
    state = withUI(state, { activeTab: name,
      tabVisit: changed ? (state.ui.tabVisit || 0) + 1 : (state.ui.tabVisit || 0) });
    render();
  }

  /* Shows `name`'s tab through the same guards as a tab click, then hands `intent` to each of that tab's
     sections that registered `onNavigate(root, intent)`, so a control elsewhere can open a tab at the
     right place. Returns whether the tab is shown; a refusing guard has already said why. */
  /**
   * @param {string} name
   * @param {Record<string, any>=} intent
   */
  function navigate(name, intent) {
    showTab(name);
    if (state.ui.activeTab !== name) return false;
    sections.forEach(function (entry) {
      if (entry.pane === name && entry.onNavigate) entry.onNavigate(mount(entry), intent || {});
    });
    return true;
  }

  /**
   * @param {string} name
   * @param {(root: HTMLElement, state: PanelState, send: PanelSendFn) => void} renderFunction
   * @param {PanelSectionOptions=} options
   */
  function section(name, renderFunction, options) {
    var entry = { name: name, render: renderFunction, pane: (options && options.pane) || "overview",
      region: (options && options.region) || "main", when: options && options.when,
      tier: options && options.tier,
      order: options && options.order !== undefined ? options.order : DEFAULT_ORDER,
      renderWhenHidden: options && options.renderWhenHidden,
      onNavigate: options && options.onNavigate, withoutModel: Boolean(options && options.withoutModel),
      registered: sections.length };
    if (REGIONS.indexOf(entry.region) < 0) {
      throw new Error("panel section \"" + name + "\" names no region \"" + entry.region + "\"");
    }
    if (entry.region === "inspector" && TIERS.indexOf(entry.tier || "") < 0) {
      throw new Error("inspector section \"" + name + "\" needs a tier: " + TIERS.join(", "));
    }
    if (!document.querySelector("[data-section='" + name + "']") &&
        !document.querySelector("[data-pane='" + entry.pane + "']")) {
      throw new Error("panel section \"" + name + "\" names no pane \"" + entry.pane + "\"");
    }
    sections.push(entry);
    sections.sort(function (left, right) {
      return left.order - right.order || left.registered - right.registered;
    });
    if (state.session !== null) {
      var root = mount(entry);
      var isPane = insidePane(root);
      if (!isPane || entry.pane === state.ui.activeTab) {
        renderSection(entry);
        if (isPane) {
          mountedPanes[entry.pane] = true;
          /** @type {Record<string, boolean>} */
          var renderedPanes = Object.create(null);
          renderedPanes[entry.pane] = true;
          showInspectors(renderedPanes);
        }
      }
    }
  }

  /**
   * @param {string} key
   * @param {{ scope?: string, system?: string }=} extra
   * @returns {string | null}
   */
  function preferenceValue(key, extra) {
    var current = preferences.current();
    var details = extra || {};
    if (key === "unit_system") return current.unitSystem;
    if (key === "table_view") return preferences.tableView(details.scope || "");
    return preferences.dimensionFormat(details.scope || "", /** @type {"SI" | "IP"} */ (details.system || "SI"));
  }

  /* Applies a display preference at once and asks the host to remember it; a refusal restores the previous
     value. `extra` is `{ scope, system }` for a dimension format and `{ scope }`, the host id, for a table
     view. */
  /**
   * @param {string} key
   * @param {string} value
   * @param {{ scope?: string, system?: string }=} extra
   */
  function setPreference(key, value, extra) {
    var details = extra || {};
    var name = key === "dimension_format" ? key + "." + details.scope + "." + details.system :
      key === "table_view" ? key + "." + details.scope : key;
    var requestId = "preferences:" + String(preferenceSequence += 1);
    /** @type {PanelInboundMessages["preferences.set"]} */
    var payload = { request_id: requestId, key: key, value: value };
    if (key === "dimension_format") {
      payload.scope = details.scope;
      payload.system = details.system;
    }
    if (key === "table_view") payload.scope = details.scope;
    pendingPreferences[name] = { requestId: requestId, key: key, value: value, extra: details,
      previous: preferenceValue(key, details) };
    // setPreference renders once, whether or not the choice moves the display profile (a table view does not).
    holdingProfileRepaint(function () { preferences.set(key, value, details); });
    render();
    send("preferences.set", payload);
    return requestId;
  }

  /** @type {"SI" | "IP" | null} */
  var renderedUnitSystem = null;
  function renderUnitToggle() {
    var system = preferences.current().unitSystem;
    if (system === renderedUnitSystem) return;
    renderedUnitSystem = system;
    Array.prototype.forEach.call(document.querySelectorAll("[data-unit-system]"),
      /** @param {HTMLElement} button */ function (button) {
        button.setAttribute("aria-pressed", String(button.getAttribute("data-unit-system") === system));
      });
  }

  /* The one route to the host. An action names the shown session and, unless the caller gives one, the
     revision this page last rendered. */
  /**
   * @template {keyof PanelInboundMessages} K
   * @param {K} type
   * @param {PanelInboundMessages[K]} payload
   */
  function send(type, payload) {
    /** @type {Record<string, any>} */
    var message = copy(payload || {});
    if (type === "action.invoke") {
      if (message.expected_revision === undefined) message.expected_revision = state.revision;
      if (typeof message.request_id === "string" && message.request_id) {
        var tracked = Object.keys(actionPanes);
        if (tracked.length >= MAX_ACTION_PANES &&
            !Object.prototype.hasOwnProperty.call(actionPanes, message.request_id)) {
          delete actionPanes[tracked[0]];
          actionPanesOverflowed = true;
        }
        actionPanes[message.request_id] = state.ui.activeTab;
      }
    }
    if (window.sketchup && window.sketchup.ph_composer_message) {
      window.sketchup.ph_composer_message(JSON.stringify({ type: type, payload: message }));
    }
  }

  /* Requests the host has not answered in time (request.js), each with its way out. They are kept apart from
     the single notice slot, so no other message, and no dismissal, can take the way out away; each goes when
     its request settles. An edit is never sent again: Check status asks the host what became of it, which
     also brings the Model's state up to date. Any other request can only stop waiting; its answer, if it
     still comes, is ignored, so its result is left for the user to check. */
  /** @type {Array<{ channel: PanelRequestChannel, id: string }>} */
  var unanswered = [];
  /** @type {HTMLDivElement | null} */
  var recovery = null;
  /** @param {PanelRequestChannel} channel */
  function unconfirmed(channel) {
    if (channel.session !== state.session || !channel.pending) return;
    if (!unanswered.some(function (item) { return item.channel === channel && item.id === channel.pending; })) {
      unanswered.push({ channel: channel, id: channel.pending });
    }
    render();
  }
  request.onUnconfirmed(unconfirmed);

  /* After every section has rendered, since a section's render is where its request settles. The bar sits in
     an open modal when there is one, because the page behind it cannot be reached. */
  function renderRecovery() {
    var layer = document.querySelector("[data-notice-layer]"), host;
    unanswered = unanswered.filter(function (item) {
      return item.channel.pending === item.id && !item.channel.abandoned && item.channel.session === state.session;
    });
    if (!layer) return;
    if (!recovery) {
      recovery = ui.element("div", "phc-floating-notice phc-recovery");
      recovery.setAttribute("data-tone", "warning");
      recovery.setAttribute("role", "alert");
    }
    recovery.hidden = !unanswered.length;
    recovery.replaceChildren.apply(recovery, unanswered.map(recoveryRow));
    host = messageHost(layer);
    if (recovery.parentNode !== host) host.appendChild(recovery);
  }
  ui.onModalChange(function () { renderNotice(); renderRecovery(); });
  /** @param {{ channel: PanelRequestChannel, id: string }} item */
  function recoveryRow(item) {
    var channel = item.channel, action = channel.message === "action.invoke";
    var row = ui.element("div", "phc-recovery-row");
    row.appendChild(ui.element("span", "phc-floating-notice-message", action ?
      "PH-Composer has not confirmed this change yet. It may have been applied, or its answer was lost." :
      "PH-Composer has not answered this request yet, so its result is not known."));
    // Bound to the request that raised it: a later request on the same channel is never checked or dropped.
    row.appendChild(ui.button(action ? "Check status" : "Stop waiting", function () {
      if (channel.pending !== item.id) { repaint(); return; }
      if (action) channel.checkStatus(); else { channel.abandon(); repaint(); }
    }));
    return row;
  }

  /* A notice raised by the page itself, such as a refused navigation. It never reaches the host. An
     `action` ({ label, run }) puts the way out on the notice itself, such as cancelling the held draft. */
  /**
   * @param {string} message
   * @param {string=} tone
   * @param {PanelNoticeAction | null=} action
   */
  function notify(message, tone, action) {
    state = withUI(state, { notice: { message: message, tone: tone || "info", action: action || null } });
    render();
  }
  /* Takes down the page's own notice once what it reported no longer holds, such as a refused navigation that
     has since gone through. Only while that message is still the one shown; a newer notice stays. */
  /** @param {string} message */
  function withdraw(message) {
    if (!state.ui.notice || state.ui.notice.message !== message) return;
    state = withUI(state, { notice: null });
    render();
  }

  /* A view may restate a refused or failed outcome of its own request in its users' words; the host's message
     and code stay the contract. Each translator answers text or null for a detached
     `{ request_id, session, outcome }`; `options.owner` names it in diagnostics, and the returned function
     removes it. A translator that throws or answers something other than a string is skipped and logged under
     its owner; it never stops the result being recorded, because the reducer that calls it must return. The
     first string with visible text wins; a blank one declines. Iteration runs over a copy, so disposal during
     a call takes effect from the next outcome. */
  /** @type {Array<{ translate: (payload: PanelRequestResultPayload) => string | null | undefined, owner: string }>} */
  var translators = [];
  /**
   * @param {(payload: PanelRequestResultPayload) => string | null | undefined} translate
   * @param {{ owner?: string }=} options
   */
  function outcomeText(translate, options) {
    var owner = options && options.owner;
    if (typeof translate !== "function") throw new Error("panel.outcomeText needs a function");
    if (owner !== undefined && (typeof owner !== "string" || !owner)) {
      throw new Error("panel.outcomeText owner must be a nonempty string");
    }
    var entry = { translate: translate, owner: owner || "anonymous" };
    translators.push(entry);
    return function dispose() {
      var index = translators.indexOf(entry);
      if (index >= 0) translators.splice(index, 1);
    };
  }
  /** @param {PanelRequestResultPayload} payload */
  function outcomeWords(payload) {
    var current = translators.slice();
    for (var index = 0; index < current.length; index += 1) {
      var text;
      try { text = current[index].translate(JSON.parse(JSON.stringify(payload))); } catch (error) {
        translatorFailed(current[index], "threw", error);
        continue;
      }
      if (text === null || text === undefined || text === "") continue;
      if (typeof text !== "string") { translatorFailed(current[index], "answered " + typeof text); continue; }
      if (!text.trim()) continue;
      return text;
    }
    return null;
  }
  /* A diagnostic must not become a second failure: a missing or throwing console is ignored. */
  /**
   * @param {{ owner: string }} entry
   * @param {string} what
   * @param {any=} error
   */
  function translatorFailed(entry, what, error) {
    try {
      if (window.console) window.console.error("panel.outcomeText " + entry.owner + " " + what, error || "");
    } catch (ignored) { /* the console itself failed */ }
  }

  /* Sent once the page has started, so the first snapshot has somewhere to render. */
  /* Every module has started: a table view whose host never declared itself is a registration mistake. */
  function ready() {
    var orphans = tableViews.unhosted();
    if (orphans.length && window.console) window.console.error("table views with no host: " + orphans.join(", "));
    send("panel.ready", {});
    reportVisibility();
  }

  /* A presentation-only change: a section that owns local view state (a selection, a filter, an open
     row) repaints every section from the state already in hand. It never reaches the host. */
  function repaint() { render(); }

  /** @param {string | null=} incident */
  function openFeedback(incident) {
    var tab = state.ui.activeTab;
    var button = document.querySelector("[data-tab='" + tab + "']");
    var label = button && (button.getAttribute("aria-label") || (button.textContent || "").trim());
    if (!feedbackDialog) feedbackDialog = new feedback.FeedbackDialog(send);
    feedbackDialog.open(tab, incident, label || tab);
  }

  /* The display profile (unit system, dimension formats, number format) has one repaint owner: the panel renders
     every section once when it moves. A step that renders when it ends, a received message or a preference
     chosen here, holds that render so the change shows in the step's own. Components that patch their own
     nodes (record edits, unit fields) keep their own subscriptions. */
  var profileHolds = 0, profileMoved = false;
  preferences.subscribe(function () {
    if (profileHolds) profileMoved = true;
    else render();
  });
  /* Runs work with the profile's render held; answers whether the profile moved since the outermost hold
     began. */
  /** @param {() => void} work */
  function holdingProfileRepaint(work) {
    if (!profileHolds) profileMoved = false;
    profileHolds += 1;
    try { work(); } finally { profileHolds -= 1; }
    return profileMoved;
  }

  /* Building Segment settings sections, by namespace (context/EXTENSIBILITY.md, "Building Segment settings").
     A feature that stores settings on a Building Segment registers one section for its namespace; the Zones
     tab's settings dialog lists them by `order` after its own General section, and Save sends the
     `collect(draft)` of each one the user changed as that namespace's payload. `readOnly` sections render and
     collect nothing. */
  /** @type {Array<PanelSegmentSettingsSpec & { namespace: string }>} */
  var settingsSections = [];
  /**
   * @param {string} namespace
   * @param {PanelSegmentSettingsSpec} spec
   */
  function segmentSettingsSection(namespace, spec) {
    if (!namespace || !spec || !spec.title || typeof spec.render !== "function") {
      throw new Error("A Building Segment settings section needs a namespace, a title and render.");
    }
    if (!spec.readOnly && typeof spec.collect !== "function") {
      throw new Error("Settings section " + namespace + " collects nothing: give it collect, or readOnly.");
    }
    if (settingsSections.some(function (entry) { return entry.namespace === namespace; })) {
      throw new Error("Duplicate Building Segment settings section " + namespace + ".");
    }
    settingsSections.push(Object.assign({}, spec, { namespace: namespace }));
  }

  /** @type {Array<{ id: string, render: (root: HTMLElement, state: PanelState, send: PanelSendFn) => void,
   *   renderWhenHidden?: (state: PanelState) => boolean, order: number, registered: number }>} */
  var setupModelEntries = [];
  /**
   * @param {string} id
   * @param {(root: HTMLElement, state: PanelState, send: PanelSendFn) => void} renderFunction
   * @param {PanelSetupModelSectionOptions=} options
   */
  function setupModelSection(id, renderFunction, options) {
    if (!id || typeof id !== "string" || typeof renderFunction !== "function") {
      throw new Error("A Setup Model section needs an id and render.");
    }
    if (setupModelEntries.some(function (entry) { return entry.id === id; })) {
      throw new Error("Duplicate Setup Model section " + id + ".");
    }
    setupModelEntries.push({
      id: id,
      render: renderFunction,
      renderWhenHidden: options && options.renderWhenHidden,
      order: options && options.order !== undefined ? options.order : DEFAULT_ORDER,
      registered: setupModelEntries.length
    });
  }

  /** @type {Array<{ id: string,
   *   render: (root: HTMLElement, state: PanelState, send: PanelSendFn, context: PanelExportSuggestionContext) => void,
   *   renderWhenHidden?: (state: PanelState) => boolean, order: number, registered: number }>} */
  var exportSuggestionEntries = [];
  /**
   * @param {string} id
   * @param {(root: HTMLElement, state: PanelState, send: PanelSendFn, context: PanelExportSuggestionContext) => void}
   *   renderFunction
   * @param {PanelExportSuggestionOptions=} options
   */
  function exportSuggestion(id, renderFunction, options) {
    if (!id || typeof id !== "string" || typeof renderFunction !== "function") {
      throw new Error("An Export suggestion needs an id and render.");
    }
    if (exportSuggestionEntries.some(function (entry) { return entry.id === id; })) {
      throw new Error("Duplicate Export suggestion " + id + ".");
    }
    exportSuggestionEntries.push({
      id: id,
      render: renderFunction,
      renderWhenHidden: options && options.renderWhenHidden,
      order: options && options.order !== undefined ? options.order : DEFAULT_ORDER,
      registered: exportSuggestionEntries.length
    });
  }

  /** @type {Array<{ prefix: string, tab: string }>} */
  var worked = [];
  api = { receive: receive, section: section, region: region, inspectorHeld: inspectorHeld, ready: ready,
    state: state, showTab: showTab, navigate: navigate, openFeedback: openFeedback,
    send: send,
    setPreference: setPreference, repaint: repaint, notify: notify, withdraw: withdraw, outcomeText: outcomeText,
    reportRenderFailure: function (name, error) {
      if (window.console) window.console.error("panel contribution \"" + name + "\" failed to render", error);
      report("panel_render_failed", name, error);
    },
    segmentSettingsSection: segmentSettingsSection,
    // The registered sections, in order.
    segmentSettingsSections: function () {
      return settingsSections.slice().sort(function (a, b) { return (a.order || 0) - (b.order || 0); });
    },
    setupModelSection: setupModelSection,
    setupModelSections: function () {
      return setupModelEntries.slice().sort(function (left, right) {
        return left.order - right.order || left.registered - right.registered;
      });
    },
    exportSuggestion: exportSuggestion,
    exportSuggestions: function () {
      return exportSuggestionEntries.slice().sort(function (left, right) {
        return left.order - right.order || left.registered - right.registered;
      });
    },
    // `guard(tab)` answers why the tab may not change, or null; `refused`, when given, runs after a
    // refusal is shown, so a section can point the user at the work that holds the tab.
    navigationGuard: function (name, guard, refused) { navigationGuards[name] = { guard: guard, refused: refused }; },
    // A feature says which tab its records are worked on: `prefix` is its id, which every section it owns
    // starts with. `tabFor(owner)` answers { tab, label } for the longest prefix that is `owner` or ends at one
    // of its dots, or null, so a foundation screen can send the user to a gap without naming any feature.
    workedOn: function (prefix, tab) { worked.push({ prefix: prefix, tab: tab }); },
    tabFor: function (owner) {
      var text = String(owner || "");
      /** @type {{ prefix: string, tab: string } | null} */
      var best = null;
      for (var index = 0; index < worked.length; index += 1) {
        var entry = worked[index];
        var fits = text === entry.prefix || text.indexOf(entry.prefix + ".") === 0;
        if (fits && (!best || entry.prefix.length > best.prefix.length)) best = entry;
      }
      var button = best && document.querySelector("[data-tab='" + best.tab + "']");
      return best && button ? { tab: best.tab,
        label: String(button.textContent || button.getAttribute("aria-label") || "").trim() || best.tab } : null;
    }
  };
  Array.prototype.forEach.call(document.querySelectorAll("[data-tab]"),
    /** @param {HTMLElement} tab */ function (tab) {
      tab.addEventListener("click", function () {
        var name = tab.getAttribute("data-tab");
        if (name) showTab(name);
      });
    });
  Array.prototype.forEach.call(document.querySelectorAll("[data-unit-system]"),
    /** @param {HTMLElement} button */ function (button) {
      button.addEventListener("click", function () {
        var system = button.getAttribute("data-unit-system");
        if (system && preferences.current().unitSystem !== system) setPreference("unit_system", system);
      });
    });
  var feedbackButton = document.querySelector(".phc-app-feedback");
  if (feedbackButton) {
    feedbackButton.appendChild(ui.glyph("message_square"));
    feedbackButton.addEventListener("click", function () { openFeedback(); });
  }
  return api;
});
