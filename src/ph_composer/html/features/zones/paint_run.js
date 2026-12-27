/* The Classify paint's one run for the shown Model. The Zones table's column menus and an Assembly's row or Builder
   both start and stop it, so both go through here and neither misses the other's request. */
PhComposerUI.define("features/zones/paint_run", ["tool_run"], function (ToolRun) {
  "use strict";
  var PREFIX = "ph_composer.zones.faces", run = null;

  /* The run for `session`, made when first asked for; another Model's is forgotten. */
  function forSession(session, send) {
    if (run && run.session === session) return run;
    if (run) run.reset();
    run = new ToolRun(session, send, "palette", PREFIX + ".stop_classifying");
    return run;
  }

  /* Paints `value` for one palette `field`, clearing the other choices. */
  function choose(session, send, field, value) {
    forSession(session, send).start(PREFIX + ".choose", { field: field, value: value, reset: true });
  }

  function unsettled(session) { return Boolean(run && run.session === session && run.unsettled()); }

  return { forSession: forSession, choose: choose, unsettled: unsettled };
});
