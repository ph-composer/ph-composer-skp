/* The two rows an element's card opens with: Export as, and for an opaque element its U-value, worked out from the
   rows beneath or typed as one rated number. The rated field is a shared unit field: leaving it or Enter applies,
   Escape restores, and an invalid or refused draft stays in the field, which holds the screen (`editing`). A draft
   belongs to the element as it was when typing began: it is sent against that Type, and is dropped, with a notice, when
   the element stops taking it. */
PhComposerUI.define("features/windows/export_rows.view", ["features/windows/editor_shared.pure",
  "features/windows/element_export.pure", "unit_field", "units", "workspace"],
  function (shared, exporting, unitFields, units, ui) {
  "use strict";
  var el = ui.element, U_VALUE = shared.U_VALUE;

  function options(select, entries) {
    select.replaceChildren();
    entries.forEach(function (entry) { select.appendChild(ui.option(entry.id, entry.label)); });
  }

  /* `labelledRow(text)` makes one row of the card's grid; `view` sends the change; `cellId` names the element. */
  function ExportRows(view, cellId, labelledRow) {
    var self = this;
    this.view = view;
    this.cellId = cellId;
    this.choiceRow = labelledRow("Export as");
    this.choice = el("select", "phc-select-arrow");
    options(this.choice, exporting.CHOICES);
    this.choice.addEventListener("change", function () { self.send({ export_as: self.choice.value }); });
    this.choiceRow.controls.appendChild(this.choice);

    this.uRow = labelledRow("U-value");
    this.source = el("select", "phc-select-arrow");
    this.source.addEventListener("change", function () { self.send({ u_source: self.source.value }); });
    this.field = new unitFields.UnitField({ field: exporting.RATED_FIELD, commitOnBlur: true,
      onCommit: function (value, draft) { self.apply(value, draft); },
      onCancel: function () { self.base = null; } });
    this.field.input.addEventListener("input", function () { if (!self.base) self.base = self.baseline(); });
    // The shared field's own limits are worded in the stored unit, so this one is checked and worded here.
    this.field.parse = function () {
      var parsed = unitFields.UnitField.prototype.parse.call(this);
      var problem = parsed.ok ? exporting.ratedProblem(parsed.value, this.startProfile) : null;
      return problem ? { ok: false, message: problem } : parsed;
    };
    // An edit that ends without a value to send, as one typed back does, leaves no base for the next.
    this.field.commit = function () {
      var result = unitFields.UnitField.prototype.commit.call(this);
      if (!this.editing) self.base = null;
      return result;
    };
    this.field.root.classList.add("window-rated-value");
    // The section tabs ask a focused field whether it holds an edit (subtabs.js).
    Object.defineProperty(this.field.input, "typed", { get: function () { return self.editing(); } });
    this.derived = el("strong", "window-derived-value");
    this.note = el("span", "window-value-note");
    [this.source, this.field.root, this.derived, this.note].forEach(function (node) {
      self.uRow.controls.appendChild(node);
    });
  }
  ExportRows.prototype.cell = function () {
    var self = this, record = this.view.record();
    return record && record.elements.filter(function (cell) { return cell.id === self.cellId; })[0];
  };
  /* What a draft is typed over: the Type and the element's choice, value and source at that moment. */
  ExportRows.prototype.baseline = function () {
    var cell = this.cell();
    return { record: shared.clone(this.view.record()), choice: exporting.choice(cell), stored: exporting.ratedU(cell) };
  };
  /* Whether the element still takes a value typed over `base`: the same Type and choice, and still rated. */
  ExportRows.prototype.takes = function (base) {
    var record = this.view.record(), cell = this.cell();
    return Boolean(cell) && record.id === base.record.id && exporting.rated(cell) &&
      exporting.choice(cell) === base.choice;
  };
  /* A choice is always sent whole, since the values belong to it. One the view refuses is shown as it was. */
  ExportRows.prototype.send = function (values, base, done) {
    var active = document.activeElement;
    // The controls are disabled while the change is out, which drops the keyboard's place.
    this.refocus = [this.choice, this.source, this.field.input].indexOf(active) >= 0 ? active : null;
    var sent = this.view.change("set_element_export", Object.assign({ id: this.cellId,
      export_as: base ? base.choice : exporting.choice(this.cell()) }, values), base && base.record, done);
    if (!sent) this.view.paint();
    return sent;
  };
  ExportRows.prototype.apply = function (value, draft) {
    var self = this, sent = { draft: draft, base: this.base || this.baseline() };
    this.base = null;
    if (this.view.requests.busy()) { this.redraft(sent, this.view.guard()); return; }
    this.sent = sent;
    this.view.ratedRequest = this;
    if (!this.send({ rated_u_w_m2k: value }, sent.base, function () { self.settled(); })) {
      this.refuse(this.view.guard());
    }
  };
  ExportRows.prototype.settled = function () {
    this.sent = null;
    this.view.ratedRequest = null;
  };
  ExportRows.prototype.refuse = function (message) {
    var sent = this.sent;
    this.settled();
    if (sent && !this.field.disposed) this.redraft(sent, message);
  };
  /* Gives a refused value back as the draft it was, over what the Model holds now, so sending it again is the user's
     answer to the refusal. An element that no longer takes it shows its own value instead. */
  ExportRows.prototype.redraft = function (sent, message) {
    if (!this.takes(sent.base)) { this.drop(); return; }
    this.base = this.baseline();
    this.field.setValue(this.base.stored);
    this.field.restore(sent.draft);
    this.field.error.textContent = message || "Review and retry.";
    this.field.error.hidden = false;
    this.field.input.setAttribute("aria-invalid", "true");
  };
  ExportRows.prototype.drop = function () {
    this.base = null;
    this.field.cancel();
    this.view.notice.show("The element changed, so its unfinished U-value was not applied.", { tone: "warning" });
  };
  /* Whether the rated field holds a draft. One typed back to what the Model holds is none. */
  ExportRows.prototype.editing = function () {
    return this.field.editing && this.field.input.value !== this.field.seed;
  };

  /* `u` is the element's worked-out U-value, or null while something withholds it. */
  ExportRows.prototype.paint = function (cell, u, readOnly) {
    var rated = exporting.rated(cell), choice = exporting.choice(cell);
    this.uRow.row.hidden = !exporting.opaque(cell);
    this.choice.setAttribute("aria-label", "Export as for " + cell.name);
    this.source.setAttribute("aria-label", "U-value source for " + cell.name);
    this.field.input.setAttribute("aria-label", "Rated U-value for " + cell.name);
    this.setDisabled(readOnly);
    if (this.editing() && this.base && !this.takes(this.base)) this.drop();
    var focus = !readOnly && document.activeElement === document.body ? this.refocus : null;
    if (!readOnly) this.refocus = null;
    if (this.sourcesOf !== choice) {
      this.sourcesOf = choice;
      options(this.source, exporting.sourcesFor(cell));
    }
    // While a change is out the selects keep what was chosen; after it they show what the Model holds.
    if (!this.view.requests.busy()) {
      this.choice.value = choice;
      this.source.value = exporting.uSource(cell) || "";
    }
    this.field.root.hidden = !rated;
    this.derived.hidden = rated;
    if (rated && !this.sent) this.field.setValue(exporting.ratedU(cell));
    this.derived.textContent = shared.bare(u, U_VALUE);
    this.note.textContent = rated ? ", whole element with air films" :
      units.displayUnit(U_VALUE, units.profile(U_VALUE)) + ", worked out from the rows below";
    if (focus) focus.focus({ preventScroll: true });
  };
  ExportRows.prototype.setDisabled = function (disabled) {
    this.choice.disabled = this.source.disabled = disabled;
    this.field.setDisabled(disabled);
  };
  ExportRows.prototype.dispose = function () {
    this.sent = null;
    this.field.dispose();
  };
  return ExportRows;
});
