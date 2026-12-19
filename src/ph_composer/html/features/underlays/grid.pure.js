/* The CAD Underlays dialog's grid as data (context/CONTRACTS.md, "Underlays"): a new grid with one line added,
   replaced or removed, whether a label is taken, the next free letter for a grid line, and whether a drawing's
   check still holds. Ruby validates the grid and does every sum; nothing here measures. `kind` is "lines" for grid
   lines or "heights" for height lines, as the grid stores them. */
PhComposerUI.define("features/underlays/grid.pure", [], function () {
  "use strict";
  var LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";

  function copy(value) { return JSON.parse(JSON.stringify(value)); }
  function same(left, right) {
    return JSON.stringify(left === undefined ? null : left) === JSON.stringify(right === undefined ? null : right);
  }

  /* The grid with `row` at `index` of `kind`, or added at its end when `index` is null. */
  function replaced(grid, kind, index, row) {
    var next = copy(grid);
    if (index === null || index === undefined) next[kind].push(copy(row));
    else next[kind].splice(index, 1, copy(row));
    return next;
  }

  function removed(grid, kind, index) {
    var next = copy(grid);
    next[kind].splice(index, 1);
    return next;
  }

  /* Whether another row of `kind` than the one at `except` uses `label`, trimmed as Ruby trims it. */
  function labelTaken(grid, kind, label, except) {
    var wanted = String(label).trim();
    return grid[kind].some(function (row, index) { return index !== except && row.label.trim() === wanted; });
  }

  /* The first letter no grid line uses yet, or "" once all are used. */
  function nextLetter(grid) {
    for (var index = 0; index < LETTERS.length; index += 1) {
      if (!labelTaken(grid, "lines", LETTERS[index], null)) return LETTERS[index];
    }
    return "";
  }

  /* Whether a drawing's check entry still holds: the drawing, as listed now, has the kind, fit and drawing state
     it was checked at, and the grid read now is the one it was checked against. The drawing state is Ruby's opaque
     token for the Group's actual placement and any change made outside PH-Composer; it is only compared. A drawing
     gone or no longer placed does not hold. */
  function current(entry, row, grid, checkedGrid) {
    if (!entry || !row || !grid || !checkedGrid) return false;
    return row.kind === entry.kind && same(row.placed ? row.fit : null, entry.fit) &&
      same(row.drawing_state, entry.drawing_state) && same(grid, checkedGrid);
  }

  return { replaced: replaced, removed: removed, labelTaken: labelTaken, nextLetter: nextLetter, current: current };
});
