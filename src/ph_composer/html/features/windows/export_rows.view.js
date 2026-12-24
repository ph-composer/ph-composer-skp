/* The two rows an element's card opens with: Export as, and for an opaque element its U-value, worked out from the
   rows beneath or typed as one rated number. The rated field is a shared unit field: leaving it or Enter applies,
   Escape or Cancel restores, and an invalid or refused draft stays in the field, which holds the screen (`editing`). A
   draft belongs to the element as it was when typing began: it is sent against that Type, and is dropped, with a
   notice, when the element stops taking it. A refused one is sent again only by Enter or more typing, never by leaving
   the field, since its change would go over what refused it. */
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
      onCancel: function () { self.ended(); } });
    this.field.input.addEventListener("input", function () {
      if (self.view.ratedAsked) self.hold(); else self.field.commitOnBlur = true;
      if (!self.base) self.base = self.baseline();
    });
    // A held value typed back to what the Model holds is not sent on leaving, so it is let go here.
    this.field.input.addEventListener("blur", function () {
      if (self.field.editing && !self.editing()) self.field.cancel();
    });
    // The shared field's own limits are worded in the stored unit, so this one is checked and worded here.
    this.field.parse = function () {
      var parsed = unitFields.UnitField.prototype.parse.call(this);
      var problem = parsed.ok ? exporting.ratedProblem(parsed.value, this.startProfile) : null;
      return problem ? { ok: false, message: problem } : parsed;
    };
    // An edit that ends without a value to send, as one typed back does, leaves no base for the next.
    this.field.commit = function () {
      var result = unitFields.UnitField.prototype.commit.call(this);
      if (!this.editing) self.ended();
      else self.cancel.hidden = false;
      return result;
    };
    this.cancel = ui.iconButton("Cancel the U-value edit", "clear", function () {
      self.field.cancel();
      self.field.input.focus({ preventScroll: true });
    });
    this.cancel.classList.add("window-rated-cancel");
    this.cancel.hidden = true;
    // Pressing it must not leave the field first, which would apply what it is about to cancel.
    this.cancel.addEventListener("mousedown", function (event) { event.preventDefault(); });
    this.field.root.classList.add("window-rated-value");
    // The section tabs ask a focused field whether it holds an edit (subtabs.js).
    Object.defineProperty(this.field.input, "typed", { get: function () { return self.editing(); } });
    this.derived = el("strong", "window-derived-value");
    this.note = el("span", "window-value-note");
    this.field.root.appendChild(this.cancel);
    [this.source, this.field.root, this.derived, this.note].forEach(function (node) {
      self.uRow.controls.appendChild(node);
    });
  }
  ExportRows.prototype.cell = function () {
    var self = this, record = this.view.record();
    return record && record.elements.filter(function (cell) { return cell.id === self.cellId; })[0];
  };
  /* What a draft is typed over: the Type at that moment, and the choice the value belongs to. */
  ExportRows.prototype.baseline = function () {
    return { record: shared.clone(this.view.record()), choice: exporting.choice(this.cell()) };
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
    var self = this, sent = { value: value, draft: draft, base: this.base || this.baseline() };
    this.base = null;
    if (this.view.requests.busy()) { this.redraft(sent, this.view.guard()); return; }
    this.sent = sent;
    this.view.ratedRequest = this;
    if (!this.send({ rated_u_w_m2k: value }, sent.base, function () { self.settled(); })) {
      this.settled();
      this.redraft(sent, this.view.guard());
    }
  };
  /* No draft is left in the field. */
  ExportRows.prototype.ended = function () {
    this.base = null;
    this.field.commitOnBlur = true;
    this.cancel.hidden = true;
    this.view.releaseRated();
  };
  ExportRows.prototype.settled = function () {
    this.sent = null;
    this.view.ratedRequest = null;
  };
  /* The Model refused the value and the user is told why, so sending it again answers what the Model holds now. */
  ExportRows.prototype.refuse = function (message) {
    var sent = this.sent;
    this.settled();
    if (!sent || this.field.disposed) return;
    if (this.takes(sent.base)) sent.base = this.baseline();
    this.redraft(sent, message);
  };
  /* Gives a value back as the draft it was. One this screen held back, never sent, keeps the base it was typed over.
     An element that no longer takes it shows its own value instead. */
  ExportRows.prototype.redraft = function (sent, message) {
    if (!this.takes(sent.base)) { this.drop(); return; }
    var stored = exporting.ratedU(this.cell());
    this.field.setValue(stored);
    // The Model has come to hold what was typed.
    if (stored === sent.value) { this.ended(); return; }
    this.base = sent.base;
    this.field.restore(sent.draft);
    // Different values can show the same rounded text, so this draft is never taken for one typed back.
    this.field.seed = null;
    this.hold();
    this.field.error.textContent = message || "Review and retry.";
    this.field.error.hidden = false;
    this.field.input.setAttribute("aria-invalid", "true");
  };
  /* The draft waits for Enter or Cancel, or for more typing unless a notice is asking about it; leaving the field does
     not send it. */
  ExportRows.prototype.hold = function () {
    this.field.commitOnBlur = false;
    this.cancel.hidden = false;
  };
  ExportRows.prototype.drop = function () {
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
    // A request the view gave up settles without an answer.
    if (this.sent && !this.view.requests.busy()) this.settled();
    this.uRow.row.hidden = !exporting.opaque(cell);
    this.choice.setAttribute("aria-label", "Export as for " + cell.name);
    this.source.setAttribute("aria-label", "U-value source for " + cell.name);
    this.field.input.setAttribute("aria-label", "Rated U-value for " + cell.name);
    this.setDisabled(readOnly);
    if (this.field.editing && this.base && !this.takes(this.base)) {
      if (this.editing()) this.drop();
      else this.field.cancel(); // Typed back to where it began: nothing is lost, so nothing is said.
    }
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
    this.choice.disabled = this.source.disabled = this.cancel.disabled = disabled;
    this.field.setDisabled(disabled);
  };
  ExportRows.prototype.dispose = function () {
    this.sent = null;
    this.field.dispose();
  };
  return ExportRows;
});
