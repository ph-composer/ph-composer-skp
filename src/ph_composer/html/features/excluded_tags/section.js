/* Excluded SketchUp tags UI contributions:
   - Setup -> This Model: live summary, chosen tags/folders with Remove, kept PH-Composer holders with Locate,
     and Choose tags… opening the picker dialog.
   - Export tab: neutral suggestion card above the export buttons (queried lazily after Export preflight when
     not dismissed, without re-scanning on unrelated record edits), with Exclude N tags, Choose tags…
     (pre-ticked), and Don't suggest again.
   - panel.workedOn("ph_composer.excluded_tags", "setup"): wires Open Setup on Export Worth checking findings. */
PhComposerUI.define("features/excluded_tags/section",
  ["panel", "workspace", "request", "snapshot", "features/excluded_tags/words.pure",
    "features/excluded_tags/picker.dialog"],
  function (panel, ui, requests, snapshot, words, pickerModule) {
    "use strict";
    var element = ui.element;
    var FEATURE = "ph_composer.excluded_tags";
    var SUMMARY_SECTION = FEATURE + ".summary";
    var SET = FEATURE + ".set";
    var SUGGEST = FEATURE + ".suggest";
    var DISMISS = FEATURE + ".dismiss_suggestion";
    var picker = new pickerModule.PickerDialog();

    // Shared per-Model channels, latest state reference, and Export suggestion cache.
    var session = null;
    var latestState = null;
    var removeChannel = null;
    var locateChannel = null;
    var suggestChannel = null;
    var acceptChannel = null;
    var dismissChannel = null;
    var pendingRemoved = null;
    var pendingAcceptedNames = null;
    var pendingSuggestKey = null;
    var suggested = null;
    var suggestFailedVisit = null;
    var lastEntriesSignature = null;

    function syncSession(state, send) {
      latestState = state;
      if (state.session === session) return;
      session = state.session;
      if (removeChannel) removeChannel.reset();
      if (locateChannel) locateChannel.reset();
      if (suggestChannel) suggestChannel.reset();
      if (acceptChannel) acceptChannel.reset();
      if (dismissChannel) dismissChannel.reset();
      removeChannel = session ? requests.channel(session, send, "excluded-tags-remove", "action.invoke") : null;
      locateChannel = session ? requests.channel(session, send, "excluded-tags-locate", "view.invoke") : null;
      suggestChannel = session ? requests.channel(session, send, "excluded-tags-suggest", "query.invoke") : null;
      acceptChannel = session ? requests.channel(session, send, "excluded-tags-accept", "action.invoke") : null;
      dismissChannel = session ? requests.channel(session, send, "excluded-tags-dismiss", "action.invoke") : null;
      pendingRemoved = null;
      pendingAcceptedNames = null;
      pendingSuggestKey = null;
      suggested = null;
      suggestFailedVisit = null;
      lastEntriesSignature = null;
    }

    function iconSpan(name, size, className) {
      var span = element("span", className || "phc-excluded-tags-icon");
      ui.setSvgIcon(span, name, size);
      return span;
    }

    function currentSummary(state) {
      var outcome = snapshot.section(state, SUMMARY_SECTION);
      if (!outcome) {
        return { outcome: null, value: { entries: [], totals: { excluded_groups: 0, kept_groups: 0 },
          kept: [], suggestion_dismissed: false } };
      }
      if (outcome.status !== "completed" || !outcome.value) return { outcome: outcome, value: null };
      return { outcome: outcome, value: outcome.value };
    }

    function entriesSignature(value) {
      var entries = (value && value.entries) || [];
      return JSON.stringify(entries.map(function (entry) {
        return [entry.kind, entry.persistent_id, Boolean(entry.missing)];
      }));
    }

    function invalidateSuggestion() {
      suggested = null;
      pendingSuggestKey = null;
      suggestFailedVisit = null;
      if (suggestChannel) suggestChannel.reset();
    }

    function settleAll(state, send) {
      syncSession(state, send);
      picker.settle(state, send);

      var info = currentSummary(state);
      if (info.outcome && info.value) {
        var sig = entriesSignature(info.value);
        if (lastEntriesSignature !== null && sig !== lastEntriesSignature) invalidateSuggestion();
        lastEntriesSignature = sig;
      }

      var removed = removeChannel && removeChannel.consume(state);
      if (removed) {
        var entry = pendingRemoved;
        pendingRemoved = null;
        if (removed.status === "completed" && entry) {
          invalidateSuggestion();
          var remaining = removed.value && Array.isArray(removed.value.entries) ? removed.value.entries : null;
          panel.notify(words.removedNotice(entry, remaining), "success");
        }
      }

      if (locateChannel) locateChannel.consume(state);

      var suggestionOutcome = suggestChannel && suggestChannel.consume(state);
      if (suggestionOutcome) {
        var key = pendingSuggestKey;
        pendingSuggestKey = null;
        if (suggestionOutcome.status === "completed" && suggestionOutcome.value && key &&
            key.entriesSig === lastEntriesSignature) {
          suggested = {
            revision: key.revision,
            entriesSig: key.entriesSig,
            tabVisit: key.tabVisit,
            value: suggestionOutcome.value
          };
          suggestFailedVisit = null;
        } else {
          suggested = null;
          suggestFailedVisit = state.ui.tabVisit || 0;
        }
      }

      var accepted = acceptChannel && acceptChannel.consume(state);
      if (accepted) {
        var tagNames = pendingAcceptedNames;
        pendingAcceptedNames = null;
        if (accepted.status === "completed" && tagNames) {
          invalidateSuggestion();
          panel.notify(words.excludedNotice(tagNames, true), "success");
        }
      }

      var dismissed = dismissChannel && dismissChannel.consume(state);
      if (dismissed && dismissed.status === "completed") {
        invalidateSuggestion();
        panel.notify(words.dismissedNotice(), "success");
      }
    }

    function openPickerFrom(preselectTagIds, fromExport) {
      var info = currentSummary(latestState);
      var entries = (info.value && info.value.entries) || [];
      picker.open({
        currentEntries: entries,
        preselectTagIds: preselectTagIds || [],
        fromExport: Boolean(fromExport),
        onApplied: function (appliedNames, cameFromExport) {
          invalidateSuggestion();
          panel.notify(words.excludedNotice(appliedNames, cameFromExport), "success");
        }
      });
    }

    function removeEntry(target) {
      if (!removeChannel || removeChannel.busy()) return;
      var info = currentSummary(latestState);
      var entries = (info.value && info.value.entries) || [];
      var next = entries.filter(function (entry) {
        return !(entry.kind === target.kind && entry.persistent_id === target.persistent_id);
      }).map(function (entry) {
        return { kind: entry.kind, persistent_id: entry.persistent_id };
      });
      var expected = entries.map(function (entry) {
        return { kind: entry.kind, persistent_id: entry.persistent_id };
      });
      pendingRemoved = target;
      removeChannel.run(SET, { entries: next, expected_entries: expected });
      panel.repaint();
    }

    function locateHolder(holder) {
      if (!locateChannel || locateChannel.busy() || !holder.locate) return;
      locateChannel.run(holder.locate.name, holder.locate.params || {});
    }

    // Keep the heading, summary paragraph and Choose tags button mounted across summary updates so
    // formDialog.closeModal() restores keyboard focus directly to the still-connected opener button.
    function ensureSetupShell(root) {
      if (root._excludedTagsShell) return root._excludedTagsShell;
      var group = element("div", "phc-setup-group");
      var heading = element("h2", "", "Excluded SketchUp tags ");
      var infoIcon = element("span", "phc-excluded-tags-info");
      infoIcon.tabIndex = 0;
      infoIcon.setAttribute("role", "img");
      infoIcon.setAttribute("aria-label", words.INFO);
      ui.tooltip(infoIcon, words.INFO);
      ui.setSvgIcon(infoIcon, "info", 15);
      heading.appendChild(infoIcon);
      group.appendChild(heading);

      var entry = element("div", "phc-setup-entry");
      var summaryNode = element("p", "", "");
      var chooseButton = ui.button("Choose tags…", function () { openPickerFrom([], false); });
      entry.appendChild(summaryNode);
      entry.appendChild(chooseButton);
      group.appendChild(entry);

      var body = element("div");
      group.appendChild(body);
      root.replaceChildren(group);
      root._excludedTagsShell = { summaryNode: summaryNode, chooseButton: chooseButton, body: body };
      return root._excludedTagsShell;
    }

    function paintSetup(root, state) {
      var shell = ensureSetupShell(root);
      var info = currentSummary(state);
      var summary = info.value;
      var busy = Boolean(removeChannel && removeChannel.busy());

      if (!summary) {
        var problem = (info.outcome && (snapshot.complaint(info.outcome,
          "Excluded SketchUp tags could not be read.") || info.outcome.message)) ||
          "Excluded SketchUp tags could not be read.";
        shell.summaryNode.textContent = problem;
        shell.chooseButton.disabled = true;
        shell.body.replaceChildren();
        return;
      }

      shell.summaryNode.textContent = words.setupSummary(summary);
      shell.chooseButton.disabled = busy;

      var bodyNodes = [];
      var rows = summary.entries || [];
      if (rows.length) {
        var list = element("ul", "phc-excluded-tags-rows");
        list.setAttribute("aria-label", "Excluded SketchUp tags");
        rows.forEach(function (row) {
          var sub = words.entrySubtext(row);
          var li = element("li", "phc-excluded-tags-row");
          li.appendChild(iconSpan(row.kind === "folder" ? "folder" : "tag", 16));
          var text = element("div", "phc-excluded-tags-row-text");
          text.appendChild(element("b", "", row.name));
          var detail = element("span");
          if (sub.missing) {
            detail.appendChild(element("span", "phc-excluded-tags-missing", "Missing"));
            detail.appendChild(element("span", "", " " + sub.text));
          } else {
            detail.textContent = sub.text;
          }
          text.appendChild(detail);
          li.appendChild(text);
          var removeBtn = ui.button("Remove", function () { removeEntry(row); }, busy);
          removeBtn.setAttribute("aria-label", "Remove " + row.name + " from the excluded tags");
          ui.tooltip(removeBtn, sub.removeTip);
          li.appendChild(removeBtn);
          list.appendChild(li);
        });
        bodyNodes.push(list);
      }

      var kept = summary.kept || [];
      if (kept.length) {
        var keptCount = (summary.totals && summary.totals.kept_groups) || kept.length;
        var lead = words.keptLead(keptCount);
        var box = element("div", "phc-excluded-tags-kept");
        box.setAttribute("role", "status");
        var leadRow = element("p");
        leadRow.appendChild(iconSpan("alert", 16, "phc-excluded-tags-kept-icon"));
        var leadText = element("span");
        leadText.appendChild(element("b", "", lead.bold));
        leadText.appendChild(element("span", "", " " + lead.rest));
        leadRow.appendChild(leadText);
        box.appendChild(leadRow);
        var keptList = element("ul");
        kept.forEach(function (holder) {
          var li = element("li");
          li.appendChild(element("span", "", holder.message));
          li.appendChild(ui.button("Locate", function () { locateHolder(holder); }));
          keptList.appendChild(li);
        });
        box.appendChild(keptList);
        bodyNodes.push(box);
      }

      shell.body.replaceChildren.apply(shell.body, bodyNodes);
    }

    function renderSetup(root, state, send) {
      settleAll(state, send);
      if (state.ui.activeTab !== "setup") return;
      var info = currentSummary(state);
      var busy = Boolean(removeChannel && removeChannel.busy());
      ui.memoPaint(root, "excluded-tags-setup", [state.session, info.outcome, busy], function () {
        paintSetup(root, state);
      });
    }

    function acceptSuggestion(tags) {
      if (!acceptChannel || acceptChannel.busy()) return;
      var info = currentSummary(latestState);
      var existing = (info.value && info.value.entries) || [];
      var entries = existing.map(function (entry) {
        return { kind: entry.kind, persistent_id: entry.persistent_id };
      });
      var seen = Object.create(null);
      entries.forEach(function (entry) { seen[words.entryKey(entry)] = true; });
      tags.forEach(function (tag) {
        var key = "tag:" + String(tag.persistent_id);
        if (!seen[key]) {
          seen[key] = true;
          entries.push({ kind: "tag", persistent_id: tag.persistent_id });
        }
      });
      var expected = existing.map(function (entry) {
        return { kind: entry.kind, persistent_id: entry.persistent_id };
      });
      pendingAcceptedNames = tags.map(function (tag) { return tag.name; });
      acceptChannel.run(SET, { entries: entries, expected_entries: expected });
      panel.repaint();
    }

    function dismissSuggestion() {
      if (!dismissChannel || dismissChannel.busy()) return;
      dismissChannel.run(DISMISS, { dismissed: true });
      panel.repaint();
    }

    function paintSuggestion(root, tags, busy) {
      var box = element("section", "phc-excluded-tags-suggest");
      box.setAttribute("aria-label", "Suggestion");
      box.appendChild(element("h2", "", words.SUGGESTION_HEADING));
      var list = element("ul");
      tags.forEach(function (tag) {
        var li = element("li");
        li.appendChild(iconSpan("tag", 15));
        li.appendChild(element("b", "", tag.name));
        li.appendChild(element("span", "", words.number(tag.edge_count) + " Edges"));
        list.appendChild(li);
      });
      box.appendChild(list);
      box.appendChild(element("p", "", words.SUGGESTION_BODY));
      var actions = element("div", "phc-excluded-tags-suggest-actions");
      actions.appendChild(ui.button("Exclude " + words.plural(tags.length, "tag"), function () {
        acceptSuggestion(tags);
      }, busy));
      actions.appendChild(ui.button("Choose tags…", function () {
        openPickerFrom(tags.map(function (tag) { return tag.persistent_id; }), true);
      }, busy));
      var quiet = ui.button("Don't suggest again", function () { dismissSuggestion(); }, busy);
      quiet.className = "phc-excluded-tags-quiet";
      actions.appendChild(quiet);
      box.appendChild(actions);
      root.replaceChildren(box);
    }

    function shouldQuerySuggestion(state, info, context) {
      if (!context.visible || context.active || context.preflightPending) return false;
      if (!state.session || !info.outcome || !info.value || info.value.suggestion_dismissed) return false;
      if (!suggestChannel || suggestChannel.busy()) return false;
      var visit = state.ui.tabVisit || 0;
      if (suggestFailedVisit !== null) return visit !== suggestFailedVisit;
      if (!suggested) return true;
      var sig = entriesSignature(info.value);
      if (suggested.entriesSig !== sig) return true;
      // Re-entering Export after the Model changed checks once; staying on Export skips unrelated record edits.
      return suggested.revision !== state.revision && suggested.tabVisit !== visit;
    }

    function renderExportSuggestion(root, state, send, context) {
      settleAll(state, send);
      var info = currentSummary(state);
      var available = Boolean(info.outcome && info.value);
      var dismissed = Boolean(info.value && info.value.suggestion_dismissed);
      var sig = available ? entriesSignature(info.value) : null;
      if (!available || dismissed || !state.session) {
        invalidateSuggestion();
      } else if (shouldQuerySuggestion(state, info, context)) {
        // Hide stale offer while a replacement scan is in flight.
        suggested = null;
        suggestFailedVisit = null;
        pendingSuggestKey = { revision: state.revision, entriesSig: sig, tabVisit: state.ui.tabVisit || 0 };
        suggestChannel.run(SUGGEST, {});
      }

      // Never paint the Export suggestion slot while the Export pane is hidden.
      if (!context.visible) return;
      var visit = state.ui.tabVisit || 0;
      if (!context.preflightPending && suggested && suggested.entriesSig === sig &&
          suggested.revision === state.revision) {
        suggested.tabVisit = visit;
      }

      var refreshing = Boolean(suggestChannel && suggestChannel.busy());
      var staleOnReentry = Boolean(suggested && suggested.revision !== state.revision && suggested.tabVisit !== visit);
      var tags = !context.active && !dismissed && !refreshing && !staleOnReentry && suggested &&
        suggested.entriesSig === sig && suggested.value && !suggested.value.dismissed &&
        Array.isArray(suggested.value.tags) ? suggested.value.tags : [];
      var busy = Boolean((acceptChannel && acceptChannel.busy()) || (dismissChannel && dismissChannel.busy()) ||
        picker.busy());
      if (!tags.length) {
        root.hidden = true;
        if (root.children.length) root.replaceChildren();
        ui.memoPaint(root, "excluded-tags-suggest", [false]);
        return;
      }
      root.hidden = false;
      ui.memoPaint(root, "excluded-tags-suggest", [state.session, sig, tags, busy], function () {
        paintSuggestion(root, tags, busy);
      });
    }

    function hasSetupPendingWork() {
      return Boolean(picker.isOpen() || picker.busy() ||
        (removeChannel && removeChannel.busy()) ||
        (locateChannel && locateChannel.busy()));
    }

    function hasExportPendingWork() {
      return Boolean((suggestChannel && suggestChannel.busy()) ||
        (acceptChannel && acceptChannel.busy()) ||
        (dismissChannel && dismissChannel.busy()) ||
        picker.isOpen() || picker.busy());
    }

    panel.workedOn(FEATURE, "setup");
    panel.setupModelSection("excluded_tags", renderSetup, { order: 10, renderWhenHidden: hasSetupPendingWork });
    panel.exportSuggestion("excluded_tags", renderExportSuggestion, {
      order: 10, renderWhenHidden: hasExportPendingWork
    });
  });
