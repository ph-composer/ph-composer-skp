# frozen_string_literal: true

require_relative "mixed_use_fixture"

# The Window Type elements that export as opaque (#786), on the mixed-use fixture's Model: a door with a sidelight on
# the floor line of Retail Shop's east wall and three equal sleeves in its north wall. Loaded by hand for the native
# rows OE01 to OE05 after PhComposerMixedUseFixture.build!, through public PhComposer::API calls only. Development-only.
module PhComposerOpaqueElementsCheck
  Fixture = PhComposerMixedUseFixture
  ENTRY = "Synthetic entry"
  SLEEVE = "Synthetic sleeve"
  DOOR = { "export_as" => "opaque_door", "u_source" => "rated", "rated_u_w_m2k" => 1.2 }.freeze

  module_function

  # Creates and places both Types, then reads them back.
  def setup
    context = Fixture.connect
    glazing, frame = %w[glazings frames].map do |collection|
      records(context, collection).first.fetch("id")
    end
    entry = create_type(context, ENTRY, [1.0, 0.5], 2.1)
    door, sidelight = elements(context, entry).sort_by { |element| element.fetch("column_span") }
    glaze(context, entry, sidelight.fetch("id"), glazing, frame)
    set_export(context, entry, door.fetch("id"), DOOR)
    sleeve = create_type(context, SLEEVE, [1.0], 0.5)
    set_export(context, sleeve, elements(context, sleeve).first.fetch("id"), "export_as" => "through_wall_equipment")
    east = wall(context, :x, 6.0)
    north = wall(context, :y, 6.0)
    placements = [placement(east, entry, 2.0, 0.0)] + [1.0, 2.5, 4.0].map { |x| placement(north, sleeve, x, 0.5) }
    write(context, "ph_composer.windows.units.place", "placements" => placements)
    report
  end

  # What the drawn definitions, their host Faces and the export check say now.
  def report
    context = Fixture.connect
    types = [ENTRY, SLEEVE].to_h { |name| [name, type_named(context, name)] }
    areas = Fixture.query!(context, "ph_composer.windows.units.glazed_area_by_face").fetch("faces")
    units = Fixture.query!(context, "ph_composer.windows.units.all").fetch("units")
    preflight = PhComposer::API.export_preflight(:context => context).fetch("value").fetch("findings")
    { "panes" => types.transform_values { |type| panes(type.fetch("id")) },
      "u_values" => types.transform_values { |type| u_values(type) },
      "hosts" => areas.select { |row| row.fetch("opaque_element_area_m2").to_f.positive? }.map { |row| host(row) },
      "unit_findings" => units.flat_map { |unit| unit.fetch("findings").map { |finding| finding.fetch("code") } },
      "blocking" => preflight.select { |row| row["blocks_export"] }.map { |row| row.fetch("code") } }
  end

  # Sets what the placed door exports as, such as "window" or "through_wall_equipment", and reads the Model back.
  def door_as(choice)
    context = Fixture.connect
    type = type_named(context, ENTRY)
    door = type.fetch("values").fetch("elements").min_by { |element| element.fetch("column_span") }
    set_export(context, type.fetch("id"), door.fetch("id"), choice == "opaque_door" ? DOOR : { "export_as" => choice })
    report
  end

  # ---------------------------------------------------------------- authoring

  def write(context, name, params)
    Fixture.invoke!(context, Fixture.next_sequence, name, params).fetch("value")
  end

  def records(context, collection)
    Fixture.query!(context, "ph_composer.windows.#{collection}.all").fetch("records")
  end

  def type_named(context, name)
    records(context, "types").find { |row| row.dig("values", "name") == name }
  end

  def elements(context, type_id)
    records(context, "types").find { |row| row.fetch("id") == type_id }.fetch("values").fetch("elements")
  end

  def create_type(context, name, columns_m, height_m)
    id = write(context, "ph_composer.windows.types.create",
               "values" => { "name" => name, "columns_m" => [columns_m.first], "rows_m" => [height_m] }).fetch("id")
    columns_m.drop(1).each_with_index do |width, index|
      write(context, "ph_composer.windows.types.grid.insert",
            "id" => id, "axis" => "columns_m", "index" => index + 1, "value" => width, "expected_values" => {})
    end
    id
  end

  def glaze(context, type_id, element_id, glazing, frame)
    target = { "id" => type_id, "element_id" => element_id, "expected_values" => {} }
    write(context, "ph_composer.windows.types.grid.set_element_glazing", target.merge("glazing_id" => glazing))
    Fixture::SIDES.each do |side|
      write(context, "ph_composer.windows.types.grid.set_element_frame",
            target.merge("side" => side, "frame_id" => frame))
    end
    write(context, "ph_composer.windows.types.grid.set_element_operation",
          target.merge("operation" => { "type" => "fixed", "directions" => [] }))
  end

  def set_export(context, type_id, element_id, values)
    write(context, "ph_composer.windows.types.grid.set_element_export",
          { "id" => type_id, "element_id" => element_id, "expected_values" => {} }.merge(values))
  end

  def placement(face, type_id, x_m, y_m)
    { "host" => face.fetch("reference"), "type_id" => type_id, "anchor" => "sill_left",
      "offsets" => { "x_m" => x_m, "y_m" => y_m } }
  end

  # Retail Shop's wall whose points all have `value` metres on `axis`, `:x` or `:y`.
  def wall(context, axis, value)
    zone = Fixture.find_zone(context, "Retail Shop").dig("reference", "zone_id")
    drawn = Fixture.index_faces_by_pid
    faces = Fixture.query!(context, "ph_composer.zones.faces.all").fetch("faces")
    faces.find do |row|
      transform, face = drawn.fetch(row.dig("reference", "entity_path").last)
      row.dig("reference", "zone_id") == zone && face.vertices.all? do |vertex|
        (vertex.position.transform(transform).public_send(axis) * 0.0254 - value).abs < 0.001
      end
    end || raise("Retail Shop has no wall at #{value} m on axis #{axis}.")
  end

  # ---------------------------------------------------------------- reading back

  def panes(type_id)
    definition = Sketchup.active_model.definitions.find do |item|
      JSON.parse(item.get_attribute("ph_composer.window_definition", "record", "{}"))["window_type_id"] == type_id
    end
    definition.entities.grep(Sketchup::Face).map { |face| face.material.name }
  end

  def u_values(type)
    type.dig("display", "thermal").slice("uw_w_m2k", "u_opaque_w_m2k", "u_opaque_effective_w_m2k", "opaque_area_m2")
  end

  # The areas PH-Composer reads beside SketchUp's own Face area, which leaves out a cut that lies wholly inside the Face
  # (context/SKETCHUP_HOST_BEHAVIOR.md).
  def host(row)
    path = row.dig("reference", "zone_path") + row.dig("reference", "entity_path")
    face = PhComposer::OccurrencePath.entity_at(Sketchup.active_model, path)
    row.slice("gross_area_m2", "glazed_area_m2", "opaque_element_area_m2", "net_opaque_area_m2", "unit_count")
       .merge("face_id" => row.dig("reference", "entity_id"),
              "sketchup_face_area_m2" => (face.area * 0.0254 * 0.0254).round(4))
  end
end
