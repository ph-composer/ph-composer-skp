/* The shell's status bar. Features own the work surfaces inside each pane. */
PhComposerUI.define("sections/shell", ["panel", "workspace", "build_label"], function (panel, ui, buildLabel) {
  "use strict";
  var element = ui.element;

  /* Installation identity, then the context new geometry would be created in, then the way to Help &
     Diagnostics, which also opens from the Extensions menu when the panel itself is the problem. */
  function renderFooter(root, state, send) {
    var path = state.edit_path || [];
    var identity = state.build || {};
    ui.memoPaint(root, "footer", [state.product, state.version, identity.build, identity.commit, path], function () {
      var help = ui.button("Help & Diagnostics", function () { send("panel.support", { incident: null }); });
      help.className = "phc-footer-link";
      var build = element("span", "phc-footer-build");
      build.appendChild(element("span", "phc-footer-product", state.product + " "));
      build.appendChild(element("span", "", state.version + " · " + buildLabel.label(identity)));
      buildLabel.tooltip(build, identity, state.product + " " + state.version);
      root.replaceChildren(
        build,
        element("span", "", "Editing: " + (path.length ? path.map(function (name) {
          return name || "Unnamed group";
        }).join(" / ") : "Model")),
        help
      );
    });
  }

  panel.section("footer", renderFooter, { withoutModel: true });
});
