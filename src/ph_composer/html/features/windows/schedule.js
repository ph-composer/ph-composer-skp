/* A Schedule counts authored occurrences, including detached definitions and copied identities. */
PhComposerUI.define("features/windows/schedule", ["request", "snapshot", "table", "face_words",
  "workspace", "units", "fields", "record_edits"],
function (request, snapshot, tables, faceWords, ui, units, fields, RecordEdits) {
  "use strict";
  var PREFIX = "ph_composer.windows.", clone = function (value) { return JSON.parse(JSON.stringify(value)); };
  var SILL = fields.with(fields.LENGTH_M, { label: "Sill" });
  var OFFSET = fields.with(fields.LENGTH_M, { label: "Offset" });
  var MOVE_TOLERANCE_M = 1e-6;
  var STATES = { "window.definition_detached": "Detached definition", "window.geometry_differs": "Geometry differs",
    "window.unknown_type": "Unknown Type", "window.copy_id_pending": "Copy, id pending",
    "window.unhosted": "Unhosted", "window.off_host": "Off host", "window.overhang": "Overhangs host",
    "window.overlap": "Overlapping", "window.surface_host": "Surface host",
    "window.host_zone_unresolved": "Host Zone unresolved", "window.host_unclassified": "Host unclassified",
    "window.host_type_unsupported": "Host not a wall or roof", "window.host_boundary_unsupported": "Host not outdoors",
    "window.scaled": "Scaled", "window.sheared": "Sheared", "window.mirrored": "Mirrored" };
  /* Each repair the Ruby findings name, in the order the row menu offers them. */
  var REPAIRS = [["reset_to_type", "Reset to Type", "undo"], ["new_flipped_type", "New flipped Type", "mirror"],
    ["rehost", "Re-host Window", "enter"], ["repair_copied_identities", "Repair copied identities", "repair"]];
  function Schedule(owner) {
    this.owner = owner; this.expanded = owner.page.scheduleExpanded || {};
    owner.page.scheduleExpanded = this.expanded;
    this.root = ui.element("div", "window-schedule"); this.summary = ui.element("p", "muted");
    this.root.appendChild(this.summary); this.mount = ui.element("div", "phc-table-mount");
    this.mount.tabIndex = 0;
    this.mount.setAttribute("role", "region");
    this.mount.setAttribute("aria-label", "Window Schedule");
    this.root.appendChild(this.mount);
    this.edits = request.channel(owner.session, owner.send, "window-schedule");
    this.views = request.channel(owner.session, owner.send, "window-schedule-locate", "view.invoke");
    this.selected = {};
    var self = this;
    this.cellEdits = new RecordEdits(owner.session, owner.send, function (text) { owner.notice.show(text); }, {
      action: PREFIX + "units.move", fields: ["name", "sill_m", "offset_m"], recordLabel: "Window",
      navigateOnCommit: false, cancelControl: true,
      quantities: { sill_m: SILL, offset_m: OFFSET },
      enabled: function () { return self.enabled && self.owner.enabled; },
      eligible: function (row, field) {
        return this.fields.indexOf(field) >= 0 && Boolean(row.record.unit) &&
          (field === "name" || Boolean(row.record.unit.offsets));
      },
      readOnly: function () { return self.edits.busy(); },
      rawValue: function (row, field) {
        var unit = row.record.unit;
        if (!unit) return "";
        if (field === "name") return unit.name;
        return unit.offsets ? unit.offsets[field === "sill_m" ? "y_m" : "x_m"] : null;
      },
      placeholder: function (row, field) { return field === "name" ? row.record.defaultName : "\u2014"; },
      label: function (row, field) {
        return row.record.defaultName + " " + (field === "name" ? "name" : field === "sill_m" ? "sill" : "offset");
      },
      same: function (a, b, field) {
        if (field !== "name" && typeof a === "number" && typeof b === "number" && isFinite(a) && isFinite(b)) {
          return Math.abs(a - b) <= MOVE_TOLERANCE_M;
        }
        return (a === null || a === undefined ? "" : a) === (b === null || b === undefined ? "" : b);
      },
      send: function (cell) {
        var unit = cell.row.record.unit;
        if (cell.field === "name") {
          return { action: PREFIX + "units.rename", params: { unit: clone(unit.reference), name: cell.submitted,
            expected_name: unit.name } };
        }
        var offsets = {};
        offsets[cell.field === "sill_m" ? "y_m" : "x_m"] = cell.submitted;
        return { action: PREFIX + "units.move", params: { moves: [{ unit: clone(unit.reference),
          offsets: offsets }] } };
      }
    });
  }
  Schedule.prototype.guard = function () {
    return this.edits.busy() || this.views.busy() || this.cellEdits.pending || this.cellEdits.queue.length ?
      "Wait for the Window command." :
      this.dialog ? "Apply or cancel the Window repair." :
      this.drafted() ? "Finish or cancel the Window edit first." : null;
  };
  /* Whether a cell edit needs finishing, under one Type row or anywhere. */
  Schedule.prototype.drafted = function (typeKey) {
    return Object.keys(this.cellEdits.cells).some(function (key) {
      var cell = this.cellEdits.cells[key];
      return cell.status !== "clean" && (!typeKey || cell.row.parent === typeKey);
    }, this);
  };
  Schedule.prototype.offsetTooltip = function (unit, field) {
    if (!unit) return "";
    if (!unit.offsets) {
      return "Offsets are unavailable while this Window is unhosted, off its host Face, or missing its Type.";
    }
    var anchor = ui.titleCase((unit.values && unit.values.anchor) || "sill_center");
    return field === "sill_m" ? anchor + " up from the host Face's lowest extent." :
      anchor + " right from the host Face's leftmost extent as seen from outside.";
  };
  function faceKey(ref) { return JSON.stringify([ref.zone_path, ref.entity_path]); }
  function areaKey(ref) { return JSON.stringify([ref.zone_id, ref.entity_id, ref.zone_path, ref.entity_path]); }
  function faceNames(faces) {
    var names = new Map(), counts = new Map();
    faces.forEach(function (face) {
      var type = (face.values || {}).face_type || "", key = JSON.stringify([face.reference.zone_path, type]);
      var number = (counts.get(key) || 0) + 1;
      counts.set(key, number);
      names.set(faceKey(face.reference), (type ? faceWords.faceType(type) : "Face") + " " + number);
    });
    return names;
  }
  function zoneFor(zones, unit) {
    var path = unit.host ? unit.host.zone_path : unit.reference.entity_path;
    for (var length = path.length; length >= 0; length -= 1) {
      var found = zones.get(JSON.stringify(path.slice(0, length)));
      if (found) return found;
    }
  }
  /* One of the host Face's areas, or a dash where the Unit has no host or its geometry withholds the value. */
  function hostArea(areas, unit, field) {
    var host = unit.host && areas.get(areaKey(unit.host));
    return !host || host[field] == null ? "—" :
      units.format(host[field], fields.AREA_M2, units.profile(fields.AREA_M2), { showUnit: false });
  }
  Schedule.prototype.rows = function () {
    var self = this, ids = {}, types = this.owner.entries.map(function (entry) { return entry.record; })
      .sort(function (a, b) { return ui.compareText(a.name, b.name); });
    var byType = new Map(), zones = new Map(), names = faceNames(this.faces), areas = new Map();
    this.zones.forEach(function (zone) { zones.set(JSON.stringify(zone.reference.zone_path), zone); });
    this.areas.forEach(function (row) { areas.set(areaKey(row.reference), row); });
    types.forEach(function (type) { ids[type.id] = true; });
    this.units.forEach(function (unit) { var id = unit.values.window_type_id;
      if (!byType.has(id)) byType.set(id, []);
      byType.get(id).push(unit);
      if (!ids[id]) { ids[id] = true; types.push({ id: id, name: "Unknown Type", unknown: true }); } });
    var rows = [];
    types.forEach(function (type) {
      var units = byType.get(type.id) || [];
      var key = "type:" + type.id;
      rows.push({ key: key, depth: 0, tier: "Type", record: { name: type.name, type: type,
        count: self.enabled ? units.length : "—", audit: type.unknown ? "Window Type id: " + type.id : null } });
      units.forEach(function (unit, index) {
        var zone = zoneFor(zones, unit);
        rows.push({ key: JSON.stringify(unit.reference.entity_path), parent: key, depth: 2, tier: "Unit",
          // Numbered per Type, so the Type in the name keeps two Types' first Windows apart.
          record: { name: unit.name || type.name + " " + (index + 1), defaultName: type.name + " " + (index + 1),
            unit: unit, zone: zone ? zone.values.name : "—",
            audit: "Window Type: " + type.name + "; Unit id: " + unit.id + "; occurrence path: " +
              unit.reference.entity_path.join(" / "),
            level: zone && zone.display && zone.display.level !== null && zone.display.level !== undefined ?
              zone.display.level : "—",
            host: unit.host ? names.get(faceKey(unit.host)) || "Host Face" : "Unhosted",
            sill_m: unit.offsets ? unit.offsets.y_m : "—",
            offset_m: unit.offsets ? unit.offsets.x_m : "—",
            opaque_area: hostArea(areas, unit, "opaque_element_area_m2"),
            net_area: hostArea(areas, unit, "net_opaque_area_m2"),
            state: (unit.findings || []).map(function (finding) {
              return STATES[finding.code] || "Needs review";
            }).join("; ") || "Matches Type" } });
      });
    }); return rows;
  };
  /* The repair operations a Unit's findings name, keyed by action: `{ name, params }`. */
  function repairs(unit) {
    var named = {};
    (unit.findings || []).forEach(function (finding) {
      if (finding.repair) named[finding.repair.name.slice((PREFIX + "units.").length)] = finding.repair;
    });
    return named;
  }
  Schedule.prototype.actions = function (row) {
    if (row.record.type) return [{ id: "place", label: "Place " + row.record.name, icon: "add",
      disabled: !this.owner.placement.enabled || !this.owner.placement.available(row.record.type.id) }];
    // Every Unit row's own actions come first, so they line up down the column; the repairs its findings name
    // follow as a set-apart group, which only some rows have.
    var named = repairs(row.record.unit), actions = [{ id: "locate", label: "Locate Window", icon: "locate" },
      { id: "swap_type", label: "Swap Window Type", icon: "variant" },
      { id: "remove", label: "Remove Window", icon: "delete" }];
    REPAIRS.filter(function (repair) { return named[repair[0]]; }).forEach(function (repair, index) {
      actions.push({ id: repair[0], label: repair[1], icon: repair[2], starts: index === 0 });
    });
    actions.forEach(function (action) { if (action.id !== "locate") action.disabled = !this.owner.enabled; }, this);
    return actions;
  };
  Schedule.prototype.act = function (row, action, trigger) {
    if (this.disposed || !this.enabled) return;
    if (this.owner.guard()) { this.owner.notice.show(this.owner.guard()); return; }
    if (action.id === "place") { this.owner.placement.choose(row.record.type.id, trigger); return; }
    var unit = clone(row.record.unit);
    if (action.id === "locate") {
      this.views.run(PREFIX + "units.locate", { units: [unit.reference] }); this.paint(); return;
    }
    if (!this.owner.enabled) return;
    if (!this.units.some(function (current) { return JSON.stringify(current.reference) ===
      JSON.stringify(unit.reference); })) return;
    this.openRepair(unit, action.id, trigger);
  };
  Schedule.prototype.close = function () {
    var dialog = this.dialog; if (!dialog) return;
    this.dialog = null; this.target = null; this.stale = false; dialog.closeModal();
    if (dialog.parentNode) dialog.parentNode.removeChild(dialog);
    this.paint();
    if (this.trigger && this.root.contains(this.trigger)) this.trigger.focus({ preventScroll: true });
  };
  Schedule.prototype.openRepair = function (unit, action, trigger) {
    var self = this, dialog = ui.formDialog("window-repair-dialog", function () {
      if (!self.edits.busy()) self.close();
    });
    this.dialog = dialog; this.target = unit; this.trigger = trigger;
    this.revision = this.owner.state.revision;
    var labels = { reset_to_type: "Reset to Type", new_flipped_type: "New flipped Type", swap_type: "Swap Type",
      rehost: "Re-host Window", repair_copied_identities: "Repair copied identities", remove: "Remove Window" };
    dialog.appendChild(ui.element("h2", "", labels[action]));
    var text = action === "reset_to_type" ? "Reset this Window to its Type. If the primary definition was edited, " +
      "all Windows using that primary definition are reset together." : action === "remove" ?
      "Remove this Window and its native opening. Use SketchUp Undo to restore it." : action === "new_flipped_type" ?
      "Create an independent horizontally flipped Type while keeping the Window panes and anchor in place." :
      action === "rehost" ? "Choose a Face in the same parent storage. Re-host keeps the Window in place." :
      action === "repair_copied_identities" ? "Give the copies sharing this Window's identity new identities. " +
      "Geometry, glue and metadata stay." :
      "Choose a Type. Swap preserves the Window anchor and checks its full outline.";
    dialog.appendChild(ui.element("p", "", text));
    var names = action === "rehost" && faceNames(this.faces);
    var choices = action === "swap_type" ? this.owner.entries.map(function (entry) {
      return { value: entry.record.id, label: entry.record.name };
    }) : action === "rehost" ? this.faces.filter(function (face) {
      var path = face.reference.zone_path.concat(face.reference.entity_path).slice(0, -1);
      return JSON.stringify(path) === JSON.stringify(unit.reference.entity_path.slice(0, -1)) &&
        (face.values || {}).boundary_condition !== "Surface";
    }).map(function (face) { return { value: JSON.stringify(face.reference),
      label: names.get(faceKey(face.reference)) }; }) : null;
    var picker;
    if (choices) { picker = ui.element("select"); picker.setAttribute("aria-label", action === "rehost" ?
      "Replacement host Face" : "Replacement Window Type");
      picker.appendChild(ui.option("", "Choose…")); choices.forEach(function (choice) {
        picker.appendChild(ui.option(choice.value, choice.label)); }); dialog.appendChild(picker); }
    this.error = ui.element("p", "phc-field-error"); this.error.hidden = true; dialog.appendChild(this.error);
    var cancel = ui.button("Cancel", function () { if (!self.edits.busy()) self.close(); });
    cancel.setAttribute("aria-label", "Cancel");
    var apply = ui.button(labels[action], function () {
      if (self.dialog !== dialog || self.disposed || !self.enabled || !self.owner.enabled || apply.disabled) return;
      if (picker && !picker.value) { self.error.textContent = "Choose a replacement first.";
        self.error.hidden = false; return; }
      var repair = repairs(unit)[action];
      var params = repair ? clone(repair.params) : { units: [clone(unit.reference)] };
      if (action === "swap_type") params.type_id = picker.value;
      if (action === "rehost") params.host = JSON.parse(picker.value);
      self.edits.run(PREFIX + "units." + action, params, { onDone: function () { self.close(); },
        onFail: function (outcome) { self.error.textContent = self.stale ?
          "The Model changed. Cancel and reopen the repair." : outcome.message || "The repair was refused.";
          self.error.hidden = false; } }); self.paint();
    }); apply.setAttribute("data-schedule-apply", "true");
    apply.setAttribute("aria-label", labels[action]);
    if (action === "remove") apply.className = "phc-confirm-delete";
    this.cancel = cancel; this.apply = apply;
    dialog.appendChild(ui.actionRow(cancel, apply, action === "remove" || action === "reset_to_type"));
    this.root.appendChild(dialog); dialog.openModal(); cancel.focus({ preventScroll: true });
  };
  Schedule.prototype.render = function (state) {
    this.consume(state);
    this.paint();
  };
  Schedule.prototype.consume = function (state) {
    this.unsettled = true;
    this.state = state;
    if (this.disposed) return;
    var value = snapshot.value(state, PREFIX + "units"); this.enabled = Boolean(value);
    this.units = value ? value.units : [];
    this.areas = (snapshot.value(state, PREFIX + "unit_areas") || {}).faces || [];
    this.zones = (snapshot.value(state, "ph_composer.zones.overview") || {}).zones || [];
    this.faces = (snapshot.value(state, "ph_composer.zones.faces.faces") || {}).faces || [];
    if (!this.enabled) { this.edits.reset(); this.views.reset(); this.close(); }
    if (!this.owner.enabled) { this.edits.reset(); this.close(); }
    if (this.target) {
      var current = this.units.filter(function (unit) { return JSON.stringify(unit.reference.entity_path) ===
        JSON.stringify(this.target.reference.entity_path); }, this)[0];
      if (!current) { this.edits.reset(); this.close(); }
      else if (JSON.stringify(current) !== JSON.stringify(this.target)) {
        this.stale = true; this.error.textContent = "The Window changed. Cancel and reopen its repair.";
        this.error.hidden = false;
      }
      if (this.dialog && state.revision !== this.revision) {
        this.stale = true; this.error.textContent = "The Model changed. Cancel and reopen the repair.";
        this.error.hidden = false;
      }
    }
    this.selected = {};
    ((snapshot.value(state, PREFIX + "units.selected") || {}).units || []).forEach(function (reference) {
      this.selected[JSON.stringify(reference.entity_path)] = true;
    }, this);
    this.edits.consume(state); this.views.consume(state);
    if (this.cellEdits.pending || this.cellEdits.queue.length) this.refreshRows();
  };
  Schedule.prototype.refreshRows = function () {
    var inputs = [snapshot.value(this.state, PREFIX + "types") || this.owner.entries,
      this.units, this.areas, this.zones, this.faces, JSON.stringify(units.profile(fields.AREA_M2))];
    if (!this.inputs || inputs.some(function (input, index) { return input !== this.inputs[index]; }, this)) {
      this.projected = this.rows();
      this.inputs = inputs;
    }
    if (this.unsettled) {
      this.unsettled = false;
      this.cellEdits.refresh(this.projected, this.state);
    }
    return this.projected;
  };
  /* Opens the Type of each Window row SketchUp's selection has just reached, and notes the first to scroll to. */
  Schedule.prototype.follow = function (rows) {
    var previous = this.followed || {}, fresh = rows.filter(function (row) {
      return row.record.unit && this.selected[row.key] && !previous[row.key];
    }, this);
    this.followed = this.selected;
    fresh.forEach(function (row) { this.expanded[row.parent] = true; }, this);
    if (fresh.length) this.scrollTo = fresh[0].key;
  };
  /* A hidden tab, here or in the panel above, cannot scroll: the row waits to be shown, unless deselected. */
  Schedule.prototype.scrollToFollowed = function () {
    for (var node = this.root; node; node = node.parentNode) { if (node.hidden) return; }
    if (!this.scrollTo) return;
    var row = this.selected[this.scrollTo] && this.mount._table.rows[this.scrollTo];
    this.scrollTo = null;
    if (row && row.node.scrollIntoView) row.node.scrollIntoView({ block: "nearest" });
  };
  Schedule.prototype.paint = function () {
    if (this.disposed || !this.units) return;
    var self = this, rows = this.refreshRows();
    this.summary.textContent = this.enabled ? this.units.length + " Window" + (this.units.length === 1 ? "" : "s") :
      "Window occurrences are unavailable.";
    this.follow(rows);
    tables.table(this.mount, this.units, { rows: rows, expanded: this.expanded, tree: true,
      defaultWidths: { count: 84, sill_m: 96, offset_m: 96, opaque_area: 110, net_area: 130 },
      columns: [["actions", "Actions"], ["hierarchy", "Hierarchy"], ["name", "Window Type / Unit"], ["count", "Count"],
        ["zone", "Zone"], ["host", "Host Face"],
        ["sill_m", units.header("Sill", SILL, units.profile(SILL))],
        ["offset_m", units.header("Offset", OFFSET, units.profile(OFFSET))],
        ["opaque_area", units.header("Opaque elements", fields.AREA_M2, units.profile(fields.AREA_M2))],
        ["net_area", units.header("Net opaque host area", fields.AREA_M2, units.profile(fields.AREA_M2))],
        ["level", "Level"], ["state", "State"]],
      value: function (row, field) { return row.record[field] === undefined ? "" : row.record[field]; },
      selected: function (row) { return Boolean(row.record.unit && self.selected[row.key]); },
      mayToggle: function (row, opening) {
        if (opening || !self.drafted(row.key)) return true;
        self.owner.notice.show("Finish or cancel the Window edit first.");
        return false;
      },
      cell: function (cell, row, field) {
        if (!self.cellEdits.render(cell, row, field)) {
          if (cell.children.length) cell.replaceChildren();
          return false;
        }
        cell.classList.remove("is-muted");
        ui.tooltip(cell, field === "name" ? row.record.audit : self.offsetTooltip(row.record.unit, field));
        return true;
      },
      decorate: function (cell, row, field) {
        if (field === "name") {
          ui.tooltip(cell, row.record.audit || row.record.name);
        }
        if (field === "sill_m" || field === "offset_m") {
          cell.classList.remove("phc-editable-cell", "has-cell-error");
          cell.classList.toggle("is-numeric", Boolean(row.record.unit));
          cell.classList.toggle("is-muted", Boolean(row.record.unit && !row.record.unit.offsets));
          if (row.record.unit) ui.tooltip(cell, self.offsetTooltip(row.record.unit, field));
        }
        if (field === "opaque_area" && row.record.unit) {
          ui.tooltip(cell, "All opaque elements on the host Face. Its net opaque area leaves them out.");
        }
        // A Window Type nobody has placed yet reads as a quiet zero.
        if (field === "count") cell.classList.toggle("is-muted", row.record.count === 0);
      },
      disabled: Boolean(this.owner.guard()), actions: function (row) { return self.actions(row); },
      action: function (row, action, trigger) { self.act(row, action, trigger); },
      empty: "Add a Window Type, then Place it in SketchUp.",
      emptyAction: { label: "+ New Window Type", disabled: Boolean(this.owner.guard()), run: function () {
        self.owner.createType();
      } } });
    tables.orientNarrow(this.mount);
    this.scrollToFollowed();
    if (this.dialog) { this.apply.disabled = Boolean(this.edits.busy() || this.stale);
      this.cancel.disabled = this.edits.busy(); }
  };
  Schedule.prototype.dispose = function () {
    this.disposed = true; this.enabled = false; this.edits.reset(); this.views.reset(); this.close();
    this.cellEdits.dispose();
  };
  return { Schedule: Schedule };
});
