/* What a Window Type element exports as and where an opaque one's U-value comes from, in the panel's words
   (context/CONTRACTS.md, "Export as"). It reads the stored `export_as` and `opaque` as
   features/windows/types/element_export.rb does, so a card reads right while the Type has no calculation yet;
   tests/js/window_opaque_elements_test.js holds the choices, the defaults and the limits to that file's. */
PhComposerUI.define("features/windows/element_export.pure", ["fields", "units"], function (fields, units) {
  "use strict";
  var WINDOW = "window", EQUIPMENT = "through_wall_equipment", RATED = "rated";
  var CHOICES = [{ id: WINDOW, label: "Window" }, { id: "opaque_door", label: "Opaque door" },
    { id: EQUIPMENT, label: "Through-wall equipment" }, { id: "opaque_panel", label: "Opaque panel" }];
  var U_SOURCES = [{ id: "frame_and_panel", label: "From frame and panel" }, { id: RATED, label: "Rated" }];
  /* The most an opaque element can export, and R-2, the best equipment may be without a warning. */
  var MAX_U_W_M2K = 5.5, R2_U_W_M2K = 2.839;
  var DEFAULTS = { u_source: U_SOURCES[0].id, rated_u_w_m2k: null, equipment_u_w_m2k: R2_U_W_M2K };
  var RATED_FIELD = fields.with(fields.U_VALUE, { label: "Rated U-value", allowBlank: true, allowZero: false });

  function label(entries, id) {
    var found = entries.filter(function (entry) { return entry.id === id; })[0];
    return found ? found.label : id;
  }
  function choice(cell) { return cell.export_as || WINDOW; }
  function opaque(cell) { return cell.kind !== "empty" && choice(cell) !== WINDOW; }
  /* Equipment is always rated; a window has no source. */
  function uSource(cell) {
    if (!opaque(cell)) return null;
    return choice(cell) === EQUIPMENT ? RATED : (cell.opaque || DEFAULTS).u_source;
  }
  function rated(cell) { return uSource(cell) === RATED; }
  /* A door or panel and equipment keep their rated values apart. */
  function ratedU(cell) {
    return (cell.opaque || DEFAULTS)[choice(cell) === EQUIPMENT ? "equipment_u_w_m2k" : "rated_u_w_m2k"];
  }
  function sourcesFor(cell) {
    return choice(cell) === EQUIPMENT ? U_SOURCES.filter(function (entry) { return entry.id === RATED; }) : U_SOURCES;
  }
  /* A panel lets no sun in; a Glazing whose g-value is not known yet is not one. */
  function isPanel(glazing) { return Boolean(glazing) && glazing.g_value === 0; }
  /* Drawn as a solid: an opaque element, or a window whose Glazing is a panel. */
  function solid(cell, glazing) { return cell.kind !== "empty" && (opaque(cell) || isPanel(glazing)); }
  /* An opaque element worked out from a Glazing that lets sun in, which an opaque door cannot carry. */
  function transmits(cell, glazing) {
    return opaque(cell) && !rated(cell) && Boolean(glazing) && glazing.g_value > 0;
  }

  /* The limit as the user would type it in `settings`, the current display units unless a draft was started in others.
     Where the display's rounding passes the limit, as in IP, it is the value one step lower, so typing what the message
     says is accepted. */
  function maximum(settings) {
    var field = fields.U_VALUE, profile = settings || units.profile(field);
    var read = units.parse(units.format(MAX_U_W_M2K, field, profile, { showUnit: false }), field,
      units.parseContext(field, profile));
    var over = read.ok ? Math.max(0, read.value - MAX_U_W_M2K) : 0;
    return units.format(MAX_U_W_M2K - over, field, profile);
  }
  function ratedProblem(value, settings) {
    return value === null || value <= MAX_U_W_M2K ? null : "Enter a U-value above 0 and up to " + maximum(settings) +
      ".";
  }
  function transmitsText(gValue) {
    // Every digit it has: rounded, a very small g-value would read as the 0 it is not.
    return "The glazing lets sun in (g-value " + units.formatExact(gValue, fields.FRACTION) +
      "). Choose a panel with a g-value of 0, or enter the rated U-value.";
  }
  /* Whether a worked-out U-value is outside what the exported construction can carry. */
  function outOfRange(value) { return value != null && !(value > 0 && value <= MAX_U_W_M2K); }
  function exportProblem(value) {
    if (!outOfRange(value)) return null;
    return "An opaque element can export a U-value above 0 and up to " + maximum() +
      ". Choose other products, or enter the rated U-value.";
  }
  function equipmentWarning() {
    var limit = units.format(R2_U_W_M2K, fields.U_VALUE, units.profile(fields.U_VALUE));
    return "Better than R-2 (" + limit + "). Phius takes a louver at R-2 at most. " +
      "This does not block Export.";
  }

  return { CHOICES: CHOICES, U_SOURCES: U_SOURCES, DEFAULTS: DEFAULTS, MAX_U_W_M2K: MAX_U_W_M2K,
    R2_U_W_M2K: R2_U_W_M2K, RATED_FIELD: RATED_FIELD, choice: choice, opaque: opaque, uSource: uSource, rated: rated,
    ratedU: ratedU, sourcesFor: sourcesFor, isPanel: isPanel, solid: solid, transmits: transmits,
    choiceLabel: function (id) { return label(CHOICES, id); },
    sourceLabel: function (id) { return label(U_SOURCES, id); },
    ratedProblem: ratedProblem, outOfRange: outOfRange, transmitsText: transmitsText, exportProblem: exportProblem,
    equipmentWarning: equipmentWarning };
});
