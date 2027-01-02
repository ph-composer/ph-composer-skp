/* Pure copy and tree-selection helpers for Excluded SketchUp tags. No DOM or host access. */
PhComposerUI.define("features/excluded_tags/words.pure", [], function () {
  "use strict";

  var INFO = "PH-Composer does not read the Groups and components on an excluded tag. Everything inside a Zone is " +
    "always read, and so is a Group that holds PH-Composer data. Loose Edges on the tag are still read.";
  var PICKER_INTRO = "PH-Composer does not read the Groups on the tags you choose. Choose a folder to cover every " +
    "tag in it, now and later.";
  var GROUPS_HEADER_TIP = "Groups and components on the tag, outside every Zone";
  var SUGGESTION_HEADING = "PH-Composer may not need these SketchUp tags";
  var SUGGESTION_BODY = "They hold no PH-Composer data. Edits and Make Zone are faster without them, and the " +
    "exported model is the same.";

  function number(value) {
    var whole = Math.max(0, Math.round(Number(value) || 0));
    return String(whole).replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  }

  function plural(count, singular, many) {
    var amount = Math.max(0, Math.round(Number(count) || 0));
    return number(amount) + " " + (amount === 1 ? singular : (many || singular + "s"));
  }

  function names(list) {
    var items = (list || []).filter(Boolean);
    if (items.length <= 1) return items[0] || "";
    if (items.length === 2) return items[0] + " and " + items[1];
    return items.slice(0, -1).join(", ") + " and " + items[items.length - 1];
  }

  function countWords(items) {
    var list = items || [];
    var folders = list.filter(function (item) { return item.kind === "folder"; }).length;
    var tags = list.length - folders;
    return names([folders ? plural(folders, "folder") : "", tags ? plural(tags, "tag") : ""].filter(Boolean));
  }

  function entryKey(entry) {
    return String(entry.kind) + ":" + String(entry.persistent_id);
  }

  function setupSummary(summary) {
    var entries = (summary && summary.entries) || [];
    var live = entries.filter(function (entry) { return !entry.missing; });
    var totals = (summary && summary.totals) || { excluded_groups: 0, kept_groups: 0 };
    if (!entries.length) {
      return "No tags excluded. If your CAD drawings have their own SketchUp tags, exclude those tags to keep " +
        "PH-Composer fast.";
    }
    if (!live.length) return "Nothing is excluded now.";
    var excluded = totals.excluded_groups || 0;
    var kept = totals.kept_groups || 0;
    return countWords(live) + " excluded. " + plural(excluded, "Group") + (excluded === 1 ? " is" : " are") +
      " not read" + (kept ? ", " + number(kept) + " still " + (kept === 1 ? "is" : "are") : "") + ".";
  }

  function entrySubtext(entry) {
    if (entry.missing) {
      return {
        missing: true,
        text: "Deleted in SketchUp. It excludes nothing now.",
        removeTip: "Take it off this list."
      };
    }
    if (entry.kind === "folder") {
      var covered = entry.covered_tags || [];
      return {
        missing: false,
        text: "Tag folder. Covers " + (covered.length ? names(covered) + ", and any tag added later." :
          "any tag added to it."),
        removeTip: "Stop excluding it. The folder stays in SketchUp."
      };
    }
    return {
      missing: false,
      text: "Tag" + (entry.folder_name ? " in " + entry.folder_name : ""),
      removeTip: "Stop excluding it. The tag stays in SketchUp."
    };
  }

  function keptLead(count) {
    var one = count === 1;
    return {
      bold: plural(count, "Group") + " on excluded tags " + (one ? "is" : "are") + " still read and exported.",
      rest: (one ? "It holds" : "They hold") + " PH-Composer data. To clear a line, move the Zone or shading off " +
        "the tag."
    };
  }

  function indexTree(nodes) {
    var byKey = Object.create(null);
    var parentOf = Object.create(null);
    var descendants = Object.create(null);
    function visit(item, parentKey) {
      var key = entryKey(item);
      byKey[key] = item;
      parentOf[key] = parentKey;
      var under = [];
      (item.folders || []).forEach(function (sub) {
        var subKey = visit(sub, key);
        under.push(subKey);
        under = under.concat(descendants[subKey]);
      });
      (item.tags || []).forEach(function (tag) {
        under.push(visit(tag, key));
      });
      descendants[key] = under;
      return key;
    }
    (nodes || []).forEach(function (item) { visit(item, null); });
    return { byKey: byKey, parentOf: parentOf, descendants: descendants };
  }

  function coveringFolder(index, key, tickedKeys) {
    var ticked = Object.create(null);
    (tickedKeys || []).forEach(function (itemKey) { ticked[itemKey] = true; });
    var cursor = index.parentOf[key];
    var top = null;
    while (cursor) {
      if (ticked[cursor]) top = index.byKey[cursor] || top;
      cursor = index.parentOf[cursor];
    }
    return top;
  }

  function toggleTick(index, currentTicks, key, on) {
    var next = (currentTicks || []).filter(function (other) { return other !== key; });
    if (on) {
      var under = index.descendants[key] || [];
      next = next.filter(function (other) { return under.indexOf(other) < 0; }).concat([key]);
    }
    return next;
  }

  function filterTree(nodes, query) {
    var needle = String(query || "").trim().toLowerCase();
    if (!needle) return nodes || [];
    function matches(item) {
      return String(item.name || "").toLowerCase().indexOf(needle) >= 0;
    }
    function walk(list) {
      var kept = [];
      (list || []).forEach(function (item) {
        if (item.kind === "folder") {
          if (matches(item)) {
            kept.push(item);
            return;
          }
          var childFolders = walk(item.folders);
          var childTags = (item.tags || []).filter(matches);
          if (childFolders.length || childTags.length) {
            kept.push({
              kind: "folder",
              persistent_id: item.persistent_id,
              name: item.name,
              group_count: item.group_count,
              folders: childFolders,
              tags: childTags
            });
          }
        } else if (matches(item)) {
          kept.push(item);
        }
      });
      return kept;
    }
    return walk(nodes);
  }

  function sameKeySet(left, right) {
    var a = (left || []).slice().sort();
    var b = (right || []).slice().sort();
    if (a.length !== b.length) return false;
    for (var i = 0; i < a.length; i += 1) {
      if (a[i] !== b[i]) return false;
    }
    return true;
  }

  function pickerCommit(pickedItems, changed) {
    return {
      label: pickedItems.length ? "Exclude " + countWords(pickedItems) : changed ? "Exclude nothing" : "Exclude tags",
      hint: changed ? "" : "Nothing changed yet.",
      ready: Boolean(changed)
    };
  }

  function excludedNotice(tagNames, fromExport) {
    if (!tagNames || !tagNames.length) return "No tags excluded.";
    return names(tagNames) + " excluded." + (fromExport ? " Change this in Setup." : "");
  }

  function removedNotice(entry, remainingEntries) {
    if (entry.missing) return entry.name + " removed from the list.";
    if (entry.kind === "tag" && Array.isArray(remainingEntries)) {
      var covering = remainingEntries.filter(function (other) {
        return !other.missing && other.kind === "folder" && Array.isArray(other.covered_tags) &&
          other.covered_tags.indexOf(entry.name) >= 0;
      })[0];
      if (covering) return entry.name + " removed from the list. It is still covered by " + covering.name + ".";
    }
    return entry.name + " is no longer excluded.";
  }

  function dismissedNotice() {
    return "Not suggested again in this Model. You can still exclude tags in Setup.";
  }

  return {
    INFO: INFO,
    PICKER_INTRO: PICKER_INTRO,
    GROUPS_HEADER_TIP: GROUPS_HEADER_TIP,
    SUGGESTION_HEADING: SUGGESTION_HEADING,
    SUGGESTION_BODY: SUGGESTION_BODY,
    number: number,
    plural: plural,
    names: names,
    countWords: countWords,
    entryKey: entryKey,
    setupSummary: setupSummary,
    entrySubtext: entrySubtext,
    keptLead: keptLead,
    indexTree: indexTree,
    coveringFolder: coveringFolder,
    toggleTick: toggleTick,
    filterTree: filterTree,
    sameKeySet: sameKeySet,
    pickerCommit: pickerCommit,
    excludedNotice: excludedNotice,
    removedNotice: removedNotice,
    dismissedNotice: dismissedNotice
  };
});
