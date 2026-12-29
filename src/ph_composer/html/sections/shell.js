/* The shell's Model name line and status bar. Features own the work surfaces inside each pane. */
PhComposerUI.define("sections/shell", ["panel", "workspace", "build_label"], function (panel, ui, buildLabel) {
  "use strict";
  var element = ui.element;

  // The end of a long file name often tells two files apart ("_v12"), so the start is cut short and the end stays.
  var KEPT_CHARACTERS = 10;

  /* The Model the panel shows: its file name without the extension. The host sends no name for a Model that has
     not been saved, and no session when none is open. The two halves of a name read as one image with a label. */
  function renderModelName(root, state) {
    var open = state.session !== null, file = state.file_name || "";
    ui.memoPaint(root, "model-name", [open, file], function () {
      if (!open) {
        root.replaceChildren(element("div", "phc-model-name is-none", "No Model open"));
        return;
      }
      var letters = Array.from(new Intl.Segmenter().segment(file ? file.replace(/\.skp$/i, "") : "Untitled"),
        function (letter) { return letter.segment; });
      var cut = Math.max(0, letters.length - KEPT_CHARACTERS);
      var name = element("div", "phc-model-name");
      name.setAttribute("role", "img");
      name.setAttribute("aria-label", "Model: " + (file || "Untitled, not saved"));
      ui.tooltip(name, file || "This Model has not been saved yet");
      name.appendChild(ui.setSvgIcon(element("span", "phc-model-name-icon"), "file", 14));
      name.appendChild(element("span", "phc-model-name-start", letters.slice(0, cut).join("")));
      name.appendChild(element("span", "phc-model-name-end", letters.slice(cut).join("")));
      if (!file) name.appendChild(element("span", "phc-model-name-note", "not saved"));
      root.replaceChildren(name);
    });
  }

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

  panel.section("model_name", renderModelName, { withoutModel: true });
  panel.section("footer", renderFooter, { withoutModel: true });
});
