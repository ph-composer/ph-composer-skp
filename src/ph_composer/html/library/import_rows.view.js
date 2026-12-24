/* The rows of Import from library: one record of the library a row, with how it compares, where its record here is
 * used and the choice it offers. Opening a row shows the fields that differ in three columns: here, in the library
 * and as imported. A row is built once a comparison and painted in place after every answer, so a control keeps its
 * focus. The words for a kind and its fields come from its feature (library/adapters.js); how a row compares is
 * Ruby's.
 */
PhComposerUI.define("library/import_rows.view", ["library/adapters", "library/import.pure", "library/notes.pure",
  "units", "workspace"], function (adapters, rules, notes, units, ui) {
  "use strict";
  var el = ui.element;
  var STATES = { "new": "New", link: "Matches", library_changed: "Changed in library",
    local_changed: "Edited here", both_changed: "Changed in both", same_name: "Same name", ambiguous: "Two matches",
    gone: "No longer in library", blocked: "Cannot import" };
  var CHOICES = { create: "Add", keep_local: "Keep mine", use_library: "Use library's" };
  var SKIP = "skip";
  // A new record is skipped, and a matching one is left without its link; either way nothing is written.
  var DECLINE = { "new": "Skip", link: "Leave as it is" };
  var UNCHOSEN = "";

  function plural(count, one, many) { return count + " " + (count === 1 ? one : many); }

  /* The row's name. A row the library load left out has none, so its record id says which it is. */
  function nameOf(row) { return row.display_label || "Record " + row.record_id; }

  /* Why a row cannot be imported. */
  function blockedReason(row) {
    if (row.missing && row.missing.length) {
      var kinds = [];
      row.missing.forEach(function (record) {
        var one = adapters.importKindFor(record.kind).one;
        if (kinds.indexOf(one) < 0) kinds.push(one);
      });
      return "It uses a " + kinds.join(" and a ") + " that is not in the library.";
    }
    var reason = notes.SKIPPED[row.reason];
    return reason ? "It was left out because " + reason + "." : "The library's record could not be read.";
  }

  /* `owner` answers for the whole dialog: `needed()` (row keys, import.pure), `localRecord(kind, id)`,
     `referrers(entry)`, `changed()` after an answer, `busy()`, `locate(row)` where the refusal can be shown in the
     Model, and a product's name by its library record id: `name(libraryId, kind, id)` in the library,
     `hereName(libraryId, kind, id, record, after)` as a record here holds it now or `after` the import, and
     `importedName(libraryId, kind, id)` as the import leaves it. */
  function ImportRow(entry, owner) {
    var self = this;
    var row = entry.row;
    this.entry = entry;
    this.owner = owner;
    this.spec = adapters.importKindFor(row.kind);
    this.open = false;
    this.refusal = null;
    this.root = el("div", "library-import-row");
    this.root.setAttribute("data-import-row", entry.key);
    this.line = el("div", "library-import-line");
    this.root.appendChild(this.line);
    this.toggle = this.nameButton();
    this.line.appendChild(this.toggle);
    this.state = el("span", "library-import-state", STATES[row.state]);
    this.line.appendChild(this.state);
    this.uses = el("span", "library-import-uses");
    this.line.appendChild(this.uses);
    this.answer = el("div", "library-import-answer");
    this.line.appendChild(this.answer);
    this.buildAnswer();
    if (row.state === "blocked") this.root.appendChild(this.note(blockedReason(row)));
    this.details = el("div", "library-import-details");
    this.details.hidden = true;
    this.root.appendChild(this.details);
    this.problem = el("div", "library-import-problem");
    this.problem.setAttribute("role", "alert");
    this.problem.hidden = true;
    this.problemText = el("span");
    this.problem.appendChild(this.problemText);
    this.locate = ui.button("Locate", function () { owner.locate(self); });
    this.locate.setAttribute("aria-label", "Locate what stops " + nameOf(row));
    this.problem.appendChild(this.locate);
    this.root.appendChild(this.problem);
  }

  ImportRow.prototype.note = function (text) {
    var note = el("p", "library-import-note", text);
    var ids = (this.entry.row.missing || []).map(function (record) { return record.id; });
    if (ids.length) ui.tooltip(note, "Missing: " + ids.join(", "));
    return note;
  };

  /* The name opens the differences where the row has any. */
  ImportRow.prototype.nameButton = function () {
    var self = this;
    var name = nameOf(this.entry.row);
    if (!this.comparable()) return el("span", "library-import-name", name);
    var button = ui.button("", function () { self.show(!self.open); });
    button.className = "library-import-name library-import-toggle";
    button.appendChild(ui.glyph("chevron"));
    button.appendChild(el("span", "", name));
    button.setAttribute("aria-expanded", "false");
    return button;
  };

  ImportRow.prototype.comparable = function () {
    return this.entry.row.candidates.some(function (candidate) { return candidate.differences.length > 0; });
  };

  ImportRow.prototype.show = function (open) {
    if (!this.comparable()) return;
    this.open = open;
    this.toggle.setAttribute("aria-expanded", String(open));
    this.paintDetails();
  };

  ImportRow.prototype.candidate = function () {
    var id = this.entry.localId;
    return this.entry.row.candidates.filter(function (candidate) { return candidate.id === id; })[0] || null;
  };

  ImportRow.prototype.buildAnswer = function () {
    var self = this;
    var entry = this.entry;
    var row = entry.row;
    var name = nameOf(row);
    if (!rules.offers(entry)) return;
    if (row.candidates.length > 1) {
      this.record = el("select", "phc-choice-pill");
      this.record.setAttribute("aria-label", "Which record here is " + name);
      this.record.appendChild(ui.option(UNCHOSEN, "Which one here?"));
      row.candidates.forEach(function (candidate, index) {
        self.record.appendChild(ui.option(candidate.id, self.candidateLabel(candidate, index)));
      });
      this.record.addEventListener("change", function () {
        entry.localId = self.record.value || null;
        self.answeredNow();
      });
      // Each choice says where that record is used, so the list stands in the place of the row's own uses.
      this.line.insertBefore(this.record, this.uses);
      this.uses.hidden = true;
    }
    this.choice = el("select", "phc-choice-pill");
    this.choice.setAttribute("aria-label", "What to do with " + name);
    if (rules.undecidable(entry)) this.choice.appendChild(ui.option(UNCHOSEN, "Choose…"));
    row.choices.forEach(function (choice) {
      self.choice.appendChild(ui.option(choice, row.state === "link" ? "Link" : CHOICES[choice]));
    });
    if (DECLINE[row.state]) this.choice.appendChild(ui.option(SKIP, DECLINE[row.state]));
    this.choice.addEventListener("change", function () { self.choose(self.choice.value); });
    this.answer.appendChild(this.choice);
  };

  /* Two records here of one name are told apart by their place in the list. */
  ImportRow.prototype.candidateLabel = function (candidate, index) {
    var label = candidate.display_label || "No name";
    var alike = this.entry.row.candidates.filter(function (other) {
      return other.display_label === candidate.display_label;
    });
    var uses = rules.uses(candidate.use_count, adapters.useWords());
    return label + (alike.length > 1 ? " (" + (index + 1) + ")" : "") + (uses ? ", " + uses : "");
  };

  ImportRow.prototype.choose = function (value) {
    this.entry.out = value === SKIP;
    if (value !== SKIP) this.entry.choice = value || null;
    this.answeredNow();
  };

  ImportRow.prototype.answeredNow = function () {
    this.refuse(null);
    this.owner.changed();
  };

  /* Marks the row an import was refused for, with the refusal's own words, until the user answers it again. */
  ImportRow.prototype.refuse = function (refusal) {
    this.refusal = refusal;
    this.problem.hidden = !refusal;
    this.problemText.textContent = refusal ? refusal.message : "";
    this.locate.hidden = !(refusal && refusal.command);
    this.root.classList.toggle("is-refused", Boolean(refusal));
  };

  /* `needed` is the owner's: a new record that one being written uses comes in whatever its own answer, and the
     control says which record brings it. */
  ImportRow.prototype.paint = function (needed) {
    var entry = this.entry;
    var candidate = this.candidate();
    var missing = rules.missing(entry, needed);
    var brought = rules.brought(entry, needed);
    var uses = candidate ? rules.uses(candidate.use_count, adapters.useWords()) : "";
    this.uses.textContent = uses || (candidate ? "Not used" : "");
    ui.tooltip(this.uses, uses ? "Counted in every Building Version" : "");
    this.root.classList.toggle("needs-choice", Boolean(missing));
    this.root.classList.toggle("is-out", rules.offers(entry) && entry.out && !needed[entry.key]);
    if (this.choice) {
      var choice = rules.effective(entry, needed) || (entry.out ? this.outChoice() : UNCHOSEN);
      this.choice.value = choice;
      this.choice.disabled = this.owner.busy() || brought;
      // On the cell: a disabled control hears no pointer, so it could not say why.
      ui.tooltip(this.answer, brought ? this.broughtBy() : "");
    }
    if (this.record) {
      this.record.value = entry.localId || UNCHOSEN;
      this.record.disabled = this.owner.busy();
    }
    this.locate.disabled = this.owner.busy();
    this.paintDetails();
  };

  /* What an unticked row reads as. */
  ImportRow.prototype.outChoice = function () { return DECLINE[this.entry.row.state] ? SKIP : "keep_local"; };

  ImportRow.prototype.broughtBy = function () {
    var names = this.owner.referrers(this.entry).map(nameOf);
    var more = names.length - 1;
    return "Comes in with " + names[0] + (more > 0 ? " and " + plural(more, "other", "others") : "") + ".";
  };

  ImportRow.prototype.paintDetails = function () {
    var candidate = this.candidate();
    var choice = rules.effective(this.entry, this.owner.needed()) || (this.entry.out ? "keep_local" : null);
    var self = this;
    this.details.hidden = !this.open;
    if (!this.open) return;
    // The third column names each product as this import leaves it, so another row's answer can change it.
    var result = candidate ? this.result(candidate, choice) : null;
    ui.memoPaint(this, "details", [this.entry.localId, choice, units.profile(null), result], function () {
      self.details.replaceChildren();
      if (!candidate) {
        self.details.appendChild(el("p", "library-import-note", "Choose which record here it is to see what differs."));
        return;
      }
      self.details.appendChild(self.differences(candidate, result));
      var lost = choice === "use_library" ? self.removed(candidate) : null;
      if (lost) self.details.appendChild(lost);
    });
  };

  /* Each differing field as the import leaves it, in order. */
  ImportRow.prototype.result = function (candidate, choice) {
    var self = this;
    var side = choice === "use_library" ? "incoming" : "local";
    var context = this.context(candidate, choice === "use_library" ? "result" : "kept");
    return candidate.differences.map(function (difference) {
      return choice ? self.value(difference.field, difference[side], context) : "Not chosen yet";
    });
  };

  /* The three columns, a row for each field that differs, with `result` as the third. */
  ImportRow.prototype.differences = function (candidate, result) {
    var self = this;
    var table = el("table", "library-import-differences");
    var head = el("tr");
    var titles = ["Here", "In the library", "When imported"];
    head.appendChild(el("th"));
    titles.forEach(function (title) {
      var cell = el("th", "", title);
      cell.setAttribute("scope", "col");
      head.appendChild(cell);
    });
    table.appendChild(el("thead")).appendChild(head);
    var body = table.appendChild(el("tbody"));
    var here = this.context(candidate, "local");
    var library = this.context(candidate, "incoming");
    candidate.differences.forEach(function (difference, index) {
      var line = el("tr");
      var label = el("th", "", self.label(difference.field));
      var values = [self.value(difference.field, difference.local, here),
        self.value(difference.field, difference.incoming, library)];
      label.setAttribute("scope", "row");
      if (shown(values[0]) === shown(values[1])) {
        label.appendChild(el("small", "library-import-hidden-change", "Differs in a detail not shown here"));
      }
      line.appendChild(label);
      line.appendChild(cellOf(titles[0], values[0], values[1]));
      line.appendChild(cellOf(titles[1], values[1], values[0]));
      line.appendChild(cellOf(titles[2], result[index], null));
      body.appendChild(line);
    });
    return table;
  };

  /* What a feature reads to word a value: names by the id the comparison gives, the side's other differing fields
     and the record here. `side` is "local", "incoming", or how the import leaves the row: "result" with the library's
     values, or "kept" with the ones here, each product they name being as the import leaves that product. */
  ImportRow.prototype.context = function (candidate, side) {
    var owner = this.owner;
    var libraryId = this.entry.row.library_id;
    var record = owner.localRecord(this.entry.row.kind, candidate.id);
    var values = {};
    var compared = {};
    candidate.differences.forEach(function (difference) {
      compared[difference.field] = [difference.local, difference.incoming];
      values[difference.field] = difference[side === "local" || side === "kept" ? "local" : "incoming"];
    });
    function name(kind, id) {
      if (side === "incoming") return owner.name(libraryId, kind, id);
      if (side === "result") return owner.importedName(libraryId, kind, id);
      return owner.hereName(libraryId, kind, id, record, side === "kept");
    }
    return { name: name, values: values, compared: compared, record: record };
  };

  ImportRow.prototype.property = function (field) {
    return this.spec.properties.filter(function (property) { return property[1] === field; })[0] || null;
  };

  ImportRow.prototype.label = function (field) {
    var property = this.property(field);
    return property ? property[0] : ui.titleCase(field);
  };

  /* A value as lines of cells, or as text. */
  ImportRow.prototype.value = function (field, value, context) {
    var said = this.spec.compareRows(field, value, context);
    var property = this.property(field);
    if (said !== undefined) return said;
    if (Array.isArray(value) && value.every(function (item) { return typeof item !== "object"; })) {
      return value.length ? value.map(function (item) { return { cells: [String(item)] }; }) :
        "None";
    }
    if (ui.blank(value)) return "None";
    if (property && property[2]) return units.format(value, property[2], units.profile(property[2]));
    if (typeof value === "boolean") return value ? "Yes" : "No";
    return typeof value === "object" ? JSON.stringify(value) : String(value);
  };

  function lineKey(line) { return JSON.stringify(line.cells); }

  /* A value as the user reads it, without the ids its lines carry. */
  function shown(value) { return typeof value === "string" ? value : value.map(lineKey).join(); }

  /* One value in its column. A line the other side does not have is set apart, so a changed Layer stands out. */
  function cellOf(title, value, other) {
    var cell = el("td");
    cell.setAttribute("data-column", title);
    if (typeof value === "string") {
      cell.appendChild(el("span", "", value));
      return cell;
    }
    var known = Array.isArray(other) ? other.map(lineKey) : null;
    var lines = el("table", "library-import-lines");
    var body = lines.appendChild(el("tbody"));
    value.forEach(function (line) {
      var row = el("tr", known && known.indexOf(lineKey(line)) < 0 ? "is-different" : "");
      line.cells.forEach(function (text) { row.appendChild(el("td", "", text)); });
      body.appendChild(row);
    });
    cell.appendChild(lines);
    return cell;
  }

  /* The parts here whose user data a replacement drops, named where the feature's lines name them. */
  ImportRow.prototype.removed = function (candidate) {
    var ids = candidate.removed_user_data;
    var context = this.context(candidate, "local");
    var names = [];
    var self = this;
    if (!ids.length) return null;
    candidate.differences.forEach(function (difference) {
      var lines = self.spec.compareRows(difference.field, difference.local, context);
      if (!Array.isArray(lines)) return;
      lines.forEach(function (line) {
        var lost = (line.ids || []).some(function (id) { return ids.indexOf(id) >= 0; });
        if (lost && names.indexOf(line.name) < 0) names.push(line.name);
      });
    });
    var parts = names.length ? names.join(", ") : plural(ids.length, "part", "parts");
    return el("p", "library-import-note", "The library no longer has " + parts + " as it is here. The user data on " +
      (ids.length === 1 ? "it" : "them") + " goes too.");
  };

  return { ImportRow: ImportRow, nameOf: nameOf, plural: plural };
});
