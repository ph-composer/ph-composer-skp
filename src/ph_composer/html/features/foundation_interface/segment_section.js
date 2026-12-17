/* The Foundation section of the Building Segment settings dialog (context/EXTENSIBILITY.md, "Building Segment
   settings"): up to three foundation interfaces, each a type and its values. It edits a draft of its namespace's
   payload, which Zones' Save sends with the dialog's other sections in one Undo step; the feature's validator checks
   it there too (features/foundation_interface/segment.rb). A blank value follows the Model at every export, so the
   draft keeps it null and the field's placeholder shows the number the Model gives today, read with
   `segment.suggest` when the dialog opens and whenever the list of types changes, never on a panel refresh. The
   types, values and defaults are Ruby's; this file labels them, shows them in the unit preference's units and reads
   each typed value as it arrives, in the units the field was drawn with. */
PhComposerUI.define("features/foundation_interface/segment_section", ["panel", "workspace", "units",
  "unit_preferences", "fields", "snapshot", "features/zones/segment_settings"],
function (panel, ui, units, preferences, fields, snapshot, SegmentSettings) {
  "use strict";
  var NAMESPACE = "ph_composer.foundation_interface.segment";
  // The extension's schema version (Segment::EXTENSION); an envelope of another version is kept as stored.
  var SCHEMA_VERSION = 1;
  var SUGGEST = "ph_composer.foundation_interface.segment.suggest";
  // METr takes up to three for each case, and PHX makes one case per Building Segment.
  var LIMIT = 3;
  var LIMIT_REASON = "METr takes up to three foundation interfaces.";
  var ADD = "Add foundation interface";
  var UNREADABLE = "These settings cannot be read, so they are kept as stored and the export refuses them.";
  var WORKING = "Working out";
  // Each type in the order offered, with its values' keys in order (Segment::TYPES).
  var TYPES = [
    ["heated_basement", "Heated basement",
      ["floor_area_m2", "floor_u_w_m2k", "exposed_perimeter_m", "depth_below_grade_m", "wall_u_w_m2k"]],
    ["slab_on_grade", "Slab on grade", ["floor_area_m2", "floor_u_w_m2k", "exposed_perimeter_m"]],
    ["suspended_floor", "Suspended floor", ["floor_area_m2", "floor_u_w_m2k", "exposed_perimeter_m",
      "crawlspace_wall_height_m", "crawlspace_wall_u_w_m2k", "crawlspace_floor_u_w_m2k", "vent_opening_m2"]]
  ];
  // Each value: its words, its Units quantity, whether it must be above 0 (else 0 or more) and what a blank exports
  // as where the Model gives nothing (Segment::VALUES).
  var VALUES = {
    floor_area_m2: { label: "floor area", quantity: "area", aboveZero: true, fallback: null },
    floor_u_w_m2k: { label: "floor U-value", quantity: "u_value", aboveZero: true, fallback: null },
    exposed_perimeter_m: { label: "exposed perimeter", quantity: "length", aboveZero: true, fallback: null },
    depth_below_grade_m: { label: "mean depth below grade", quantity: "length", aboveZero: false, fallback: null },
    wall_u_w_m2k: { label: "basement wall U-value", quantity: "u_value", aboveZero: true, fallback: null },
    crawlspace_wall_height_m: { label: "crawlspace wall height above grade", quantity: "length", aboveZero: false,
      fallback: null },
    crawlspace_wall_u_w_m2k: { label: "crawlspace wall U-value", quantity: "u_value", aboveZero: true, fallback: null },
    crawlspace_floor_u_w_m2k: { label: "crawlspace floor U-value", quantity: "u_value", aboveZero: true,
      fallback: 5.678 },
    vent_opening_m2: { label: "crawlspace vent openings", quantity: "area", aboveZero: false, fallback: 0.0 }
  };
  // The values the Model gives (Suggestion::FROM_MODEL), and those a change of type keeps, which mean the same
  // thing in every type.
  var FROM_MODEL = ["floor_area_m2", "floor_u_w_m2k", "exposed_perimeter_m", "depth_below_grade_m", "wall_u_w_m2k"];
  var COMMON = ["floor_area_m2", "floor_u_w_m2k", "exposed_perimeter_m"];
  var QUANTITIES = { area: fields.AREA_M2, length: fields.LENGTH_M, u_value: fields.U_VALUE };

  function type(id) { return TYPES.filter(function (entry) { return entry[0] === id; })[0] || null; }
  function capital(text) { return text.charAt(0).toUpperCase() + text.slice(1); }
  function plural(count, noun) { return count + " " + noun + (count === 1 ? "" : "s"); }
  function words(list) {
    return list.length < 2 ? list.join("") : list.slice(0, -1).join(", ") + " and " + list[list.length - 1];
  }

  /* Whether the stored payload is one this section can edit, as the validator reads it (Segment.problems):
     `interfaces` alone, a list of up to three, each a known type and exactly that type's values. A payload it cannot
     read is kept as stored, and the dialog's other sections still save. */
  function readable(draft) {
    if (!draft || typeof draft !== "object" || Array.isArray(draft)) return false;
    if (Object.keys(draft).some(function (key) { return key !== "interfaces"; })) return false;
    if (draft.interfaces === undefined) return true;
    return Array.isArray(draft.interfaces) && draft.interfaces.length <= LIMIT &&
      draft.interfaces.every(function (entry) {
        var known = entry && typeof entry === "object" && type(entry.type), values = known && entry.values;
        if (!values || typeof values !== "object" || Array.isArray(values)) return false;
        var keys = type(entry.type)[2];
        return Object.keys(entry).every(function (key) { return key === "type" || key === "values"; }) &&
          Object.keys(values).length === keys.length && keys.every(function (key) {
            return Object.prototype.hasOwnProperty.call(values, key);
          });
      });
  }

  /* Whether the Segment's stored envelope, if any, is this version's. */
  function current(segment) {
    var stored = (segment.extension_data || {})[NAMESPACE];
    return !stored || stored.schema_version === SCHEMA_VERSION;
  }

  /* A draft value: null for blank, the number when it has the value's sign, else undefined (text that holds Save). */
  function value(raw, key) {
    if (raw === null || raw === undefined) return null;
    var ok = typeof raw === "number" && isFinite(raw) && (VALUES[key].aboveZero ? raw > 0 : raw >= 0);
    return ok ? raw : undefined;
  }

  /* Each type's name in the list, numbered where it is there more than once (Segment.names). */
  function names(list) {
    return list.map(function (entry, index) {
      var label = type(entry.type)[1], count = list.filter(function (other) { return other.type === entry.type; });
      if (count.length === 1) return label;
      return label + " " + list.slice(0, index + 1).filter(function (other) { return other.type === entry.type; })
        .length;
    });
  }

  /* One open dialog's section: its draft, the units it was drawn in and the last answer of the Model. */
  function View(segment, draft, context) {
    this.segment = segment; this.draft = draft; this.context = context;
    this.preferences = preferences.current();
    this.profiles = {};
    Object.keys(QUANTITIES).forEach(function (quantity) {
      this.profiles[quantity] = units.profile(QUANTITIES[quantity], this.preferences);
    }, this);
    this.channel = context.query ? context.query("foundation-interface-suggest") : null;
    this.pending = false; this.answer = null; this.error = "";
    this.root = ui.element("div", "phc-foundation-section");
  }

  View.prototype.types = function () {
    return this.draft.interfaces.map(function (entry) { return entry.type; });
  };

  /* Asks the Model again for the current list of types. An earlier question still unanswered is forgotten, so its
     answer, if it comes, is never shown against the new list. */
  View.prototype.ask = function () {
    if (!this.channel) return;
    this.channel.reset();
    this.pending = Boolean(this.channel.run(SUGGEST, { id: this.segment.id, types: this.types() }));
    this.paint();
  };

  /* Each snapshot while the dialog is open: settles the question when its answer is in it. */
  View.prototype.receive = function (state) {
    if (!this.channel) return;
    var outcome = this.channel.consume(state);
    if (!outcome) return;
    this.pending = false;
    if (outcome.status === "completed") { this.answer = outcome.value; this.error = ""; }
    else { this.answer = null; this.error = snapshot.message(outcome, "The Model could not be read."); }
    this.paint();
  };

  /* What the Model gives the interface at `index`, or null before an answer. */
  View.prototype.found = function (index) {
    return this.answer && this.answer.interfaces ? this.answer.interfaces[index] || null : null;
  };

  View.prototype.format = function (number, quantity, withUnit) {
    return units.format(number, QUANTITIES[quantity], this.profiles[quantity], { showUnit: withUnit });
  };

  /* What a blank field shows: the number the Model gives, the default, "Working out" while the question is open,
     else "Enter". */
  View.prototype.placeholder = function (index, key) {
    var definition = VALUES[key], found = this.found(index);
    if (FROM_MODEL.indexOf(key) >= 0) {
      if (this.pending) return WORKING;
      var given = found && found.values ? found.values[key] : null;
      if (typeof given === "number") return this.format(given, definition.quantity, false);
    }
    if (definition.fallback !== null) return this.format(definition.fallback, definition.quantity, false);
    return "Enter";
  };

  /* The line under an interface's values: where the Model's numbers come from, and why any blank one has none. */
  View.prototype.help = function (index) {
    if (this.pending) return "";
    if (this.error) return this.error;
    var found = this.found(index), entry = this.draft.interfaces[index], parts = [], self = this;
    if (!found) return "";
    if (found.floor_count > 0) {
      parts.push("From " + plural(found.floor_count, "Ground floor") + " in " + plural(found.zone_ids.length, "Zone") +
        ".");
      if (entry.type === "heated_basement" && found.wall_thicknesses_m.length) {
        parts.push("Measured to the inside of the basement walls, " + words(found.wall_thicknesses_m.map(function (t) {
          return self.format(t, "length", true);
        })) + " thick.");
      }
    }
    type(entry.type)[2].forEach(function (key) {
      var reason = (found.reasons || {})[key];
      if (value(entry.values[key], key) !== null || VALUES[key].fallback !== null || !reason) return;
      if (parts.indexOf(reason) < 0) parts.push(reason);
    });
    return parts.join(" ");
  };

  /* The line shown while there is no interface: what the Segment has against the ground. */
  View.prototype.summary = function () {
    if (this.pending) return WORKING + " this Segment's Ground Faces.";
    if (this.error) return this.error;
    var ground = this.answer ? this.answer.ground : null;
    if (!this.answer) return "";
    if (!ground) return "The Model cannot be read: " + this.answer.unreadable;
    if (!ground.face_count) return "No Face in this Segment is Ground.";
    if (!ground.floor_count) {
      return "This Segment has " + plural(ground.face_count, "Ground Face") + ", none of them a floor, and no " +
        "foundation interface.";
    }
    return "This Segment has " + this.format(ground.floor_area_m2, "area", true) + " of Ground floor and no " +
      "foundation interface.";
  };

  /* Draws the list again after a type is added, removed or changed; `focus` names the control to focus after. */
  View.prototype.build = function (focus) {
    var self = this, list = this.draft.interfaces, labels = names(list), disabled = Boolean(this.context.readOnly);
    this.fields = []; this.helps = []; this.summaryLine = null;
    this.root.replaceChildren();
    if (!list.length) {
      this.summaryLine = ui.element("p", "phc-zone-option-help");
      this.root.appendChild(this.summaryLine);
    }
    list.forEach(function (entry, index) {
      var block = ui.element("div", "phc-foundation-interface"), heading = ui.element("div", "phc-foundation-heading");
      heading.appendChild(ui.element("h4", "", labels[index]));
      var remove = ui.iconButton("Remove " + labels[index], "delete", function () { self.remove(index); });
      remove.disabled = disabled;
      heading.appendChild(remove);
      block.appendChild(heading);
      var choice = ui.element("select");
      choice.setAttribute("aria-label", labels[index] + " type");
      TYPES.forEach(function (pair) {
        var option = ui.element("option", "", pair[1]);
        option.value = pair[0];
        choice.appendChild(option);
      });
      choice.value = entry.type;
      choice.disabled = disabled;
      choice.addEventListener("change", function () { self.retype(index, choice.value); });
      block.appendChild(SegmentSettings.row("Type", choice));
      type(entry.type)[2].forEach(function (key) {
        var definition = VALUES[key], quantity = QUANTITIES[definition.quantity];
        var profile = self.profiles[definition.quantity], stored = entry.values[key];
        var text = typeof stored === "number" ? units.formatEdit(stored, quantity, profile) :
          stored === null || stored === undefined ? "" : String(stored);
        var line = SegmentSettings.number(labels[index] + " " + definition.label, text,
          units.displayUnit(quantity, profile), disabled, function (typed) {
            entry.values[key] = self.read(typed, quantity, profile);
            self.context.changed();
            self.paint();
          });
        self.fields.push({ index: index, key: key, input: line.querySelector("input") });
        block.appendChild(SegmentSettings.row(capital(definition.label), line));
      });
      var help = ui.element("p", "phc-zone-option-help");
      self.helps.push(help);
      block.appendChild(help);
      self.root.appendChild(block);
    });
    var actions = ui.element("div", "phc-foundation-actions");
    var add = this.addButton = ui.button(ADD, function () { self.add(); });
    add.disabled = disabled || list.length >= LIMIT;
    actions.appendChild(add);
    if (list.length >= LIMIT) actions.appendChild(ui.reasonButton(ADD, LIMIT_REASON));
    this.root.appendChild(actions);
    this.paint();
    var target = focus === "add" ? add : focus !== undefined ?
      this.root.querySelectorAll("select")[focus] : null;
    if (target && target.focus) target.focus();
  };

  /* Typed text in the units the field was drawn with: null when blank, the value in SI units, else the text. */
  View.prototype.read = function (text, quantity, profile) {
    if (String(text).trim() === "") return null;
    var parsed = units.parse(text, quantity, units.parseContext(quantity, profile));
    return parsed.ok && typeof parsed.value === "number" ? parsed.value : text;
  };

  /* Placeholders and help lines from the last answer; nothing typed is touched. */
  View.prototype.paint = function () {
    var self = this;
    (this.fields || []).forEach(function (field) {
      field.input.setAttribute("placeholder", self.placeholder(field.index, field.key));
    });
    (this.helps || []).forEach(function (help, index) { help.textContent = self.help(index); });
    if (this.summaryLine) this.summaryLine.textContent = this.summary();
    // The first interface's type depends on the Segment's Ground Walls, so Add waits for the first answer.
    if (this.addButton && !this.draft.interfaces.length) {
      var known = Boolean(this.answer && this.answer.ground);
      this.addButton.disabled = Boolean(this.context.readOnly) || (this.pending && !known);
    }
  };

  /* A new interface, all blank: the first a Heated basement where a Wall is Ground, else a Slab on grade (also
     where the read was refused), and a later one the first type not in the list yet. */
  View.prototype.add = function () {
    var list = this.draft.interfaces;
    if (list.length >= LIMIT) return;
    var ground = this.answer && this.answer.ground, chosen;
    if (!list.length) chosen = ground && ground.wall_count > 0 ? "heated_basement" : "slab_on_grade";
    else {
      chosen = TYPES.map(function (entry) { return entry[0]; }).filter(function (id) {
        return !list.some(function (entry) { return entry.type === id; });
      })[0] || "slab_on_grade";
    }
    list.push({ type: chosen, values: blank(chosen, {}) });
    this.context.changed();
    this.ask();
    this.build(list.length - 1);
  };

  View.prototype.remove = function (index) {
    this.draft.interfaces.splice(index, 1);
    this.context.changed();
    this.ask();
    this.build(this.draft.interfaces.length ? Math.min(index, this.draft.interfaces.length - 1) : "add");
  };

  /* A change of type keeps the values that mean the same thing in both types and clears the rest. */
  View.prototype.retype = function (index, chosen) {
    var entry = this.draft.interfaces[index];
    if (!type(chosen) || entry.type === chosen) return;
    entry.values = blank(chosen, entry.values);
    entry.type = chosen;
    this.context.changed();
    this.ask();
    this.build(index);
  };

  /* Exactly the type's keys, each null but the common ones `kept` holds. */
  function blank(chosen, kept) {
    var values = {};
    type(chosen)[2].forEach(function (key) {
      values[key] = COMMON.indexOf(key) >= 0 && kept[key] !== undefined ? kept[key] : null;
    });
    return values;
  }

  panel.segmentSettingsSection(NAMESPACE, {
    title: "Foundation", order: 70,
    // `draft` is the stored payload, or {} for a Segment with none, which has no interface.
    render: function (segment, draft, context) {
      if (!current(segment) || !readable(draft)) {
        var kept = ui.element("div");
        kept.appendChild(SegmentSettings.row("Settings", ui.element("span", "", UNREADABLE)));
        return kept;
      }
      if (draft.interfaces === undefined) draft.interfaces = [];
      var view = context.foundation = new View(segment, draft, context);
      view.ask();
      view.build();
      return view.root;
    },
    receive: function (state, draft, context) {
      if (context.foundation) context.foundation.receive(state);
    },
    validate: function (draft) {
      if (!readable(draft)) return [];
      var list = draft.interfaces || [], labels = names(list), problems = [];
      list.forEach(function (entry, index) {
        type(entry.type)[2].forEach(function (key) {
          if (value(entry.values[key], key) !== undefined) return;
          problems.push("Enter the " + labels[index] + " " + VALUES[key].label + " as a number " +
            (VALUES[key].aboveZero ? "above 0" : "of 0 or more") + ", or leave it blank.");
        });
      });
      return problems;
    },
    collect: function (draft) {
      return { interfaces: (draft.interfaces || []).map(function (entry) {
        var values = {};
        type(entry.type)[2].forEach(function (key) { values[key] = value(entry.values[key], key); });
        return { type: entry.type, values: values };
      }) };
    }
  });

  return { NAMESPACE: NAMESPACE, SUGGEST: SUGGEST, LIMIT: LIMIT, TYPES: TYPES, VALUES: VALUES,
    FROM_MODEL: FROM_MODEL, COMMON: COMMON };
});
