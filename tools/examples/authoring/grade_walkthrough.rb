# frozen_string_literal: true

require_relative "client"

# A fresh-host walkthrough of what SketchUp makes when Split walls at grade cuts walls, for host rows GS01 to GS03,
# and runs it again, for GS05 (planning/features/unscheduled/grade-split/PLAN.md). Run it in a new, unsaved file,
# one bridge call per step:
#
#   uv run tools/hostkit/host_bridge.py eval \
#     'load "/absolute/path/to/ph-composer-skp/tools/examples/authoring/grade_walkthrough.rb"; GradeWalkthrough.setup'
#   uv run tools/hostkit/host_bridge.py eval 'GradeWalkthrough.split'          # the drawn grade
#   uv run tools/hostkit/host_bridge.py eval 'AuthoringExample.undo'
#   uv run tools/hostkit/host_bridge.py eval 'GradeWalkthrough.report'         # as setup left it
#   uv run tools/hostkit/host_bridge.py eval 'AuthoringExample.redo'
#   uv run tools/hostkit/host_bridge.py eval 'GradeWalkthrough.report'         # as split left it
#   uv run tools/hostkit/host_bridge.py eval 'GradeWalkthrough.split_height(1.4)'   # raised: joined, cut again
#   uv run tools/hostkit/host_bridge.py eval 'GradeWalkthrough.split_height(1.4)'   # the same: effect none
#   uv run tools/hostkit/host_bridge.py eval 'GradeWalkthrough.split_height(0.5)'   # lowered
#   uv run tools/hostkit/host_bridge.py eval 'GradeWalkthrough.split_height(-1.0)'  # off every wall: whole again
#
# Two Zones: a box on a sloped grade Face, and an L-shaped Zone on a grade with a step. Two Windows on the box's
# south wall stand above grade; one on its north wall reaches below it. One upright corner Edge of the box carries
# a dictionary, as a Thermal Bridge record does. Geometry and the Windows are drawn by Ruby; every PH-Composer edit
# goes through the public API. The Windows are glued components that cut an opening, not Window records.
module GradeWalkthrough
  PREFIX = "grade_walkthrough_"
  FACE_STORE = PhComposer::Zones::Faces::FACE_STORE
  EDGE_DICTIONARY = "ph_composer_walkthrough.edge"
  L_PLAN = [[10, 0], [18, 0], [18, 4], [13, 4], [13, 8], [10, 8]].freeze
  # The box's grade: z = 0.8 + 0.05 x, in metres.
  SLOPE = [0.8, 0.05].freeze
  # The L's grade: level at 0.6 m west of x = 15 m and at 1.4 m east of it.
  STEPS = [[9, 15, 0.6], [15, 20, 1.4]].freeze
  # [wall, x from, x to, z from, z to]: two above the box's grade, one across it.
  WINDOWS = [[:south, 1.0, 2.0, 1.6, 2.4], [:south, 3.5, 4.5, 1.6, 2.4], [:north, 2.0, 3.0, 0.5, 1.5]].freeze

  module_function

  def unsaved_model
    Sketchup.active_model.tap do |model|
      raise "Open a new, unsaved file for this walkthrough." unless model.path.empty?
    end
  end

  # Draws both Zones, makes and classifies them, then draws the grade surfaces, the Windows and the tagged Edge.
  def setup
    model = unsaved_model
    model.start_operation("Grade walkthrough geometry", true)
    model.entities.clear!
    PhComposer::BuildingVersions.delete_state(model)
    AuthoringExample.box(model.entities, "#{PREFIX}box", [0, 0, 0], 6000.mm, 4000.mm)
    prism(model.entities, "#{PREFIX}l", L_PLAN)
    raise "SketchUp refused the walkthrough geometry." unless model.commit_operation

    author
    model.start_operation("Grade walkthrough grade, Windows and Edge", true)
    sloped = surface(model.entities, "#{PREFIX}sloped") do |entities|
      entities.add_face([[-2, -2], [8, -2], [8, 6], [-2, 6]].map { |x, y| point(x, y, SLOPE[0] + (SLOPE[1] * x)) })
    end
    stepped = surface(model.entities, "#{PREFIX}stepped") do |entities|
      STEPS.each do |x0, x1, z|
        entities.add_face([[x0, -2], [x1, -2], [x1, 10], [x0, 10]].map { |x, y| point(x, y, z) })
      end
    end
    WINDOWS.each { |wall, *span| glue_window(wall, *span) }
    tag_corner_edge
    raise "SketchUp refused the walkthrough grade." unless model.commit_operation

    @surface = [[sloped.persistent_id], [stepped.persistent_id]]
    report.merge("plan" => plan)
  end

  # The split on the drawn grade, then what SketchUp made.
  def split
    run("grade" => { "surface" => @surface || surface_paths })
  end

  # A later split at a flat height. It joins the pieces of each earlier cut that still meet and cuts the wall at the
  # new height; the same height again changes nothing and adds no Undo step.
  def split_height(height_m)
    run("grade" => { "height_m" => height_m })
  end

  def plan
    Client.new.query("ph_composer.zones.grade.plan", "grade" => { "surface" => @surface || surface_paths },
                                                     "limit" => 100).fetch("value").fetch("summary")
  end

  def run(params)
    client = Client.new
    preview = client.preview("ph_composer.zones.grade.split", params)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = client.invoke("ph_composer.zones.grade.split", params, preview.fetch("proposal_digest"))
    seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    left = (result.dig("value", "left") || []).map { |row| row.values_at("reference", "reason") }
    { "split" => result.values_at("status", "code", "effect"), "seconds" => seconds.round(3),
      "message" => result["message"], "summary" => result.dig("value", "summary")&.except("floors_below"),
      "left" => left.map { |reference, reason| [reference.fetch("entity_id"), reason.fetch("code")] } }.merge(report)
  end

  # Every wall of both Zones, every Window's glue, the tagged Edges, and whether each Zone is still closed.
  # `Group#manifold?` reads false for a Group holding glued opening components however closed its Faces are, so a
  # Zone is closed here when every Edge directly in it bounds exactly two Faces: none open, none shared by three.
  def report
    zones = placed_zones
    walls = zones.flat_map do |group, placed|
      group.entities.grep(Sketchup::Face).filter_map do |face|
        record = FACE_STORE.read(face)
        next unless record && record["face_type"] == "Wall"

        gross = PhComposer::FaceCapture.call(face, placed).area_m2
        { "zone" => group.name.delete_prefix(PREFIX), "persistent_id" => face.persistent_id,
          "face_id" => record.fetch("id"), "boundary" => record["boundary_condition"], "grade" => record["grade"],
          "area_m2" => gross.round(4), "opened" => (face.area * 0.0254 * 0.0254) < gross - 0.01 }
      end
    end
    { "walls" => walls, "face_ids_unique" => walls.map { |wall| wall["face_id"] }.uniq.length == walls.length,
      "windows" => windows(zones), "tagged_edges" => tagged_edges(zones),
      "manifold" => zones.to_h { |group, _placed| [group.name.delete_prefix(PREFIX), closed?(group)] },
      "grade" => PhComposer::Zones::Grade::Settings.read(Sketchup.active_model) }
  end

  def closed?(group)
    group.entities.grep(Sketchup::Edge).all? { |edge| edge.faces.length == 2 }
  end

  def windows(zones)
    zones.flat_map do |group, _placed|
      group.entities.grep(Sketchup::ComponentInstance).map do |instance|
        host = instance.glued_to
        record = host.is_a?(Sketchup::Face) ? FACE_STORE.read(host) : nil
        { "persistent_id" => instance.persistent_id, "glued_to" => host&.persistent_id,
          "host_face_id" => record&.fetch("id"), "host_boundary" => record && record["boundary_condition"],
          "host_side" => record&.dig("grade", "side"),
          "origin_m" => instance.transformation.origin.to_a.map { |value| (value * 0.0254).round(6) } }
      end
    end
  end

  def tagged_edges(zones)
    edges = zones.flat_map do |group, _placed|
      group.entities.grep(Sketchup::Edge).select { |edge| edge.attribute_dictionary(EDGE_DICTIONARY) }
    end
    { "count" => edges.length, "total_length_m" => (edges.sum(&:length) * 0.0254).round(6) }
  end

  def author
    client = Client.new
    placed_zones.each do |group, _placed|
      target = { "parent_path" => [], "entity_ids" => [group.persistent_id], "name" => group.name.sub(PREFIX, "") }
      preview = client.preview("ph_composer.zones.make", target)
      client.invoke("ph_composer.zones.make", target, preview.fetch("proposal_digest"))
    end
    client.query("ph_composer.zones.all").dig("value", "zones").each do |zone|
      client.invoke("ph_composer.zones.faces.auto_classify", { "zone" => zone.fetch("reference") })
    end
  end

  def prism(entities, name, plan)
    group = entities.add_group
    group.name = name
    floor = group.entities.add_face(plan.map { |x, y| point(x, y, 0) })
    floor.reverse! if floor.normal.z.positive?
    floor.pushpull(-3000.mm)
    group
  end

  def surface(entities, name)
    group = entities.add_group
    group.name = name
    yield group.entities
    group
  end

  # A component with one rectangle, cutting an opening, glued to the box's wall. Its z axis is the wall's outward
  # normal, so it lies in the wall's plane.
  def glue_window(wall, x0, x1, z0, z1)
    box, placed = placed_zones.find { |group, _placed| group.name.end_with?("box") }
    model = Sketchup.active_model
    definition = model.definitions.add("#{PREFIX}window")
    definition.entities.add_face([0, 0, 0], [(x1 - x0).m, 0, 0], [(x1 - x0).m, (z1 - z0).m, 0], [0, (z1 - z0).m, 0])
    # The behaviour a Window Unit's definition has (Windows::Units::DefinitionWriter).
    behavior = definition.behavior
    behavior.is2d = true
    behavior.cuts_opening = true
    behavior.snapto = SnapTo_Arbitrary
    y, axis, origin_x = wall == :south ? [0.0, [1, 0, 0], x0] : [4.0, [-1, 0, 0], x1]
    normal = wall == :south ? [0, -1, 0] : [0, 1, 0]
    local = placed.inverse * Geom::Transformation.axes(point(origin_x, y, z0), axis, [0, 0, 1], normal)
    instance = box.entities.add_instance(definition, local)
    host = box.entities.grep(Sketchup::Face).find do |face|
      face.normal.transform(placed).y.round(6) == normal[1] && face.vertices.all? do |vertex|
        (vertex.position.transform(placed).y - y.m).abs < 0.001
      end
    end
    instance.glued_to = host
    raise "SketchUp did not glue the walkthrough Window to the #{wall} wall." unless instance.glued_to == host
  end

  # The box's upright Edge at x = 6 m, y = 0, crossed by the grade.
  def tag_corner_edge
    box, placed = placed_zones.find { |group, _placed| group.name.end_with?("box") }
    edge = box.entities.grep(Sketchup::Edge).find do |candidate|
      ends = [candidate.start, candidate.end].map { |vertex| vertex.position.transform(placed) }
      ends.all? { |position| (position.x - 6.m).abs < 0.001 && position.y.abs < 0.001 }
    end
    edge.set_attribute(EDGE_DICTIONARY, "record", "corner")
  end

  def surface_paths
    Sketchup.active_model.entities.grep(Sketchup::Group).select { |group| group.name.start_with?("#{PREFIX}s") }
            .sort_by(&:name).map { |group| [group.persistent_id] }
  end

  def point(x_m, y_m, z_m)
    Geom::Point3d.new(x_m.m, y_m.m, z_m.m)
  end

  # The walkthrough's Zone Groups, each with its placement. Make Zone moves them into a Building Group, so they
  # are looked for at every depth.
  def placed_zones(entities = Sketchup.active_model.entities, outside = Geom::Transformation.new)
    entities.grep(Sketchup::Group).flat_map do |group|
      placed = outside * group.transformation
      next [[group, placed]] if %w[box l].include?(group.name.delete_prefix(PREFIX))

      placed_zones(group.entities, placed)
    end
  end

  class Client < AuthoringExample::Client; end
end
