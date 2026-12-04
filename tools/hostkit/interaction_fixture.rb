# frozen_string_literal: true

require_relative "../examples/authoring/gesture_cost_walkthrough"
require_relative "../examples/authoring/windows_walkthrough"

# Creates a disposable benchmark Model through the same operations a user can invoke.
module PhComposerInteractionFixture
  DENSE_BOXES = 250
  DENSE_RECORDS = 32
  BOX_COUNTS = [42, 167, DENSE_BOXES].freeze
  EDIT_GROUP = "Interaction edit target"

  module_function

  def build(boxes)
    model = Sketchup.active_model
    raise ArgumentError, "Use 42, 167 or #{DENSE_BOXES} boxes." unless BOX_COUNTS.include?(boxes)
    unless model && model.path.empty? && model.entities.to_a.empty? && Array(model.active_path).empty?
      raise "Build the interaction fixture in a new, empty, unsaved Model."
    end
    raise "Close the PH-Composer panel before building the fixture." if PhComposer::Panel.open?

    GestureCostWalkthrough.build(boxes)
    zones = GestureCostWalkthrough.zone_groups.first(boxes == DENSE_BOXES ? DENSE_RECORDS : 1)
    place_windows(zones)
    add_spaces_and_ventilators(model, zones) if boxes == DENSE_BOXES
    model.start_operation("Interaction edit target", true)
    AuthoringExample.box(model.entities, EDIT_GROUP, [-6000.mm, -6000.mm, 0], 3000.mm, 3000.mm)
    raise "The edit target operation did not commit." unless model.commit_operation

    readback
  end

  def readback
    zone = target_zone
    target = ->(axis, coordinate) do
      zone.entities.grep(Sketchup::Face).find do |face|
        face.vertices.all? { |vertex| (vertex.position.public_send(axis) - coordinate).abs < 0.001 }
      end
    end
    faces = GestureCostWalkthrough.read_faces
    windows = WindowAuthoringWalkthrough.query(window_client, "units.all", {}).dig("value", "units")
    unit = windows.find { |row| row.dig("host", "zone_path") == [zone.persistent_id] }
    counts = fixture_counts(faces, windows)
    paired = faces.count do |row|
      row.dig("values", "boundary_condition") == "Surface" && row["adjacency_state"] == "current"
    end
    unless unit && windows.all? { |row| row["host"] && row["findings"].empty? } && paired.even?
      raise "The benchmark Window host or reciprocal Face pairs did not read back."
    end

    scratch = Sketchup.active_model.entities.grep(Sketchup::Group).find { |group| group.name == EDIT_GROUP }
    raise "The native edit target is absent." unless scratch

    roof = target.call(:z, 3000.mm)
    west = target.call(:x, 0)
    counts.merge(
      "reciprocal_pairs" => paired / 2,
      "zone_path" => [zone.persistent_id],
      "pick_face" => face_target(faces, zone, roof),
      "other_face" => face_target(faces, zone, west),
      "pick_face_edges" => roof.edges.map { |edge| [zone.persistent_id, edge.persistent_id] }.sort,
      "window" => unit.slice("reference", "host", "values"),
      "edit_group_path" => [scratch.persistent_id]
    )
  end

  def fixture_counts(faces, windows)
    client = GestureCostWalkthrough::Client.new
    counts = {
      "zones" => GestureCostWalkthrough.zones(client).size, "faces" => faces.size, "window_units" => windows.size,
      "spaces" => checked_query(client, "ph_composer.spaces.all").fetch("spaces").size,
      "ventilators" => checked_query(client, "ph_composer.mechanical.ventilators.all").fetch("records").size
    }
    if counts.fetch("zones") == DENSE_BOXES
      unless faces.size > 1002 && counts.values_at("window_units", "spaces", "ventilators").all?(DENSE_RECORDS)
        raise "The larger benchmark fixture has incomplete Faces, Windows, Spaces or Ventilators."
      end
    elsif windows.size != 1
      raise "The smaller benchmark fixture must have one Window Unit."
    end
    counts
  end

  def target_zone
    GestureCostWalkthrough.zone_groups.find { |group| group.name == "#{GestureCostWalkthrough::PREFIX}0" }
  end

  def face_target(rows, zone, face)
    rows.find do |row|
      ref = row.fetch("reference")
      ref["zone_path"] == [zone.persistent_id] && ref["entity_path"] == [face.persistent_id]
    end.fetch("reference")
  end

  def window_client
    session = PhComposer::Sessions.current.id
    WindowAuthoringWalkthrough::Client.new(:context => PhComposer::API.connect(:session_id => session),
                                           :sequence => 0, :steps => [])
  end

  def south_wall(zone)
    zone.entities.grep(Sketchup::Face).find do |wall|
      wall.vertices.all? { |vertex| vertex.position.y.abs < 0.001 }
    end
  end

  def place_windows(zones)
    faces = GestureCostWalkthrough.read_faces
    type = WindowAuthoringWalkthrough.run.fetch("type_id")
    client = window_client
    zones.each do |zone|
      host = face_target(faces, zone, south_wall(zone))
      WindowAuthoringWalkthrough.invoke_checked(client, "units.place",
                                                "host" => host, "type_id" => type, "anchor" => "sill_center",
                                                "offsets" => { "x_m" => 1.5, "y_m" => 0.65 })
    end
  end

  # Labelled geometry setup at the Model root. The floor outlines are inside each
  # Zone's footprint and above its envelope Floor, so they cannot split that Face.
  def space_outlines(model, zones)
    corners = [[1, 1], [2, 1], [2, 2], [1, 2]]
    model.start_operation("Interaction Space outlines", true)
    paths = zones.map do |zone|
      points = corners.map do |x, y|
        Geom::Point3d.new(x.m, y.m, 0.5.m).transform(zone.transformation)
      end
      [model.entities.add_face(points).persistent_id]
    end
    raise "The Space outline operation did not commit." unless model.commit_operation

    paths
  end

  def add_spaces_and_ventilators(model, zones)
    client = GestureCostWalkthrough::Client.new
    zone_refs = GestureCostWalkthrough.zones(client).to_h { |row| [row.fetch("zone_path"), row] }
    zones.zip(space_outlines(model, zones)).each_with_index do |(zone, path), index|
      reference = zone_refs.fetch([zone.persistent_id])
      invoke_checked(client, "ph_composer.spaces.create",
                     "zone" => reference, "faces" => [path], "name" => "Benchmark Space #{index + 1}")
      ventilator = invoke_checked(client, "ph_composer.mechanical.ventilators.create",
                                  "values" => { "name" => "Benchmark ERV #{index + 1}" })
      invoke_checked(client, "ph_composer.mechanical.serves.assign",
                     "zones" => [{ "reference" => reference }], "item_id" => ventilator.fetch("id"),
                     "slot" => "ventilator_id")
    end
  end

  def checked_query(client, name)
    outcome = client.query(name)
    raise "#{name} failed: #{outcome['code']}" unless outcome["status"] == "completed"

    outcome.fetch("value")
  end

  def invoke_checked(client, name, params)
    outcome = client.invoke(name, params)
    raise "#{name} failed: #{outcome['code']}: #{outcome['message']}" unless outcome["effect"] == "committed"

    outcome.fetch("value")
  end
end
