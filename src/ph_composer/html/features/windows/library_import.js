/* Window Types and their products in Import from library (library/adapters.js, `registerImportKind`): their words, a
   Window Type's elements as short lines, the library's default installation offered as the Model's, the caution
   about an install depth of 0, and the Windows a refused Type no longer fits. */
PhComposerUI.define("features/windows/library_import", ["library/adapters", "features/windows/editor_shared.pure",
  "features/windows/library", "fields", "snapshot", "workspace"],
  function (adapters, shared, library, fields, snapshot, ui) {
  "use strict";
  // An element with no Export as exports as a window (context/UBIQUITOUS_LANGUAGE.md, "Export as").
  var EXPORTS = { window: "Window", opaque_door: "Opaque door", through_wall_equipment: "Through-wall equipment",
    opaque_panel: "Opaque panel" };
  var OPERATIONS = { fixed: "Fixed", swing: "Swing", slide: "Slide" };
  // The most Windows one Locate takes (ph_composer.windows.units.locate).
  var LOCATED = 500;

  function settings(state) { return snapshot.value(state, shared.PREFIX + "settings"); }

  /* Rows or columns, as their sizes from the first to the last. */
  function bands(values) {
    return values.map(function (value) { return shared.format(value, shared.WINDOW_DIMENSION); }).join(" + ");
  }

  function operation(value) {
    if (!value) return "Not specified";
    var word = OPERATIONS[value.type] || ui.titleCase(value.type);
    return value.directions.length ? word + ", " + value.directions.join(" and ") : word;
  }

  /* One product a side: a single name when every side has it, otherwise each name with its sides. */
  function sides(slots, kind, context) {
    var names = [];
    var bySide = Object.create(null);
    shared.sides.forEach(function (side) {
      var name = context.name(kind, slots[side]);
      if (!bySide[name]) {
        bySide[name] = [];
        names.push(name);
      }
      bySide[name].push(side);
    });
    if (names.length === 1) return names[0];
    return names.map(function (name) { return name + " (" + bySide[name].join(", ") + ")"; }).join("; ");
  }

  function exportAs(element) { return element.export_as || "window"; }

  /* An opaque element's U-value: worked out from its products, or one number for the whole of it, which equipment
     always has. Values an element keeps but does not use are not shown. */
  function opaqueUValue(element) {
    var opaque = element.opaque || {};
    var equipment = exportAs(element) === "through_wall_equipment";
    if (!equipment && opaque.u_source !== "rated") return "From frame and panel";
    if (equipment && !element.opaque) return "Rated, the default for equipment";
    var rated = equipment ? opaque.equipment_u_w_m2k : opaque.rated_u_w_m2k;
    return "Rated, " + (ui.blank(rated) ? "no value" : shared.format(rated, fields.U_VALUE));
  }

  /* What an element leaves as. Shown on both sides once an element on either has it, so a change back to a window
     reads as one. */
  function exportLines(element, elements) {
    var used = elements.some(function (side) {
      return (side || []).some(function (other) { return other.export_as || other.opaque; });
    });
    if (!used) return [];
    var lines = [{ cells: ["Export as", EXPORTS[exportAs(element)] || ui.titleCase(element.export_as)] }];
    if (exportAs(element) !== "window") lines.push({ cells: ["Opaque U-value", opaqueUValue(element)] });
    return lines;
  }

  /* A span of rows or columns, counted from 1: "Row 1", "Columns 1 to 2". */
  function span(word, bounds) {
    return bounds[0] === bounds[1] ? word + " " + (bounds[0] + 1) :
      word + "s " + (bounds[0] + 1) + " to " + (bounds[1] + 1);
  }

  /* An element's name and operation, where it sits in the grid, then its products a line each. */
  function elementLines(elements, context) {
    var lines = [];
    elements.forEach(function (element) {
      var empty = element.kind === "empty";
      lines.push({ ids: [element.id], name: element.name, cells: [element.name, empty ? "Empty" :
        operation(element.operation)] });
      lines.push({ cells: ["Position", span("Row", element.row_span) + ", " +
        span("column", element.column_span)] });
      if (empty) return;
      exportLines(element, context.compared.elements).forEach(function (line) { lines.push(line); });
      [["Glazing", context.name("glazings", element.glazing_id)],
        ["Frames", sides(element.frames, "frames", context)],
        ["Installs", sides(element.installs, "psi_install_types", context)]].forEach(function (product) {
        lines.push({ cells: product });
      });
    });
    return lines;
  }

  function installDepthNote(state) {
    var current = settings(state);
    if (!current || current.default_install_depth_m !== 0) return null;
    return "The default install depth is 0. Set Depth on the Psi-Install Types tab of the Library.";
  }

  adapters.registerImportKind({ kind: "window_types", label: "Window Types", one: "Window Type", order: 20,
    section: shared.PREFIX + "types",
    uses: { "ph_composer.windows.unit": ["Window", "Windows"] },
    properties: [["Name", "name"], ["Rows", "rows_m"], ["Columns", "columns_m"], ["Elements", "elements"],
      ["Install depth", "install_depth_m", fields.LENGTH_M], ["Notes", "notes"],
      ["Datasheet links", "datasheet_links"]],
    compareRows: function (field, value, context) {
      if (field === "elements") return elementLines(value, context);
      if (field === "rows_m" || field === "columns_m") return bands(value);
      return undefined;
    },
    importNote: installDepthNote,
    locate: function (detail) {
      var units = (detail.blocked_units || []).map(function (blocked) { return blocked.reference; });
      return units.length ? { name: shared.PREFIX + "units.locate", params: { units: units.slice(0, LOCATED) } } : null;
    } });

  var WINDOW_TYPE_USES = { "ph_composer.windows.window_type": ["Window Type", "Window Types"] };
  var COMMON = [["Name", "name"]];
  var ENDING = [["Color", "color"], ["Notes", "notes"], ["Datasheet links", "datasheet_links"]];

  function product(kind, spec) {
    adapters.registerImportKind(Object.assign({ kind: kind, lead: "window_types", section: shared.PREFIX + kind,
      uses: WINDOW_TYPE_USES, properties: COMMON.concat(library.adapter(kind).properties, ENDING) }, spec));
  }

  /* The library's default installation, offered as the Model's: ticked where the Model has none, and not offered
     where it already is the Model's. */
  function defaultInstallation(row, state) {
    var current = settings(state);
    if (!row.snapshot.is_default || !current) return null;
    var chosen = current.default_psi_install_id;
    if (chosen && chosen === row.local_id) return null;
    var now = chosen && shared.records(state, "psi_install_types").filter(function (record) {
      return record.id === chosen;
    })[0];
    return { id: "default_installation", ticked: !chosen,
      label: "Set as the Model's default installation: " + row.display_label,
      note: chosen ? "Now: " + (now ? now.values.name : "Missing") : "",
      assignment: { mode: "model_default", expected_settings: shared.clone(current) } };
  }

  product("frames", { label: "Frames", one: "Frame", order: 21 });
  product("glazings", { label: "Glazings", one: "Glazing", order: 22 });
  product("psi_install_types", { label: "Psi-Install Types", one: "Psi-Install Type", order: 23,
    uses: Object.assign({ "ph_composer.windows.settings_record": "Model default" }, WINDOW_TYPE_USES),
    importOption: defaultInstallation });
  return {};
});
