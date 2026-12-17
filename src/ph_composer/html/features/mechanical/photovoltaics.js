/* Photovoltaics › Arrays: the Model's photovoltaic Arrays as an equipment table (equipment_table.js). Tag, the
   Building Segment that gets its production, chosen in place, its capacity in kW, its annual production in kWh a year,
   its location and utilization, each chosen in place, its utilization factor and the production it is credited, then
   Manufacturer, Model and Notes, which the Columns menu can hide. The factor is stored as a fraction and shown and
   entered as a percentage (the `percent` quantity). The credited production is the host's (`credited_kwh`) and read
   only.

   Utilization is one column over two stored choices: an on-site Array's method (an entered factor or METr's PV
   utilization calculator) and an off-site Array's kind. Each is one guarded update. The choice that does not apply,
   and a factor METr works out, stay stored: the factor is then muted and read only, and comes back on switching back.
   A record with no location is on site with an entered factor.

   An Array belongs to one Building Segment, which it names through photovoltaics.assign rather than an update: the
   assign takes it out of every other Segment in the same Undo step, and a refusal is a warning notice with the cell
   back at the Model's Segment. A value the export needs that is blank, and a Segment the export cannot use, are amber
   with the host's finding (context/CONTRACTS.md, "Mechanical equipment"). Delete takes the Array out of its Segment
   in the same step, so it asks for no replacement. */
PhComposerUI.define("features/mechanical/photovoltaics", ["panel", "workspace", "fields", "units",
  "unit_preferences", "features/zones/zone_options", "features/mechanical/systems",
  "features/mechanical/equipment_table"],
function (panel, ui, fields, units, preferences, zoneOptions, systems, equipment) {
  "use strict";
  var FEATURE = "ph_composer.mechanical", SYSTEM = FEATURE + ".photovoltaics";
  var SECTION = FEATURE + ".photovoltaics", LABEL = "Array";
  var SEGMENT = "building_segment_id", CAPACITY = "capacity_kw", PRODUCTION = "annual_production_kwh";
  var FACTOR = "utilization_factor", CREDITED = "credited_kwh", LOCATION = "location", UTILIZATION = "utilization";
  var METHOD = "onsite_method", KIND = "offsite_kind";
  var INCOMPLETE = "mechanical.pv_incomplete", NO_CAPACITY = "mechanical.pv_capacity_missing";
  var ACROSS = "mechanical.pv_across_segments", SEGMENT_FINDINGS = ["mechanical.pv_unassigned", ACROSS];
  var OFFSITE_CORE = "mechanical.pv_offsite_core", WRONG_METHOD = "mechanical.pv_utilization_method";
  var LOCATIONS = [{ value: "on_site", label: "On-site" }, { value: "off_site", label: "Off-site" }];
  var METHODS = [{ value: "entered", label: "Enter a factor" },
    { value: "calculator", label: "PV utilization calculator" }];
  var KINDS = [{ value: "owned", label: "Owned by the project" }, { value: "community", label: "Community" },
    { value: "virtual_ppa", label: "Virtual power purchase agreement" },
    { value: "recs", label: "Renewable energy certificates" }];
  var QUANTITIES = {
    capacity_kw: fields.with(fields.ELECTRIC_CAPACITY_KW, { label: "Capacity", allowBlank: true }),
    annual_production_kwh: fields.with(fields.ANNUAL_ENERGY_KWH, { label: "Annual production", allowBlank: true }),
    utilization_factor: fields.with(fields.PERCENT, { label: "Utilization factor", allowBlank: true }),
    credited_kwh: fields.with(fields.ANNUAL_ENERGY_KWH, { label: "Credited" })
  };
  var HELP = {
    annual_production_kwh: "The yearly total from PVWatts, before any utilization factor. Keep the PVWatts " +
      "report; Phius asks for it.",
    location: "Off-site: METr credits its production by its kind. Phius CORE takes on-site renewables only.",
    utilization: "PV utilization calculator: METr works out the factor. Phius asks for it for CORE residential.",
    utilization_factor: "The share of the production credited, for Enter a factor. CORE non-residential: 75%, or " +
      "the factor Phius gave you. ZERO on-site: 100%.",
    credited_kwh: "The annual production times the utilization factor. Blank where METr works it out."
  };
  var columns = [[SEGMENT, "Building Segment"], [CAPACITY, "Capacity"], [PRODUCTION, "Annual production"],
    [LOCATION, "Location"], [UTILIZATION, "Utilization"], [FACTOR, "Utilization factor"], [CREDITED, "Credited"]];

  function findings(record, codes) {
    return (record.findings || []).filter(function (found) { return codes.indexOf(found.code) >= 0; });
  }
  function label(choices, value) {
    var choice = choices.filter(function (entry) { return entry.value === value; })[0];
    return choice ? choice.label : "";
  }
  /* Where the Array is and how its utilization is found; a record with none is on site with an entered factor. */
  function location(record) { return record.values[LOCATION] || "on_site"; }
  function onSite(record) { return location(record) === "on_site"; }
  function method(record) { return record.values[METHOD] || "entered"; }
  function entered(record) { return onSite(record) && method(record) === "entered"; }
  function utilizationLabel(record) {
    return onSite(record) ? label(METHODS, method(record)) : label(KINDS, record.values[KIND]);
  }
  /* The finding a value's cell carries: a blank production or one of 0, a blank entered factor and a missing off-site
     kind leave the Array out; a blank capacity is noted and the Array still exports; the program checks mark the
     location and the utilization. */
  function cellFinding(record, field) {
    var value = record.values[field], blank = value === null || value === undefined;
    if (field === CAPACITY) return findings(record, [NO_CAPACITY])[0];
    if (field === LOCATION) return findings(record, [OFFSITE_CORE])[0];
    if (field === UTILIZATION) {
      return onSite(record) ? findings(record, [WRONG_METHOD])[0] :
        (record.values[KIND] ? null : findings(record, [INCOMPLETE])[0]);
    }
    if (field === PRODUCTION && (blank || value <= 0) || field === FACTOR && blank && entered(record)) {
      return findings(record, [INCOMPLETE])[0];
    }
    return null;
  }
  function searchText(record) {
    var values = record.values;
    return [values.name, record.building_segment, label(LOCATIONS, location(record)), utilizationLabel(record),
      values.manufacturer, values.model, values.notes].filter(Boolean).join(" ");
  }

  function Arrays(root, context) {
    var self = this;
    this.state = null;
    var table = this.table = new equipment.EquipmentTable(root, context, {
      section: SECTION, label: LABEL, className: "mech-photovoltaics", locate: "photovoltaic_ids",
      columns: columns, editable: [CAPACITY, PRODUCTION, FACTOR],
      inventory: {
        quantities: QUANTITIES,
        validate: function (field, entered) {
          if (entered === null) return "";
          if (field === CAPACITY && !(entered > 0)) return "Enter a number above 0, or leave it blank.";
          if (field === PRODUCTION && entered < 0) return "Enter 0 or more, or leave it blank.";
          if (field === FACTOR && (entered < 0 || entered > 1)) return "Enter a percentage from 0 to 100.";
          return "";
        },
        rawValue: function (row, field) { return equipment.stored(row.record, field); },
        readOnly: function (cell) { return cell.field === FACTOR && !entered(cell.row.record); },
        afterCell: function (td, row, field) { self.markCell(td, row.record, field); },
        header: function (th, field) {
          if (HELP[field]) ui.tooltip(th.querySelector(".phc-th-label"), HELP[field]);
        },
        placeholder: "Tag, model or Segment", search: searchText,
        defaultWidths: { building_segment_id: 170, capacity_kw: 112, annual_production_kwh: 200, location: 120,
          utilization: 250, utilization_factor: 160, credited_kwh: 128 },
        columnMenus: { sort: ["name", SEGMENT, CAPACITY, PRODUCTION, LOCATION, UTILIZATION, FACTOR, CREDITED,
          "manufacturer", "model", "notes"], filter: ["name", SEGMENT, LOCATION, UTILIZATION, "manufacturer",
          "model"] },
        value: function (record, field) { return self.value(record, field); }
      },
      cell: function (td, row, field) {
        if (field === SEGMENT) { self.segmentCell(td, row.record); return true; }
        if (field === CREDITED) { self.creditedCell(td, row.record); return true; }
        if (field === LOCATION) { self.locationCell(td, row.record); return true; }
        if (field === UTILIZATION) { self.utilizationCell(td, row.record); return true; }
        return false;
      } });
    this.inventory = table.inventory;
    this.create = table.create;
  }
  /* A value as the table sorts and filters it: the Segment by its name, the credited production from the host. */
  Arrays.prototype.value = function (record, field) {
    if (field === SEGMENT) return record.building_segment || "None";
    if (field === CREDITED) return record.credited_kwh;
    if (field === LOCATION) return label(LOCATIONS, location(record));
    if (field === UTILIZATION) return utilizationLabel(record);
    return record.values[field];
  };
  /* On-site or Off-site, one guarded update. The method, kind and factor stay stored either way. */
  Arrays.prototype.locationCell = function (td, record) {
    var table = this.table;
    equipment.choiceCell(td, { choices: LOCATIONS, value: location(record), disabled: table.busy(),
      label: record.values.name + " Location", choose: function (chosen) {
        table.choose(record, { location: chosen }, { location: equipment.stored(record, LOCATION) });
      } });
    this.markCell(td, record, LOCATION);
  };
  /* An on-site Array's method, or an off-site Array's kind, one guarded update of that choice. An off-site Array
     with no kind yet offers "Choose a kind" until one is chosen. */
  Arrays.prototype.utilizationCell = function (td, record) {
    var table = this.table, field = onSite(record) ? METHOD : KIND;
    var choices = onSite(record) ? METHODS : KINDS, value = onSite(record) ? method(record) : record.values[KIND];
    if (!value) choices = [{ value: "", label: "Choose a kind" }].concat(choices);
    equipment.choiceCell(td, { choices: choices, value: value || "", disabled: table.busy(),
      label: record.values.name + " Utilization", choose: function (chosen) {
        if (!chosen) return;
        table.choose(record, { [field]: chosen }, { [field]: equipment.stored(record, field) });
      } });
    this.markCell(td, record, UTILIZATION);
  };
  /* The Segment chosen in place from the Model's Segments, in its colour, or None. A choice sends one assign; while
     anything holds the table the choice is refused with its reason. A Segment the options no longer list stays
     shown by its name until the user chooses another. An Array a metadata write left in two Segments shows neither,
     so choosing either one sends the assign that takes it out of the other. */
  Arrays.prototype.segmentCell = function (td, record) {
    var table = this.table, options = zoneOptions.read(this.state), current = record.building_segment_id || "";
    var across = findings(record, [ACROSS])[0];
    var segments = zoneOptions.list(options, "building_segment").slice().sort(function (a, b) {
      return ui.compareText(a.values.name, b.values.name);
    });
    var choices = [{ value: "", label: "None" }].concat(segments.map(function (segment) {
      return { value: segment.id, label: segment.values.name };
    }));
    if (across) {
      current = ACROSS;
      choices.unshift({ value: ACROSS, label: "Several Building Segments" });
    } else if (current && !segments.some(function (segment) { return segment.id === current; })) {
      choices.push({ value: current, label: record.building_segment || "Missing Building Segment" });
    }
    var select = equipment.choiceCell(td, { choices: choices, value: current, disabled: table.busy(),
      label: record.values.name + " Building Segment", choose: function (chosen) {
        if (!table.allowed()) { table.changed(); return; }
        table.cells.run(SECTION + ".assign", { id: record.id, building_segment_id: chosen || null });
        table.changed();
      } });
    var chosen = !across && zoneOptions.find(options, "building_segment", current);
    zoneOptions.paint(select, chosen && chosen.values.colour);
    var found = findings(record, SEGMENT_FINDINGS)[0];
    td.classList.toggle("mech-missing", Boolean(found));
    ui.tooltip(td, found ? found.message : "");
  };
  /* The production credited, the host's, under the header's unit; a dash with what is missing while it is not known.
     It is worked out, so it takes no edit. */
  Arrays.prototype.creditedCell = function (td, record) {
    var credited = record.credited_kwh, known = credited !== null && credited !== undefined;
    var quantity = QUANTITIES.credited_kwh;
    td.textContent = known ? units.format(credited, quantity, units.profile(quantity, preferences.current()),
      { showUnit: false }) : "—";
    td.classList.add("mech-credited");
    td.classList.toggle("mech-muted", !known);
    ui.tooltip(td, known ? "" : entered(record) ? "Enter its annual production and utilization factor." :
      "METr works out the production credited.");
  };
  /* A value's or a choice's finding, amber. A factor METr works out is muted and says so; the typed one stays. */
  Arrays.prototype.markCell = function (td, record, field) {
    if ([CAPACITY, PRODUCTION, FACTOR, LOCATION, UTILIZATION].indexOf(field) < 0) return;
    var found = cellFinding(record, field), worked = field === FACTOR && !entered(record);
    td.classList.toggle("mech-missing", Boolean(found));
    td.classList.toggle("mech-muted", worked);
    ui.tooltip(td, found ? found.message : worked ? (onSite(record) ? "METr's PV utilization calculator works " +
      "out the factor. The typed one is kept for Enter a factor." : "METr credits an off-site Array by its kind. " +
      "The typed factor is kept for On-site.") : "");
  };
  Arrays.prototype.render = function (state, shown) { this.state = state; this.table.render(state, shown); };
  Arrays.prototype.guard = function () { return this.table.guard(); };
  Arrays.prototype.accepts = function (intent) { return this.table.accepts(intent); };
  Arrays.prototype.navigate = function (intent) { this.table.navigate(intent); };
  Arrays.prototype.dispose = function () { this.table.dispose(); };

  systems.system({ id: SYSTEM, label: "Photovoltaics", order: 70 });
  systems.table({ system: SYSTEM, id: SECTION, label: "Arrays", order: 10,
    build: function (surface, context) { return new Arrays(surface, context); } });
  return { Arrays: Arrays, SECTION: SECTION, SYSTEM: SYSTEM };
});
