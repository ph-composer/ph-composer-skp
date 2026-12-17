/* The Zones / Common areas view's cells (context/CONTRACTS.md, "Multifamily loads"): each Space's common-area type,
   occupancy sensor, and the hours, days, lighting power and plug loads a blank one takes from N-7.

   Every value comes from `ph_composer.programs.common_areas.list`, published as the `ph_composer.programs.common_areas`
   snapshot section; the panel works out nothing. A blank number shows, muted, what it follows (the row's `defaults`).
   Each control applies at once as one `common_areas.assign` request and one Undo step, carrying the revision its cell
   was painted from, so a value read before the Model changed refuses; the panel's notice says why and the cell shows
   the Model's value again on the next paint. */
PhComposerUI.define("features/programs/common_areas_cells", ["panel", "workspace", "request", "units",
  "unit_preferences", "fields", "features/programs/zones_cells"],
function (panel, ui, requests, units, preferences, fields, ZoneCells) {
  "use strict";
  var ASSIGN = "ph_composer.programs.common_areas.assign";
  // The N-7 room types in the order offered (CommonAreaTypes::SPACE_TYPES).
  var TYPES = [["central_restroom", "Central restroom"], ["common_laundry", "Common laundry"],
    ["common_mail", "Common mail"], ["common_office", "Common office"], ["elevator", "Elevator"],
    ["equipment_room", "Equipment room"], ["indoor_corridor", "Indoor corridor"], ["multi_purpose", "Multi-purpose"],
    ["workout_room", "Workout room"], ["other", "Other"]];
  var NONE = "__none";
  var SENSOR = [["no", "No"], ["yes", "Yes"]];
  // Each typed number: its Units quantity and the range the validator takes (CommonAreas::FIELDS).
  var NUMBERS = {
    hours_per_day: { quantity: { quantity: "hours_per_day", unit: "h_day" }, max: 24, words: "Hours a day" },
    days_per_year: { quantity: null, max: 366, words: "Days a year" },
    lighting_w_m2: { quantity: { quantity: "power_per_area", unit: "w_m2" }, words: "Lighting power" },
    plug_loads_kwh_m2: { quantity: { quantity: "electricity_per_area", unit: "kwh_m2" }, words: "Plug loads" }
  };

  function copy(value) { return JSON.parse(JSON.stringify(value)); }
  function label(id) { return (TYPES.filter(function (pair) { return pair[0] === id; })[0] || [])[1] || null; }

  /* The one write in flight, carrying the revision the view last painted, or the one a typed entry began at. */
  function Writes(host) {
    var self = this;
    this.host = host;
    this.channel = requests.channel(host.session, function (type, payload) {
      var revision = self.pinned !== undefined ? self.pinned : self.revision;
      host.send(type, Object.assign({}, payload, { expected_revision: revision }));
    }, "programs-common-areas");
  }
  Writes.prototype.consume = function (state) { this.revision = state.revision; this.channel.consume(state); };
  Writes.prototype.busy = function () { return this.channel.busy(); };
  Writes.prototype.reset = function () { this.channel.reset(); };

  /* Sets `values` on `spaces` (their references) as one request; the notice names what changed. */
  Writes.prototype.assign = function (spaces, values, words, revision) {
    if (this.channel.busy()) { this.host.refuse("Wait for the last change to finish."); return false; }
    this.pinned = revision;
    this.channel.run(ASSIGN, { spaces: spaces.map(function (space) { return copy(space.reference); }),
      values: values }, { onDone: function () { if (words) panel.notify(words, "success"); } });
    this.pinned = undefined;
    panel.repaint();
    return true;
  };

  function CommonCells(host) {
    this.host = host;
    this.writes = new Writes(host);
    this.cells = Object.create(null);
  }

  CommonCells.TYPES = TYPES;
  CommonCells.NUMBERS = NUMBERS;
  CommonCells.label = label;

  CommonCells.prototype.consume = function (state) { this.writes.consume(state); };

  /* A Space whose Zone occurrence is a read-only copy, or any while a write is out or a Zone edit is held. */
  CommonCells.prototype.disabled = function (space) {
    return this.writes.busy() || Boolean(this.host.draftReason()) ||
      Boolean(this.host.gated[JSON.stringify(space.zone_path || [])]);
  };

  CommonCells.prototype.profile = function (quantity) { return units.profile(quantity, preferences.current()); };

  /* A number in the units its column header names, or blank for null. */
  CommonCells.prototype.format = function (value, key, edit) {
    if (value === null || value === undefined) return "";
    var quantity = NUMBERS[key].quantity;
    if (!quantity) return String(value);
    var profile = this.profile(quantity);
    return edit ? units.formatEdit(value, quantity, profile) : units.format(value, quantity, profile,
      { showUnit: false });
  };

  CommonCells.prototype.render = function (td, row, field) {
    var space = row.record.commonArea;
    if (!space) return false;
    if (field === "type") return this.type(td, row, space);
    if (field === "occupancy_sensor") return this.sensor(td, row, space);
    if (NUMBERS[field]) return this.number(td, row, space, field);
    if (field === "lighting_kwh" && space.counted && space.lighting_kwh === null && space.missing.length) {
      return ZoneCells.missing(td, space.missing.join(" "), row.record.name);
    }
    return false;
  };

  CommonCells.prototype.select = function (td, key, name, choices, chosen) {
    var cell = this.cells[key];
    if (!cell) {
      cell = this.cells[key] = { input: ui.element("select", "phc-enum-cell phc-cell-input") };
      cell.input.addEventListener("change", function () { if (cell.changed) cell.changed(cell.input.value); });
      choices.forEach(function (pair) { cell.input.appendChild(ui.option(pair[0], pair[1])); });
    }
    cell.input.value = chosen;
    cell.input.setAttribute("aria-label", name);
    td.classList.add("phc-pill-cell", "phc-editable-cell");
    if (cell.input.parentNode !== td || td.children.length !== 1) td.replaceChildren(cell.input);
    return cell;
  };

  /* The type: a choice, "None" while it has none, which counts no lighting or plug loads. */
  CommonCells.prototype.type = function (td, row, space) {
    var self = this, chosen = space.values.type;
    var cell = this.select(td, row.key + ":type", "Common area of " + row.record.name,
      [[NONE, "None"]].concat(TYPES), chosen || NONE);
    cell.input.classList.toggle("is-default", !chosen);
    cell.input.disabled = this.disabled(space);
    cell.changed = function (value) {
      var type = value === NONE ? null : value;
      self.writes.assign([space], { type: type }, type ? row.record.name + " is now " + label(type) + "." :
        row.record.name + " has no common-area type now.");
    };
    return true;
  };

  CommonCells.prototype.sensor = function (td, row, space) {
    if (!space.values.type) return false;
    var self = this, cell = this.select(td, row.key + ":sensor", "Occupancy sensor in " + row.record.name, SENSOR,
      space.values.occupancy_sensor ? "yes" : "no");
    cell.input.disabled = this.disabled(space);
    cell.changed = function (value) {
      self.writes.assign([space], { occupancy_sensor: value === "yes" }, null);
    };
    return true;
  };

  /* A typed number: blank follows its default, shown as the placeholder. Enter and leaving the field apply it. */
  CommonCells.prototype.number = function (td, row, space, key) {
    if (!space.values.type) return false;
    var self = this, cellKey = row.key + ":" + key, cell = this.cells[cellKey];
    if (!cell) {
      cell = this.cells[cellKey] = { input: ui.element("input", "phc-cell-input") };
      cell.input.type = "text"; cell.input.setAttribute("inputmode", "decimal");
      cell.input.addEventListener("change", function () { self.commit(cell); });
      cell.input.addEventListener("input", function () {
        if (!cell.typed) cell.revision = self.writes.revision;
        cell.typed = true;
      });
      cell.input.addEventListener("keydown", function (event) {
        if (event.key === "Enter") { event.preventDefault(); self.commit(cell); }
        if (event.key === "Escape" && cell.input.value !== cell.seed) {
          event.preventDefault(); cell.input.value = cell.seed;
        }
        if (event.key === "Escape") cell.typed = false;
      });
    }
    cell.space = space; cell.key = key; cell.name = row.record.name;
    var seed = this.format(space.values[key], key, true);
    if (document.activeElement !== cell.input || !cell.typed) { cell.input.value = seed; cell.typed = false; }
    cell.seed = seed;
    var follows = space.defaults[key];
    cell.input.setAttribute("placeholder", follows === null || follows === undefined ? "?" :
      this.format(follows, key, false));
    cell.input.setAttribute("aria-label", NUMBERS[key].words + " in " + row.record.name);
    ui.tooltip(cell.input, follows === null || follows === undefined ? "Other follows nothing: enter it." :
      "Blank follows " + (key === "days_per_year" ? "365 days." : "N-7 for " + label(space.values.type) + "."));
    cell.input.disabled = this.disabled(space);
    td.classList.add("phc-editable-cell", "is-numeric");
    if (cell.input.parentNode !== td || td.children.length !== 1) td.replaceChildren(cell.input);
    return true;
  };

  /* A typed number in SI units: null when blank, else the number in range, else undefined. */
  CommonCells.prototype.read = function (text, key) {
    var trimmed = String(text).trim(), rule = NUMBERS[key], value;
    if (trimmed === "") return null;
    if (rule.quantity) {
      var quantity = rule.quantity, profile = this.profile(quantity);
      var parsed = units.parse(trimmed, quantity, units.parseContext(quantity, profile));
      value = parsed.ok ? parsed.value : undefined;
    } else value = /^\d+(\.\d+)?$/.test(trimmed) ? Number(trimmed) : undefined;
    if (typeof value !== "number" || value < 0 || rule.max !== undefined && value > rule.max) return undefined;
    return value;
  };

  CommonCells.prototype.commit = function (cell) {
    var revision = cell.typed ? cell.revision : undefined;
    cell.typed = false;
    if (cell.input.value.trim() === cell.seed) return;
    var value = this.read(cell.input.value, cell.key);
    if (value === undefined) {
      var rule = NUMBERS[cell.key];
      this.host.refuse("Enter the " + rule.words.toLowerCase() + " as a number of 0 or more" +
        (rule.max !== undefined ? " and at most " + rule.max : "") + ", or leave it blank.");
      cell.input.value = cell.seed;
      return;
    }
    // Enter and the change that follows on leaving send once.
    cell.seed = cell.input.value.trim();
    var values = {};
    values[cell.key] = value;
    this.writes.assign([cell.space], values, null, revision);
  };

  CommonCells.prototype.dispose = function () { this.writes.reset(); this.cells = Object.create(null); };

  return CommonCells;
});
