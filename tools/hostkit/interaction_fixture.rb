# frozen_string_literal: true

require_relative "../examples/authoring/gesture_cost_walkthrough"
require_relative "../examples/authoring/windows_walkthrough"

# Creates a disposable benchmark Model through the same operations a user can invoke.
module PhComposerInteractionFixture
  BOX_COUNTS = [42, 167].freeze
  EDIT_GROUP = "Interaction edit target"

  module_function

  def build(boxes)
    model = Sketchup.active_model
    raise ArgumentError, "Use 42 or 167 boxes." unless BOX_COUNTS.include?(boxes)
    unless model && model.path.empty? && model.entities.to_a.empty? && Array(model.active_path).empty?
      raise "Build the interaction fixture in a new, empty, unsaved Model."
    end
    raise "Close the PH-Composer panel before building the fixture." if PhComposer::Panel.open?

    GestureCostWalkthrough.build(boxes)
    zone = target_zone
    place_window(zone)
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
    unit = windows.first
    paired = faces.count do |row|
      row.dig("values", "boundary_condition") == "Surface" && row["adjacency_state"] == "current"
    end
    unless windows.size == 1 && unit["host"] && unit["findings"].empty? && paired.even?
      raise "The benchmark Window host or reciprocal Face pairs did not read back."
    end

    scratch = Sketchup.active_model.entities.grep(Sketchup::Group).find { |group| group.name == EDIT_GROUP }
    raise "The native edit target is absent." unless scratch

    roof = target.call(:z, 3000.mm)
    west = target.call(:x, 0)
    {
      "zones" => GestureCostWalkthrough.zones.size,
      "faces" => faces.size,
      "reciprocal_pairs" => paired / 2,
      "zone_path" => [zone.persistent_id],
      "pick_face" => face_target(faces, zone, roof),
      "other_face" => face_target(faces, zone, west),
      "pick_face_edges" => roof.edges.map { |edge| [zone.persistent_id, edge.persistent_id] }.sort,
      "window" => unit.slice("reference", "host", "values"),
      "edit_group_path" => [scratch.persistent_id]
    }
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

  def place_window(zone)
    face = zone.entities.grep(Sketchup::Face).find do |wall|
      wall.vertices.all? { |vertex| vertex.position.y.abs < 0.001 }
    end
    host = face_target(GestureCostWalkthrough.read_faces, zone, face)
    type = WindowAuthoringWalkthrough.run.fetch("type_id")
    WindowAuthoringWalkthrough.invoke_checked(window_client, "units.place",
                                              "host" => host, "type_id" => type, "anchor" => "sill_center",
                                              "offsets" => { "x_m" => 1.5, "y_m" => 0.65 })
  end
end
