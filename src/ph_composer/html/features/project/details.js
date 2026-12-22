/* The Project details card on the Climate tab, beside Site location: the project's name, the building's name,
   address and year of construction, and the client, owner and designer with their contact details, Owner = Client
   and the designer's license number (features/project/details.rb). The pane shows what is
   entered; one dialog edits them all and saves the changed fields as one `details.update`, one Undo step, each
   guarded by the value it showed. A save refused because the details changed meanwhile keeps what was typed and
   takes the Model's value for every field left alone. The values are names and addresses: no notice and no card
   chip repeats them, and the card shows only the project's name, or the building's. */
PhComposerUI.define("features/project/details", ["workspace", "record_form", "snapshot", "source_cards"],
function (ui, RecordForm, snapshot, SourceCards) {
  "use strict";
  var DETAILS = "ph_composer.project.details", UPDATE = DETAILS + ".update";
  // The page whose sidebar the card joins (features/climate/section.js).
  var PAGE = "climate";
  // features/project/details.rb sets the same limit; tests/js/js_parity_test.js compares the parties and it.
  var MAX_LENGTH = 200;
  var ADDRESS = ["name", "street", "city", "post_code"], CONTACT = ADDRESS.concat(["telephone", "email"]);
  var LABELS = { name: "Name", street: "Street", city: "City", post_code: "Postal code", telephone: "Telephone",
    email: "Email", year_constructed: "Year of construction", is_client: "Owner = Client",
    license_number: "License number" };
  // The fields that take a whole row of the dialog; the others sit two to a row.
  var WIDE = { name: true, street: true, is_client: true };
  var PARTIES = [{ id: "project", title: "Project", fields: ["name"],
    note: "METr's project name. WUFI-Passive has none." },
    { id: "building", title: "Building", fields: ADDRESS.concat(["year_constructed"]) },
    { id: "client", title: "Client", fields: CONTACT },
    { id: "owner", title: "Owner", fields: ADDRESS.concat(["is_client"]) },
    { id: "designer", title: "Designer", fields: CONTACT.concat(["license_number"]),
      note: "The responsible person in METr and WUFI-Passive." }];
  // The two fields that are not text: a four-digit year, and a box that is true when ticked and null otherwise.
  var YEAR = "building_year_constructed", OWNER_IS_CLIENT = "owner_is_client";
  var LEAVES = "These are people's names and addresses. They are saved in this SketchUp file and leave with every " +
    "export: the HBJSON and any METr or WUFI-Passive file made from it, though WUFI-Passive has no project name.";
  var STAYS = "The Export report lists the fields written and shows no value, but its file embeds a copy of the " +
    "HBJSON. The log, support reports and feedback never hold them. An agent you connect through Agent Access can " +
    "read them.";
  var KEPT = " What you typed is kept. Check it, then save again.";

  function key(party, field) { return party.id + "_" + field; }
  function eachField(visit) {
    PARTIES.forEach(function (party) {
      party.fields.forEach(function (field) { visit(key(party, field), party, field); });
    });
  }

  /* `current()` answers the details as last painted, for a save refused as stale; `closed()` runs when the dialog
     closes, whichever way. */
  function DetailsForm(session, send, details, current, closed) {
    var self = this;
    RecordForm.call(this, session, send, { title: "Project details", action: UPDATE, label: "project_details",
      submitLabel: "Save", pendingText: "Saving project details…", failureText: "The project details were not saved.",
      className: "project-details-dialog", changed: function () { self.dispose(); closed(); } });
    this.current = current;
    this.inputs = {};
    // The Model revision a refusal reported, until the form has taken the Model's values from it.
    this.outrun = null;
    this.form.appendChild(ui.element("p", "project-details-note", LEAVES));
    var body = ui.element("div", "project-details-parties");
    PARTIES.forEach(function (party) { body.appendChild(self.group(party)); });
    this.form.appendChild(body);
    this.finish();
    this.expected = {};
    eachField(function (name) {
      self.expected[name] = details[name];
      self.showValue(name, details[name]);
    });
    this.paint();
    document.body.appendChild(this.root);
    this.show();
    this.inputs.project_name.focus();
  }
  RecordForm.extend(DetailsForm);

  DetailsForm.prototype.group = function (party) {
    var self = this, group = ui.element("fieldset", "project-details-party");
    group.appendChild(ui.element("legend", "", party.title));
    party.fields.forEach(function (field) {
      var name = key(party, field), input = ui.element("input");
      var label = ui.element("label", WIDE[field] ? "project-details-wide" : "", LABELS[field]);
      if (name === OWNER_IS_CLIENT) {
        input.type = "checkbox";
        label.className += " project-details-check";
      } else if (name === YEAR) {
        input.type = "number";
        input.min = "1000"; input.max = "9999"; input.step = "1";
      } else {
        input.type = "text";
        input.maxLength = MAX_LENGTH;
        input.setAttribute("spellcheck", "false");
      }
      input.setAttribute("autocomplete", "off");
      input.setAttribute("aria-label", name === OWNER_IS_CLIENT ? LABELS[field] :
        party.title + " " + LABELS[field].toLowerCase());
      input.addEventListener(input.type === "checkbox" ? "change" : "input", function () { self.paint(); });
      if (input.type === "checkbox") label.insertBefore(input, label.firstChild);
      else label.appendChild(input);
      group.appendChild(label);
      self.inputs[key(party, field)] = input;
    });
    if (party.note) group.appendChild(ui.element("p", "project-details-note", party.note));
    return group;
  };
  /* Puts a stored value in its input. */
  DetailsForm.prototype.showValue = function (name, value) {
    if (name === OWNER_IS_CLIENT) this.inputs[name].checked = value === true;
    else this.inputs[name].value = value === null || value === undefined ? "" : String(value);
  };
  /* What the field holds as a value: the value it was guarded by while its input is untouched, else the text trimmed,
     null when empty; the year as a number, or undefined while it is not a four-digit year; the box true or null. */
  DetailsForm.prototype.typed = function (name) {
    var input = this.inputs[name];
    if (name === OWNER_IS_CLIENT) return input.checked ? true : null;
    // A number field reads empty while it holds text that is not a number, so that is checked first.
    if (name === YEAR && input.validity.badInput) return undefined;
    var text = input.value, expected = this.expected[name];
    if (text === (expected === null || expected === undefined ? "" : String(expected))) return expected;
    if (name !== YEAR) return text.trim() || null;
    var year = /^\d{4}$/.test(text.trim()) ? Number(text.trim()) : NaN;
    if (text.trim() === "") return null;
    return year >= 1000 && year <= 9999 ? year : undefined;
  };
  /* The fields that differ from the ones the form is guarded by, as `details.update` takes them. */
  DetailsForm.prototype.changes = function () {
    var self = this, values = {}, expected = {};
    eachField(function (name) {
      if (self.typed(name) === self.expected[name]) return;
      values[name] = self.typed(name);
      expected[name] = self.expected[name];
    });
    return { values: values, expected_values: expected };
  };
  /* Whether every changed field holds a value `details.update` takes: false while the year is not a year. */
  function savable(changes) {
    var names = Object.keys(changes.values);
    return names.length > 0 && names.every(function (name) { return changes.values[name] !== undefined; });
  }
  DetailsForm.prototype.paint = function () {
    var self = this, busy = this.busy();
    eachField(function (name) {
      if (name === OWNER_IS_CLIENT) self.inputs[name].disabled = busy;
      else self.inputs[name].readOnly = busy;
    });
    this.submitButton.disabled = busy || !savable(this.changes());
  };
  DetailsForm.prototype.submit = function () {
    var changes = this.changes();
    if (this.busy() || !savable(changes)) return;
    if (this.run(changes)) this.paint();
  };
  DetailsForm.prototype.consume = function (state) {
    var outcome = this.settle(state);
    if (outcome && outcome.status === "completed") { this.hide(); return; }
    if (outcome && (outcome.code === "target.changed" || outcome.code === "revision.stale")) {
      this.outrun = typeof outcome.revision === "number" ? outcome.revision : -Infinity;
      this.error.textContent += KEPT;
    }
    // Once, from the first paint of the Model the refusal saw, which may come after it. A later change still refuses.
    if (this.outrun !== null && !this.busy() && !(state.revision < this.outrun)) {
      this.outrun = null;
      this.follow();
    }
    if (outcome) this.paint();
  };
  /* Another change reached the Model first, and the user has been told: the next save is guarded by what the Model
     holds now. */
  DetailsForm.prototype.follow = function () {
    var self = this, current = this.current();
    if (!current) return;
    eachField(function (name) {
      if (self.typed(name) === self.expected[name]) self.showValue(name, current[name]);
      self.expected[name] = current[name];
    });
    this.paint();
  };
  DetailsForm.prototype.dispose = function () {
    this.withdraw();
    if (this.root.parentNode) this.root.parentNode.removeChild(this.root);
  };

  function Pane(session, send, repaint) {
    var self = this;
    this.session = session; this.send = send; this.repaint = repaint;
    this.root = ui.element("section", "project-details");
    this.primary = ui.button("Edit Project Details…", function () { self.open(); });
  }
  Pane.prototype.open = function () {
    var self = this;
    if (this.dialog || !this.details) return;
    this.dialog = new DetailsForm(this.session, this.send, this.details, function () { return self.details; },
      function () { self.dialog = null; self.repaint(); });
  };
  /* Repaints the pane and answers what its card shows. */
  Pane.prototype.render = function (state) {
    var details = this.details = snapshot.value(state, DETAILS), self = this;
    this.primary.disabled = !details;
    if (this.dialog) this.dialog.consume(state);
    ui.memoPaint(this.root, "details", [JSON.stringify(details || null)], function () { self.paint(details); });
    if (!details) return {};
    if (!entered(details)) return { chip: { text: "None entered" } };
    var title = details.project_name || details.building_name;
    return { lines: title ? [title] : [], chip: { text: "Entered" } };
  };
  function entered(details) {
    return Object.keys(details).some(function (name) { return details[name] !== null; });
  }
  Pane.prototype.paint = function (details) {
    var nodes = [ui.element("h2", "", "Project details")];
    if (details) {
      if (entered(details)) nodes.push(this.parties(details));
      else nodes.push(ui.element("p", "project-details-note", "None are entered. METr and WUFI-Passive open with the " +
        "building, client, owner and responsible person blank."));
      var about = ui.element("div", "project-details-about");
      [LEAVES, STAYS].forEach(function (line) { about.appendChild(ui.element("p", "", line)); });
      nodes.push(about);
    }
    this.root.replaceChildren.apply(this.root, nodes);
  };
  Pane.prototype.parties = function (details) {
    var list = ui.element("div", "project-details-parties");
    PARTIES.forEach(function (party) {
      var section = ui.element("div", "project-details-party"), facts = ui.element("dl");
      section.appendChild(ui.element("h3", "", party.title));
      party.fields.forEach(function (field) {
        var value = details[key(party, field)];
        if (value === null) return;
        facts.appendChild(ui.element("dt", "", LABELS[field]));
        facts.appendChild(ui.element("dd", "", value === true ? "Yes" : String(value)));
      });
      section.appendChild(facts.children.length ? facts :
        ui.element("p", "project-details-note", "Nothing entered"));
      list.appendChild(section);
    });
    return list;
  };
  Pane.prototype.dispose = function () { if (this.dialog) { this.dialog.dispose(); this.dialog = null; } };

  SourceCards.contribute(PAGE, { id: "project", title: "Project details",
    create: function (context) { return new Pane(context.session, context.send, context.repaint); } });
  return { PARTIES: PARTIES, MAX_LENGTH: MAX_LENGTH, Pane: Pane };
});
