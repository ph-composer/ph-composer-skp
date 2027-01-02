/* The Setup view, behind the gear at the right end of the tab row: two bands, This Model above This computer,
   each saying where its settings are kept. Model-scoped sections register through panel.setupModelSection;
   machine-scoped entries are native menu items a feature declared `in_setup` (shell/setup_entries.rb). This
   view names no feature. Machine entries are asked for each time the view opens and when the panel's window
   regains focus, after a window an entry opened. */
PhComposerUI.define("sections/setup", ["panel", "icons", "page_header", "workspace"],
  function (panel, icons, header, ui) {
    "use strict";
    var element = ui.element, shown = false, session = null, lastVisit = null, send = null;
    var modelSlots = Object.create(null);
    var gear = document.querySelector("[data-tab='setup']");
    if (gear) ui.setSvgIcon(gear, "settings", 18);

    function ask() { if (send) send("panel.setup_entries", {}); }

    function entryRow(entry) {
      var row = element("div", "phc-setup-entry");
      row.appendChild(element("p", "", entry.summary || ""));
      row.appendChild(ui.button(entry.label, function () { send("panel.setup_open", { name: entry.name }); }));
      return row;
    }

    function scopeHead(title, note) {
      var head = element("div", "phc-setup-scope-head");
      head.appendChild(element("h2", "", title));
      var noteNode = element("span", "", note);
      head.appendChild(noteNode);
      return { root: head, note: noteNode };
    }

    function slotFor(id) {
      if (!modelSlots[id]) {
        var slot = element("div");
        slot.setAttribute("data-setup-model", id);
        modelSlots[id] = slot;
      }
      return modelSlots[id];
    }

    function buildStructure(root, modelSections) {
      var page = header.pageHeader({ title: "Setup" });
      var nodes = [page.root];
      var modelScope = null, modelNote = null;
      if (modelSections.length) {
        modelScope = element("section");
        var head = scopeHead("This Model", "");
        modelNote = head.note;
        modelScope.appendChild(head.root);
        modelSections.forEach(function (entry) { modelScope.appendChild(slotFor(entry.id)); });
        nodes.push(modelScope);
      }
      var computerScope = element("section");
      computerScope.appendChild(scopeHead("This computer", "The same for every Model").root);
      var computerBody = element("div");
      computerScope.appendChild(computerBody);
      nodes.push(computerScope);
      root.replaceChildren.apply(root, nodes);
      root._setupParts = { modelNote: modelNote, computerBody: computerBody };
    }

    function paintComputer(container, entries) {
      // Menu names are a feature's open prose, so the map has no inherited keys ("constructor").
      var groups = [], byMenu = Object.create(null);
      (entries || []).forEach(function (entry) {
        var group = byMenu[entry.menu];
        if (!group) {
          group = byMenu[entry.menu] = element("section", "phc-setup-group");
          group.appendChild(element("h2", "", entry.menu)); groups.push(group);
        }
        group.appendChild(entryRow(entry));
      });
      if (!entries) groups.push(element("p", "muted", "Reading setup…"));
      container.replaceChildren.apply(container, groups);
    }

    function contributionWantsHidden(entry, state) {
      if (!entry.renderWhenHidden) return false;
      try { return Boolean(entry.renderWhenHidden(state)); } catch (error) {
        panel.reportRenderFailure("setup:" + entry.id, error);
        return false;
      }
    }

    function hiddenWork(state) {
      return panel.setupModelSections().some(function (entry) {
        return contributionWantsHidden(entry, state);
      });
    }

    function render(root, state, post) {
      send = post;
      var visible = state.ui.activeTab === "setup";
      var modelSections = panel.setupModelSections();
      var visit = state.ui.tabVisit || 0;
      // Opened now, re-entered after visiting another tab, or shown for another Model: ask afresh.
      var opened = visible && (!shown || visit !== lastVisit || state.session !== session);
      shown = visible;
      if (visible) lastVisit = visit;
      session = state.session;

      if (visible) {
        var modelIds = modelSections.map(function (entry) { return entry.id; });
        ui.memoPaint(root, "setup-shell", [modelIds], function () { buildStructure(root, modelSections); });
        var parts = root._setupParts;
        if (parts && parts.modelNote) {
          var note = state.file_name ? "Saved in " + state.file_name : "Not saved yet";
          if (parts.modelNote.textContent !== note) parts.modelNote.textContent = note;
        }
        var entries = state.ui.setupEntries || null;
        if (parts && parts.computerBody) {
          ui.memoPaint(parts.computerBody, "setup-entries", [entries], function () {
            paintComputer(parts.computerBody, entries);
          });
        }
      }

      modelSections.forEach(function (entry) {
        if (!visible && !contributionWantsHidden(entry, state)) return;
        try {
          entry.render(slotFor(entry.id), state, post);
        } catch (error) {
          panel.reportRenderFailure("setup:" + entry.id, error);
        }
      });

      // Last, and after `shown`: an answer can arrive while this call is still running.
      if (opened) ask();
    }

    if (window.addEventListener) window.addEventListener("focus", function () { if (shown) ask(); });
    panel.section("setup", render, { pane: "setup", renderWhenHidden: hiddenWork });
  });
