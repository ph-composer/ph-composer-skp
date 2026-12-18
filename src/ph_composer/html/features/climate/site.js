/* Site location and true north can be set independently. Only the location opens a dialog. */
PhComposerUI.define("features/climate/site", ["workspace", "record_form", "unit_numbers", "unit_preferences",
  "features/climate/shared"], function (ui, RecordForm, numbers, preferences, shared) {
  "use strict";
  var NOT_SET = "Not set";

  function numberFormat() { return numbers.normalizeNumberFormat(preferences.current().numberFormat); }
  function angleText(angle) { return String(angle).replace(".", numberFormat().decimal); }

  function TrueNorthForm(session, send, changed) {
    var self = this;
    RecordForm.call(this, session, send, { dialog: false, title: "True north", label: "climate_true_north",
      action: shared.PREFIX + "site.true_north.update", submitLabel: "Save", pendingText: "Saving true north…",
      failureText: "The true north angle was not saved.", changed: changed });
    this.root.classList.add("climate-north-form");
    this.angle = ui.element("input");
    this.angle.type = "text";
    this.angle.setAttribute("inputmode", "decimal");
    this.angle.setAttribute("autocomplete", "off");
    this.angle.setAttribute("aria-label", "Angle from world green axis (°)");
    this.angle.addEventListener("input", function () {
      self.error.textContent = "";
      self.paint();
    });
    var label = ui.element("label", "climate-field");
    label.appendChild(ui.element("span", "climate-field-label", "Angle from world green axis (°)"));
    label.appendChild(this.angle);
    this.form.appendChild(ui.element("p", "climate-dialog-note", "Viewed from above, enter a positive angle " +
      "counterclockwise from world +Y. Enter −180° to 180°. For a north arrow 25° west of green, enter 25."));
    this.form.appendChild(label);
    this.finish();
  }
  RecordForm.extend(TrueNorthForm);

  TrueNorthForm.prototype.open = function (angle) {
    this.expected = angle;
    this.angle.value = angleText(angle);
    this.paint();
    this.show();
    this.angle.focus();
  };

  TrueNorthForm.prototype.read = function () {
    var value = this.angle.value.trim().replace(/−/g, "-");
    var parsed = numbers.parseRegionalNumber(value, numberFormat());
    return parsed.ok && parsed.value >= -180 && parsed.value <= 180 ? parsed.value : null;
  };

  TrueNorthForm.prototype.paint = function () {
    var angle = this.read();
    this.angle.readOnly = this.busy();
    this.submitButton.disabled = this.busy() || angle === null || angle === this.expected;
  };

  TrueNorthForm.prototype.submit = function () {
    var angle = this.read();
    if (angle === null || angle === this.expected) return;
    this.run({ true_north_deg: angle, expected_true_north_deg: this.expected });
    this.paint();
  };

  TrueNorthForm.prototype.consume = function (state, current) {
    var outcome = this.settle(state);
    if (!outcome) return;
    if (outcome.status === "completed") this.hide();
    if (outcome.code === "target.changed" && current !== null) {
      this.expected = current;
      this.angle.value = angleText(current);
    }
    this.paint();
  };

  function Pane(session, send, openSetLocation, openApplyToSketchup) {
    var self = this;
    this.root = ui.element("section", "climate-pane climate-site");
    this.open = openSetLocation;
    this.openApply = openApplyToSketchup;
    this.location = ui.element("div");
    this.north = ui.element("div", "climate-north-summary");
    this.north.hidden = true;
    this.north.appendChild(ui.element("h2", "", "True north"));
    this.angle = ui.element("p", "climate-dialog-note");
    this.north.appendChild(this.angle);
    this.edit = ui.button("Edit True North", function () {
      self.north.hidden = true;
      self.northForm.open(self.currentAngle);
    });
    this.north.appendChild(this.edit);
    this.northForm = new TrueNorthForm(session, send, function () {
      self.north.hidden = self.currentAngle === null;
      if (!self.north.hidden) self.edit.focus();
    });
    this.sync = ui.element("div", "climate-sketchup-sync");
    this.sync.appendChild(ui.element("h2", "", "SketchUp shadows"));
    this.sync.appendChild(ui.element("p", "climate-dialog-note",
      "SketchUp uses its own location and north angle for shadows. Writing them here updates SketchUp's Model " +
      "Info and shadows as one Undo step."));
    this.syncActions = ui.element("div", "climate-sync-actions");
    this.applyButton = ui.button("Apply to SketchUp…", function () {
      if (self.openApply) self.openApply();
    });
    this.syncReason = ui.reasonButton("Apply to SketchUp…", "Set the site location first.");
    this.syncActions.appendChild(this.applyButton);
    this.syncActions.appendChild(this.syncReason);
    this.sync.appendChild(this.syncActions);
    this.root.appendChild(this.location);
    this.root.appendChild(this.north);
    this.root.appendChild(this.northForm.root);
    this.root.appendChild(this.sync);
  }

  Pane.prototype.render = function (state, site) {
    this.currentAngle = site ? site.true_north_deg || 0 : null;
    this.northForm.consume(state, this.currentAngle);
    this.north.hidden = this.currentAngle === null || !this.northForm.root.hidden;
    this.angle.textContent = this.currentAngle === null ? "" :
      angleText(this.currentAngle) + "° from world green axis (+Y)";
    var ready = Boolean(site && site.state === "set");
    this.sync.hidden = !site;
    this.applyButton.disabled = !ready;
    this.syncReason.hidden = ready;
    // A true north write does not replace the location pane or move its focus.
    var key = site ? JSON.stringify([site.state, shared.SITE_FIELDS.map(function (field) { return site[field]; })]) +
      preferences.current().unitSystem : "";
    if (key === this.painted) return;
    this.painted = key;
    if (!site) { this.location.replaceChildren(); return; }
    if (site.state !== "set") this.empty(); else this.facts(site);
  };

  Pane.prototype.empty = function () {
    var box = ui.element("div", "climate-empty"), list = ui.element("ul");
    box.appendChild(ui.element("h2", "", "The site location is not set"));
    box.appendChild(ui.element("p", "", "The site is where the building is. It is separate from the climate " +
      "station, which may be some distance away."));
    ["Type the latitude, longitude and elevation in Set Location.",
      "Read from SketchUp Geolocation fills latitude and longitude without writing back to SketchUp.",
      "The station check measures distance and elevation from the site."].forEach(function (line) {
      list.appendChild(ui.element("li", "", line));
    });
    box.appendChild(list);
    var set = ui.button("Set Location…", this.open);
    set.className = "primary";
    box.appendChild(set);
    this.location.replaceChildren(box);
  };

  Pane.prototype.facts = function (site) {
    var list = ui.element("dl", "climate-facts");
    function row(term, value) {
      list.appendChild(ui.element("dt", "", term));
      list.appendChild(ui.element("dd", value === null ? "is-unset" : "", value === null ? NOT_SET : value));
    }
    row("Latitude", site.latitude_deg.toFixed(3) + "°");
    row("Longitude", site.longitude_deg.toFixed(3) + "°");
    row("Elevation", shared.formatted(site.elevation_m, shared.ELEVATION));
    row("Climate zone", site.climate_zone_label);
    row("Hours from UTC", shared.hours(site.hours_from_utc));
    this.location.replaceChildren(ui.element("h2", "", "Site location"), list);
  };

  Pane.prototype.dispose = function () { this.northForm.withdraw(); };
  Pane.prototype.editReason = function () {
    if (this.northForm.root.hidden) return null;
    return this.northForm.busy() ? "Wait for true north to save." : "Save or cancel the true north edit first.";
  };

  return Pane;
});
