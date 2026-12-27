/* The Weighting factor column's paint: a paint icon beside each factor in its menu starts the Mark floor tool
 * with that factor, and while the tool runs the column header shows a pressed paint glyph that stops it. The
 * tool's state comes from the `ph_composer.spaces.mark_tool` snapshot section, so a tool stopped in SketchUp
 * releases the glyph. The tool runs only while the Spaces view shows it: leaving the view, or the Zones tab, stops
 * it. The icons state the Phius iCFA rule and enforce nothing.
 */
PhComposerUI.define("features/spaces/mark_paint", ["panel", "workspace", "request", "snapshot"],
function (panel, ui, requests, snapshot) {
  "use strict";
  var SECTION = "ph_composer.spaces.mark_tool", PREFIX = "ph_composer.spaces.mark_tool";
  var RULE = "What counts toward iCFA (Phius guidebook 4.4.1.4): drywall to drywall of the thermal boundary, " +
    "including interior walls, stairs once per floor, cabinets, mechanical and storage; at least 7 ft clear " +
    "height; open to below excluded. The tool marks what you choose and checks none of this.";

  // The shown Model's, for the section that watches the tool while another tab is shown.
  var current = null;

  function MarkPaint(host) {
    current = this;
    this.host = host;
    this.view = requests.channel(host.session, host.send, "mark-tool", "view.invoke");
    // Apart from the starts, so a refused stop is known for one and can be sent again.
    this.stops = requests.channel(host.session, host.send, "mark-tool-stop", "view.invoke");
    this.state = { active: false, weighting_factor: 1 };
  }

  MarkPaint.prototype.consume = function (state) {
    var value = snapshot.value(state, SECTION);
    this.state = value || { active: false, weighting_factor: 1 };
    var stopped = this.stops.consume(state);
    // The run is over, and so is any stop still on its way to it: the next run gets its own.
    if (value && !value.active) { this.left = false; this.stops.reset(); }
    var kept = stopped && snapshot.complaint(stopped, "The Mark floor tool did not stop.");
    if (kept) this.host.refuse(kept);
    var outcome = this.view.consume(state);
    if (outcome && outcome.status !== "completed") {
      this.starting = this.cancelled = false;
      var complaint = snapshot.complaint(outcome, "The Mark floor tool did not start.");
      if (complaint) this.host.refuse(complaint);
    }
    if (!this.state.active) return;
    this.starting = false;
    // A start cancelled before it landed (Escape, or leaving the view) is stopped now it has.
    if (this.cancelled) { this.cancelled = false; this.stop(); }
  };

  /* The menu's paint icon for one factor, keyed by its band. */
  MarkPaint.prototype.action = function (entry) {
    var self = this, factor = Number(entry.value);
    if (entry.value === "" || !isFinite(factor)) return null;
    // Compared as numbers: the host's band text and this runtime's number text differ for small factors.
    var pressed = Boolean(this.state.active && Number(this.state.weighting_factor) === factor);
    return { label: "Mark floor at weighting factor " + entry.label + ". " + RULE, icon: "paint_bucket",
      pressed: pressed, run: function () { self.start(factor); } };
  };

  /* A start chosen while another is in flight is sent too; the host applies the last. */
  MarkPaint.prototype.start = function (factor) {
    this.stops.reset();
    this.left = this.cancelled = false;
    this.starting = true;
    if (this.view.busy()) this.view.send(PREFIX + ".start", { weighting_factor: factor });
    else this.view.run(PREFIX + ".start", { weighting_factor: factor });
  };

  /* Answers whether the tool was running or starting. One stop is on its way at a time, however many routes ask
     for it, and a refused one can be sent again; a start still in flight is stopped once it lands. */
  MarkPaint.prototype.stop = function () {
    if (!this.state.active) {
      if (this.starting) this.cancelled = true;
      return Boolean(this.starting);
    }
    this.stops.run(PREFIX + ".stop", {});
    return true;
  };

  /* The user leaves the view the tool is run from. Marked before the stop is sent, since a host that answers at
     once renders again before the send returns. */
  MarkPaint.prototype.leave = function () {
    if (this.left) return;
    this.left = Boolean(this.state.active || this.starting);
    this.stop();
  };

  /* Each snapshot: whether that view is shown. A tool running while it is not is stopped once, so a refusal is
     never answered with another stop; the view shown again, or another run, allows the next. */
  MarkPaint.prototype.shown = function (visible) {
    if (visible) this.left = false;
    else this.leave();
  };

  /* The pressed glyph in the Weighting factor header while the tool runs, built once and repainted. */
  MarkPaint.prototype.header = function (label) {
    var self = this;
    if (!this.glyph) this.glyph = ui.iconButton("", "paint_bucket", function () { self.stop(); });
    var active = Boolean(this.state.active);
    ui.paintIconButton(this.glyph, active ? "Mark floor at " + label + " " + this.state.weighting_factor +
      ". Click to stop marking" : "Mark floor", "paint_bucket");
    this.glyph.setAttribute("aria-pressed", String(active));
    this.glyph.hidden = !active;
    return active ? { node: this.glyph, persistent: true } : null;
  };

  /* Whether a hidden Zones tab still has this tool to settle: a run or a start that was on show when it was left, or
     a stop on its way. A run started elsewhere since is not this view's to stop. */
  MarkPaint.prototype.unsettled = function () {
    return Boolean(this.state.active && !this.left || this.starting || this.stops.busy());
  };

  MarkPaint.prototype.dispose = function () {
    this.view.reset(); this.stops.reset();
    if (current === this) current = null;
  };

  function unsettled(state) {
    return Boolean(current && current.host.session === state.session && current.unsettled());
  }
  // Paints nothing: the Zones tab does not render behind another tab, so this section reads the tool for it.
  panel.section("ph_composer.spaces.mark_paint", function (root, state) {
    root.hidden = true;
    if (state.ui.activeTab === "overview" || !unsettled(state)) return;
    current.consume(state);
    current.shown(false);
  }, { pane: "overview", renderWhenHidden: unsettled });

  return MarkPaint;
});
