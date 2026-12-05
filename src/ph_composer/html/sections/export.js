/* Export uses public preflight, native destination selection and Model-owned task handles.
   Closing this page stops polling; the host task continues and can be retrieved when reopened. The preflight
   answer names the declared exporters (`exporters`: name, label, format); each gets its own Export button beside
   Export HBJSON, and the findings that block or are about one alone are listed under its own headings. */
PhComposerUI.define("sections/export", ["panel", "request", "workspace"], function (panel, requests, ui) {
  "use strict";
  var element = ui.element;
  var sequence = 0, session = null, revision = null, last = null, seen = null, timer = null;
  var pending = {}, checks = null, selected = {}, task = null, message = "", findings = [], retrieved = false;
  var blockedReport = null;
  // Which collapsible lists the user left open, by list: "" for Worth checking, an exporter's name for its own.
  var openLists = {};
  // The exporter the last Export button asked for ("" for HBJSON), and a finished task's report as read in
  // fragments: { taskId, text, html, failed }.
  var requested = null, report = null;
  /* Approving a destination for agents is a setup command whose native Save dialog the host opens; the
     destination is kept by id for an agent holding the export grant, never shown here as a path. */
  var APPROVE = "ph_composer.locations.approve_destination", approvals = null;
  var stages = { queued: "Preparing export…", reading: "Reading Model…", translating: "Translating Model…",
    checking: "Checking export…", writing: "Writing HBJSON and report…" };
  var CHANNELS = { start: "export.start", preflight: "export.preflight", status: "export.status",
    cancel: "export.cancel", latest: "export.latest", report: "export.status" };
  // The outcomes of a run whose pair was written and whose exporter's file was not.
  var EXPORTER_FAILED = { "export.exporter_failed": true, "export.exporter_not_written": true };

  function active() { return task && !task.outcome; }
  function waiting(operation) {
    return Object.keys(pending).some(function (id) { return pending[id] === operation; });
  }
  function allowAgents() {
    if (!approvals || approvals.busy()) return;
    approvals.run(APPROVE, {});
    repaint();
  }
  function approved(outcome) {
    if (!outcome || outcome.status === "cancelled") return;
    message = outcome.status === "completed" ? "Approved " + outcome.value.label + ". An agent with export " +
      "access can now use it by its id, until you revoke it in Extensions > PH-Composer > Libraries." :
      outcome.message || "The destination was not approved.";
  }
  function request(operation, payload) {
    var id = "export:" + String(sequence += 1);
    pending[id] = operation;
    last.send(CHANNELS[operation], Object.assign({ request_id: id, session: session }, payload || {}));
  }
  function repaint() { panel.repaint(); }
  function declared() { return checks && Array.isArray(checks.exporters) ? checks.exporters : []; }
  function exporterNamed(name) {
    return declared().filter(function (exporter) { return exporter.name === name; })[0] || null;
  }
  function labelOf(name) { var exporter = exporterNamed(name); return exporter ? exporter.label : name; }
  // A finding that blocks a declared exporter, and not the HBJSON, is listed under that exporter alone.
  function blocksExporter(finding) {
    return !finding.blocks_export && (finding.blocks || []).some(function (name) { return exporterNamed(name); });
  }
  function blockersFor(name) {
    return checks ? checks.findings.filter(function (finding) {
      return !finding.blocks_export && (finding.blocks || []).indexOf(name) >= 0;
    }) : [];
  }
  // The warnings about one exporter's file alone, which block nothing.
  function warningsFor(name) {
    return checks ? checks.findings.filter(function (finding) {
      return !finding.blocks_export && !blocksExporter(finding) && (finding.exporters || []).indexOf(name) >= 0;
    }) : [];
  }
  function hbjsonBlocked() {
    return !checks || checks.findings.some(function (finding) { return finding.blocks_export; });
  }
  // `name`, a declared exporter's, also writes its file beside the pair; none exports the HBJSON alone.
  function choose(name) {
    if (active() || waiting("start") || waiting("preflight") || hbjsonBlocked() ||
        (name && blockersFor(name).length)) return;
    message = ""; findings = []; requested = name || "";
    var payload = { repairs: Object.keys(selected).filter(function (id) { return selected[id]; }) };
    if (name) payload.exporter = name;
    request("start", payload);
    repaint();
  }
  function cancel() {
    if (!active() || !task.cancellable || waiting("cancel")) return;
    request("cancel", { task_id: task.task_id });
    repaint();
  }
  /* A finished run's report, read once in fragments through the same status read an agent uses, so the tab can
     show it and Copy details can copy from it within the click. A run that kept none, or a refused read, leaves
     the tab without it. */
  function readReport(cursor) {
    var payload = { task_id: task.task_id, part: "report" };
    if (cursor) payload.cursor = cursor;
    request("report", payload);
  }
  function fetchReport() {
    var terminal = task && task.outcome;
    if (!terminal || waiting("report") || (report && report.taskId === task.task_id)) return;
    if (terminal.value && terminal.value.report_html) return;
    if (!(task.diagnostics && task.diagnostics.report)) return;
    report = { taskId: task.task_id, text: "", html: null, failed: false };
    readReport(null);
  }
  // The largest report the tab reads; a larger one stays in the file the run wrote.
  var REPORT_LIMIT = 4 * 1024 * 1024;
  function reportRead(outcome) {
    if (!report || !task || report.taskId !== task.task_id) return;
    var value = outcome.status === "completed" ? outcome.value : null, fragment = value && value.fragment;
    if (!fragment || typeof fragment.text !== "string" || !(fragment.total_bytes <= REPORT_LIMIT)) {
      report.failed = true; report.text = ""; return;
    }
    report.text += fragment.text;
    if (value.next_cursor) { readReport(value.next_cursor); return; }
    try { report.html = JSON.parse(report.text); } catch (error) { report.html = null; }
    if (typeof report.html !== "string") { report.html = null; report.failed = true; }
    report.text = "";
  }
  function poll() {
    if (timer || !active() || waiting("status") || waiting("cancel")) return;
    var current = session;
    timer = window.setTimeout(function () {
      timer = null;
      if (current === session && active()) request("status", { task_id: task.task_id });
    }, 200);
  }
  function accept(result) {
    if (!result || result === seen || result.session !== session) return;
    seen = result;
    var operation = pending[result.request_id];
    if (!operation) return;
    delete pending[result.request_id];
    var outcome = result.outcome || {};
    if (operation === "report") { reportRead(outcome); return; }
    if (operation === "preflight") {
      checks = outcome.status === "completed" ? outcome.value : {
        failed: true, findings: [{ message: outcome.message, blocks_export: true }], repairs: [] };
      checks.repairs.forEach(function (repair) {
        if (!Object.prototype.hasOwnProperty.call(selected, repair.id)) selected[repair.id] = repair.checked === true;
      });
      if (outcome.status !== "completed") { message = outcome.message; findings = outcome.findings || []; }
    } else if (outcome.status === "completed") {
      var next = outcome.value;
      if (!(task && task.outcome && next && next.task_id === task.task_id && !next.outcome)) task = next;
      if (operation !== "latest") { message = ""; findings = []; }
    } else {
      message = outcome.message || "The export request could not complete.";
      findings = outcome.findings || [];
      if (operation === "status") task = null;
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
    block.appendChild(element(collapsible ? "summary" : "h2", "", collapsible ?
      title + " · " + counted(rows.length, "finding") : title));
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
      if (locate) row.appendChild(ui.button(locate.capped ? "Locate first " + LOCATE_LIMIT :
        count > 1 ? "Locate all" : "Locate", function () {
        last.send("view.invoke", { request_id: "export-locate:" + String(sequence += 1), session: session,
          name: locate.name, params: locate.params });
      }));
      // The finding's code goes with the navigation, so the tab can open where that finding is fixed.
      if (tab) row.appendChild(ui.button("Open " + tab.label, function () {
        panel.navigate(tab.tab, { code: group.findings[0].code });
      }));
      list.appendChild(row);
    });
    block.appendChild(list);
    return block;
  }
  // A finding about an exporter's file alone (`exporters`) is not about the HBJSON export.
  function aboutHbjson(finding) { return !finding.exporters; }
  function things(count) { return count + (count === 1 ? " thing" : " things"); }
  /* The export buttons, centred under the readiness line or the list attached to it: Export HBJSON first and
     primary, then one per declared exporter, with the reason mark beside one its own findings block. While a
     run is going, Cancel export takes their place. */
  function actionsRow() {
    var row = element("div", "phc-export-actions");
    if (active()) {
      row.appendChild(ui.button(waiting("cancel") ? "Cancelling…" : "Cancel export", cancel,
        !task.cancellable || waiting("cancel")));
      return row;
    }
    var busy = Boolean(waiting("start") || waiting("preflight")), blocked = hbjsonBlocked();
    var label = function (name, text) {
      return waiting("start") && requested === name ? "Choosing destination…" : text;
    };
    var hbjson = ui.button(label("", "Export HBJSON…"), function () { choose(""); }, busy || blocked);
    hbjson.className = "primary";
    row.appendChild(hbjson);
    declared().forEach(function (exporter) {
      var blockers = blocked ? [] : grouped(blockersFor(exporter.name));
      row.appendChild(ui.button(label(exporter.name, "Export " + exporter.label + "…"), function () {
        choose(exporter.name);
      }, busy || blocked || blockers.length > 0));
      if (blockers.length) {
        row.appendChild(ui.reasonButton("Export " + exporter.label, "Finish the " + things(blockers.length) +
          " under Before exporting " + exporter.label + ". Export HBJSON is not affected."));
      }
    });
    return row;
  }
  /* A run whose pair was written and whose exporter's file was not: the host's sentence, and for a failed
     conversion Copy details, which copies the sentence and the report's section for that exporter (its stage,
     subject and detail), also shown here under Details. */
  function failureBlock(terminal) {
    var block = element("div", "phc-export-failure"), body = element("div", "phc-export-failure-body");
    block.setAttribute("role", "alert");
    block.appendChild(ui.glyph("alert"));
    body.appendChild(element("p", "", terminal.message));
    var exporter = terminal.value && terminal.value.exporter;
    if (exporter && terminal.code === "export.exporter_failed") {
      // Until the report is read the detail is not on the page, and a copy must happen within the click.
      var reading = Boolean(report && report.taskId === task.task_id && !report.html && !report.failed);
      var detail = reportSection(labelOf(exporter.name)) || failureFacts(exporter);
      var text = terminal.message + (detail ? "\n\n" + detail : "");
      var copy = ui.button("", function () { copyDetails(text, labelOf(exporter.name)); }, reading);
      copy.appendChild(ui.glyph("duplicate"));
      copy.appendChild(element("span", "", reading ? "Reading details…" : "Copy details"));
      var actions = element("div", "phc-export-failure-actions");
      actions.appendChild(copy);
      body.appendChild(actions);
      if (detail && !reading) {
        var key = "failure:" + task.task_id, more = element("details", "phc-export-failure-detail");
        more.open = Boolean(openLists[key]);
        more.addEventListener("toggle", function () { if (more.isConnected) openLists[key] = more.open; });
        more.appendChild(element("summary", "", "Details"));
        more.appendChild(element("pre", "", detail));
        body.appendChild(more);
      }
    }
    block.appendChild(body);
    return block;
  }
  // What the outcome itself says of a failure, for a report that could not be read: its stage and subject.
  function failureFacts(exporter) {
    var lines = [];
    if (exporter.stage) lines.push("Stage: " + exporter.stage);
    if (exporter.subject) lines.push("Subject: " + exporter.subject.kind + " " + exporter.subject.name);
    return lines.join("\n") || null;
  }
  /* The report's section titled `title` as plain text: its paragraphs, its table rows as "Item: Value" and its
     preformatted detail. The report is parsed, never run: DOMParser builds an inert document. */
  function reportSection(title) {
    var html = report && task && report.taskId === task.task_id ? report.html : null;
    if (!html || !window.DOMParser) return null;
    var parsed = new window.DOMParser().parseFromString(html, "text/html");
    var section = Array.prototype.filter.call(parsed.querySelectorAll("section"), function (node) {
      var heading = node.querySelector("h2");
      return heading && heading.textContent.trim() === title;
    })[0];
    if (!section) return null;
    var lines = [];
    Array.prototype.forEach.call(section.children, function (node) {
      var tag = node.tagName.toLowerCase();
      if (tag === "h2") return;
      if (tag === "table") {
        Array.prototype.forEach.call(node.querySelectorAll("tr"), function (row) {
          var cells = Array.prototype.map.call(row.querySelectorAll("td"), function (cell) {
            return cell.textContent.trim();
          });
          if (cells.length) lines.push(cells.join(": "));
        });
      } else if (tag === "pre") {
        lines.push(node.textContent.replace(/\s+$/, ""));
      } else {
        lines.push(node.textContent.trim());
      }
    });
    return lines.filter(Boolean).join("\n") || null;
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
      return " Export " + exporter.label + " also converts that HBJSON to a " + exporter.format + " file.";
    }).join("");
    root.replaceChildren(header.root, element("p", "", intro));
    if (active()) root.appendChild(status);
    if (!checks) root.appendChild(element("p", "phc-export-readiness", "Checking the Model…"));
    var blockedExporters = checks && !blocking.length ? declared().filter(function (exporter) {
      return blockersFor(exporter.name).length > 0;
    }) : [];
    if (checks) {
      var causes = grouped(blocking).length;
      var exporterCauses = blockedExporters.map(function (exporter) {
        return things(grouped(blockersFor(exporter.name)).length) + " before exporting " + exporter.label;
      });
      var ready = element("p", "phc-export-readiness" + (causes || exporterCauses.length ? " is-blocked" : ""),
        checks.failed ? "The Model could not be checked." : causes ? "Finish " + things(causes) + " before exporting." :
          exporterCauses.length ? "Ready to export HBJSON. Finish " + exporterCauses.join(" and ") + "." :
            "Ready to export.");
      if (!active()) root.appendChild(ready);
      checks.repairs.forEach(function (repair) {
        var label = element("label", "phc-export-repair"), input = element("input");
        input.type = "checkbox"; input.checked = Boolean(selected[repair.id]);
        input.disabled = Boolean(active() || waiting("start"));
        input.addEventListener("change", function () { selected[repair.id] = input.checked; });
        label.appendChild(input); label.appendChild(element("span", "", repair.label)); root.appendChild(label);
      });
      // Listed whenever the line above counts them, whether or not an earlier export is still on the page.
      if (!active()) {
        if (blocking.length) root.appendChild(findingList("Before exporting", blocking));
        blockedExporters.forEach(function (exporter) {
          root.appendChild(findingList("Before exporting " + exporter.label, blockersFor(exporter.name)));
        });
      }
    }
    root.appendChild(actionsRow());
    if (checks && !active()) {
      // With the HBJSON blocked, what blocks an exporter as well is listed after the HBJSON's own blockers.
      if (blocking.length) {
        declared().forEach(function (exporter) {
          var rows = blockersFor(exporter.name);
          if (rows.length) root.appendChild(findingList("Before exporting " + exporter.label, rows));
        });
      }
      if (advisory.length) root.appendChild(findingList("Worth checking", advisory,
        grouped(advisory).length > 5 ? "" : null));
      declared().forEach(function (exporter) {
        var rows = warningsFor(exporter.name);
        if (rows.length) root.appendChild(findingList("Worth checking for " + exporter.label, rows, exporter.name));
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
    // The last run's report: a blocked run's travels in its outcome, since it wrote nothing; a finished run's is
    // read once in fragments. It is built once per report, so a repaint keeps it open or shut as the user left it.
    var html = terminal && (terminal.value && terminal.value.report_html ||
      (report && report.taskId === task.task_id && report.html));
    if (html) {
      if (!blockedReport || blockedReport.html !== html) {
        var details = element("details", "phc-export-blocked-report"), frame = element("iframe");
        details.appendChild(element("summary", "", "Last export report"));
        frame.setAttribute("sandbox", "");
        frame.setAttribute("title", "Last export report");
        frame.srcdoc = html;
        details.appendChild(frame);
        blockedReport = { html: html, node: details };
      }
      history.appendChild(blockedReport.node);
    }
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
  // The running stage; converting names the exporter the run converts to when this page asked for it.
  function runningText() {
    if (task.stage === "converting") {
      var exporter = requested ? exporterNamed(requested) : null;
      return exporter ? "Converting to " + exporter.label + "…" : "Converting…";
    }
    return stages[task.stage] || "Export running…";
  }
  /* An agent exports only to a destination the user approved; this is where the user approves one. */
  function agentsBlock() {
    var block = element("section", "phc-export-agents"), busy = !approvals || approvals.busy();
    block.setAttribute("aria-label", "Exports by agents");
    block.appendChild(element("p", "muted", "An agent with export access writes only to a destination you " +
      "approve. Approved destinations are listed, renamed and revoked in Extensions > PH-Composer > Libraries."));
    block.appendChild(ui.button(busy && approvals ? "Waiting for approval…" : "Allow agents to export here…",
      allowAgents, busy));
    return block;
  }
  function render(root, state, send) {
    last = { root: root, state: state, send: send };
    if (state.session !== session) {
      window.clearTimeout(timer); timer = null; session = state.session; revision = null; seen = null;
      pending = {}; checks = null; selected = {}; task = null; message = ""; findings = []; retrieved = false;
      blockedReport = null; approvals = state.session ? requests.channel(state.session, send, "export-approve",
        "setup.invoke") : null;
      openLists = {}; requested = null; report = null;
    }
    accept(state.ui.exportResult);
    if (approvals) approved(approvals.consume(state));
    if (state.ui.activeTab === "export") {
      if (revision !== state.revision && !active() && !waiting("start") && !waiting("preflight")) {
        revision = state.revision; request("preflight");
      }
      if (!retrieved) { retrieved = true; request("latest"); }
    }
    poll();
    fetchReport();
    ui.memoPaint(root, "export", [session, Boolean(waiting("start")), Boolean(waiting("cancel")),
      Boolean(approvals && approvals.busy()), checks, task, message, findings, requested,
      report && report.html, Boolean(report && report.failed)], function () { paint(root); });
  }
  panel.navigationGuard("export", function () {
    return active() || waiting("start") ?
      "Export is running. Cancel it or wait for it to finish before changing tabs." : null;
  });
  window.addEventListener("beforeunload", function () { window.clearTimeout(timer); });
  panel.section("export", render, { pane: "export" });
});
