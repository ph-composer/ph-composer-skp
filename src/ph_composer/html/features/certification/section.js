/* The Phius certification section of the Building Segment settings dialog (context/EXTENSIBILITY.md, "Building
   Segment settings"): the building category, certification program, building use, building status and building
   type of one Segment, each a choice, its number of floors, a whole number or blank, and the source energy and CO2e
   factor of each fuel, blank for the program's. It edits a draft of its
   namespace's payload, which Zones' Save sends with the dialog's other sections in one Undo step; the
   certification feature's validator checks it there too. A Segment with no settings shows the defaults, and Save
   sends every field once the user changes one. The values and defaults are Ruby's
   (features/certification/segment.rb, program.rb and energy_factors.rb); this file only labels them, and shows the
   program's factors in the blank fields. Under the number of floors it
   says how many Levels the Segment's Zones are on, Zones' own count (`usage.levels`), and never enters it: a
   Level is not always a full-height floor. */
PhComposerUI.define("features/certification/section", ["panel", "workspace", "units", "unit_preferences",
  "fields"],
function (panel, ui, units, preferences, fields) {
  "use strict";
  var NAMESPACE = "ph_composer.certification.segment";
  // Each field in the order the section shows it, with its label and each value's label in the order offered.
  var FIELDS = [
    { key: "category", label: "Building category", values: [["residential", "Residential"],
      ["non_residential", "Non-residential"]] },
    { key: "program", label: "Certification program", values: [["phius_2024_core", "Phius 2024 CORE"],
      ["phius_2024_zero", "Phius 2024 ZERO"], ["phius_2021_core", "Phius 2021 CORE"],
      ["phius_2021_zero", "Phius 2021 ZERO"], ["phius_2018_core", "Phius 2018 CORE"],
      ["phius_2018_zero", "Phius 2018 ZERO"], ["phius_2018", "Phius 2018"], ["phius_2015", "Phius 2015"]] },
    { key: "use", label: "Building use", values: [["residential", "Residential"],
      ["office_administrative", "Office / administrative"], ["school", "School"], ["other", "Other"],
      ["undefined_unfinished", "Undefined / unfinished"]] },
    { key: "status", label: "Building status", values: [["in_planning", "In planning"],
      ["under_construction", "Under construction"], ["complete", "Complete"]] },
    { key: "type", label: "Building type", values: [["new_construction", "New construction"],
      ["retrofit", "Retrofit"], ["mixed", "Mixed"]] }
  ];
  var DEFAULTS = { category: "residential", program: "phius_2021_core", use: "residential", status: "in_planning",
    type: "new_construction", number_of_floors: null, electricity_source_energy: null, electricity_co2e_g_kwh: null,
    natural_gas_source_energy: null, natural_gas_co2e_g_kwh: null, lpg_source_energy: null, lpg_co2e_g_kwh: null,
    energy_factor_source: null };
  // Each fuel's label and the factors every program shares; grid electricity's source energy factor is the program's.
  var FUELS = [
    { key: "electricity", label: "Grid electricity", co2e_g_kwh: 680 },
    { key: "natural_gas", label: "Natural gas", source_energy: 1.1, co2e_g_kwh: 250 },
    { key: "lpg", label: "LPG", source_energy: 1.1, co2e_g_kwh: 270 }
  ];
  // By program, for a site in the United States. Phius 2015 has none: its Segments export 1.8, PHX's default.
  var GRID_ELECTRICITY = { phius_2024_core: 2.014, phius_2024_zero: 2.014, phius_2021_core: 1.832,
    phius_2021_zero: 1.832, phius_2018_core: 2.8, phius_2018_zero: 2.8, phius_2018: 2.8 };
  var NOT_PUBLISHED = 1.8;
  var KINDS = [
    { key: "source_energy", label: "source energy factor", heading: "Source energy", field: fields.FRACTION,
      above: true },
    { key: "co2e_g_kwh", label: "CO2e factor", heading: "CO2e", field: fields.CO2E_G_KWH, above: false }
  ];
  var FACTORS_NOTE = "Left blank, a factor exports as shown: the certification program's, for a site in the United " +
    "States. The export checks warn when an entered one is not the program's.";
  var FLOORS_NOTE = "Count every full-height floor, a basement included. Left blank, it exports as 1.";

  function offered(field, value) {
    return field.values.some(function (pair) { return pair[0] === value; });
  }

  /* The typed number of floors: null when blank, the number when it is whole and at least 1, else undefined. */
  function floors(value) {
    var text = value === null || value === undefined ? "" : String(value).trim();
    if (text === "") return null;
    return /^\d+$/.test(text) && Number.isSafeInteger(Number(text)) && Number(text) > 0 ? Number(text) : undefined;
  }

  /* An entered factor: null when blank, the number, or undefined for text or a number that is not one. */
  function factor(value, kind) {
    if (value === null || value === undefined) return null;
    return typeof value === "number" && isFinite(value) && (kind.above ? value > 0 : value >= 0) ? value : undefined;
  }

  /* A typed factor in the unit and number format the field was drawn in, as stored: null when blank, else the text
     as typed where it could not be read. */
  function readFactor(text, kind, settings) {
    if (String(text).trim() === "") return null;
    var parsed = units.parse(text, kind.field, units.parseContext(kind.field, settings));
    return parsed.ok && typeof parsed.value === "number" ? parsed.value : text;
  }

  /* What a blank field exports. */
  function programFactor(fuel, kind, program) {
    if (fuel[kind.key] !== undefined) return fuel[kind.key];
    return GRID_ELECTRICITY[program] === undefined ? NOT_PUBLISHED : GRID_ELECTRICITY[program];
  }

  function labelled(label, control) {
    var row = ui.element("div", "phc-segment-settings-row");
    row.appendChild(ui.element("span", "phc-segment-settings-label", label));
    row.appendChild(control);
    return row;
  }

  function floorsInput(draft, context) {
    var input = ui.element("input");
    input.type = "text"; input.setAttribute("type", "text"); input.setAttribute("inputmode", "numeric");
    input.setAttribute("aria-label", "Number of floors"); input.size = 6;
    input.value = draft.number_of_floors === null ? "" : String(draft.number_of_floors);
    input.disabled = Boolean(context.readOnly);
    input.addEventListener("input", function () { draft.number_of_floors = input.value; context.changed(); });
    return input;
  }

  function floorsNote(segment) {
    var levels = (segment.usage || {}).levels || 0;
    return (levels ? "Its Zones are on " + levels + (levels === 1 ? " Level. " : " Levels. ") : "") + FLOORS_NOTE;
  }

  /* The factors' column headings, the unit in the heading. */
  function factorHeadings() {
    var line = ui.element("span", "phc-segment-settings-values");
    KINDS.forEach(function (kind) {
      var unit = units.displayUnit(kind.field, preferences.current());
      line.appendChild(ui.element("span", "phc-segment-settings-heading", kind.heading + (unit ? ", " + unit : "")));
    });
    return labelled("Factors by fuel", line);
  }

  /* One fuel's row: its source energy factor, then its CO2e factor. */
  function factorRow(fuel, draft, context, inputs) {
    var line = ui.element("span", "phc-segment-settings-values");
    KINDS.forEach(function (kind) {
      var key = fuel.key + "_" + kind.key, settings = units.profile(kind.field, preferences.current());
      var value = draft[key], input = ui.element("input");
      input.type = "text"; input.setAttribute("type", "text"); input.setAttribute("inputmode", "decimal");
      input.setAttribute("aria-label", fuel.label + " " + kind.label); input.size = 6;
      input.value = typeof value === "number" ? units.formatExact(value, kind.field, settings) : String(value || "");
      input.disabled = Boolean(context.readOnly);
      input.addEventListener("input", function () {
        draft[key] = readFactor(input.value, kind, settings); context.changed();
      });
      inputs.push(function (program) {
        input.setAttribute("placeholder",
          units.format(programFactor(fuel, kind, program), kind.field, settings, { showUnit: false }));
      });
      ui.tooltip(input, fuel.label + " " + kind.label);
      line.appendChild(input);
    });
    return labelled(fuel.label, line);
  }

  /* The fuels' rows and the note on where entered factors come from. The blank fields follow the program chosen. */
  function factorRows(part, draft, context) {
    var inputs = [];
    part.appendChild(factorHeadings());
    FUELS.forEach(function (fuel) { part.appendChild(factorRow(fuel, draft, context, inputs)); });
    var source = ui.element("input");
    source.type = "text"; source.setAttribute("type", "text");
    source.setAttribute("aria-label", "Source of entered factors");
    source.value = draft.energy_factor_source || "";
    source.disabled = Boolean(context.readOnly);
    source.addEventListener("input", function () { draft.energy_factor_source = source.value; context.changed(); });
    part.appendChild(labelled("Source of entered factors", source));
    part.appendChild(ui.element("p", "phc-zone-option-help", FACTORS_NOTE));
    return function (program) { inputs.forEach(function (show) { show(program); }); };
  }

  function choice(field, draft, context, chosen) {
    var select = ui.element("select");
    select.setAttribute("aria-label", field.label);
    field.values.forEach(function (pair) {
      var option = ui.element("option", "", pair[1]);
      option.value = pair[0];
      select.appendChild(option);
    });
    select.value = draft[field.key];
    select.disabled = Boolean(context.readOnly);
    select.addEventListener("change", function () { 
      draft[field.key] = select.value; if (chosen) chosen(select.value); context.changed();
    });
    return labelled(field.label, select);
  }

  panel.segmentSettingsSection(NAMESPACE, {
    title: "Phius certification", order: 30,
    // `draft` is the stored payload, or {} for a Segment with none: a field it lacks shows its default. A stored
    // value the section does not offer is kept, so the choice shows none and its problem holds Save until the
    // user picks one, rather than being replaced unseen.
    render: function (segment, draft, context) {
      var part = ui.element("div");
      // A stored payload that is not an object cannot be edited here; it is kept as stored, and the dialog's
      // other sections still save.
      if (!draft || typeof draft !== "object" || Array.isArray(draft)) {
        part.appendChild(labelled("Settings", ui.element("span", "", "These settings cannot be read, so they are " +
          "kept as stored and the export refuses them.")));
        return part;
      }
      Object.keys(DEFAULTS).forEach(function (key) {
        if (!Object.prototype.hasOwnProperty.call(draft, key)) draft[key] = DEFAULTS[key];
      });
      var showFactors;
      FIELDS.forEach(function (field) {
        part.appendChild(choice(field, draft, context, field.key === "program" ?
          function (program) { showFactors(program); } : null));
      });
      part.appendChild(labelled("Number of floors", floorsInput(draft, context)));
      part.appendChild(ui.element("p", "phc-zone-option-help", floorsNote(segment)));
      showFactors = factorRows(part, draft, context);
      showFactors(draft.program);
      return part;
    },
    validate: function (draft) {
      var problems = FIELDS.filter(function (field) { return !offered(field, draft[field.key]); })
        .map(function (field) { return "Choose a " + field.label.toLowerCase() + "."; });
      if (floors(draft.number_of_floors) === undefined) {
        problems.push("Enter the number of floors as a whole number of 1 or more, or leave it blank.");
      }
      FUELS.forEach(function (fuel) {
        KINDS.forEach(function (kind) {
          if (factor(draft[fuel.key + "_" + kind.key], kind) !== undefined) return;
          problems.push("Enter the " + fuel.label + " " + kind.label + " as a number " +
            (kind.above ? "greater than 0" : "of 0 or more") + ", or leave it blank.");
        });
      });
      return problems;
    },
    collect: function (draft) {
      var payload = { number_of_floors: floors(draft.number_of_floors) };
      FIELDS.forEach(function (field) { payload[field.key] = draft[field.key]; });
      FUELS.forEach(function (fuel) {
        KINDS.forEach(function (kind) {
          var key = fuel.key + "_" + kind.key;
          payload[key] = factor(draft[key], kind);
        });
      });
      payload.energy_factor_source = String(draft.energy_factor_source || "").trim() || null;
      return payload;
    }
  });

  return { NAMESPACE: NAMESPACE, FIELDS: FIELDS, DEFAULTS: DEFAULTS, FUELS: FUELS, GRID_ELECTRICITY: GRID_ELECTRICITY,
    NOT_PUBLISHED: NOT_PUBLISHED };
});
