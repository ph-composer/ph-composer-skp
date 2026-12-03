/* The installed build label shared by the panel footer and Help & Diagnostics. */
PhComposerUI.define("build_label", ["dom"], function (dom) {
  "use strict";

  function label(identity) {
    if (identity.build === "development") return "Development build";
    var text = !identity.build || identity.build === "unavailable" ? "Build unavailable" : "Build " + identity.build;
    if (identity.commit && identity.commit.endsWith("-dirty")) text += " (dirty source)";
    return text;
  }

  function tooltip(node, identity, fallback) {
    dom.tooltip(node, identity.commit ? "Source commit " + identity.commit : fallback);
    if (identity.commit) node.setAttribute("tabindex", "0");
    else node.removeAttribute("tabindex");
  }

  return { label: label, tooltip: tooltip };
});
