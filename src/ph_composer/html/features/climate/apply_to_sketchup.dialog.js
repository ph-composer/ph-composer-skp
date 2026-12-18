/* Apply Site to SketchUp: previews SketchUp's current geolocation and shadow north angle beside the PH-Composer
   site and true north, then writes both through `ph_composer.climate.site.apply_to_sketchup` as one Undo step.
   Undo and Redo restore ShadowInfo alongside GeoReference. SketchUp's city, country and elevation stay unchanged. */
PhComposerUI.define("features/climate/apply_to_sketchup.dialog", ["workspace", "record_form", "request", "unit_numbers",
  "unit_preferences", "features/climate/shared"],
function (ui, RecordForm, requests, numbers, preferences, shared) {
  "use strict";
  var PREVIEW = shared.PREFIX + "site.apply_to_sketchup_preview";
  var APPLY = shared.PREFIX + "site.apply_to_sketchup";
  var LOADING = "Reading SketchUp's current location and north angle…";
  var MATCHES = "SketchUp's location and true north already match this site.";
  var NOTE = "Updates SketchUp's Model Info geolocation and shadow north angle in one Undo step. Undo restores the " +
    "previous values. SketchUp's city, country and elevation are left unchanged.";

  function numberFormat() { return numbers.normalizeNumberFormat(preferences.current().numberFormat); }
  function angleText(angle) {
    var value = Number(angle);
    if (!Number.isFinite(value)) return "Not set";
    var clean = Math.abs(value) < 1e-9 ? 0 : Number(value.toFixed(6));
    return String(clean).replace(".", numberFormat().decimal);
  }
  function coordinateText(value, positive, negative) {
    if (value === null || value === undefined) return "Not set";
    return Math.abs(value).toFixed(6).replace(".", numberFormat().decimal) + "° " + (value < 0 ? negative : positive);
  }
  function northText(trueNorth, shadowNorth) {
    if (trueNorth === null || trueNorth === undefined) return "Not set";
    var suffix = shadowNorth === null || shadowNorth === undefined ? "" :
      " (SketchUp " + angleText(shadowNorth) + "°)";
    return angleText(trueNorth) + "° from +Y" + suffix;
  }
  function offsetText(value) {
    if (value === null || value === undefined) return "Not set";
    return "UTC " + shared.hours(value);
  }

  function ApplyToSketchup(session, send, closed, revision, onApplied) {
    var self = this;
    RecordForm.call(this, session, send, { title: "Apply site to SketchUp", action: APPLY,
      label: "climate_apply_sketchup", submitLabel: "Apply to SketchUp", pendingText: "Applying to SketchUp…",
      failureText: "SketchUp's settings were not updated.", className: "climate-apply-sketchup",
      changed: function () { self.dispose(); closed(); } });
    this.onApplied = onApplied;
    this.previewChannel = requests.channel(session, send, "climate_sketchup_sync_preview", "query.invoke");
    this.revision = revision === undefined ? null : revision;
    this.previewRevision = null;
    this.preview = null;
    this.previewFailure = null;
    this.scroll = ui.element("div", "climate-apply-compare-scroll");
    this.form.appendChild(this.scroll);
    this.note = ui.element("p", "climate-dialog-note");
    this.note.setAttribute("role", "status");
    this.form.appendChild(this.note);
    this.finish();
    document.body.appendChild(this.root);
    this.show();
    this.fetchPreview();
    this.cancel.focus();
  }
  RecordForm.extend(ApplyToSketchup);

  ApplyToSketchup.prototype.fetchPreview = function () {
    this.previewChannel.reset();
    this.previewRevision = this.revision;
    this.preview = null;
    this.previewFailure = null;
    this.paint();
    this.previewChannel.run(PREVIEW, {});
  };

  ApplyToSketchup.prototype.paintTable = function () {
    if (!this.preview) { this.scroll.replaceChildren(); return; }
    var current = this.preview.current, proposed = this.preview.proposed;
    var table = ui.element("table", "phc-table climate-apply-compare");
    var head = ui.element("thead"), headRow = ui.element("tr");
    ["Setting", "SketchUp now", "After apply"].forEach(function (label) {
      headRow.appendChild(ui.element("th", "", label));
    });
    head.appendChild(headRow);
    table.appendChild(head);
    var body = ui.element("tbody");
    var rows = [
      ["Geolocation", current.geolocated ? "Geolocated" : "Not geolocated (template)", "Geolocated (Manual)"],
      ["Latitude", coordinateText(current.latitude_deg, "N", "S"), coordinateText(proposed.latitude_deg, "N", "S")],
      ["Longitude", coordinateText(current.longitude_deg, "E", "W"), coordinateText(proposed.longitude_deg, "E", "W")],
      ["True north", northText(current.true_north_deg, current.shadow_north_angle_deg),
        northText(proposed.true_north_deg, proposed.shadow_north_angle_deg)],
      ["Time zone offset", offsetText(current.hours_from_utc),
        proposed.tz_offset_written ? offsetText(proposed.hours_from_utc) : "Unchanged (not set in PH-Composer)"]
    ];
    rows.forEach(function (cells) {
      var tr = ui.element("tr");
      tr.appendChild(ui.element("th", "", cells[0]));
      tr.appendChild(ui.element("td", "", cells[1]));
      tr.appendChild(ui.element("td", "", cells[2]));
      body.appendChild(tr);
    });
    table.appendChild(body);
    this.scroll.replaceChildren(table);
  };

  ApplyToSketchup.prototype.paint = function () {
    var busy = this.busy(), loading = this.previewChannel.busy();
    this.paintTable();
    if (this.previewFailure) {
      this.note.textContent = this.previewFailure;
      this.submitButton.disabled = true;
      return;
    }
    if (loading || !this.preview) {
      this.note.textContent = LOADING;
      this.submitButton.disabled = true;
      return;
    }
    this.note.textContent = this.preview.changed ? NOTE : MATCHES;
    this.submitButton.disabled = busy || !this.preview.changed || this.previewRevision !== this.revision;
  };

  ApplyToSketchup.prototype.submit = function () {
    if (this.busy() || this.previewChannel.busy() || !this.preview || !this.preview.changed ||
      this.previewRevision !== this.revision) return;
    if (this.run({})) this.paint();
  };

  ApplyToSketchup.prototype.consume = function (state) {
    var revision = state && state.revision;
    if (revision !== undefined && revision !== null && this.revision !== null && revision !== this.revision) {
      this.revision = revision;
      if (!this.busy()) this.fetchPreview();
    } else if (this.revision === null && revision !== undefined && revision !== null) {
      this.revision = revision;
      if (this.previewRevision === null) this.previewRevision = revision;
    }
    var read = this.previewChannel.consume(state);
    if (read && this.previewRevision === this.revision) {
      if (read.status === "completed") {
        this.preview = read.value;
        this.previewFailure = null;
      } else {
        this.preview = null;
        this.previewFailure = read.message || "Could not read SketchUp's current location.";
      }
      this.paint();
    }
    var outcome = this.settle(state);
    if (!outcome) return;
    if (outcome.status === "completed") {
      if (this.onApplied) this.onApplied(outcome);
      this.hide();
      return;
    }
    if (outcome.code === "revision.stale") this.fetchPreview();
    this.paint();
  };

  ApplyToSketchup.prototype.dispose = function () {
    this.withdraw();
    this.previewChannel.reset();
    if (this.root.parentNode) this.root.parentNode.removeChild(this.root);
  };

  return { open: function (session, send, closed, revision, onApplied) {
    return new ApplyToSketchup(session, send, closed, revision, onApplied);
  } };
});
