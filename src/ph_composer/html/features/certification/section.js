/* The Phius certification section of the Building Segment settings dialog (context/EXTENSIBILITY.md, "Building
   Segment settings"): the building category, certification program, building use, building status and building
   type of one Segment, each a choice, and its number of floors, a whole number or blank. It edits a draft of its
   namespace's payload, which Zones' Save sends with the dialog's other sections in one Undo step; the
   certification feature's validator checks it there too. A Segment with no settings shows the defaults, and Save
   sends all six once the user changes one. The values and defaults are Ruby's
   (features/certification/segment.rb and program.rb); this file only labels them. Under the number of floors it
   says how many Levels the Segment's Zones are on, Zones' own count (`usage.levels`), and never enters it: a
   Level is not always a full-height floor. */
PhComposerUI.define("features/certification/section", ["panel", "workspace"], function (panel, ui) {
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
    type: "new_construction", number_of_floors: null };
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

  function choice(field, draft, context) {
    var select = ui.element("select");
    select.setAttribute("aria-label", field.label);
    field.values.forEach(function (pair) {
      var option = ui.element("option", "", pair[1]);
      option.value = pair[0];
      select.appendChild(option);
    });
    select.value = draft[field.key];
    select.disabled = Boolean(context.readOnly);
    select.addEventListener("change", function () { draft[field.key] = select.value; context.changed(); });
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
      FIELDS.forEach(function (field) {
        part.appendChild(choice(field, draft, context));
      });
      part.appendChild(labelled("Number of floors", floorsInput(draft, context)));
      part.appendChild(ui.element("p", "phc-zone-option-help", floorsNote(segment)));
      return part;
    },
    validate: function (draft) {
      var problems = FIELDS.filter(function (field) { return !offered(field, draft[field.key]); })
        .map(function (field) { return "Choose a " + field.label.toLowerCase() + "."; });
      if (floors(draft.number_of_floors) === undefined) {
        problems.push("Enter the number of floors as a whole number of 1 or more, or leave it blank.");
      }
      return problems;
    },
    collect: function (draft) {
      var payload = { number_of_floors: floors(draft.number_of_floors) };
      FIELDS.forEach(function (field) { payload[field.key] = draft[field.key]; });
      return payload;
    }
  });

  return { NAMESPACE: NAMESPACE, FIELDS: FIELDS, DEFAULTS: DEFAULTS };
});
