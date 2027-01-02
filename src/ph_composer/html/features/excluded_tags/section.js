/* Excluded SketchUp tags UI contributions:
   - Setup -> This Model: live summary, chosen tags/folders with Remove, kept PH-Composer holders with Locate,
     and Choose tags… opening the picker dialog.
   - Export tab: neutral suggestion card above the export buttons (queried lazily on Export when not dismissed),
     with Exclude N tags, Choose tags… (pre-ticked), and Don't suggest again.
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

    // Shared per-Model channels and Export suggestion state.
    var session = null;
    var removeChannel = null;
    var locateChannel = null;
    var suggestChannel = null;
    var acceptChannel = null;
    var dismissChannel = null;
    var pendingRemoved = null;
    var pendingAcceptedNames = null;
    var suggested = null;
    var queriedRevision = null;

    function syncSession(state, send) {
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
      suggested = null;
      queriedRevision = null;
    }

    function iconSpan(name, size, className) {
      var span = element("span", className || "phc-excluded-tags-icon");
      ui.setSvgIcon(span, name, size);
      return span;
    }

    function currentSummary(state) {
      var outcome = snapshot.section(state, SUMMARY_SECTION);
      if (!outcome) return { outcome: null, value: { entries: [], totals: { excluded_groups: 0, kept_groups: 0 },
        kept: [], suggestion_dismissed: false } };
      if (outcome.status !== "completed" || !outcome.value) return { outcome: outcome, value: null };
      return { outcome: outcome, value: outcome.value };
    }

    function settleAll(state, send) {
      syncSession(state, send);
      picker.settle(state, send);

      var removed = removeChannel && removeChannel.consume(state);
      if (removed) {
        var entry = pendingRemoved;
        pendingRemoved = null;
        if (removed.status === "completed" && entry) {
          panel.notify(words.removedNotice(entry), "success");
        }
      }

      if (locateChannel) locateChannel.consume(state);

      var suggestionOutcome = suggestChannel && suggestChannel.consume(state);
      if (suggestionOutcome) {
        if (suggestionOutcome.status === "completed" && suggestionOutcome.value) {
          suggested = suggestionOutcome.value;
        } else {
          suggested = null;
        }
      }

      var accepted = acceptChannel && acceptChannel.consume(state);
      if (accepted) {
        var tagNames = pendingAcceptedNames;
        pendingAcceptedNames = null;
        if (accepted.status === "completed" && tagNames) {
          suggested = null;
          panel.notify(words.excludedNotice(tagNames, true), "success");
        }
      }

      var dismissed = dismissChannel && dismissChannel.consume(state);
      if (dismissed && dismissed.status === "completed") {
        suggested = null;
        panel.notify(words.dismissedNotice(), "success");
      }
    }

    function openPickerFrom(state, preselectTagIds, fromExport) {
      var info = currentSummary(state);
      var entries = (info.value && info.value.entries) || [];
      picker.open({
        currentEntries: entries,
        preselectTagIds: preselectTagIds || [],
        fromExport: Boolean(fromExport),
        onApplied: function (appliedNames, cameFromExport) {
          suggested = null;
          queriedRevision = null;
          panel.notify(words.excludedNotice(appliedNames, cameFromExport), "success");
        }
      });
    }

    function removeEntry(summary, target) {
      if (!removeChannel || removeChannel.busy()) return;
      var entries = summary.entries || [];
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

    function paintSetup(root, state) {
      var info = currentSummary(state);
      var summary = info.value;
      var busy = Boolean((removeChannel && removeChannel.busy()) || picker.busy());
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
      if (!summary) {
        var problem = (info.outcome && (snapshot.complaint(info.outcome,
          "Excluded SketchUp tags could not be read.") || info.outcome.message)) ||
          "Excluded SketchUp tags could not be read.";
        entry.appendChild(element("p", "", problem));
        entry.appendChild(ui.button("Choose tags…", null, true));
        group.appendChild(entry);
        root.replaceChildren(group);
        return;
      }

      entry.appendChild(element("p", "", words.setupSummary(summary)));
      entry.appendChild(ui.button("Choose tags…", function () {
        openPickerFrom(state, [], false);
      }, busy));
      group.appendChild(entry);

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
          var removeBtn = ui.button("Remove", function () { removeEntry(summary, row); }, busy);
          removeBtn.setAttribute("aria-label", "Remove " + row.name + " from the excluded tags");
          ui.tooltip(removeBtn, sub.removeTip);
          li.appendChild(removeBtn);
          list.appendChild(li);
        });
        group.appendChild(list);
      }

      var kept = summary.kept || [];
      if (kept.length) {
        var lead = words.keptLead(kept.length);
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
        group.appendChild(box);
      }

      root.replaceChildren(group);
    }

    function renderSetup(root, state, send) {
      settleAll(state, send);
      if (state.ui.activeTab !== "setup") return;
      var info = currentSummary(state);
      var busy = Boolean((removeChannel && removeChannel.busy()) || picker.busy());
      ui.memoPaint(root, "excluded-tags-setup", [state.session, info.outcome, busy], function () {
        paintSetup(root, state);
      });
    }

    function acceptSuggestion(state, tags) {
      if (!acceptChannel || acceptChannel.busy()) return;
      var info = currentSummary(state);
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

    function paintSuggestion(root, state, tags) {
      var busy = Boolean((acceptChannel && acceptChannel.busy()) || (dismissChannel && dismissChannel.busy()) ||
        picker.busy());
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
        acceptSuggestion(state, tags);
      }, busy));
      actions.appendChild(ui.button("Choose tags…", function () {
        openPickerFrom(state, tags.map(function (tag) { return tag.persistent_id; }), true);
      }, busy));
      var quiet = ui.button("Don't suggest again", function () { dismissSuggestion(); }, busy);
      quiet.className = "phc-excluded-tags-quiet";
      actions.appendChild(quiet);
      box.appendChild(actions);
      root.replaceChildren(box);
    }

    function renderExportSuggestion(root, state, send, context) {
      settleAll(state, send);
      var info = currentSummary(state);
      var available = Boolean(info.outcome && info.value);
      var dismissed = Boolean(info.value && info.value.suggestion_dismissed);
      if (!available || dismissed || !state.session) {
        suggested = null;
        queriedRevision = null;
      } else if (context.visible && !context.active && queriedRevision !== state.revision &&
          suggestChannel && !suggestChannel.busy()) {
        queriedRevision = state.revision;
        suggestChannel.run(SUGGEST, {});
      }

      var tags = !context.active && !dismissed && suggested && !suggested.dismissed &&
        Array.isArray(suggested.tags) ? suggested.tags : [];
      var busy = Boolean((acceptChannel && acceptChannel.busy()) || (dismissChannel && dismissChannel.busy()) ||
        picker.busy());
      if (!tags.length) {
        root.hidden = true;
        if (root.children.length) root.replaceChildren();
        ui.memoPaint(root, "excluded-tags-suggest", [false]);
        return;
      }
      root.hidden = false;
      ui.memoPaint(root, "excluded-tags-suggest", [state.session, tags, busy], function () {
        paintSuggestion(root, state, tags);
      });
    }

    function hasPendingWork() {
      return Boolean(picker.isOpen() || picker.busy() ||
        (removeChannel && removeChannel.busy()) ||
        (locateChannel && locateChannel.busy()) ||
        (suggestChannel && suggestChannel.busy()) ||
        (acceptChannel && acceptChannel.busy()) ||
        (dismissChannel && dismissChannel.busy()));
    }

    panel.workedOn(FEATURE, "setup");
    panel.setupModelSection("excluded_tags", renderSetup, { order: 10, renderWhenHidden: hasPendingWork });
    panel.exportSuggestion("excluded_tags", renderExportSuggestion, { order: 10, renderWhenHidden: hasPendingWork });
  });
