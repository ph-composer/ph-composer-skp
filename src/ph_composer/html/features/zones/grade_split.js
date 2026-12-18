/* Split walls at grade (context/CONTRACTS.md, "Grade"): one form dialog, opened from the Zones page header.
 *
 * The user gives the grade as a height or as a surface they selected in SketchUp. The dialog asks for the plan when
 * it opens and 300 ms after each change, and drops an answer that arrives after a later question; each plan also
 * draws the grade line in the viewport (`grade.show`), solid where a wall will be cut and dashed on a wall left
 * whole. Nothing in the Model changes until Split walls, which is one Undo step. Cancel, the close icon and Escape
 * clear the line; so does any change to the Model, and the dialog then asks again for the new revision.
 *
 * Walls left whole are listed with their reason and Locate. Walls left out are listed with a remove icon; Leave out
 * selected walls adds the Outdoors and Ground walls selected in SketchUp. A joined wall stands for every piece it
 * names in `joins`, so Locate frames them all and a remove takes them all back.
 */
PhComposerUI.define("features/zones/grade_split", ["workspace", "request", "unit_field", "fields", "units"],
function (ui, requests, unitField, fields, units) {
  "use strict";
  var PREFIX = "ph_composer.zones.grade.";
  var WAIT_MS = 300;
  // The walls left whole and left out are read a page at a time, every page, so neither list is cut short.
  var LISTED = 500;
  var HEIGHT = fields.with(fields.LENGTH_M, { label: "Grade height", allowNegative: true });
  var NOTHING = "Every wall already matches this grade.";
  var NO_SURFACE = "Select the grade surface in SketchUp, then Use selection.";
  var NO_HEIGHT = "Type the grade height.";
  var MISSING = "The surface used last is gone or belongs to another Building Version. Select it again.";
  var WALL_BOUNDARIES = ["Outdoors", "Ground"];

  function plural(count, one, many) { return count + " " + (count === 1 ? one : many); }
  function key(reference) { return JSON.stringify([reference.zone_path, reference.entity_path]); }
  function references(row) { return row.joins || [row.reference]; }

  /* `send(type, payload)` reaches the host; `notice(message, tone, action)` shows a page notice. */
  function GradeSplit(session, send, notice) {
    var self = this;
    this.session = session; this.notice = notice;
    this.reads = requests.channel(session, send, "grade_split_read", "query.invoke");
    this.viewport = requests.channel(session, send, "grade_split_view", "view.invoke");
    this.splitting = requests.channel(session, function (type, payload) {
      send(type, Object.assign({}, payload, { expected_revision: self.revision }));
    }, "grade_split");
    this.dialog = null; this.timer = null; this.asked = {}; this.revision = null;
  }

  GradeSplit.prototype.active = function () { return Boolean(this.dialog); };

  /* Opens on `zones`, the checked Zone references (all Zones when empty), of `total` Zones in the Model. */
  GradeSplit.prototype.open = function (zones, total) {
    if (this.dialog) return;
    var self = this;
    this.zones = zones || []; this.total = total; this.revision = this.currentRevision;
    this.kind = "height"; this.height = null; this.surface = []; this.surfaceLabel = null; this.missing = false;
    this.saved = null; this.savedError = ""; this.loaded = false; this.exempt = []; this.include = []; this.plan = null;
    this.problem = ""; this.message = "";
    this.asked = {};
    this.dialog = ui.formDialog("phc-grade-split-dialog", function () { self.close(); });
    this.dialog.appendChild(ui.element("h2", "", "Split walls at grade"));
    this.dialog.appendChild(this.gradeSection());
    this.dialog.appendChild(ui.element("p", "phc-grade-split-zones",
      this.zones.length ? plural(this.zones.length, "checked Zone", "checked Zones") :
        "All " + plural(total, "Zone", "Zones")));
    this.summary = ui.element("div", "phc-grade-split-summary");
    this.summary.setAttribute("role", "status");
    this.leftWhole = ui.element("div", "phc-grade-split-list");
    this.leftOut = ui.element("div", "phc-grade-split-list");
    // The summary and both lists scroll together, so the grade above and the footer below stay in view.
    var body = ui.element("div", "phc-grade-split-body");
    body.appendChild(this.summary); body.appendChild(this.leftWhole); body.appendChild(this.leftOut);
    this.dialog.appendChild(body);
    this.status = ui.element("div", "phc-form-status");
    this.status.setAttribute("role", "alert");
    this.dialog.appendChild(this.status);
    this.cancelButton = ui.button("Cancel", function () { self.close(); });
    this.splitButton = ui.button("Split walls", function () { self.submit(); });
    this.actions = ui.actionRow(this.cancelButton, this.splitButton);
    this.dialog.appendChild(this.actions);
    document.body.appendChild(this.dialog);
    this.asked.get = this.reads.send(PREFIX + "get", {});
    this.paint();
    this.dialog.openModal();
    this.heightField.input.focus();
  };

  /* Height or Drawn surface, the height's field, and the held surface with Use selection. */
  GradeSplit.prototype.gradeSection = function () {
    var self = this, part = ui.element("fieldset", "phc-grade-split-grade");
    part.appendChild(ui.element("legend", "", "Grade"));
    var choice = ui.element("div", "phc-grade-split-kind");
    choice.setAttribute("role", "group"); choice.setAttribute("aria-label", "Grade");
    this.kindButtons = { height: ui.button("Height", function () { self.choose("height"); }),
      surface: ui.button("Drawn surface", function () { self.choose("surface"); }) };
    choice.appendChild(this.kindButtons.height); choice.appendChild(this.kindButtons.surface);
    // The kit's setting choice: the one in force reads pressed, at rest and on hover.
    this.kindButtons.height.classList.add("phc-setting-choice");
    this.kindButtons.surface.classList.add("phc-setting-choice");
    part.appendChild(choice);
    // Escape in the field puts its last value back, and the plan follows it.
    this.heightField = new unitField.UnitField({ field: HEIGHT, onCancel: function (value) {
      self.problem = ""; self.height = value; self.changed();
    } });
    this.heightField.input.addEventListener("input", function () { self.typed(); });
    this.heightRow = ui.element("label", "phc-grade-split-height");
    this.heightRow.appendChild(ui.element("span", "", "Height"));
    this.heightRow.appendChild(this.heightField.root);
    part.appendChild(this.heightRow);
    this.surfaceRow = ui.element("div", "phc-grade-split-row");
    this.surfaceName = ui.element("span", "phc-grade-split-held");
    this.surfaceRow.appendChild(this.surfaceName);
    this.surfaceRow.appendChild(ui.button("Use selection", function () {
      self.asked.selection = self.reads.send(PREFIX + "selection", {});
    }));
    part.appendChild(this.surfaceRow);
    return part;
  };

  GradeSplit.prototype.choose = function (kind) {
    if (this.kind === kind) return;
    this.kind = kind; this.loaded = true; this.problem = "";
    this.changed();
  };

  /* A height typed and read. One that does not read is no grade: the plan and the line go until it does, so
     Split walls never writes a grade other than the one shown. */
  GradeSplit.prototype.typed = function () {
    var parsed = this.heightField.input.value.trim() ? this.heightField.parse() : { ok: true, value: null };
    this.loaded = true;
    this.problem = parsed.ok ? "" : parsed.message; this.height = parsed.ok ? parsed.value : null;
    this.changed();
  };

  /* The grade and walls as the plan, the line and the split read them, or null while the grade is incomplete. */
  GradeSplit.prototype.params = function () {
    var grade = this.kind === "height" ? (this.height === null ? null : { height_m: this.height }) :
      (this.surface.length ? { surface: this.surface } : null);
    if (!grade) return null;
    var params = { grade: grade };
    if (this.zones.length) params.zones = this.zones;
    if (this.exempt.length) params.exempt = this.exempt;
    if (this.include.length) params.include = this.include;
    return params;
  };

  /* Each change waits WAIT_MS for the next before asking; the last question is the one answered. A plan still on
     its way is for the grade before the change, so it is forgotten at once. */
  GradeSplit.prototype.changed = function () {
    var self = this;
    this.plan = null; this.reading = null; this.message = ""; delete this.asked.plan;
    this.stopWaiting();
    this.paint();
    if (!this.params()) { this.viewport.send(PREFIX + "hide", {}); return; }
    this.timer = setTimeout(function () { self.timer = null; self.ask(); }, WAIT_MS);
  };

  GradeSplit.prototype.stopWaiting = function () {
    if (this.timer !== null) clearTimeout(this.timer);
    this.timer = null;
  };

  GradeSplit.prototype.ask = function () {
    var params = this.params();
    if (!params || !this.dialog) return;
    this.reading = null;
    if (!this.saved && !this.asked.get) this.asked.get = this.reads.send(PREFIX + "get", {});
    this.page(params, null);
    this.viewport.send(PREFIX + "show", params);
  };

  GradeSplit.prototype.page = function (params, cursor) {
    var asked = Object.assign({ results: ["left", "exempt"], limit: LISTED }, params);
    if (cursor) asked.cursor = cursor;
    this.asked.plan = this.reads.send(PREFIX + "plan", asked);
  };

  /* A Model change while the dialog is open reads the saved grade again and re-plans without touching the inputs. */
  GradeSplit.prototype.refresh = function (revision) {
    this.revision = revision;
    this.saved = null;
    this.savedError = "";
    this.message = "";
    this.asked.get = this.reads.send(PREFIX + "get", {});
    if (this.params()) this.changed();
  };

  /* Each snapshot: the answers asked for, the split's outcome, and a Model that moved under the open dialog. */
  GradeSplit.prototype.consume = function (state) {
    this.currentRevision = state.revision;
    this.selected(state);
    var outcome = this.splitting.consume(state);
    if (!this.dialog) return;
    if (outcome) return this.settled(outcome);
    if (state.revision !== this.revision && !this.splitting.busy()) this.refresh(state.revision);
    var answers = (state.ui && state.ui.queryResults) || {}, self = this;
    ["get", "selection", "walls", "plan"].forEach(function (name) {
      var id = self.asked[name], result = id && answers[id];
      if (!result || !self.reads.matches(result, id)) return;
      delete self.asked[name];
      self.answered(name, result.outcome);
    });
    if (this.dialog) this.paint();
  };

  GradeSplit.prototype.answered = function (name, outcome) {
    var value = outcome.value;
    if (outcome.status !== "completed") {
      if (name === "get") { this.savedError = outcome.message || "The grade could not be read."; return; }
      if (name === "plan") { this.plan = null; this.reading = null; }
      this.message = outcome.message || "The grade could not be read.";
      return;
    }
    if (name === "get") return this.restored(value);
    if (name === "selection") {
      this.kind = "surface"; this.surface = value.surface; this.surfaceLabel = value.label;
      this.missing = false; this.loaded = true;
      return this.changed();
    }
    if (name === "walls") return this.leaveOut(value.targets);
    // The summary comes with the first page; later pages add their walls, and the plan stands once all are read.
    var reading = this.reading || { summary: value.summary, walls: [] };
    reading.walls = reading.walls.concat(value.walls);
    if (value.next_cursor) { this.reading = reading; this.page(this.params(), value.next_cursor); return; }
    this.reading = null; this.plan = reading; this.message = "";
  };

  /* The grade used last fills the dialog once; a later read after a Model change refreshes `saved` alone. */
  GradeSplit.prototype.restored = function (value) {
    var grade = value.grade;
    this.saved = grade; this.savedError = "";
    if (this.loaded) return;
    this.loaded = true;
    if (grade.kind === "surface") {
      this.kind = "surface";
      this.missing = value.missing.length > 0;
      this.surface = this.missing ? [] : grade.surface_paths; this.surfaceLabel = this.missing ? null :
        value.surface_label;
    } else if (grade.kind === "height") {
      this.height = grade.height_m;
      this.heightField.setValue(grade.height_m);
    }
    this.changed();
  };

  /* The selected walls a split may leave out: Outdoors and Ground walls of the Zones it reads, each taken back from
     `include`. */
  GradeSplit.prototype.leaveOut = function (targets) {
    var self = this, added = 0, zones = this.zones.map(function (zone) { return JSON.stringify(zone.zone_path); });
    (targets || []).forEach(function (target) {
      var values = target.expected_values || {};
      if (values.face_type !== "Wall" || WALL_BOUNDARIES.indexOf(values.boundary_condition) < 0) return;
      if (zones.length && zones.indexOf(JSON.stringify(target.reference.zone_path)) < 0) return;
      var id = key(target.reference);
      self.include = self.include.filter(function (reference) { return key(reference) !== id; });
      if (self.exempt.some(function (reference) { return key(reference) === id; })) return;
      self.exempt.push(target.reference); added += 1;
    });
    if (!added) {
      this.message = "Select the Outdoors or Ground walls to leave out in SketchUp first" +
        (zones.length ? ", in the checked Zones." : ".");
      return;
    }
    this.changed();
  };

  /* A wall left out goes back in: one this dialog left out is dropped from `exempt`, one left out before is taken
     back with `include`. */
  GradeSplit.prototype.takeBack = function (row) {
    var ids = references(row).map(key);
    var before = this.exempt.length;
    this.exempt = this.exempt.filter(function (reference) { return ids.indexOf(key(reference)) < 0; });
    if (this.exempt.length === before) this.include = this.include.concat(references(row));
    this.changed();
  };

  GradeSplit.prototype.submit = function () {
    var params = this.params();
    if (!params || !this.plan || !this.plan.summary.changes || !this.saved || this.splitting.busy()) return;
    this.message = "";
    this.splitting.run(PREFIX + "split", Object.assign({ expected_grade: this.saved }, params));
    this.paint();
  };

  GradeSplit.prototype.settled = function (outcome) {
    if (outcome.status !== "completed") {
      if (this.currentRevision !== this.revision) this.refresh(this.currentRevision);
      this.message = outcome.message || "The walls were not split.";
      this.paint();
      return;
    }
    // The split saved what it left out, so the grade and Zones alone are read.
    var params = this.params(), cut = outcome.value.summary.cut, self = this;
    var ground = { grade: params.grade, zones: params.zones };
    this.close();
    this.notice((cut ? "Split " + plural(cut, "wall", "walls") : "Walls set") + ".", "success",
      { label: "Select Ground walls", run: function () {
        self.selecting = self.viewport.send(PREFIX + "select_ground", ground);
      } });
  };

  /* Select Ground walls answered; the panel says a refusal. */
  GradeSplit.prototype.selected = function (state) {
    var id = this.selecting, result = id && state.ui && state.ui.viewResults && state.ui.viewResults[id];
    if (!result || !this.viewport.matches(result, id)) return;
    this.selecting = null;
    var value = result.outcome.status === "completed" && result.outcome.value;
    if (!value) return;
    var notSelected = value.not_selected || 0, unresolved = value.unresolved || 0;
    var total = value.selected + notSelected + unresolved;
    if (!total) {
      this.notice("There are no Ground walls in these Zones.", "warning");
    } else if (notSelected && unresolved) {
      this.notice("Selected " + value.selected + " of " + plural(total, "Ground wall", "Ground walls") + ". " +
        notSelected + (notSelected === 1 ? " is" : " are") + " outside the Group open for editing, and " +
        unresolved + " could not be resolved (duplicate Face or Zone id).", "warning");
    } else if (notSelected) {
      this.notice("Selected " + value.selected + " of " + plural(total, "Ground wall", "Ground walls") +
        ". SketchUp selects only in the Group open for editing.", "warning");
    } else if (unresolved) {
      this.notice("Selected " + value.selected + " of " + plural(total, "Ground wall", "Ground walls") + ". " +
        unresolved + " could not be resolved (duplicate Face or Zone id).", "warning");
    }
  };

  /* Cancel, the close icon and Escape: nothing is written, and the line goes. */
  GradeSplit.prototype.close = function () {
    // A split on its way is answered in this dialog; Escape waits for it as Cancel and the close icon do.
    if (!this.dialog || this.splitting.busy()) return;
    this.stopWaiting();
    this.reads.reset();
    this.viewport.send(PREFIX + "hide", {});
    this.heightField.dispose();
    this.dialog.closeModal();
    if (this.dialog.parentNode) this.dialog.parentNode.removeChild(this.dialog);
    this.dialog = null; this.asked = {};
  };

  /* The panel left this Model: forget every question and the dialog with them. */
  GradeSplit.prototype.dispose = function () {
    this.stopWaiting();
    this.reads.reset(); this.viewport.reset(); this.splitting.reset();
    if (this.dialog) {
      this.heightField.dispose();
      this.dialog.closeModal();
      if (this.dialog.parentNode) this.dialog.parentNode.removeChild(this.dialog);
    }
    this.dialog = null; this.asked = {};
  };

  /* ------------------------------------------------------------------------------------------------- paint */

  GradeSplit.prototype.paint = function () {
    var self = this, surface = this.kind === "surface";
    ["height", "surface"].forEach(function (kind) {
      self.kindButtons[kind].setAttribute("aria-pressed", String(self.kind === kind));
    });
    this.heightRow.hidden = surface;
    this.surfaceRow.hidden = !surface;
    this.surfaceName.textContent = this.surfaceLabel || (this.missing ? MISSING : "Nothing selected");
    this.paintSummary();
    this.paintLists();
    this.status.textContent = this.problem || this.message || this.savedError;
    var pending = this.splitting.busy(), changes = this.plan ? this.plan.summary.changes : 0;
    this.splitButton.disabled = pending || !changes || !this.saved;
    this.cancelButton.disabled = pending; this.dialog.closeButton.disabled = pending;
    var reason = this.actions.querySelector(".phc-blocked-reason-anchor");
    if (reason) reason.parentNode.removeChild(reason);
    if (this.plan && !changes) this.actions.insertBefore(ui.reasonButton("Split walls", NOTHING), this.splitButton);
  };

  GradeSplit.prototype.paintSummary = function () {
    var lines = [], plan = this.plan, self = this;
    this.summary.replaceChildren();
    if (!this.params()) {
      this.summary.appendChild(ui.element("p", "", this.kind === "surface" ? NO_SURFACE : NO_HEIGHT));
      return;
    }
    if (!plan) { this.summary.appendChild(ui.element("p", "phc-grade-split-waiting", "Reading the walls…")); return; }
    var counts = plan.summary;
    if (!counts.changes) lines.push(NOTHING);
    else {
      lines.push(plural(counts.cut, "wall", "walls") + " will be cut. " +
        counts.ground + " " + (counts.ground === 1 ? "is" : "are") + " wholly Ground. " +
        counts.outdoors + " " + (counts.outdoors === 1 ? "is" : "are") + " wholly Outdoors. " +
        counts.boundary_changes + " change boundary.");
    }
    lines.push("Ground wall area " + units.format(counts.ground_wall_area_m2, fields.AREA_M2,
      units.profile(fields.AREA_M2)) + ".");
    lines.forEach(function (line) { self.summary.appendChild(ui.element("p", "", line)); });
    if (counts.floors_below_total) {
      var floors = ui.element("p", "phc-grade-split-floors",
        plural(counts.floors_below_total, "Floor is", "Floors are") + " below grade and Outdoors. ");
      floors.appendChild(ui.button("Locate", function () { self.locate(counts.floors_below); }));
      this.summary.appendChild(floors);
    }
  };

  GradeSplit.prototype.paintLists = function () {
    var self = this, rows = (this.plan && this.plan.walls) || [];
    this.leftWhole.replaceChildren();
    this.leftOut.replaceChildren();
    var whole = rows.filter(function (row) { return row.result === "left"; });
    if (whole.length) {
      this.leftWhole.appendChild(ui.element("h3", "", "Left whole"));
      var list = ui.element("ul", "phc-grade-split-rows");
      whole.forEach(function (row) {
        var item = ui.element("li", "phc-grade-split-item");
        item.appendChild(ui.element("span", "phc-grade-split-zone", row.zone_name));
        item.appendChild(ui.element("span", "phc-grade-split-reason", row.reason.message));
        item.appendChild(ui.iconButton("Locate", "locate", function () { self.locate(references(row)); }));
        list.appendChild(item);
      });
      this.leftWhole.appendChild(list);
    }
    var out = rows.filter(function (row) { return row.result === "exempt"; });
    this.leftOut.appendChild(ui.element("h3", "", "Left out"));
    if (out.length) {
      var outList = ui.element("ul", "phc-grade-split-rows");
      out.forEach(function (row) {
        var item = ui.element("li", "phc-grade-split-item");
        item.appendChild(ui.element("span", "phc-grade-split-zone", row.zone_name));
        item.appendChild(ui.iconButton("Locate", "locate", function () { self.locate(references(row)); }));
        item.appendChild(ui.iconButton("Take back " + row.zone_name + " wall", "clear",
          function () { self.takeBack(row); }));
        outList.appendChild(item);
      });
      this.leftOut.appendChild(outList);
    }
    this.leftOut.appendChild(ui.button("Leave out selected walls", function () {
      self.asked.walls = self.reads.send("ph_composer.zones.faces.selection", {});
    }));
  };

  GradeSplit.prototype.locate = function (faces) {
    this.viewport.send("ph_composer.zones.faces.locate", { faces: faces });
  };

  return GradeSplit;
});
