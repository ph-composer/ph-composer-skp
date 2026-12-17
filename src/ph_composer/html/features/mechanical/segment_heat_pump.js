/* The Heat pump section of the Building Segment settings dialog (context/EXTENSIBILITY.md, "Building Segment
   settings"): the share of the Segment's space heating its blended heat pump covers, in percent, and whether the heat
   pump dehumidifies while it cools, with its COP for that. A blank share is automatic, what the Segment's Electric
   Heaters leave; a blank COP is Phius's default. It edits a draft of its namespace's payload, which Zones' Save sends
   with the dialog's other sections in one Undo step; the mechanical feature's validator checks it there too
   (features/mechanical/segment/heat_pump.rb). Ruby works out the automatic share and what the heat pump exports, the
   Blended result shows both, and the export preflight warns when the Segment's heating does not add up to 100%. */
PhComposerUI.define("features/mechanical/segment_heat_pump", ["panel", "workspace", "units", "unit_preferences",
  "unit_numbers", "fields", "features/mechanical/segment_settings"],
function (panel, ui, units, preferences, numbers, fields, settingsSection) {
  "use strict";
  var NAMESPACE = "ph_composer.mechanical.segment_heat_pump";
  var DEFAULTS = { heating_coverage: null, dehumidification: true, dehumidification_cop: null };
  // Ruby's (features/mechanical/heat_pumps/dehumidification.rb): the COP a blank field exports, and the most allowed.
  var DEFAULT_COP = 1.2, MAX_COP = 20;
  var NOTE = "Leave blank for what the Segment's electric heaters leave of 100%. Mechanical › Heat Pumps › Blended " +
    "result shows the share it exports.";
  var DEHUMIDIFIES = "The heat pump dehumidifies while it cools.";
  var COP_NOTE = "Leave the COP blank for the Phius default. A heat pump with no cooling ratings exports no " +
    "dehumidification.";

  /* The draft's share: null for automatic, the fraction, or undefined for text that is not one. */
  function coverage(value) {
    if (value === null || value === undefined) return null;
    return typeof value === "number" && value >= 0 && value <= 1 ? value : undefined;
  }

  /* The draft's switch: a payload stored without it shows the default. */
  function dehumidifies(value) { return value === undefined ? DEFAULTS.dehumidification : value === true; }

  /* The draft's dehumidification COP, read as the share is. */
  function dehumidificationCop(value) {
    if (value === null || value === undefined) return null;
    return typeof value === "number" && value > 0 && value <= MAX_COP ? value : undefined;
  }

  /* A typed COP in the profile's number format: null when blank, the number, or the text where it is not one. */
  function readCop(text, settings) {
    if (String(text).trim() === "") return null;
    var parsed = numbers.parseRegionalNumber(text, numbers.normalizeNumberFormat(settings.numberFormat));
    return parsed.ok ? parsed.value : text;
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

  function shownCop(value, settings) {
    if (value === null || value === undefined) return "";
    return String(value).replace(".", numbers.normalizeNumberFormat(settings.numberFormat).decimal);
  }

  /* The switch, the COP, which is off with it, and their note. */
  function dehumidificationRows(draft, context, settings) {
    var readOnly = Boolean(context.readOnly), box = ui.element("input");
    box.type = "checkbox"; box.setAttribute("type", "checkbox"); box.checked = dehumidifies(draft.dehumidification);
    box.setAttribute("aria-label", "Dehumidification");
    box.disabled = readOnly;
    var label = ui.element("label", "phc-segment-joins");
    label.appendChild(box);
    label.appendChild(ui.element("span", "", DEHUMIDIFIES));
    var line = settingsSection.number("Dehumidification COP", shownCop(draft.dehumidification_cop, settings), "",
      readOnly || !box.checked, function (text) {
        draft.dehumidification_cop = readCop(text, settings); context.changed();
      });
    var cop = line.querySelector("input");
    cop.setAttribute("placeholder", shownCop(DEFAULT_COP, settings));
    box.addEventListener("change", function () {
      draft.dehumidification = box.checked;
      cop.disabled = !box.checked;
      context.changed();
    });
    return [settingsSection.row("Dehumidification", label), settingsSection.row("Dehumidification COP", line),
      ui.element("p", "phc-zone-option-help", COP_NOTE)];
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
      dehumidificationRows(draft, context, settings).forEach(function (row) { part.appendChild(row); });
      return part;
    },
    // A COP that cannot be read does not hold Save while dehumidification is off, since its field is off too; it is
    // saved as blank.
    validate: function (draft) {
      var problems = [];
      if (coverage(draft.heating_coverage) === undefined) {
        problems.push("Enter the heat pump's heating coverage from 0 to 100%, or leave it blank.");
      }
      if (dehumidifies(draft.dehumidification) && dehumidificationCop(draft.dehumidification_cop) === undefined) {
        problems.push("Enter the dehumidification COP as a number above 0, up to " + MAX_COP +
          ", or leave it blank.");
      }
      return problems;
    },
    collect: function (draft) {
      var cop = dehumidificationCop(draft.dehumidification_cop);
      return { heating_coverage: coverage(draft.heating_coverage),
        dehumidification: dehumidifies(draft.dehumidification), dehumidification_cop: cop === undefined ? null : cop };
    }
  });

  return { NAMESPACE: NAMESPACE, DEFAULTS: DEFAULTS, DEFAULT_COP: DEFAULT_COP, MAX_COP: MAX_COP, coverage: coverage,
    dehumidificationCop: dehumidificationCop };
});
