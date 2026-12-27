/* The Weighting factor column's paint: a paint icon beside each factor in its menu starts the Mark floor tool
 * with that factor, and while the tool runs the column header shows a pressed paint glyph that stops it. The
 * tool's state comes from the `ph_composer.spaces.mark_tool` snapshot section, so a tool stopped in SketchUp
 * releases the glyph. The tool runs only while the Spaces view shows it: leaving the view, or the Zones tab, stops
 * it. The icons state the Phius iCFA rule and enforce nothing.
 */
PhComposerUI.define("features/spaces/mark_paint", ["panel", "workspace", "snapshot", "tool_run"],
function (panel, ui, snapshot, ToolRun) {
  "use strict";
  var SECTION = "ph_composer.spaces.mark_tool", PREFIX = "ph_composer.spaces.mark_tool";
  var RULE = "What counts toward iCFA (Phius guidebook 4.4.1.4): drywall to drywall of the thermal boundary, " +
    "including interior walls, stairs once per floor, cabinets, mechanical and storage; at least 7 ft clear " +
    "height; open to below excluded. The tool marks what you choose and checks none of this.";

  // The shown Model's, for the section that reads the tool while another tab is shown.
  var current = null;

  function MarkPaint(host) {
    current = this;
    this.host = host;
    this.run = new ToolRun(host.session, host.send, "mark-tool", PREFIX + ".stop");
    this.state = { active: false, weighting_factor: 1 };
  }

  MarkPaint.prototype.consume = function (state) {
    var value = snapshot.value(state, SECTION), answers;
    this.state = value || { active: false, weighting_factor: 1 };
    answers = this.run.consume(state, value);
    this.complain(answers.stopped, "The Mark floor tool did not stop.");
    this.complain(answers.started, "The Mark floor tool did not start.");
  };
  MarkPaint.prototype.complain = function (outcome, fallback) {
    var complaint = outcome && snapshot.complaint(outcome, fallback);
    if (complaint) this.host.refuse(complaint);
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

  MarkPaint.prototype.start = function (factor) { this.run.start(PREFIX + ".start", { weighting_factor: factor }); };

  /* Answers whether the tool was running or starting. */
  MarkPaint.prototype.stop = function () { return this.run.stop(); };

  /* Whether the Spaces view is shown, on each snapshot and when the user leaves it (tool_run.js). */
  MarkPaint.prototype.shown = function (visible) { this.run.shown(visible); };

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

  MarkPaint.prototype.dispose = function () {
    this.run.reset();
    if (current === this) current = null;
  };

  function unsettled(state) {
    return Boolean(current && current.host.session === state.session && current.run.unsettled());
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
