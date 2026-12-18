/* The piping schedule on the Piping pill, on the shared line-group schedule (html/line_groups/schedule.js): one row
   per run, grouped by Hot Water System, each trunk followed by its branches and each branch by its twigs, indented
   beneath it; then totals by role and by System. Twig rows carry an inline tap editor in their Run cell. */
PhComposerUI.define("features/piping/schedule", ["request", "workspace", "fields", "line_groups/schedule",
  "features/piping/shared"],
function (request, ui, fields, lineSchedule, shared) {
  "use strict";
  var LENGTH = fields.LENGTH_M, TEMPERATURE = fields.TEMPERATURE_C, HOURS = fields.HOURS_PER_DAY;
  var number = lineSchedule.number, header = lineSchedule.header;
  var COLUMNS = [["display_name", "Run"], ["system", "Hot Water System"], ["group", "Piping group"],
    ["role", "Role"], ["parent_name", "Parent"], ["pipe_type_name", "Pipe Type"], ["length_m", "Length"],
    ["line_count", "Lines"], ["values", "Role values"]];

  /* A trunk's multiplier and demand recirculation, or a recirculation run's temperature and hours. */
  function roleValues(run) {
    var values = run.values || {};
    if (run.role === "trunk") {
      return "× " + values.multiplier + (values.demand_recirculation ? " · demand recirculation" : "");
    }
    if (run.role === "recirculation") {
      return number(values.water_temp_c, TEMPERATURE, true) + " · " + number(values.daily_period, HOURS, true);
    }
    return "";
  }
  function field(run, name) {
    if (name === "system") return run.hot_water_system_name || "No Hot Water System";
    if (name === "role") return shared.roleLabel(run.role);
    if (name === "values") return roleValues(run);
    return run[name];
  }
  /* The runs in schedule order with each trunk's branches and each branch's twigs moved beneath it, with depth. Two
     runs may share a derived identifier (two placements of one group), so each row is keyed by its place in the read;
     a child goes under the first run bearing its parent's identifier. */
  function treeOrder(runs) {
    var children = Object.create(null), placed = Object.create(null), first = Object.create(null), ordered = [];
    var keyed = runs.map(function (run, index) { return Object.assign({ key: run.identifier + "#" + index }, run); });
    keyed.forEach(function (run) { if (!first[run.identifier]) first[run.identifier] = run.key; });
    keyed.forEach(function (run) {
      var parent = run.parent && first[run.parent];
      if (parent) (children[parent] = children[parent] || []).push(run);
    });
    function place(run, depth) {
      if (placed[run.key]) return;
      placed[run.key] = true;
      ordered.push(Object.assign({ order: ordered.length, depth: depth }, run));
      (children[run.key] || []).forEach(function (child) { place(child, depth + 1); });
    }
    keyed.forEach(function (run) { if (!(run.parent && first[run.parent])) place(run, 0); });
    keyed.forEach(function (run) { place(run, 0); });
    return ordered;
  }
  function TapEditor(schedule) {
    this.schedule = schedule;
    this.channel = request.channel(schedule.session, schedule.send, "piping-tap-name");
    this.editing = null;
    this.disposed = false;
  }
  TapEditor.prototype.stale = function () {
    var read = this.schedule.read, state = this.schedule.state;
    return Boolean(read.busy() || state && read.stale(state));
  };
  TapEditor.prototype.guard = function () {
    return this.channel.busy() ? "Wait for the tap name to save." : null;
  };
  TapEditor.prototype.render = function (state) {
    var outcome = this.channel.consume(state);
    if (outcome && outcome.status === "refused") {
      this.schedule.notify(outcome.message || "The tap name was not saved.", "warning");
    }
  };
  TapEditor.prototype.onRuns = function (runs) {
    if (!this.editing) return;
    var editing = this.editing;
    var match = runs.filter(function (run) {
      return run.key === editing.key && run.identifier === editing.identifier;
    })[0] || runs.filter(function (run) { return run.identifier === editing.identifier; })[0];
    if (!match) {
      if (editing.dirty) this.schedule.notify("That twig run changed or is no longer in the schedule.", "warning");
      this.stop(false);
      return;
    }
    editing.key = match.key;
    editing.run = match;
    var nextInitial = match.values && match.values.tap_name ? String(match.values.tap_name) : "";
    editing.initial = nextInitial;
    if (!editing.dirty) {
      editing.draft = nextInitial;
      editing.input.value = nextInitial;
    }
  };
  TapEditor.prototype.open = function (run, td) {
    var self = this;
    if (this.disposed || this.channel.busy() || this.schedule.locate.busy()) return;
    if (this.stale()) {
      this.schedule.notify("Refresh the schedule before naming a tap.", "warning");
      return;
    }
    if (this.editing && this.editing.key === run.key && this.editing.identifier === run.identifier) {
      this.editing.input.focus();
      return;
    }
    if (this.editing) this.stop(false);
    var initial = run.values && run.values.tap_name ? String(run.values.tap_name) : "";
    var editing = { key: run.key, identifier: run.identifier, run: run, td: td, initial: initial, draft: initial,
      dirty: false, leaving: false, focus: true };
    editing.root = ui.element("div", "piping-tap-edit");
    editing.root.addEventListener("click", function (event) { event.stopPropagation(); });
    editing.input = ui.element("input");
    editing.input.type = "text";
    editing.input.setAttribute("type", "text");
    editing.input.setAttribute("aria-label", "Tap name");
    editing.input.placeholder = "Tap name (blank clears)";
    editing.input.value = initial;
    editing.input.addEventListener("focus", function () { editing.leaving = false; });
    editing.input.addEventListener("input", function () {
      editing.draft = editing.input.value;
      editing.dirty = true;
    });
    editing.input.addEventListener("keydown", function (event) {
      if (event.key === "Enter") { event.preventDefault(); self.apply(true); }
      if (event.key === "Escape") { event.preventDefault(); self.stop(true); }
    });
    editing.input.addEventListener("blur", function (event) {
      var next = event && event.relatedTarget;
      if (next && editing.root.contains(next)) return;
      if (self.editing === editing && !editing.leaving) self.apply(false);
    });
    editing.applyButton = ui.iconButton("Apply tap name", "check", function () { self.apply(true); });
    editing.cancelButton = ui.iconButton("Cancel tap name", "clear", function () { self.stop(true); });
    [editing.applyButton, editing.cancelButton].forEach(function (button) {
      button.classList.add("row-icon");
      button.addEventListener("pointerdown", function () { editing.leaving = true; });
      button.addEventListener("mouseleave", function () { editing.leaving = false; });
      button.addEventListener("pointercancel", function () { editing.leaving = false; });
    });
    editing.root.appendChild(editing.input);
    editing.root.appendChild(editing.applyButton);
    editing.root.appendChild(editing.cancelButton);
    this.editing = editing;
    this.schedule.paint();
  };
  TapEditor.prototype.apply = function (explicit) {
    var editing = this.editing, self = this, schedule = this.schedule;
    if (!editing || this.channel.busy()) return;
    editing.leaving = false;
    var run = editing.run;
    var nextTap = String(editing.draft || "").replace(/\s+/g, " ").trim() || null;
    var currentTap = String(editing.initial || "").replace(/\s+/g, " ").trim() || null;
    var mixed = (run.findings || []).some(function (item) { return item.code === "piping.tap_name_mixed"; });
    if (nextTap === currentTap && !(explicit && mixed)) { this.stop(explicit); return; }
    if (schedule.locate.busy()) { schedule.notify("Wait for Locate to finish.", "warning"); return; }
    if (this.stale()) {
      schedule.notify("The Model changed since the schedule was read. Refresh the schedule, then apply again.",
        "warning");
      if (explicit) editing.focus = true;
      schedule.paint();
      return;
    }
    this.channel.run(shared.PREFIX + "pipes.set_tap", {
      edge_paths: JSON.parse(JSON.stringify(run.edge_paths)),
      tap_name: nextTap
    }, {
      onDone: function () {
        if (self.editing === editing) self.editing = null;
        schedule.notify(nextTap ? "Named tap " + nextTap + "." : "Cleared tap name.", "success");
        schedule.refreshRead();
      },
      onFail: function () { editing.focus = true; }
    });
    schedule.paint();
  };
  TapEditor.prototype.stop = function (restoreFocus) {
    if (!this.editing) return;
    var td = this.editing.td;
    this.editing = null;
    this.schedule.paint();
    if (restoreFocus && td && td._tapButton && td._tapButton.isConnected) td._tapButton.focus();
  };
  TapEditor.prototype.paintCell = function (td, run) {
    var self = this;
    if (this.editing && this.editing.key === run.key && this.editing.identifier === run.identifier) {
      this.editing.run = run;
      this.editing.td = td;
      var busy = this.channel.busy();
      this.editing.input.disabled = busy;
      this.editing.applyButton.disabled = busy;
      this.editing.cancelButton.disabled = busy;
      if (this.editing.root.parentNode !== td) td.replaceChildren(this.editing.root);
      if (this.editing.focus) {
        this.editing.focus = false;
        this.editing.input.focus();
        if (this.editing.input.select) this.editing.input.select();
      }
      return;
    }
    if (!td._tapRest) {
      td._tapRest = ui.element("div", "piping-run-cell");
      td._tapLabel = ui.element("span", "piping-run-label");
      td._tapButton = ui.iconButton("Name tap", "pencil", null);
      td._tapButton.classList.add("row-icon");
      td._tapButton.classList.add("piping-tap-button");
      td._tapButton.addEventListener("click", function (event) {
        event.stopPropagation();
        self.open(td._tapRun, td);
      });
      td._tapRest.appendChild(td._tapLabel);
      td._tapRest.appendChild(td._tapButton);
    }
    td._tapRun = run;
    var stale = this.stale();
    if (td._tapLabel.textContent !== run.display_name) td._tapLabel.textContent = run.display_name;
    ui.tooltip(td._tapLabel, run.display_name);
    ui.paintIconButton(td._tapButton, stale ? "Refresh the schedule before naming this tap" :
      "Name tap for " + run.display_name, "pencil");
    td._tapButton.disabled = this.channel.busy() || this.schedule.locate.busy() || stale;
    if (td._tapRest.parentNode !== td) td.replaceChildren(td._tapRest);
  };
  TapEditor.prototype.dispose = function () {
    this.disposed = true;
    this.editing = null;
    this.channel.reset();
  };

  function cell(td, run, name, schedule, editor) {
    if (name === "display_name") {
      // A branch sits under its trunk and a twig under its branch while the rows keep the schedule's order.
      var tree = schedule.controls.orderBy.value === "order" && ["", "system", "group"].indexOf(
        schedule.controls.groupBy.value) >= 0;
      td.style.paddingLeft = tree && run.depth ? 8 + 16 * run.depth + "px" : "";
      if (editor && run.role === "twig") {
        editor.paintCell(td, run);
      } else {
        if (td.textContent !== run.display_name) td.textContent = run.display_name;
      }
      return true;
    }
    if (name === "pipe_type_name" && !run.pipe_type_name) {
      td.textContent = "Missing type"; ui.tooltip(td, "Assign a Pipe Type to these lines"); return true;
    }
    return false;
  }
  function systemCell(td, record, name) {
    if (name === "system_name") { td.textContent = record.name; return true; }
    if (name === "recirculation_temperature_c") td.textContent = number(record[name], TEMPERATURE);
    else if (name === "recirculation_hours") td.textContent = number(record[name], HOURS);
    else td.textContent = number(name === "recirculation_length_m" ? record[name] :
      record.distribution_length_m[name], LENGTH);
    return true;
  }
  var VIEW = { columns: COLUMNS, field: field, cell: cell, order: treeOrder, initialGroup: "system",
    widths: { display_name: 200, system: 140, group: 130, role: 110, parent_name: 170, pipe_type_name: 120,
      length_m: 100, line_count: 70, values: 150 },
    groups: [["system", "Hot Water System"], ["group", "Piping group"], ["role", "Role"],
      ["pipe_type_name", "Pipe Type"]],
    placeholder: "Run, System or Pipe Type", toggles: { role: shared.BY_ROLE, pipe_type_name: shared.BY_TYPE },
    search: function (run) { return [run.display_name, field(run, "system"), run.pipe_type_name || ""].join(" "); },
    empty: "No pipes yet. Draw lines in a Piping group and assign them a Pipe Type and a role.",
    totals: [{ title: "By role", rows: function (value) { return value.totals.by_role; },
      key: function (row) { return row.role; }, widths: { role: 160, run_count: 80, line_count: 80 },
      columns: function () {
        return [["role", "Role"], ["run_count", "Runs"], ["line_count", "Lines"],
          ["length_m", header("Length", LENGTH)]];
      }, cell: function (td, row, name) {
        if (name === "role") { td.textContent = shared.roleLabel(row.role); return true; }
        if (name === "length_m") { td.textContent = number(row.length_m, LENGTH); return true; }
        return false;
      } },
    { title: "By Hot Water System", key: function (row) { return row.hot_water_system_id; },
      rows: function (value) {
        return (value.systems || []).filter(function (row) {
          var lengths = row.distribution_length_m;
          return lengths.trunk + lengths.branch + lengths.twig + row.recirculation_length_m > 0;
        });
      }, widths: { system_name: 160 }, cell: systemCell, columns: function () {
        return [["system_name", "Hot Water System"], ["trunk", header("Trunk", LENGTH)],
          ["branch", header("Branch", LENGTH)], ["twig", header("Twig", LENGTH)],
          ["recirculation_length_m", header("Recirculation", LENGTH)],
          ["recirculation_temperature_c", header("Recirc.", TEMPERATURE)],
          ["recirculation_hours", header("Recirc.", HOURS)]];
      } }] };

  function createView(schedule) {
    var editor = new TapEditor(schedule);
    return Object.assign({}, VIEW, {
      cell: function (td, run, name, owner) { return cell(td, run, name, owner, editor); },
      guard: function () { return editor.guard(); },
      render: function (state) { editor.render(state); },
      onRuns: function (runs) { editor.onRuns(runs); },
      dispose: function () { editor.dispose(); }
    });
  }

  return { VIEW: VIEW, createView: createView };
});
