# frozen_string_literal: true

require_relative "client"

# A fresh-host walkthrough of what SketchUp actually does when the solver cuts a Face.
#
# The offline suite models a split so the record consequences can be tested. This measures the
# thing that model stands in for. Four questions it has to answer, because the implementation
# depends on all four:
#
#   1. Which resulting Face keeps the original native persistent id?
#   2. Does every resulting Face keep the dictionaries the original carried?
#   3. Does a shared region wholly inside a Face come back as one Face with a hole?
#   4. Is the whole cut, on both sides, one Undo step?
module CutWalkthrough
  PREFIX = "p1d_cut_"
  FACE_STORE = PhComposer::Zones::Faces::FACE_STORE
  L_PLAN = [[0, 0], [8, 0], [8, 4], [3, 4], [3, 8], [0, 8]].freeze
  SQUARE = [[0, 0], [10, 0], [10, 10], [0, 10]].freeze
  COURTYARD = [[4, 3], [6, 3], [6, 7], [4, 7]].freeze

  # Stacked Zones for the cuts the offline split model only assumes: each case is the lower Zone's
  # plan and the upper Zone's, in metres, as loops with the outer one first. `expected_m2` is what
  # `solve_plates` should find on the shared plane, as [lower, upper], Surface areas and then the rest.
  PLATES = {
    "l_on_rectangle" => { "plans" => [[L_PLAN], [[[0, 0], [6, 0], [6, 8], [0, 8]]]],
                          "expected_m2" => [[[36.0], [8.0]], [[36.0], [12.0]]] },
    "l_on_l" => { "plans" => [[L_PLAN], [[[4, 0], [8, 0], [8, 8], [2, 8], [2, 6], [4, 6]]]],
                  "expected_m2" => [[[2.0, 16.0], [26.0]], [[2.0, 16.0], [18.0]]] },
    "u_two_regions" => { "plans" => [[[[0, 0], [10, 0], [10, 8], [7, 8], [7, 3], [3, 3], [3, 8], [0, 8]]],
                                     [[[0, 4], [10, 4], [10, 10], [0, 10]]]],
                         "expected_m2" => [[[12.0, 12.0], [36.0]], [[12.0, 12.0], [36.0]]] },
    "courtyard_under_solid" => { "plans" => [[SQUARE, COURTYARD], [SQUARE]],
                                 "expected_m2" => [[[92.0], []], [[92.0], [8.0]]] },
    "courtyard_both" => { "plans" => [[SQUARE, COURTYARD], [[[0, 0], [8, 0], [8, 10], [0, 10]], COURTYARD]],
                          "expected_m2" => [[[72.0], [20.0]], [[72.0], []]] }
  }.freeze

  module_function

  # Two boxes meeting on the x = 5 m plane, offset in y so their shared wall is a partial overlap:
  # A spans y 0..4, B spans y 2..6, so they share y 2..4 over the full 3 m height.
  def setup
    model = Sketchup.active_model
    model.start_operation("Cut walkthrough geometry", true)
    model.entities.erase_entities(zone_groups) unless zone_groups.empty?
    AuthoringExample.box(model.entities, "#{PREFIX}west", [0, 0, 0], 5000.mm, 4000.mm)
    AuthoringExample.box(model.entities, "#{PREFIX}east", [5000.mm, 2000.mm, 0], 4000.mm, 4000.mm)
    raise "SketchUp refused the walkthrough geometry." unless model.commit_operation

    author
  end

  # A box whose shared wall sits wholly inside the other's: C spans y 1..3 and z 0.5..2.5 against
  # the same plane, so the region it shares is an island in the larger wall.
  def setup_contained
    model = Sketchup.active_model
    model.start_operation("Contained cut walkthrough geometry", true)
    model.entities.erase_entities(zone_groups) unless zone_groups.empty?
    AuthoringExample.box(model.entities, "#{PREFIX}west", [0, 0, 0], 5000.mm, 4000.mm)
    inner = AuthoringExample.box(model.entities, "#{PREFIX}east", [5000.mm, 1000.mm, 500.mm], 4000.mm, 2000.mm, 2000.mm)
    inner.name = "#{PREFIX}east"
    raise "SketchUp refused the walkthrough geometry." unless model.commit_operation

    author
  end

  # Clears the whole Model first: run it only in a new, empty file.
  def setup_plates(name)
    model = Sketchup.active_model
    raise "Open a new, unsaved file for this walkthrough." unless model.path.empty?

    model.start_operation("Stacked plates walkthrough geometry", true)
    model.entities.clear!
    PLATES.fetch(name).fetch("plans").zip(%w[west east]).each_with_index do |(loops, side), storey|
      prism(model.entities, "#{PREFIX}#{side}", loops, storey * 3000.mm)
    end
    raise "SketchUp refused the walkthrough geometry." unless model.commit_operation

    author
    plate_areas
  end

  def prism(entities, name, loops, base)
    group = entities.add_group
    group.name = name
    outer, hole = loops.map { |loop| loop.map { |x, y| [x * 1000.mm, y * 1000.mm, 0] } }
    floor = group.entities.add_face(outer)
    group.entities.add_face(hole).erase! if hole
    floor.reverse! if floor.normal.z.positive?
    floor.pushpull(-3000.mm)
    group.transformation = Geom::Transformation.new([0, 0, base])
  end

  # Solve, then what the shared plane holds in each Zone, beside what it should hold.
  def solve_plates(name)
    client = Client.new
    references = client.query("ph_composer.zones.all").dig("value", "zones").map { |zone| zone.fetch("reference") }
    result = client.invoke("ph_composer.zones.solve_adjacency", { "zones" => references })
    expected = PLATES.fetch(name).fetch("expected_m2")
    { "solve" => result.values_at("status", "code", "effect"), "message" => result.fetch("message"),
      "findings" => result.fetch("findings").map { |finding| finding.fetch("code") },
      "states" => client.query("ph_composer.zones.faces.all").dig("value", "faces")
                        .map { |face| face["adjacency_state"] }.compact.tally,
      "areas_m2" => plate_areas, "as_expected" => plate_areas == expected }
  end

  # Per Zone, lower first: the Surface areas on the z = 3 m plane, then every other area there.
  def plate_areas
    groups = Sketchup.active_model.entities.grep(Sketchup::Group).flat_map { |group| plate_zones(group) }
    groups.sort_by { |group, base| [base, group.persistent_id] }.map do |group, base|
      on_plane = group.entities.grep(Sketchup::Face).select do |face|
        face.vertices.all? { |vertex| (vertex.position.z + base - 3000.mm).abs < 0.001 }
      end
      paired, rest = on_plane.partition { |face| FACE_STORE.read(face)&.fetch("boundary_condition", nil) == "Surface" }
      [paired, rest].map { |faces| faces.map { |face| (face.area * 0.0254 * 0.0254).round(4) }.sort }
    end
  end

  # The walkthrough's Zone Groups with their height, whether or not Make Zone moved them into a Building.
  def plate_zones(group, base = 0)
    height = base + group.transformation.origin.z
    return [[group, height]] if %w[west east].include?(group.name)

    group.entities.grep(Sketchup::Group).flat_map { |child| plate_zones(child, height) }
  end

  def author
    client = Client.new
    zone_groups.each do |group|
      target = { "parent_path" => [], "entity_ids" => [group.persistent_id],
                 "name" => group.name.sub(PREFIX, "") }
      preview = client.preview("ph_composer.zones.make", target)
      client.invoke("ph_composer.zones.make", target, preview.fetch("proposal_digest"))
    end
    client.query("ph_composer.zones.all").dig("value", "zones").each do |zone|
      client.invoke("ph_composer.zones.faces.auto_classify", { "zone" => zone.fetch("reference") })
    end
    before
  end

  # Everything about the two walls that the cut might change, recorded before it runs.
  def before
    @before = shared_plane_faces.map { |face| snapshot(face) }
    { "walls" => @before }
  end

  def solve
    client = Client.new
    references = client.query("ph_composer.zones.all").dig("value", "zones").map { |zone| zone.fetch("reference") }
    params = { "zones" => references }
    preview = client.preview("ph_composer.zones.solve_adjacency", params)
    result = client.invoke("ph_composer.zones.solve_adjacency", params, preview.fetch("proposal_digest"))
    report.merge(
      "solve" => result.values_at("status", "code", "effect"),
      "pair_ids" => result.dig("value", "pair_ids"),
      "findings" => result.fetch("findings").map { |finding| finding.fetch("code") }
    )
  end

  # The four questions, answered from the Model as it now stands.
  def report
    after = shared_plane_faces.map { |face| snapshot(face) }
    kept = after.select { |row| @before.any? { |old| old.fetch("persistent_id") == row.fetch("persistent_id") } }
    {
      "wall_faces_before" => @before.length,
      "wall_faces_after" => after.length,
      "original_persistent_ids_surviving" => kept.map { |row| row.fetch("persistent_id") },
      "face_ids_reused" => kept.map { |row| row.fetch("face_id") } &
        @before.map { |row| row.fetch("face_id") },
      "every_piece_has_a_record" => after.all? { |row| row.fetch("face_id") },
      "every_piece_has_a_stamp" => after.all? { |row| row.fetch("stamped") },
      "payloads_kept" => after.map { |row| row.fetch("user_data") },
      "loop_counts" => after.map { |row| row.fetch("loops") },
      "areas_m2" => after.map { |row| row.fetch("area_m2") },
      "boundary_conditions" => after.map { |row| row.fetch("boundary_condition") }
    }
  end

  # Native Undo goes through the menu action, not through the Model: SketchUp has no Model#undo.
  # It runs on the UI queue, so read the result in a later call, never in this one.
  def undo
    AuthoringExample.undo
    report
  end

  def redo_last
    AuthoringExample.redo
    report
  end

  # Marks every wall Face on the shared plane, so the payload rule can be checked on the pieces.
  def mark_payloads
    shared_plane_faces.each_with_index do |face, index|
      record = FACE_STORE.read(face)
      next unless record

      FACE_STORE.write(face, record.merge("user_data" => { "firm.mark" => "wall-#{index}" }))
    end
    before
  end

  def snapshot(face)
    record = FACE_STORE.read(face)
    {
      "persistent_id" => face.persistent_id,
      "face_id" => record&.fetch("id", nil),
      "boundary_condition" => record && record["boundary_condition"],
      "stamped" => !PhComposer::Zones::STAMP_STORE.read(face).nil?,
      "user_data" => record ? record.fetch("user_data", {}) : nil,
      "loops" => face.loops.length,
      "area_m2" => (face.area * 0.0254 * 0.0254).round(4)
    }
  end

  # Faces on the x = 5 m plane, in either Zone: the wall the solver cuts and whatever it becomes.
  def shared_plane_faces
    zone_groups.flat_map do |group|
      offset = group.transformation.origin.x
      group.entities.grep(Sketchup::Face).select do |face|
        face.vertices.all? { |vertex| ((vertex.position.x + offset) - 5000.mm).abs < 0.001 }
      end
    end
  end

  def zone_groups
    Sketchup.active_model.entities.grep(Sketchup::Group)
            .select { |group| group.name.start_with?(PREFIX) || %w[west east].include?(group.name) }
  end

  class Client < AuthoringExample::Client; end
end
