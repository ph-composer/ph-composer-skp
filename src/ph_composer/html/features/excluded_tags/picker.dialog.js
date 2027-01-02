/* Modal dialog for choosing SketchUp tags and tag folders to exclude from PH-Composer scans.
   Reads the live tag tree via ph_composer.excluded_tags.tags (never reads Edges) and applies the
   chosen set in one Undo step via ph_composer.excluded_tags.set, preserving any missing entries. */
PhComposerUI.define("features/excluded_tags/picker.dialog",
  ["workspace", "request", "snapshot", "features/excluded_tags/words.pure"],
  function (ui, requests, snapshot, words) {
    "use strict";
    var element = ui.element;
    var TAGS = "ph_composer.excluded_tags.tags";
    var SET = "ph_composer.excluded_tags.set";

    function iconSpan(name, size) {
      var span = element("span", "phc-excluded-tags-icon");
      ui.setSvgIcon(span, name, size);
      return span;
    }

    function PickerDialog() {
      this.session = null;
      this.send = null;
      this.tagsChannel = null;
      this.setChannel = null;
      this.openState = false;
      this.loading = false;
      this.loadError = null;
      this.saveError = null;
      this.tree = [];
      this.treeIndex = words.indexTree([]);
      this.baselineEntries = [];
      this.baselineLiveKeys = [];
      this.preservedMissingEntries = [];
      this.preselectTagIds = [];
      this.ticks = [];
      this.closed = Object.create(null);
      this.filterClosed = Object.create(null);
      this.filterText = "";
      this.fromExport = false;
      this.onApplied = null;
      this.dialog = null;
      this.filterInput = null;
      this.treeHost = null;
      this.hintNode = null;
      this.cancelButton = null;
      this.commitButton = null;
    }

    PickerDialog.prototype.ensureDialog = function () {
      if (this.dialog) return;
      var self = this;
      var dialog = ui.formDialog("phc-excluded-tags-picker", function () { self.cancel(); });
      dialog.appendChild(element("h2", "", "Exclude SketchUp tags"));
      dialog.appendChild(element("p", "", words.PICKER_INTRO));
      var filter = element("input", "phc-excluded-tags-filter");
      filter.type = "search";
      filter.placeholder = "Filter tags";
      filter.setAttribute("aria-label", "Filter tags");
      filter.addEventListener("input", function () {
        self.filterText = filter.value;
        self.filterClosed = Object.create(null);
        self.paintTreeAndFooter();
      });
      dialog.appendChild(filter);
      var treeHost = element("div", "phc-excluded-tags-tree");
      dialog.appendChild(treeHost);
      var cancelBtn = ui.button("Cancel", function () { self.cancel(); });
      var commitBtn = ui.button("Exclude tags", function () { self.commit(); }, true);
      var actions = ui.actionRow(cancelBtn, commitBtn, false);
      var hint = element("span", "cell-error phc-form-hint");
      hint.setAttribute("role", "status");
      actions.insertBefore(hint, cancelBtn);
      dialog.appendChild(actions);
      document.body.appendChild(dialog);
      this.dialog = dialog;
      this.filterInput = filter;
      this.treeHost = treeHost;
      this.hintNode = hint;
      this.cancelButton = cancelBtn;
      this.commitButton = commitBtn;
    };

    PickerDialog.prototype.syncSession = function (state, send) {
      this.send = send;
      if (state.session === this.session) return;
      this.session = state.session;
      if (this.tagsChannel) this.tagsChannel.reset();
      if (this.setChannel) this.setChannel.reset();
      this.tagsChannel = state.session ? requests.channel(state.session, send, "excluded-tags-tree",
        "query.invoke") : null;
      this.setChannel = state.session ? requests.channel(state.session, send, "excluded-tags-picker-set",
        "action.invoke") : null;
      if (this.openState) this.close();
    };

    PickerDialog.prototype.isOpen = function () { return this.openState; };
    PickerDialog.prototype.busy = function () {
      return Boolean((this.tagsChannel && this.tagsChannel.busy()) || (this.setChannel && this.setChannel.busy()));
    };

    PickerDialog.prototype.open = function (options) {
      this.ensureDialog();
      if (!this.tagsChannel) return;
      this.baselineEntries = (options.currentEntries || []).slice();
      this.baselineLiveKeys = this.baselineEntries.filter(function (entry) { return !entry.missing; })
        .map(words.entryKey);
      this.preservedMissingEntries = this.baselineEntries.filter(function (entry) { return Boolean(entry.missing); })
        .map(function (entry) { return { kind: entry.kind, persistent_id: entry.persistent_id }; });
      this.preselectTagIds = (options.preselectTagIds || []).slice();
      this.fromExport = Boolean(options.fromExport);
      this.onApplied = options.onApplied || null;
      this.ticks = this.baselineLiveKeys.slice();
      this.closed = Object.create(null);
      this.filterClosed = Object.create(null);
      this.filterText = "";
      this.filterInput.value = "";
      this.tree = [];
      this.treeIndex = words.indexTree([]);
      this.loading = true;
      this.loadError = null;
      this.saveError = null;
      this.openState = true;
      this.dialog.openModal();
      this.paintTreeAndFooter();
      this.filterInput.focus();
      this.tagsChannel.reset();
      this.tagsChannel.run(TAGS, {});
    };

    PickerDialog.prototype.close = function () {
      if (this.tagsChannel) this.tagsChannel.reset();
      if (this.setChannel) this.setChannel.reset();
      this.openState = false;
      this.loading = false;
      this.loadError = null;
      this.saveError = null;
      if (this.dialog) this.dialog.closeModal();
    };

    PickerDialog.prototype.cancel = function () {
      if (this.setChannel && this.setChannel.busy()) return;
      this.close();
    };

    PickerDialog.prototype.settle = function (state, send) {
      this.syncSession(state, send);
      var tagOutcome = this.tagsChannel && this.tagsChannel.consume(state);
      if (tagOutcome) this.acceptTags(tagOutcome);
      var setOutcome = this.setChannel && this.setChannel.consume(state);
      if (setOutcome) this.acceptSet(setOutcome);
    };

    PickerDialog.prototype.acceptTags = function (outcome) {
      this.loading = false;
      if (!this.openState) return;
      if (outcome.status !== "completed" || !outcome.value) {
        this.loadError = snapshot.complaint(outcome, "SketchUp tags could not be read.") ||
          outcome.message || "SketchUp tags could not be read.";
        this.tree = [];
        this.treeIndex = words.indexTree([]);
        this.paintTreeAndFooter();
        return;
      }
      this.loadError = null;
      this.tree = outcome.value.tree || [];
      this.treeIndex = words.indexTree(this.tree);
      // Classify stored baseline entries against the freshly read live tree so a tag deleted between
      // the last summary and this read stays preserved as a Missing entry, and a tag restored in
      // SketchUp re-enters the live ticked set instead of being duplicated or dropped.
      var index = this.treeIndex;
      var liveKeys = [];
      var preservedMissing = [];
      this.baselineEntries.forEach(function (entry) {
        var key = words.entryKey(entry);
        if (index.byKey[key]) {
          if (liveKeys.indexOf(key) < 0) liveKeys.push(key);
        } else {
          preservedMissing.push({ kind: entry.kind, persistent_id: entry.persistent_id });
        }
      });
      this.baselineLiveKeys = liveKeys;
      this.preservedMissingEntries = preservedMissing;
      var nextTicks = liveKeys.slice();
      this.preselectTagIds.forEach(function (pid) {
        var key = "tag:" + String(pid);
        if (!index.byKey[key]) return;
        if (nextTicks.indexOf(key) >= 0) return;
        if (words.coveringFolder(index, key, nextTicks)) return;
        nextTicks = words.toggleTick(index, nextTicks, key, true);
      });
      this.ticks = nextTicks;
      this.paintTreeAndFooter();
    };

    PickerDialog.prototype.acceptSet = function (outcome) {
      if (!this.openState) return;
      if (outcome.status === "completed") {
        var applied = this.pendingAppliedNames || [];
        var fromExport = this.fromExport;
        var callback = this.onApplied;
        this.pendingAppliedNames = null;
        this.close();
        if (callback) callback(applied, fromExport);
        return;
      }
      this.pendingAppliedNames = null;
      this.saveError = snapshot.complaint(outcome, "Excluded SketchUp tags could not be updated.") ||
        outcome.message || "Excluded SketchUp tags could not be updated.";
      this.paintTreeAndFooter();
    };

    PickerDialog.prototype.commit = function () {
      if (!this.setChannel || this.setChannel.busy() || this.loading || this.loadError) return;
      var changed = !words.sameKeySet(this.baselineLiveKeys, this.ticks);
      if (!changed) return;
      var missing = this.preservedMissingEntries.slice();
      var index = this.treeIndex;
      var chosenNodes = this.ticks.map(function (key) { return index.byKey[key]; }).filter(Boolean);
      var liveEntries = chosenNodes.map(function (item) {
        return { kind: item.kind, persistent_id: item.persistent_id };
      });
      var expected = this.baselineEntries.map(function (entry) {
        return { kind: entry.kind, persistent_id: entry.persistent_id };
      });
      this.saveError = null;
      this.pendingAppliedNames = chosenNodes.map(function (item) { return item.name; });
      this.setChannel.run(SET, { entries: missing.concat(liveEntries), expected_entries: expected });
      this.paintTreeAndFooter();
    };

    PickerDialog.prototype.buildNode = function (item, depth, filterActive, saving) {
      var self = this;
      var key = words.entryKey(item);
      var cover = words.coveringFolder(this.treeIndex, key, this.ticks);
      var checked = Boolean(cover) || this.ticks.indexOf(key) >= 0;
      var isFolder = item.kind === "folder";
      var closedMap = filterActive ? this.filterClosed : this.closed;
      var open = isFolder && !closedMap[key];
      var li = element("li");
      var row = element("div", "phc-excluded-tags-node" + (cover ? " is-covered" : ""));
      if (depth > 0) row.style.paddingLeft = String(6 + depth * 22) + "px";
      if (cover) ui.tooltip(row, "Covered by " + cover.name);
      if (isFolder) {
        var fold = ui.button("", function () {
          closedMap[key] = !closedMap[key];
          self.paintTreeAndFooter();
        });
        fold.className = "phc-icon-button phc-excluded-tags-fold";
        fold.setAttribute("aria-expanded", String(open));
        fold.setAttribute("aria-label", (open ? "Collapse " : "Expand ") + item.name);
        fold.setAttribute("data-node-act", "fold");
        fold.setAttribute("data-node-key", key);
        ui.setSvgIcon(fold, "chevron", 14);
        row.appendChild(fold);
      } else {
        row.appendChild(element("span", "phc-excluded-tags-fold"));
      }
      var label = element("label");
      var input = element("input");
      input.type = "checkbox";
      input.checked = checked;
      input.disabled = Boolean(cover || saving);
      input.setAttribute("data-node-act", "tick");
      input.setAttribute("data-node-key", key);
      input.addEventListener("change", function () {
        self.saveError = null;
        self.ticks = words.toggleTick(self.treeIndex, self.ticks, key, input.checked);
        self.paintTreeAndFooter();
      });
      label.appendChild(input);
      label.appendChild(iconSpan(isFolder ? "folder" : "tag", 15));
      label.appendChild(element("span", "", item.name));
      row.appendChild(label);
      row.appendChild(element("span", "phc-excluded-tags-count", words.number(item.group_count)));
      li.appendChild(row);
      if (open) {
        var children = (item.folders || []).concat(item.tags || []);
        if (children.length) {
          var sub = element("ul");
          children.forEach(function (child) {
            sub.appendChild(self.buildNode(child, depth + 1, filterActive, saving));
          });
          li.appendChild(sub);
        }
      }
      return li;
    };

    PickerDialog.prototype.paintTreeAndFooter = function () {
      if (!this.dialog) return;
      var focused = document.activeElement;
      var focusAct = focused && this.treeHost.contains(focused) ? focused.getAttribute("data-node-act") : null;
      var focusKey = focused && this.treeHost.contains(focused) ? focused.getAttribute("data-node-key") : null;
      var saving = Boolean(this.setChannel && this.setChannel.busy());
      var self = this;

      if (this.loading) {
        this.treeHost.replaceChildren(element("p", "phc-excluded-tags-none", "Reading SketchUp tags…"));
      } else if (this.loadError) {
        this.treeHost.replaceChildren(element("p", "phc-excluded-tags-none", this.loadError));
      } else {
        var head = element("div", "phc-excluded-tags-tree-head");
        head.appendChild(element("span", "", "SketchUp tag"));
        var groupsHead = element("span", "", "Groups");
        ui.tooltip(groupsHead, words.GROUPS_HEADER_TIP);
        head.appendChild(groupsHead);
        var filterActive = Boolean(this.filterText.trim());
        var shown = words.filterTree(this.tree, this.filterText);
        if (!this.tree.length) {
          this.treeHost.replaceChildren(head, element("p", "phc-excluded-tags-none",
            "This Model has no SketchUp tags other than Untagged."));
        } else if (!shown.length) {
          this.treeHost.replaceChildren(head, element("p", "phc-excluded-tags-none", "No tag matches."));
        } else {
          var list = element("ul");
          shown.forEach(function (item) { list.appendChild(self.buildNode(item, 0, filterActive, saving)); });
          this.treeHost.replaceChildren(head, list);
        }
      }

      var index = this.treeIndex;
      var picked = this.ticks.map(function (key) { return index.byKey[key]; }).filter(Boolean);
      var changed = !this.loading && !this.loadError && !words.sameKeySet(this.baselineLiveKeys, this.ticks);
      var commit = words.pickerCommit(picked, changed);
      this.commitButton.textContent = saving ? "Saving…" : commit.label;
      this.commitButton.disabled = Boolean(saving || !commit.ready);
      this.cancelButton.disabled = saving;
      this.dialog.closeButton.disabled = saving;
      this.filterInput.disabled = Boolean(saving || this.loading);
      if (this.saveError) {
        this.hintNode.className = "cell-error";
        this.hintNode.textContent = this.saveError;
      } else {
        this.hintNode.className = "cell-error phc-form-hint";
        this.hintNode.textContent = this.loading || this.loadError ? "" : commit.hint;
      }

      if (focusAct && focusKey) {
        var again = this.treeHost.querySelector('[data-node-act="' + focusAct + '"][data-node-key="' + focusKey + '"]');
        if (again && !again.disabled && again.focus) again.focus({ preventScroll: true });
      }
    };

    return { PickerDialog: PickerDialog };
  });
