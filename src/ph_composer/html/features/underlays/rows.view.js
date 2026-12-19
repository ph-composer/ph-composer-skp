/* The CAD Underlays dialog's list: one row per underlay, as `list` reads it, with its name, kind, height and scale,
   or Not placed, and its row actions (Show or Hide, Locate, Place again, Rename, Remove), revealed on hover or focus.
   A row whose mark cannot be read has no id, so it offers nothing. Rename edits the name in place: Enter or the
   check applies, Escape or the cross puts it back. After a grid check each placed row ends with its worst result,
   or Check again once its drawing or the grid changed. */
PhComposerUI.define("features/underlays/rows.view", ["workspace", "fields", "units", "features/underlays/words.pure"],
function (ui, fields, units, words) {
  "use strict";
  var el = ui.element;
  var LENGTH = fields.LENGTH_M;

  function length(value) { return units.format(value, LENGTH, units.profile(LENGTH)); }
  /* A miss of a millimetre or two, in millimetres or inches. */
  function small(value) { return units.format(value, fields.WIDTH_M_AS_MM, units.profile(fields.WIDTH_M_AS_MM)); }

  /* What a placed row says after its kind: the height, the way an upright drawing faces, the scale, and how far
     point 2 landed from its target when Ruby reports it over the tolerance. */
  function details(row) {
    if (!row.readable) return ["Its mark cannot be read; PH-Composer still passes it by."];
    // Until it is placed a drawing's kind is only the import's default, so the row says Not placed alone.
    if (!row.placed) return [];
    var parts = [words.kind(row.kind)];
    var placement = row.placement || {};
    if (typeof placement.height_m === "number") parts.push(length(placement.height_m));
    if (row.kind === "upright" && placement.normal) parts.push(words.facing(placement.normal));
    parts.push(words.storedScale(row.fit && row.fit.scale));
    if (typeof placement.point_2_off_m === "number") parts.push(words.pointTwoMiss(placement.point_2_off_m, small));
    return parts.filter(Boolean);
  }

  /* `handlers`: { visible(row, shown), locate(row), place(row), rename(row, name), remove(row, trigger) }.
     `busy` disables every row action while a write is on its way; `renaming` is the id whose name is being edited. */
  function Rows(handlers) {
    this.handlers = handlers;
    this.root = el("ul", "phc-underlays-rows");
    this.root.setAttribute("aria-label", "Underlays");
    this.renaming = null;
  }

  /* Repaints only when what the rows show changed, so a snapshot that changed nothing here keeps focus and hover.
     `grid` maps an underlay id to what its row says of the last grid check (words.gridResult), when it says one. */
  Rows.prototype.paint = function (rows, busy, grid) {
    var self = this, results = grid || {}, signature = JSON.stringify([rows, busy, this.renaming, results]);
    if (signature === this.signature && !this.forced) return;
    this.signature = signature; this.forced = false;
    this.root.replaceChildren();
    rows.forEach(function (row) { self.root.appendChild(self.row(row, busy, row.id && results[row.id])); });
  };

  Rows.prototype.row = function (row, busy, checked) {
    var self = this, item = el("li", "phc-underlays-row");
    var text = el("div", "phc-underlays-row-text");
    // A repaint while a name is typed keeps the same field, so the draft and the focus survive it.
    if (this.renaming && row.id === this.renaming) {
      if (!this.editorNode || this.editorFor !== row.id) {
        this.editorNode = this.editor(row); this.editorFor = row.id;
      }
      text.appendChild(this.editorNode);
    }
    else text.appendChild(el("span", "phc-underlays-name", row.name || "Underlay"));
    var meta = el("div", "phc-underlays-meta");
    details(row).forEach(function (part) { meta.appendChild(el("span", "", part)); });
    if (row.readable && !row.placed) meta.appendChild(el("span", "phc-underlays-state", "Not placed"));
    if (row.readable && !row.shown) meta.appendChild(el("span", "phc-underlays-muted", "Hidden"));
    if (checked) meta.appendChild(el("span", "phc-underlays-grid-result is-" + checked.tone, checked.text));
    text.appendChild(meta);
    item.appendChild(text);
    if (!row.id) return item;
    var actions = el("div", "phc-underlays-row-actions"), name = row.name || "Underlay";
    var show = ui.iconButton((row.shown ? "Hide " : "Show ") + name, "eye", function () {
      self.handlers.visible(row, !row.shown);
    });
    var buttons = [show,
      ui.iconButton("Locate " + name, "locate", function () { self.handlers.locate(row); }),
      ui.iconButton((row.placed ? "Place " + name + " again" : "Place " + name), "ruler", function () {
        self.handlers.place(row);
      }),
      ui.iconButton("Rename " + name, "pencil", function () { self.startRename(row); }),
      ui.iconButton("Remove " + name, "delete", function (event) {
        self.handlers.remove(row, event && event.currentTarget);
      })];
    buttons.forEach(function (button) { button.disabled = busy; actions.appendChild(button); });
    item.appendChild(actions);
    return item;
  };

  Rows.prototype.startRename = function (row) {
    this.renaming = row.id; this.editorNode = null; this.forced = true;
    this.handlers.repaint();
    var input = this.root.querySelector(".phc-underlays-rename input");
    if (input) { input.focus(); if (input.select) input.select(); }
  };

  /* Whether a name is being edited; Escape in the field ends it before it reaches the dialog. */
  Rows.prototype.editing = function () { return this.renaming !== null; };

  Rows.prototype.stopRename = function () {
    this.renaming = null; this.editorNode = null;
    this.handlers.repaint();
  };

  Rows.prototype.editor = function (row) {
    var self = this, editor = el("div", "phc-underlays-rename"), input = el("input");
    input.value = row.name || ""; input.setAttribute("aria-label", "Underlay name");
    input.setAttribute("autocomplete", "off");
    function finish(commit) {
      var name = input.value.trim();
      if (commit && !name) {
        input.setAttribute("aria-invalid", "true"); ui.tooltip(input, "Type a name."); input.focus();
        return;
      }
      self.renaming = null; self.editorNode = null;
      if (commit && name !== row.name) self.handlers.rename(row, name);
      else self.handlers.repaint();
    }
    var apply = ui.iconButton("Apply name", "check", function () { finish(true); });
    var cancel = ui.iconButton("Cancel rename", "clear", function () { finish(false); });
    // Focus stays in the field while a button is pressed, so leaving it cannot apply before the cross cancels.
    [apply, cancel].forEach(function (button) {
      button.addEventListener("mousedown", function (event) { event.preventDefault(); });
    });
    input.addEventListener("keydown", function (event) {
      if (event.key === "Enter") { event.preventDefault(); finish(true); }
      if (event.key === "Escape") { event.preventDefault(); event.stopPropagation(); finish(false); }
    });
    input.addEventListener("blur", function () { if (self.renaming === row.id && input.isConnected) finish(true); });
    editor.appendChild(input); editor.appendChild(apply); editor.appendChild(cancel);
    return editor;
  };

  return { Rows: Rows, details: details };
});
