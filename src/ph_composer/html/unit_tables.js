/* The unit tables: the conversion constants, the quantity definitions with their SI and IP units, the length
   units and dimension formats, and the refusal messages every reading shares. */
PhComposerUI.define("unit_tables", [], function () {
  "use strict";

  var METRES_PER_FOOT = 0.3048;
  var METRES_PER_INCH = 0.0254;
  var KG_PER_POUND = 0.45359237;
  var JOULES_PER_BTU = 1055.05585262;
  var F_PER_K = 1.8;
  var FT2_PER_M2 = 1 / (METRES_PER_FOOT * METRES_PER_FOOT);
  var FT3_PER_M3 = FT2_PER_M2 / METRES_PER_FOOT;
  var BTU_H_PER_W = 3600 / JOULES_PER_BTU;
  var U_FACTOR = BTU_H_PER_W / FT2_PER_M2 / F_PER_K;
  var CONDUCTIVITY_FACTOR = BTU_H_PER_W * METRES_PER_FOOT / F_PER_K;
  var METRES_PER_MILE = 1609.344;
  var LITRES_PER_GALLON = 3.785411784;
  /* Radiation per square foot. kWh to kBtu is the same ratio as Wh to Btu, so monthly irradiation and peak
     irradiance share it. */
  var RADIATION_FACTOR = BTU_H_PER_W / FT2_PER_M2;
  var MAX_INPUT_LENGTH = 256;
  var SPACE_GROUPS = /[   ]/g;

  // Length units in metres: one table drives unit lookup, conversion, dimension display and messages.
  var LENGTH_UNITS = {
    mm: { metres: 0.001, aliases: ["millimeter", "millimeters", "millimetre", "millimetres"] },
    cm: { metres: 0.01, aliases: ["centimeter", "centimeters", "centimetre", "centimetres"] },
    m: { metres: 1, aliases: ["meter", "meters", "metre", "metres"] },
    in: { metres: METRES_PER_INCH, aliases: ["inch", "inches", "\""] },
    ft: { metres: METRES_PER_FOOT, aliases: ["foot", "feet", "'"] }
  };
  var LENGTH_UNIT_LIST = "mm, cm, m, in or ft";

  function unit(id, label, aliases) { return { id: id, label: label, aliases: aliases || [] }; }
  /* One way a datasheet states a quantity, offered by the input-form selector. A form with a `factor` or a
     `reciprocal` is a unit of its own (form = base * factor, or reciprocal / base); one naming the quantity's
     SI or IP unit converts as that unit does. */
  function form(id, label, conversion, aliases) {
    return Object.assign({ id: id, label: label, aliases: aliases || [] }, conversion);
  }

  /* Conversion data per quantity. Lengths convert through LENGTH_UNITS; every other quantity's SI unit is
     its canonical unit, and IP = SI * factor + offset, or reciprocal / SI for the vapour pairs.
     Aliases list only extra spellings: each unit's id and label are registered too. */
  var QUANTITIES = {
    fraction: { label: "fraction", factor: 1, min: 0, precision: { SI: 3, IP: 3 },
    si: unit("1", ""), ip: unit("1", "") },
    length: { label: "length", length: true, si: unit("m", "m"), ip: unit("ft", "ft"), precision: { SI: 2, IP: 2 } },
    length_mm: { label: "length", length: true, si: unit("mm", "mm"), ip: unit("in", "in"),
    precision: { SI: 1, IP: 2 } },
    area: {
      label: "area", factor: FT2_PER_M2, precision: { SI: 2, IP: 2 },
      si: unit("m2", "m²", ["sqm", "square meter", "square meters", "square metre", "square metres"]),
      ip: unit("ft2", "ft²", ["sf", "sqft", "square foot", "square feet"])
    },
    volume: {
      label: "volume", factor: FT3_PER_M3, precision: { SI: 2, IP: 2 },
      si: unit("m3", "m³", ["cum", "cubic meter", "cubic meters", "cubic metre", "cubic metres"]),
      ip: unit("ft3", "ft³", ["cuft", "cubic foot", "cubic feet"])
    },
    u_value: { label: "U-value", factor: U_FACTOR, precision: { SI: 3, IP: 4 }, si: unit("w_m2k", "W/(m² K)"),
    ip: unit("btu_h_ft2_f", "Btu/(h ft² °F)") },
    thermal_resistance: { label: "thermal resistance", factor: 1 / U_FACTOR, precision: { SI: 2, IP: 2 },
    si: unit("m2k_w", "m² K/W"), ip: unit("h_ft2_f_btu", "h ft² °F/Btu") },
    conductivity: { label: "conductivity", factor: CONDUCTIVITY_FACTOR, precision: { SI: 3, IP: 3 },
    si: unit("w_mk", "W/(m K)"), ip: unit("btu_h_ft_f", "Btu/(h ft °F)"),
    defaultForm: { SI: "w_mk", IP: "r_per_in" },
    forms: [
      form("r_per_in", "R per inch", { reciprocal: METRES_PER_INCH / U_FACTOR },
        ["r/in", "r/inch", "r per in", "r per inch", "h ft2 F/Btu in"]),
      form("w_mk", "W/(m K)"),
      form("btu_h_ft_f", "Btu/(h ft °F)"),
      form("btu_in_h_ft2_f", "Btu in/(h ft² °F)", { factor: U_FACTOR / METRES_PER_INCH })
    ] },
    linear_psi: { label: "psi-value", factor: CONDUCTIVITY_FACTOR, signed: true, precision: { SI: 3, IP: 3 },
    si: unit("w_mk", "W/(m K)"), ip: unit("btu_h_ft_f", "Btu/(h ft °F)") },
    heat_loss_rate: { label: "heat loss rate", factor: BTU_H_PER_W / F_PER_K, precision: { SI: 3, IP: 3 },
    si: unit("w_k", "W/K"), ip: unit("btu_h_f", "Btu/(h °F)") },
    density: { label: "density", factor: 1 / KG_PER_POUND / FT3_PER_M3, precision: { SI: 1, IP: 1 },
    si: unit("kg_m3", "kg/m³"), ip: unit("lb_ft3", "lb/ft³", ["pcf"]) },
    specific_heat: { label: "specific heat", factor: KG_PER_POUND / JOULES_PER_BTU / F_PER_K,
    precision: { SI: 0, IP: 3 }, si: unit("j_kgk", "J/(kg K)"), ip: unit("btu_lb_f", "Btu/(lb °F)") },
    airflow: { label: "airflow", factor: FT3_PER_M3 / 60, precision: { SI: 1, IP: 1 }, si: unit("m3_h", "m³/h"),
    ip: unit("cfm", "cfm", ["ft3/min"]) },
    temperature: { label: "temperature", factor: F_PER_K, offset: 32, signed: true, precision: { SI: 1, IP: 1 },
    si: unit("c", "°C", ["degc"]), ip: unit("f", "°F", ["degf"]) },
    temperature_difference: { label: "temperature difference", factor: F_PER_K, signed: true,
    precision: { SI: 1, IP: 1 }, si: unit("k", "K", ["kelvin"]), ip: unit("delta_f", "°F", ["degf", "deltaf"]) },
    air_permeance: { label: "air permeance", factor: FT3_PER_M3 * 60 * 0.001 / FT2_PER_M2, precision: { SI: 4, IP: 4 },
    si: unit("l_s_m2_75pa", "L/(s m²) at 75 Pa"), ip: unit("cfm_ft2_75pa", "cfm/ft² at 1.57 psf") },
    vapor_sd: { label: "equivalent air-layer thickness", reciprocal: 3.496, infiniteAtZero: true,
    precision: { SI: 2, IP: 3 }, si: unit("sd_m", "m", ["sdm"]), ip: unit("perm", "perm") },
    vapor_diffusion_resistance: { label: "vapor diffusion resistance", reciprocal: 137.6, min: 1,
    precision: { SI: 1, IP: 2 }, si: unit("mu", "μ"), ip: unit("perm_in", "perm-in") },
    irradiation: { label: "irradiation", factor: RADIATION_FACTOR, precision: { SI: 1, IP: 2 },
    si: unit("kwh_m2", "kWh/m²"), ip: unit("kbtu_ft2", "kBtu/ft²") },
    irradiance: { label: "irradiance", factor: RADIATION_FACTOR, precision: { SI: 1, IP: 1 },
    si: unit("w_m2", "W/m²"), ip: unit("btu_h_ft2", "Btu/(h ft²)") },
    wind_speed: { label: "wind speed", factor: 3600 / METRES_PER_MILE, precision: { SI: 1, IP: 1 },
    si: unit("m_s", "m/s"), ip: unit("mph", "mph", ["mi/h"]) },
    distance: { label: "distance", factor: 1000 / METRES_PER_MILE, precision: { SI: 1, IP: 1 },
    si: unit("km", "km", ["kilometer", "kilometers", "kilometre", "kilometres"]),
    ip: unit("mi", "mi", ["mile", "miles"]) },
    /* Program loads. The airflows' SI unit is m³/h, as airflow's; a Program stores honeybee's m³/s, which a
       field scales by 3600 before display. */
    power: { label: "power", factor: BTU_H_PER_W, precision: { SI: 0, IP: 0 }, si: unit("w", "W"),
    ip: unit("btu_h", "Btu/h") },
    power_per_area: { label: "power per area", factor: 1 / FT2_PER_M2, precision: { SI: 2, IP: 2 },
    si: unit("w_m2", "W/m²"), ip: unit("w_ft2", "W/ft²") },
    people_per_area: { label: "people per area", factor: 1 / FT2_PER_M2, precision: { SI: 3, IP: 4 },
    si: unit("people_m2", "people/m²"), ip: unit("people_ft2", "people/ft²") },
    airflow_per_person: { label: "airflow per person", factor: FT3_PER_M3 / 60, precision: { SI: 1, IP: 1 },
    si: unit("m3_h_person", "m³/h per person"), ip: unit("cfm_person", "cfm per person") },
    airflow_per_area: { label: "airflow per area", factor: FT3_PER_M3 / 60 / FT2_PER_M2, precision: { SI: 2, IP: 3 },
    si: unit("m3_h_m2", "m³/h per m²"), ip: unit("cfm_ft2", "cfm/ft²") },
    /* A Ventilator's electric efficiency: watt-hours per cubic metre moved, or watts per cfm, airflow's inverse. */
    electric_efficiency: { label: "electric efficiency", factor: 60 / FT3_PER_M3, precision: { SI: 2, IP: 2 },
    si: unit("wh_m3", "Wh/m³"), ip: unit("w_cfm", "W/cfm") },
    /* A Hot Water Tank's capacity: litres, or US gallons of 231 in³ each. */
    volume_l: { label: "liquid volume", factor: 1 / LITRES_PER_GALLON, precision: { SI: 1, IP: 1 },
    si: unit("l", "L", ["litre", "litres", "liter", "liters"]),
    ip: unit("gal", "gal", ["gallon", "gallons", "usgal"]) },
    /* A share stored as a fraction from 0 to 1 and read and entered as a percentage in either system (a Hot Water
       Heater's coverage): `scale` applies in both, where `factor` applies under IP only. */
    percent: { label: "percentage", scale: 100, precision: { SI: 1, IP: 1 }, si: unit("pct", "%", ["percent"]),
    ip: unit("pct", "%", ["percent"]) },
    /* A heat pump's rated capacity: kilowatts, or thousands of Btu per hour, as the Phius estimator takes it. */
    capacity: { label: "capacity", factor: BTU_H_PER_W, precision: { SI: 2, IP: 1 }, si: unit("kw", "kW"),
    ip: unit("kbtu_h", "kBtu/h", ["kbtuh", "mbh"]) },
    /* A fuel's CO2e per unit of site energy: grams per kilowatt-hour, or per thousand Btu, as WUFI-Passive shows it. */
    co2e_factor: { label: "CO2e factor", factor: 1 / BTU_H_PER_W, min: 0, precision: { SI: 1, IP: 1 },
    si: unit("g_kwh", "g/kWh"), ip: unit("g_kbtu", "g/kBtu") },
    /* A pump's electrical input and the thousands of hours it runs a year: watts and kilohours in both systems, as
       WUFI-Passive and METr take them, so only the regional number format applies. */
    electric_power: { label: "power", factor: 1, precision: { SI: 1, IP: 1 }, si: unit("w", "W"), ip: unit("w", "W") },
    kilohours: { label: "operation", factor: 1, precision: { SI: 2, IP: 2 }, si: unit("kh", "kh/yr"),
    ip: unit("kh", "kh/yr") },
    /* A fan's runtime in minutes a year, the same in both systems, as honeybee-ph and WUFI-Passive take it. */
    annual_minutes: { label: "runtime", factor: 1, precision: { SI: 1, IP: 1 }, si: unit("min", "min/yr"),
    ip: unit("min", "min/yr") },
    /* A recirculation pipe's hours a day, the same in both systems, as honeybee-ph's daily_period takes it. */
    hours_per_day: { label: "hours a day", factor: 1, precision: { SI: 1, IP: 1 }, si: unit("h_day", "h/day"),
    ip: unit("h_day", "h/day") },
    /* A Phius performance limit: an annual demand per floor area, a peak load per floor area, and a residential
       source energy limit per person, which Phius gives in kWh in both systems. Kilowatt-hours to thousands of Btu
       is watts to Btu per hour, so demand and load share radiation's factor. */
    energy_per_area: { label: "annual energy per area", factor: RADIATION_FACTOR, precision: { SI: 1, IP: 2 },
    si: unit("kwh_m2_yr", "kWh/(m² yr)", ["kWh/m²", "kWh/(m² a)"]),
    ip: unit("kbtu_ft2_yr", "kBtu/(ft² yr)", ["kBtu/ft²"]) },
    load_per_area: { label: "load per area", factor: RADIATION_FACTOR, precision: { SI: 1, IP: 2 },
    si: unit("w_m2", "W/m²"), ip: unit("btu_h_ft2", "Btu/(h ft²)") },
    energy_per_person: { label: "annual energy per person", factor: 1, precision: { SI: 0, IP: 0 },
    si: unit("kwh_person_yr", "kWh/(person yr)"), ip: unit("kwh_person_yr", "kWh/(person yr)") },
    /* A common area's plug loads a year per floor area, as Phius's N-7 table gives them in kWh/ft². */
    electricity_per_area: { label: "electricity per area", factor: 1 / FT2_PER_M2, precision: { SI: 1, IP: 2 },
    si: unit("kwh_m2", "kWh/m²"), ip: unit("kwh_ft2", "kWh/ft²") },
    /* A multifamily load in kWh a year, the same in both systems, as Phius asks for it. */
    annual_energy: { label: "annual energy", factor: 1, precision: { SI: 0, IP: 0 }, si: unit("kwh", "kWh/yr"),
    ip: unit("kwh", "kWh/yr") },
    /* A photovoltaic Array's nameplate capacity: kilowatts in both systems, as METr and WUFI-Passive take it. */
    electric_capacity: { label: "electric capacity", factor: 1, precision: { SI: 2, IP: 2 }, si: unit("kw", "kW"),
    ip: unit("kw", "kW") }
  };

  var DIMENSION_FORMATS = [
    { id: "mm", label: "Millimetres (mm)", system: "SI", displayDigits: 2, editDigits: 6 },
    { id: "cm", label: "Centimetres (cm)", system: "SI", displayDigits: 3, editDigits: 7 },
    { id: "m", label: "Metres (m)", system: "SI", displayDigits: 5, editDigits: 9 },
    { id: "in", label: "Decimal inches (in)", system: "IP", displayDigits: 3, editDigits: 6 },
    { id: "ft", label: "Decimal feet (ft)", system: "IP", displayDigits: 4, editDigits: 7 },
    { id: "ft-in", label: "Feet and inches (ft-in)", system: "IP", architectural: true },
    { id: "in-frac", label: "Fractional inches (in-frac)", system: "IP", architectural: true }
  ];
  var DIMENSION_BY_ID = {};
  var UNIT_ALIASES = {};
  DIMENSION_FORMATS.forEach(function (entry) { DIMENSION_BY_ID[entry.id] = entry; });

  function normalizeAlias(text) {
    return String(text).toLowerCase().replace(/²/g, "2").replace(/³/g, "3")
      .replace(/hr/g, "h").replace(/[\s·*\-()^°]/g, "");
  }
  function register(alias, entry) {
    var key = normalizeAlias(alias);
    (UNIT_ALIASES[key] = UNIT_ALIASES[key] || []).push(entry);
  }
  Object.keys(LENGTH_UNITS).forEach(function (id) {
    [id].concat(LENGTH_UNITS[id].aliases).forEach(function (alias) {
      register(alias, { quantity: "length", unit: id, label: "length" });
    });
  });
  Object.keys(QUANTITIES).forEach(function (id) {
    var definition = QUANTITIES[id];
    definition.id = id;
    if (definition.length) return;
    [definition.si, definition.ip].concat(definition.forms || []).forEach(function (entry) {
      [entry.id, entry.label].concat(entry.aliases).forEach(function (alias) {
        register(alias, { quantity: id, unit: entry.id, label: definition.label });
      });
    });
  });
  register("kg", { quantity: "mass", label: "mass" });

  /* The unit a text names for the expected quantity, or why it cannot be used. Lengths share one quantity. */
  function classifyUnit(text, quantityId) {
    var matches = UNIT_ALIASES[normalizeAlias(text)] || [];
    var expected = QUANTITIES[quantityId] && QUANTITIES[quantityId].length ? "length" : quantityId;
    var index;
    for (index = 0; index < matches.length; index += 1) {
      if (matches[index].quantity === expected) return { unit: matches[index].unit };
    }
    return matches.length ? { wrongLabel: matches[0].label } : {};
  }

  function toBase(value, field, definition) {
    return definition.length ? value * LENGTH_UNITS[field.unit || definition.si.id].metres : value;
  }
  function fromBase(value, field, definition) {
    return definition.length ? value / LENGTH_UNITS[field.unit || definition.si.id].metres : value;
  }

  function baseToUnit(base, definition, system) {
    if (definition.length) return base / LENGTH_UNITS[(system === "IP" ? definition.ip : definition.si).id].metres;
    if (definition.scale) return base * definition.scale;
    if (system !== "IP") return base;
    if (definition.reciprocal) return definition.reciprocal / base;
    return base * definition.factor + (definition.offset || 0);
  }
  function unitToBase(value, definition, system) {
    if (definition.scale) return value / definition.scale;
    if (system !== "IP") return value;
    if (definition.reciprocal) return definition.reciprocal / value;
    return (value - (definition.offset || 0)) / definition.factor;
  }

  function displayValue(value, field, system) {
    var definition = QUANTITIES[field.quantity];
    return baseToUnit(toBase(Number(value), field, definition), definition, system === "IP" ? "IP" : "SI");
  }

  function errorResult(code, message) { return { ok: false, code: code, message: message }; }
  function titleCase(text) { return text.charAt(0).toUpperCase() + text.slice(1); }

  var MESSAGES = {
    non_length_result: "The result must be a length.",
    double_unit: "A unit cannot follow a value that already has one.",
    division_by_zero: "Cannot divide by zero.",
    nonfinite: "Enter a finite number."
  };

  function numberFormatMessage(format) {
    var integer = format.groupSizes.length > 1 ?
      "12" + format.group + "34" + format.group + "567" : "1" + format.group + "200";
    return "Use \"" + format.decimal + "\" for decimals, as in " + integer + format.decimal + "5.";
  }

  function malformedLengthMessage(defaultUnit) {
    if (defaultUnit === "ft-in") return "Enter a length, for example 2' 6\", 30 in or 762 mm.";
    if (defaultUnit === "in-frac") return "Enter a length, for example 6-1/2\", 6.5 in or 165.1 mm.";
    if (defaultUnit === "in" || defaultUnit === "ft") return "Enter a length, for example 12, 1' 6\" or 1.2 m.";
    return "Enter a length, for example 1200, 1' 6\" or 1.2 m.";
  }

  function codeError(code, definition, settings) {
    if (code === "number_format") return errorResult(code, numberFormatMessage(settings.numberFormat));
    if (MESSAGES[code]) return errorResult(code, MESSAGES[code]);
    return errorResult("malformed",
      definition.length ? malformedLengthMessage(settings.defaultUnit) : "Enter a number.");
  }

  function unknownUnitError(text, definition) {
    var info = classifyUnit(text, definition.id);
    if (info.wrongLabel) return errorResult("wrong_quantity",
      "Expected " + (definition.length ? "a length" : definition.label) + "; " + text + " is a " + info.wrongLabel +
      " unit.");
    return errorResult("unsupported_unit", "\"" + text + "\" is not a supported unit" +
      (definition.length ? ". Use " + LENGTH_UNIT_LIST + "." : " for " + definition.label + "."));
  }

  return { METRES_PER_FOOT: METRES_PER_FOOT, METRES_PER_INCH: METRES_PER_INCH, MAX_INPUT_LENGTH: MAX_INPUT_LENGTH,
    SPACE_GROUPS: SPACE_GROUPS, LENGTH_UNITS: LENGTH_UNITS, LENGTH_UNIT_LIST: LENGTH_UNIT_LIST, QUANTITIES: QUANTITIES,
    DIMENSION_FORMATS: DIMENSION_FORMATS, DIMENSION_BY_ID: DIMENSION_BY_ID, normalizeAlias: normalizeAlias,
    classifyUnit: classifyUnit, toBase: toBase, fromBase: fromBase, baseToUnit: baseToUnit, unitToBase: unitToBase,
    displayValue: displayValue, errorResult: errorResult, titleCase: titleCase, MESSAGES: MESSAGES,
    numberFormatMessage: numberFormatMessage, malformedLengthMessage: malformedLengthMessage, codeError: codeError,
    unknownUnitError: unknownUnitError };
});
