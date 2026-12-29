/* The preview host's stand-in for CAD underlays (ph_composer.underlays.*), with synthetic drawings: the reads, the
   file choice, the writes, Show and Hide, and the point tool's state. It answers on the next turn, as SketchUp does,
   and guards writes by revision as host.js does. It is not the contract: tests/ruby/underlay_operations_test.rb and
   tests/ruby/underlay_point_tool_test.rb check the real host, and Ruby works out every fit (features/underlays/fit.rb).
   The preview settles a scale the same way only so the dialog shows each kind of answer.

   A split puts a synthetic row for each view in the sheet's place, whatever lines its box would take.

   A check drives the tool with `previewHost.underlays.pick(point)`, sets `pickerCancelled` for a dismissed picker,
   `importCause` for a failed import, and `empty` for a Model with no underlay. The grid starts with two grid lines
   and a height line; its check is synthetic, with each result (Ruby's is features/underlays/grid_check.rb): on a
   placed plan grid line A agrees, B is 24 mm off and any other finds no line; on an upright drawing every height
   line agrees and no grid line is found. `located` holds the lines the last grid Locate drew, null once cleared.
   Each row carries a synthetic `drawing_state`; `moveDrawing(id)` changes it as a move outside PH-Composer would,
   and `gridUnreadable` makes `grid.get` refuse as a stored grid that is not one does. */
(function (global) {
  "use strict";
  var PREFIX = "ph_composer.underlays.";
  var SLIPS = [["ft", "in", 12], ["in", "mm", 25.4], ["ft", "mm", 304.8], ["m", "mm", 1000], ["m", "in", 39.3700787],
    ["m", "ft", 3.2808399], ["cm", "mm", 10]];
  var NOTHING_WRITTEN = "Nothing was written.";
  var LINES_IN_A_VIEW = 1284;   // Also what a split answers for each view.
  var SHA256 = "0".repeat(64);

  function clone(value) { return JSON.parse(JSON.stringify(value)); }

  function rows() {
    return [
      { id: "und_Plan00000001", entity_path: [9001], readable: true, name: "First floor", kind: "plan",
        file_name: "first-floor.dxf", source_sha256: SHA256, placed: true,
        fit: { drawing_m: [[0, 0], [9.144, 0]], model_m: [[0, 0, 3.2], [9.144, 0, 3.2]], scale: 1 },
        placement: { height_m: 3.2, line_m: null, normal: null }, tag_name: "First floor", shown: true, locked: true,
        drawing_state: "state-plan-1" },
      { id: "und_South0000001", entity_path: [9002], readable: true, name: "South elevation", kind: "upright",
        file_name: "south.dwg", source_sha256: SHA256, placed: true,
        fit: { drawing_m: [[0, 0], [0.762, 0]], model_m: [[0, 0, 0], [9.144, 0, 0]], scale: 12 },
        placement: { height_m: 0, line_m: [[0, 0], [9.144, 0]], normal: [0, -1, 0] }, tag_name: "South elevation",
        shown: false, locked: true, drawing_state: "state-south-1" },
      { id: "und_Section00001", entity_path: [9003], readable: true, name: "Section A", kind: "plan",
        file_name: "section-a.dxf", source_sha256: SHA256, placed: false, fit: null, placement: null,
        tag_name: "Section A", shown: true, locked: true, drawing_state: "state-section-1" },
      { id: null, entity_path: [9004], readable: false, name: "Old site plan", kind: null,
        file_name: null, source_sha256: null, placed: false, fit: null, placement: null, tag_name: null,
        shown: true, locked: true, drawing_state: "state-old-1" }];
  }

  function grid() {
    return { lines: [{ label: "A", points_m: [[0, 0], [0, 9]] }, { label: "B", points_m: [[6, 0], [6, 9]] }],
      heights: [{ label: "First floor", height_m: 3.2 }] };
  }

  function Underlays(host) {
    this.host = host;
    this.rows = rows();
    this.grid = grid(); this.located = null;
    this.tool = { active: false, run: 0, purpose: null, id: null, points_m: [] };
    this.empty = false; this.pickerCancelled = false; this.importCause = null; this.gridUnreadable = false;
  }

  /* The drawing `id` moved outside PH-Composer, its record unchanged: a new drawing state and a new revision. */
  Underlays.prototype.moveDrawing = function (id) {
    this.rows.forEach(function (row) { if (row.id === id) row.drawing_state += "-moved"; });
    this.host.revision += 1;
    this.host.snapshot();
  };

  Underlays.prototype.list = function () { return this.empty ? [] : this.rows; };

  Underlays.prototype.sections = function () {
    return { [PREFIX + "point_tool"]: { status: "completed", value: clone(this.tool) } };
  };

  /* Handles the message when it is an underlay one; answers whether it did. */
  Underlays.prototype.receive = function (message) {
    var payload = message.payload || {};
    if (typeof payload.name !== "string" || payload.name.indexOf(PREFIX) !== 0) return false;
    var self = this, kinds = { "query.invoke": ["query", "query.result"], "action.invoke": ["action", "action.result"],
      "view.invoke": ["view", "view.result"], "setup.invoke": ["setup", "setup.result"] };
    var kind = kinds[message.type];
    if (!kind) return false;
    this.host.window.setTimeout(function () {
      var outcome = self[kind[0]](payload.name.slice(PREFIX.length), payload);
      if (kind[0] !== "query") self.host.snapshot();
      self.host.publish(kind[1], { request_id: payload.request_id, session: payload.session, outcome: outcome });
    }, 0);
    return true;
  };

  Underlays.prototype.done = function (value) {
    return { status: "completed", code: "ok", message: "Done.", effect: "none", revision: this.host.revision,
      value: value, affected: [], findings: [], detail: null };
  };

  Underlays.prototype.refuse = function (code, message, detail) {
    return { status: "refused", code: code, message: message, effect: "none", revision: this.host.revision,
      value: null, affected: [], findings: [], detail: detail || null };
  };

  Underlays.prototype.query = function (name, payload) {
    if (name === "list") return this.done({ underlays: clone(this.list()) });
    if (name === "selection") {
      return this.done({ groups: [{ entity_path: [9100], name: "Imported plan", marked: false, markable: true,
        code: null, message: null }], group_total: 1 });
    }
    if (name === "fit") return this.fit(payload.params);
    // The Split step's count of one box: every view holds the same lines, and one picked past 100 m holds none.
    if (name === "edges.list") {
      return this.done({ id: payload.params.id, edges_m: [], next_cursor: null,
        total: payload.params.box_m[0][0] >= 100 ? 0 : LINES_IN_A_VIEW });
    }
    if (name === "grid.get") {
      if (this.gridUnreadable) {
        return this.refuse("record.unreadable", "Grid settings cannot be used: the stored grid is null.");
      }
      return this.done(clone(this.grid));
    }
    if (name === "grid.check") return this.done(this.check());
    return this.refuse("query.unknown", "The preview does not answer " + name + ".");
  };

  /* A fit as Ruby would answer it, near enough for the dialog's words: the scale settled to 1 or a unit slip. */
  Underlays.prototype.fit = function (params) {
    var p = params.drawing_m, drawn = Math.hypot(p[1][0] - p[0][0], p[1][1] - p[0][1]), q = params.model_m;
    if (drawn < 0.01) return this.refuse("underlay.points_coincide", "The two points are under 10 mm apart.");
    var target = q ? Math.hypot(q[1][0] - q[0][0], q[1][1] - q[0][1]) : params.typed.distance_m;
    var measured = target / drawn, slip = null, scale = measured, exact = false;
    if (Math.abs(measured - 1) <= 0.001) { scale = 1; exact = true; }
    SLIPS.forEach(function (entry) {
      [[entry[0], entry[1], entry[2]], [entry[1], entry[0], 1 / entry[2]]].forEach(function (pair) {
        if (!exact && Math.abs(measured - pair[2]) <= 0.001 * pair[2]) {
          slip = { drawn: pair[0], read: pair[1], factor: pair[2] }; scale = pair[2]; exact = true;
        }
      });
    });
    var off = exact ? Math.abs(target - drawn * scale) : 0, warnings = [];
    if (!exact) warnings.push("scaled");
    if (off > 0.0016) warnings.push("point_2_off");
    var height = q ? q[0][2] : params.typed.point_1_m[2];
    return this.done({ kind: params.kind, drawing_m: p, model_m: q || [params.typed.point_1_m,
      [params.typed.point_1_m[0] + target, params.typed.point_1_m[1], height]], swapped: false, scale: scale,
    measured_scale: measured, exact: exact, slip: slip, turn_deg: 0, normal: [0, 0, 1], rise: 0,
    point_2_off_m: off, matrix: [scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, scale, 0, 0, 0, height, 1],
    warnings: warnings });
  };

  /* One checked line: where it lies at `height` in the plan, and the run found `offset` to its left, or none. */
  function lineRow(kind, label, points, height, offset) {
    var line = points.map(function (point) { return [point[0], point[1], height]; });
    if (offset === null) return { kind: kind, label: label, result: "none", offset_m: null, run_m: null, line_m: null };
    return { kind: kind, label: label, result: Math.abs(offset) <= 0.0016 ? "agrees" : "off", offset_m: offset,
      run_m: line.map(function (point) { return [point[0] - offset, point[1], point[2]]; }), line_m: line };
  }

  Underlays.prototype.check = function () {
    var self = this, entries = this.list().filter(function (row) { return row.readable; }).map(function (row) {
      var entry = { id: row.id, name: row.name, kind: row.kind, fit: clone(row.fit), result: "not_placed",
        worst: null, lines: [], drawing_state: row.drawing_state };
      if (!row.placed) return entry;
      var height = row.placement.height_m;
      if (row.kind === "plan") {
        entry.lines = self.grid.lines.map(function (line) {
          return lineRow("grid", line.label, line.points_m, height, line.label === "A" ? 0 : line.label === "B" ?
            -0.024 : null);
        });
      } else {
        entry.lines = self.grid.lines.map(function (line) { return lineRow("grid", line.label, [], 0, null); })
          .concat(self.grid.heights.map(function (line) {
            return lineRow("height", line.label, [[0, line.height_m], [9.144, line.height_m]], 0, 0);
          }));
      }
      var off = entry.lines.filter(function (line) { return line.result === "off"; });
      var none = entry.lines.filter(function (line) { return line.result === "none"; });
      var worst = off[0] || none[0];
      entry.result = !entry.lines.length ? "no_lines" : worst ? worst.result : "agrees";
      entry.worst = worst ? { kind: worst.kind, label: worst.label, offset_m: worst.offset_m } : null;
      return entry;
    });
    return { grid: clone(this.grid), underlays: entries };
  };

  Underlays.prototype.setup = function (name) {
    if (name !== "files.choose") return this.refuse("setup.unknown", "The preview does not answer " + name + ".");
    if (this.pickerCancelled) {
      return { status: "cancelled", code: "request.cancelled", message: "Cancelled. Nothing changed.",
        effect: "none", revision: this.host.revision, value: null, affected: [], findings: [], detail: null };
    }
    return this.done({ file_id: "ulf_Preview00001", file_name: "second-floor.dxf", size_bytes: 48213,
      sha256: SHA256 });
  };

  Underlays.prototype.find = function (id) {
    return this.rows.filter(function (row) { return row.id === id; })[0] || null;
  };

  Underlays.prototype.action = function (name, payload) {
    var host = this.host, params = payload.params, row;
    if (payload.expected_revision !== host.revision) {
      return this.refuse("revision.stale", "The Model changed since it was read. " + NOTHING_WRITTEN);
    }
    if (name === "grid.update") {
      if (JSON.stringify(params.expected_grid) !== JSON.stringify(this.grid)) {
        return this.refuse("target.changed", "Grid settings changed since they were read. " + NOTHING_WRITTEN);
      }
      this.grid = clone(params.grid);
      host.revision += 1;
      return this.done(clone(this.grid));
    }
    if (name === "import") {
      if (this.importCause) {
        return { status: "failed", code: "operation.failed", message: "The drawing was not imported.",
          effect: "none", revision: host.revision, value: null, affected: [], findings: [],
          detail: { cause: this.importCause } };
      }
      row = { id: "und_Second000001", entity_path: [9010], readable: true, name: params.name || "second-floor",
        kind: "plan", file_name: "second-floor.dxf", source_sha256: SHA256, placed: false, fit: null, placement: null,
        tag_name: "second-floor", shown: true, locked: true, drawing_state: "state-second-1" };
      this.rows.push(row); this.empty = false;
    } else if (name === "mark") {
      row = { id: "und_Marked000001", entity_path: params.entity_path, readable: true, name: "Imported plan",
        kind: "plan", file_name: null, source_sha256: null, placed: false, fit: null, placement: null,
        tag_name: "Imported plan", shown: true, locked: true, drawing_state: "state-marked-1" };
      this.rows.push(row);
    } else {
      row = this.find(params.id);
      if (!row) return this.refuse("target.not_found", "No underlay " + params.id + " is in this Model.");
      if (name === "place") {
        var answer = this.fit(params);
        if (answer.status !== "completed") return answer;
        row.kind = params.kind; row.placed = true;
        row.fit = { drawing_m: answer.value.drawing_m, model_m: answer.value.model_m, scale: answer.value.scale };
        row.placement = { height_m: answer.value.model_m[0][2], line_m: null, normal: params.kind === "plan" ? null :
          [0, -1, 0], point_2_off_m: answer.value.warnings.indexOf("point_2_off") >= 0 ?
          answer.value.point_2_off_m : null };
      } else if (name === "split") {
        var sheet = row, made = params.views.map(function (view, index) {
          return Object.assign(clone(sheet), { id: "und_View0000000" + (index + 1), entity_path: [9020 + index],
            name: view.name, tag_name: view.name, placed: false, fit: null, placement: null,
            drawing_state: "state-view-" + (index + 1) });
        });
        this.rows.splice.apply(this.rows, [this.rows.indexOf(sheet), 1].concat(made));
        host.revision += 1;
        return this.done({ views: made.map(function (view) {
          return { id: view.id, name: view.name, edges: LINES_IN_A_VIEW };
        }), edges_left: 4 });
      } else if (name === "rename") row.name = row.tag_name = params.name;
      else if (name === "remove") this.rows.splice(this.rows.indexOf(row), 1);
    }
    host.revision += 1;
    return this.done({ id: row.id, name: row.name, file_name: row.file_name });
  };

  Underlays.prototype.view = function (name, payload) {
    var params = payload.params, row = params.id ? this.find(params.id) : null;
    if (name === "grid.locate") {
      this.located = clone(params);
      return this.done({ lines: params.run_m ? 2 : 1 });
    }
    if (name === "grid.clear_locate") { this.located = null; return this.done({}); }
    if (name === "point_tool.start") {
      this.tool = { active: true, run: this.tool.run + 1, purpose: params.purpose, id: params.id || null,
        points_m: [] };
      return this.done(clone(this.tool));
    }
    // A stop naming an earlier run leaves the later one picking, as the host does.
    if (name === "point_tool.stop") {
      if (params.run === undefined || params.run === this.tool.run) this.tool.active = false;
      return this.done(clone(this.tool));
    }
    if (!row) return this.refuse("target.not_found", "No underlay " + params.id + " is in this Model.");
    if (name === "set_visible") { row.shown = params.visible; return this.done({ id: row.id, shown: row.shown }); }
    return this.done({ id: row.id, entity_path: row.entity_path });
  };

  /* One click of the point tool in SketchUp: it takes `point` and ends itself at the second. */
  Underlays.prototype.pick = function (point) {
    if (!this.tool.active) return;
    this.tool.points_m.push(point);
    if (this.tool.points_m.length >= 2) this.tool.active = false;
    this.host.snapshot();
  };

  global.PhComposerPreviewUnderlays = { create: function (host) { return new Underlays(host); } };
}(typeof window !== "undefined" ? window : this));
