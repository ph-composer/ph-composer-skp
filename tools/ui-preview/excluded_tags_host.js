/* The preview host's stand-in for Excluded SketchUp tags (ph_composer.excluded_tags.*), with synthetic
   tags, nested folders, kept PH-Composer holders, and heavy CAD Edge counts. It answers on the next turn
   for queries and actions as SketchUp does, and guards writes by revision and expected_entries. It is not
   the contract: tests/ruby/excluded_tags_test.rb checks the real host. */
(function (global) {
  "use strict";
  var PREFIX = "ph_composer.excluded_tags.";
  var NOTHING_WRITTEN = "Nothing was written.";

  function clone(value) { return JSON.parse(JSON.stringify(value)); }

  function ExcludedTagsHost(host, config) {
    var data = config ? clone(config) : {};
    this.host = host;
    this.tree = data.tree || [];
    this.entries = data.entries || [];
    this.keptHolders = data.keptHolders || [];
    this.suggestionDismissed = Boolean(data.suggestionDismissed);
    this.thresholdEdges = data.thresholdEdges || 100000;
    this.locatedPaths = [];
  }

  ExcludedTagsHost.prototype.indexLive = function () {
    var folders = Object.create(null);
    var tags = Object.create(null);
    var parentName = Object.create(null);
    var covered = Object.create(null);

    function walk(nodes, parentFolder) {
      var descendantNames = [];
      var descendantIds = [];
      (nodes || []).forEach(function (item) {
        if (item.kind === "folder") {
          folders[item.persistent_id] = item;
          parentName["folder:" + item.persistent_id] = parentFolder ? parentFolder.name : null;
          var sub = walk((item.folders || []).concat(item.tags || []), item);
          covered[item.persistent_id] = sub;
          descendantNames = descendantNames.concat(sub.names);
          descendantIds = descendantIds.concat(sub.ids);
        } else {
          tags[item.persistent_id] = item;
          parentName["tag:" + item.persistent_id] = parentFolder ? parentFolder.name : null;
          descendantNames.push(item.name);
          descendantIds.push(item.persistent_id);
        }
      });
      return { names: descendantNames, ids: descendantIds };
    }
    walk(this.tree, null);
    return { folders: folders, tags: tags, parentName: parentName, covered: covered };
  };

  ExcludedTagsHost.prototype.excludedTagIds = function (live) {
    var ids = Object.create(null);
    this.entries.forEach(function (entry) {
      if (entry.kind === "tag" && live.tags[entry.persistent_id]) {
        ids[entry.persistent_id] = true;
      } else if (entry.kind === "folder" && live.folders[entry.persistent_id]) {
        (live.covered[entry.persistent_id].ids || []).forEach(function (pid) { ids[pid] = true; });
      }
    });
    return ids;
  };

  ExcludedTagsHost.prototype.summary = function () {
    var live = this.indexLive();
    var excludedIds = this.excludedTagIds(live);
    var entries = this.entries.map(function (entry) {
      if (entry.kind === "folder") {
        var folder = live.folders[entry.persistent_id];
        if (!folder) {
          return { kind: "folder", persistent_id: entry.persistent_id, stored_name: entry.name,
            name: entry.name, missing: true, folder_name: null, covered_tags: [] };
        }
        return { kind: "folder", persistent_id: entry.persistent_id, stored_name: entry.name,
          name: folder.name, missing: false, folder_name: live.parentName["folder:" + entry.persistent_id] || null,
          covered_tags: (live.covered[entry.persistent_id].names || []).slice() };
      }
      var tag = live.tags[entry.persistent_id];
      if (!tag) {
        return { kind: "tag", persistent_id: entry.persistent_id, stored_name: entry.name,
          name: entry.name, missing: true, folder_name: null, covered_tags: [] };
      }
      return { kind: "tag", persistent_id: entry.persistent_id, stored_name: entry.name,
        name: tag.name, missing: false, folder_name: live.parentName["tag:" + entry.persistent_id] || null,
        covered_tags: [] };
    });

    var kept = this.keptHolders.filter(function (holder) {
      return Boolean(excludedIds[holder.tag_id]);
    }).map(function (holder) {
      var tag = live.tags[holder.tag_id];
      var tagName = tag ? tag.name : holder.tag_name;
      var msg = holder.group_name ?
        holder.label + " is inside the Group " + holder.group_name + ", on " + tagName + "." :
        holder.label + " is on " + tagName + ".";
      return Object.assign(clone(holder), { tag_name: tagName, message: msg });
    });

    var totalGroups = 0;
    Object.keys(excludedIds).forEach(function (pid) {
      var tag = live.tags[pid];
      if (tag) totalGroups += tag.group_count || 0;
    });
    var keptCount = kept.length;
    var excludedCount = Math.max(0, totalGroups - keptCount);
    return {
      entries: entries,
      totals: { excluded_groups: excludedCount, kept_groups: keptCount },
      kept: kept,
      suggestion_dismissed: this.suggestionDismissed
    };
  };

  ExcludedTagsHost.prototype.sections = function () {
    return { [PREFIX + "summary"]: { status: "completed", value: this.summary() } };
  };

  ExcludedTagsHost.prototype.preflightFindings = function () {
    return this.summary().kept.map(function (holder) {
      return {
        code: "excluded_tags.holder_kept",
        section: PREFIX + "preflight",
        object_id: holder.object_id || null,
        message: holder.message + " The tag is excluded, but this is still exported.",
        blocks_export: false,
        locate: clone(holder.locate)
      };
    });
  };

  ExcludedTagsHost.prototype.pickerTree = function () {
    function project(nodes) {
      return (nodes || []).map(function (item) {
        if (item.kind === "folder") {
          var subFolders = project(item.folders || []);
          var subTags = project(item.tags || []);
          var count = subFolders.reduce(function (s, f) { return s + f.group_count; }, 0) +
            subTags.reduce(function (s, t) { return s + t.group_count; }, 0);
          return { kind: "folder", persistent_id: item.persistent_id, name: item.name,
            group_count: count, folders: subFolders, tags: subTags };
        }
        return { kind: "tag", persistent_id: item.persistent_id, name: item.name,
          group_count: item.group_count || 0 };
      });
    }
    return { tree: project(this.tree) };
  };

  ExcludedTagsHost.prototype.suggestResult = function () {
    if (this.suggestionDismissed) {
      return { dismissed: true, threshold_edges: this.thresholdEdges, tags: [] };
    }
    var live = this.indexLive();
    var excludedIds = this.excludedTagIds(live);
    var threshold = this.thresholdEdges;
    var tags = Object.keys(live.tags).map(function (pid) { return live.tags[pid]; }).filter(function (tag) {
      return !excludedIds[tag.persistent_id] && (tag.edge_count || 0) >= threshold;
    }).sort(function (a, b) {
      return (b.edge_count || 0) - (a.edge_count || 0);
    }).map(function (tag) {
      return { persistent_id: tag.persistent_id, name: tag.name, group_count: tag.group_count || 0,
        edge_count: tag.edge_count || 0 };
    });
    return { dismissed: false, threshold_edges: threshold, tags: tags };
  };

  ExcludedTagsHost.prototype.receive = function (message) {
    var payload = message.payload || {};
    if (typeof payload.name !== "string" || payload.name.indexOf(PREFIX) !== 0) return false;
    var self = this;
    var kinds = { "query.invoke": ["query", "query.result"], "action.invoke": ["action", "action.result"],
      "view.invoke": ["view", "view.result"] };
    var kind = kinds[message.type];
    if (!kind) return false;
    this.host.window.setTimeout(function () {
      var outcome = self[kind[0]](payload.name.slice(PREFIX.length), payload);
      if (kind[0] === "action" && outcome.status === "completed") self.host.snapshot();
      self.host.publish(kind[1], { request_id: payload.request_id, session: payload.session, outcome: outcome });
    }, 0);
    return true;
  };

  ExcludedTagsHost.prototype.done = function (value, effect) {
    return { status: "completed", code: "ok", message: "Done.", effect: effect || "none",
      revision: this.host.revision, value: value, affected: [], findings: [], detail: null };
  };

  ExcludedTagsHost.prototype.refuse = function (code, message) {
    return { status: "refused", code: code, message: message, effect: "none",
      revision: this.host.revision, value: null, affected: [], findings: [], detail: null };
  };

  ExcludedTagsHost.prototype.query = function (name) {
    if (name === "get") return this.done(this.summary());
    if (name === "tags") return this.done(this.pickerTree());
    if (name === "suggest") return this.done(this.suggestResult());
    return this.refuse("query.unknown", "The preview does not answer " + name + ".");
  };

  ExcludedTagsHost.prototype.action = function (name, payload) {
    var params = payload.params || {};
    if (payload.expected_revision !== this.host.revision) {
      return this.refuse("revision.stale", "The Model changed since it was read. " + NOTHING_WRITTEN);
    }
    if (name === "dismiss_suggestion") {
      this.suggestionDismissed = params.dismissed !== false;
      this.host.revision += 1;
      return this.done({ suggestion_dismissed: this.suggestionDismissed }, "committed");
    }
    if (name === "set") {
      if (params.expected_entries) {
        var cur = this.entries.map(function (e) { return e.kind + ":" + e.persistent_id; });
        var exp = params.expected_entries.map(function (e) { return e.kind + ":" + e.persistent_id; });
        if (JSON.stringify(cur) !== JSON.stringify(exp)) {
          return this.refuse("target.changed",
            "Excluded SketchUp tags changed since they were read. " + NOTHING_WRITTEN);
        }
      }
      var live = this.indexLive();
      var storedByKey = Object.create(null);
      this.entries.forEach(function (e) { storedByKey[e.kind + ":" + e.persistent_id] = e; });
      var next = [];
      for (var i = 0; i < (params.entries || []).length; i += 1) {
        var req = params.entries[i];
        var key = req.kind + ":" + req.persistent_id;
        if (storedByKey[key]) {
          next.push(clone(storedByKey[key]));
        } else {
          var found = req.kind === "folder" ? live.folders[req.persistent_id] : live.tags[req.persistent_id];
          if (!found) {
            return this.refuse("target.not_found",
              "No SketchUp " + req.kind + " with persistent id " + req.persistent_id + " exists. " + NOTHING_WRITTEN);
          }
          next.push({ kind: req.kind, persistent_id: req.persistent_id, name: found.name });
        }
      }
      this.entries = next;
      this.host.revision += 1;
      return this.done(this.summary(), "committed");
    }
    return this.refuse("request.unknown_operation", "Unavailable fixture action.");
  };

  ExcludedTagsHost.prototype.view = function (name, payload) {
    if (name === "locate") {
      var path = (payload.params && payload.params.path) || [];
      this.locatedPaths.push(clone(path));
      return this.done({ located: true, path: clone(path), selected: true });
    }
    return this.refuse("view.unknown", "The preview does not answer " + name + ".");
  };

  /* Test helpers so Playwright checks can drive SketchUp-side edits (missing tags, kept holders, Undo). */
  ExcludedTagsHost.prototype.applyExternal = function (updater) {
    updater(this);
    this.host.revision += 1;
    this.host.snapshot();
  };

  global.PhComposerPreviewExcludedTags = {
    create: function (host, config) { return new ExcludedTagsHost(host, config); }
  };
}(typeof window !== "undefined" ? window : this));
