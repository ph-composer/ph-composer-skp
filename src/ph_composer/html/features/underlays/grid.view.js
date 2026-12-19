/* The CAD Underlays dialog's Grid tab (docs/PRODUCT.md, "Check drawings against the grid"): its action bar (Add grid
   line, Add height line, Check drawings), the project's grid lines and height lines with Edit and Remove revealed on
   hover or focus, and the last check, one drawing at a time, each line's result with Locate where a line was found.
   A check that no longer holds is shown under "Check again". Every sum is Ruby's (`grid.check`); this view only says
   it. */
PhComposerUI.define("features/underlays/grid.view", ["workspace", "fields", "units",
  "features/underlays/words.pure"], function (ui, fields, units, words) {
  "use strict";
  var el = ui.element;
  var LENGTH = fields.LENGTH_M;
  var EMPTY = "No grid yet. Add the project's grid lines, picked on a placed plan or typed, and its floor heights, " +
    "then check the drawings against them.";

  function length(value) { return units.format(value, LENGTH, units.profile(LENGTH)); }
  /* An offset of a millimetre or two, in millimetres or inches. */
  function small(value) { return units.format(value, fields.WIDTH_M_AS_MM, units.profile(fields.WIDTH_M_AS_MM)); }

  function part(title) {
    var root = el("section", "phc-underlays-part phc-underlays-grid-part");
    var heading = el("h3", "phc-underlays-part-title", title);
    root.appendChild(heading);
    return root;
  }

  /* `handlers`: { add(kind), edit(kind, index), remove(kind, index, trigger), check(), locate(row, entry),
     retry() }. */
  function GridView(handlers) {
    var self = this;
    this.handlers = handlers;
    this.root = el("div", "phc-underlays-grid");
    this.bar = el("div", "phc-underlays-grid-bar");
    this.addLine = ui.button("Add grid line", function () { self.handlers.add("lines"); });
    this.addHeight = ui.button("Add height line", function () { self.handlers.add("heights"); });
    this.checkButton = ui.button("Check drawings", function () { self.handlers.check(); });
    this.checkButton.classList.add("primary");
    ui.tooltip(this.checkButton, "Check every placed drawing against the grid. Nothing is moved");
    this.bar.appendChild(this.addLine); this.bar.appendChild(this.addHeight); this.bar.appendChild(this.checkButton);
    this.content = el("div", "phc-underlays-grid-content");
    this.root.appendChild(this.bar); this.root.appendChild(this.content);
  }

  /* `view`: { grid, failed, checked, current(entry), busy, checking, blocked } where `failed` is why the grid
     could not be read, or "", `checked` the last `grid.check` answer or null, `current(entry)` whether one
     drawing's result still holds, and `blocked` why Check drawings is unavailable, or "". Repaints only when what
     it shows changed. */
  GridView.prototype.paint = function (view) {
    var currentness = view.checked ? view.checked.underlays.map(function (entry) { return view.current(entry); }) : [];
    var signature = JSON.stringify([view.grid, view.failed, view.checked, currentness, view.busy, view.checking,
      view.blocked, units.profile(LENGTH)]);
    if (signature === this.signature) return;
    this.signature = signature;
    var busy = view.busy;
    this.addLine.disabled = busy || !view.grid; this.addHeight.disabled = busy || !view.grid;
    this.checkButton.disabled = busy || view.checking || Boolean(view.blocked);
    this.checkButton.textContent = view.checking ? "Checking…" : "Check drawings";
    var reason = this.bar.querySelector(".phc-blocked-reason-anchor");
    if (reason) reason.parentNode.removeChild(reason);
    if (view.blocked && !view.checking) this.bar.appendChild(ui.reasonButton("Check drawings", view.blocked));
    this.content.replaceChildren();
    if (view.failed) { this.content.appendChild(this.failed(view.failed, busy)); return; }
    if (!view.grid) { this.content.appendChild(el("p", "phc-underlays-muted", "Reading the grid…")); return; }
    if (!view.grid.lines.length && !view.grid.heights.length) {
      this.content.appendChild(el("p", "phc-underlays-empty", EMPTY));
    } else {
      if (view.grid.lines.length) this.content.appendChild(this.lines("Grid lines", "lines", view.grid.lines, busy));
      if (view.grid.heights.length) {
        this.content.appendChild(this.lines("Height lines", "heights", view.grid.heights, busy));
      }
    }
    if (view.checked) this.content.appendChild(this.results(view.checked, currentness, busy));
  };

  /* The grid could not be read: why, and Read again. No line is listed, so none can be edited or removed. */
  GridView.prototype.failed = function (message, busy) {
    var self = this, root = el("div", "phc-underlays-grid-failed");
    var said = el("p", "phc-underlays-muted", message);
    said.setAttribute("role", "alert");
    root.appendChild(said);
    var retry = ui.button("Read again", function () { self.handlers.retry(); });
    retry.disabled = busy;
    root.appendChild(retry);
    return root;
  };

  GridView.prototype.lines = function (title, kind, rows, busy) {
    var self = this, root = part(title), list = el("ul", "phc-underlays-rows");
    list.setAttribute("aria-label", title);
    rows.forEach(function (row, index) {
      var item = el("li", "phc-underlays-row"), text = el("div", "phc-underlays-row-text");
      text.appendChild(el("span", "phc-underlays-name", row.label));
      var meta = el("div", "phc-underlays-meta");
      if (kind === "lines") {
        row.points_m.forEach(function (point, at) {
          meta.appendChild(el("span", "", (at ? "to " : "from ") + point.map(length).join(", ")));
        });
      } else meta.appendChild(el("span", "", "Height " + length(row.height_m)));
      text.appendChild(meta);
      item.appendChild(text);
      var actions = el("div", "phc-underlays-row-actions"), name = words.lineName(kind === "lines" ? "grid" : "height",
        row.label);
      [ui.iconButton("Edit " + name, "pencil", function () { self.handlers.edit(kind, index); }),
        ui.iconButton("Remove " + name, "delete", function (event) {
          self.handlers.remove(kind, index, event && event.currentTarget);
        })].forEach(function (button) { button.disabled = busy; actions.appendChild(button); });
      item.appendChild(actions);
      list.appendChild(item);
    });
    root.appendChild(list);
    return root;
  };

  /* The last check: each drawing checked, the worst of it, and its lines. One that no longer holds says so. */
  GridView.prototype.results = function (checked, currentness, busy) {
    var self = this, root = part("Last check");
    var entries = checked.underlays.filter(function (entry) { return entry.result !== "not_placed"; });
    if (!entries.length) {
      root.appendChild(el("p", "phc-underlays-muted", "No drawing is placed yet, so none was checked."));
      return root;
    }
    if (currentness.some(function (current) { return !current; })) {
      root.appendChild(el("p", "phc-underlays-grid-stale", "A drawing or the grid changed since. Check again."));
    }
    checked.underlays.forEach(function (entry, index) {
      if (entry.result === "not_placed") return;
      var current = currentness[index], said = words.gridResult(entry, current, small);
      var block = el("div", "phc-underlays-grid-drawing" + (current ? "" : " is-stale"));
      var head = el("p", "phc-underlays-grid-head");
      head.appendChild(el("span", "phc-underlays-name", entry.name));
      if (said) head.appendChild(el("span", "phc-underlays-grid-result is-" + said.tone, said.text));
      block.appendChild(head);
      if (entry.lines.length) {
        var list = el("ul", "phc-underlays-rows phc-underlays-grid-lines");
        list.setAttribute("aria-label", "Lines checked on " + entry.name);
        entry.lines.forEach(function (row) { list.appendChild(self.result(entry, row, current, busy)); });
        block.appendChild(list);
      }
      root.appendChild(block);
    });
    return root;
  };

  GridView.prototype.result = function (entry, row, current, busy) {
    var self = this, item = el("li", "phc-underlays-row"), text = el("div", "phc-underlays-row-text");
    var name = words.lineName(row.kind, row.label), said = words.lineResult(row, small);
    text.appendChild(el("span", "phc-underlays-line-name", name));
    text.appendChild(el("span", "phc-underlays-grid-result is-" + (current ? said.tone : "muted"), said.text));
    item.appendChild(text);
    if (row.line_m) {
      var actions = el("div", "phc-underlays-row-actions");
      var locate = ui.iconButton("Locate " + name + " on " + entry.name, "locate", function () {
        self.handlers.locate(row, entry);
      });
      // A line of a check that no longer holds may no longer be where it was found.
      locate.disabled = busy || !current;
      actions.appendChild(locate);
      item.appendChild(actions);
    }
    return item;
  };

  return { GridView: GridView };
});
