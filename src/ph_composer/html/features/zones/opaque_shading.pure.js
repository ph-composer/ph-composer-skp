/* Pure formatting, validation, eligibility and selection-bar summary rules for Face
 * `opaque_shading_factor` in the Zones Geometry view.
 *
 * Eligible Faces are exterior opaque envelope Faces: `boundary_condition === "Outdoors"` and
 * `face_type` in `Wall`, `RoofCeiling`, `Floor`. Unset means export default (1.0); explicit `1`
 * is stored and distinct from unset, so a selection mixing explicit `1` with unset reads "Mixed".
 */
PhComposerUI.define("features/zones/opaque_shading.pure", [], function () {
  "use strict";
  var OPAQUE_TYPES = { Wall: true, RoofCeiling: true, Floor: true };
  var DEFAULT_LABEL = "Default (1.0)";
  var HELP_TOOLTIP = "METr solar shading reduction factor for exterior opaque Faces " +
    "(0 = fully shaded, 1 = no reduction). Leave blank for Default (1.0).";
  var INELIGIBLE_TOOLTIP = "Applies only to exterior (Outdoors) opaque Faces (Wall, Roof or ceiling, Floor).";
  var INVALID_MESSAGE = "Enter a number from 0 to 1, or leave blank for Default (1.0).";
  var NUMBER_PATTERN = /^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$/;

  function normalizeZero(value) {
    return value === 0 ? 0 : value;
  }

  function hasFactor(values) {
    return Boolean(values) && Object.prototype.hasOwnProperty.call(values, "opaque_shading_factor") &&
      values.opaque_shading_factor !== null && values.opaque_shading_factor !== undefined;
  }

  function isEligible(values) {
    return Boolean(values) && values.boundary_condition === "Outdoors" && Boolean(OPAQUE_TYPES[values.face_type]);
  }

  function isIgnored(values) {
    return hasFactor(values) && !isEligible(values);
  }

  function formatFactor(value) {
    if (value === null || value === undefined || typeof value !== "number" || !Number.isFinite(value)) return "";
    return String(normalizeZero(value));
  }

  function parseInput(raw) {
    var text = String(raw === null || raw === undefined ? "" : raw).trim();
    if (!text) return { ok: true, mode: "clear", value: null };
    if (!NUMBER_PATTERN.test(text)) return { ok: false, message: INVALID_MESSAGE };
    var number = Number(text);
    if (!Number.isFinite(number) || number < 0 || number > 1) return { ok: false, message: INVALID_MESSAGE };
    return { ok: true, mode: "set", value: normalizeZero(number) };
  }

  function sameFactor(a, b) {
    return normalizeZero(a) === normalizeZero(b);
  }

  function classifyIntent(parsed) {
    var shading = parsed.mode === "set" ? { mode: "set", value: parsed.value } : { mode: "clear" };
    return { face_type: { mode: "keep" }, boundary_condition: { mode: "keep" }, opaque_shading_factor: shading };
  }

  function ignoredMessage(face) {
    var findings = face && face.findings || [];
    for (var i = 0; i < findings.length; i += 1) {
      if (findings[i].code === "face.opaque_shading_ignored" && findings[i].message) return findings[i].message;
    }
    var stored = face && face.values && face.values.opaque_shading_factor;
    return "This Face's opaque shading reduction factor (" + formatFactor(stored) +
      ") is ignored on its current boundary or type and omitted from export.";
  }

  /* Summarize the checked Faces for the floating selection bar. Explicit `1` and unset (`Default (1.0)`)
     never agree: one has a stored override and the other does not, so together they read "Mixed". */
  function selectionSummary(targets) {
    var list = targets || [], count = list.length;
    if (!count) {
      return { count: 0, allEligible: false, anyIneligible: false, anySet: false, anyIgnored: false,
        kind: "empty", value: null, text: "", placeholder: DEFAULT_LABEL };
    }
    var anyIneligible = false, anySet = false, anyIgnored = false;
    var firstHas = hasFactor(list[0].expected_values);
    var firstVal = firstHas ? Number(list[0].expected_values.opaque_shading_factor) : null;
    var uniform = true;
    for (var i = 0; i < count; i += 1) {
      var values = list[i].expected_values || {};
      var eligible = isEligible(values), set = hasFactor(values);
      if (!eligible) anyIneligible = true;
      if (set) anySet = true;
      if (set && !eligible) anyIgnored = true;
      if (set !== firstHas || (set && !sameFactor(Number(values.opaque_shading_factor), firstVal))) uniform = false;
    }
    var kind = !uniform ? "mixed" : firstHas ? "value" : "default";
    return {
      count: count, allEligible: !anyIneligible, anyIneligible: anyIneligible,
      anySet: anySet, anyIgnored: anyIgnored, kind: kind,
      value: kind === "value" ? firstVal : null,
      text: kind === "value" ? formatFactor(firstVal) : "",
      placeholder: kind === "mixed" ? "Mixed" : DEFAULT_LABEL
    };
  }

  return {
    OPAQUE_TYPES: OPAQUE_TYPES, DEFAULT_LABEL: DEFAULT_LABEL, HELP_TOOLTIP: HELP_TOOLTIP,
    INELIGIBLE_TOOLTIP: INELIGIBLE_TOOLTIP, INVALID_MESSAGE: INVALID_MESSAGE,
    hasFactor: hasFactor, isEligible: isEligible, isIgnored: isIgnored,
    formatFactor: formatFactor, parseInput: parseInput, sameFactor: sameFactor,
    classifyIntent: classifyIntent, ignoredMessage: ignoredMessage, selectionSummary: selectionSummary
  };
});
