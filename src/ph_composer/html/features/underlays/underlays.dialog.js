/* The CAD Underlays dialog (docs/PRODUCT.md, "Bring in CAD drawings"), opened from the Zones page header and from
   Extensions > PH-Composer > CAD Underlays…. It works with no Zone in the Model.

   The list reads `all`, every underlay in one answer, when the dialog opens and again whenever the Model changes or a
   row's Show or Hide answers.
   Import drawing… asks for the file in the native picker (`files.choose`, a setup command the user approves there),
   imports it (`import`, one Undo step) and opens the Place step on it. Mark selected Group marks the root Group
   selected in SketchUp where it stands (`selection`, then `mark`). Every write here applies at once, so the list ends
   with Done. The Place step of a drawing not yet placed leads to the Split step, for a sheet that holds several
   views; its Cancel comes back to the Place step.

   Each write names the revision of what it acts on: a row's write the revision the list was read at, Mark the
   revision the selection was read at, and the Place step its own. A change made meanwhile refuses it as stale
   rather than letting it act on what is no longer there.

   The Grid tab holds the project's grid lines and height lines (`grid.get`, and `grid.update` for each add, edit
   and remove, one Undo step each) and Check drawings (`grid.check`), whose worst result joins each drawing's row
   until the drawing or the grid changes: a drawing's check holds while its kind, its fit and its drawing state (its
   Group's actual placement and any change made outside PH-Composer) are the ones it was checked at and the grid
   is the one it was checked against. A grid that cannot be read drops the last check and offers Read again.
   Locate on a checked line that still holds draws it and the run found (`grid.locate`); closing the dialog and a
   dispose clear it (`grid.clear_locate`), so nothing is left in the viewport. Only the tab shown is painted.

   Escape unwinds one layer at a time: a running pick, then the Split step, then the Place step or the grid step,
   then the dialog. */
PhComposerUI.define("features/underlays/underlays.dialog", ["workspace", "request", "subtabs", "fields", "units",
  "features/underlays/point_tool", "features/underlays/rows.view", "features/underlays/place_step.view",
  "features/underlays/split_step.view", "features/underlays/grid.view", "features/underlays/grid_step.view",
  "features/underlays/grid.pure", "features/underlays/words.pure"],
function (ui, requests, Subtabs, fields, units, PointTool, rowsView, PlaceStep, splitView, gridView, GridStep, gridData,
  words) {
  "use strict";
  var PREFIX = "ph_composer.underlays.";
  var el = ui.element;
  var TITLE = "CAD underlays";
  var CHOOSING = "Choose the drawing in the window that opened…";
  var READING = "SketchUp is reading the drawing.";
  var EMPTY = "No CAD drawing is in this Model yet. Import a DXF or DWG drawing. A sheet with " +
    "several views can be split once it is in.";
  var NO_SELECTION = "Select a Group of lines at the Model root in SketchUp, then Mark selected Group.";
  var GONE = "That drawing is no longer in the Model.";
  var NO_GRID = "Add a grid line or a height line first.";
  var NO_PLACED = "Place a drawing first. Only placed drawings are checked.";

  /* An offset of a millimetre or two, in millimetres or inches. */
  function small(value) { return units.format(value, fields.WIDTH_M_AS_MM, units.profile(fields.WIDTH_M_AS_MM)); }

  /* `send(type, payload)` reaches the host; `notice(message, tone)` shows a page notice. */
  function UnderlaysDialog(session, send, notice) {
    var self = this;
    this.session = session; this.send = send; this.notice = notice;
    this.reads = requests.channel(session, send, "underlays_read", "query.invoke");
    this.files = requests.channel(session, send, "underlays_file", "setup.invoke");
    this.edits = requests.channel(session, function (type, payload) {
      send(type, Object.assign({}, payload, { expected_revision: self.basis }));
    }, "underlays_edit");
    this.viewport = requests.channel(session, send, "underlays_view", "view.invoke");
    this.tool = new PointTool(session, send, function (message) { self.say(message); });
    this.rows = new rowsView.Rows({
      visible: function (row, shown) { self.look("set_visible", { id: row.id, visible: shown }); },
      locate: function (row) { self.look("locate", { id: row.id }); },
      place: function (row) { self.openStep(row, false, self.listRevision); },
      rename: function (row, name) { self.write("rename", { id: row.id, name: name }, row, self.listRevision); },
      remove: function (row, trigger) { self.confirmRemove(row, trigger); },
      repaint: function () { self.paint(); }
    });
    this.gridView = new gridView.GridView({
      add: function (kind) { self.openGridStep(kind, null); },
      edit: function (kind, index) { self.openGridStep(kind, index); },
      remove: function (kind, index) { self.removeGridLine(kind, index); },
      check: function () { self.check(); },
      locate: function (row, entry) { self.locateLine(row, entry); },
      retry: function () { self.readList(); self.paint(); }
    });
    this.page = { tab: "drawings" };
    this.grid = null; this.gridRevision = null; this.gridFailed = ""; this.checked = null; this.checking = false;
    this.located = false;
    this.gridStep = null;
    this.dialog = null; this.step = null; this.splitStep = null;
    this.underlays = null; this.asked = {}; this.revision = null;
    this.readAt = null; this.listRevision = null; this.selectionRevision = null; this.basis = null;
    this.lastHeight = null; this.writing = null; this.waiting = ""; this.message = "";
  }

  UnderlaysDialog.prototype.active = function () { return Boolean(this.dialog); };

  UnderlaysDialog.prototype.open = function () {
    if (this.dialog || this.disposed) return;
    var self = this;
    this.underlays = null; this.grid = null; this.gridFailed = ""; this.message = ""; this.waiting = "";
    this.asked = {};
    this.checking = false;
    this.dialog = ui.formDialog("phc-underlays-dialog", function () { self.escape(); });
    this.title = el("h2", "", TITLE);
    this.body = el("div", "phc-underlays-body");
    this.progress = el("p", "phc-underlays-progress");
    this.progress.setAttribute("role", "status");
    this.status = el("div", "phc-form-status");
    this.status.setAttribute("role", "alert");
    this.markButton = ui.button("Mark selected Group", function () { self.markSelected(); });
    ui.tooltip(this.markButton, "Mark a root Group of lines selected in SketchUp as an underlay where it stands");
    this.importButton = ui.button("Import drawing…", function () { self.importDrawing(); });
    this.importButton.classList.add("primary");
    this.doneButton = ui.button("Done", function () { self.close(); });
    this.listActions = el("div", "phc-dialog-actions phc-underlays-actions");
    this.listActions.appendChild(this.markButton); this.listActions.appendChild(this.importButton);
    this.listActions.appendChild(this.doneButton);
    this.gridDoneButton = ui.button("Done", function () { self.close(); });
    this.gridActions = el("div", "phc-dialog-actions phc-underlays-actions");
    this.gridActions.appendChild(this.gridDoneButton);
    // Drawings and the grid are peer jobs: one shown at a time, under the dialog's own subtabs.
    this.drawingsSurface = el("div", "phc-underlays-surface");
    this.gridSurface = el("div", "phc-underlays-surface");
    this.gridSurface.appendChild(this.gridView.root);
    this.tabs = new Subtabs({ label: "CAD underlays", state: this.page, stateKey: "tab", tabs: [
      { id: "drawings", label: "Drawings", surface: this.drawingsSurface },
      { id: "grid", label: "Grid", surface: this.gridSurface }], changed: function () { self.paint(); } });
    this.listView = el("div", "phc-underlays-list");
    [this.tabs.root, this.drawingsSurface, this.gridSurface].forEach(function (node) {
      self.listView.appendChild(node);
    });
    this.footer = el("div", "phc-underlays-footer");
    [this.title, this.body, this.progress, this.status, this.footer].forEach(function (node) {
      self.dialog.appendChild(node);
    });
    document.body.appendChild(this.dialog);
    this.readList();
    this.paint();
    this.dialog.openModal();
    this.importButton.focus();
  };

  UnderlaysDialog.prototype.readList = function () {
    this.readAt = this.revision;
    this.asked.list = this.reads.send(PREFIX + "all", {});
    this.asked.grid = this.reads.send(PREFIX + "grid.get", {});
    this.gridFailed = "";
  };

  UnderlaysDialog.prototype.say = function (message) {
    this.message = message || "";
    if (this.dialog) this.paint();
  };

  /* Each snapshot: the tool's points, the answers asked for, a write settled, and a Model that moved. */
  UnderlaysDialog.prototype.consume = function (state) {
    this.revision = state.revision;
    this.tool.consume(state);
    if (!this.dialog) return;
    if (this.readAt !== state.revision) this.readList();
    var answers = (state.ui && state.ui.queryResults) || {}, self = this;
    ["list", "selection", "grid", "check"].forEach(function (name) {
      var id = self.asked[name], result = id && answers[id];
      if (!result || !self.reads.matches(result, id)) return;
      delete self.asked[name];
      self.answered(name, result.outcome);
    });
    var chosen = this.files.consume(state);
    if (chosen) this.chosen(chosen);
    var written = this.edits.consume(state);
    if (written) this.settled(written);
    var looked = this.viewport.consume(state);
    if (looked) this.looked(looked);
    if (this.step) this.step.consume(state);
    else if (this.splitStep) this.splitStep.consume(state);
    if (this.gridStep) {
      this.gridStep.consume(state);
      // A grid read that landed while the step's Save was on its way: once that is answered, the step saves
      // against it, so a Save refused as stale can be tried again.
      if (this.gridStep && !this.gridStep.busy() && this.grid && this.gridStep.revision !== this.gridRevision) {
        this.gridStep.update(this.grid, this.gridRevision);
      }
    }
    if (this.dialog) this.paint();
  };

  UnderlaysDialog.prototype.answered = function (name, outcome) {
    if (name === "check") this.checking = false;
    if (outcome.status !== "completed") {
      // Nothing can be added to a grid that cannot be read, and the last check may no longer hold: the Grid tab
      // says why in place of the grid, with Read again.
      if (name === "grid") {
        // An open grid step would save over a grid that cannot be read: it closes, keeping nothing.
        if (this.gridStep && !this.gridStep.edits.busy()) this.gridStep.leave({});
        this.grid = null; this.checked = null;
        this.gridFailed = outcome.message || "The grid could not be read.";
        return;
      }
      if (name === "check") this.checked = null;
      this.message = outcome.message || (name === "check" ? "The drawings could not be checked." :
        "The underlays could not be read.");
      return;
    }
    if (name === "grid") {
      this.grid = outcome.value;
      this.gridRevision = this.readAt;
      if (this.gridStep) this.gridStep.update(this.grid, this.gridRevision);
      return;
    }
    if (name === "check") { this.checked = outcome.value; return; }
    if (name === "list") {
      this.underlays = outcome.value.underlays;
      this.listRevision = this.readAt;
      var placing = this.step || this.splitStep;
      if (placing) {
        var id = placing.row.id;
        placing.update(this.underlays.filter(function (row) { return row.id === id; })[0] || null,
          this.listRevision);
      }
      return;
    }
    this.markFrom(outcome.value, this.selectionRevision);
  };

  /* ---------------------------------------------------------------------------------------- import and mark */

  UnderlaysDialog.prototype.busy = function () {
    return this.files.busy() || this.edits.busy() || Boolean(this.step && this.step.busy()) ||
      Boolean(this.splitStep && this.splitStep.busy()) || Boolean(this.gridStep && this.gridStep.busy());
  };

  UnderlaysDialog.prototype.importDrawing = function () {
    if (this.busy()) return;
    this.message = ""; this.waiting = CHOOSING;
    this.files.run(PREFIX + "files.choose", {});
    this.paint();
  };

  /* The picker answered: a cancelled picker says nothing; a chosen file is imported at once. */
  UnderlaysDialog.prototype.chosen = function (outcome) {
    this.waiting = "";
    if (outcome.status === "cancelled") return;
    if (outcome.status !== "completed") { this.message = outcome.message || "That file cannot be imported."; return; }
    this.waiting = READING;
    this.write("import", { file_id: outcome.value.file_id }, null, this.revision);
  };

  UnderlaysDialog.prototype.markSelected = function () {
    if (this.busy() || this.asked.selection) return;
    this.message = "";
    this.selectionRevision = this.revision;
    this.asked.selection = this.reads.send(PREFIX + "selection", {});
  };

  /* Marks the one root Group selected that `mark` takes, against the revision the selection was read at, or says
     why none is marked. */
  UnderlaysDialog.prototype.markFrom = function (value, revision) {
    var groups = value.groups || [], markable = groups.filter(function (group) { return group.markable; });
    if (!groups.length) { this.message = NO_SELECTION; return; }
    if (value.group_total > 1 || groups.length > 1) {
      this.message = "Select one Group, then Mark selected Group.";
      return;
    }
    if (!markable.length) { this.message = groups[0].message || "That Group cannot be marked as an underlay."; return; }
    this.write("mark", { entity_path: markable[0].entity_path }, { name: markable[0].name }, revision);
  };

  /* ------------------------------------------------------------------------------------------------- writes */

  /* `revision` is the revision of what the write acts on. */
  UnderlaysDialog.prototype.write = function (verb, params, row, revision) {
    if (this.busy()) return;
    this.message = "";
    if (verb !== "import") this.waiting = "";
    this.writing = { verb: verb, row: row };
    this.basis = revision;
    this.edits.run(PREFIX + verb, params);
    this.paint();
  };

  UnderlaysDialog.prototype.settled = function (outcome) {
    var writing = this.writing || {}, value = outcome.value || {};
    this.writing = null; this.waiting = "";
    if (outcome.status !== "completed") {
      this.message = writing.verb === "import" ? words.importFailure(outcome) :
        outcome.message || "Nothing was changed.";
      return;
    }
    this.readList();
    if (writing.verb === "import") {
      this.openStep({ id: value.id, name: value.name, file_name: value.file_name, kind: "plan", placed: false,
        fit: null, placement: null, readable: true, shown: true }, true, this.revision);
    } else if (writing.verb === "mark") {
      this.notice("Marked " + value.name + " as an underlay.", "success");
    } else if (writing.verb === "remove" || writing.verb === "grid.update") {
      this.notice("Removed " + writing.row.name + ".", "success");
    }
  };

  /* Remove asks first, naming what goes: the drawing's Group and its own tag. One Undo step puts both back. */
  UnderlaysDialog.prototype.confirmRemove = function (row, trigger) {
    if (this.busy() || this.confirming) return;
    var self = this, dialog = ui.formDialog("phc-confirm-dialog", close);
    this.confirming = dialog;
    function close() {
      if (self.confirming === dialog) self.confirming = null;
      dialog.closeModal(); if (dialog.parentNode) dialog.parentNode.removeChild(dialog);
      if (trigger && trigger.isConnected && trigger.focus) trigger.focus({ preventScroll: true });
    }
    dialog.appendChild(el("h2", "", "Remove " + row.name + "?"));
    dialog.appendChild(el("p", "", "The drawing and its tag " + (row.tag_name ? row.tag_name + " " : "") +
      "go from the Model, in one Undo step. The file it came from is not touched."));
    var cancel = ui.button("Cancel", close);
    var revision = this.listRevision;
    var remove = ui.button("Remove", function () { close(); self.write("remove", { id: row.id }, row, revision); });
    dialog.appendChild(ui.actionRow(cancel, remove, true));
    document.body.appendChild(dialog); dialog.openModal(); cancel.focus({ preventScroll: true });
  };

  UnderlaysDialog.prototype.look = function (command, params) {
    if (this.viewport.busy()) return;
    this.message = "";
    this.looking = command;
    this.viewport.run(PREFIX + command, params);
  };

  /* Show and Hide change a tag, not the Model's revision, so the list is read again for them. */
  UnderlaysDialog.prototype.looked = function (outcome) {
    var command = this.looking;
    this.looking = null;
    if (outcome.status !== "completed") { this.message = outcome.message || "That did not work."; return; }
    if (command === "set_visible") this.readList();
    if (command === "grid.locate") this.located = true;
  };

  /* ------------------------------------------------------------------------------------------------- the grid */

  /* Why Check drawings is unavailable, or "". */
  UnderlaysDialog.prototype.checkBlocked = function () {
    if (this.gridFailed) return "Read the grid again first.";
    if (!this.grid || this.underlays === null) return "";
    if (!this.grid.lines.length && !this.grid.heights.length) return NO_GRID;
    if (!this.underlays.some(function (row) { return row.placed; })) return NO_PLACED;
    return "";
  };

  UnderlaysDialog.prototype.check = function () {
    if (this.busy() || this.checking || !this.grid || this.checkBlocked()) return;
    this.message = ""; this.checking = true;
    this.asked.check = this.reads.send(PREFIX + "grid.check", {});
    this.paint();
  };

  /* Whether a drawing's last check still holds against the list and the grid as read now. */
  UnderlaysDialog.prototype.current = function (entry) {
    var row = (this.underlays || []).filter(function (other) { return other.id === entry.id; })[0];
    return gridData.current(entry, row, this.grid, this.checked && this.checked.grid);
  };

  /* What each drawing's row says of the last check, by id. */
  UnderlaysDialog.prototype.rowResults = function () {
    var self = this, results = {};
    (this.checked ? this.checked.underlays : []).forEach(function (entry) {
      var said = words.gridResult(entry, self.current(entry), small);
      if (said) results[entry.id] = said;
    });
    return results;
  };

  /* Only a line of a check that still holds is drawn: a stale one may show where nothing now is. */
  UnderlaysDialog.prototype.locateLine = function (row, entry) {
    var held = this.checked && this.checked.underlays.indexOf(entry) !== -1 && this.current(entry);
    if (!held || !row.line_m) return;
    this.look("grid.locate", row.run_m ? { line_m: row.line_m, run_m: row.run_m } : { line_m: row.line_m });
  };

  /* Takes away what the last Locate drew. The host also clears it on any selection or Model change. */
  UnderlaysDialog.prototype.clearLocate = function () {
    if (!this.located && this.looking !== "grid.locate") return;
    this.located = false;
    this.viewport.send(PREFIX + "grid.clear_locate", {});
  };

  /* Removing a line applies at once, in one Undo step, against the grid as read. */
  UnderlaysDialog.prototype.removeGridLine = function (kind, index) {
    if (!this.grid || this.busy()) return;
    var row = this.grid[kind][index];
    this.write("grid.update", { grid: gridData.removed(this.grid, kind, index), expected_grid: this.grid },
      { name: words.lineName(kind === "lines" ? "grid" : "height", row.label) }, this.gridRevision);
  };

  UnderlaysDialog.prototype.openGridStep = function (kind, index) {
    if (!this.dialog || this.step || this.splitStep || this.gridStep || !this.grid || this.busy()) return;
    var self = this;
    this.message = "";
    this.gridStep = new GridStep(kind, index, { session: this.session, send: this.send, tool: this.tool,
      grid: this.grid, revision: this.gridRevision, seen: this.revision,
      left: function (result) { self.gridStepLeft(result); } });
    this.paint();
    if (this.gridStep.focusTarget) this.gridStep.focusTarget.focus();
  };

  UnderlaysDialog.prototype.gridStepLeft = function (result) {
    this.gridStep = null;
    if (result.saved) this.notice("Saved " + result.name + ".", "success");
    else if (result.message) this.message = result.message;
    if (!this.dialog) return;
    this.readList();
    this.paint();
    this.gridView.addLine.focus();
  };

  /* ------------------------------------------------------------------------------------------------- the step */

  /* `revision` is the revision `row` was read at. */
  UnderlaysDialog.prototype.openStep = function (row, fresh, revision) {
    if (!this.dialog || this.step || this.splitStep) return;
    var self = this, rows = this.underlays || [];
    var placed = rows.filter(function (other) { return other.placed && other.id !== row.id; });
    var plans = placed.filter(function (other) { return other.kind === "plan"; });
    // The height last typed, or else the last placed plan's: a floor height, which an elevation's need not be.
    var height = this.lastHeight;
    if (height === null && plans.length) height = (plans[plans.length - 1].placement || {}).height_m;
    this.message = "";
    if (this.rows.editing()) this.rows.stopRename();
    this.step = new PlaceStep(row, fresh, {
      session: this.session, send: this.send, tool: this.tool,
      revision: revision,
      // The first drawing of a project is usually typed and the rest matched to it.
      where: placed.length ? "match" : "type",
      lastHeight: typeof height === "number" ? height : null,
      heightTyped: function (value) { self.lastHeight = value; },
      left: function (result) { self.stepLeft(result); }
    });
    this.paint();
    if (this.step.focusTarget) this.step.focusTarget.focus();
  };

  UnderlaysDialog.prototype.stepLeft = function (result) {
    var step = this.step;
    this.step = null;
    if (result.split) { this.openSplit(step.row, step.fresh, step.revision); return; }
    if (result.placed) {
      if (typeof result.height_m === "number") this.lastHeight = result.height_m;
      this.notice("Placed " + result.name + ".", "success");
    } else if (result.removed) {
      this.notice("Removed " + result.name + ".", "success");
    } else if (result.kept) {
      this.message = result.message;
    } else if (result.gone) {
      this.message = GONE;
    }
    if (!this.dialog) return;
    this.readList();
    this.paint();
    this.importButton.focus();
  };

  /* `fresh` is the Place step's own: whether its Cancel import removes the drawing, which Cancel here comes back to. */
  UnderlaysDialog.prototype.openSplit = function (row, fresh, revision) {
    if (!this.dialog || this.splitStep) return;
    var self = this;
    this.message = "";
    this.splitStep = new splitView.SplitStep(row, { session: this.session, send: this.send, tool: this.tool,
      revision: revision, left: function (result) { self.splitLeft(result, fresh); } });
    this.paint();
    this.splitStep.focusTarget.focus();
  };

  UnderlaysDialog.prototype.splitLeft = function (result, fresh) {
    var step = this.splitStep;
    this.splitStep = null;
    if (!this.dialog) return;
    if (!result.split && !result.gone) {
      this.openStep(step.row, fresh && !step.row.placed, step.revision);
      return;
    }
    if (result.gone) this.message = GONE;
    else {
      this.notice("Split " + result.name + " into " + splitView.views(result.views) + "." + (result.edges_left ?
        " Not in any view: " + splitView.lines(result.edges_left) + "." : ""), "success");
    }
    this.readList();
    this.paint();
    this.importButton.focus();
  };

  /* Escape and the close icon: a running pick first, then the step shown, then the dialog. */
  UnderlaysDialog.prototype.escape = function () {
    if (this.splitStep) { this.splitStep.escape(); this.paint(); return; }
    if (this.step) { this.step.escape(); this.paint(); return; }
    if (this.gridStep) { this.gridStep.escape(); this.paint(); return; }
    this.close();
  };

  UnderlaysDialog.prototype.close = function () {
    if (!this.dialog || this.busy()) return;
    if (this.tool.picking()) this.tool.stop();
    this.reads.reset(); this.viewport.reset();
    this.clearLocate();
    this.tabs.dispose();
    this.dialog.closeModal();
    if (this.dialog.parentNode) this.dialog.parentNode.removeChild(this.dialog);
    this.dialog = null; this.asked = {}; this.rows.renaming = null; this.rows.editorNode = null;
    this.checking = false;
  };

  /* The panel left this Model: forget every question, the step and the dialog. The drawing being placed stays as it
     is, listed as Not placed. */
  UnderlaysDialog.prototype.dispose = function () {
    this.disposed = true;
    if (this.confirming) {
      this.confirming.closeModal();
      if (this.confirming.parentNode) this.confirming.parentNode.removeChild(this.confirming);
      this.confirming = null;
    }
    if (this.step) this.step.dispose();
    if (this.splitStep) this.splitStep.dispose();
    if (this.gridStep) this.gridStep.dispose();
    this.step = null; this.splitStep = null; this.gridStep = null;
    this.reads.reset(); this.files.reset(); this.edits.reset(); this.viewport.reset(); this.tool.dispose();
    this.clearLocate();
    if (this.dialog) {
      this.tabs.dispose();
      this.dialog.closeModal();
      if (this.dialog.parentNode) this.dialog.parentNode.removeChild(this.dialog);
    }
    this.dialog = null; this.asked = {};
  };

  /* ------------------------------------------------------------------------------------------------- paint */

  UnderlaysDialog.prototype.paint = function () {
    if (!this.dialog) return;
    var step = this.step || this.splitStep || this.gridStep, busy = this.busy();
    this.title.textContent = this.step ? "Place " + (this.step.row.name || "the drawing") :
      step ? step.title() : TITLE;
    if (step) {
      if (this.body.firstChild !== step.root || this.body.children.length !== 1) this.body.replaceChildren(step.root);
      if (this.footer.firstChild !== step.actions) this.footer.replaceChildren(step.actions);
    } else {
      // Only the tab shown is painted; Subtabs' `changed` paints the other as it is shown.
      if (this.tabs.active === "grid") {
        this.gridView.paint({ grid: this.grid, failed: this.gridFailed, checked: this.checked,
          current: this.current.bind(this), busy: busy, checking: this.checking, blocked: this.checkBlocked() });
      } else this.paintList(busy);
      if (this.body.firstChild !== this.listView || this.body.children.length !== 1) {
        this.body.replaceChildren(this.listView);
      }
      var actions = this.tabs.active === "grid" ? this.gridActions : this.listActions;
      if (this.footer.firstChild !== actions) this.footer.replaceChildren(actions);
    }
    this.progress.textContent = this.waiting;
    this.progress.hidden = !this.waiting;
    this.status.textContent = this.message;
    this.importButton.disabled = busy; this.markButton.disabled = busy || Boolean(this.asked.selection);
    this.doneButton.disabled = busy; this.gridDoneButton.disabled = busy; this.dialog.closeButton.disabled = busy;
  };

  UnderlaysDialog.prototype.paintList = function (busy) {
    var surface = this.drawingsSurface;
    if (this.underlays === null) {
      surface.replaceChildren(el("p", "phc-underlays-muted", "Reading the underlays…"));
      return;
    }
    if (!this.underlays.length) { surface.replaceChildren(el("p", "phc-underlays-empty", EMPTY)); return; }
    this.rows.paint(this.underlays, busy, this.rowResults());
    if (surface.firstChild !== this.rows.root) surface.replaceChildren(this.rows.root);
  };

  return UnderlaysDialog;
});
