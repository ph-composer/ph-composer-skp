/* The Phius certification section of the Building Segment settings dialog (context/EXTENSIBILITY.md, "Building
   Segment settings"): the building category, certification program, building use, building status and building
   type of one Segment, each a choice, its number of floors, a whole number or blank, and the source energy and CO2e
   factor of each fuel, blank for the program's, and the performance limits, each typed from the project's Phius
   calculator with a note on where it comes from, or the four space conditioning ones left to METr to calculate from
   climate data. It edits a draft of its
   namespace's payload, which Zones' Save sends with the dialog's other sections in one Undo step; the
   certification feature's validator checks it there too. A Segment with no settings shows the defaults, and Save
   sends every field once the user changes one. The values and defaults are Ruby's
   (features/certification/segment.rb, program.rb, energy_factors.rb and limits.rb); this file only labels them, and
   shows the program's factors and honeybee-ph's default limits in the blank fields. Under the number of floors it
   says how many Levels the Segment's Zones are on, Zones' own count (`usage.levels`), and never enters it: a
   Level is not always a full-height floor. */
PhComposerUI.define("features/certification/section", ["panel", "workspace", "units", "unit_preferences",
  "fields", "table_views"],
function (panel, ui, units, preferences, fields, tableViews) {
  "use strict";
  var NAMESPACE = "ph_composer.certification.segment";
  var CERTIFIED_LABEL = "Included in Passive House certification";
  var CERTIFIED_NOTE = "Faces shared by two certified Segments export as Zone 1 (left out of envelope area). " +
    "Uncheck for a conditioned non-certified neighbour: shared Faces export as Space with the same inner " +
    "conditions (in envelope area). A non-certified Building Segment gets no METr or WUFI-Passive case of its own.";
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
  var DEFAULTS = { certified: true, category: "residential", program: "phius_2021_core", use: "residential",
    status: "in_planning", type: "new_construction", number_of_floors: null, electricity_source_energy: null,
    electricity_co2e_g_kwh: null, natural_gas_source_energy: null, natural_gas_co2e_g_kwh: null,
    lpg_source_energy: null, lpg_co2e_g_kwh: null, energy_factor_source: null, limits_from: "entered",
    heating_demand_kwh_m2: null, cooling_demand_kwh_m2: null, heating_load_w_m2: null, cooling_load_w_m2: null,
    source_energy_kwh_person: null, source_energy_kwh_m2: null, heating_demand_note: null, cooling_demand_note: null,
    heating_load_note: null, cooling_load_note: null, source_energy_per_person_note: null,
    source_energy_per_floor_area_note: null };
  // Each fuel's label and the factors every program shares; grid electricity's source energy factor is the program's.
  var FUELS = [
    { key: "electricity", label: "Grid electricity", co2e_g_kwh: 680 },
    { key: "natural_gas", label: "Natural gas", source_energy: 1.1, co2e_g_kwh: 250 },
    { key: "lpg", label: "LPG", source_energy: 1.1, co2e_g_kwh: 270 }
  ];
  // By program, for a site in the United States. Phius 2015 has none: its Segments export PH-Composer's 1.8.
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
  // Where the four space conditioning limits come from, and each limit: a blank one exports `default`, honeybee-ph's.
  var LIMITS_FROM = [["entered", "Entered here"], ["climate_data", "Calculate from climate data in METr"]];
  var SPACE_CONDITIONING = [
    { id: "heating_demand", label: "Annual heating demand", field: "heating_demand_kwh_m2", note: "heating_demand_note",
      unit: fields.ENERGY_PER_AREA, default: 15 },
    { id: "cooling_demand", label: "Annual cooling demand", field: "cooling_demand_kwh_m2", note: "cooling_demand_note",
      unit: fields.ENERGY_PER_AREA, default: 15 },
    { id: "heating_load", label: "Peak heating load", field: "heating_load_w_m2", note: "heating_load_note",
      unit: fields.LOAD_PER_AREA, default: 10 },
    { id: "cooling_load", label: "Peak cooling load", field: "cooling_load_w_m2", note: "cooling_load_note",
      unit: fields.LOAD_PER_AREA, default: 10 }
  ];
  // Per person for a residential Segment, per floor area for a non-residential one, each in its own fields.
  var SOURCE_ENERGY = {
    residential: { id: "source_energy_per_person", label: "Source energy", field: "source_energy_kwh_person",
      note: "source_energy_per_person_note", unit: fields.ENERGY_PER_PERSON, default: null },
    non_residential: { id: "source_energy_per_floor_area", label: "Source energy", field: "source_energy_kwh_m2",
      note: "source_energy_per_floor_area_note", unit: fields.ENERGY_PER_AREA, default: null }
  };
  var LIMITS_NOTE = "Cite the source of each limit you enter from the project's Phius calculator. With Entered here, " +
    "a blank space conditioning limit exports the default shown, which is not the project's. The source energy " +
    "limit goes to the export report only in both modes.";
  var CALCULATED_NOTE = "This choice does not block export. In METr, Check data will stop until you supply " +
    "heating degree days (base 65°F), cooling degree days (base 50°F) and the marginal state electricity price. " +
    "After import, select the approved station for this project and verify all three values. For Phius 2024 " +
    "custom climate data, go to PH Case > Target Data, choose User defined and enter the verified limits from the " +
    "project-specific Phius calculator.";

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

  /* An entered limit: null when blank, the number when 0 or more, or undefined for text or a negative number. */
  function limit(value) {
    if (value === null || value === undefined) return null;
    return typeof value === "number" && isFinite(value) && value >= 0 ? value : undefined;
  }

  /* A typed limit in the unit it was drawn in, as stored: null when blank, else the text where it could not be read. */
  function readLimit(text, field, settings) {
    if (String(text).trim() === "") return null;
    var parsed = units.parse(text, field, units.parseContext(field, settings));
    return parsed.ok && typeof parsed.value === "number" ? parsed.value : text;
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

  function textInput(name, value, disabled, inputmode) {
    var input = ui.element("input");
    input.type = "text"; input.setAttribute("type", "text");
    if (inputmode) input.setAttribute("inputmode", inputmode);
    input.setAttribute("aria-label", name);
    input.value = value;
    input.disabled = disabled;
    ui.tooltip(input, name);
    return input;
  }

  /* One limit's row: its value in the user's unit, the unit in the label, and the note on where it comes from. Returns
     the row, a function that greys it out while METr calculates it, and one that sets a value that cannot be read back
     to the last one that could, so a row the user can no longer edit never holds Save. */
  function limitRow(spec, draft, context) {
    var settings = units.profile(spec.unit, preferences.current()), unit = units.displayUnit(spec.unit, settings);
    var shown = function (value) {
      return typeof value === "number" ? units.formatExact(value, spec.unit, settings) : String(value || "");
    };
    var value = draft[spec.field], line = ui.element("span", "phc-segment-settings-values");
    var lastValid = limit(value) === undefined ? null : limit(value);
    var input = textInput(spec.label + " limit", shown(value), Boolean(context.readOnly), "decimal");
    input.size = 6;
    if (spec.default !== null) {
      input.setAttribute("placeholder", units.format(spec.default, spec.unit, settings, { showUnit: false }));
    }
    input.addEventListener("input", function () {
      draft[spec.field] = readLimit(input.value, spec.unit, settings);
      if (limit(draft[spec.field]) !== undefined) lastValid = draft[spec.field];
      context.changed();
    });
    var note = textInput(spec.label + " source", draft[spec.note] || "", Boolean(context.readOnly));
    note.addEventListener("input", function () { draft[spec.note] = note.value; context.changed(); });
    line.appendChild(input);
    line.appendChild(note);
    function settle() {
      if (limit(draft[spec.field]) !== undefined) return;
      draft[spec.field] = lastValid;
      input.value = shown(lastValid);
    }
    return { row: labelled(spec.label + (unit ? ", " + unit : ""), line), settle: settle, calculated: function (on) {
      if (on) settle();
      input.disabled = Boolean(context.readOnly) || on; note.disabled = Boolean(context.readOnly) || on;
    } };
  }

  /* The choice of where the space conditioning limits come from, one row per limit and the notes. The source energy
     row follows the category chosen. */
  function limitRows(part, draft, context) {
    var select = ui.element("select");
    select.setAttribute("aria-label", "Space conditioning limits");
    LIMITS_FROM.forEach(function (pair) {
      var option = ui.element("option", "", pair[1]);
      option.value = pair[0];
      select.appendChild(option);
    });
    select.value = draft.limits_from;
    select.disabled = Boolean(context.readOnly);
    part.appendChild(labelled("Space conditioning limits", select));
    var calculatedNote = ui.element("p", "phc-zone-option-help", CALCULATED_NOTE);
    part.appendChild(calculatedNote);
    var headings = ui.element("span", "phc-segment-settings-values");
    ["Limit", "Source"].forEach(function (heading) {
      headings.appendChild(ui.element("span", "phc-segment-settings-heading", heading));
    });
    part.appendChild(labelled("Performance limits", headings));
    var rows = SPACE_CONDITIONING.map(function (spec) {
      var made = limitRow(spec, draft, context);
      part.appendChild(made.row);
      return made;
    });
    var sourceEnergy = ui.element("div"), sourceRow = null;
    part.appendChild(sourceEnergy);
    part.appendChild(ui.element("p", "phc-zone-option-help", LIMITS_NOTE));
    function showNote() {
      calculatedNote.hidden = draft.certified !== true || draft.limits_from !== "climate_data";
    }
    function showFrom(from) {
      showNote();
      rows.forEach(function (made) { made.calculated(from === "climate_data"); });
    }
    select.addEventListener("change", function () {
      draft.limits_from = select.value; showFrom(select.value); context.changed();
    });
    showFrom(draft.limits_from);
    function showSourceEnergy(category) {
      if (sourceRow) sourceRow.settle();
      sourceEnergy.textContent = "";
      var spec = SOURCE_ENERGY[category];
      sourceRow = spec ? limitRow(spec, draft, context) : null;
      if (sourceRow) sourceEnergy.appendChild(sourceRow.row);
    }
    return { showNote: showNote, showSourceEnergy: showSourceEnergy };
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

  function certifiedRow(draft, context, scopeChanged) {
    var box = ui.element("input");
    box.type = "checkbox"; box.setAttribute("type", "checkbox"); box.checked = draft.certified === true;
    box.setAttribute("aria-label", "In certification scope");
    box.disabled = Boolean(context.readOnly);
    box.addEventListener("change", function () {
      draft.certified = box.checked;
      scopeChanged();
      context.changed();
    });
    var label = ui.element("label", "phc-segment-joins");
    label.appendChild(box);
    label.appendChild(ui.element("span", "", CERTIFIED_LABEL));
    return labelled("Certification scope", label);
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
      var showFactors, limits;
      part.appendChild(certifiedRow(draft, context, function () { limits.showNote(); }));
      part.appendChild(ui.element("p", "phc-zone-option-help", CERTIFIED_NOTE));
      var follow = { program: function (program) { showFactors(program); },
        category: function (category) { limits.showSourceEnergy(category); } };
      FIELDS.forEach(function (field) { part.appendChild(choice(field, draft, context, follow[field.key] || null)); });
      part.appendChild(labelled("Number of floors", floorsInput(draft, context)));
      part.appendChild(ui.element("p", "phc-zone-option-help", floorsNote(segment)));
      showFactors = factorRows(part, draft, context);
      showFactors(draft.program);
      limits = limitRows(part, draft, context);
      limits.showSourceEnergy(draft.category);
      return part;
    },
    validate: function (draft) {
      var problems = FIELDS.filter(function (field) { return !offered(field, draft[field.key]); })
        .map(function (field) { return "Choose a " + field.label.toLowerCase() + "."; });
      if (typeof draft.certified !== "boolean") {
        problems.unshift("Choose whether this Building Segment is in certification scope.");
      }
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
      if (!LIMITS_FROM.some(function (pair) { return pair[0] === draft.limits_from; })) {
        problems.push("Choose where the space conditioning limits come from.");
      }
      SPACE_CONDITIONING.concat([SOURCE_ENERGY.residential, SOURCE_ENERGY.non_residential]).forEach(function (spec) {
        if (limit(draft[spec.field]) !== undefined) return;
        problems.push("Enter the " + spec.label.toLowerCase() + " limit as a number of 0 or more, or leave it blank.");
      });
      return problems;
    },
    collect: function (draft) {
      var payload = { certified: Boolean(draft.certified), number_of_floors: floors(draft.number_of_floors) };
      FIELDS.forEach(function (field) { payload[field.key] = draft[field.key]; });
      FUELS.forEach(function (fuel) {
        KINDS.forEach(function (kind) {
          var key = fuel.key + "_" + kind.key;
          payload[key] = factor(draft[key], kind);
        });
      });
      payload.energy_factor_source = String(draft.energy_factor_source || "").trim() || null;
      payload.limits_from = draft.limits_from;
      SPACE_CONDITIONING.concat([SOURCE_ENERGY.residential, SOURCE_ENERGY.non_residential]).forEach(function (spec) {
        payload[spec.field] = limit(draft[spec.field]);
        payload[spec.note] = String(draft[spec.note] || "").trim() || null;
      });
      return payload;
    }
  });

  tableViews.heading("ph_composer.zones", { id: "ph_composer.certification.scope", order: 15,
    segmentHeading: function (segment) {
      var stored = (segment.extension_data || {})[NAMESPACE];
      if (!stored || stored.schema_version !== 1 || !stored.payload || stored.payload.certified !== false) return null;
      return { tags: [{ text: "Not certified", tooltip: segment.values.name + " is not certified: it has no METr or " +
        "WUFI-Passive case of its own, and Faces it shares with a certified Building Segment export there as Space " +
        "with the same inner conditions (code -3, included in envelope area)." }] };
    } });

  return { NAMESPACE: NAMESPACE, FIELDS: FIELDS, DEFAULTS: DEFAULTS, FUELS: FUELS, GRID_ELECTRICITY: GRID_ELECTRICITY,
    NOT_PUBLISHED: NOT_PUBLISHED, LIMITS_FROM: LIMITS_FROM, SPACE_CONDITIONING: SPACE_CONDITIONING,
    SOURCE_ENERGY: SOURCE_ENERGY };
});
