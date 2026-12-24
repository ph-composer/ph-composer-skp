"use strict";
/* exported S, setState, node, inside, chosenRows, isCovered, totals, kept, commit, undo, JOURNEYS, fresh, plural,
   number, names */
/* The mockup's synthetic Model: SketchUp tags and tag folders, what is on them, the stored choice and an Undo
   history. Every name and count is invented. A throwaway planning page, not panel code. */
var S;
function setState(next) { S = next; }

var JOURNEYS = [
  { title: "Nothing chosen" }, { title: "Folder chosen" }, { title: "Deleted in SketchUp" },
  { title: "Zone on an excluded tag" }, { title: "No Model open" }, { title: "Export suggestion" }
];

function tree() {
  return [
    { id: "f1", kind: "folder", name: "00_CAD", tags: [
      { id: "t1", kind: "tag", name: "PLANS", groups: 14, edges: 612480 },
      { id: "t2", kind: "tag", name: "SECTIONS", groups: 10, edges: 367904 }] },
    { id: "f2", kind: "folder", name: "10_SITE", tags: [
      { id: "t3", kind: "tag", name: "NEIGHBORS", groups: 3, edges: 412 },
      { id: "t4", kind: "tag", name: "TERRAIN", groups: 1, edges: 8260 }] },
    { id: "t5", kind: "tag", name: "BUILDING", groups: 6, edges: 1904 },
    { id: "t6", kind: "tag", name: "DIMENSIONS", groups: 0, edges: 0 },
    { id: "t7", kind: "tag", name: "FURNITURE", groups: 41, edges: 22310 }
  ];
}

// What holds a PH-Composer record on a tag, for the journey that shows the warning.
function holders() {
  return [
    { what: "Zone Living", tag: "t1", group: "First floor plan" },
    { what: "Shading Neighbor house", tag: "t2", group: null }
  ];
}

function fresh(journey) {
  var chosen = { 2: ["f1"], 3: ["f9", "t2"], 4: ["f1"] }[journey] || [];
  var stored = { f1: "00_CAD", f9: "OLD_CAD", t2: "SECTIONS" };
  return {
    tab: journey === 6 ? "export" : "setup", noModel: journey === 5, tree: tree(),
    chosen: chosen.map(function (id) { return { id: id, name: stored[id], kind: id[0] === "f" ? "folder" : "tag" }; }),
    holders: journey === 4 ? holders() : [], suggest: journey === 6, picker: null, notice: "", past: []
  };
}

function everyNode() {
  return S.tree.reduce(function (all, item) { return all.concat([item], item.tags || []); }, []);
}
function node(id) { return everyNode().filter(function (item) { return item.id === id; })[0] || null; }
function parentOf(id) {
  return S.tree.filter(function (item) {
    return (item.tags || []).some(function (tag) { return tag.id === id; });
  })[0] || null;
}
function inside(item) { return item.tags || [item]; }
function isCovered(id, ids) { var folder = parentOf(id); return folder && ids.indexOf(folder.id) >= 0 ? folder : null; }
function number(value) { return String(value).replace(/\B(?=(\d{3})+(?!\d))/g, ","); }
function plural(count, noun) { return number(count) + " " + noun + (count === 1 ? "" : "s"); }
function names(list) {
  return list.length < 2 ? list.join("") : list.slice(0, -1).join(", ") + " and " + list[list.length - 1];
}

// Each stored choice with the tag or folder it names now: null when that was deleted. A rename shows at once.
function chosenRows() {
  return S.chosen.map(function (entry) { return { entry: entry, now: node(entry.id), folder: parentOf(entry.id) }; });
}
function excludedTagIds() {
  return chosenRows().reduce(function (all, row) {
    return row.now ? all.concat(inside(row.now).map(function (tag) { return tag.id; })) : all;
  }, []);
}
function kept() {
  var ids = excludedTagIds();
  return S.holders.filter(function (holder) { return ids.indexOf(holder.tag) >= 0; });
}
function totals() {
  var groups = excludedTagIds().reduce(function (sum, id) { return sum + node(id).groups; }, 0);
  return { groups: groups - kept().length, kept: kept().length };
}

// One change is one Undo step: what SketchUp's history would hold, for the choice and for the tags alike.
function commit(change) {
  S.past.push(JSON.stringify({ tree: S.tree, chosen: S.chosen, suggest: S.suggest, holders: S.holders }));
  change();
}
function undo() {
  var last = S.past.pop();
  if (last) Object.assign(S, JSON.parse(last));
  S.notice = "";
}
