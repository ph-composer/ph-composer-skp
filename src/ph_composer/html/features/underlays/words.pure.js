/* The CAD Underlays dialog's words for what Ruby works out (context/CONTRACTS.md, "Underlays"). Nothing here does fit
   arithmetic: the scale, the unit slip, the rise and how far point 2 lands are the `fit` query's answer, and this
   module only says them. Lengths are formatted by the caller's `length(metres)`, so the words follow the unit system
   without this module reading it. */
PhComposerUI.define("features/underlays/words.pure", [], function () {
  "use strict";
  var KINDS = { plan: "Plan", upright: "Elevation or section" };
  var UNITS = { mm: "millimetres", cm: "centimetres", m: "metres", in: "inches", ft: "feet" };
  // A scale this close to 1 is 1 (Ruby settles it exactly; the stored number can still carry float noise).
  var SAME = 1e-9;

  /* Up to four significant figures, with no trailing zeros: 12, 304.8, 39.37, 3.281, 1.013. */
  function number(value) { return String(Number(Number(value).toPrecision(4))); }

  /* A factor as read: 12, or 1/12 for one under 1. */
  function factor(value) { return value >= 1 ? number(value) : "1/" + number(1 / value); }

  function kind(value) { return KINDS[value] || "Not placed"; }

  /* What the `fit` answer says of the scale, and whether it needs checking: `{ text, tone }`, tone "ok" or
     "warning". "1 to 1"; "Drawn in feet, read as inches. Scale 12."; or the amber measured scale. */
  function scale(fit) {
    if (!fit.exact) {
      return { text: "This drawing is scaled by " + number(fit.measured_scale) + ". Check the two points.",
        tone: "warning" };
    }
    if (!fit.slip) return { text: "1 to 1", tone: "ok" };
    return { text: "Drawn in " + (UNITS[fit.slip.drawn] || fit.slip.drawn) + ", read as " +
      (UNITS[fit.slip.read] || fit.slip.read) + ". Scale " + factor(fit.slip.factor) + ".", tone: "ok" };
  }

  /* The other amber checks of a fit, one sentence each, in the order Ruby lists them. */
  function warnings(fit, length) {
    var said = [];
    (fit.warnings || []).forEach(function (warning) {
      if (warning === "not_level") {
        said.push("The two drawing points are not level: they rise " + number(fit.rise * 100) + "% of the " +
          "distance between them.");
      }
      if (warning === "point_2_off") said.push(pointTwoOff(fit.point_2_off_m, length));
    });
    return said;
  }

  /* How far point 2 lands from its target: a sentence for a fit, and a short part for a placed row's details. */
  function pointTwoOff(metres, length) { return "Point 2 lands " + length(metres) + " from its target."; }
  function pointTwoMiss(metres, length) { return "Point 2 off by " + length(metres); }

  /* A placed drawing's stored scale, for its row. */
  function storedScale(value) {
    if (value === null || value === undefined) return "";
    return Math.abs(value - 1) < SAME ? "1 to 1" : "Scale " + factor(value);
  }

  /* An upright drawing's facing, from its normal, as the nearest of eight compass words. */
  var FACINGS = ["east", "north-east", "north", "north-west", "west", "south-west", "south", "south-east"];
  function facing(normal) {
    if (!normal) return "";
    var turn = Math.atan2(normal[1], normal[0]) / (Math.PI / 4);
    return "faces " + FACINGS[((Math.round(turn) % 8) + 8) % 8];
  }

  /* Why an import failed, from its cause (`detail.cause`), or the outcome's own message. */
  var IMPORT_CAUSES = {
    "underlay.import_failed": "SketchUp could not read the drawing. Save it again from the CAD program as DXF or DWG.",
    "underlay.empty": "The drawing holds no lines once its faces, text and layers are removed.",
    "underlay.holds_other": "A block the drawing uses is already in this Model and holds more than lines."
  };
  function importFailure(outcome) {
    var cause = outcome.detail && outcome.detail.cause;
    return IMPORT_CAUSES[cause] || outcome.message || "The drawing was not imported.";
  }

  /* A line of the grid by its kind and label, as the check's rows name it: "Grid line A" or "Height line First
     floor", so a height line is never taken for a drawing of the same name. */
  function lineName(kind, label) { return (kind === "grid" ? "Grid line " : "Height line ") + label; }

  /* What one checked line says, after its name: `{ text, tone }`. `length(metres)` formats the offset. */
  function lineResult(row, length) {
    if (row.result === "agrees") return { text: "Agrees", tone: "ok" };
    if (row.result === "off") return { text: "Off by " + length(Math.abs(row.offset_m)), tone: "warning" };
    return { text: "No line found. It may not be drawn there.", tone: "warning" };
  }

  /* What a drawing's row says of its last check, the worst of its lines: `{ text, tone }`, or null when there is
     nothing to say (not placed). A check that no longer holds says Check again. */
  function gridResult(entry, current, length) {
    if (!entry || entry.result === "not_placed") return null;
    if (!current) return { text: "Check again", tone: "muted" };
    var worst = entry.worst || {};
    if (entry.result === "agrees") return { text: "Agrees with the grid", tone: "ok" };
    if (entry.result === "off") {
      return { text: lineName(worst.kind, worst.label) + " off by " + length(Math.abs(worst.offset_m)),
        tone: "warning" };
    }
    if (entry.result === "none") {
      return { text: "No line found for " + lineName(worst.kind, worst.label), tone: "warning" };
    }
    return { text: "No grid line to check", tone: "muted" };
  }

  return { kind: kind, scale: scale, warnings: warnings, pointTwoOff: pointTwoOff, pointTwoMiss: pointTwoMiss,
    storedScale: storedScale, facing: facing, number: number, importFailure: importFailure, lineName: lineName,
    lineResult: lineResult, gridResult: gridResult };
});
