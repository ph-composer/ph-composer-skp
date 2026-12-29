/* The point tool as the dialog's steps see it (features/underlays/point_tool.rb). The panel sends only the two view
   commands; the points come back through the `point_tool` snapshot section, so a tool ended in SketchUp (Escape,
   another tool) is seen here too. Each start is a run with its own number, and only the points of the run this
   controller started are its own: an earlier run's points are never taken for a new one.

   A stop names the run it ends, so a stop that arrives late never ends a run another caller started since. The run
   stays this controller's until the host answers the stop: a refused stop gives the Stop control back. A dispose
   stops the run this controller still owns. */
PhComposerUI.define("features/underlays/point_tool", ["request", "snapshot"], function (request, snapshot) {
  "use strict";
  var PREFIX = "ph_composer.underlays.point_tool";

  /* `refused(message)` shows a start or stop the host refused. */
  function PointTool(session, send, refused) {
    this.refused = refused;
    this.channel = request.channel(session, send, "underlay-point-tool", "view.invoke");
    this.state = { active: false, run: 0, points_m: [] };
    this.run = null; this.purpose = null; this.asked = null; this.stopWanted = false; this.stopping = false;
  }

  /* Each snapshot: the section's state and the answer to a start or stop. */
  PointTool.prototype.consume = function (state) {
    this.state = snapshot.value(state, PREFIX) || { active: false, run: 0, points_m: [] };
    var outcome = this.channel.consume(state);
    if (!outcome) return;
    var asked = this.asked;
    this.asked = null;
    if (asked === "stop") {
      this.stopping = false;
      if (outcome.status === "completed") { this.purpose = null; return; }
      this.refused(outcome.message || "The point tool did not stop.");
      return;
    }
    if (outcome.status !== "completed") {
      this.purpose = null; this.stopWanted = false;
      this.refused(outcome.message || "The point tool did not start.");
      return;
    }
    if (outcome.value && typeof outcome.value.run === "number") this.run = outcome.value.run;
    // A stop asked for while the start was on its way is sent now that the run has its number.
    if (this.stopWanted) {
      this.stopWanted = false;
      this.sendStop();
    }
  };

  /* Starts a run picking `purpose` points ("drawing" or "corners" on the underlay `id`, or "model"). */
  PointTool.prototype.start = function (purpose, id) {
    if (this.disposed || this.channel.busy()) return false;
    this.purpose = purpose; this.run = null; this.asked = "start"; this.stopWanted = false; this.stopping = false;
    var params = { purpose: purpose };
    if (id) params.id = id;
    return this.channel.run(PREFIX + ".start", params);
  };

  /* Whether this controller's run may still have the viewport: it does by the snapshot, or the snapshot has not
     caught up with its start yet. */
  PointTool.prototype.live = function () {
    if (this.run === null || this.purpose === null) return false;
    return this.state.run < this.run || (this.state.run === this.run && this.state.active);
  };

  PointTool.prototype.sendStop = function () {
    if (!this.live()) { this.purpose = null; return false; }
    this.asked = "stop"; this.stopping = true;
    return this.channel.run(PREFIX + ".stop", { run: this.run });
  };

  /* Ends this controller's run, and only it. A start still on its way is stopped once it is answered. */
  PointTool.prototype.stop = function () {
    if (this.disposed) return false;
    if (this.channel.busy()) {
      if (this.asked === "start") this.stopWanted = true;
      return false;
    }
    return this.sendStop();
  };

  PointTool.prototype.mine = function () {
    return this.run !== null && this.state.run === this.run;
  };

  /* The purpose of this controller's run while it has the viewport or is starting, or null. A run being stopped
     reads as stopped; it reads as picking again if the host refuses the stop. */
  PointTool.prototype.picking = function () {
    if (this.stopWanted || this.stopping) return null;
    if (this.channel.busy() && this.asked === "start") return this.purpose;
    return this.live() ? this.purpose : null;
  };

  /* The points this controller's run has taken so far. */
  PointTool.prototype.points = function () { return this.mine() ? this.state.points_m || [] : []; };

  /* The run is over and its points are handed on: they are never handed on twice. */
  PointTool.prototype.taken = function () { this.run = null; this.purpose = null; };

  PointTool.prototype.busy = function () { return this.channel.busy(); };

  /* Whether a stop this controller asked for is still unanswered: the run may yet pick on if it is refused. */
  PointTool.prototype.stopPending = function () { return this.stopping || this.stopWanted; };

  /* The panel left this Model: a run this controller still owns is stopped, and every answer is forgotten. */
  PointTool.prototype.dispose = function () {
    if (this.disposed) return;
    var owned = this.live() && !this.stopping;
    this.channel.reset();
    if (owned) this.channel.send(PREFIX + ".stop", { run: this.run });
    this.disposed = true;
  };

  return PointTool;
});
