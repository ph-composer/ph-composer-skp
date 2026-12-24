/* A placement supplies its record kind, presentation and target validation. The sidebar knows no feature, and no
   kind's vocabulary: a library row's label is `display_label`, the host's projection through the kind adapter. A
   placement whose local records have their own label word supplies `name` for them, and `localLabel` names the
   source choice for this file's records ("Materials in this file").

   Import from library shows a kind through `registerImportKind(spec)`, called when the feature that owns the kind
   loads, so the dialog names no kind. A kind nobody registers still imports, under its own wire name with its values
   as text. Only `kind` and `label` are required:

     kind, label, one      the wire kind, and its records' name for many and for one
     lead                  the wire kind whose group this one joins, for products that kind uses
     order                 where its group stands, and its place within it
     section               the snapshot section holding this file's records of the kind
     properties            [label, field, unit descriptor], as a sidebar adapter lists them
     uses                  { referring record kind: [one, many] }, or one text with no count
     compareRows(field, value, context)
                           a value as lines, `[{ cells, ids, name }]`, or as text; undefined shows it by
                           `properties`. `ids` are the parts a line stands for and `name` says which, both
                           optional. `context.name(kind, id)` names a record by the id the comparison gives,
                           `context.values` holds the same side's differing fields, `context.compared` each one's
                           value here and in the library, and `context.record` this file's own values
     importOption(row, state)
                           an extra tick box a catalog row offers beneath the groups, `{ id, label, note, ticked,
                           assignment }`, or null. `row` is the comparison row with its catalog `snapshot`
     importNote(state)     a caution about this Model to show beneath the groups, or null
     locate(detail)        the view command `{ name, params }` that shows what a refused row was refused for, or
                           null */
PhComposerUI.define("library/adapters", ["workspace"], function (ui) {
  "use strict";
  function adapter(options) {
    return Object.assign({ title: "Library", localLabel: "In this file", read: function () { return []; },
      categories: function () { return []; }, properties: [],
      name: function (row) { return row.display_label || row.id; },
      searchText: function (row) { return [this.name(row), row.values.category, row.values.notes].join(" "); },
      category: function (row) { return row.values.category || ""; },
      decorate: function () {}, target: function () { return { hint: "Choose a target first." }; },
      emptyText: "No records in this file.", compare: function (a, b) { return ui.compareText(a, b); }
    }, options);
  }
  var importKinds = Object.create(null);
  var UNREGISTERED_ORDER = 1000;
  function registerImportKind(spec) {
    if (!spec.kind || !spec.label) throw new Error("An import kind needs its wire kind and a label");
    if (importKinds[spec.kind]) throw new Error("Duplicate import kind " + spec.kind);
    importKinds[spec.kind] = importKind(spec);
  }
  function importKind(spec) {
    return Object.assign({ one: spec.label, lead: null, order: UNREGISTERED_ORDER, section: null, properties: [],
      uses: {}, compareRows: function () { return undefined; }, importOption: null, importNote: null,
      locate: function () { return null; } }, spec);
  }
  /* The registered spec of a wire kind, or the plain one a kind nobody registered gets. */
  function importKindFor(kind) {
    return importKinds[kind] || importKind({ kind: kind, label: ui.titleCase(kind) });
  }
  /* The words every registered kind gives for the records that use one of its own. */
  function useWords() {
    return Object.keys(importKinds).reduce(function (words, kind) {
      return Object.assign(words, importKinds[kind].uses);
    }, {});
  }
  return { adapter: adapter, registerImportKind: registerImportKind, importKindFor: importKindFor,
    useWords: useWords };
});
