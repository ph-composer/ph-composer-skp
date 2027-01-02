/* Export uses public preflight, native destination selection and Model-owned task handles.
   Closing this page stops polling; the host task continues and can be retrieved when reopened. A
   reply that arrives while another tab is shown is settled then, and painted when this one is. The preflight
   answer names the declared exporters (`exporters`: name, label, format and, for some, a note); each gets its own
   Export button beside Export HBJSON. The findings that block exporters, or are about their files alone, are listed
   once under a heading that names those exporters. */
PhComposerUI.define("sections/export", ["panel", "request", "workspace"], function (panel, requests, ui) {
  "use strict";
  var element = ui.element;
  var sequence = 0, session = null, revision = null, last = null, timer = null, focus = null;
  var checks = null, selected = Object.create(null), touched = Object.create(null), task = null;
  var message = "", findings = [], retrieved = false;
  var blockedReport = null;
  // Which collapsible lists the user left open, by list: "" for Worth checking, the exporters' names for theirs.
  var openLists = {};
  // The exporter the last Export button asked for ("" for HBJSON), and what a finished task kept as read in
  // fragments, by part: { taskId, text, value, failed }.
  var requested = null, reads = {};
  var suggestionSlots = Object.create(null);
  function suggestionSlot(id) {
    if (!suggestionSlots[id]) {
      var slot = element("div");
      slot.setAttribute("data-export-suggestion", id);
      suggestionSlots[id] = slot;
    }
    return suggestionSlots[id];
  }
  function visibleSuggestionSlots() {
    if (active()) return [];
    return panel.exportSuggestions().map(function (entry) { return suggestionSlot(entry.id); })
      .filter(function (slot) { return !slot.hidden && slot.children.length > 0; });
  }
  /* Approving a destination for agents is a setup command whose native Save dialog the host opens; the
     destination is kept by id for an agent holding the export grant, never shown here as a path. */
  var APPROVE = "ph_composer.locations.approve_destination", approvals = null;
  var stages = { queued: "Preparing export…", reading: "Reading Model…", translating: "Translating Model…",
    checking: "Checking export…", writing: "Writing HBJSON and report…" };
  // The host message each operation sends. Each has a request channel of its own (request.js), so a request the
  // host never answers gets the panel's Stop waiting; `channels` holds them for the shown Model.
  var CHANNELS = { start: "export.start", preflight: "export.preflight", status: "export.status",
    cancel: "export.cancel", latest: "export.latest", report: "export.status", exporter: "export.status" };
  var channels = {};
  // The outcomes of a run whose pair was written and whose exporter's file was not.
  var EXPORTER_FAILED = { "export.exporter_failed": true, "export.exporter_not_written": true };

  function active() { return task && !task.outcome; }
  function waiting(operation) {
    return Boolean(channels[operation]) && channels[operation].busy();
  }
  function suggestionWantsHidden(entry, state) {
    if (!entry.renderWhenHidden) return false;
    try { return Boolean(entry.renderWhenHidden(state)); } catch (error) {
      panel.reportRenderFailure("export_suggestion:" + entry.id, error);
      return false;
    }
  }
  function unsettled(state) {
    return Object.keys(channels).some(waiting) || Boolean(approvals && approvals.busy()) ||
      panel.exportSuggestions().some(function (entry) { return suggestionWantsHidden(entry, state); });
  }
  function allowAgents() {
    if (!approvals || approvals.busy()) return;
    approvals.run(APPROVE, {});
    repaint();
  }
  function approved(outcome) {
    if (!outcome || outcome.status === "cancelled") return;
    message = outcome.status === "completed" ? "Approved " + outcome.value.label + ". An agent with export " +
      "access can now use it by its id, until you revoke it in the Libraries dialog." :
      outcome.message || "The destination was not approved.";
  }
  // Sends unless this operation is still unanswered; answers whether it was sent.
  function request(operation, payload) {
    return Boolean(channels[operation].run(CHANNELS[operation], payload || {}));
  }
  function repaint() { panel.repaint(); }
  function declared() { return checks && Array.isArray(checks.exporters) ? checks.exporters : []; }
  function exporterNamed(name) {
    return declared().filter(function (exporter) { return exporter.name === name; })[0] || null;
  }
  function labelOf(name) { var exporter = exporterNamed(name); return exporter ? exporter.label : name; }
  function blocks(finding, name) {
    return !finding.blocks_export && (finding.blocks || []).indexOf(name) >= 0;
  }
  // A warning about exporter `name`'s file alone that does not block it; blocking another does not matter.
  function warnsOf(finding, name) {
    return !finding.blocks_export && !blocks(finding, name) && (finding.exporters || []).indexOf(name) >= 0;
  }
  // A finding that blocks a declared exporter, and not the HBJSON, is listed under its exporters alone.
  function blocksExporter(finding) {
    return declared().some(function (exporter) { return blocks(finding, exporter.name); });
  }
  function isBlocked(name) {
    return Boolean(checks) && checks.findings.some(function (finding) { return blocks(finding, name); });
  }
  /* The findings `about(finding, name)` holds for, one entry per set of declared exporters it holds for, so a
     finding two exporters share is listed once: { names, labels, rows }. The set of most exporters comes first. */
  function byExporters(about) {
    var sets = [];
    (checks ? checks.findings : []).forEach(function (finding) {
      var held = declared().filter(function (exporter) { return about(finding, exporter.name); });
      if (!held.length) return;
      var names = held.map(function (exporter) { return exporter.name; });
      var set = sets.filter(function (entry) { return entry.names.join() === names.join(); })[0];
      if (!set) {
        set = { names: names, labels: held.map(function (exporter) { return exporter.label; }), rows: [] };
        sets.push(set);
      }
      set.rows.push(finding);
    });
    return sets.sort(function (a, b) { return b.names.length - a.names.length; });
  }
  function blockersTitle(set) { return "Before exporting " + set.labels.join(" or "); }
  function hbjsonBlocked() {
    return !checks || checks.findings.some(function (finding) { return finding.blocks_export; });
  }
  // `name`, a declared exporter's, also writes its file beside the pair; none exports the HBJSON alone.
  function choose(name) {
    if (active() || waiting("start") || waiting("preflight") || hbjsonBlocked() ||
        (name && isBlocked(name))) return;
    message = ""; findings = []; requested = name || "";
    var offered = checks && Array.isArray(checks.repairs) ? checks.repairs : [];
    var payload = {
      repairs: offered.filter(function (repair) { return Boolean(selected[repair.id]); })
        .map(function (repair) { return repair.id; })
    };
    if (name) payload.exporter = name;
    request("start", payload);
    repaint();
  }
  function cancel() {
    if (!active() || !task.cancellable || waiting("cancel")) return;
    request("cancel", { task_id: task.task_id });
    repaint();
  }
  /* What a finished run kept, read in fragments through the same status read an agent uses (`part`): its
     exporter's failure whole, read as soon as a conversion fails so Copy details can copy it within the click,
     and its report, read when the user opens Last export report. Each is read once per task; a refused or
     oversized read leaves the tab without it. */
  var REPORT_LIMIT = 4 * 1024 * 1024;
  function readPart(part, cursor) {
    var payload = { task_id: task.task_id, part: part };
    if (cursor) payload.cursor = cursor;
    request(part, payload);
  }
  function fetchPart(part) {
    var read = reads[part];
    if (!task || !task.outcome || (read && read.taskId === task.task_id)) return;
    reads[part] = { taskId: task.task_id, text: "", value: null, failed: false };
    readPart(part, null);
  }
  function partRead(part, outcome) {
    var read = reads[part];
    if (!read || !task || read.taskId !== task.task_id) return;
    var value = outcome.status === "completed" ? outcome.value : null, fragment = value && value.fragment;
    if (!fragment || typeof fragment.text !== "string" || !(fragment.total_bytes <= REPORT_LIMIT)) {
      read.failed = true; read.text = ""; return;
    }
    read.text += fragment.text;
    if (value.next_cursor) { readPart(part, value.next_cursor); return; }
    try { read.value = JSON.parse(read.text); } catch (error) { read.value = null; }
    if (read.value === null || typeof read.value !== (part === "report" ? "string" : "object")) {
      read.value = null; read.failed = true;
    }
    read.text = "";
  }
  function partState(part) {
    var read = reads[part];
    if (!read || !task || read.taskId !== task.task_id) return null;
    return read.value ? "read" : read.failed ? "failed" : "reading";
  }
  function partValue(part) { return partState(part) === "read" ? reads[part].value : null; }
  function poll() {
    if (timer || !active() || waiting("status") || waiting("cancel")) return;
    var current = session;
    timer = window.setTimeout(function () {
      timer = null;
      if (current === session && active()) request("status", { task_id: task.task_id });
    }, 200);
  }
  function settle(state) {
    Object.keys(channels).forEach(function (operation) {
      var outcome = channels[operation].consume(state);
      if (outcome) accept(operation, outcome);
    });
    if (approvals) approved(approvals.consume(state));
  }
  /* Forgets the requests the shown task no longer needs, so none can ask the user to stop waiting: another
     task's report, failure, status and cancel, and the status and cancel of one that has finished. */
  function show(next) {
    var other = (task && task.task_id) !== (next && next.task_id);
    if (other) { channels.report.reset(); channels.exporter.reset(); reads = {}; }
    if (other || (next && next.outcome)) { channels.status.reset(); channels.cancel.reset(); }
    task = next;
  }
  function accept(operation, outcome) {
    if (operation === "report" || operation === "exporter") { partRead(operation, outcome); return; }
    if (operation === "preflight") {
      checks = outcome.status === "completed" ? outcome.value : {
        failed: true, findings: [{ message: outcome.code === "request.abandoned" ?
          "PH-Composer did not answer the check." : outcome.message, blocks_export: true }], repairs: [] };
      if (outcome.status === "completed") {
        var nextSelected = Object.create(null), nextTouched = Object.create(null);
        (Array.isArray(checks.repairs) ? checks.repairs : []).forEach(function (repair) {
          if (touched[repair.id]) {
            nextSelected[repair.id] = Boolean(selected[repair.id]);
            nextTouched[repair.id] = true;
          } else {
            nextSelected[repair.id] = repair.checked === true;
          }
        });
        selected = nextSelected;
        touched = nextTouched;
      }
      // The reason is in the list under the readiness line, so the status line does not repeat it.
      if (outcome.status !== "completed") { message = ""; findings = outcome.findings || []; }
    } else if (outcome.status === "completed") {
      var next = outcome.value;
      if (!(task && task.outcome && next && next.task_id === task.task_id && !next.outcome)) show(next);
      if (operation !== "latest") { message = ""; findings = []; }
    } else {
      message = outcome.message || "The export request could not complete.";
      findings = outcome.findings || [];
      if (operation === "status") show(null);
      // The host may hold a run this tab stopped waiting to hear about, so the latest one is read again.
      if (outcome.code === "request.abandoned" && operation !== "latest") retrieved = false;
    }
  }
  // A record id inside a finding's sentence: three letters, an underscore and twelve characters, such as
  // "fac_c3d5e3f176e1". The sentence reads without it; a name the user typed is never that shape by accident.
  var RECORD_ID = /\s*\b[a-z]{3}_[A-Za-z0-9]{12}\b/g;
  // The most records one Locate carries; a viewport command may refuse a longer list.
  var LOCATE_LIMIT = 500;
  function sentence(finding) {
    var text = String(finding.message || "");
    if (finding.object_id) text = text.split(" " + finding.object_id).join("");
    return text.replace(RECORD_ID, "");
  }
  function cause(finding) {
    return String(finding.section || "") + "|" + String(finding.code || "") + "|" + sentence(finding);
  }
  /* One group per cause: the same section, the same code and the same sentence once its record id is taken out, so
     one group's Locate names one kind of record (a Ventilator and a Hot Water System sharing a Tag stay apart). */
  function grouped(rows) {
    var list = [], byKey = Object.create(null);
    rows.forEach(function (finding) {
      var text = sentence(finding), key = cause(finding), group = byKey[key];
      if (!group) { group = byKey[key] = { text: text, findings: [] }; list.push(group); }
      group.findings.push(finding);
    });
    return list;
  }
  /* One Locate for a whole group: its findings' targets joined, when they all name the same command. */
  function locateAll(group) {
    var located = group.findings.filter(function (finding) { return finding.locate; });
    if (!located.length) return null;
    var name = located[0].locate.name, params = {};
    if (located.some(function (finding) { return finding.locate.name !== name; })) return null;
    located.forEach(function (finding) {
      Object.keys(finding.locate.params || {}).forEach(function (key) {
        var value = finding.locate.params[key];
        if (Array.isArray(value)) params[key] = (params[key] || []).concat(value);
        else if (!Object.prototype.hasOwnProperty.call(params, key)) params[key] = value;
      });
    });
    var total = 0;
    Object.keys(params).forEach(function (key) {
      if (!Array.isArray(params[key])) return;
      total = Math.max(total, params[key].length);
      params[key] = params[key].slice(0, LOCATE_LIMIT);
    });
    return { name: name, params: params, capped: total > LOCATE_LIMIT };
  }
  // Where a finding is looked into: the tab the feature that reported it said its records are worked on.
  function tabFor(group) { return panel.tabFor(group.findings[0].section); }
  function counted(count, noun) { return String(count) + " " + noun + (Number(count) === 1 ? "" : "s"); }
  /* `openKey`, when given, makes the list collapsible and names where its open state is kept. */
  function findingList(title, rows, openKey) {
    var collapsible = typeof openKey === "string";
    var block = element(collapsible ? "details" : "section", "phc-export-group" +
      (collapsible ? " phc-export-advisories" : ""));
    var heading = element(collapsible ? "summary" : "h2", "", collapsible ?
      title + " · " + counted(rows.length, "finding") : title);
    if (collapsible) heading.setAttribute("data-focus-key", "summary:" + openKey);
    block.appendChild(heading);
    if (collapsible) {
      block.open = Boolean(openLists[openKey]);
      block.addEventListener("toggle", function () { if (block.isConnected) openLists[openKey] = block.open; });
    }
    var list = element("ul", "phc-export-findings");
    grouped(rows).forEach(function (group) {
      var row = element("li"), count = group.findings.length, locate = locateAll(group), tab = tabFor(group);
      var text = element("span", "phc-export-finding", group.text);
      row.appendChild(text);
      if (count > 1) {
        var badge = element("span", "phc-export-count", "\u00d7 " + count);
        badge.setAttribute("aria-label", count + " findings");
        row.appendChild(badge);
      }
      // The records behind the sentence, by id, for diagnosis: on the sentence, never in it.
      var ids = group.findings.map(function (finding) {
        return finding.object_id || (String(finding.message || "").match(RECORD_ID) || [""])[0].trim();
      }).filter(function (id, index, all) { return id && all.indexOf(id) === index; });
      if (ids.length) ui.tooltip(text, ids.slice(0, 20).join(", ") + (ids.length > 20 ? " and more" : ""));
      if (locate) {
        var locateBtn = ui.button(locate.capped ? "Locate first " + LOCATE_LIMIT :
          count > 1 ? "Locate all" : "Locate", function () {
          last.send("view.invoke", { request_id: "export-locate:" + String(sequence += 1), session: session,
            name: locate.name, params: locate.params });
        });
        locateBtn.setAttribute("data-focus-key", "locate:" + title + "|" + cause(group.findings[0]));
        row.appendChild(locateBtn);
      }
      // The finding's code goes with the navigation, so the tab can open where that finding is fixed.
      if (tab) {
        var openBtn = ui.button("Open " + tab.label, function () {
          panel.navigate(tab.tab, { code: group.findings[0].code });
        });
        openBtn.setAttribute("data-focus-key", "open:" + title + "|" + cause(group.findings[0]));
        row.appendChild(openBtn);
      }
      list.appendChild(row);
    });
    block.appendChild(list);
    return block;
  }
  // A finding about an exporter's file alone (`exporters`) is not about the HBJSON export.
  function aboutHbjson(finding) { return !finding.exporters; }
  function things(count) { return count + (count === 1 ? " thing" : " things"); }
  function checkAgain() {
    checks = null; revision = null; message = ""; findings = [];
    repaint();
  }
  /* The export buttons, centred under the readiness line or the list attached to it: Export HBJSON first and
     primary, then one per declared exporter, with the reason mark beside one that findings block. A check that
     failed offers Check again, since otherwise only an edit repeats it. While a run is going, Cancel export takes
     their place. */
  function actionsRow() {
    var row = element("div", "phc-export-actions");
    if (active()) {
      var cancelBtn = ui.button(waiting("cancel") ? "Cancelling…" : "Cancel export", cancel,
        !task.cancellable || waiting("cancel"));
      cancelBtn.setAttribute("data-focus-key", "cancel");
      row.appendChild(cancelBtn);
      return row;
    }
    var busy = Boolean(waiting("start") || waiting("preflight")), blocked = hbjsonBlocked();
    var label = function (name, text) {
      return waiting("start") && requested === name ? "Choosing destination…" : text;
    };
    var hbjson = ui.button(label("", "Export HBJSON…"), function () { choose(""); }, busy || blocked);
    hbjson.className = "primary";
    hbjson.setAttribute("data-focus-key", "export:");
    row.appendChild(hbjson);
    var blockerSets = byExporters(blocks);
    declared().forEach(function (exporter) {
      var sets = blockerSets.filter(function (set) { return set.names.indexOf(exporter.name) >= 0; });
      // The button and its reason mark are one item of the row, so a narrow panel never wraps the mark alone.
      var action = element("span", "phc-export-action");
      var exportBtn = ui.button(label(exporter.name, "Export " + exporter.label + "…"), function () {
        choose(exporter.name);
      }, busy || blocked || sets.length > 0);
      exportBtn.setAttribute("data-focus-key", "export:" + exporter.name);
      action.appendChild(exportBtn);
      if (sets.length) {
        var count = sets.reduce(function (total, set) { return total + grouped(set.rows).length; }, 0);
        var reason = ui.reasonButton("Export " + exporter.label, "Finish the " + things(count) +
          " under " + sets.map(blockersTitle).join(" and ") + "." +
          (blocked ? "" : " Export HBJSON is not affected."));
        var reasonTrigger = reason.querySelector("button");
        if (reasonTrigger) reasonTrigger.setAttribute("data-focus-key", "reason:" + exporter.name);
        action.appendChild(reason);
      }
      row.appendChild(action);
    });
    if (checks && checks.failed) {
      var retry = ui.button("Check again", checkAgain);
      retry.setAttribute("data-focus-key", "check-again");
      row.appendChild(retry);
    }
    return row;
  }
  /* A run whose pair was written and whose exporter's file was not: the host's sentence, and for a failed
     conversion Copy details, which copies the sentence and the failure whole (stage, subject and detail, read as
     the exporter part once the run ends), also shown here under Details. */
  function failureBlock(terminal) {
    var block = element("div", "phc-export-failure"), body = element("div", "phc-export-failure-body");
    block.setAttribute("role", "alert");
    block.appendChild(ui.glyph("alert"));
    body.appendChild(element("p", "", terminal.message));
    var exporter = terminal.value && terminal.value.exporter;
    if (exporter && terminal.code === "export.exporter_failed") {
      // Until the failure is read its detail is not on the page, and a copy must happen within the click.
      var reading = partState("exporter") === "reading";
      var detail = failureText(partValue("exporter") || exporter);
      var text = terminal.message + (detail ? "\n\n" + detail : "");
      var copy = ui.button("", function () { copyDetails(text, labelOf(exporter.name)); }, reading);
      copy.setAttribute("data-focus-key", "copy-details");
      copy.appendChild(ui.glyph("duplicate"));
      copy.appendChild(element("span", "", reading ? "Reading details…" : "Copy details"));
      var actions = element("div", "phc-export-failure-actions");
      actions.appendChild(copy);
      body.appendChild(actions);
      if (detail && !reading) {
        var key = "failure:" + task.task_id, more = element("details", "phc-export-failure-detail");
        more.open = Boolean(openLists[key]);
        more.addEventListener("toggle", function () { if (more.isConnected) openLists[key] = more.open; });
        var moreSummary = element("summary", "", "Details");
        moreSummary.setAttribute("data-focus-key", "failure-details");
        more.appendChild(moreSummary);
        more.appendChild(element("pre", "", detail));
        body.appendChild(more);
      }
    }
    block.appendChild(body);
    return block;
  }
  // A failure as text: its stage and subject, then its detail when the whole failure was read.
  function failureText(failure) {
    var lines = [];
    if (failure.stage) lines.push("Stage: " + failure.stage);
    if (failure.subject) lines.push("Subject: " + failure.subject.kind + " \"" + failure.subject.name + "\"");
    if (failure.detail) lines.push("", String(failure.detail).replace(/\s+$/, ""));
    return lines.join("\n") || null;
  }
  /* Copies within the click, which the HtmlDialog needs; the clipboard API is the second try. */
  function copyDetails(text, label) {
    var field = element("textarea", "phc-copy-buffer"), copied = false;
    field.value = text;
    field.setAttribute("aria-hidden", "true");
    document.body.appendChild(field);
    field.select();
    try { copied = Boolean(document.execCommand && document.execCommand("copy")); } catch (error) { copied = false; }
    document.body.removeChild(field);
    var done = function () { panel.notify("Copied the " + label + " failure details.", "success"); };
    var refused = function () { panel.notify("The clipboard refused the details.", "warning"); };
    var clipboard = window.navigator && window.navigator.clipboard;
    if (copied) done();
    else if (clipboard && clipboard.writeText) clipboard.writeText(text).then(done, refused);
    else refused();
  }
  function paint(root) {
    var blocking = checks ? checks.findings.filter(function (finding) { return finding.blocks_export; }) : [];
    var advisory = checks ? checks.findings.filter(function (finding) {
      return !finding.blocks_export && aboutHbjson(finding) && !blocksExporter(finding);
    }) : [];
    var status = element("p", "phc-export-status" + (active() ? " is-running" : ""), active() ?
      runningText() : message);
    status.setAttribute("role", "status");
    var header = ui.pageHeader({ title: "Export" });
    var intro = "Export creates an HBJSON model and an HTML Export report." + declared().map(function (exporter) {
      return " Export " + exporter.label + " also converts that HBJSON to a " + exporter.format + " file." +
        (exporter.note ? " " + exporter.note : "");
    }).join("");
    root.replaceChildren(header.root, element("p", "", intro));
    if (active()) root.appendChild(status);
    if (!checks) root.appendChild(element("p", "phc-export-readiness", "Checking the Model…"));
    if (checks && !active()) {
      var causes = grouped(blocking).length;
      var blockerSets = byExporters(blocks);
      var exporterCauses = blockerSets.map(function (set) {
        return things(grouped(set.rows).length) + " before exporting " + set.labels.join(" or ");
      });
      var readiness = element("p", "phc-export-readiness" + (causes || exporterCauses.length ? " is-blocked" : ""),
        checks.failed ? "The Model could not be checked." : (causes ? "Finish " + things(causes) +
          " before exporting." : exporterCauses.length ? "Ready to export HBJSON." : "Ready to export.") +
          (exporterCauses.length ? " Finish " + exporterCauses.join(" and ") + "." : ""));
      readiness.tabIndex = -1;
      readiness.setAttribute("data-focus-key", "readiness");
      root.appendChild(readiness);
      // Each blocker list is listed whenever the line above counts it, the first attached to the line; the
      // repairs follow them, so they sit with the commands they change.
      if (blocking.length) root.appendChild(findingList("Before exporting", blocking));
      blockerSets.forEach(function (set) { root.appendChild(findingList(blockersTitle(set), set.rows)); });
    }
    if (checks) {
      checks.repairs.forEach(function (repair) {
        var label = element("label", "phc-export-repair"), input = element("input");
        input.type = "checkbox"; input.checked = Boolean(selected[repair.id]);
        input.disabled = Boolean(active() || waiting("start"));
        input.setAttribute("data-focus-key", "repair:" + repair.id);
        input.addEventListener("change", function () {
          selected[repair.id] = input.checked;
          touched[repair.id] = true;
        });
        label.appendChild(input); label.appendChild(element("span", "", repair.label)); root.appendChild(label);
      });
    }
    visibleSuggestionSlots().forEach(function (slot) { root.appendChild(slot); });
    root.appendChild(actionsRow());
    if (checks && !active()) {
      if (advisory.length) root.appendChild(findingList("Worth checking", advisory,
        grouped(advisory).length > 5 ? "" : null));
      byExporters(warnsOf).forEach(function (set) {
        root.appendChild(findingList("Worth checking for " + set.labels.join(" and "), set.rows, set.names.join()));
      });
    }
    if (!active() && (message || !task || !task.outcome)) root.appendChild(status);
    // A picker cancellation or request refusal does not create a task. Keep that message separate from
    // the preceding run: its outcome, counts, destination, report and findings all come from one handle.
    var history = element("section", "phc-export-last"), terminal = task && task.outcome;
    if (terminal) {
      if (EXPORTER_FAILED[terminal.code]) {
        history.appendChild(failureBlock(terminal));
      } else {
        var lastStatus = element("p", "phc-export-status", "Last export: " + terminal.message);
        lastStatus.setAttribute("role", "status");
        history.appendChild(lastStatus);
      }
      root.appendChild(history);
    }
    if (task && task.outcome && task.outcome.value && task.outcome.value.result) {
      var canonical = task.outcome.value.result.canonical_model;
      if (canonical) history.appendChild(element("p", "", counted(canonical.rooms, "Room") + " · " +
        counted(canonical.faces, "Face") + " · " + counted(canonical.surface_pairs, "Surface pair")));
      if (task.outcome.value.location) {
        history.appendChild(element("p", "", "Written to " + task.outcome.value.location.label + "."));
      }
    }
    var report = terminal && reportNode(terminal);
    if (report) history.appendChild(report);
    // What the last export reported and the checks above do not already say.
    var listed = Object.create(null);
    if (checks && !active()) {
      checks.findings.filter(aboutHbjson).forEach(function (finding) { listed[cause(finding)] = true; });
    }
    var previous = terminal ? terminal.value && terminal.value.result ?
      terminal.value.result.findings || [] : terminal.findings || [] : [];
    var reported = previous.filter(function (finding) { return !listed[cause(finding)] && aboutHbjson(finding); });
    if (reported.length) history.appendChild(findingList("From the last export", reported));
    var requestFindings = findings.filter(function (finding) {
      return !listed[cause(finding)] && aboutHbjson(finding);
    });
    if (requestFindings.length) root.appendChild(findingList("From this request", requestFindings));
    if (!active()) root.appendChild(agentsBlock());
  }
  /* The last run's report. A blocked run's travels in its outcome, since it wrote nothing; a finished run's is read
     when the user opens it. The disclosure is built once per task and report, so a repaint keeps it open or shut
     as the user left it. */
  function reportNode(terminal) {
    var inline = terminal.value && terminal.value.report_html;
    // A retained report is offered once the pair is written: a run whose write failed kept a report it never wrote.
    if (!inline && !(terminal.status === "completed" && task.diagnostics && task.diagnostics.report)) return null;
    var key = task.task_id + "|" + (inline ? "inline" : "read");
    if (!blockedReport || blockedReport.key !== key) {
      var details = element("details", "phc-export-blocked-report");
      var summary = element("summary", "", "Last export report");
      summary.setAttribute("data-focus-key", "report-summary");
      details.appendChild(summary);
      blockedReport = { key: key, node: details, html: null, note: null };
      details.addEventListener("toggle", function () {
        if (details.open && !inline && details.isConnected) { fetchPart("report"); repaint(); }
      });
    }
    var html = inline || partValue("report"), state = inline ? "read" : partState("report");
    var shown = blockedReport;
    if (html && shown.html !== html) {
      if (shown.note) { shown.node.removeChild(shown.note); shown.note = null; }
      var frame = element("iframe");
      frame.setAttribute("sandbox", "");
      frame.setAttribute("title", "Last export report");
      frame.srcdoc = html;
      shown.node.appendChild(frame);
      shown.html = html;
    } else if (!html && state) {
      var text = state === "reading" ? "Reading the report…" :
        "The report could not be shown here. Open it beside the HBJSON the run wrote.";
      if (!shown.note) { shown.note = element("p", "muted", text); shown.node.appendChild(shown.note); }
      shown.note.textContent = text;
    }
    return shown.node;
  }
  // The running stage; converting names the exporter the task converts to.
  function runningText() {
    if (task.stage === "converting") {
      var exporter = task.exporter ? exporterNamed(task.exporter) : null;
      return exporter ? "Converting to " + exporter.label + "…" : "Converting…";
    }
    return stages[task.stage] || "Export running…";
  }
  /* An agent exports only to a destination the user approved; this is where the user approves one. */
  function agentsBlock() {
    var block = element("section", "phc-export-agents"), busy = !approvals || approvals.busy();
    block.setAttribute("aria-label", "Exports by agents");
    block.appendChild(element("p", "muted", "An agent with export access writes only to a destination you " +
      "approve. Approved destinations are listed, renamed and revoked in the Libraries dialog."));
    var approveBtn = ui.button(busy && approvals ? "Waiting for approval…" : "Allow agents to export here…",
      allowAgents, busy);
    approveBtn.setAttribute("data-focus-key", "approve");
    block.appendChild(approveBtn);
    return block;
  }
  function firstBlockerAction(root) {
    if (!root) return null;
    var groups = root.querySelectorAll(".phc-export-group");
    for (var i = 0; i < groups.length; i += 1) {
      var group = groups[i];
      if (group.classList.contains("phc-export-advisories") || (group.tagName || "").toUpperCase() === "DETAILS") {
        continue;
      }
      var buttons = group.querySelectorAll("button");
      for (var j = 0; j < buttons.length; j += 1) {
        if (!buttons[j].disabled) return buttons[j];
      }
    }
    return null;
  }
  function focusFallback(key) {
    if (!key) return null;
    if (key.indexOf("export:") === 0) {
      if (active()) return "cancel";
      var name = key.slice("export:".length);
      return name && isBlocked(name) ? "reason:" + name : "export:";
    }
    if (key === "cancel" && !active()) {
      var desired = "export:" + (requested || "");
      return requested && isBlocked(requested) ? "export:" : desired;
    }
    if (key === "check-again" && !active()) {
      if (!hbjsonBlocked()) return "export:";
      return firstBlockerAction(last && last.root) || "readiness";
    }
    return null;
  }
  function render(root, state, send) {
    last = { root: root, state: state, send: send };
    if (state.session !== session) {
      window.clearTimeout(timer); timer = null; session = state.session; revision = null;
      if (focus) focus.clear();
      focus = ui.focusKeeper(root, {
        isBusy: function () {
          return waiting("start") || waiting("cancel") || waiting("preflight") ||
            Boolean(approvals && approvals.busy());
        },
        fallback: focusFallback
      });
      Object.keys(channels).forEach(function (operation) { channels[operation].reset(); });
      channels = {};
      Object.keys(CHANNELS).forEach(function (operation) {
        channels[operation] = requests.channel(session, send, "export-" + operation, CHANNELS[operation]);
      });
      checks = null; selected = Object.create(null); touched = Object.create(null); task = null;
      message = ""; findings = []; retrieved = false;
      blockedReport = null; approvals = state.session ? requests.channel(state.session, send, "export-approve",
        "setup.invoke") : null;
      openLists = {}; requested = null; reads = {};
    }
    settle(state);
    var visible = state.ui.activeTab === "export";
    if (!visible) {
      var hiddenContext = { active: Boolean(active()), visible: false,
        preflightPending: Boolean(!checks || waiting("preflight")) };
      panel.exportSuggestions().forEach(function (entry) {
        if (!suggestionWantsHidden(entry, state)) return;
        try {
          entry.render(suggestionSlot(entry.id), state, send, hiddenContext);
        } catch (error) {
          panel.reportRenderFailure("export_suggestion:" + entry.id, error);
        }
      });
      return;
    }
    // Preflight and latest run before optional suggestions, so Export never waits behind an optional scan.
    if (revision !== state.revision && !active() && !waiting("start") && !waiting("preflight")) {
      revision = state.revision; request("preflight");
    }
    // Marked first: a host that answers at once renders again before this returns.
    if (!retrieved && !waiting("latest")) { retrieved = true; request("latest"); }
    poll();
    var terminal = task && task.outcome;
    if (terminal && terminal.code === "export.exporter_failed") fetchPart("exporter");
    var visibleContext = { active: Boolean(active()), visible: true,
      preflightPending: Boolean(!checks || waiting("preflight")) };
    panel.exportSuggestions().forEach(function (entry) {
      try {
        entry.render(suggestionSlot(entry.id), state, send, visibleContext);
      } catch (error) {
        panel.reportRenderFailure("export_suggestion:" + entry.id, error);
      }
    });
    var shownSuggestions = visibleSuggestionSlots().map(function (slot) {
      return slot.getAttribute("data-export-suggestion");
    });
    ui.memoPaint(root, "export", [session, waiting("start"), waiting("cancel"), waiting("preflight"),
      Boolean(approvals && approvals.busy()), checks, task, message, findings, requested,
      partState("exporter"), partState("report"), shownSuggestions], function () {
      if (focus) focus.preserve(function () { paint(root); });
      else paint(root);
    });
  }
  // A run found while another tab is shown holds nothing: only leaving this tab would hide its progress.
  panel.navigationGuard("export", function () {
    return panel.state.ui.activeTab === "export" && (active() || waiting("start")) ?
      "Export is running. Cancel it or wait for it to finish before changing tabs." : null;
  });
  window.addEventListener("beforeunload", function () { window.clearTimeout(timer); });
  panel.section("export", render, { pane: "export", renderWhenHidden: unsettled });
});
