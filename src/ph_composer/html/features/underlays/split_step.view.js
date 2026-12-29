/* The Split step of the CAD Underlays dialog (docs/PRODUCT.md, "Bring in CAD drawings"): a sheet that holds several
   views, each picked by two opposite corners in SketchUp and named, then replaced by an underlay a view through
   `split`, one Undo step.

   Each view's box is asked about once with `edges.list`, whose box_m takes the lines `split` will, so its row says
   how many lines the view holds before anything is written. The boxes are in the drawing's own coordinates, so
   moving the sheet meanwhile leaves them right. A change to the Model asks for no new count: each one reads the whole
   sheet, and `split` checks every view against the sheet as it then is.

   Split writes against the revision the step last read the sheet at, and waits when another caller has placed the
   sheet meanwhile, since the views would lose that placement. Cancel and Escape write nothing and go back to the
   Place step. */
PhComposerUI.define("features/underlays/split_step.view", ["workspace", "request"], function (ui, requests) {
  "use strict";
  var PREFIX = "ph_composer.underlays.";
  var el = ui.element;
  var HINT = "Pick two opposite corners round each view. A view takes every line with an end inside. Lines outside " +
    "every view are removed.";
  // What `split` takes in one call.
  var MOST = 50;

  function lines(count) { return count === 1 ? "1 line" : count + " lines"; }
  function views(count) { return count === 1 ? "1 view" : count + " views"; }

  /* `row` is the sheet as `list` reads it. `options`: { session, send, tool, revision, left(result) }, where
     `revision` is the revision `row` was read at. `left` hears how the step ended:
     { split, name, views, edges_left } | { gone } | {} for Cancel and Escape. */
  function SplitStep(row, options) {
    var self = this;
    this.row = row; this.options = options; this.tool = options.tool; this.revision = options.revision;
    this.views = []; this.named = 0; this.picking = false; this.message = ""; this.deferred = null;
    this.reads = requests.channel(options.session, options.send, "underlay_split_read", "query.invoke");
    this.edits = requests.channel(options.session, function (type, payload) {
      options.send(type, Object.assign({}, payload, { expected_revision: self.revision }));
    }, "underlay_split");
    this.build();
    this.paint();
    this.focusTarget = this.pickButton;
  }

  SplitStep.prototype.title = function () { return "Split " + (this.row.name || "the drawing"); };

  SplitStep.prototype.build = function () {
    var self = this;
    this.root = el("div", "phc-underlays-step");
    this.root.appendChild(el("p", "phc-underlays-hint", HINT));
    this.list = el("ol", "phc-underlays-rows phc-underlays-views");
    this.list.setAttribute("aria-label", "Views");
    this.root.appendChild(this.list);
    this.pickButton = ui.button("Pick a view", function () { self.pick(); });
    this.pickButton.classList.add("phc-underlays-pick");
    this.root.appendChild(this.pickButton);
    this.status = el("div", "phc-form-status");
    this.status.setAttribute("role", "alert");
    this.root.appendChild(this.status);
    this.cancelButton = ui.button("Cancel", function () { self.cancel(); });
    this.splitButton = ui.button("Split", function () { self.split(); });
    this.actions = ui.actionRow(this.cancelButton, this.splitButton);
  };

  SplitStep.prototype.pick = function () {
    if (this.tool.picking()) { this.tool.stop(); this.picking = false; this.paint(); return; }
    if (!this.tool.start("corners", this.row.id)) return;
    this.picking = true; this.message = "";
    this.paint();
  };

  /* A picked box is a view under the next free name, ready to be typed over. */
  SplitStep.prototype.add = function (box) {
    var self = this, view = { box: box, count: null, problem: "" };
    this.named += 1;
    view.node = el("li", "phc-underlays-row phc-underlays-view");
    view.input = el("input");
    view.input.value = "View " + this.named;
    view.input.setAttribute("type", "text"); view.input.setAttribute("autocomplete", "off");
    view.input.setAttribute("maxlength", "200");
    view.input.addEventListener("input", function () { self.message = ""; self.paint(); });
    view.said = el("span", "phc-underlays-view-lines");
    view.said.setAttribute("role", "status");
    view.remove = ui.iconButton("Remove view", "delete", function () { self.drop(view); });
    [view.input, view.said, view.remove].forEach(function (node) { view.node.appendChild(node); });
    this.views.push(view); this.list.appendChild(view.node);
    this.count(view);
    this.paint();
    view.input.focus(); if (view.input.select) view.input.select();
  };

  SplitStep.prototype.drop = function (view) {
    if (this.edits.busy()) return;
    this.views.splice(this.views.indexOf(view), 1);
    this.list.removeChild(view.node);
    this.message = "";
    this.paint();
    this.pickButton.focus();
  };

  /* Asks how many lines the view's box takes. */
  SplitStep.prototype.count = function (view) {
    view.asked = this.reads.send(PREFIX + "edges.list", { id: this.row.id, box_m: view.box, limit: 1 });
  };

  /* Each snapshot: the corners the tool took, the counts asked for, and Split answered. */
  SplitStep.prototype.consume = function (state) {
    var tool = this.tool, points = tool.points(), self = this;
    if (tool.purpose === "corners" && points.length === 2) {
      tool.taken();
      this.picking = false;
      this.add(JSON.parse(JSON.stringify(points)));
    }
    this.picking = tool.picking() === "corners";
    var answers = (state.ui && state.ui.queryResults) || {};
    this.views.forEach(function (view) {
      var result = view.asked && answers[view.asked];
      if (!result || !self.reads.matches(result, view.asked)) return;
      view.asked = null;
      if (result.outcome.status === "completed") view.count = result.outcome.value.total;
      else view.problem = result.outcome.message || "Its lines could not be counted.";
    });
    var outcome = this.edits.consume(state);
    if (outcome) return this.settled(outcome);
    this.paint();
  };

  /* A refused split keeps every view, and takes the sheet as read meanwhile so the next try is current. */
  SplitStep.prototype.settled = function (outcome) {
    if (outcome.status === "completed") {
      return this.leave({ split: true, name: this.row.name, views: outcome.value.views.length,
        edges_left: outcome.value.edges_left });
    }
    var deferred = this.deferred;
    this.deferred = null;
    this.message = outcome.message || "The drawing was not split.";
    if (deferred) { this.update(deferred.row, deferred.revision); if (this.closed) return; }
    this.paint();
    if (this.status.scrollIntoView) this.status.scrollIntoView({ block: "nearest" });
  };

  /* The sheet as read at `revision`, or null when it is gone. */
  SplitStep.prototype.update = function (row, revision) {
    if (this.edits.busy()) { this.deferred = { row: row, revision: revision }; return; }
    if (!row) { this.leave({ gone: true }); return; }
    this.row = row; this.revision = revision;
    this.paint();
  };

  /* What Split waits for, in the words of what to do. */
  SplitStep.prototype.missing = function () {
    if (this.row.placed) return "This drawing was placed meanwhile. Cancel goes back to where it stands.";
    if (this.picking || this.tool.stopPending()) return "Finish picking the view, or stop picking.";
    if (!this.views.length) return "Pick a view first.";
    if (this.views.some(function (view) { return !view.input.value.trim(); })) return "Type a name for each view.";
    if (this.views.some(function (view) { return view.count === 0; })) return "Remove the view that holds no line.";
    if (this.views.some(function (view) { return view.problem; })) {
      return "Remove the view whose lines could not be counted, then pick it again.";
    }
    if (this.views.some(function (view) { return view.count === null; })) return "Counting the lines in each view.";
    return "";
  };

  SplitStep.prototype.split = function () {
    if (this.missing() || this.edits.busy()) return;
    this.message = "";
    this.edits.run(PREFIX + "split", { id: this.row.id, views: this.views.map(function (view) {
      return { name: view.input.value.trim(), box_m: view.box };
    }) });
    this.paint();
  };

  SplitStep.prototype.cancel = function () {
    if (!this.edits.busy() && !this.tool.stopPending()) this.leave({});
  };

  /* Escape: a running pick first, then the step itself, which stays while a stop is on its way: the host may refuse
     it, and the pick would run on with nothing here to stop it. */
  SplitStep.prototype.escape = function () {
    if (this.edits.busy() || this.tool.stopPending()) return;
    if (this.tool.picking()) { this.tool.stop(); this.picking = false; this.paint(); return; }
    this.leave({});
  };

  SplitStep.prototype.busy = function () { return this.edits.busy(); };

  SplitStep.prototype.leave = function (result) {
    if (this.closed) return;
    if (this.tool.picking()) this.tool.stop();
    this.dispose();
    this.options.left(result);
  };

  SplitStep.prototype.dispose = function () {
    if (this.closed) return;
    this.closed = true;
    this.reads.reset(); this.edits.reset();
  };

  SplitStep.prototype.paint = function () {
    if (this.closed) return;
    var busy = this.edits.busy(), first = this.tool.points().length === 1, missing = this.missing();
    this.views.forEach(function (view, index) {
      var name = view.input.value.trim() || "view " + (index + 1), empty = view.count === 0;
      view.input.setAttribute("aria-label", "Name of view " + (index + 1));
      view.input.disabled = busy; view.remove.disabled = busy;
      view.remove.setAttribute("aria-label", "Remove " + name); ui.tooltip(view.remove, "Remove " + name);
      view.said.textContent = view.problem || (view.count === null ? "Counting…" : empty ? "No line ends inside" :
        lines(view.count));
      view.said.className = "phc-underlays-view-lines" + (empty || view.problem ? " is-warning" : "");
    });
    this.list.hidden = !this.views.length;
    this.pickButton.textContent = this.picking ? "Stop picking" : this.views.length ? "Pick another view" :
      "Pick a view";
    this.pickButton.setAttribute("aria-pressed", String(this.picking));
    this.pickButton.disabled = busy || (!this.picking && this.views.length >= MOST);
    ui.tooltip(this.pickButton, this.picking ? (first ? "Now pick the opposite corner in SketchUp" :
      "Pick one corner of the view in SketchUp, then the opposite one") : "Pick two opposite corners in SketchUp");
    this.status.textContent = this.message;
    this.splitButton.textContent = this.views.length ? "Split into " + views(this.views.length) : "Split";
    this.splitButton.disabled = busy || Boolean(missing);
    this.cancelButton.disabled = busy || this.tool.stopPending();
    // Rebuilt only for another reason, so an open explanation outlives a snapshot that changes nothing.
    if (missing === this.reason) return;
    this.reason = missing;
    var shown = this.actions.querySelector(".phc-blocked-reason-anchor");
    if (shown) shown.parentNode.removeChild(shown);
    if (missing) this.actions.insertBefore(ui.reasonButton("Split", missing), this.splitButton);
  };

  return { SplitStep: SplitStep, lines: lines, views: views };
});
