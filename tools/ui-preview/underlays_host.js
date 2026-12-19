/* The preview host's stand-in for CAD underlays (ph_composer.underlays.*), with synthetic drawings: the reads, the
   file choice, the writes, Show and Hide, and the point tool's state. It answers on the next turn, as SketchUp does,
   and guards writes by revision as host.js does. It is not the contract: tests/underlay_operations_test.rb and
   tests/underlay_point_tool_test.rb check the real host, and Ruby works out every fit (features/underlays/fit.rb).
   The preview settles a scale the same way only so the dialog shows each kind of answer.

   A check drives the tool with `previewHost.underlays.pick(point)`, sets `pickerCancelled` for a dismissed picker,
   `importCause` for a failed import, and `empty` for a Model with no underlay. */
(function (global) {
  "use strict";
  var PREFIX = "ph_composer.underlays.";
  var SLIPS = [["ft", "in", 12], ["in", "mm", 25.4], ["ft", "mm", 304.8], ["m", "mm", 1000], ["m", "in", 39.3700787],
    ["m", "ft", 3.2808399], ["cm", "mm", 10]];
  var NOTHING_WRITTEN = "Nothing was written.";

  function clone(value) { return JSON.parse(JSON.stringify(value)); }

  function rows() {
    return [
      { id: "und_Plan00000001", entity_path: [9001], readable: true, name: "First floor", kind: "plan",
        file_name: "first-floor.dxf", placed: true,
        fit: { drawing_m: [[0, 0], [9.144, 0]], model_m: [[0, 0, 3.2], [9.144, 0, 3.2]], scale: 1 },
        placement: { height_m: 3.2, line_m: null, normal: null }, tag_name: "First floor", shown: true, locked: true },
      { id: "und_South0000001", entity_path: [9002], readable: true, name: "South elevation", kind: "upright",
        file_name: "south.dwg", placed: true,
        fit: { drawing_m: [[0, 0], [0.762, 0]], model_m: [[0, 0, 0], [9.144, 0, 0]], scale: 12 },
        placement: { height_m: 0, line_m: [[0, 0], [9.144, 0]], normal: [0, -1, 0] }, tag_name: "South elevation",
        shown: false, locked: true },
      { id: "und_Section00001", entity_path: [9003], readable: true, name: "Section A", kind: "plan",
        file_name: "section-a.dxf", placed: false, fit: null, placement: null, tag_name: "Section A", shown: true,
        locked: true },
      { id: null, entity_path: [9004], readable: false, name: "Old site plan", kind: null, file_name: null,
        placed: false, fit: null, placement: null, tag_name: null, shown: true, locked: true }];
  }

  function Underlays(host) {
    this.host = host;
    this.rows = rows();
    this.tool = { active: false, run: 0, purpose: null, id: null, points_m: [] };
    this.empty = false; this.pickerCancelled = false; this.importCause = null;
  }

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

  Underlays.prototype.setup = function (name) {
    if (name !== "files.choose") return this.refuse("setup.unknown", "The preview does not answer " + name + ".");
    if (this.pickerCancelled) {
      return { status: "cancelled", code: "request.cancelled", message: "Cancelled. Nothing changed.",
        effect: "none", revision: this.host.revision, value: null, affected: [], findings: [], detail: null };
    }
    return this.done({ file_id: "ulf_Preview00001", file_name: "second-floor.dxf", size_bytes: 48213,
      sha256: "0".repeat(64) });
  };

  Underlays.prototype.find = function (id) {
    return this.rows.filter(function (row) { return row.id === id; })[0] || null;
  };

  Underlays.prototype.action = function (name, payload) {
    var host = this.host, params = payload.params, row;
    if (payload.expected_revision !== host.revision) {
      return this.refuse("revision.stale", "The Model changed since it was read. " + NOTHING_WRITTEN);
    }
    if (name === "import") {
      if (this.importCause) {
        return { status: "failed", code: "operation.failed", message: "The drawing was not imported.",
          effect: "none", revision: host.revision, value: null, affected: [], findings: [],
          detail: { cause: this.importCause } };
      }
      row = { id: "und_Second000001", entity_path: [9010], readable: true, name: params.name || "second-floor",
        kind: "plan", file_name: "second-floor.dxf", placed: false, fit: null, placement: null,
        tag_name: "second-floor", shown: true, locked: true };
      this.rows.push(row); this.empty = false;
    } else if (name === "mark") {
      row = { id: "und_Marked000001", entity_path: params.entity_path, readable: true, name: "Imported plan",
        kind: "plan", file_name: null, placed: false, fit: null, placement: null, tag_name: "Imported plan",
        shown: true, locked: true };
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
      } else if (name === "rename") row.name = row.tag_name = params.name;
      else if (name === "remove") this.rows.splice(this.rows.indexOf(row), 1);
    }
    host.revision += 1;
    return this.done({ id: row.id, name: row.name, file_name: row.file_name });
  };

  Underlays.prototype.view = function (name, payload) {
    var params = payload.params, row = params.id ? this.find(params.id) : null;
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
