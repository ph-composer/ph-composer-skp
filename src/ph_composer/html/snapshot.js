// @ts-check
/* Reads the panel state a render receives: the host's snapshot plus panel.js's `ui` slot. One place knows
   the snapshot's shape, that a section may be absent, and that each section is the outcome of its
   registered query (a refused or failed section carries its message instead of a value).

   Snapshot: { product, version, build: { build, commit }, session, revision, file_name, edit_path, preferences,
               sections: { name: outcome } } */
PhComposerUI.define("snapshot", ["units"], function (units) {
  "use strict";

  /* A section's outcome as the host sent it, or null when the snapshot has none. */
  /**
   * @param {PanelState | null | undefined} state
   * @param {string} name
   * @returns {PanelOutcome | null}
   */
  function section(state, name) { return (state && state.sections && state.sections[name]) || null; }
  /* A section's value when its query completed, or null. */
  /**
   * @param {PanelState | null | undefined} state
   * @param {string} name
   */
  function value(state, name) {
    var outcome = section(state, name);
    return outcome && outcome.status === "completed" ? outcome.value : null;
  }

  /* An authoritative refresh can advance the read stamp while keeping the same completed value. */
  /**
   * @param {PanelState | null | undefined} previous
   * @param {PanelState | null | undefined} current
   * @param {string} name
   */
  function keepsValue(previous, current, name) {
    var before = section(previous, name), after = section(current, name);
    return before === after || Boolean(before && after && before.status === "completed" &&
      after.status === "completed" && before.value === after.value);
  }
  /* The one correlated action result panel.js keeps for the shown Model session. */
  /** @param {PanelState | null | undefined} state */
  function actionResult(state) { return state && state.ui ? state.ui.actionResult : undefined; }

  /* The host may send a user-facing line twice: prose, and the same text as parts whose numbers the panel
     formats in the display units. The parts win; the prose is the fallback. */
  /**
   * @param {{ message_parts?: PanelMessagePart[], message?: string }} item
   * @param {string=} fallback
   */
  function message(item, fallback) { return units.formatParts(item.message_parts, item.message || fallback); }

  /* What a view says of its own request that did not complete, or null when there is nothing to add: panel.js
     has already shown a failure that carries an incident, with Get help, and a notice of the view's would
     replace it. A refusal, and a request the user stopped waiting for, are the view's to say. */
  /**
   * @param {PanelOutcome} outcome
   * @param {string} fallback
   * @returns {string | null}
   */
  function complaint(outcome, fallback) {
    if (outcome.status === "completed" || outcome.detail && outcome.detail.incident) return null;
    return message(outcome, fallback);
  }

  /* Apply only to the exact base chosen by the reducer. Leave that base untouched if any splice
     cannot be applied. Renderers still see complete section outcomes. */
  /**
   * @param {Record<string, PanelOutcome>} previous
   * @param {Record<string, PanelOutcome>} changed
   * @param {Record<string, PanelRowSplice>=} splices
   * @param {number=} revision
   * @returns {Record<string, PanelOutcome> | null}
   */
  function applySectionChanges(previous, changed, splices, revision) {
    /** @type {Record<string, PanelOutcome>} */
    var sections = Object.assign(Object.create(null), previous, changed);
    if (revision === undefined) return splices === undefined ? sections : null;
    if (splices !== undefined && (!splices || typeof splices !== "object" || Array.isArray(splices))) return null;
    var spliceMap = splices || {};
    var names = Object.keys(spliceMap);
    for (var index = 0; index < names.length; index += 1) {
      var name = names[index];
      if (!Object.prototype.hasOwnProperty.call(previous, name) ||
          Object.prototype.hasOwnProperty.call(changed, name)) return null;
      var outcome = spliceRows(previous[name], spliceMap[name]);
      if (!outcome) return null;
      sections[name] = outcome;
    }
    // Every omitted or spliced outcome was read again at the publication's revision. The host sends
    // the whole outcome when its stamp differs, and ordinary context deltas leave omitted stamps alone.
    var kept = Object.keys(previous);
    for (var slot = 0; slot < kept.length; slot += 1) {
      var key = kept[slot];
      if (Object.prototype.hasOwnProperty.call(changed, key)) continue;
      var current = sections[key];
      if (!current || typeof current !== "object" || Array.isArray(current)) return null;
      if (current.revision !== revision) sections[key] = Object.assign({}, current, { revision: revision });
    }
    return sections;
  }

  /**
   * @param {PanelOutcome} outcome
   * @param {PanelRowSplice} splice
   * @returns {PanelOutcome | null}
   */
  function spliceRows(outcome, splice) {
    if (!outcome || outcome.status !== "completed" || !outcome.value || !splice ||
        typeof splice.field !== "string" || !Object.prototype.hasOwnProperty.call(outcome.value, splice.field)) {
      return null;
    }
    var before = outcome.value[splice.field], start = splice.start, remove = splice.remove;
    if (!Array.isArray(before) || !Array.isArray(splice.rows) || !Number.isSafeInteger(start) || start < 0 ||
        start > before.length || !Number.isSafeInteger(remove) || remove < 0 || remove > before.length - start) {
      return null;
    }
    var rows = before.slice(0, start).concat(splice.rows, before.slice(start + remove));
    var value = Object.assign({}, outcome.value);
    value[splice.field] = rows;
    return Object.assign({}, outcome, { value: value });
  }

  return { section: section, value: value, actionResult: actionResult, message: message, complaint: complaint,
    applySectionChanges: applySectionChanges, keepsValue: keepsValue };
});
