/* The U-value audit: every Window Type's calculation, term by term. */
PhComposerUI.define("features/windows/audit", ["units", "features/windows/editor_shared.pure",
  "features/windows/element_export.pure", "workspace"], function (units, shared, exporting, ui) {
  "use strict";
  var el = ui.element;
  var U_VALUE = shared.U_VALUE, AREA = shared.AREA, LENGTH = shared.LENGTH, LINEAR_PSI = shared.LINEAR_PSI,
    HEAT_LOSS = shared.HEAT_LOSS,
    AUDIT_DETAIL = shared.AUDIT_DETAIL, format = shared.format;
  var methods = {};
  /* The method's symbols take their PH subscripts: "U_w" is set as U with a subscript w. */
  function subscripted(node, text) {
    var buffer = "";
    text.split(/([A-Za-z\u03c8]_[a-z,]+)/).forEach(function (part) {
      var symbol = /^([A-Za-z\u03c8])_([a-z,]+)$/.exec(part);
      if (!symbol) { buffer += part; return; }
      node.appendChild(el("span", "", buffer + symbol[1])); node.appendChild(el("sub", "", symbol[2])); buffer = "";
    });
    if (buffer) node.appendChild(el("span", "", buffer));
    return node;
  }

  /* One line of a Type's results: its name, then the plain and the installed U-value. */
  function results(line, name, u, installed) {
    line.appendChild(name);
    line.appendChild(el("span", "window-audit-value", shared.bare(u, U_VALUE)));
    line.appendChild(el("span", "window-audit-value", shared.bare(installed, U_VALUE)));
  }
  /* An element's U-value, then the terms it is worked out from; a rated one has its area, loss and edges alone. */
  function elementTerms(child, cell, detail, u) {
    var symbol = exporting.opaque(cell) ? "Uopaque" : "Uw", rated = exporting.rated(cell);
    child.appendChild(el("summary", "", cell.name + " · " + symbol + " " + format(u, U_VALUE)));
    child.appendChild(el("p", "", rated ? "Rated, whole element with air films · A " +
      format(detail.area_m2, AREA, AUDIT_DETAIL) + " · H " + format(detail.h_construction_w_k, HEAT_LOSS,
      AUDIT_DETAIL) : "Ag " + format(detail.glazing_area_m2, AREA, AUDIT_DETAIL) + " · Af " +
      format(detail.frame_area_m2, AREA, AUDIT_DETAIL) + " · Hg " + format(detail.h_glazing_w_k, HEAT_LOSS,
      AUDIT_DETAIL)));
    (detail.edges || []).forEach(function (edge) {
      var frame = rated ? "" : "Af " + format(edge.frame_area_m2, AREA, AUDIT_DETAIL) + " · Lg " +
        format(edge.glass_edge_m, LENGTH, AUDIT_DETAIL) + " · Hf " + format(edge.h_frame_w_k, HEAT_LOSS,
        AUDIT_DETAIL) + " · Hψg " + format(edge.h_spacer_w_k, HEAT_LOSS, AUDIT_DETAIL) + " · ";
      child.appendChild(el("p", "", edge.side + ": " + frame + "installation " + edge.install.source + " · ψ " +
        format(edge.install.psi_w_mk, LINEAR_PSI, AUDIT_DETAIL) + " · L " + format(edge.length_m, LENGTH,
        AUDIT_DETAIL)));
    });
  }
  var ROW_NAMES = { u_value: "Missing" };
  /* What elementFindings says of an element, on one line. */
  function reasonsText(reasons) {
    return Object.keys(reasons).map(function (key) {
      if (key === "refusal") return reasons.refusal;
      return reasons[key].length ? (ROW_NAMES[key] || ui.titleCase(key)) + ": " + reasons[key].join(", ") : "";
    }).filter(Boolean).join(" · ");
  }

  methods.paintAudit = function () {
    if (this.surface !== "audit") return;
    var profile = units.profile(HEAT_LOSS);
    // The windows section carries no generation, so the records themselves are the input.
    if (!ui.memoPaint(this, "audit", [this.entries, profile])) return;
    var expanded = Array.prototype.map.call(this.audit.querySelectorAll("details"), function (node) {
      return node.open; });
    this.audit.replaceChildren(); this.audit.appendChild(el("h2", "", "Window Type calculation audit"));
    // The equation stands on its own line; how it is applied follows as quieter notes. Products take a
    // quarter-em space either side of the dot and Σ a thin space, so the terms read apart at 1x.
    this.audit.appendChild(subscripted(el("p", "window-audit-method window-audit-equation"),
      "Uninstalled U_w = (A_g\u2005·\u2005U_g + Σ\u2009A_f\u2005·\u2005U_f + Σ\u2009L_g\u2005·\u2005ψ_g) / A"));
    // Only a Model that has opaque elements needs their rule.
    var hasOpaque = this.entries.some(function (entry) { return entry.record.elements.some(exporting.opaque); });
    this.audit.appendChild(subscripted(el("p", "window-audit-method"), "Installed effective U adds ΣL·ψ_install / A. " +
      "Coefficients are " + units.displayUnit(HEAT_LOSS, profile) +
      "; no intermediate rounding. Missing terms withhold dependent totals." + (hasOpaque ?
        " U_opaque covers the elements that export as opaque, which U_w leaves out. It is worked out the same way " +
        "from frame and panel, or is the rated value." : "")));
    // One row per Window Type, its two results in columns under one heading row; the terms open beneath it.
    var heading = el("div", "window-audit-columns");
    var unit = units.displayUnit(U_VALUE, units.profile(U_VALUE));
    ["Window Type", "U_w " + unit, "Installed U_w " + unit].forEach(function (label) {
      heading.appendChild(subscripted(el("span"), label)); });
    var list = el("div", "window-audit-list"); list.appendChild(heading); this.audit.appendChild(list);
    this.entries.forEach(function (entry) {
      var calc = entry.calculation, group = el("details", "window-audit-type"), summary = el("summary");
      var opaque = entry.record.elements.filter(exporting.opaque);
      results(summary, el("span", "window-audit-name", entry.record.name), calc.uw_w_m2k, calc.u_effective_w_m2k);
      if (opaque.length) {
        var withheld = this.opaqueWithheld(opaque);
        results(summary, subscripted(el("span", "window-audit-name window-audit-second"), "U_opaque"),
          withheld ? null : calc.u_opaque_w_m2k, withheld ? null : calc.u_opaque_effective_w_m2k);
      }
      group.appendChild(summary);
      group.appendChild(el("p", "", "Glazed gross area " + format(calc.area_m2, AREA) + (opaque.length ?
        " · Opaque elements " + format(calc.opaque_area_m2, AREA) : "") + " · Empty wall area " +
        format(calc.empty_area_m2, AREA)));
      (calc.elements || []).forEach(function (detail) {
        var cell = entry.record.elements.filter(function (c) { return c.id === detail.id; })[0];
        var child = el("details");
        elementTerms(child, cell, detail, this.elementU(cell, detail));
        child.appendChild(el("p", "", reasonsText(this.elementFindings(cell, detail))));
        group.appendChild(child);
      }, this);
      entry.record.elements.filter(function (cell) { return cell.kind === "empty"; }).forEach(function (cell) {
        group.appendChild(el("p", "", cell.name + " · Empty, excluded wall area; no window thermal contribution."));
      });
      (calc.findings || []).forEach(function (finding) { group.appendChild(el("p", "", finding.message)); });
      list.appendChild(group);
    }, this);
    Array.prototype.forEach.call(this.audit.querySelectorAll("details"), function (node, index) {
      node.open = Boolean(expanded[index]); });
  };

  return methods;
});
