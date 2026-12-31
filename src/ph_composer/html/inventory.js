/* A record inventory: the shared table, view controls, cell edits and range edits over one snapshot
 * section. The feature supplies every record value, label and action through `config`.
 * `config.columnMenus` ({ sort: [field], filter: [field] }), when given, sorts and filters from each named
 * column's menu (column_menu.js) in place of Order by; a filter offers the column's values as shown, its
 * declared choices included. `config.headerActions(field, state)`, when given, adds a feature's own actions to
 * a column's header, before its menu; each is a `{ node, persistent }` (table.js). An owner with a create action
 * sets `emptyAction` ({ label, run }) to offer it in the empty state of a table with no records.
 * `config.defaultWidths` ({ field: px }) adds or replaces a column's starting width; `config.stickyWidths`
 * ({ field: px }) keeps those identity columns pinned beside Actions while the table scrolls sideways.
 * `config.search(record)` is the text the search field matches, and `config.placeholder` says what it is; both
 * default to the record's name and notes. `config.header(th, field)`, when given, finishes a column's header cell
 * (table.js), as for a column's help tooltip.
 * `config.optionalColumns` ([[field, label]]) are columns the user may hide from a Columns menu in the control
 * row; `config.hiddenColumns` ({ field: true }) is the session state that holds which are hidden, owned by the
 * feature so a rebuilt view keeps it. A held cell draft keeps every column where it is, and hiding a column clears
 * its filter. `config.readOnly(cell)` keeps a cell drawn but closed to typing and range edits (a value its row
 * does not take); a draft it holds can still be cancelled. */
PhComposerUI.define("inventory", ["request", "snapshot", "workspace", "table", "view_controls", "record_edits",
  "inventory_grid", "units", "unit_preferences", "column_menu"],
function (request, snapshot, ui, tables, viewControls, RecordEdits, Grid, units, preferences, columnMenus) {
  "use strict";
  function RangeEdits(session, send, action, notice, changed) {
    this.requests = request.channel(session, send, "range-edits");
    this.action = action;
    this.notice = notice;
    this.changed = changed;
    this.queue = [];
    this.disposed = false;
  }
  RangeEdits.prototype.busy = function () { return this.requests.busy() || this.queue.length > 0; };
  RangeEdits.prototype.submit = function (changes) {
    if (this.disposed || this.enabled === false || this.busy()) return;
    this.queue = JSON.parse(JSON.stringify(changes));
    this.next();
  };
  RangeEdits.prototype.next = function () {
    if (!this.requests.busy() && this.queue.length) this.requests.run(this.action, this.queue.shift());
    this.changed();
  };
  RangeEdits.prototype.refresh = function (state) {
    var outcome = this.requests.consume(state);
    if (!outcome) return;
    if (outcome.status !== "completed") {
      this.queue = [];
      var complaint = snapshot.complaint(outcome, "The remaining range edits were not applied.");
      if (complaint) this.notice(complaint);
    } else this.next();
  };
  RangeEdits.prototype.withdraw = function () {
    this.enabled = false;
    this.queue = [];
    this.requests.reset();
  };
  RangeEdits.prototype.dispose = function () {
    this.disposed = true;
    this.withdraw();
  };
  // Inventory owns the shared mechanics; the feature supplies every record value, label and action. A display
  // preference change reaches it through the panel's one repaint, so it holds no preference subscription.
  function Inventory(root, session, send, notice, changed, config) {
    var self = this;
    this.root = root;
    this.config = config;
    this.changed = changed;
    this.records = [];
    this.requests = request.channel(session, send, config.label + "-action");
    this.ranges = new RangeEdits(session, send, config.action, notice, changed);
    this.edits = new RecordEdits(session, send, notice, { action: config.action, fields: config.editable,
      quantities: config.quantities, selectFields: config.selectFields, requiredFields: ["name"],
      normalize: config.normalize, validate: config.validate, navigateOnCommit: false, readOnly: config.readOnly,
      rawValue: config.rawValue, send: config.send,
      enabled: function (state) { return Boolean(snapshot.value(state, config.section)) &&
          !self.ranges.busy() && !self.externalBusy; },
      label: function (row, field) { return row.record.values.name + " " + self.columnLabel(field); },
      recordLabel: config.label });
    this.menus = Object.create(null);
    this.controls = new viewControls.ViewControls({ label: config.label,
      placeholder: config.placeholder || "Name or notes",
      fields: config.columns, groups: config.groups, count: config.count, columnSort: Boolean(config.columnMenus),
      guard: function () { return self.guard(); }, refused: notice },
      function () {
        if (self.dirty()) self.controls.collapsed = Object.create(null);
        changed();
      });
    this.unreadable = ui.element("p", "phc-inventory-warning");
    this.unreadable.setAttribute("role", "status");
    root.appendChild(this.unreadable);
    this.scroll = ui.element("div", "phc-table-scroll phc-inventory-table");
    this.hidden = config.hiddenColumns || {};
    this.grid = new Grid({ edits: this.edits, scroll: this.scroll, toolbarParent: this.controls.root,
      hiddenColumns: function () { return self.hidden; }, isBusy: function () { return self.busy(); }, notify: notice,
      changeFor: config.changeFor, submitBatch: function (changes) { self.ranges.submit(changes); } });
    if (config.optionalColumns && config.optionalColumns.length) {
      this.columnsMenu = this.buildColumnsMenu(notice);
      this.controls.root.appendChild(this.columnsMenu.root);
    }
    // A feature's tab settings (`config.settings`, nodes it owns) end the action bar after the view controls.
    if (config.settings && config.settings.length) {
      this.settingsRoot = ui.element("div", "phc-inventory-settings");
      config.settings.forEach(function (node) { self.settingsRoot.appendChild(node); });
      this.controls.root.appendChild(this.settingsRoot);
    }
    root.appendChild(this.controls.root);
    root.appendChild(this.scroll);
  }
  /* Columns: one setting choice per optional column, pressed while it shows. It fills as it opens, so it always
     lists the state in force. */
  Inventory.prototype.buildColumnsMenu = function (notice) {
    var self = this, menu = new ui.ActionMenu("Columns", { icon: "columns", onOpen: function () {
      menu.content.replaceChildren();
      self.config.optionalColumns.forEach(function (column) {
        var item = menu.add(column[1], function () { self.toggleColumn(column[0], notice); });
        item.classList.add("phc-setting-choice");
        item.setAttribute("aria-pressed", String(!self.hidden[column[0]]));
      });
    } });
    menu.root.classList.add("phc-control-menu");
    return menu;
  };
  Inventory.prototype.toggleColumn = function (field, notice) {
    // A held edit or a request keeps the table as it is, so its cell and Cancel stay in view.
    var reason = this.guard();
    if (reason) { notice(reason); return false; }
    var hiding = !this.hidden[field];
    // No filter applies without a column to clear it from; clearing one repaints, as showing a column must.
    if (hiding && this.controls.columnFilter(field)) {
      this.hidden[field] = true;
      if (!this.controls.filterColumn(field, null)) { delete this.hidden[field]; return false; }
      return true;
    }
    if (hiding) this.hidden[field] = true; else delete this.hidden[field];
    this.changed();
    return true;
  };
  Inventory.prototype.columnLabel = function (field) {
    return this.config.columns.filter(function (entry) { return entry[0] === field; })[0][1];
  };
  /* A value as a filter compares it: a blank is "". */
  function filterKey(value) { return value === null || value === undefined ? "" : String(value); }
  /* The values a column offers to filter by: its declared choices in their order, then any other value a record
     holds, the blank last. */
  Inventory.prototype.filterValues = function (field) {
    var config = this.config, choices = (config.selectFields || {})[field] || [], seen = Object.create(null);
    var values = [], labels = Object.create(null);
    function add(value, label) {
      if (seen[value]) return;
      seen[value] = true; values.push(value); labels[value] = label;
    }
    choices.forEach(function (choice) {
      if (typeof choice === "string") add(choice, choice); else add(choice.value, choice.label);
    });
    this.records.forEach(function (record) {
      var value = filterKey(config.value(record, field));
      add(value, value || "None");
    });
    return values.sort(function (a, b) { return Number(!a) - Number(!b); }).map(function (value) {
      return { value: value, label: labels[value] || "None" };
    });
  };
  Inventory.prototype.columnMenu = function (field, label) {
    var self = this, spec = this.config.columnMenus, menu = this.menus[field], controls = this.controls;
    if (!menu) {
      menu = this.menus[field] = new columnMenus.ColumnMenu({ label: label,
        sort: spec.sort && spec.sort.indexOf(field) >= 0 ? { current: function () {
          return controls.columnDirection(field);
        }, choose: function (direction, chosenLabel) {
          controls.sortBy(field, direction, chosenLabel || menu.options.label);
        } } : null,
        filter: spec.filter && spec.filter.indexOf(field) >= 0 ? {
          values: function () { return self.filterValues(field); },
          shown: function () { return controls.columnFilter(field); },
          set: function (values) { return controls.filterColumn(field, values); } } : null });
    }
    // The label carries a unit, which a unit switch changes.
    menu.options.label = label;
    menu.paint();
    return menu;
  };
  Inventory.prototype.dirty = function (id) {
    return Object.keys(this.edits.cells).some(function (key) {
      var cell = this.edits.cells[key];
      return (!id || cell.row.record.id === id) && cell.status !== "clean";
    }, this);
  };
  Inventory.prototype.busy = function () {
    return this.ranges.busy() || this.requests.busy() || Boolean(this.edits.pending) || Boolean(this.externalBusy);
  };
  Inventory.prototype.guard = function () {
    if (this.disposed) return "This inventory belongs to a previous Model.";
    if (this.busy()) return "Wait for the Model operation to finish.";
    return this.dirty() ? "Finish or cancel the cell draft before changing sections or hiding rows." : null;
  };
  Inventory.prototype.render = function (state, shown) {
    if (this.disposed) return;
    var self = this, config = this.config, payload = snapshot.value(state, config.section);
    this.records = payload ? payload.records : [];
    this.enabled = Boolean(payload);
    this.unreadable.textContent = payload ? (payload.unreadable || []).map(function (record) {
      return record.id + ": " + record.message;
    }).join(" ") : "";
    this.unreadable.hidden = !this.unreadable.textContent;
    this.ranges.enabled = Boolean(payload);
    if (!payload) {
      this.ranges.withdraw();
      this.requests.reset();
    }
    this.ranges.refresh(state);
    var outcome = this.requests.consume(state);
    var complaint = outcome && snapshot.complaint(outcome, "The action was not applied.");
    if (complaint) config.notice(complaint);
    // Results still settle off screen. Only a pending edit needs its current record there.
    if (shown === false) {
      if (this.edits.pending || this.edits.queue.length) {
        this.edits.refresh(this.records.map(function (record) {
          return { key: record.id, record: record, tier: config.label, depth: 0, parent: null };
        }), state);
      }
      return;
    }
    var columns = config.columns.map(function (entry) {
      var descriptor = (config.quantities || {})[entry[0]];
      return [entry[0], descriptor ? units.header(entry[1], descriptor, preferences.current()) : entry[1]];
    });
    this.controls.setFields(columns);
    var drafts = new Set();
    Object.keys(this.edits.cells).forEach(function (key) {
      var cell = self.edits.cells[key];
      if (cell.status !== "clean") drafts.add(cell.row.record.id);
    });
    if (drafts.size) this.controls.collapsed = Object.create(null);
    var projected = this.controls.project(this.records, { value: config.value,
      search: config.search || function (record) { return record.values.name + " " + (record.values.notes || ""); },
      group: config.group, columnMatch: function (record, filters) {
        return Object.keys(filters).every(function (field) {
          return filters[field].indexOf(filterKey(config.value(record, field))) >= 0;
        });
      }, tie: function (a, b) {
        return ui.compareText(a.values.name, b.values.name) || ui.compareText(a.id, b.id);
      }, retain: function (record) { return drafts.has(record.id); } });
    var rows = projected.records.map(function (record) {
      return { key: record.id, record: record, tier: config.label, depth: 0, parent: null };
    });
    this.edits.batchPending = this.ranges.busy();
    this.edits.refresh(rows, state);
    var cells = [];
    this.tableOptions = { rows: rows, columns: [["actions", "Actions"]].concat(columns),
      stickyWidths: config.stickyWidths || {},
      hiddenColumns: this.hidden,
      defaultWidths: Object.assign({ name: 228, notes: 180, color: 60, category: 170, exterior_condition: 140,
        total_thickness_mm: 104 }, config.defaultWidths),
      disabled: !payload || this.busy(),
      value: function (row, field) { return config.value(row.record, field); },
      rowHidden: projected.hidden, group: projected.group, visibleCount: projected.visibleCount,
      toggleGroup: function (key) {
        var reason = self.guard();
        if (reason) config.notice(reason);
        else self.controls.toggleGroup(key);
      }, actions: config.actions, action: config.actionFor, actionsCell: config.actionsCell, header: config.header,
      cell: function (td, row, field, value) {
        if (config.cell && config.cell(td, row, field, value)) return true;
        if (!self.edits.render(td, row, field)) return false;
        cells.push(self.grid.bind(td, row, field, !payload || self.ranges.busy()));
        if (config.afterCell) config.afterCell(td, row, field);
        return true;
      // With no records at all the next step is to make one; a filter that hides them all says that instead.
      }, empty: payload ? (this.records.length ? "No " + config.label + " records match this view." :
        "No " + config.label + " records yet.") :
        snapshot.message(snapshot.section(state, config.section) || {}, config.label + " records are unavailable."),
      emptyAction: payload && !this.records.length && this.emptyAction ?
        Object.assign({ disabled: this.busy() }, this.emptyAction) : null };
    if (config.columnMenus || config.headerActions) {
      var labels = Object.create(null), spec = config.columnMenus || {};
      columns.forEach(function (column) { labels[column[0]] = column[1]; });
      this.tableOptions.headerActions = function (field) {
        var own = config.headerActions ? config.headerActions(field, state) : [];
        if ((spec.sort || []).indexOf(field) < 0 && (spec.filter || []).indexOf(field) < 0) return own;
        var menu = self.columnMenu(field, labels[field]);
        return own.concat([{ node: menu.root, persistent: menu.filtered() }]);
      };
    }
    if (config.tableId) this.tableOptions = ui.composeTable(config.tableId, this.tableOptions, state,
      this.requests.transport);
    var composedAction = this.tableOptions.action;
    this.tableOptions.action = function (row, action, control) {
      if (action.tableContributor) {
        var reason = self.guard();
        if (reason) { config.notice(reason); return; }
      }
      composedAction(row, action, control);
    };
    tables.table(this.scroll, this.records, this.tableOptions);
    this.grid.refresh(cells);
  };
  Inventory.prototype.dispose = function () {
    this.disposed = true;
    this.edits.dispose();
    this.grid.dispose();
    this.ranges.dispose();
    this.requests.reset();
  };
  return { Inventory: Inventory, RangeEdits: RangeEdits };
});
