/* The CAD Underlays dialog (docs/PRODUCT.md, "Bring in CAD drawings"), opened from the Zones page header and from
   Extensions > PH-Composer > CAD Underlays…. It works with no Zone in the Model.

   The list reads `list` when the dialog opens and again whenever the Model changes or a row's Show or Hide answers.
   Import drawing… asks for the file in the native picker (`files.choose`, a setup command the user approves there),
   imports it (`import`, one Undo step) and opens the Place step on it. Mark selected Group marks the root Group
   selected in SketchUp where it stands (`selection`, then `mark`). Every write here applies at once, so the list ends
   with Done.

   Each write names the revision of what it acts on: a row's write the revision the list was read at, Mark the
   revision the selection was read at, and the Place step its own. A change made meanwhile refuses it as stale
   rather than letting it act on what is no longer there.

   Escape unwinds one layer at a time: a running pick, then the Place step, then the dialog. */
PhComposerUI.define("features/underlays/underlays.dialog", ["workspace", "request", "features/underlays/point_tool",
  "features/underlays/rows.view", "features/underlays/place_step.view", "features/underlays/words.pure"],
function (ui, requests, PointTool, rowsView, PlaceStep, words) {
  "use strict";
  var PREFIX = "ph_composer.underlays.";
  var el = ui.element;
  var TITLE = "CAD underlays";
  var CHOOSING = "Choose the drawing in the window that opened…";
  var READING = "SketchUp is reading the drawing.";
  var EMPTY = "No CAD drawing is in this Model yet. Import one DXF or DWG drawing, one drawing per file.";
  var NO_SELECTION = "Select a Group of lines at the Model root in SketchUp, then Mark selected Group.";
  var GONE = "That drawing is no longer in the Model.";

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
    this.dialog = null; this.step = null; this.underlays = null; this.asked = {}; this.revision = null;
    this.readAt = null; this.listRevision = null; this.selectionRevision = null; this.basis = null;
    this.lastHeight = null; this.writing = null; this.waiting = ""; this.message = "";
  }

  UnderlaysDialog.prototype.active = function () { return Boolean(this.dialog); };

  UnderlaysDialog.prototype.open = function () {
    if (this.dialog || this.disposed) return;
    var self = this;
    this.underlays = null; this.message = ""; this.waiting = ""; this.asked = {};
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
    this.asked.list = this.reads.send(PREFIX + "list", {});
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
    ["list", "selection"].forEach(function (name) {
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
    if (this.dialog) this.paint();
  };

  UnderlaysDialog.prototype.answered = function (name, outcome) {
    if (outcome.status !== "completed") {
      this.message = outcome.message || "The underlays could not be read.";
      return;
    }
    if (name === "list") {
      this.underlays = outcome.value.underlays;
      this.listRevision = this.readAt;
      if (this.step) {
        var id = this.step.row.id;
        this.step.update(this.underlays.filter(function (row) { return row.id === id; })[0] || null,
          this.listRevision);
      }
      return;
    }
    this.markFrom(outcome.value, this.selectionRevision);
  };

  /* ---------------------------------------------------------------------------------------- import and mark */

  UnderlaysDialog.prototype.busy = function () {
    return this.files.busy() || this.edits.busy() || Boolean(this.step && this.step.busy());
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
    } else if (writing.verb === "remove") {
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
  };

  /* ------------------------------------------------------------------------------------------------- the step */

  /* `revision` is the revision `row` was read at. */
  UnderlaysDialog.prototype.openStep = function (row, fresh, revision) {
    if (!this.dialog || this.step) return;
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
    this.step = null;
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

  /* Escape and the close icon: a running pick first, then the Place step, then the dialog. */
  UnderlaysDialog.prototype.escape = function () {
    if (this.step) { this.step.escape(); this.paint(); return; }
    this.close();
  };

  UnderlaysDialog.prototype.close = function () {
    if (!this.dialog || this.busy()) return;
    if (this.tool.picking()) this.tool.stop();
    this.reads.reset(); this.viewport.reset();
    this.dialog.closeModal();
    if (this.dialog.parentNode) this.dialog.parentNode.removeChild(this.dialog);
    this.dialog = null; this.asked = {}; this.rows.renaming = null; this.rows.editorNode = null;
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
    this.step = null;
    this.reads.reset(); this.files.reset(); this.edits.reset(); this.viewport.reset(); this.tool.dispose();
    if (this.dialog) {
      this.dialog.closeModal();
      if (this.dialog.parentNode) this.dialog.parentNode.removeChild(this.dialog);
    }
    this.dialog = null; this.asked = {};
  };

  /* ------------------------------------------------------------------------------------------------- paint */

  UnderlaysDialog.prototype.paint = function () {
    if (!this.dialog) return;
    var step = this.step, busy = this.busy();
    this.title.textContent = step ? "Place " + (step.row.name || "the drawing") : TITLE;
    if (step) {
      if (this.body.firstChild !== step.root || this.body.children.length !== 1) this.body.replaceChildren(step.root);
      if (this.footer.firstChild !== step.actions) this.footer.replaceChildren(step.actions);
    } else {
      this.paintList(busy);
      if (this.footer.firstChild !== this.listActions) this.footer.replaceChildren(this.listActions);
    }
    this.progress.textContent = this.waiting;
    this.progress.hidden = !this.waiting;
    this.status.textContent = this.message;
    this.importButton.disabled = busy; this.markButton.disabled = busy || Boolean(this.asked.selection);
    this.doneButton.disabled = busy; this.dialog.closeButton.disabled = busy;
  };

  UnderlaysDialog.prototype.paintList = function (busy) {
    if (this.underlays === null) {
      this.body.replaceChildren(el("p", "phc-underlays-muted", "Reading the underlays…"));
      return;
    }
    if (!this.underlays.length) { this.body.replaceChildren(el("p", "phc-underlays-empty", EMPTY)); return; }
    this.rows.paint(this.underlays, busy);
    if (this.body.firstChild !== this.rows.root) this.body.replaceChildren(this.rows.root);
  };

  return UnderlaysDialog;
});
