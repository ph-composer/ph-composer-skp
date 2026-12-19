/* CAD Underlays in the panel: an icon in the Zones page header's authoring toolbar, contributed through the pane's
   `actions` region as any feature's header action is (features/zones/overview.js names none of them), and the
   route Extensions > PH-Composer > CAD Underlays… takes (`open_in_panel` with `{ open: "underlays" }`), which shows
   the Zones page and opens the dialog there. One dialog per Model the panel shows. */
PhComposerUI.define("features/underlays/underlays.section", ["panel", "workspace",
  "features/underlays/underlays.dialog"], function (panel, ui, UnderlaysDialog) {
  "use strict";
  var OWNER = "ph_composer.underlays";
  var LABEL = "CAD underlays";
  var current = null, button = null, wanted = false;

  function forSession(session, send) {
    if (current && current.session === session) return current;
    if (current) current.dialog.dispose();
    current = { session: session, dialog: new UnderlaysDialog(session, send, function (message, tone) {
      panel.notify(message, tone);
    }) };
    return current;
  }

  function open() { if (current) current.dialog.open(); else wanted = true; }

  function render(root, state, send) {
    var own = forSession(state.session, send);
    if (!button) button = ui.iconButton(LABEL, "document", open);
    if (button.parentNode !== root) root.replaceChildren(button);
    own.dialog.consume(state);
    if (wanted) { wanted = false; own.dialog.open(); }
  }

  panel.section(OWNER + ".header", render, { pane: "overview", region: "actions", order: 20,
    onNavigate: function (root, intent) { if (intent.open === "underlays") open(); } });
  panel.workedOn(OWNER, "overview");
});
