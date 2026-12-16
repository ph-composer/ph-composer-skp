/* The Heat pump section of the Building Segment settings dialog (context/EXTENSIBILITY.md, "Building Segment
   settings"): the share of the Segment's space heating its blended heat pump covers, in percent. Blank is automatic,
   what the Segment's Electric Heaters leave. It edits a draft of its namespace's payload, which Zones' Save sends with
   the dialog's other sections in one Undo step; the mechanical feature's validator checks it there too
   (features/mechanical/segment/heat_pump.rb). Ruby works out the automatic share, the Blended result shows it, and
   the export preflight warns when the Segment's heating does not add up to 100%. */
PhComposerUI.define("features/mechanical/segment_heat_pump", ["panel", "workspace", "units", "unit_preferences",
  "fields", "features/mechanical/segment_settings"],
function (panel, ui, units, preferences, fields, settingsSection) {
  "use strict";
  var NAMESPACE = "ph_composer.mechanical.segment_heat_pump";
  var DEFAULTS = { heating_coverage: null };
  var NOTE = "Leave blank for what the Segment's electric heaters leave of 100%. Mechanical › Heat Pumps › Blended " +
    "result shows the share it exports.";

  /* The draft's share: null for automatic, the fraction, or undefined for text that is not one. */
  function coverage(value) {
    if (value === null || value === undefined) return null;
    return typeof value === "number" && value >= 0 && value <= 1 ? value : undefined;
  }

  /* Typed percent in the profile's number format, as a fraction: null when blank, else the text as typed where it
     could not be read. */
  function read(text, settings) {
    if (String(text).trim() === "") return null;
    var parsed = units.parse(text, fields.PERCENT, units.parseContext(fields.PERCENT, settings));
    return parsed.ok && typeof parsed.value === "number" ? parsed.value : text;
  }

  function shown(value, settings) {
    return typeof value === "number" ? units.formatExact(value, fields.PERCENT, settings) : String(value || "");
  }

  panel.segmentSettingsSection(NAMESPACE, {
    title: "Heat pump", order: 61,
    render: function (segment, draft, context) {
      var part = ui.element("div");
      // A stored payload that is not an object cannot be edited here; it is kept as stored, and the dialog's
      // other sections still save.
      if (!draft || typeof draft !== "object" || Array.isArray(draft)) {
        part.appendChild(settingsSection.row("Settings", ui.element("span", "", "These settings cannot be read, so " +
          "they are kept as stored and the export refuses them.")));
        return part;
      }
      // The profile the field is drawn in, which reads what is typed into it.
      var settings = units.profile(fields.PERCENT, preferences.current());
      var line = settingsSection.number("Heat pump heating coverage", shown(draft.heating_coverage, settings), "%",
        Boolean(context.readOnly), function (text) {
          draft.heating_coverage = read(text, settings); context.changed();
        });
      line.querySelector("input").setAttribute("placeholder", "Auto");
      part.appendChild(settingsSection.row("Heating coverage", line));
      part.appendChild(ui.element("p", "phc-zone-option-help", NOTE));
      return part;
    },
    validate: function (draft) {
      return coverage(draft.heating_coverage) === undefined ?
        ["Enter the heat pump's heating coverage from 0 to 100%, or leave it blank."] : [];
    },
    collect: function (draft) { return { heating_coverage: coverage(draft.heating_coverage) }; }
  });

  return { NAMESPACE: NAMESPACE, DEFAULTS: DEFAULTS, coverage: coverage };
});
