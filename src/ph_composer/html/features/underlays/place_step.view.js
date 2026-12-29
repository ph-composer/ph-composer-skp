/* The Place step of the CAD Underlays dialog (docs/PRODUCT.md, "Bring in CAD drawings"): the kind, two points
   picked on the drawing, where they go (matched in the Model or typed), the scale `fit` says before anything is
   written, and Place, one Undo step through `place`.

   The step asks `fit` on every complete change and keeps only the answer to its latest question. Nothing in the
   Model changes until Place. Only Cancel import, on a drawing this step was opened for straight after importing it,
   removes the drawing (`remove`, one Undo step). Escape, a Place again's Cancel, a Model change and a dispose leave
   the drawing where it is, so a drawing whose step was abandoned stays listed as Not placed.

   Place and Cancel import write against the revision the step last read its drawing at, so neither writes through
   a change made meanwhile: the host refuses it as stale. When the list read after a change shows the drawing placed
   or placed again by another caller, the step starts again from where it now stands, and Cancel import no longer
   removes it. */
PhComposerUI.define("features/underlays/place_step.view", ["workspace", "request", "unit_field", "fields", "units",
  "features/underlays/words.pure"], function (ui, requests, unitField, fields, units, words) {
  "use strict";
  var PREFIX = "ph_composer.underlays.";
  var el = ui.element;
  var LENGTH = fields.LENGTH_M;
  var KINDS = [["plan", "Plan"], ["upright", "Elevation or section"]];
  var WHERE = [["match", "Match in the Model"], ["type", "Type it"]];
  var DIRECTIONS = [["drawn", "As drawn"], ["angle", "Angle"]];

  function length(value) { return units.format(value, LENGTH, units.profile(LENGTH)); }
  /* A miss of a millimetre or two, in millimetres or inches. */
  function small(value) { return units.format(value, fields.WIDTH_M_AS_MM, units.profile(fields.WIDTH_M_AS_MM)); }
  function copy(value) { return value ? JSON.parse(JSON.stringify(value)) : null; }

  /* Setting choices sharing one group: the one in force reads pressed. */
  function choices(label, entries, choose) {
    var group = el("div", "phc-underlays-choice"), buttons = {};
    group.setAttribute("role", "group"); group.setAttribute("aria-label", label);
    entries.forEach(function (entry) {
      var button = ui.button(entry[1], function () { choose(entry[0]); });
      button.classList.add("phc-setting-choice");
      buttons[entry[0]] = button; group.appendChild(button);
    });
    return { root: group, paint: function (chosen) {
      Object.keys(buttons).forEach(function (id) { buttons[id].setAttribute("aria-pressed", String(id === chosen)); });
    } };
  }

  function section(title) {
    var part = el("fieldset", "phc-underlays-part");
    part.appendChild(el("legend", "", title));
    return part;
  }

  /* `row` is the underlay as `list` reads it; `fresh` says this step opened straight after importing it.
     `options`: { session, send, tool, revision, where, lastHeight, heightTyped(metres), left(result) }, where
     `revision` is the revision `row` was read at. `left` hears how the step ended:
     { placed, name, height_m } | { removed, name } | { kept, message } | { gone } | { split } for the Split step |
     {}. */
  function PlaceStep(row, fresh, options) {
    var self = this;
    this.row = row; this.fresh = fresh; this.options = options; this.tool = options.tool;
    this.revision = options.revision;
    this.kind = row.kind || "plan";
    var fit = row.placed ? row.fit : null;
    this.drawing = fit ? copy(fit.drawing_m) : null;
    this.model = fit ? copy(fit.model_m) : null;
    this.where = fit ? "match" : options.where || "type";
    this.direction = "drawn";
    this.values = { x: null, y: null, height: fit ? fit.model_m[0][2] : options.lastHeight, distance: null,
      angle: null };
    this.problems = {};
    this.fit = null; this.problem = ""; this.message = ""; this.asked = null; this.picking = null;
    this.deferred = null; this.revealing = false;
    this.reads = requests.channel(options.session, options.send, "underlay_fit", "query.invoke");
    this.edits = requests.channel(options.session, function (type, payload) {
      options.send(type, Object.assign({}, payload, { expected_revision: self.revision }));
    }, "underlay_place");
    this.build();
    this.changed();
    // The first thing to do: pick on the drawing, unless Place again already holds its points.
    this.focusTarget = this.drawing ? this.placeButton : this.drawingButton;
  }

  PlaceStep.prototype.build = function () {
    var self = this;
    this.root = el("div", "phc-underlays-step");
    // A sheet of several views needs a fit for each, so it is split before any is placed.
    this.sheet = el("div", "phc-underlays-sheet");
    this.sheet.appendChild(el("span", "", "More than one view on this sheet?"));
    this.splitButton = ui.button("Split into views…", function () { if (!self.busy()) self.leave({ split: true }); });
    this.sheet.appendChild(this.splitButton);
    this.root.appendChild(this.sheet);
    var kind = section("Kind");
    this.kindChoice = choices("Kind", KINDS, function (id) { self.kind = id; self.changed(); });
    kind.appendChild(this.kindChoice.root);
    this.root.appendChild(kind);

    var drawing = section("Two points on the drawing");
    this.drawingHint = el("p", "phc-underlays-hint");
    this.drawingPoints = el("ol", "phc-underlays-points");
    this.drawingPoints.setAttribute("aria-label", "Points on the drawing");
    this.drawingButton = ui.button("Pick on the drawing", function () { self.pick("drawing"); });
    drawing.appendChild(this.drawingHint); drawing.appendChild(this.drawingPoints);
    drawing.appendChild(this.drawingButton);
    this.root.appendChild(drawing);

    var where = section("Where they go");
    this.whereChoice = choices("Where they go", WHERE, function (id) { self.where = id; self.changed(); });
    where.appendChild(this.whereChoice.root);
    this.match = el("div", "phc-underlays-match");
    this.modelPoints = el("ol", "phc-underlays-points");
    this.modelPoints.setAttribute("aria-label", "Points in the Model");
    this.modelButton = ui.button("Pick in the Model", function () { self.pick("model"); });
    this.match.appendChild(this.modelPoints); this.match.appendChild(this.modelButton);
    where.appendChild(this.match);
    this.typed = el("div", "phc-form-fields phc-underlays-typed");
    this.fields = {
      x: this.lengthField("x", "X of point 1", true), y: this.lengthField("y", "Y of point 1", true),
      distance: this.lengthField("distance", "Distance from 1 to 2", false)
    };
    this.typed.appendChild(this.fields.x.label); this.typed.appendChild(this.fields.y.label);
    this.typed.appendChild(this.fields.distance.label);
    this.directionRow = el("div", "phc-underlays-direction");
    this.directionRow.appendChild(el("span", "phc-underlays-direction-label", "Direction"));
    this.directionChoice = choices("Direction", DIRECTIONS, function (id) { self.direction = id; self.changed(); });
    this.directionRow.appendChild(this.directionChoice.root);
    this.angleLabel = el("label", "phc-underlays-angle");
    this.angleLabel.appendChild(el("span", "", "Angle from the red axis"));
    var angle = el("span", "phc-unit-field");
    this.angleInput = el("input");
    this.angleInput.setAttribute("type", "text"); this.angleInput.setAttribute("inputmode", "decimal");
    this.angleInput.setAttribute("autocomplete", "off");
    this.angleInput.setAttribute("aria-label", "Angle from the red axis");
    this.angleInput.addEventListener("input", function () { self.typedAngle(); });
    angle.appendChild(this.angleInput); angle.appendChild(el("span", "phc-unit-label", "°"));
    this.angleLabel.appendChild(angle);
    this.typed.appendChild(this.directionRow); this.typed.appendChild(this.angleLabel);
    where.appendChild(this.typed);
    this.fields.height = this.lengthField("height", "Height", true);
    this.fields.height.field.setValue(this.values.height);
    this.heightRow = el("div", "phc-form-fields phc-underlays-height");
    this.heightRow.appendChild(this.fields.height.label);
    where.appendChild(this.heightRow);
    this.root.appendChild(where);

    this.summary = el("div", "phc-underlays-fit");
    this.summary.setAttribute("role", "status");
    this.root.appendChild(this.summary);
    this.status = el("div", "phc-form-status");
    this.status.setAttribute("role", "alert");
    this.root.appendChild(this.status);

    this.cancelButton = ui.button(this.fresh ? "Cancel import" : "Cancel", function () { self.cancel(); });
    if (this.fresh) ui.tooltip(this.cancelButton, "Remove the drawing just imported, in one Undo step");
    this.placeButton = ui.button("Place", function () { self.place(); });
    this.actions = ui.actionRow(this.cancelButton, this.placeButton);
  };

  /* One length typed into the step, read as it is typed; one that does not read is no value. */
  PlaceStep.prototype.lengthField = function (key, label, negative) {
    var self = this, field = new unitField.UnitField({ field: fields.with(LENGTH, { label: label,
      allowNegative: negative }), onCancel: function (value) {
      self.problems[key] = ""; self.values[key] = value; self.changed();
    } });
    field.input.addEventListener("input", function () {
      var parsed = field.input.value.trim() ? field.parse() : { ok: true, value: null };
      self.problems[key] = parsed.ok ? "" : parsed.message;
      self.values[key] = parsed.ok ? parsed.value : null;
      if (key === "height" && parsed.ok && parsed.value !== null) self.options.heightTyped(parsed.value);
      self.changed();
    });
    var wrapper = el("label", "phc-underlays-field");
    wrapper.appendChild(el("span", "", label));
    wrapper.appendChild(field.root);
    return { field: field, label: wrapper };
  };

  PlaceStep.prototype.typedAngle = function () {
    var text = this.angleInput.value.trim().replace(",", "."), value = text ? Number(text) : null;
    var ok = value === null || isFinite(value);
    this.problems.angle = ok ? "" : "Type the angle in degrees, such as 90.";
    this.values.angle = ok ? value : null;
    this.changed();
  };

  PlaceStep.prototype.heightNeeded = function () { return !(this.kind === "upright" && this.where === "match"); };
  PlaceStep.prototype.angleNeeded = function () { return this.kind === "upright" || this.direction === "angle"; };

  /* The params `fit` and `place` take, or null while something is missing. Exactly one of model_m or typed. */
  PlaceStep.prototype.params = function () {
    var values = this.values, params = { kind: this.kind, drawing_m: this.drawing };
    if (!this.drawing || this.drawing.length !== 2) return null;
    if (this.heightNeeded() && values.height === null) return null;
    if (this.where === "match") {
      if (!this.model || this.model.length !== 2) return null;
      params.model_m = this.kind === "plan" ? this.model.map(function (point) {
        return [point[0], point[1], values.height];
      }) : this.model;
      return params;
    }
    if (values.x === null || values.y === null || values.distance === null) return null;
    var typed = { point_1_m: [values.x, values.y, values.height], distance_m: values.distance };
    if (this.angleNeeded()) {
      if (values.angle === null) return null;
      typed.angle_deg = values.angle;
    }
    params.typed = typed;
    return params;
  };

  /* The typed values this placement reads: a value typed in a field it hides cannot hold Place back. */
  PlaceStep.prototype.activeKeys = function () {
    var keys = this.heightNeeded() ? ["height"] : [];
    if (this.where === "type") keys.push("x", "y", "distance");
    if (this.where === "type" && this.angleNeeded()) keys.push("angle");
    return keys;
  };

  /* What Place waits for, in the words of what to do. */
  PlaceStep.prototype.missing = function () {
    var values = this.values, problems = this.problems;
    if (this.picking) return "Finish picking the two points, or stop picking.";
    var problem = this.activeKeys().map(function (key) { return problems[key]; }).filter(Boolean)[0];
    if (problem) return problem;
    if (!this.drawing || this.drawing.length !== 2) return "Pick two points on the drawing.";
    if (this.where === "match" && (!this.model || this.model.length !== 2)) return "Pick the two points in the Model.";
    if (this.heightNeeded() && values.height === null) return "Type the height.";
    if (this.where === "type" && (values.x === null || values.y === null)) return "Type X and Y of point 1.";
    if (this.where === "type" && values.distance === null) return "Type the distance from point 1 to point 2.";
    if (this.where === "type" && this.angleNeeded() && values.angle === null) {
      return this.kind === "upright" ? "Type the angle of the drawing's line from the red axis." : "Type the angle.";
    }
    return "";
  };

  /* Any change: the last fit is for the step before it, so it goes, and the new one is asked for at once. */
  PlaceStep.prototype.changed = function () {
    this.fit = null; this.problem = ""; this.message = "";
    var params = this.params();
    this.asked = params ? this.reads.send(PREFIX + "fit", params) : null;
    this.paint();
  };

  /* A new pick: the fit of the points it replaces goes at once, and Place waits until the pick ends. Completed,
     its points replace the old; stopped or refused, the old points are asked about again. */
  PlaceStep.prototype.pick = function (purpose) {
    if (this.tool.picking() === purpose) { this.tool.stop(); this.settlePick(); this.paint(); return; }
    if (!this.tool.start(purpose, purpose === "drawing" ? this.row.id : null)) return;
    this.picking = purpose;
    this.fit = null; this.asked = null; this.problem = "";
    this.paint();
  };

  /* A pick that ended without two points: the points from before it are the step's again. */
  PlaceStep.prototype.settlePick = function () {
    if (!this.picking || this.tool.picking()) return;
    this.picking = null;
    this.changed();
  };

  /* Each snapshot: the points the tool took, the fit asked for, and a Place or Cancel import answered. */
  PlaceStep.prototype.consume = function (state) {
    var tool = this.tool, points = tool.points(), purpose = tool.purpose;
    if (points.length === 2 && (purpose === "drawing" || purpose === "model")) {
      if (purpose === "drawing") this.drawing = copy(points); else this.model = copy(points);
      tool.taken();
      this.picking = null;
      this.changed();
    }
    this.settlePick();
    // A stop the host refused: the run picks on, so Place waits for it again.
    if (!this.picking && tool.picking()) { this.picking = tool.picking(); this.fit = null; this.asked = null; }
    var answers = (state.ui && state.ui.queryResults) || {}, result = this.asked && answers[this.asked];
    if (result && this.reads.matches(result, this.asked)) {
      this.asked = null;
      if (result.outcome.status === "completed") this.fit = result.outcome.value;
      else this.problem = result.outcome.message || "These points give no fit.";
    }
    var outcome = this.edits.consume(state);
    if (outcome) return this.settled(outcome);
    if (this.revealing && !this.asked) { this.reveal(); return; }
    this.paint();
  };

  /* A write answered. One refused after the list was read again meanwhile takes that read now, so the next try
     names the newer revision and starts from a placement made meanwhile. */
  PlaceStep.prototype.settled = function (outcome) {
    var name = this.row.name, deferred = this.deferred, restarted = false;
    this.deferred = null;
    if (outcome.status !== "completed" && deferred) {
      restarted = this.reconcile(deferred.before, deferred.row, deferred.revision);
    }
    if (this.removing) {
      this.removing = false;
      if (outcome.status === "completed") return this.leave({ removed: true, name: name });
      var refused = outcome.message || "The drawing was not removed.";
      if (!deferred) return this.leave({ kept: true, message: refused + " It stays, Not placed." });
      this.message = refused + (restarted ? " " + this.message : "");
      this.reveal();
      return;
    }
    if (outcome.status === "completed") {
      var params = this.params();
      return this.leave({ placed: true, name: name, height_m: params && params.model_m ? params.model_m[0][2] :
        params && params.typed ? params.typed.point_1_m[2] : null });
    }
    var said = outcome.message || "The drawing was not placed.";
    this.message = said + (restarted ? " " + this.message : "");
    this.reveal();
  };

  PlaceStep.prototype.place = function () {
    var params = this.params();
    if (!params || !this.fit || this.picking || this.edits.busy()) return;
    this.message = "";
    this.edits.run(PREFIX + "place", Object.assign({ id: this.row.id }, params));
    this.paint();
  };

  /* Cancel import removes the drawing just imported; Cancel on Place again leaves it as it was. */
  PlaceStep.prototype.cancel = function () {
    if (this.edits.busy()) return;
    if (!this.fresh) { this.leave({}); return; }
    this.removing = true;
    this.edits.run(PREFIX + "remove", { id: this.row.id });
    this.paint();
  };

  /* Escape: a running pick first, then the step itself, which leaves the drawing as it is. Answers what it did. */
  PlaceStep.prototype.escape = function () {
    if (this.edits.busy()) return "busy";
    if (this.tool.picking()) { this.tool.stop(); this.settlePick(); this.paint(); return "tool"; }
    this.leave({});
    return "left";
  };

  /* The Model changed: `row` is this underlay as read at `revision`, or null when it is gone. A drawing placed
     meanwhile by another caller is the step's new start: its points and kind, and a Cancel that removes nothing. */
  PlaceStep.prototype.update = function (row, revision) {
    if (!row) { this.leave({ gone: true }); return; }
    // A write on its way was sent against the earlier read: this read waits for its answer.
    if (this.edits.busy()) {
      this.deferred = { before: this.deferred ? this.deferred.before : this.row, row: row, revision: revision };
      this.row = row;
      return;
    }
    if (this.reconcile(this.row, row, revision)) this.reveal();
  };

  /* Paints, and brings the step's status into view: in a short panel it sits below the fold. The fit asked for
     with it answers later and moves the status, so it is brought into view again then. */
  PlaceStep.prototype.reveal = function () {
    this.paint();
    this.revealing = Boolean(this.asked);
    if (this.status.scrollIntoView) this.status.scrollIntoView({ block: "nearest" });
  };

  /* Takes `row`, read at `revision`, as the step's drawing; answers whether its placement changed from `before`'s,
     which restarts the step from it. */
  PlaceStep.prototype.reconcile = function (before, row, revision) {
    this.row = row;
    this.revision = revision;
    if (JSON.stringify([before.placed, before.fit]) === JSON.stringify([row.placed, row.fit])) return false;
    if (row.placed && this.fresh) {
      this.fresh = false;
      this.cancelButton.textContent = "Cancel";
      ui.tooltip(this.cancelButton, "Leave the drawing where it is");
    }
    if (this.tool.picking()) this.tool.stop();
    this.picking = null;
    var fit = row.placed ? row.fit : null;
    this.kind = row.kind || this.kind;
    this.drawing = fit ? copy(fit.drawing_m) : null;
    this.model = fit ? copy(fit.model_m) : null;
    if (fit) {
      this.where = "match"; this.problems.height = ""; this.values.height = fit.model_m[0][2];
      this.fields.height.field.setValue(this.values.height);
    }
    this.changed();
    this.message = row.name + " was placed by another change. The step starts again from where it stands now.";
    return true;
  };

  PlaceStep.prototype.leave = function (result) {
    if (this.closed) return;
    if (this.tool.picking()) this.tool.stop();
    this.dispose();
    this.options.left(result);
  };

  PlaceStep.prototype.busy = function () { return this.edits.busy(); };

  PlaceStep.prototype.dispose = function () {
    if (this.closed) return;
    this.closed = true;
    this.reads.reset(); this.edits.reset();
    var self = this;
    Object.keys(this.fields).forEach(function (key) { self.fields[key].field.dispose(); });
  };

  /* ------------------------------------------------------------------------------------------------- paint */

  PlaceStep.prototype.paint = function () {
    if (this.closed) return;
    var picking = this.tool.picking(), typed = this.where === "type", upright = this.kind === "upright";
    this.sheet.hidden = this.row.placed;
    this.kindChoice.paint(this.kind);
    this.whereChoice.paint(this.where);
    this.directionChoice.paint(upright ? "angle" : this.direction);
    this.drawingHint.textContent = upright ? "Both at one height in the drawing, such as two grid lines on one " +
      "floor line." : "Such as two grid crossings. The tool takes ends of lines on " + this.row.name + " only.";
    this.paintPoints(this.drawingPoints, picking === "drawing" ? this.tool.points() : this.drawing,
      picking === "drawing");
    this.paintPicker(this.drawingButton, "Pick on the drawing", picking === "drawing");
    this.match.hidden = typed;
    this.typed.hidden = !typed;
    this.paintPoints(this.modelPoints, picking === "model" ? this.tool.points() : this.model, picking === "model");
    this.paintPicker(this.modelButton, "Pick in the Model", picking === "model");
    this.directionRow.hidden = upright;
    this.angleLabel.hidden = !this.angleNeeded();
    this.heightRow.hidden = !this.heightNeeded();
    this.fields.height.label.querySelector("span").textContent = upright ? "Height of the two points" : "Height";
    this.paintFit();
    this.status.textContent = this.message || this.problem;
    var busy = this.edits.busy(), missing = this.missing(), blocked = missing || this.problem;
    this.placeButton.disabled = busy || Boolean(blocked) || !this.fit;
    this.cancelButton.disabled = busy; this.splitButton.disabled = busy;
    var reason = this.actions.querySelector(".phc-blocked-reason-anchor");
    if (reason) reason.parentNode.removeChild(reason);
    if (blocked) this.actions.insertBefore(ui.reasonButton("Place", blocked), this.placeButton);
  };

  PlaceStep.prototype.paintPicker = function (button, label, active) {
    button.setAttribute("aria-pressed", String(active));
    button.textContent = active ? "Stop picking" : label;
    ui.tooltip(button, active ? "Picking in SketchUp. Escape there takes point 1 back" :
      "Pick two points in SketchUp, one after the other");
  };

  PlaceStep.prototype.paintPoints = function (list, points, picking) {
    list.replaceChildren();
    [0, 1].forEach(function (index) {
      var point = points && points[index], item = el("li", "phc-underlays-point");
      item.appendChild(el("span", "phc-underlays-point-number", String(index + 1)));
      item.appendChild(el("span", point ? "" : "phc-underlays-muted", point ? point.map(length).join(", ") :
        picking && index === (points ? points.length : 0) ? "Pick it in SketchUp" : "Not picked"));
      list.appendChild(item);
    });
  };

  PlaceStep.prototype.paintFit = function () {
    this.summary.replaceChildren();
    // While a pick runs no fit is asked: the points it shows may be about to change.
    if (this.picking || !this.params()) return;
    if (!this.fit) {
      if (!this.problem) this.summary.appendChild(el("p", "phc-underlays-muted", "Checking the fit…"));
      return;
    }
    var scale = words.scale(this.fit), self = this;
    var line = el("p", "phc-underlays-scale" + (scale.tone === "warning" ? " is-warning" : ""));
    line.appendChild(el("span", "phc-underlays-scale-label", "Scale"));
    line.appendChild(el("span", "", scale.text));
    this.summary.appendChild(line);
    words.warnings(this.fit, small).forEach(function (text) {
      self.summary.appendChild(el("p", "phc-underlays-scale is-warning", text));
    });
  };

  return PlaceStep;
});
