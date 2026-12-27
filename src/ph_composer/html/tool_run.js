/* One viewport tool as the panel starts, stops and shows it: Mark floor, or the Classify paint. The tool runs in
   SketchUp, and the panel holds its control, so a run that was on show is stopped when its control goes out of view.
   A run the panel never showed, such as one an agent started while another tab was up, is never stopped here.

   Its owner calls `consume(state, value)` with each snapshot it reads, `value` being the tool's own section or null
   while that cannot be read, and then `shown(visible)`. While the owner's tab is hidden it goes on doing both as long
   as `unsettled()`, so a start that lands late is still stopped.

   Starts and stops have a request channel each (request.js). One stop is on its way at a time, however many controls
   ask, and a refused one can be sent again. A run whose control is out of view is asked to stop once, so a refusal is
   never answered with another stop. */
PhComposerUI.define("tool_run", ["request"], function (requests) {
  "use strict";

  /* `stopName` is the view command that stops the tool. */
  function ToolRun(session, send, label, stopName) {
    this.session = session; this.stopName = stopName;
    this.starts = requests.channel(session, send, label, "view.invoke");
    this.stops = requests.channel(session, send, label + "-stop", "view.invoke");
    // `known`: the last snapshot could say whether the tool runs. `mine`: this run, or its start, was on show here.
    // `asked`: it was told to stop when it went out of view. `cancelled`: Escape came before its start landed.
    this.active = false; this.known = false;
    // `wasMine`: what `mine` was before the start on its way.
    this.mine = false; this.asked = false; this.cancelled = false; this.wasMine = false;
  }

  /* Starts the tool, or gives the running one its next choice. Only the last start's answer counts, since the host
     applies them in order. */
  ToolRun.prototype.start = function (name, params) {
    if (!this.starts.busy()) this.wasMine = this.mine;
    this.starts.reset(); this.stops.reset();
    this.mine = true;
    this.asked = this.cancelled = false;
    this.starts.run(name, params);
  };

  /* Stops the tool, or a start that has not landed yet once it does. Answers whether there was either. */
  ToolRun.prototype.stop = function () {
    if (this.active) { this.stops.run(this.stopName, {}); return true; }
    this.cancelled = this.starts.busy();
    return this.cancelled;
  };

  /* Reads one snapshot. Answers the outcomes that arrived: `{ started, stopped }`, each null when none did. */
  ToolRun.prototype.consume = function (state, value) {
    this.known = Boolean(value);
    this.active = Boolean(value && value.active);
    var stopped = this.stops.consume(state), started = this.starts.consume(state);
    // The run is over, and so is a stop still on its way to it: the next run gets its own.
    if (this.known && !this.active) this.stops.reset();
    if (started) {
      var cancelled = this.cancelled;
      this.cancelled = false;
      // A refused start began nothing, so a tool that runs now is whoever's it was.
      if (started.status === "refused") this.mine = this.wasMine;
      if (cancelled && this.mine && this.active) { this.asked = true; this.stop(); }
    }
    return { started: started, stopped: stopped };
  };

  /* Whether the tool's control is on show now. A start on its way decides nothing until it is answered: what it
     chose may be on show where the last choice was not. `asked` is set before the stop is sent, since a host that
     answers at once renders again before the send returns. */
  ToolRun.prototype.shown = function (visible) {
    if (this.starts.busy() || !this.known) return;
    if (visible || !this.active) { this.mine = this.active; this.asked = false; return; }
    if (!this.mine || this.asked) return;
    this.asked = true;
    this.stop();
  };

  ToolRun.prototype.busy = function () { return this.starts.busy() || this.stops.busy(); };

  /* Whether a hidden owner still has something to read: a request on its way, or a run that was on show, until it
     ends. */
  ToolRun.prototype.unsettled = function () { return this.busy() || this.mine; };

  ToolRun.prototype.reset = function () {
    this.starts.reset(); this.stops.reset();
    this.active = this.known = this.mine = this.asked = this.cancelled = this.wasMine = false;
  };

  return ToolRun;
});
