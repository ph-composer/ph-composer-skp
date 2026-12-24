/* The requests behind Import from library: it loads every kind a library serves, reads the whole comparison with the
 * Model page by page (`ph_composer.library.compare`), and sends the chosen rows (`ph_composer.library.import`). The
 * comparison is Ruby's; nothing here works out how a row compares.
 *
 * `phase` is "pick" with no library chosen, "loading", "comparing", "ready", or "failed" with `error`. `rows` keeps
 * the last whole comparison while a new one is read, and `version` counts them. An edit in the Model or a catalog
 * loaded again elsewhere compares again; the caller keeps the answers that still fit. `changed()` runs after an
 * answer or a request that a repaint should show.
 */
PhComposerUI.define("library/import_session", ["library/adapters", "request", "snapshot"],
  function (adapters, request, snapshot) {
  "use strict";
  var PREFIX = "ph_composer.library";
  var PROVIDERS = PREFIX + ".provider_catalogs";
  var PAGE = 500;
  var LOADING = "loading";
  var LOAD_FAILED = "The library could not be read.";

  function ImportSession(session, send, changed) {
    this.session = session;
    this.changed = changed;
    this.loads = request.channel(session, send, "library-import-load", "setup.invoke");
    this.setup = request.channel(session, send, "library-import-file", "setup.invoke");
    this.queries = request.channel(session, send, "library-import-read", "query.invoke");
    this.actions = request.channel(session, send, "library-import");
    this.viewport = request.channel(session, send, "library-import-locate", "view.invoke");
    this.providers = [];
    this.available = false;
    this.version = 0;
    this.clear();
  }

  /* Forgets the chosen library and every request for it. */
  ImportSession.prototype.clear = function () {
    [this.loads, this.setup, this.queries, this.actions, this.viewport].forEach(function (channel) {
      channel.reset();
    });
    this.providerId = null;
    this.phase = "pick";
    this.error = "";
    this.rows = null;
    this.snapshots = Object.create(null);
    this.snapshotGenerations = {};
    this.opening = null;
    this.generations = null;
    this.seen = false;
    this.outdated = false;
    this.comparedAt = null;
  };

  ImportSession.prototype.provider = function () {
    var id = this.providerId;
    return this.providers.filter(function (row) { return row.id === id; })[0] || null;
  };

  /* The generation the panel's snapshot gives each kind of the chosen library, null where nothing is loaded. */
  ImportSession.prototype.published = function () {
    return (this.provider().catalogs || []).reduce(function (found, catalog) {
      found[catalog.kind] = catalog.generation || null;
      return found;
    }, {});
  };

  ImportSession.prototype.catalog = function (kind) {
    return (this.provider().catalogs || []).filter(function (row) { return row.kind === kind; })[0];
  };

  /* Each snapshot: the answers that arrived, then whether the comparison on screen still holds. */
  ImportSession.prototype.update = function (state) {
    var providers = state.session === this.session && snapshot.value(state, PROVIDERS);
    this.available = Boolean(providers);
    this.providers = providers || [];
    this.revision = state.revision;
    [this.setup, this.loads, this.queries, this.actions, this.viewport].forEach(function (channel) {
      channel.consume(state);
    });
    if (this.opening) this.open();
    if (!this.providerId) return;
    if (!this.provider()) {
      this.clear();
      this.error = "That library was removed. Choose another.";
      return;
    }
    if (this.phase === LOADING && this.waitingFor) this.followLoad();
    if (this.phase === "ready" && !this.actions.busy() && !this.setup.busy()) this.keepCurrent();
  };

  /* Compares again once the Model or a catalog has moved on, and loads again once a catalog was dropped. Generations
     only grow in a session. A snapshot can arrive behind the answer that loaded a catalog, so a catalog reads as
     dropped only after a snapshot has shown it. */
  ImportSession.prototype.keepCurrent = function () {
    var published = this.published();
    var used = this.generations;
    var kinds = Object.keys(used);
    var dropped = kinds.some(function (kind) { return !published[kind]; });
    if (dropped) {
      if (this.seen || this.outdated) this.choose(this.providerId);
      return;
    }
    if (kinds.every(function (kind) { return published[kind] >= used[kind]; })) this.seen = true;
    if (kinds.some(function (kind) { return published[kind] > used[kind]; })) {
      this.generations = published;
      this.compare();
    } else if (!this.outdated && this.revision > this.comparedAt) this.compare();
  };

  /* Reads library `id` afresh, so the comparison is with the file as it is now. */
  ImportSession.prototype.choose = function (id) {
    var again = id === this.providerId;
    var rows = this.rows;
    var snapshots = this.snapshots;
    var snapshotGenerations = this.snapshotGenerations;
    this.clear();
    if (again) {
      this.rows = rows;
      this.snapshots = snapshots;
      this.snapshotGenerations = snapshotGenerations;
    }
    this.providerId = id;
    var provider = this.provider();
    if (!provider) { this.fail("That library is not available."); return; }
    this.phase = LOADING;
    this.queue = provider.kinds.slice();
    this.generations = {};
    this.loadNext();
  };

  ImportSession.prototype.loadNext = function () {
    var self = this;
    var kind = this.queue.shift();
    this.waitingFor = null;
    this.following = false;
    if (!kind) { this.compare(); return; }
    this.loads.run(PREFIX + ".load", { provider_id: this.providerId, kind: kind, compact: true }, {
      onDone: function (outcome) { self.loaded(kind, outcome.value); },
      onFail: function (outcome) { self.fail(outcome.message || LOAD_FAILED); }
    });
    this.changed();
  };

  /* A file is read by the time its load answers. A hosted library's load answers `loading` and ends later; until a
     load ends well its catalog keeps the generation it had, `heldGeneration`, which is not what was asked for. */
  ImportSession.prototype.loaded = function (kind, catalog) {
    if (catalog.state === LOADING) {
      this.waitingFor = kind;
      this.heldGeneration = catalog.generation || 0;
      this.changed();
    } else if (catalog.failure || !catalog.generation) {
      this.fail(catalog.failure && catalog.failure.message || LOAD_FAILED);
    } else {
      this.generations[kind] = catalog.generation;
      this.loadNext();
    }
  };

  /* A snapshot taken before the load began still shows the catalog as it was, an earlier failure included. So the wait
     ends on a new generation, or on what follows a snapshot that showed the load running. */
  ImportSession.prototype.followLoad = function () {
    var catalog = this.catalog(this.waitingFor);
    if (!catalog) return;
    if (catalog.state === LOADING) {
      this.following = true;
      return;
    }
    if (catalog.generation > this.heldGeneration) this.loaded(this.waitingFor, catalog);
    else if (this.following) {
      this.fail(catalog.state === "cancelled" ? "Loading was cancelled." :
        catalog.failure && catalog.failure.message || LOAD_FAILED);
    }
  };

  ImportSession.prototype.compare = function () {
    this.phase = "comparing";
    this.error = "";
    this.outdated = false;
    this.comparedAt = this.revision;
    this.queries.reset();
    this.page([], null);
  };

  ImportSession.prototype.page = function (rows, cursor) {
    var self = this;
    var params = { provider_id: this.providerId, generations: this.generations, limit: PAGE };
    if (cursor) params.cursor = cursor;
    this.queries.run(PREFIX + ".compare", params, {
      onDone: function (outcome) {
        var read = rows.concat(outcome.value.rows);
        if (outcome.value.next_cursor) self.page(read, outcome.value.next_cursor);
        else self.readOptions(read);
      },
      onFail: function (outcome) { self.compareFailed(outcome); }
    });
    this.changed();
  };

  /* A page refused because the Model moved while the rest was read starts the comparison again. One refused because a
     catalog was loaded again waits for the snapshot that names the new one. */
  ImportSession.prototype.compareFailed = function (outcome) {
    if (outcome.code === "query.cursor_expired") { this.compare(); return; }
    if (outcome.code === "library.catalog_stale") {
      this.phase = "ready";
      this.outdated = true;
      this.changed();
      return;
    }
    this.fail(outcome.message || "The library could not be compared with this Model.");
  };

  /* A feature's option reads the row as the library gives it, so the catalogs of those kinds are read too. A catalog
     never changes within its generation, so one already read is kept. */
  ImportSession.prototype.readOptions = function (rows) {
    var self = this;
    var kinds = Object.keys(this.generations).filter(function (kind) {
      return adapters.importKindFor(kind).importOption && rows.some(function (row) { return row.kind === kind; });
    });
    var unread = kinds.filter(function (kind) { return self.snapshotGenerations[kind] !== self.generations[kind]; });
    this.reading = Object.create(null);
    Object.keys(this.snapshots).forEach(function (key) {
      if (unread.indexOf(JSON.parse(key)[0]) < 0) self.reading[key] = self.snapshots[key];
    });
    this.readSnapshots(rows, unread, null);
  };

  ImportSession.prototype.readSnapshots = function (rows, kinds, cursor) {
    var self = this;
    var kind = kinds[0];
    if (!kind) { this.finish(rows); return; }
    var params = { provider_id: this.providerId, kind: kind, generation: this.generations[kind], limit: PAGE };
    if (cursor) params.cursor = cursor;
    this.queries.run(PREFIX + ".catalog", params, {
      onDone: function (outcome) {
        outcome.value.rows.forEach(function (row) {
          self.reading[JSON.stringify([kind, row.library_id, row.record_id])] = row.snapshot;
        });
        var next = outcome.value.next_cursor;
        self.readSnapshots(rows, next ? kinds : kinds.slice(1), next);
      },
      onFail: function (outcome) { self.compareFailed(outcome); }
    });
  };

  ImportSession.prototype.finish = function (rows) {
    this.rows = rows;
    this.snapshots = this.reading;
    this.snapshotGenerations = Object.assign({}, this.generations);
    this.version += 1;
    this.phase = "ready";
    this.changed();
  };

  ImportSession.prototype.fail = function (message) {
    this.phase = "failed";
    this.error = message;
    this.changed();
  };

  /* Adds a library file the user picks and opens it. `said(message)` hears why nothing was added. */
  ImportSession.prototype.addFile = function (said) {
    var self = this;
    var before = this.providers.map(function (row) { return row.id; });
    this.setup.run(PREFIX + ".providers.add_file", {}, {
      onDone: function (outcome) {
        var added = outcome.value.filter(function (row) { return before.indexOf(row.id) < 0; })[0];
        if (!added) { said("That library is already in the list."); return; }
        self.opening = added.id;
        self.open();
      },
      onFail: function (outcome) { said(outcome.status === "cancelled" ? "" : outcome.message); }
    });
    this.changed();
  };

  /* The added library, once the panel's snapshot lists it, which may be after the answer that added it. */
  ImportSession.prototype.open = function () {
    var id = this.opening;
    if (!id || !this.providers.some(function (row) { return row.id === id; })) return;
    this.opening = null;
    this.choose(id);
  };

  /* Points the library at a newer file of the same project and reads it. */
  ImportSession.prototype.replaceFile = function (said) {
    var self = this;
    this.setup.run(PREFIX + ".providers.replace_file", { provider_id: this.providerId }, {
      onDone: function () { self.choose(self.providerId); },
      onFail: function (outcome) { said(outcome.status === "cancelled" ? "" : outcome.message); }
    });
    this.changed();
  };

  ImportSession.prototype.importRows = function (items, handlers) {
    this.actions.run(PREFIX + ".import", { provider_id: this.providerId, generations: this.generations, items: items },
      handlers);
    this.changed();
  };

  /* Whether an import was refused because the comparison no longer holds, which reads it again. */
  ImportSession.prototype.outdatedBy = function (outcome) {
    if (outcome.code === "library.catalog_stale") this.outdated = true;
    else if (outcome.code === "library.comparison_changed") this.compare();
    else return false;
    return true;
  };

  /* A refusal shows as the panel's own notice, over the open dialog. */
  ImportSession.prototype.locate = function (command) {
    this.viewport.run(command.name, command.params);
    this.changed();
  };

  /* Whether the rows on screen are what Ruby last compared, so they can be imported. */
  ImportSession.prototype.current = function () { return this.phase === "ready" && !this.outdated; };

  /* A write or a native file dialog is under way: the dialog waits for it rather than closing over it. */
  ImportSession.prototype.held = function () { return this.actions.busy() || this.setup.busy(); };

  ImportSession.prototype.dispose = function () {
    this.changed = function () {};
    this.clear();
  };

  return ImportSession;
});
