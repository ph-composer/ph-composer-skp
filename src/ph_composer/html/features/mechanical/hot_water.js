/* Hot Water › Systems: the Model's Hot Water Systems as an equipment table (equipment_table.js). Tag, the Zones each
   serves, its tap points and fixture route allowances, the Heaters and Tanks that name it, its piping calculation
   method, its fixtures with the number a user-defined choice takes, then Manufacturer, Model and Notes. Another
   feature may contribute columns (html/table_contributions.js). A System serving Zones that another System also
   serves in one Building Segment is pooled downstream; that note, from the rows' findings, sits beneath the table.
   Delete offers a replacement for the Zones, Heaters and Tanks that name it, and clearing only while no Heater or
   Tank does.

   The Hot Water subtab's Heaters and Tanks pills (hot_water_heaters.js, hot_water_tanks.js) share `systemCell`, the
   System a Heater or Tank names, chosen in place. */
PhComposerUI.define("features/mechanical/hot_water", ["panel", "snapshot", "workspace", "sections/colour_by",
  "features/mechanical/systems", "features/mechanical/serves", "features/mechanical/equipment_table",
  "fields", "units", "record_form", "inventory_forms"],
function (panel, snapshot, ui, colourBy, systems, serves, equipment, fields, units, RecordForm, forms) {
  "use strict";
  var FEATURE = "ph_composer.mechanical", SYSTEM = FEATURE + ".hot_water";
  var SECTION = FEATURE + ".hot_water_systems", LABEL = "Hot Water System";
  var SECTIONS = { systems: SECTION, heaters: FEATURE + ".hot_water_heaters", tanks: FEATURE + ".hot_water_tanks" };
  var BY_HOT_WATER_SYSTEM = FEATURE + ".by_hot_water_system";
  var POOLED = "mechanical.hot_water_pooled", METHOD_MIXED = "mechanical.hot_water_method_mixed";
  var ALLOWANCES = "fixture_route_allowances_m";
  var FIXTURES = "fixture_effectiveness", EFFECTIVENESS = "fixture_effectiveness_value";
  var FIXTURES_LOST = "mechanical.hot_water_fixtures_not_exported", USER_DEFINED = "user_defined";
  var ROUTE_LENGTH = fields.with(fields.LENGTH_M, { allowZero: false });
  // PHX's four piping calculation methods (PhxHotWaterPipingCalcMethod), stored as their numbers.
  var METHODS = [{ value: "", label: "None" }, { value: "1", label: "Individual pipes (simplified)" },
    { value: "2", label: "Hot water calculator (simplified)" }, { value: "3", label: "Piping per unit" },
    { value: "4", label: "Piping per floor" }];
  /* The fixture choices (features/mechanical/hot_water/fixtures.rb) and the number PHX writes for each fixed one; no
     choice exports as low flow. */
  var FIXTURE_CHOICES = [{ value: "", label: "Low flow (default)", number: 0.95 },
    { value: "standard_flow", label: "Standard flow", number: 1 },
    { value: "low_flow", label: "Low flow", number: 0.95 },
    { value: USER_DEFINED, label: "User defined" }];
  var FIXTURE_NUMBER = fields.with(fields.FRACTION, { label: "Fixture effectiveness", allowZero: false, min: 0,
    max: 1 });
  var columns = [["serves", "Serves"], ["number_tap_points", "Tap points"], [ALLOWANCES, "Fixture route allowances"],
    ["heaters", "Heaters"],
    ["tanks", "Tanks"], ["piping_calc_method", "Calculation method"], [FIXTURES, "Fixtures"],
    [EFFECTIVENESS, "Fixture effectiveness"]];

  function fixtureChoice(record) {
    var chosen = equipment.stored(record, FIXTURES) || "";
    return FIXTURE_CHOICES.filter(function (entry) { return entry.value === chosen; })[0] || FIXTURE_CHOICES[0];
  }
  function names(records) {
    return records.map(function (record) { return record.values.name; }).sort(ui.compareText);
  }
  function findings(record, code) {
    return (record.findings || []).filter(function (found) { return found.code === code; });
  }

  /* The System a Heater or Tank names, chosen in place from the Model's Systems: one guarded update through
     `table`, its refusal a notice and the cell back at the Model's value. */
  function systemCell(table, td, record, state) {
    var choices = ((snapshot.value(state, SECTION) || {}).records || []).slice().sort(function (a, b) {
      return ui.compareText(a.values.name, b.values.name);
    }).map(function (system) { return { value: system.id, label: system.values.name }; });
    var current = record.values.hot_water_system_id;
    if (!choices.some(function (choice) { return choice.value === current; })) {
      choices.unshift({ value: current, label: "Missing Hot Water System" });
    }
    equipment.choiceCell(td, { choices: choices, value: current, disabled: table.busy(),
      label: record.values.name + " Hot Water System", choose: function (chosen) {
        table.choose(record, { hot_water_system_id: chosen }, { hot_water_system_id: current });
      } });
  }
  /* The name of the System a Heater or Tank names, as its column sorts and filters it. */
  function systemName(state, id) {
    var system = ((snapshot.value(state, SECTION) || {}).records || []).filter(function (entry) {
      return entry.id === id;
    })[0];
    return system ? system.values.name : "";
  }

  function RouteAllowancesForm(session, send) {
    RecordForm.call(this, session, send, { title: "Fixture route allowances", className: "mech-fixture-routes",
      action: SECTION + ".update",
      label: SECTION + "-fixture-routes", submitLabel: "Save allowances", pendingText: "Saving...",
      failureText: "The allowances were not saved.", changed: function () { panel.repaint(); } });
    var self = this;
    this.form.appendChild(ui.element("p", "", "Enter one length per line. Clear the field to remove the allowances."));
    var label = ui.element("label");
    this.lengthLabel = ui.element("span", "", "Lengths");
    this.lengths = ui.element("textarea");
    this.lengths.rows = 5;
    label.appendChild(this.lengthLabel);
    label.appendChild(this.lengths);
    this.form.appendChild(label);
    this.lengths.addEventListener("input", function () { self.error.textContent = ""; });
    this.finish();
  }
  RecordForm.extend(RouteAllowancesForm);
  RouteAllowancesForm.prototype.open = function (record) {
    this.record = record;
    this.profile = units.profile(ROUTE_LENGTH);
    this.original = (record.values[ALLOWANCES] || []).map(function (value) {
      return units.formatExact(value, ROUTE_LENGTH, this.profile);
    }, this);
    var unit = units.displayUnit(ROUTE_LENGTH, this.profile);
    this.lengthLabel.textContent = "Lengths (" + unit + ")";
    this.lengths.value = this.original.join("\n");
    this.error.textContent = "";
    this.submitButton.disabled = false;
    this.cancel.disabled = false;
    this.lengths.disabled = false;
    this.show();
    this.lengths.focus();
  };
  RouteAllowancesForm.prototype.submit = function () {
    if (!this.enabled || this.busy()) return;
    var lines = this.lengths.value.split("\n").map(function (text) { return text.trim(); }).filter(Boolean);
    var previous = equipment.stored(this.record, ALLOWANCES), values = [];
    var context = units.parseContext(ROUTE_LENGTH, this.profile);
    for (var index = 0; index < lines.length; index += 1) {
      if (lines[index] === this.original[index]) {
        values.push(previous[index]);
        continue;
      }
      var parsed = units.parse(lines[index], ROUTE_LENGTH, context);
      if (!parsed.ok || !(parsed.value > 0)) {
        this.error.textContent = "Enter a positive length for route " + (index + 1) + ".";
        return;
      }
      values.push(parsed.value);
    }
    this.run({ id: this.record.id, values: { [ALLOWANCES]: values.length ? values : null },
      expected_values: { [ALLOWANCES]: previous } });
    this.lengths.disabled = this.busy();
  };
  RouteAllowancesForm.prototype.refresh = function (state) {
    var outcome = forms.refreshForm(this, state, SECTION);
    if (!outcome) return;
    this.lengths.disabled = false;
    this.submitButton.disabled = false;
    if (outcome.status === "completed") this.hide();
  };
  RouteAllowancesForm.prototype.dispose = function () { this.enabled = false; this.withdraw(); };

  function Systems(root, context) {
    var self = this, session = context.session, send = context.send;
    this.members = { heaters: [], tanks: [] };
    this.picker = new serves.Picker(session, send, { slot: "hot_water_system_id", family: LABEL,
      notify: panel.notify, changed: function () { panel.repaint(); } });
    this.triggers = Object.create(null);
    this.allowances = new RouteAllowancesForm(session, send);
    this.fixtures = new equipment.VariantForm(session, send, { section: SECTION, label: SECTION + "-fixtures",
      key: FIXTURES, word: "Fixtures", choices: FIXTURE_CHOICES, positive: [EFFECTIVENESS],
      values: { [EFFECTIVENESS]: { label: "Fixture effectiveness", field: FIXTURE_NUMBER } },
      fields: { [USER_DEFINED]: [EFFECTIVENESS] }, none: "", changed: function () { panel.repaint(); } });
    var toggles = new colourBy.HeaderToggles({ serves: { mode: BY_HOT_WATER_SYSTEM } });
    var table = this.table = new equipment.EquipmentTable(root, context, {
      section: SECTION, label: LABEL, className: "mech-hot-water-systems", locate: "hot_water_system_ids",
      columns: columns, editable: ["number_tap_points", "piping_calc_method", EFFECTIVENESS],
      replacement: { replacement: true, usedOn: "Zone, Heater and Tank",
        // Heaters and Tanks need a System, so clearing is offered only while none names this one.
        allowClear: function (record) { return !record.heater_count && !record.tank_count; },
        usage: function (state, id) { return self.usage(id); } },
      parts: [this.picker], forms: [this.allowances, this.fixtures], repainted: function () { self.repainted(); },
      inventory: {
        quantities: { [EFFECTIVENESS]: FIXTURE_NUMBER },
        selectFields: { piping_calc_method: METHODS },
        normalize: function (field, text) {
          if (field === "number_tap_points") return equipment.wholeNumber(text, 1, true);
          if (field === "piping_calc_method") {
            return equipment.choice(METHODS, text, function (value) { return value === "" ? null : Number(value); });
          }
          return undefined;
        },
        placeholder: "Tag, model or Zone",
        search: function (record) {
          var values = record.values;
          return [values.name, values.manufacturer, values.model, values.notes].concat((record.zones || []).map(
            function (zone) { return zone.name; })).filter(Boolean).join(" ");
        },
        defaultWidths: { serves: 220, number_tap_points: 100, [ALLOWANCES]: 180, heaters: 150, tanks: 150,
          piping_calc_method: 250, [FIXTURES]: 176, [EFFECTIVENESS]: 170 },
        columnMenus: { sort: ["name", "serves", "number_tap_points", "heaters", "tanks", "manufacturer", "model",
          "notes"], filter: ["name", "piping_calc_method", FIXTURES, "manufacturer", "model"] },
        readOnly: function (cell) {
          return cell.field === EFFECTIVENESS && fixtureChoice(cell.row.record).value !== USER_DEFINED;
        },
        headerActions: function (field, state) { return toggles.actions(state, field); },
        value: function (record, field) { return self.value(record, field); },
        afterCell: function (td, row, field) {
          if (field === "piping_calc_method") self.badge(td, row.record, METHOD_MIXED);
          if (field === EFFECTIVENESS) self.markEffectiveness(td, row.record);
        }
      },
      cell: function (td, row, field) {
        if (field === "serves") { self.servesCell(td, row.record); return true; }
        if (field === ALLOWANCES) { self.allowancesCell(td, row.record); return true; }
        if (field === FIXTURES) { self.fixturesCell(td, row.record); return true; }
        if (field === "heaters" || field === "tanks") { self.membersCell(td, row.record, field); return true; }
        return false;
      } });
    this.note = ui.element("p", "mech-table-note");
    this.note.setAttribute("role", "status");
    root.appendChild(this.note);
    this.inventory = table.inventory;
    this.create = table.create;
  }
  /* The Heaters or Tanks naming a System. */
  Systems.prototype.membersOf = function (record, kind) {
    return this.members[kind].filter(function (member) { return member.values.hot_water_system_id === record.id; });
  };
  Systems.prototype.value = function (record, field) {
    if (field === "serves") return (record.zones || []).map(function (zone) { return zone.name; }).join(", ");
    if (field === "heaters" || field === "tanks") return names(this.membersOf(record, field)).join(", ");
    if (field === FIXTURES) return fixtureChoice(record).label;
    var stored = record.values[field];
    return field === "piping_calc_method" ? (stored === null || stored === undefined ? "" : String(stored)) : stored;
  };
  /* What a System's delete moves: the Zones it serves, and the Heaters and Tanks that name it. */
  Systems.prototype.usage = function (id) {
    var record = this.table.records.filter(function (entry) { return entry.id === id; })[0];
    if (!record) return { count: 0, description: "" };
    var zones = record.zones || [], members = names(this.membersOf(record, "heaters"))
      .concat(names(this.membersOf(record, "tanks")));
    var parts = [];
    if (zones.length) parts.push("Serves " + zones.map(function (zone) { return zone.name; }).join(", ") + ".");
    if (members.length) {
      parts.push(members.join(", ") + (members.length === 1 ? " names it" : " name it") +
        ", so a replacement System takes " + (members.length === 1 ? "it" : "them") + " over.");
    }
    return { count: zones.length + (record.heater_count || 0) + (record.tank_count || 0),
      description: parts.join(" ") };
  };
  Systems.prototype.servesCell = function (td, record) {
    var self = this, table = this.table;
    var button = serves.chips(record, function (trigger) {
      if (table.allowed()) self.picker.open(record, trigger, table.layer(trigger));
    });
    button.disabled = this.inventory.busy();
    td.replaceChildren(button);
    td.classList.add("mech-serves");
    this.triggers[record.id] = button;
  };
  Systems.prototype.allowancesCell = function (td, record) {
    var self = this, count = (record.values[ALLOWANCES] || []).length;
    var label = count ? count + (count === 1 ? " route" : " routes") : "Add lengths";
    if (!td._routeButton) {
      td._routeButton = ui.button("", function () {
        if (self.table.allowed()) self.allowances.open(td._routeRecord);
      });
      ui.tooltip(td._routeButton, "The export report summarizes these lengths. HBJSON uses the connected routes.");
      td.replaceChildren(td._routeButton);
    }
    td._routeRecord = record;
    var button = td._routeButton;
    button.textContent = label;
    button.setAttribute("aria-label", "Fixture route allowances for " + record.values.name + ", " + label);
    // The modal blocks interaction itself and needs an enabled opener when it returns focus after Save.
    button.disabled = this.inventory.busy() && !this.allowances.busy();
  };
  /* The Tags of the Heaters or Tanks that name it, or a muted "None". */
  Systems.prototype.membersCell = function (td, record, kind) {
    var listed = names(this.membersOf(record, kind));
    td.textContent = listed.length ? listed.join(", ") : "None";
    td.classList.toggle("mech-muted", !listed.length);
    ui.tooltip(td, listed.length ? listed.join(", ") : "No " + (kind === "heaters" ? "Heater" : "Tank") +
      " names " + record.values.name + ".");
  };
  /* The fixtures are chosen in place: a fixed choice, or none, at once, dropping a user-defined number; user defined in
     the form that asks for its number. */
  Systems.prototype.fixturesCell = function (td, record) {
    var self = this, table = this.table, current = equipment.stored(record, FIXTURES);
    var number = equipment.stored(record, EFFECTIVENESS);
    equipment.choiceCell(td, { choices: FIXTURE_CHOICES, value: fixtureChoice(record).value, disabled: table.busy(),
      label: record.values.name + " Fixtures", choose: function (chosen) {
        if (chosen === USER_DEFINED) {
          if (table.allowed()) self.fixtures.open(record, chosen);
          return;
        }
        var values = { [FIXTURES]: chosen || null }, expected = { [FIXTURES]: current };
        if (number !== null) { values[EFFECTIVENESS] = null; expected[EFFECTIVENESS] = number; }
        table.choose(record, values, expected);
      } });
    this.badge(td, record, FIXTURES_LOST);
  };
  /* The number is the user's under User defined; any other choice has its own, which the tooltip gives. */
  Systems.prototype.markEffectiveness = function (td, record) {
    var choice = fixtureChoice(record), fixed = choice.value !== USER_DEFINED;
    td.classList.toggle("mech-inactive", fixed);
    ui.tooltip(td, fixed ? choice.label + " is " + units.format(choice.number, FIXTURE_NUMBER,
      units.profile(FIXTURE_NUMBER)) + ". Choose User defined to enter a number." : "");
  };
  /* A calculation method or a fixture choice the export does not write as chosen carries its findings' sentences, one
     per Building Segment, on an info badge in its cell. */
  Systems.prototype.badge = function (td, record, code) {
    var found = findings(record, code).map(function (item) { return item.message; }).join(" ");
    var badge = td.querySelector(".mech-cell-badge");
    if (found && !badge) {
      badge = ui.glyph("info");
      badge.classList.add("mech-cell-badge");
      badge.setAttribute("role", "img");
      td.appendChild(badge);
    }
    td.classList.toggle("has-badge", Boolean(found));
    if (!badge) return;
    badge.hidden = !found;
    badge.setAttribute("aria-label", found);
    ui.tooltip(badge, found);
  };
  /* Under the table: each Building Segment's pooling note once, from the rows' findings. */
  Systems.prototype.repainted = function () {
    var seen = Object.create(null), lines = [];
    this.table.records.forEach(function (record) {
      findings(record, POOLED).forEach(function (found) {
        if (!seen[found.message]) { seen[found.message] = true; lines.push(found.message); }
      });
    });
    this.note.textContent = lines.join(" ");
    this.note.hidden = !lines.length;
    if (this.picker.held && this.triggers[this.picker.held.record.id]) {
      this.picker.held.bubble.trigger = this.triggers[this.picker.held.record.id];
    }
  };
  Systems.prototype.render = function (state, shown) {
    this.members = { heaters: (snapshot.value(state, SECTIONS.heaters) || {}).records || [],
      tanks: (snapshot.value(state, SECTIONS.tanks) || {}).records || [] };
    this.table.render(state, shown);
  };
  Systems.prototype.guard = function () { return this.table.guard(); };
  Systems.prototype.accepts = function (intent) { return this.table.accepts(intent); };
  Systems.prototype.navigate = function (intent) { this.table.navigate(intent); };
  Systems.prototype.dispose = function () { this.table.dispose(); };

  systems.system({ id: SYSTEM, label: "Hot Water", order: 30 });
  systems.table({ system: SYSTEM, id: SECTION, label: "Systems", order: 10,
    build: function (surface, context) { return new Systems(surface, context); } });
  return { Systems: Systems, SYSTEM: SYSTEM, SECTIONS: SECTIONS, systemCell: systemCell, systemName: systemName };
});
