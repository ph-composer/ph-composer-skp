/* The preview's stand-in for Import from library (`ph_composer.library.compare`, `.import`, `.load`, the catalog of
   its installation products and `providers.replace_file`), on `?fixture=libraryimport`. What it answers first is
   tests/fixtures/library/import_review.json, which Ruby writes from a real comparison
   (tests/ruby/library_import_review_test.rb), so the rows are the shape the dialog meets in SketchUp. It is not the
   contract: an imported row only reads as matching afterwards, and Ruby's rules are tests/ruby/library_import_test.rb.

   `previewHost.libraryImport.rows` is the comparison, for a check to grow or change before the dialog opens.
   `reload()` loads every catalog again, as another placement's Refresh does, and `edit()` moves the Model on. */
(function (global) {
  "use strict";
  var LIBRARY = "ph_composer.library.";
  var REVIEW = "../../tests/fixtures/library/import_review.json";

  function clone(value) { return JSON.parse(JSON.stringify(value)); }

  function readReview() {
    var request = new global.XMLHttpRequest();
    request.open("GET", REVIEW, false);
    request.send();
    return JSON.parse(request.responseText);
  }

  function LibraryImport(host) {
    var review = readReview();
    this.host = host;
    this.provider = review.provider;
    this.rows = review.comparison.rows;
    this.installations = review.installations;
    this.generations = {};
    this.generation = 0;
    host.libraryProviders.push(clone(review.provider));
    host.windows.settings = clone(review.settings);
    host.windows.psi_install_types = host.windows.psi_install_types || { records: [], unreadable: [] };
  }

  LibraryImport.prototype.catalogs = function () {
    var generations = this.generations;
    return this.provider.kinds.map(function (kind) {
      var generation = generations[kind] || null;
      return { kind: kind, generation: generation, state: generation ? "loaded" : "unloaded", failure: null,
        age_seconds: generation ? 0 : null, freshness: {} };
    });
  };

  LibraryImport.prototype.reload = function () {
    var self = this;
    this.provider.kinds.forEach(function (kind) { self.generations[kind] = ++self.generation; });
    this.host.snapshot();
  };

  LibraryImport.prototype.edit = function () {
    this.host.revision += 1;
    this.host.snapshot();
  };

  LibraryImport.prototype.done = function (value, effect) {
    return { status: "completed", code: "ok", message: "Done.", effect: effect || "none",
      revision: this.host.revision, value: value };
  };

  LibraryImport.prototype.refused = function (code, message) {
    return { status: "refused", code: code, message: message, effect: "none", revision: this.host.revision };
  };

  /* Answers a message meant for this library, on a later turn as the host does; false leaves it to host.js. */
  LibraryImport.prototype.receive = function (message) {
    var payload = message.payload || {};
    var params = payload.params || {};
    var name = String(payload.name || "").indexOf(LIBRARY) === 0 ? payload.name.slice(LIBRARY.length) : "";
    var answers = { load: "load", compare: "compare", catalog: "catalog", import: "write",
      "providers.replace_file": "replace" };
    if (!answers[name] || params.provider_id !== this.provider.id) return false;
    var self = this;
    this.host.window.setTimeout(function () {
      var outcome = self[answers[name]](params);
      self.host.snapshot();
      self.host.publish(message.type.replace(".invoke", ".result"), { request_id: payload.request_id,
        session: payload.session, outcome: outcome });
    }, 0);
    return true;
  };

  LibraryImport.prototype.load = function (params) {
    this.generations[params.kind] = ++this.generation;
    return this.done(this.catalogs().filter(function (row) { return row.kind === params.kind; })[0]);
  };

  LibraryImport.prototype.replace = function () {
    this.generations = {};
    return this.done([clone(this.provider)]);
  };

  LibraryImport.prototype.compare = function (params) {
    var generations = this.generations;
    var stale = Object.keys(params.generations).some(function (kind) {
      return params.generations[kind] !== generations[kind];
    });
    if (stale) return this.refused("library.catalog_stale", "The library was loaded again.");
    var offset = Number(params.cursor || 0);
    var end = Math.min(this.rows.length, offset + params.limit);
    return this.done({ provider_id: params.provider_id, generations: params.generations, states: {},
      rows: clone(this.rows.slice(offset, end)), total: this.rows.length,
      next_cursor: end < this.rows.length ? String(end) : null });
  };

  LibraryImport.prototype.catalog = function (params) {
    var rows = params.kind === "psi_install_types" ? this.installations : [];
    return this.done({ rows: clone(rows), total: rows.length, next_cursor: null });
  };

  LibraryImport.prototype.write = function (params) {
    var self = this;
    var counts = { created: 0, updated: 0, linked: 0, kept: 0 };
    params.items.forEach(function (item) {
      var row = self.rows.filter(function (candidate) {
        return candidate.kind === item.kind && candidate.record_id === item.record_id;
      })[0];
      var linked = row.state === "link" && item.choice === "use_library";
      counts[linked ? "linked" : { create: "created", use_library: "updated", keep_local: "kept" }[item.choice]] += 1;
      var id = item.local_id || row.kind + "_preview_" + row.record_id;
      if (item.assignment) self.assign(id, row.display_label);
      if (item.choice === "keep_local") return;
      Object.assign(row, { state: "same", choices: [], default_choice: null, differences: [],
        candidates: [{ id: id, display_label: row.display_label, differences: [], removed_user_data: [],
          use_count: {} }] });
    });
    this.host.revision += 1;
    return this.done(Object.assign({ items: [] }, counts), "committed");
  };

  /* The Model's default installation, with the record it names where this Model does not list it. */
  LibraryImport.prototype.assign = function (id, name) {
    var records = this.host.windows.psi_install_types.records;
    this.host.windows.settings.default_psi_install_id = id;
    if (records.some(function (record) { return record.id === id; })) return;
    records.push({ id: id, values: { name: name, psi_w_mk: this.installations[0].snapshot.psi_w_mk, notes: "" },
      uses: [], use_count: 0 });
  };

  global.PhComposerPreviewLibraryImport = { create: function (host) { return new LibraryImport(host); } };
}(typeof window !== "undefined" ? window : this));
