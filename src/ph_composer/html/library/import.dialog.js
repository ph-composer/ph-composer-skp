/* Import from library (context/CONTRACTS.md, "Library import"): one form dialog, opened from the Library page header.
 * The user picks a library or adds a file; the dialog reads it, compares it with the Model and lists the records by
 * group, each with the choice Ruby offers for it. Import writes every chosen record in one Undo step, or nothing: a
 * refusal marks the row it was refused for and the review stays open. Cancel, the close control and Escape change
 * nothing.
 *
 * The dialog names no kind. A kind's group, words, value tables, extra option and caution come from the feature that
 * owns it (`registerImportKind`, library/adapters.js).
 */
PhComposerUI.define("library/import.dialog", ["library/adapters", "library/import.pure",
  "library/import_rows.view", "library/import_session", "snapshot", "workspace"],
  function (adapters, rules, rows, ImportSession, snapshot, ui) {
  "use strict";
  var el = ui.element;
  var plural = rows.plural;
  var PROGRESS = { loading: "Reading the library…", comparing: "Comparing with this Model…" };

  /* `notices` shows and takes down a page notice (`notify(message, tone)`, `withdraw(message)`); `changed()`
     repaints the page. */
  function ImportDialog(session, send, notices, changed) {
    var self = this;
    this.notices = notices;
    this.changed = changed;
    this.source = new ImportSession(session, send, changed);
    this.root = ui.formDialog("library-import", function () { self.close(); });
    this.entries = [];
    this.imports = [];
    this.groups = [];
    this.byKey = Object.create(null);
    this.options = {};
    this.message = "";
    this.showLinks = false;
    this.build();
  }

  ImportDialog.prototype.build = function () {
    var self = this;
    this.root.appendChild(el("h2", "", "Import from library"));
    this.heading = el("div", "library-import-source");
    this.libraryName = el("span", "library-import-library");
    this.heading.appendChild(this.libraryName);
    this.newer = ui.button("Use a newer file", function () { self.replaceFile(); });
    this.heading.appendChild(this.newer);
    this.root.appendChild(this.heading);
    this.pick = el("div", "library-import-pick");
    this.root.appendChild(this.pick);
    this.progress = el("p", "library-import-progress");
    this.progress.setAttribute("role", "status");
    this.root.appendChild(this.progress);
    this.retry = ui.button("Try again", function () { self.source.choose(self.source.providerId); });
    this.root.appendChild(this.retry);
    this.matched = el("p", "library-import-matched");
    this.root.appendChild(this.matched);
    this.list = el("div", "library-import-groups");
    this.root.appendChild(this.list);
    this.extras = el("div", "library-import-extras");
    this.root.appendChild(this.extras);
    this.buildFooter();
  };

  ImportDialog.prototype.buildFooter = function () {
    var self = this;
    this.cancel = ui.button("Cancel", function () { self.close(); });
    this.submit = ui.button("Import", function () { self.importRows(); });
    this.footer = ui.actionRow(this.cancel, this.submit);
    this.status = el("div", "cell-error");
    this.status.setAttribute("role", "status");
    this.footer.insertBefore(this.status, this.footer.firstChild);
    this.root.appendChild(this.footer);
  };

  ImportDialog.prototype.active = function () { return !this.root.hidden; };

  ImportDialog.prototype.available = function () { return this.source.available; };

  ImportDialog.prototype.open = function () {
    if (this.disposed || this.active() || !this.source.available) return;
    this.source.clear();
    this.forget();
    this.paint();
    this.root.openModal();
    var first = this.pick.querySelector("button");
    if (first) first.focus();
    this.changed();
  };

  /* Drops the review on screen and every answer in it. */
  ImportDialog.prototype.forget = function () {
    this.entries = [];
    this.imports = [];
    this.groups = [];
    this.options = {};
    this.message = "";
    this.pointed = false;
    this.showLinks = false;
    this.version = null;
    this.list.replaceChildren();
  };

  /* Refused while a write or a native file dialog is under way. */
  ImportDialog.prototype.close = function () {
    if (this.source.held()) return;
    this.source.clear();
    this.forget();
    this.root.closeModal();
    this.changed();
  };

  /* Each snapshot. A closed dialog only learns which libraries there are. */
  ImportDialog.prototype.refresh = function (state) {
    if (this.disposed) return;
    this.state = state;
    this.source.update(state);
    if (!this.active()) return;
    if (!this.source.available) {
      this.source.clear();
      this.close();
      return;
    }
    this.paint();
  };

  ImportDialog.prototype.choose = function (id) {
    this.forget();
    this.source.choose(id);
  };

  ImportDialog.prototype.say = function (message) {
    this.message = message || "";
    this.changed();
  };

  ImportDialog.prototype.replaceFile = function () {
    var self = this;
    this.message = "";
    this.source.replaceFile(function (message) { self.say(message); });
  };

  /* ---- the comparison on screen ---- */

  /* A new comparison: its rows, with every earlier answer that still fits. */
  ImportDialog.prototype.adopt = function () {
    var byKey = Object.create(null);
    this.version = this.source.version;
    this.entries = rules.entries(this.source.rows, adapters.importKindFor, this.entries);
    this.needed = rules.needed(this.entries);
    this.entries.forEach(function (entry) { byKey[entry.key] = entry; });
    this.byKey = byKey;
    this.names = namesOf(this.source.rows);
    // The rows are drawn anew, so a refusal marked on one of them is gone with its pointer.
    if (this.pointed) this.message = "";
    this.pointed = false;
    this.draw();
  };

  /* The rows and groups of the comparison, keeping what the user had open. Records that match are only counted; the
     ones an import would link are listed once the user needs to answer them one by one (`listLinks`). */
  ImportDialog.prototype.draw = function () {
    var self = this;
    var opened = Object.create(null);
    var unfolded = this.groups.filter(function (group) { return group.unused && group.unused.root.open; })
      .map(function (group) { return group.kind; });
    this.imports.forEach(function (row) { if (row.open) opened[row.entry.key] = true; });
    var owner = this.owner();
    this.imports = this.entries.filter(function (entry) {
      return entry.row.state !== "same" && (entry.row.state !== "link" || self.showLinks);
    }).map(function (entry) {
      var row = new rows.ImportRow(entry, owner);
      if (opened[entry.key]) row.show(true);
      return row;
    });
    this.list.replaceChildren();
    this.groups = this.groupKinds().map(function (kind) { return self.group(kind, unfolded.indexOf(kind) >= 0); });
    this.groups.forEach(function (group) { self.list.appendChild(group.root); });
  };

  /* Each record's name by the id a comparison gives for it: its library record's, within that library, or its own
     here. */
  function namesOf(compared) {
    var names = { library: Object.create(null), here: Object.create(null) };
    compared.forEach(function (row) {
      row.candidates.forEach(function (candidate) {
        names.here[row.kind + " " + candidate.id] = candidate.display_label;
      });
      if (row.display_label) names.library[rules.key(row)] = row.display_label;
    });
    return names;
  }

  /* Lists the records to be linked: more than one import takes, or one of them refused. */
  ImportDialog.prototype.listLinks = function () {
    if (this.showLinks) return;
    this.showLinks = true;
    this.draw();
  };

  /* What a row asks of the dialog. */
  ImportDialog.prototype.owner = function () {
    var self = this;
    return {
      needed: function () { return self.needed; },
      name: function (libraryId, kind, id) { return self.nameFor(libraryId, kind, id); },
      hereName: function (libraryId, kind, id, record, after) {
        return self.hereName(libraryId, kind, id, record, after);
      },
      importedName: function (libraryId, kind, id) { return self.importedName(libraryId, kind, id); },
      localRecord: function (kind, id) { return self.localRecord(kind, id); },
      referrers: function (entry) { return self.referrers(entry); },
      busy: function () { return self.waiting(); },
      changed: function () { self.message = ""; self.paint(); },
      locate: function (row) { self.source.locate(row.refusal.command); }
    };
  };

  ImportDialog.prototype.localRecord = function (kind, id) {
    var section = adapters.importKindFor(kind).section;
    var records = section ? (snapshot.value(this.state, section) || {}).records || [] : [];
    var found = records.filter(function (record) { return record.id === id; })[0];
    return found ? found.values : null;
  };

  /* A record's name, for a value that holds its id. A record here that no library row matches is in the panel's own
     inventory. */
  ImportDialog.prototype.nameFor = function (libraryId, kind, id) {
    if (ui.blank(id)) return "None";
    var known = this.names.library[rules.key({ kind: kind, library_id: libraryId, record_id: id })] ||
      this.names.here[kind + " " + id];
    if (known) return known;
    var record = this.localRecord(kind, id);
    return record && record.name || "Not in this file";
  };

  ImportDialog.prototype.entryFor = function (libraryId, kind, id) {
    return this.byKey[rules.key({ kind: kind, library_id: libraryId, record_id: id })] || null;
  };

  /* A product as a record here holds it. The comparison names it by its library record, or by its id here when it
     came from another library; of several copies of a library record, `record` says which it holds. `after` the
     import, a product replaced from any library has its name there. */
  ImportDialog.prototype.hereName = function (libraryId, kind, id, record, after) {
    if (ui.blank(id)) return this.nameFor(libraryId, kind, id);
    var entry = this.entryFor(libraryId, kind, id);
    var candidates = entry ? entry.row.candidates : [];
    var held = JSON.stringify(record);
    var used = candidates.length > 1 ? candidates.filter(function (candidate) {
      return held.indexOf(JSON.stringify(candidate.id)) >= 0;
    }) : candidates;
    if (entry && used.length !== 1) return this.nameFor(libraryId, kind, id);
    var replacement = after && this.replacementOf(kind, entry ? used[0].id : id);
    if (replacement) return this.nameFor(replacement.library_id, kind, replacement.record_id);
    return entry && used[0].display_label || this.nameFor(libraryId, kind, id);
  };

  /* The library row this import replaces a record here with, or undefined. */
  ImportDialog.prototype.replacementOf = function (kind, localId) {
    var found = this.entries.filter(function (entry) {
      return entry.row.kind === kind && entry.localId === localId && rules.writes(entry, this.needed) &&
        rules.effective(entry, this.needed) === "use_library";
    }, this)[0];
    return found && found.row;
  };

  /* A product as this import leaves it: the record kept here, or the library's. */
  ImportDialog.prototype.importedName = function (libraryId, kind, id) {
    var entry = this.entryFor(libraryId, kind, id);
    var kept = entry && rules.effective(entry, this.needed) === "keep_local" && entry.localId;
    var name = kept && this.names.here[kind + " " + kept];
    return name || this.nameFor(libraryId, kind, id);
  };

  /* The rows being written that name this one. */
  ImportDialog.prototype.referrers = function (entry) {
    var self = this;
    return entry.row.needed_by.map(function (identity) { return self.byKey[rules.key(identity)]; })
      .filter(function (other) { return other && rules.writes(other, self.needed); })
      .map(function (other) { return other.row; });
  };

  /* The kinds that head a group, in their features' order. */
  ImportDialog.prototype.groupKinds = function () {
    var kinds = [];
    this.imports.forEach(function (row) {
      if (kinds.indexOf(row.entry.group) < 0) kinds.push(row.entry.group);
    });
    return kinds.sort(byOrder);
  };

  function byOrder(left, right) {
    var a = adapters.importKindFor(left);
    var b = adapters.importKindFor(right);
    return a.order - b.order || ui.compareText(a.label, b.label);
  }

  /* ---- groups ---- */

  /* One group: its tick box, the count that needs a choice with the two answers for all of them, its rows by kind,
     and the products nothing in the library uses, folded. */
  ImportDialog.prototype.group = function (kind, unfolded) {
    var self = this;
    var label = adapters.importKindFor(kind).label;
    var members = this.imports.filter(function (row) { return row.entry.group === kind; });
    var group = { kind: kind, root: el("section", "library-import-group"),
      entries: this.entries.filter(function (entry) { return entry.group === kind && !entry.unused; }) };
    var head = el("div", "library-import-group-head");
    group.box = this.tickBox(label, "library-import-group-name", function (on) {
      rules.tick(group.entries, on);
      // Clearing the group leaves all of it out; ticking it leaves the unused products to their own box.
      if (!on && group.unused) rules.tick(group.unused.entries, false);
    });
    head.appendChild(group.box.root);
    group.waiting = el("span", "library-import-waiting");
    head.appendChild(group.waiting);
    group.keep = ui.button("Keep all mine", function () { self.answerAll(group, "keep_local"); });
    group.use = ui.button("Use all from library", function () { self.answerAll(group, "use_library"); });
    [group.keep, group.use].forEach(function (button) {
      button.setAttribute("aria-label", button.textContent + " in " + label);
      head.appendChild(button);
    });
    group.root.appendChild(head);
    this.appendKinds(group.root, kind, members.filter(function (row) { return !row.entry.unused; }));
    var unused = members.filter(function (row) { return row.entry.unused; });
    if (unused.length) {
      group.unused = this.unusedFold(label, unused, unfolded);
      group.root.appendChild(group.unused.root);
    }
    return group;
  };

  ImportDialog.prototype.tickBox = function (label, className, ticked) {
    var self = this;
    var root = el("label", className);
    var box = el("input");
    box.type = "checkbox";
    box.setAttribute("aria-label", label);
    box.addEventListener("change", function () {
      ticked(box.checked);
      self.message = "";
      self.paint();
    });
    root.appendChild(box);
    root.appendChild(el("span", "", label));
    return { root: root, box: box };
  };

  /* The rows of each kind, the leading kind's first and without a heading of its own. */
  ImportDialog.prototype.appendKinds = function (root, lead, members) {
    var kinds = [];
    members.forEach(function (row) { if (kinds.indexOf(row.entry.row.kind) < 0) kinds.push(row.entry.row.kind); });
    kinds.sort(function (a, b) { return (b === lead) - (a === lead) || byOrder(a, b); });
    kinds.forEach(function (kind) {
      if (kind !== lead) root.appendChild(el("h3", "library-import-kind", adapters.importKindFor(kind).label));
      members.forEach(function (row) { if (row.entry.row.kind === kind) root.appendChild(row.root); });
    });
  };

  ImportDialog.prototype.unusedFold = function (label, members, unfolded) {
    var fold = { root: el("details", "library-import-unused"),
      entries: members.map(function (row) { return row.entry; }) };
    fold.root.open = unfolded;
    fold.root.appendChild(el("summary", "", "Not used in the project (" + members.length + ")"));
    fold.box = this.tickBox("Import these too", "library-import-unused-tick", function (on) {
      rules.tick(fold.entries, on);
    });
    fold.root.appendChild(fold.box.root);
    this.appendKinds(fold.root, null, members);
    return fold;
  };

  ImportDialog.prototype.answerAll = function (group, choice) {
    rules.answerAll(group.entries, choice);
    this.message = "";
    this.paint();
  };

  /* ---- options and cautions beneath the groups ---- */

  /* The options features offer on the rows that are here or coming in. Rows of several libraries can offer the same
     option; only one of them can be ticked. The user's answer to any of them settles it for all; with none, the first
     takes the feature's own default. */
  ImportDialog.prototype.offered = function () {
    var self = this;
    var settled = Object.create(null);
    var offered = this.entries.reduce(function (found, entry) {
      var spec = adapters.importKindFor(entry.row.kind);
      var library = self.source.snapshots[entry.key];
      if (!spec.importOption || !library || !rules.here(entry, self.needed)) return found;
      var row = Object.assign({}, entry.row, { snapshot: library, local_id: entry.localId });
      var option = spec.importOption(row, self.state);
      if (!option) return found;
      // An answer stands while its row reads the same as when it was given, as a row's own answer does.
      var answer = self.options[entry.key];
      var stands = answer && answer.digest === entry.row.expected_digest;
      if (stands) settled[option.id] = true;
      found.push({ key: entry.key, digest: entry.row.expected_digest, option: option,
        ticked: Boolean(stands && answer.on) });
      return found;
    }, []);
    offered.forEach(function (item) {
      if (settled[item.option.id]) return;
      settled[item.option.id] = true;
      item.ticked = item.option.ticked;
    });
    return offered;
  };

  ImportDialog.prototype.notes = function () {
    var state = this.state;
    var kinds = [];
    this.entries.forEach(function (entry) { if (kinds.indexOf(entry.row.kind) < 0) kinds.push(entry.row.kind); });
    return kinds.map(function (kind) {
      var spec = adapters.importKindFor(kind);
      return spec.importNote ? spec.importNote(state) : null;
    }).filter(Boolean);
  };

  ImportDialog.prototype.paintExtras = function (offered) {
    var self = this;
    var notes = this.notes();
    var signature = [offered.map(function (item) {
      return [item.key, item.option.id, item.option.label, item.option.note];
    }), notes];
    ui.memoPaint(this.extras, "extras", signature, function () {
      self.optionBoxes = {};
      self.extras.replaceChildren();
      offered.forEach(function (item) {
        var line = self.tickBox(item.option.label, "library-import-option", function (on) {
          self.tickOption(item, on);
        });
        if (item.option.note) line.root.appendChild(el("span", "library-import-option-note", item.option.note));
        self.optionBoxes[item.key] = line.box;
        self.extras.appendChild(line.root);
      });
      notes.forEach(function (text) {
        var note = el("p", "library-import-caution");
        note.appendChild(ui.glyph("alert"));
        note.appendChild(el("span", "", text));
        self.extras.appendChild(note);
      });
    });
    offered.forEach(function (item) {
      self.optionBoxes[item.key].checked = item.ticked;
      self.optionBoxes[item.key].disabled = self.waiting();
    });
    this.extras.hidden = !offered.length && !notes.length;
  };

  /* Ticking one clears the others, and an earlier answer on a row that is left out for now and so not offered. */
  ImportDialog.prototype.tickOption = function (item, on) {
    var self = this;
    var id = item.option.id;
    if (on) {
      Object.keys(this.options).forEach(function (key) {
        if (self.options[key].id === id) self.options[key].on = false;
      });
    }
    this.offered().forEach(function (other) {
      if (other.option.id !== id) return;
      if (other.key === item.key) self.options[other.key] = { id: id, on: on, digest: other.digest };
      else if (on) self.options[other.key] = { id: id, on: false, digest: other.digest };
    });
  };

  /* ---- painting ---- */

  /* The review cannot be answered while a request that decides it is out. */
  ImportDialog.prototype.waiting = function () { return this.source.held() || !this.source.current(); };

  ImportDialog.prototype.paint = function () {
    var source = this.source;
    if (source.rows && source.version !== this.version && source.phase === "ready") this.adopt();
    var reviewing = Boolean(source.providerId && this.version !== null && source.phase !== "failed");
    var provider = source.providerId && source.provider();
    this.needed = rules.needed(this.entries);
    if (reviewing && this.items().length > rules.MAX_ITEMS) this.listLinks();
    this.heading.hidden = !provider;
    this.libraryName.textContent = provider ? provider.label : "";
    this.newer.hidden = !provider || !provider.replaceable;
    this.newer.disabled = source.held();
    this.paintPick();
    this.progress.textContent = source.error || PROGRESS[source.phase] || "";
    this.progress.classList.toggle("is-failed", Boolean(source.error));
    this.progress.hidden = !this.progress.textContent;
    this.retry.hidden = source.phase !== "failed";
    this.list.hidden = !reviewing;
    this.paintMatched(reviewing);
    if (reviewing) this.paintReview();
    this.extras.hidden = this.extras.hidden || !reviewing;
    this.paintFooter(reviewing);
  };

  ImportDialog.prototype.paintPick = function () {
    var self = this;
    var source = this.source;
    var picking = !source.providerId;
    // The library just picked leaves with its button, so the focus moves to a control that stays.
    if (!picking && this.pick.contains(document.activeElement)) this.cancel.focus();
    this.pick.hidden = !picking;
    if (!picking) return;
    var held = source.held();
    var signature = [source.providers.map(function (row) { return [row.id, row.label]; }), held];
    ui.memoPaint(this, "pick", signature, function () {
      var add = ui.button("Add a file…", function () {
        self.message = "";
        source.addFile(function (message) { self.say(message); });
      }, held);
      var words = source.providers.length ? "Choose the library to import from, or add a file." :
        "Add the library file to import from.";
      self.pick.replaceChildren(el("p", "", words));
      source.providers.forEach(function (row) {
        var choice = ui.button(row.label, function () { self.choose(row.id); }, held);
        choice.className = "library-import-provider";
        self.pick.appendChild(choice);
      });
      self.pick.appendChild(add);
    });
  };

  ImportDialog.prototype.paintMatched = function (reviewing) {
    var matched = rules.matching(this.entries, this.needed);
    this.matched.hidden = !reviewing || !matched.count;
    this.matched.textContent = plural(matched.count, "record already matches.", "records already match.") +
      (matched.linking ? " " + matched.linking + " will be linked." : "");
  };

  ImportDialog.prototype.paintReview = function () {
    var self = this;
    var waiting = this.waiting();
    // Neighbouring rows that need a choice take turns with the two ambers, so each still reads as one row.
    var alternate = false;
    this.imports.forEach(function (row) {
      row.paint(self.needed);
      alternate = Boolean(rules.missing(row.entry, self.needed)) && !alternate;
      row.root.classList.toggle("is-alternate", alternate);
    });
    this.groups.forEach(function (group) {
      paintBox(group.box, group.entries, waiting, group.unused && group.unused.entries);
      if (group.unused) paintBox(group.unused.box, group.unused.entries, waiting);
      var count = group.entries.filter(function (entry) { return rules.missing(entry, self.needed); }).length;
      var asks = group.entries.some(function (entry) { return rules.undecidable(entry) && !entry.out; });
      group.waiting.textContent = count ? plural(count, "record needs a choice", "records need a choice") : "";
      [group.keep, group.use].forEach(function (button) {
        button.hidden = !asks;
        button.disabled = waiting;
      });
    });
    this.paintExtras(this.offered());
  };

  function paintBox(line, entries, waiting, unused) {
    var ticked = rules.ticked(entries, unused);
    line.box.hidden = ticked === undefined;
    line.box.checked = ticked === true;
    line.box.indeterminate = ticked === null;
    line.box.disabled = waiting;
  }

  ImportDialog.prototype.items = function () {
    var assignments = {};
    this.offered().forEach(function (item) { if (item.ticked) assignments[item.key] = item.option.assignment; });
    return rules.items(this.entries, this.needed, assignments);
  };

  ImportDialog.prototype.paintFooter = function (reviewing) {
    var source = this.source;
    var importing = source.actions.busy();
    var reason = reviewing ? rules.blocked(this.entries, this.needed, this.items().length) : null;
    this.cancel.disabled = source.held();
    this.root.closeButton.disabled = source.held();
    this.submit.hidden = !reviewing;
    this.submit.disabled = !reviewing || this.waiting() || Boolean(reason);
    var hint = !this.message && !importing && Boolean(reason) && !this.waiting();
    this.status.classList.toggle("phc-form-hint", hint || importing);
    this.status.textContent = importing ? "Importing…" : this.message || (hint ? reason : "");
  };

  /* ---- importing ---- */

  ImportDialog.prototype.importRows = function () {
    var self = this;
    if (this.submit.disabled || this.waiting()) return;
    this.message = "";
    this.imports.forEach(function (row) { row.refuse(null); });
    this.source.importRows(this.items(), {
      onDone: function (outcome) {
        self.close();
        self.notices.notify(rules.summary(outcome.value), "success");
      },
      onFail: function (outcome) { self.refused(outcome); }
    });
  };

  /* Nothing was written. The refusal shows on the row it names, brought into view. One that names no row on screen
     shows beside Import, and so does one for a comparison that no longer holds: the rows are about to be read again. */
  ImportDialog.prototype.refused = function (outcome) {
    // The panel raises every refusal as a notice too; the dialog says it once, where it belongs.
    if (outcome.status === "refused") this.notices.withdraw(outcome.message);
    var item = outcome.detail && outcome.detail.item;
    var key = item && rules.key(item);
    var outdated = this.source.outdatedBy(outcome);
    var entry = key && this.byKey[key];
    if (!outdated && entry && entry.row.state === "link") this.listLinks();
    var row = !outdated && this.imports.filter(function (candidate) { return candidate.entry.key === key; })[0];
    if (!row) {
      // A record that only matches has no row, so the message names it.
      this.message = (entry && !outdated ? rows.nameOf(entry.row) + ": " : "") +
        (outcome.message || "Nothing was imported.");
      return;
    }
    row.refuse({ message: outcome.message, command: row.spec.locate(outcome.detail) });
    this.message = "Nothing was imported. See " + rows.nameOf(row.entry.row) + ".";
    this.pointed = true;
    this.groups.forEach(function (group) {
      if (group.unused && group.unused.entries.indexOf(row.entry) >= 0) group.unused.root.open = true;
    });
    if (row.root.scrollIntoView) row.root.scrollIntoView({ block: "center" });
  };

  ImportDialog.prototype.dispose = function () {
    this.disposed = true;
    this.source.dispose();
    this.forget();
    this.root.closeModal();
  };

  return ImportDialog;
});
