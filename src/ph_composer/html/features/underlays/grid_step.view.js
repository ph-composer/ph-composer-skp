/* One grid line or height line of the CAD Underlays dialog's grid, added or edited (docs/PRODUCT.md, "Check drawings
   against the grid"). A grid line is a label and two points in plan, typed or picked in the Model with the point
   tool, usually on a placed plan; a height line is a label and a height. Save replaces the whole grid in one Undo
   step (`grid.update`), against the grid as read and the revision it was read at, so a change made meanwhile
   refuses it rather than being written over. Picked points belong to the revision they were picked at: Save
   names that revision while any of them stands, and a Model change after the pick asks for a fresh pick, since a
   drawing they were picked on may have moved. A picked value replaces whatever was being typed in its field.

   Escape stops a running pick first, then leaves the step. Nothing is written until Save. */
PhComposerUI.define("features/underlays/grid_step.view", ["workspace", "request", "unit_field", "fields", "units",
  "features/underlays/grid.pure"], function (ui, requests, unitField, fields, units, gridData) {
  "use strict";
  var PREFIX = "ph_composer.underlays.";
  var el = ui.element;
  var LENGTH = fields.LENGTH_M;

  function length(value) { return units.format(value, LENGTH, units.profile(LENGTH)); }

  /* `kind` is "lines" or "heights"; `index` the row edited, or null for a new one. `options`: { session, send,
     tool, grid, revision, seen, left(result) }, where `grid` is the grid as read at `revision` and `seen` the
     Model's revision now. `left` hears how the step
     ended: { saved, name } | { message } | {}. */
  function GridStep(kind, index, options) {
    var self = this;
    this.kind = kind; this.index = index; this.options = options; this.tool = options.tool;
    this.grid = options.grid; this.revision = options.revision;
    this.before = index === null ? null : JSON.parse(JSON.stringify(options.grid[kind][index]));
    var row = this.before || (kind === "lines" ? { label: gridData.nextLetter(options.grid), points_m: null } :
      { label: "", height_m: null });
    this.values = { label: row.label };
    if (kind === "lines") {
      var points = row.points_m || [[null, null], [null, null]];
      this.values.x1 = points[0][0]; this.values.y1 = points[0][1];
      this.values.x2 = points[1][0]; this.values.y2 = points[1][1];
    } else this.values.height = row.height_m;
    this.problems = {}; this.message = ""; this.picking = false;
    // The revision the standing picked points belong to (the one their run started at), the fields still holding
    // them, the revision the running pick started at, and the revision seen last.
    this.pickedAt = null; this.picked = {}; this.pickFrom = null; this.seen = options.seen;
    this.edits = requests.channel(options.session, function (type, payload) {
      options.send(type, Object.assign({}, payload,
        { expected_revision: self.pickedAt === null ? self.revision : self.pickedAt }));
    }, "underlay_grid");
    this.build();
    this.paint();
    this.focusTarget = this.labelInput;
  }

  GridStep.prototype.noun = function () { return this.kind === "lines" ? "grid line" : "height line"; };

  GridStep.prototype.title = function () {
    if (this.index === null) return this.kind === "lines" ? "New grid line" : "New height line";
    return (this.kind === "lines" ? "Grid line " : "Height line ") + this.before.label;
  };

  GridStep.prototype.build = function () {
    var self = this;
    this.root = el("div", "phc-underlays-step");
    var form = el("div", "phc-form-fields phc-underlays-grid-fields");
    var label = el("label", "phc-underlays-field");
    label.appendChild(el("span", "", "Label"));
    this.labelInput = el("input");
    this.labelInput.setAttribute("type", "text"); this.labelInput.setAttribute("autocomplete", "off");
    this.labelInput.setAttribute("aria-label", "Label");
    this.labelInput.value = this.values.label;
    this.labelInput.addEventListener("input", function () { self.values.label = self.labelInput.value; self.paint(); });
    label.appendChild(this.labelInput);
    form.appendChild(label);
    this.fields = {};
    if (this.kind === "lines") {
      this.hint = el("p", "phc-underlays-hint", "Pick two points on the line in the Model, such as the ends of a " +
        "grid line on a placed plan, or type them.");
      this.root.appendChild(this.hint);
      this.points = el("div", "phc-form-fields phc-underlays-grid-points");
      [["x1", "X of point 1"], ["y1", "Y of point 1"], ["x2", "X of point 2"], ["y2", "Y of point 2"]]
        .forEach(function (entry) {
          self.fields[entry[0]] = self.lengthField(entry[0], entry[1]);
          self.points.appendChild(self.fields[entry[0]].label);
        });
      this.pickButton = ui.button("Pick in the Model", function () { self.pick(); });
      this.root.appendChild(form);
      this.root.appendChild(this.points);
      this.root.appendChild(this.pickButton);
    } else {
      this.fields.height = this.lengthField("height", "Height");
      form.appendChild(this.fields.height.label);
      this.root.appendChild(form);
    }
    this.status = el("div", "phc-form-status");
    this.status.setAttribute("role", "alert");
    this.root.appendChild(this.status);
    this.cancelButton = ui.button("Cancel", function () { self.leave({}); });
    this.saveButton = ui.button((this.index === null ? "Add " : "Save ") + this.noun(), function () { self.save(); });
    this.actions = ui.actionRow(this.cancelButton, this.saveButton);
  };

  GridStep.prototype.lengthField = function (key, label) {
    var self = this, field = new unitField.UnitField({ field: fields.with(LENGTH, { label: label,
      allowNegative: true }), onCancel: function (value) {
      self.problems[key] = ""; self.values[key] = value; self.paint();
    } });
    field.setValue(this.values[key]);
    field.input.addEventListener("input", function () {
      var parsed = field.input.value.trim() ? field.parse() : { ok: true, value: null };
      self.problems[key] = parsed.ok ? "" : parsed.message;
      self.values[key] = parsed.ok ? parsed.value : null;
      self.typed(key);
      self.paint();
    });
    var wrapper = el("label", "phc-underlays-field");
    wrapper.appendChild(el("span", "", label));
    wrapper.appendChild(field.root);
    return { field: field, label: wrapper };
  };

  /* A field typed over no longer holds a picked value; once none does, the pick's revision no longer matters. */
  GridStep.prototype.typed = function (key) {
    delete this.picked[key];
    if (!Object.keys(this.picked).length) this.pickedAt = null;
  };

  /* Whether the Model changed after the standing picked points were taken. */
  GridStep.prototype.pickStale = function () {
    return this.pickedAt !== null && this.seen !== null && this.seen !== this.pickedAt;
  };

  /* The row Save writes, or null while something is missing. */
  GridStep.prototype.row = function () {
    var values = this.values, label = String(values.label || "").trim();
    if (!label) return null;
    if (this.kind === "heights") return values.height === null || values.height === undefined ? null :
      { label: label, height_m: values.height };
    var numbers = [values.x1, values.y1, values.x2, values.y2];
    if (numbers.some(function (value) { return value === null || value === undefined; })) return null;
    return { label: label, points_m: [[values.x1, values.y1], [values.x2, values.y2]] };
  };

  /* What Save waits for, in the words of what to do. */
  GridStep.prototype.missing = function () {
    var self = this, label = String(this.values.label || "").trim();
    if (this.picking) return "Finish picking the two points, or stop picking.";
    if (this.pickStale()) return "The Model changed after the points were picked. Pick them again, or type them.";
    var problem = Object.keys(this.fields).map(function (key) { return self.problems[key]; }).filter(Boolean)[0];
    if (problem) return problem;
    if (!label) return "Type a label.";
    if (gridData.labelTaken(this.grid, this.kind, label, this.index)) {
      return "Another " + this.noun() + " is labelled " + label + ". Labels are used once.";
    }
    if (!this.row()) return this.kind === "lines" ? "Pick or type both points." : "Type the height.";
    return "";
  };

  GridStep.prototype.pick = function () {
    if (this.tool.picking() === "model") { this.tool.stop(); this.settlePick(); this.paint(); return; }
    if (!this.tool.start("model", null)) return;
    this.picking = true; this.pickFrom = this.seen;
    this.paint();
  };

  /* A pick ends when the tool has ended it, never while a stop is still unanswered: a refused stop picks on. */
  GridStep.prototype.settlePick = function () {
    if (this.picking && !this.tool.picking() && !this.tool.stopPending()) this.picking = false;
  };

  /* Each snapshot: the two points the tool took, in plan, and a Save answered. */
  GridStep.prototype.consume = function (state) {
    var tool = this.tool, points = tool.points();
    this.seen = state.revision;
    if (this.picking && points.length === 2 && tool.purpose === "model") {
      var self = this;
      // A Model change while the run was going counts as one after the pick: the run started on the Model before it.
      this.picked = {}; this.pickedAt = this.pickFrom === null ? state.revision : this.pickFrom;
      [["x1", points[0][0]], ["y1", points[0][1]], ["x2", points[1][0]], ["y2", points[1][1]]].forEach(function (pair) {
        var field = self.fields[pair[0]].field;
        // A draft open in the field would keep showing what was typed while Save sent the point picked.
        if (field.editing) field.cancel();
        self.values[pair[0]] = pair[1]; self.problems[pair[0]] = ""; self.picked[pair[0]] = true;
        field.setValue(pair[1]);
      });
      tool.taken();
      this.picking = false;
    }
    this.settlePick();
    // A stop the host refused: the run picks on, so the step takes its points again.
    if (!this.picking && tool.picking() === "model") this.picking = true;
    var outcome = this.edits.consume(state);
    if (outcome) {
      if (outcome.status === "completed") { this.leave({ saved: true, name: this.row() && this.row().label }); return; }
      this.message = outcome.message || "The grid was not changed.";
    }
    this.paint();
  };

  GridStep.prototype.save = function () {
    var row = this.row();
    if (!row || this.missing() || this.edits.busy()) return;
    this.message = "";
    this.edits.run(PREFIX + "grid.update", { grid: gridData.replaced(this.grid, this.kind, this.index, row),
      expected_grid: this.grid });
    this.paint();
  };

  /* The grid was read again at `revision`. The step saves against it, unless the row it edits changed or went. */
  GridStep.prototype.update = function (grid, revision) {
    if (this.edits.busy() || !grid) return;
    var now = this.index === null ? null : grid[this.kind][this.index];
    if (this.index !== null && JSON.stringify(now) !== JSON.stringify(this.before)) {
      this.leave({ message: "That " + this.noun() + " changed meanwhile. Open it again to edit it." });
      return;
    }
    this.grid = grid; this.revision = revision;
    this.paint();
  };

  /* Escape: a running pick first, then the step. Answers what it did. */
  GridStep.prototype.escape = function () {
    if (this.edits.busy() || this.tool.stopPending()) return "busy";
    if (this.tool.picking()) { this.tool.stop(); this.settlePick(); this.paint(); return "tool"; }
    this.leave({});
    return "left";
  };

  /* A Save on its way, or a stop not yet answered: a refused stop leaves the run this step's to end. */
  GridStep.prototype.busy = function () { return this.edits.busy() || this.tool.stopPending(); };

  GridStep.prototype.leave = function (result) {
    if (this.closed) return;
    if (this.tool.picking()) this.tool.stop();
    this.dispose();
    this.options.left(result);
  };

  GridStep.prototype.dispose = function () {
    if (this.closed) return;
    this.closed = true;
    this.edits.reset();
    var self = this;
    Object.keys(this.fields).forEach(function (key) { self.fields[key].field.dispose(); });
  };

  GridStep.prototype.paint = function () {
    if (this.closed) return;
    var picking = this.tool.picking() === "model";
    if (this.pickButton) {
      this.pickButton.setAttribute("aria-pressed", String(picking));
      this.pickButton.textContent = picking ? "Stop picking" : "Pick in the Model";
      ui.tooltip(this.pickButton, picking ? "Picking in SketchUp. Escape there takes point 1 back" :
        "Pick the line's two points in SketchUp, one after the other");
      var taken = picking ? this.tool.points() : [];
      this.hint.textContent = picking ? "Pick point " + (taken.length + 1) + " in SketchUp." + (taken.length ?
        " Point 1 is at " + taken[0].slice(0, 2).map(length).join(", ") + "." : "") : "Pick two points on the line " +
        "in the Model, such as the ends of a grid line on a placed plan, or type them.";
    }
    this.status.textContent = this.message;
    var busy = this.edits.busy(), blocked = this.missing();
    this.saveButton.disabled = busy || Boolean(blocked);
    this.cancelButton.disabled = this.busy();
    var reason = this.actions.querySelector(".phc-blocked-reason-anchor");
    if (reason) reason.parentNode.removeChild(reason);
    if (blocked) this.actions.insertBefore(ui.reasonButton(this.saveButton.textContent, blocked), this.saveButton);
  };

  return GridStep;
});
