/* The Lighting and plug loads section of the Building Segment settings dialog (context/EXTENSIBILITY.md, "Building
   Segment settings"; context/CONTRACTS.md, "Multifamily loads"): a residential Segment's method, and on the
   Multifamily method its fixtures, garage lighting, elevators, areas with no Space, other loads, five results the
   user may type over, and the list to copy into the Phius workbook. It edits a draft of its namespace's payload,
   which Zones' Save sends with the dialog's other sections in one Undo step; the feature's validator checks it there
   too (features/programs/multifamily/settings.rb).

   The results, their parts and the workbook list are Ruby's: `multifamily_loads.get`, read once when the dialog
   opens, never on a panel refresh. They are for the saved settings, so while the draft differs the section says to
   save. A blank result follows the calculation, shown as its placeholder; a typed one replaces it. This file labels
   the values, shows areas and fractions in the unit preference's units and reads each typed value as it arrives. */
PhComposerUI.define("features/programs/multifamily_section", ["panel", "workspace", "units", "unit_preferences",
  "fields", "snapshot", "features/zones/segment_settings"],
function (panel, ui, units, preferences, fields, snapshot, SegmentSettings) {
  "use strict";
  var NAMESPACE = "ph_composer.programs.multifamily_loads";
  // The extension's schema version (Settings::EXTENSION); an envelope of another version is kept as stored.
  var SCHEMA_VERSION = 1;
  var GET = NAMESPACE + ".get";
  var CERTIFICATION = "ph_composer.certification.segment";
  var AREA = fields.AREA_M2, PERCENT = fields.PERCENT, ENERGY = { quantity: "annual_energy", unit: "kwh" };
  var RESULTS = [["interior_lighting", "Interior lighting"], ["exterior_lighting", "Exterior lighting"],
    ["garage_lighting", "Garage lighting"], ["plug_loads", "Plug loads"], ["plug_loads_outside", "Plug loads outside"]];
  var RESULT_KEYS = RESULTS.map(function (pair) { return pair[0]; });
  // Each part of a result in words (Loads::PARTS); a result's line names them in Ruby's order.
  var PARTS = { dwellings: "Dwellings", common_areas: "common areas", elevator_cabs: "elevator cabs",
    outdoor_areas: "outdoor areas", garage: "by dwelling unit", elevators: "elevators", other_loads: "other loads" };
  var METHODS = [["", "Automatic"], ["multifamily", "Multifamily"], ["single_family", "Single-family"]];
  var AREA_TYPES = [["elevator_cab", "Elevator cab"], ["outdoor_stairs", "Outdoor stairs"],
    ["outdoor_walkway", "Outdoor walkway"], ["open_parking", "Open parking"]];
  // An absent payload reads as these (Settings::DEFAULTS).
  var DEFAULTS = { method: null, interior_high_efficacy: null, exterior_high_efficacy: 1.0, garage_lighting: false,
    garage_high_efficacy: 1.0, elevators: null, areas: [], other_loads: [],
    typed_kwh: { interior_lighting: null, exterior_lighting: null, garage_lighting: null, plug_loads: null,
      plug_loads_outside: null },
    typed_source: null, workbook_version: null };
  var KEYS = Object.keys(DEFAULTS);
  var UNREADABLE = "These settings cannot be read, so they are kept as stored and the export refuses them.";
  var RESIDENTIAL_ONLY = "For residential Building Segments.";
  var SINGLE_FAMILY = "Each Zone exports the Phius single-family lighting and plug load devices of its Equipment Set.";
  var GARAGE_HELP = "Phius does not require garage or parking lighting in the model (1.4.4.8).";
  var ELEVATOR_HELP = "Blank stories follow the Segment's number of floors, and blank energy the ENERGY STAR value " +
    "for all its elevators. An elevator two Segments share goes on one of them, with its energy entered.";
  var BASIS = "Guidebook v25.1.0, N-7. Compared with workbook v24.0.2.";
  var STALE = "Save to update the results.";
  var WORKING = "Working out";
  var COPY = "Copy for the workbook";

  function has(object, key) { return Object.prototype.hasOwnProperty.call(object, key); }
  function isObject(value) { return Boolean(value) && typeof value === "object" && !Array.isArray(value); }
  function exactly(object, keys) {
    return isObject(object) && Object.keys(object).length === keys.length &&
      keys.every(function (key) { return has(object, key); });
  }
  function copy(value) { return JSON.parse(JSON.stringify(value)); }
  function label(pairs, id) { return (pairs.filter(function (pair) { return pair[0] === id; })[0] || [])[1] || null; }
  function capital(text) { return text.charAt(0).toUpperCase() + text.slice(1); }

  /* A value written with its keys in order, so two payloads compare whatever order they were stored in. */
  function canonical(value) {
    if (Array.isArray(value)) return "[" + value.map(canonical).join(",") + "]";
    if (isObject(value)) {
      return "{" + Object.keys(value).sort().map(function (key) {
        return JSON.stringify(key) + ":" + canonical(value[key]);
      }).join(",") + "}";
    }
    return JSON.stringify(value === undefined ? null : value);
  }

  /* Whether the stored payload is one this section can edit: none, or exactly the validator's keys with lists and
     choices it knows. Numbers out of range are the validator's to refuse; a payload of another shape is kept as
     stored, and the dialog's other sections still save. */
  function readable(draft) {
    if (!isObject(draft)) return false;
    if (!Object.keys(draft).length) return true;
    return exactly(draft, KEYS) && [null, "multifamily", "single_family"].indexOf(draft.method) >= 0 &&
      typeof draft.garage_lighting === "boolean" &&
      (draft.elevators === null || exactly(draft.elevators, ["stories_served", "annual_kwh"])) &&
      Array.isArray(draft.areas) && draft.areas.every(function (area) {
        return exactly(area, ["type", "name", "area_m2"]) && label(AREA_TYPES, area.type) !== null;
      }) &&
      Array.isArray(draft.other_loads) && draft.other_loads.every(function (load) {
        return exactly(load, ["name", "annual_kwh", "in_conditioned_space", "source"]);
      }) &&
      exactly(draft.typed_kwh, RESULT_KEYS);
  }

  /* Whether the Segment's stored envelope, if any, is this version's. */
  function current(segment) {
    var stored = (segment.extension_data || {})[NAMESPACE];
    return !stored || stored.schema_version === SCHEMA_VERSION;
  }

  /* A draft value: null for blank where `rule` allows it, the number when `rule` takes it, else undefined (text or
     a number out of range, which holds Save). */
  function value(raw, rule) {
    if (raw === null || raw === undefined) return rule.nullable ? null : undefined;
    if (typeof raw !== "number" || !isFinite(raw)) return undefined;
    if (rule.min !== undefined && raw < rule.min || rule.max !== undefined && raw > rule.max) return undefined;
    if (rule.above !== undefined && raw <= rule.above) return undefined;
    if (rule.whole && Math.round(raw) !== raw) return undefined;
    return raw;
  }
  var RULES = {
    share: { min: 0, max: 1, words: "as a percent from 0 to 100" },
    optionalShare: { min: 0, max: 1, nullable: true, words: "as a percent from 0 to 100, or leave it blank" },
    stories: { min: 1, whole: true, nullable: true, words: "as a whole number of at least 1, or leave it blank" },
    energy: { min: 0, nullable: true, words: "as a number of 0 or more, or leave it blank" },
    load: { min: 0, words: "as a number of 0 or more" },
    area: { above: 0, words: "as a number above 0" }
  };

  /* The typed source or name: null when blank, else the trimmed text. */
  function note(text) {
    var trimmed = text === null || text === undefined ? "" : String(text).trim();
    return trimmed === "" ? null : trimmed;
  }

  /* Every value of a readable draft that Save sends, whole, as the validator takes it. */
  function collect(draft) {
    var elevators = draft.elevators;
    return {
      method: draft.method || null,
      interior_high_efficacy: value(draft.interior_high_efficacy, RULES.optionalShare),
      exterior_high_efficacy: value(draft.exterior_high_efficacy, RULES.share),
      garage_lighting: Boolean(draft.garage_lighting),
      garage_high_efficacy: value(draft.garage_high_efficacy, RULES.share),
      elevators: elevators ? { stories_served: value(elevators.stories_served, RULES.stories),
        annual_kwh: value(elevators.annual_kwh, RULES.energy) } : null,
      areas: draft.areas.map(function (area) {
        return { type: area.type, name: note(area.name) || "", area_m2: value(area.area_m2, RULES.area) };
      }),
      other_loads: draft.other_loads.map(function (load) {
        return { name: note(load.name) || "", annual_kwh: value(load.annual_kwh, RULES.load),
          in_conditioned_space: Boolean(load.in_conditioned_space), source: note(load.source) };
      }),
      typed_kwh: RESULT_KEYS.reduce(function (typed, key) {
        typed[key] = value(draft.typed_kwh[key], RULES.energy);
        return typed;
      }, {}),
      typed_source: note(draft.typed_source), workbook_version: note(draft.workbook_version)
    };
  }

  /* What holds Save: each value the validator would refuse, named so the user can find it. */
  function problems(draft) {
    var found = [];
    function check(raw, rule, name) {
      if (value(raw, rule) === undefined) found.push("Enter " + name + " " + rule.words + ".");
    }
    check(draft.interior_high_efficacy, RULES.optionalShare, "the interior high-efficacy fixtures");
    check(draft.exterior_high_efficacy, RULES.share, "the exterior high-efficacy fixtures");
    if (draft.garage_lighting) check(draft.garage_high_efficacy, RULES.share, "the garage high-efficacy fixtures");
    if (draft.elevators) {
      check(draft.elevators.stories_served, RULES.stories, "the stories the elevators serve");
      check(draft.elevators.annual_kwh, RULES.energy, "the elevator energy");
    }
    draft.areas.forEach(function (area, index) {
      check(area.area_m2, RULES.area, "the area of " + areaName(area, index));
    });
    draft.other_loads.forEach(function (load, index) {
      check(load.annual_kwh, RULES.load, "the kWh a year of " + loadName(load, index));
    });
    RESULTS.forEach(function (pair) { check(draft.typed_kwh[pair[0]], RULES.energy, pair[1].toLowerCase()); });
    return found;
  }

  function areaName(area, index) { return note(area.name) || label(AREA_TYPES, area.type) + " " + (index + 1); }
  function loadName(load, index) { return note(load.name) || "Other load " + (index + 1); }

  /* One open dialog's section: its draft, the units it was drawn in and Ruby's answer for the saved settings. */
  function View(segment, draft, context) {
    this.segment = segment; this.draft = draft; this.context = context;
    this.preferences = preferences.current();
    this.areaProfile = units.profile(AREA, this.preferences);
    this.percentProfile = units.profile(PERCENT, this.preferences);
    this.energyProfile = units.profile(ENERGY, this.preferences);
    this.channel = context.query ? context.query("multifamily-loads-get") : null;
    this.pending = false; this.answer = null; this.error = "";
    this.root = ui.element("div", "phc-multifamily-section");
  }

  /* Asks for the saved settings' results once, when the dialog opens. */
  View.prototype.ask = function () {
    if (!this.channel) return;
    this.channel.reset();
    this.pending = Boolean(this.channel.run(GET, { id: this.segment.id }));
  };

  /* Each snapshot while the dialog is open: settles the question when its answer is in it. */
  View.prototype.receive = function (state) {
    if (!this.channel) return;
    var outcome = this.channel.consume(state);
    if (!outcome) return;
    this.pending = false;
    if (outcome.status === "completed") { this.answer = outcome.value; this.error = ""; }
    else { this.answer = null; this.error = snapshot.message(outcome, "The Model could not be read."); }
    this.build();
  };

  /* Whether the certification draft, else the stored category, makes the Segment residential. */
  View.prototype.residential = function () {
    var draft = this.context.draft ? this.context.draft(CERTIFICATION) : null;
    if (draft && draft.category) return draft.category !== "non_residential";
    return !this.answer || this.answer.category !== "non_residential";
  };

  /* The method that applies to the draft: the one chosen, else the one Ruby gives Automatic; null until the answer. */
  View.prototype.method = function () {
    if (this.draft.method) return this.draft.method;
    return this.answer && this.answer.applies ? this.answer.automatic_method : null;
  };

  View.prototype.methodLine = function () {
    var chosen = this.draft.method;
    if (this.pending) return WORKING + " the Dwellings' units.";
    if (this.error && !chosen) return this.error;
    var line = "";
    if (!chosen && this.answer && this.answer.applies) {
      var count = this.answer.units;
      line = "Automatic: its Dwellings hold " + (count === 1 ? "one unit" : count ? count + " units" : "no units") +
        ".";
    }
    return this.method() === "single_family" ? (line ? line + " " : "") + SINGLE_FAMILY : line;
  };

  /* Whether the draft differs from the saved settings the results are for. */
  View.prototype.stale = function () {
    if (!this.answer || !this.answer.settings) return false;
    return canonical(collect(this.draft)) !== canonical(this.answer.settings);
  };

  View.prototype.kwh = function (number) {
    return units.format(Math.round(number), ENERGY, this.energyProfile, { showUnit: false });
  };

  /* Draws the section again after its shape changes: the category, the method, a choice that adds rows, a list
     entry added or removed, or the answer. Typing repaints only (`paint`), so a field keeps its focus. */
  View.prototype.build = function (focus) {
    var self = this, draft = this.draft, disabled = Boolean(this.context.readOnly);
    this.fields = []; this.results = [];
    this.root.replaceChildren();
    this.residentialShown = this.residential();
    if (!this.residentialShown) {
      this.root.appendChild(ui.element("p", "phc-zone-option-help", RESIDENTIAL_ONLY));
      return;
    }
    var method = select("Method", METHODS, draft.method || "", disabled, function (chosen) {
      draft.method = chosen || null;
      self.changed();
      self.build("Method");
    });
    this.root.appendChild(SegmentSettings.row("Method", method));
    this.methodHelp = ui.element("p", "phc-zone-option-help");
    this.root.appendChild(this.methodHelp);
    if (this.method() === "multifamily") this.multifamily(disabled);
    this.paint();
    var target = focus && find(this.root, focus);
    if (target && target.focus) target.focus();
  };

  View.prototype.multifamily = function (disabled) {
    var self = this, draft = this.draft;
    this.heading("High-efficacy fixtures");
    this.root.appendChild(SegmentSettings.row("Interior", this.number("Interior high-efficacy fixtures", PERCENT,
      this.percentProfile, draft.interior_high_efficacy, disabled, function (read) {
        draft.interior_high_efficacy = read;
      }, "interior")));
    this.root.appendChild(SegmentSettings.row("Exterior", this.number("Exterior high-efficacy fixtures", PERCENT,
      this.percentProfile, draft.exterior_high_efficacy, disabled, function (read) {
        draft.exterior_high_efficacy = read;
      })));

    this.root.appendChild(SegmentSettings.row("Garage lighting", select("Garage lighting",
      [["no", "Not included"], ["yes", "By dwelling unit"]], draft.garage_lighting ? "yes" : "no", disabled,
      function (chosen) {
        draft.garage_lighting = chosen === "yes";
        // A share the hidden field cannot show goes back to the saved one, else the default, so Save never sends
        // a payload without it.
        if (!draft.garage_lighting && value(draft.garage_high_efficacy, RULES.share) === undefined) {
          var saved = self.answer && self.answer.settings;
          draft.garage_high_efficacy = saved && value(saved.garage_high_efficacy, RULES.share) !== undefined ?
            saved.garage_high_efficacy : DEFAULTS.garage_high_efficacy;
        }
        self.changed();
        self.build("Garage lighting");
      })));
    if (draft.garage_lighting) {
      this.root.appendChild(SegmentSettings.row("High-efficacy", this.number("Garage high-efficacy fixtures",
        PERCENT, this.percentProfile, draft.garage_high_efficacy, disabled, function (read) {
          draft.garage_high_efficacy = read;
        })));
    }
    this.root.appendChild(ui.element("p", "phc-zone-option-help", GARAGE_HELP));

    this.root.appendChild(SegmentSettings.row("Elevators", select("Elevators", [["no", "None"], ["yes", "Yes"]],
      draft.elevators ? "yes" : "no", disabled, function (chosen) {
        draft.elevators = chosen === "yes" ? { stories_served: null, annual_kwh: null } : null;
        self.changed();
        self.build("Elevators");
      })));
    if (draft.elevators) {
      var elevators = draft.elevators;
      this.root.appendChild(SegmentSettings.row("Stories served", this.count("Stories served",
        elevators.stories_served, disabled, function (read) { elevators.stories_served = read; })));
      this.root.appendChild(SegmentSettings.row("Energy", this.number("Elevator energy", ENERGY, this.energyProfile,
        elevators.annual_kwh, disabled, function (read) { elevators.annual_kwh = read; }, "elevators")));
      this.root.appendChild(ui.element("p", "phc-zone-option-help", ELEVATOR_HELP));
    }

    this.heading("Areas with no Space");
    draft.areas.forEach(function (area, index) { self.areaEntry(area, index, disabled); });
    this.root.appendChild(this.adder("Add area", disabled, function () {
      draft.areas.push({ type: "outdoor_walkway", name: "", area_m2: null });
      return "Area " + draft.areas.length + " type";
    }));

    this.heading("Other loads");
    draft.other_loads.forEach(function (load, index) { self.loadEntry(load, index, disabled); });
    this.root.appendChild(this.adder("Add load", disabled, function () {
      draft.other_loads.push({ name: "", annual_kwh: null, in_conditioned_space: true, source: null });
      return "Other load " + draft.other_loads.length + " name";
    }));

    this.heading("Results");
    this.resultStatus = ui.element("p", "phc-zone-option-help phc-multifamily-status");
    this.resultStatus.setAttribute("role", "status");
    this.root.appendChild(this.resultStatus);
    RESULTS.forEach(function (pair) {
      var key = pair[0];
      var line = self.number(pair[1], ENERGY, self.energyProfile, draft.typed_kwh[key], disabled, function (read) {
        draft.typed_kwh[key] = read;
      }, "result:" + key);
      self.root.appendChild(SegmentSettings.row(pair[1], line));
      var help = ui.element("p", "phc-zone-option-help phc-multifamily-parts");
      self.results.push({ key: key, help: help });
      self.root.appendChild(help);
    });
    this.sourceRow = SegmentSettings.row("Source of typed results", text("Source of typed results",
      draft.typed_source, "Where the numbers come from", disabled, function (typed) {
        draft.typed_source = typed;
        self.changed();
      }));
    this.root.appendChild(this.sourceRow);
    this.root.appendChild(ui.element("p", "phc-zone-option-help", BASIS));
    this.root.appendChild(SegmentSettings.row("Workbook submitted", text("Workbook submitted",
      draft.workbook_version, "Version", disabled, function (typed) {
        draft.workbook_version = typed;
        self.changed();
      })));
    var actions = this.copyActions = ui.element("div", "phc-multifamily-actions");
    this.copyButton = ui.button(COPY, function () { self.copy(); });
    actions.appendChild(this.copyButton);
    this.root.appendChild(actions);
  };

  View.prototype.heading = function (words) {
    this.root.appendChild(ui.element("h4", "phc-multifamily-heading", words));
  };

  /* A number field in the units it shows; `store(read)` takes the value in SI units, null for blank, or the text
     it cannot read, which holds Save. `placeholder` names what a blank one shows (paint). */
  View.prototype.number = function (name, quantity, profile, stored, disabled, store, placeholder) {
    var self = this;
    var seed = typeof stored === "number" ? units.formatEdit(stored, quantity, profile) :
      stored === null || stored === undefined ? "" : String(stored);
    var line = SegmentSettings.number(name, seed, units.displayUnit(quantity, profile), disabled, function (typed) {
      store(read(typed, quantity, profile));
      self.changed();
    });
    if (placeholder) this.fields.push({ input: line.querySelector("input"), placeholder: placeholder });
    return line;
  };

  /* The stories served: a whole count in either system. */
  View.prototype.count = function (name, stored, disabled, store) {
    var self = this, seed = stored === null || stored === undefined ? "" : String(stored);
    var line = SegmentSettings.number(name, seed, "", disabled, function (typed) {
      var trimmed = String(typed).trim();
      store(trimmed === "" ? null : /^\d+$/.test(trimmed) ? Number(trimmed) : trimmed);
      self.changed();
    });
    line.querySelector("input").setAttribute("placeholder", "Its floors");
    return line;
  };

  /* One area with no Space: its type, name and area, and the icon that removes it. */
  View.prototype.areaEntry = function (area, index, disabled) {
    var self = this, name = "Area " + (index + 1), entry = ui.element("div", "phc-multifamily-entry");
    entry.appendChild(select(name + " type", AREA_TYPES, area.type, disabled, function (chosen) {
      area.type = chosen;
      self.changed();
    }));
    entry.appendChild(text(name + " name", area.name, "Name", disabled, function (typed) {
      area.name = typed;
      self.changed();
    }));
    entry.appendChild(this.number(name + " area", AREA, this.areaProfile, area.area_m2, disabled, function (read) {
      area.area_m2 = read;
    }));
    entry.appendChild(this.remover("Remove " + name, disabled, function () {
      self.draft.areas.splice(index, 1);
    }, "Add area"));
    this.root.appendChild(entry);
  };

  /* One other load: its name, kWh a year, whether it is in conditioned space and its source. */
  View.prototype.loadEntry = function (load, index, disabled) {
    var self = this, name = "Other load " + (index + 1), entry = ui.element("div", "phc-multifamily-entry");
    entry.appendChild(text(name + " name", load.name, "Name", disabled, function (typed) {
      load.name = typed;
      self.changed();
    }));
    entry.appendChild(this.number(name + " energy", ENERGY, this.energyProfile, load.annual_kwh, disabled,
      function (read) { load.annual_kwh = read; }));
    entry.appendChild(this.remover("Remove " + name, disabled, function () {
      self.draft.other_loads.splice(index, 1);
    }, "Add load"));
    this.root.appendChild(entry);
    var detail = ui.element("div", "phc-multifamily-entry phc-multifamily-detail");
    var inside = ui.element("label", "phc-multifamily-check"), box = ui.element("input");
    box.type = "checkbox"; box.setAttribute("type", "checkbox"); box.checked = Boolean(load.in_conditioned_space);
    box.setAttribute("aria-label", name + " in conditioned space");
    box.disabled = disabled;
    box.addEventListener("change", function () {
      load.in_conditioned_space = box.checked;
      self.changed();
    });
    inside.appendChild(box);
    inside.appendChild(ui.element("span", "", "In conditioned space"));
    detail.appendChild(inside);
    detail.appendChild(text(name + " source", load.source, "Where the number comes from", disabled, function (typed) {
      load.source = typed;
      self.changed();
    }));
    this.root.appendChild(detail);
  };

  View.prototype.remover = function (name, disabled, remove, fallback) {
    var self = this, button = ui.iconButton(name, "delete", function () {
      remove();
      self.changed();
      self.build(fallback);
    });
    button.disabled = disabled;
    return button;
  };

  View.prototype.adder = function (words, disabled, add) {
    var self = this, actions = ui.element("div", "phc-multifamily-actions");
    var button = ui.button(words, function () {
      var focus = add();
      self.changed();
      self.build(focus);
    });
    button.disabled = disabled;
    actions.appendChild(button);
    return actions;
  };

  /* Every edit marks the section changed and repaints what depends on the draft: whether the results and the list
     to copy are still the saved settings'. Inputs are not redrawn, so the field being typed in keeps its focus. */
  View.prototype.changed = function () {
    this.context.changed();
    this.paint();
  };

  /* What a blank field shows, from the last answer: "Working out" while it is open, the calculated number, else
     "Enter". */
  View.prototype.placeholder = function (which) {
    if (this.pending) return WORKING;
    var answer = this.answer || {};
    if (which === "interior") {
      return typeof answer.interior_high_efficacy === "number" ?
        units.formatEdit(answer.interior_high_efficacy, PERCENT, this.percentProfile) : "From the Programs";
    }
    if (which === "elevators") return typeof answer.elevator_kwh === "number" ? this.kwh(answer.elevator_kwh) : "Enter";
    var result = answer.results && answer.results[which.slice("result:".length)];
    return result && typeof result.calculated_kwh === "number" ? this.kwh(result.calculated_kwh) : "Enter";
  };

  /* The line under a result: its parts, then why it cannot be worked out. */
  View.prototype.parts = function (key) {
    if (this.pending || !this.answer || !this.answer.results) return "";
    if (key === "garage_lighting" && !this.draft.garage_lighting) return "Not included.";
    var result = this.answer.results[key], self = this;
    if (!result) return "";
    var words = result.parts.map(function (part) {
      return PARTS[part.part] + " " + (typeof part.kwh === "number" ? self.kwh(part.kwh) : "?");
    }).join(", ");
    return [words ? capital(words) + "." : ""].concat(result.missing).filter(Boolean).join(" ");
  };

  /* The line above the results: whether they are being worked out, refused, or for settings since changed. */
  View.prototype.status = function () {
    if (this.pending) return WORKING + " the results.";
    if (this.error) return this.error;
    if (!this.answer) return "";
    if (!this.answer.results || this.stale()) return STALE;
    return "In kWh a year, for the saved settings. A blank result follows the calculation.";
  };

  /* Placeholders, help lines and the copy button from the last answer; nothing typed is touched. */
  View.prototype.paint = function () {
    var self = this, draft = this.draft;
    if (!this.residentialShown) return;
    this.methodHelp.textContent = this.methodLine();
    (this.fields || []).forEach(function (field) {
      field.input.setAttribute("placeholder", self.placeholder(field.placeholder));
    });
    (this.results || []).forEach(function (entry) { entry.help.textContent = self.parts(entry.key); });
    if (this.resultStatus) this.resultStatus.textContent = this.status();
    if (this.sourceRow) {
      this.sourceRow.hidden = !RESULT_KEYS.some(function (key) {
        var typed = draft.typed_kwh[key];
        return typed !== null && typed !== undefined && String(typed).trim() !== "";
      });
    }
    if (this.copyButton) {
      var reason = this.pending ? WORKING + " the list." : !this.answer || !this.answer.workbook ? STALE :
        this.stale() ? "Save first: the list is for the saved settings." : "";
      this.copyButton.disabled = Boolean(reason);
      this.copyActions.replaceChildren(this.copyButton);
      if (reason) this.copyActions.appendChild(ui.reasonButton(COPY, reason));
    }
  };

  /* Copies the workbook list within the click, which the HtmlDialog needs; the clipboard API is the second try. */
  View.prototype.copy = function () {
    var workbook = this.answer && this.answer.workbook;
    if (!workbook) return;
    var field = ui.element("textarea", "phc-copy-buffer"), copied = false;
    field.value = workbook.text;
    field.setAttribute("aria-hidden", "true");
    document.body.appendChild(field);
    field.select();
    try { copied = document.execCommand && document.execCommand("copy"); } catch (error) { copied = false; }
    document.body.removeChild(field);
    var done = function () { panel.notify("Copied the values for the Phius workbook.", "success"); };
    var refused = function () {
      panel.notify("The clipboard refused the list; ask an agent for ph_composer.programs.multifamily_loads.get.",
        "warning");
    };
    var clipboard = window.navigator && window.navigator.clipboard;
    if (copied) done();
    else if (clipboard && clipboard.writeText) clipboard.writeText(workbook.text).then(done, refused);
    else refused();
  };

  /* Typed text in the units the field was drawn with: null when blank, the value in SI units, else the text. */
  function read(typed, quantity, profile) {
    if (String(typed).trim() === "") return null;
    var parsed = units.parse(typed, quantity, units.parseContext(quantity, profile));
    return parsed.ok && typeof parsed.value === "number" ? parsed.value : typed;
  }

  function select(name, pairs, chosen, disabled, changed) {
    var input = ui.element("select");
    input.setAttribute("aria-label", name);
    pairs.forEach(function (pair) { input.appendChild(ui.option(pair[0], pair[1])); });
    input.value = chosen;
    input.disabled = disabled;
    input.addEventListener("change", function () { changed(input.value); });
    return input;
  }

  function text(name, stored, placeholder, disabled, changed) {
    var input = ui.element("input");
    input.type = "text"; input.setAttribute("type", "text");
    input.setAttribute("aria-label", name);
    input.placeholder = placeholder;
    input.value = stored === null || stored === undefined ? "" : String(stored);
    input.disabled = disabled;
    input.addEventListener("input", function () { changed(input.value); });
    return input;
  }

  function find(root, name) {
    return Array.prototype.filter.call(root.querySelectorAll("select, input, button"), function (node) {
      return node.getAttribute("aria-label") === name || node.textContent === name;
    })[0] || null;
  }

  panel.segmentSettingsSection(NAMESPACE, {
    title: "Lighting and plug loads", order: 25,
    // `draft` is the stored payload, or {} for a Segment with none, which reads as the defaults.
    render: function (segment, draft, context) {
      if (!current(segment) || !readable(draft)) {
        var kept = ui.element("div");
        kept.appendChild(SegmentSettings.row("Settings", ui.element("span", "", UNREADABLE)));
        return kept;
      }
      if (!Object.keys(draft).length) Object.assign(draft, copy(DEFAULTS));
      var view = context.multifamily = new View(segment, draft, context);
      view.ask();
      view.build();
      return view.root;
    },
    receive: function (state, draft, context) {
      if (context.multifamily) context.multifamily.receive(state);
    },
    // Another section changed: when the category did, the section follows it. Nothing repaints otherwise, so a
    // field being typed in keeps its focus.
    refresh: function (draft, context) {
      var view = context.multifamily;
      if (view && view.residential() !== view.residentialShown) view.build();
    },
    validate: function (draft) { return readable(draft) && Object.keys(draft).length ? problems(draft) : []; },
    collect: function (draft) { return collect(draft); }
  });

  return { NAMESPACE: NAMESPACE, GET: GET, RESULTS: RESULTS, DEFAULTS: DEFAULTS, readable: readable,
    collect: collect };
});
