/* What Import from library sends for the rows on screen (context/CONTRACTS.md, "Library import"). Ruby says how each
 * row compares and what it may choose; this module holds the user's answer to each and never works out a state.
 *
 * `entries(rows, kindFor, kept)` gives one entry a row: `{ key, row, group, unused, out, choice, localId }`. `choice`
 * is one the row offers, or null while the user still has to choose. An `out` entry is unticked: its record here
 * stays as it is and a new one is not added. A row that a row being written names comes along whatever its own tick,
 * so the functions below take `needed(entries)`, the keys of those rows.
 */
PhComposerUI.define("library/import.pure", [], function () {
  "use strict";
  /* The most rows one import takes (Library::Import::MAX_ITEMS). */
  var MAX_ITEMS = 500;

  function key(row) { return JSON.stringify([row.kind, row.library_id, row.record_id]); }

  function offers(entry) { return entry.row.choices.length > 0; }

  /* A row the user answers. A `link` row offers one choice, so it is counted with the matching ones instead. */
  function answered(entry) { return offers(entry) && entry.row.state !== "link"; }

  function onlyCandidate(row) { return row.candidates.length === 1 ? row.candidates[0].id : null; }

  /* One entry a row, in the order given. A product kind joins the group of the kind that uses it when the library
     has rows of that kind; one of its rows nothing there names is `unused` and starts unticked. `kept` is an earlier
     comparison's entries: an answer stands while its row reads the same as when it was given. */
  function entries(rows, kindFor, kept) {
    var present = Object.create(null);
    var earlier = Object.create(null);
    rows.forEach(function (row) { present[row.kind] = true; });
    (kept || []).forEach(function (entry) { earlier[entry.key] = entry; });
    return rows.map(function (row) {
      var lead = kindFor(row.kind).lead;
      var joined = Boolean(lead && present[lead]);
      var entry = { key: key(row), row: row, group: joined ? lead : row.kind, unused: false, out: false,
        choice: row.default_choice, localId: onlyCandidate(row) };
      entry.unused = joined && answered(entry) && row.needed_by.length === 0;
      entry.out = entry.unused;
      var before = earlier[entry.key];
      if (before && row.expected_digest && before.row.expected_digest === row.expected_digest) {
        entry.out = before.out;
        entry.choice = before.choice;
        entry.localId = before.localId;
      }
      return entry;
    });
  }

  /* What the entry does in this import: its choice while ticked; unticked, a needed row that is new is still added,
     one that only matches is linked, so what names it finds it, and any other keeps the record here. Null does
     nothing, or is not chosen yet. */
  function effective(entry, needed) {
    if (!offers(entry)) return null;
    if (!entry.out) return entry.choice;
    if (!needed[entry.key]) return null;
    return { "new": "create", link: "use_library" }[entry.row.state] || "keep_local";
  }

  /* Whether the entry writes the row's own values, and so the records those name. A link writes only its source. */
  function writes(entry, needed) {
    var choice = effective(entry, needed);
    return entry.row.state !== "link" && (choice === "create" || choice === "use_library");
  }

  /* The key of each row that a row being written names, through as many kinds as they refer. */
  function needed(list) {
    var found = Object.create(null);
    var byKey = Object.create(null);
    var changed = true;
    list.forEach(function (entry) { byKey[entry.key] = entry; });
    function writtenReferrer(identity) {
      var referrer = byKey[key(identity)];
      return Boolean(referrer) && writes(referrer, found);
    }
    while (changed) {
      changed = false;
      list.forEach(function (entry) {
        if (found[entry.key] || !entry.row.needed_by.some(writtenReferrer)) return;
        found[entry.key] = true;
        changed = true;
      });
    }
    return found;
  }

  /* Whether the import takes the row whatever its own answer: a new or matching record that one being written uses. */
  function brought(entry, neededKeys) {
    return (entry.row.state === "new" || entry.row.state === "link") && Boolean(neededKeys[entry.key]);
  }

  /* What the user still has to say about the row: "choice", "record" (which of several here it is), or null. */
  function missing(entry, neededKeys) {
    if (!answered(entry) || (entry.out && !neededKeys[entry.key])) return null;
    var choice = effective(entry, neededKeys);
    if (!choice) return "choice";
    var takesRecord = choice === "use_library" || (choice === "keep_local" && neededKeys[entry.key]);
    return takesRecord && !entry.localId ? "record" : null;
  }

  /* Whether the row's record is in the Model already, or comes in with this import. */
  function here(entry, neededKeys) {
    return Boolean(entry.localId) || effective(entry, neededKeys) === "create";
  }

  /* The tick box of some rows: true with every row ticked, false with none, null between, and undefined where no row
     offers a choice. `unused` are a group's folded products: they start unticked, so they never keep the group from
     reading as whole, but one that is ticked keeps it from reading as empty. */
  function ticked(list, unused) {
    var open = list.filter(offers);
    var on = open.filter(function (entry) { return !entry.out; }).length;
    var extra = (unused || []).some(function (entry) { return !entry.out; });
    if (!open.length) return undefined;
    if (on === open.length) return true;
    return on || extra ? null : false;
  }

  function tick(list, on) {
    list.filter(offers).forEach(function (entry) { entry.out = !on; });
  }

  /* One answer for every ticked row that has no default. */
  function answerAll(list, choice) {
    list.forEach(function (entry) { if (undecidable(entry) && !entry.out) entry.choice = choice; });
  }

  /* A row Ruby gives no default for, so the user must choose. */
  function undecidable(entry) { return offers(entry) && entry.row.default_choice === null; }

  /* The import's items. `assignments` holds, by row key, what a ticked option also assigns the record to. A row that
     keeps the record here is sent only where a row being written names it, or it is assigned: it writes nothing. */
  function items(list, neededKeys, assignments) {
    var sent = [];
    list.forEach(function (entry) {
      var assignment = assignments[entry.key];
      var choice = effective(entry, neededKeys);
      if (assignment && !choice) choice = "keep_local";
      if (!choice || (choice === "keep_local" && !assignment && !neededKeys[entry.key])) return;
      var item = { kind: entry.row.kind, library_id: entry.row.library_id, record_id: entry.row.record_id,
        choice: choice, expected_digest: entry.row.expected_digest };
      if (choice !== "create") item.local_id = entry.localId;
      if (assignment) item.assignment = assignment;
      sent.push(item);
    });
    return sent;
  }

  /* Why Import cannot run, or null. */
  function blocked(list, neededKeys, itemCount) {
    var waiting = list.filter(function (entry) { return missing(entry, neededKeys); }).length;
    if (waiting) return waiting === 1 ? "1 record still needs a choice." : waiting + " records still need a choice.";
    if (!itemCount) return "Nothing is chosen to import.";
    if (itemCount > MAX_ITEMS) {
      return "One import takes up to " + MAX_ITEMS + " records. Untick a group and import it afterwards.";
    }
    return null;
  }

  /* How many records match already, and how many of those this import links to the library. */
  function matching(list, neededKeys) {
    var link = list.filter(function (entry) { return entry.row.state === "link"; });
    var same = list.filter(function (entry) { return entry.row.state === "same"; });
    return { count: link.length + same.length,
      linking: link.filter(function (entry) { return effective(entry, neededKeys); }).length };
  }

  /* "42 Faces, 6 Windows" from a use count by record kind. `words` gives each kind's name for one and for many, or
     one text that takes no number; a kind with no words counts as other records. */
  function uses(counts, words) {
    var other = 0;
    var said = [];
    Object.keys(counts || {}).sort().forEach(function (kind) {
      var word = words[kind];
      if (!word) other += counts[kind];
      else said.push(typeof word === "string" ? word : counts[kind] + " " + word[counts[kind] === 1 ? 0 : 1]);
    });
    if (other) said.push(other + (other === 1 ? " other record" : " other records"));
    return said.join(", ");
  }

  /* The notice after an import: "Added 12, updated 5." */
  function summary(value) {
    var parts = [["added", value.created], ["updated", value.updated], ["linked", value.linked]]
      .filter(function (part) { return part[1] > 0; })
      .map(function (part) { return part[0] + " " + part[1]; });
    if (!parts.length) return "Import finished.";
    var text = parts.join(", ");
    return text.charAt(0).toUpperCase() + text.slice(1) + ".";
  }

  return { MAX_ITEMS: MAX_ITEMS, key: key, offers: offers, answered: answered, entries: entries,
    effective: effective, writes: writes, brought: brought,
    needed: needed, missing: missing, here: here, ticked: ticked, tick: tick,
    answerAll: answerAll, undecidable: undecidable, items: items, blocked: blocked, matching: matching, uses: uses,
    summary: summary };
});
