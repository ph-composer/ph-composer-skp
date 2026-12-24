/* The two rows an element's card opens with: Export as, and for an opaque element its U-value, worked out from the
   rows beneath or typed as one rated number. The rated field is a shared unit field: leaving it or Enter applies,
   Escape restores, and an invalid or refused draft stays in the field, which holds the screen (`editing`). */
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
      onCommit: function (value, draft) { self.apply(value, draft); } });
    // The shared field's own limits are worded in the stored unit, so this one is checked and worded here.
    this.field.parse = function () {
      var parsed = unitFields.UnitField.prototype.parse.call(this);
      var problem = parsed.ok ? exporting.ratedProblem(parsed.value) : null;
      return problem ? { ok: false, message: problem } : parsed;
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
  /* A choice is always sent whole, since the values belong to it. One the view refuses is shown as it was. */
  ExportRows.prototype.send = function (values, done) {
    var active = document.activeElement;
    // The controls are disabled while the change is out, which drops the keyboard's place.
    this.refocus = [this.choice, this.source, this.field.input].indexOf(active) >= 0 ? active : null;
    var sent = this.view.change("set_element_export",
      Object.assign({ id: this.cellId, export_as: exporting.choice(this.cell()) }, values), null, done);
    if (!sent) this.view.paint();
    return sent;
  };
  ExportRows.prototype.apply = function (value, draft) {
    var self = this, stored = exporting.ratedU(this.cell());
    this.sent = { draft: draft, stored: stored };
    this.view.ratedRequest = this;
    if (!this.send({ rated_u_w_m2k: value }, function () { self.settled(); })) this.refuse(this.view.guard());
  };
  ExportRows.prototype.settled = function () {
    this.sent = null;
    this.view.ratedRequest = null;
  };
  /* Gives a refused value back as the draft it was, over the value the Model still holds. */
  ExportRows.prototype.refuse = function (message) {
    var sent = this.sent;
    this.settled();
    if (!sent || this.field.disposed) return;
    this.field.setValue(sent.stored);
    this.field.restore(sent.draft);
    this.field.error.textContent = message || "Review and retry.";
    this.field.error.hidden = false;
    this.field.input.setAttribute("aria-invalid", "true");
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
    this.choice.disabled = this.source.disabled = readOnly;
    this.field.setDisabled(readOnly);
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
  ExportRows.prototype.dispose = function () {
    this.sent = null;
    this.field.dispose();
  };
  return ExportRows;
});
