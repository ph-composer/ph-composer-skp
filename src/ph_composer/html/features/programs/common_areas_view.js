/* The Common areas view of the Zones table (context/EXTENSIBILITY.md, "Zone views"; context/CONTRACTS.md,
   "Multifamily loads"): beneath each Zone in no Dwelling of a Building Segment on the Multifamily method, its Spaces,
   each with its common-area type, occupancy sensor, iCFA, the hours, days, lighting power and plug loads that apply,
   and the lighting and plug loads it works out to. Every value comes from `ph_composer.programs.common_areas.list`,
   published as the `ph_composer.programs.common_areas` snapshot section; the panel formats it and sums nothing.

   The host lists every Zone, so a Zone whose Spaces do not count says why on its row (in a Dwelling, a Segment on the
   single-family method, not residential) and lists only the Spaces that still hold a type, which the export warns
   about. A counted Space with no type, and a typed Space in a Dwelling, are amber. Checked Spaces take a type and a
   sensor choice together from the selection bar, in one Undo step.

   Cells: features/programs/common_areas_cells.js. */
PhComposerUI.define("features/programs/common_areas_view", ["panel", "workspace", "snapshot", "units",
  "unit_preferences", "fields", "table_views", "selection_bar", "features/programs/common_areas_cells"],
function (panel, ui, snapshot, units, preferences, fields, tableViews, selectionBars, CommonCells) {
  "use strict";
  var ID = "ph_composer.programs.common_areas";
  var SECTION = "ph_composer.programs.common_areas";
  var AREA = fields.AREA_M2, ENERGY = { quantity: "annual_energy", unit: "kwh" };
  var STATUS = {
    in_dwelling: "In a Dwelling: its Spaces count in the Dwelling's loads.",
    single_family: "Its Building Segment uses the single-family method.",
    not_residential: "Its Building Segment is not residential."
  };
  var MISSING = "Choose a common-area type: with none it exports no lighting or plug loads.";
  var IN_DWELLING = "Its Zone is in a Dwelling, so it counts as part of the Dwelling. Clear the type or take the " +
    "Zone out of the Dwelling.";
  var TYPE_HELP = "The Guidebook lists no interior stair. Use Indoor corridor, or Other with your design's numbers. " +
    "Put a common kitchen's refrigerator in the Zone's Equipment Set (N-7).";
  var MIXED = "__mixed";
  var NONE = "__none";

  function occurrence(path) { return JSON.stringify(path || []); }

  /* What the view reads from each snapshot: Spaces by Zone occurrence, each occurrence's sums and each Segment's. */
  function consume(vs, state) {
    var value = snapshot.value(state, SECTION) || { spaces: [], zones: [], building_segments: [] };
    vs.byZone = Object.create(null); vs.zones = Object.create(null); vs.segments = Object.create(null);
    value.spaces.slice().sort(function (a, b) { return ui.compareText(a.number, b.number); }).forEach(function (row) {
      var key = occurrence(row.zone_path);
      (vs.byZone[key] = vs.byZone[key] || []).push(row);
    });
    value.zones.forEach(function (row) { vs.zones[occurrence(row.zone_path)] = row; });
    value.building_segments.forEach(function (row) { vs.segments[row.id] = row; });
    vs.cells.consume(state);
  }

  function create(host) {
    var cells = new CommonCells(host);
    return { host: host, cells: cells, byZone: Object.create(null), zones: Object.create(null),
      segments: Object.create(null), selection: new Selection(cells) };
  }

  function zoneRecord(vs, record) {
    var key = occurrence(record.zone.reference.zone_path);
    return Object.assign(record, { common: vs.zones[key] || null, commonSpaces: vs.byZone[key] || [] });
  }

  /* A Space shows under a Zone whose Spaces count, and under any other only while it holds a type. */
  function children(vs, row) {
    var zone = row.record.common;
    if (!zone) return [];
    return row.record.commonSpaces.filter(function (space) {
      return zone.status === "counted" || Boolean(space.values.type);
    }).map(function (space) {
      return { key: JSON.stringify(["CommonArea", space.reference.entity_path]), parent: row.key, tier: "Space",
        depth: 1, record: { id: space.space_id, name: space.name || space.number || "Space", commonArea: space } };
    });
  }

  function flag(space) {
    if (!space) return null;
    if (space.in_dwelling && space.values.type) return IN_DWELLING;
    if (space.method === "multifamily" && !space.in_dwelling && !space.values.type) return MISSING;
    return null;
  }

  function profile(field) { return units.profile(field, preferences.current()); }

  function columns(vs, settings) {
    var numbers = CommonCells.NUMBERS;
    return [["type", "Common area"], ["occupancy_sensor", "Occupancy sensor"],
      ["icfa_m2", units.header("iCFA", AREA, settings)],
      ["hours_per_day", "Hours a day"], ["days_per_year", "Days a year"],
      ["lighting_w_m2", units.header("Lighting power", numbers.lighting_w_m2.quantity, settings)],
      ["plug_loads_kwh_m2", units.header("Plug loads", numbers.plug_loads_kwh_m2.quantity, settings)],
      ["lighting_kwh", "Lighting (kWh/yr)"], ["plug_loads_kwh", "Plug loads (kWh/yr)"]];
  }

  function area(value) {
    return value === null || value === undefined ? "" :
      units.format(value, AREA, profile(AREA), { showUnit: false, precision: 1 });
  }

  function kwh(value) {
    return value === null || value === undefined ? "" :
      units.format(Math.round(value), ENERGY, profile(ENERGY), { showUnit: false });
  }

  function value(vs, row, field) {
    var space = row.record.commonArea, zone = !row.parent && row.record.common;
    var source = space || (zone && zone.status === "counted" ? zone : null);
    if (!source) return "";
    if (field === "icfa_m2") return area(source.icfa_m2);
    if (field === "lighting_kwh") return space && !space.counted ? "" : kwh(source.lighting_kwh);
    if (field === "plug_loads_kwh") return space && !space.counted ? "" : kwh(source.plug_loads_kwh);
    return "";
  }

  /* A Zone row whose Spaces do not count says why in its Common area cell. */
  function cell(vs, td, row, field) {
    if (row.record.commonArea) return vs.cells.render(td, row, field);
    var zone = !row.parent && row.record.common;
    if (!zone || field !== "type" || zone.status === "counted") return false;
    var node = td._commonStatus || (td._commonStatus = ui.element("span", "phc-programs-muted"));
    node.textContent = zone.status === "in_dwelling" ? "In a Dwelling" : zone.status === "single_family" ?
      "Single-family" : "Not residential";
    ui.tooltip(node, STATUS[zone.status]);
    if (node.parentNode !== td || td.children.length !== 1) td.replaceChildren(node);
    return true;
  }

  function marker(vs, row) {
    var words = flag(row.record.commonArea);
    if (!words && !row.parent && row.record.common && row.record.common.missing.length) {
      words = row.record.common.missing.join(" ");
    }
    return words ? { text: "", icon: "alert", tooltip: words } : null;
  }

  /* A Segment's heading: its sums while it is on Multifamily, from Ruby. */
  function segmentSums(vs, group) {
    var segment = group.segment && vs.segments[group.segment.id];
    if (!segment || segment.method !== "multifamily") return {};
    return { icfa_m2: area(segment.icfa_m2), lighting_kwh: kwh(segment.lighting_kwh),
      plug_loads_kwh: kwh(segment.plug_loads_kwh) };
  }

  function count(vs) {
    var total = 0;
    Object.keys(vs.byZone).forEach(function (key) {
      total += vs.byZone[key].filter(function (space) { return space.counted; }).length;
    });
    return total + (total === 1 ? " common area" : " common areas");
  }

  function search(vs, record) {
    return (record.commonSpaces || []).map(function (space) {
      return [space.number, space.name, CommonCells.label(space.values.type)].filter(Boolean).join(" ");
    }).join(" ");
  }

  function queryMatch(vs, row, query) {
    var space = row.record.commonArea;
    if (!space) return true;
    return [space.number, space.name, CommonCells.label(space.values.type)].filter(Boolean).join(" ")
      .toLocaleLowerCase().indexOf(query) >= 0;
  }

  /* ---------------------------------------------------------------- checks and the selection bar */

  /* The checked Spaces, by row key. A Zone's box checks every Space shown beneath it. */
  function Selection(cells) {
    this.cells = cells;
    this.keys = Object.create(null);
    this.spaces = [];
    this.byZone = Object.create(null);
  }

  Selection.prototype.prepare = function (rows) {
    var self = this, live = Object.create(null);
    this.spaces = rows.filter(function (row) { return Boolean(row.record.commonArea); });
    this.byZone = Object.create(null);
    this.spaces.forEach(function (row) {
      live[row.key] = row;
      (self.byZone[row.parent] = self.byZone[row.parent] || []).push(row);
    });
    Object.keys(this.keys).forEach(function (key) { if (!live[key]) delete self.keys[key]; });
    if (this.pending) {
      var zones = this.pending;
      this.pending = null;
      this.keys = Object.create(null);
      zones.forEach(function (key) {
        (self.byZone[key] || []).forEach(function (row) { self.keys[row.key] = true; });
      });
    }
  };

  Selection.prototype.checked = function () {
    return this.spaces.filter(function (row) { return this.keys[row.key]; }, this);
  };

  Selection.prototype.checkedZones = function () {
    var self = this;
    return Object.keys(this.byZone).filter(function (key) {
      return self.byZone[key].every(function (row) { return self.keys[row.key]; });
    });
  };

  Selection.prototype.clear = function () {
    var had = this.checked().length > 0;
    this.keys = Object.create(null);
    return had;
  };

  Selection.prototype.targets = function (row) {
    return row.record.commonArea ? [row] : !row.parent ? this.byZone[row.key] || [] : [];
  };

  Selection.prototype.stateOf = function (rows) {
    var self = this, on = rows.filter(function (row) { return self.keys[row.key]; }).length;
    return !rows.length ? false : on === rows.length ? true : on ? "mixed" : false;
  };

  Selection.prototype.check = function (context) {
    var self = this, shown = context.visible.filter(function (row) { return Boolean(row.record.commonArea); });
    return {
      state: function (row) {
        var targets = self.targets(row);
        return targets.length ? self.stateOf(targets) : null;
      },
      toggle: function (row) {
        var targets = self.targets(row), on = self.stateOf(targets) !== true;
        targets.forEach(function (target) { if (on) self.keys[target.key] = true; else delete self.keys[target.key]; });
        panel.repaint();
      },
      header: function () { return self.stateOf(shown); },
      toggleAll: function () {
        var on = self.stateOf(shown) !== true;
        shown.forEach(function (row) { if (on) self.keys[row.key] = true; else delete self.keys[row.key]; });
        panel.repaint();
      },
      label: function (row) {
        return (self.stateOf(self.targets(row)) === true ? "Uncheck " : "Check ") + row.record.name;
      },
      headerLabel: function (state) {
        return (state === true ? "Uncheck" : "Check") + " every Space the filter shows";
      },
      any: function () { return self.checked().length > 0; }
    };
  };

  function choice(name, pairs) {
    var root = ui.element("label", "phc-selection-field"), select = ui.element("select");
    select.setAttribute("aria-label", name + " for checked Spaces");
    root.appendChild(ui.element("span", "", name));
    root.appendChild(select);
    return { root: root, select: select, pairs: pairs };
  }

  /* The bar's choice reads what every checked Space shares, else "Mixed", which cannot be chosen. */
  function fill(part, shared) {
    var options = [ui.option(MIXED, "Mixed")].concat(part.pairs.map(function (pair) {
      return ui.option(pair[0], pair[1]);
    }));
    options[0].disabled = true;
    part.select.replaceChildren.apply(part.select, options);
    part.select.value = shared === null ? MIXED : shared;
  }

  function shared(spaces, read) {
    var first = read(spaces[0]);
    return spaces.every(function (space) { return read(space) === first; }) ? first : null;
  }

  Selection.prototype.bar = function (overview) {
    var self = this;
    if (!this.root) {
      this.root = new selectionBars.SelectionBar("Checked Spaces", function () { if (self.clear()) panel.repaint(); });
      this.type = choice("Common area", [[NONE, "None"]].concat(CommonCells.TYPES));
      this.sensor = choice("Occupancy sensor", [["no", "No"], ["yes", "Yes"]]);
      this.type.select.addEventListener("change", function () { self.apply("type", self.type.select.value); });
      this.sensor.select.addEventListener("change", function () { self.apply("sensor", self.sensor.select.value); });
      var group = ui.element("div", "phc-selection-controls");
      group.setAttribute("role", "group");
      group.setAttribute("aria-label", "Spaces");
      group.appendChild(this.type.root);
      group.appendChild(this.sensor.root);
      this.root.controls.appendChild(group);
    }
    if (this.root.root.parentNode !== overview) overview.appendChild(this.root.root);
    var spaces = this.checked().map(function (row) { return row.record.commonArea; });
    if (!spaces.length) { this.root.hide(); return this.root; }
    fill(this.type, shared(spaces, function (space) { return space.values.type || NONE; }));
    fill(this.sensor, shared(spaces, function (space) { return space.values.occupancy_sensor ? "yes" : "no"; }));
    var busy = this.cells.writes.busy();
    this.type.select.disabled = busy;
    this.sensor.select.disabled = busy;
    this.root.show(spaces.length + (spaces.length === 1 ? " Space checked" : " Spaces checked"), true);
    return this.root;
  };

  /* One choice for every checked Space, hidden by a filter or not: one request and one Undo step. A type also sets
     the sensor choice the bar shows, so the two apply together. */
  Selection.prototype.apply = function (which, chosen) {
    var spaces = this.checked().map(function (row) { return row.record.commonArea; });
    if (!spaces.length || chosen === MIXED) return;
    var values = {}, words = spaces.length === 1 ? spaces[0].name || "1 Space" : spaces.length + " Spaces";
    if (which === "type") {
      values.type = chosen === NONE ? null : chosen;
      var sensor = this.sensor.select.value;
      if (values.type && sensor !== MIXED) values.occupancy_sensor = sensor === "yes";
    } else values.occupancy_sensor = chosen === "yes";
    var message = which !== "type" ? null : values.type ? words + (spaces.length === 1 ? " is" : " are") + " now " +
      CommonCells.label(values.type) + "." : words + (spaces.length === 1 ? " has" : " have") +
      " no common-area type now.";
    this.cells.writes.assign(spaces, values, message);
  };

  Selection.prototype.hide = function () { if (this.root) this.root.hide(); };

  var VIEW = {
    id: ID, label: "Common areas", order: 35, sections: [SECTION], zoneFields: [],
    placeholder: "Zone, Space or common area",
    widths: { type: 176, occupancy_sensor: 136, icfa_m2: 96, hours_per_day: 104, days_per_year: 104,
      lighting_w_m2: 140, plug_loads_kwh_m2: 140, lighting_kwh: 136, plug_loads_kwh: 152 },
    create: create, consume: consume, zoneRecord: zoneRecord, children: children, columns: columns, value: value,
    cell: cell, zoneMarker: marker, segmentSums: segmentSums, count: count, search: search, queryMatch: queryMatch,
    rowFlagged: function (vs, row) { return Boolean(flag(row.record.commonArea)); },
    headerHelp: function (vs, field) { return field === "type" ? TYPE_HELP : null; },
    prepare: function (vs, rows) { vs.selection.prepare(rows); },
    check: function (vs, context) { return vs.selection.check(context); },
    selectionBar: function (vs, overview) { return vs.selection.bar(overview); },
    checkedZones: function (vs) { return vs.selection.checkedZones(); },
    checkZones: function (vs, keys) { vs.selection.pending = keys; },
    leave: function (vs) { vs.selection.hide(); },
    escape: function (vs) {
      if (!vs.selection.clear()) return false;
      panel.repaint();
      return true;
    },
    dispose: function (vs) { vs.cells.dispose(); vs.selection.hide(); }
  };
  tableViews.register("ph_composer.zones", VIEW);
  return VIEW;
});
