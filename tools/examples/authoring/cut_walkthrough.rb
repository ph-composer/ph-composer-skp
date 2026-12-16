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
  # plan and then the plan of each Zone above it, in metres, as loops with the outer one first.
  # `expected_m2` is what `solve_plates` should find on the shared plane, one row per plan in the same
  # order: Surface areas and then the rest.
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
                          "expected_m2" => [[[72.0], [20.0]], [[72.0], []]] },
    # Two of the regions meet the third along parts of one side, and a strip is left over.
    "touching_regions" => { "plans" => [[[[0, 0], [12, 0], [12, 8], [0, 8]]], [[[0, 0], [6, 0], [6, 8], [0, 8]]],
                                        [[[6, 0], [10, 0], [10, 3], [6, 3]]], [[[6, 3], [10, 3], [10, 8], [6, 8]]]],
                            "expected_m2" => [[[12.0, 20.0, 48.0], [16.0]], [[48.0], []], [[12.0], []], [[20.0], []]] }
  }.freeze

  module_function

  # Every setup clears the whole Model first, so it runs only in a new, unsaved file.
  def unsaved_model
    Sketchup.active_model.tap do |model|
      raise "Open a new, unsaved file for this walkthrough." unless model.path.empty?
    end
  end

  # Nothing from the last case stays, its Building Version included.
  def start_over(model)
    model.entities.clear!
    PhComposer::BuildingVersions.delete_state(model)
  end

  # Two boxes meeting on the x = 5 m plane, offset in y so their shared wall is a partial overlap:
  # A spans y 0..4, B spans y 2..6, so they share y 2..4 over the full 3 m height.
  def setup
    model = unsaved_model
    model.start_operation("Cut walkthrough geometry", true)
    start_over(model)
    AuthoringExample.box(model.entities, "#{PREFIX}west", [0, 0, 0], 5000.mm, 4000.mm)
    AuthoringExample.box(model.entities, "#{PREFIX}east", [5000.mm, 2000.mm, 0], 4000.mm, 4000.mm)
    raise "SketchUp refused the walkthrough geometry." unless model.commit_operation

    author
  end

  # A box whose shared wall sits wholly inside the other's: C spans y 1..3 and z 0.5..2.5 against
  # the same plane, so the region it shares is an island in the larger wall.
  def setup_contained
    model = unsaved_model
    model.start_operation("Contained cut walkthrough geometry", true)
    start_over(model)
    AuthoringExample.box(model.entities, "#{PREFIX}west", [0, 0, 0], 5000.mm, 4000.mm)
    inner = AuthoringExample.box(model.entities, "#{PREFIX}east", [5000.mm, 1000.mm, 500.mm], 4000.mm, 2000.mm, 2000.mm)
    inner.name = "#{PREFIX}east"
    raise "SketchUp refused the walkthrough geometry." unless model.commit_operation

    author
  end

  # The lower Zone is `west`; the Zones above it are `east_1` and on, in the order of their plans.
  def setup_plates(name)
    model = unsaved_model
    model.start_operation("Stacked plates walkthrough geometry", true)
    start_over(model)
    lower, *above = PLATES.fetch(name).fetch("plans")
    prism(model.entities, "#{PREFIX}west", lower, 0)
    above.each_with_index { |loops, index| prism(model.entities, "#{PREFIX}east_#{index + 1}", loops, 3000.mm) }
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

  # Per Zone, in the order of the plans: the Surface areas on the z = 3 m plane, then every other area there.
  def plate_areas
    lower, above = placed_zones.partition { |group, _placed| group.name.end_with?("west") }
    (lower + above.sort_by { |group, _placed| group.name }).map do |group, placed|
      on_plane = group.entities.grep(Sketchup::Face).select do |face|
        face.vertices.all? { |vertex| (vertex.position.transform(placed).z - 3000.mm).abs < 0.001 }
      end
      paired, rest = on_plane.partition { |face| FACE_STORE.read(face)&.fetch("boundary_condition", nil) == "Surface" }
      [paired, rest].map { |faces| faces.map { |face| (face.area * 0.0254 * 0.0254).round(4) }.sort }
    end
  end

  # The walkthrough's Zone Groups, each with its placement in the Model. The first Make Zone moves them
  # into a Building Group, so they are looked for at every depth.
  def placed_zones(entities = Sketchup.active_model.entities, outside = Geom::Transformation.new)
    entities.grep(Sketchup::Group).flat_map do |group|
      placed = outside * group.transformation
      next [[group, placed]] if group.name.delete_prefix(PREFIX).match?(/\A(west|east)(_\d+)?\z/)

      placed_zones(group.entities, placed)
    end
  end

  def author
    client = Client.new
    placed_zones.each do |group, _placed|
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
    placed_zones.flat_map do |group, placed|
      group.entities.grep(Sketchup::Face).select do |face|
        face.vertices.all? { |vertex| (vertex.position.transform(placed).x - 5000.mm).abs < 0.001 }
      end
    end
  end

  class Client < AuthoringExample::Client; end
end
