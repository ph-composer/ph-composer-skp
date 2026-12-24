/* Assemblies and Materials in Import from library (library/adapters.js, `registerImportKind`): their words, and an
   Assembly's Layers and air barrier as short lines. */
PhComposerUI.define("features/assemblies/library_import", ["library/adapters", "features/assemblies/editor_shared",
  "features/assemblies/form", "fields"], function (adapters, shared, AssemblyForm, fields) {
  "use strict";
  var ORIENTATIONS = { first_layer_outside: "First Layer outside", last_layer_outside: "Last Layer outside" };

  function choiceLabel(choices, value) {
    var found = choices.filter(function (choice) { return choice.value === (value || ""); })[0];
    return found ? found.label : String(value);
  }

  function length(value) { return shared.format(value, shared.DIMENSION); }

  /* What sets one Layer-Segment apart: its width where the Layer has several, and what its Material is there for. */
  function segmentFacts(segment, several) {
    var facts = [];
    if (several) facts.push(length(segment.width_mm) + " wide");
    if (segment.steel_stud_spacing_mm) facts.push("steel studs at " + length(segment.steel_stud_spacing_mm));
    if (segment.is_continuous_insulation) facts.push("continuous insulation");
    return facts.join(", ");
  }

  /* One line a Layer-Segment: the Layer's number on its first, the Material, the thickness and its facts. */
  function layerLines(layers, context) {
    var lines = [];
    layers.forEach(function (layer, layerIndex) {
      layer.segments.forEach(function (segment, segmentIndex) {
        var first = segmentIndex === 0;
        var several = layer.segments.length > 1;
        lines.push({ ids: first ? [layer.id, segment.id] : [segment.id], name: "Layer " + (layerIndex + 1),
          cells: [first ? String(layerIndex + 1) : "", context.name("materials", segment.material_id),
            first ? length(layer.thickness_mm) : "", segmentFacts(segment, several)] });
      });
    });
    return lines;
  }

  /* The barrier by its Layer's number. Layers that do not differ are not in the comparison, so they are read from
     the record here. */
  function airBarrier(barrier, context) {
    if (!barrier) return "None";
    var layers = context.values.layers || (context.record && context.record.layers) || [];
    var index = layers.map(function (layer) { return layer.id; }).indexOf(barrier.layer_id);
    return (index < 0 ? "" : "Layer " + (index + 1) + ", ") + barrier.face + " face";
  }

  adapters.registerImportKind({ kind: "assemblies", label: "Assemblies", one: "Assembly", order: 10,
    section: "ph_composer.assemblies.assemblies",
    uses: { "ph_composer.zones.faces.face": ["Face", "Faces"] },
    properties: [["Name", "name"], ["Type", "type"], ["Exterior", "exterior_condition"],
      ["Ventilated cladding", "ventilated_cladding"], ["Orientation", "orientation"], ["Layers", "layers"],
      ["Air barrier", "air_barrier"], ["Notes", "notes"], ["Datasheet links", "datasheet_links"]],
    compareRows: function (field, value, context) {
      if (field === "layers") return layerLines(value, context);
      if (field === "air_barrier") return airBarrier(value, context);
      if (field === "type") return choiceLabel(AssemblyForm.types, value);
      if (field === "exterior_condition") return choiceLabel(AssemblyForm.exteriors, value);
      if (field === "orientation") return ORIENTATIONS[value];
      return undefined;
    } });

  adapters.registerImportKind({ kind: "materials", label: "Materials", one: "Material", lead: "assemblies", order: 11,
    section: "ph_composer.assemblies.materials",
    uses: { "ph_composer.assemblies.assembly": ["Assembly", "Assemblies"] },
    properties: [["Name", "name"], ["Category", "category"], ["Conductivity", "conductivity_w_mk", fields.CONDUCTIVITY],
      ["Density", "density_kg_m3", fields.DENSITY], ["Specific heat", "specific_heat_j_kgk", fields.SPECIFIC_HEAT],
      ["Emissivity", "emissivity", fields.FRACTION], ["Color", "color"], ["Notes", "notes"],
      ["Datasheet links", "datasheet_links"]] });
  return {};
});
