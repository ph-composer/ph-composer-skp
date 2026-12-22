# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/grade_fixtures"

# `ph_composer.zones.grade.plan` and `grade.get` over Models of box-shaped Zones: which walls a grade cuts, which
# it leaves wholly Ground or Outdoors, and why one is left whole. Reads only.
class ZoneGradePlanTest < PhComposerTestCase
  include GradeFixtures

  Z = PhComposer::Zones
  BV = PhComposer::BuildingVersions
  # A quarter turn about the blue axis with the red axis mirrored, moved 100 m along red.
  TURNED_AND_MIRRORED = [0.0, -1.0, 0.0, 0.0, -1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0,
                         100.0 * INCHES, 0.0, 0.0, 1.0].freeze

  def setup
    super
    PhComposer.compose
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = PhComposer::API.connect(:session_id => @session.id)
  end

  def test_a_height_cuts_the_walls_it_crosses_and_reports_the_walls_wholly_on_each_side
    box("A", 100, [0, 0, 4, 3])
    box("B", 200, [10, 0, 14, 3], :bottom => -6.0, :top => -3.0)
    box("C", 300, [20, 0, 24, 3], :bottom => 5.0, :top => 8.0)

    value = plan("grade" => { "height_m" => 1.0 })
    rows = value.fetch("walls")

    assert_equal %w[cut cut cut cut ground ground ground ground outdoors outdoors outdoors outdoors],
                 rows.map { |row| row.fetch("result") }
    assert_equal [true] * 8 + [false] * 4, rows.map { |row| row.fetch("changes") }
    south = rows.first
    assert_equal [100], south.dig("reference", "zone_path")
    assert_equal "fac_A00000000003", south.dig("reference", "entity_id")
    assert_in_delta 4.0, south.fetch("below_area_m2"), 1.0e-9
    assert_in_delta 8.0, south.fetch("above_area_m2"), 1.0e-9
    assert_in_delta 4.0, south.fetch("line_m"), 1.0e-9
    assert_nil south.fetch("reason")
    assert_equal({ "cut" => 4, "ground" => 4, "outdoors" => 4, "exempt" => 0, "left" => 0, "changes" => 8,
                   "boundary_changes" => 4,
                   "unclassified" => 0, "floors_below" => [], "floors_below_total" => 0 },
                 value.fetch("summary").except("ground_wall_area_m2"))
    assert_in_delta 14.0 + 42.0, value.dig("summary", "ground_wall_area_m2"), 1.0e-9
  end

  def test_only_the_checked_zones_are_read
    box("A", 100, [0, 0, 4, 3])
    box("B", 200, [10, 0, 14, 3])

    rows = plan("grade" => { "height_m" => 1.0 },
                "zones" => [{ "zone_id" => "zon_BBBBBBBBBBBB", "zone_path" => [200] }]).fetch("walls")

    assert_equal [[200]] * 4, rows.map { |row| row.dig("reference", "zone_path") }
  end

  def test_surface_adiabatic_and_attached_zone_walls_are_untouched_and_unclassified_faces_counted
    group = box("A", 100, [0, 0, 4, 3])
    faces = group.entities.to_a.grep(Sketchup::Face)
    rewrite(faces[3], "boundary_condition" => "Adiabatic")
    rewrite(faces[4], "boundary_condition" => "AttachedZone", "attached_zone_id" => nil)
    Z::Faces::FACE_STORE.delete(faces[5])

    value = plan("grade" => { "height_m" => 1.0 })

    assert_equal ["fac_A00000000003"], value.fetch("walls").map { |row| row.dig("reference", "entity_id") }
    assert_equal 1, value.dig("summary", "unclassified")
  end

  def test_a_wall_left_out_stays_whole_and_one_taken_back_is_cut
    group = box("A", 100, [0, 0, 4, 3])
    south, east = group.entities.to_a.grep(Sketchup::Face)[2, 2]
    rewrite(south, "grade" => { "exempt" => true })
    rows = plan("grade" => { "height_m" => 1.0 }).fetch("walls")
    assert_equal [%w[exempt false], %w[cut true]], rows.first(2).map { |row| [row["result"], row["changes"].to_s] }

    east_reference = rows[1].fetch("reference")
    rows = plan("grade" => { "height_m" => 1.0 }, "exempt" => [east_reference],
                "include" => [rows[0].fetch("reference")]).fetch("walls")
    assert_equal [%w[cut true], %w[exempt true]], rows.first(2).map { |row| [row["result"], row["changes"].to_s] }
    assert_same east, group.entities.to_a.grep(Sketchup::Face)[3]
  end

  def test_a_face_to_leave_out_must_be_a_wall_of_the_run
    group = box("A", 100, [0, 0, 4, 3])
    roof = group.entities.to_a.grep(Sketchup::Face)[1]
    reference = { "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [100], "entity_path" => [roof.persistent_id],
                  "entity_id" => "fac_A00000000002" }

    result = query("grade" => { "height_m" => 1.0 }, "exempt" => [reference])

    assert_equal %w[refused validation.failed], result.values_at("status", "code")
  end

  def test_grade_keeps_its_touch_guard_even_when_solve_would_suppress_the_finding
    box("A", 100, [0, 0, 4, 3])
    box("B", 200, [3.99999, 0, 8, 3])

    walls = plan("grade" => { "height_m" => 1.0 }).fetch("walls")
    south = walls.find { |row| row.dig("reference", "entity_path") == [103] }
    assert_equal %w[left grade.touches_zone], [south.fetch("result"), south.dig("reason", "code")]
  end

  def test_each_reason_a_wall_is_left_whole
    box("L", 100, [0, 0, 4, 3], :locked => true)
    glued = box("G", 200, [10, 0, 14, 3])
    glue_window(glued, glued.entities.to_a.grep(Sketchup::Face)[2], [11, 0, 0.5], [12, 0, 1.5])
    box("T", 300, [20, 0, 24, 3])
    box("U", 400, [24, 0, 28, 3])
    holed = box("H", 500, [30, 0, 34, 3])
    south = holed.entities.to_a.grep(Sketchup::Face)[2]
    holed.entities.erase_entities(south)
    holed.entities << face(599, [[30, 0, 0], [34, 0, 0], [34, 0, 3], [30, 0, 3]], "H", 3, "Wall", "Outdoors",
                           :holes => [[[31, 0, 0.5], [31, 0, 2], [33, 0, 2], [33, 0, 0.5]]])

    rows = plan("grade" => { "height_m" => 1.0 }).fetch("walls").group_by { |row| row.dig("reference", "zone_path") }

    assert_equal ["target.locked"], rows.fetch([100]).map { |row| row.dig("reason", "code") }.uniq
    assert_equal ["grade.component_below", nil, nil, nil], rows.fetch([200]).map { |row| row.dig("reason", "code") }
    assert_equal "grade.touches_zone", rows.fetch([300]).find { |row| row.dig("reference", "entity_path") == [304] }
                                           .dig("reason", "code")
    assert_equal "grade.touches_zone", rows.fetch([400]).find { |row| row.dig("reference", "entity_path") == [406] }
                                           .dig("reason", "code")
    hole_row = rows.fetch([500]).find { |row| row.dig("reference", "entity_path") == [599] }
    assert_equal %w[left grade.wall_hole], [hole_row.fetch("result"), hole_row.dig("reason", "code")]
    assert(rows.values.flatten.select { |row| row.fetch("result") == "left" }.none? { |row| row.fetch("changes") })
  end

  # The grade rises between the window's sides: both lower corners are above it, the middle is not.
  def test_a_window_over_a_crest_in_the_grade_reaches_below_it
    group = box("G", 200, [10, 0, 14, 3])
    glue_window(group, group.entities.to_a.grep(Sketchup::Face)[2], [11, 0, 1.0], [13, 0, 2.0])
    terrain = terrain_group(900, [[8, -2, 11.5, 5, 0.5], [11.5, -2, 12.5, 5, 1.5], [12.5, -2, 16, 5, 0.5]])

    row = plan("grade" => { "surface" => [[terrain.persistent_id]] }).fetch("walls").first

    assert_equal %w[left grade.component_below], [row.fetch("result"), row.dig("reason", "code")]
  end

  # After a native split a Window stays glued to the original Face; it still counts on the wall it lies on.
  def test_a_window_glued_to_another_face_counts_on_the_wall_it_lies_on
    group = box("G", 200, [10, 0, 14, 3])
    faces = group.entities.to_a.grep(Sketchup::Face)
    glue_window(group, faces[3], [11, 0, 0.5], [12, 0, 1.5])

    rows = plan("grade" => { "height_m" => 1.0 }).fetch("walls")

    assert_equal ["grade.component_below", nil], rows.first(2).map { |row| row.dig("reason", "code") }
  end

  # A wall split on its diagonal: both triangles have the same box, and the window is in only one of them.
  def test_a_window_counts_only_on_the_piece_of_a_split_wall_it_lies_on
    group = box("G", 200, [10, 0, 14, 3])
    south = group.entities.to_a.grep(Sketchup::Face)[2]
    group.entities.erase_entities(south)
    group.entities << face(297, [[10, 0, 0], [14, 0, 0], [14, 0, 3]], "G", 7, "Wall", "Outdoors")
    group.entities << face(298, [[10, 0, 0], [14, 0, 3], [10, 0, 3]], "G", 8, "Wall", "Outdoors")
    upper = group.entities.to_a.find { |entity| entity.persistent_id == 298 }
    glue_window(group, upper, [13, 0, 0.4], [13.5, 0, 0.8])

    rows = plan("grade" => { "height_m" => 1.0 }).fetch("walls").to_h do |row|
      [row.dig("reference", "entity_path"), row.dig("reason", "code")]
    end

    assert_equal "grade.component_below", rows.fetch([297])
    assert_nil rows.fetch([298])
  end

  def test_a_window_above_the_line_leaves_its_wall_to_be_cut
    group = box("G", 200, [10, 0, 14, 3])
    glue_window(group, group.entities.to_a.grep(Sketchup::Face)[2], [11, 0, 1.2], [12, 0, 2.4])

    assert_equal "cut", plan("grade" => { "height_m" => 1.0 }).fetch("walls").first.fetch("result")
  end

  def test_a_drawn_surface_reports_walls_it_does_not_reach_and_walls_that_lean
    box("A", 100, [0, 0, 4, 3])
    leaning = Sketchup::Group.new(200, Sketchup::Entities.new([face(201, [[10, 0, 0], [14, 0, 0], [14, 1, 3],
                                                                          [10, 1, 3]], "B", 1, "Wall", "Outdoors")]))
    write_managed_zone(leaning, :id => "zon_BBBBBBBBBBBB", :name => "B", :faces => leaning.entities.to_a)
    @model.entities << leaning
    terrain = surface_group(900, [-2, -2, 3, 6], 1.0)

    rows = plan("grade" => { "surface" => [[terrain.persistent_id]] }).fetch("walls")
    reasons = rows.to_h { |row| [row.dig("reference", "entity_id"), row.dig("reason", "code")] }

    assert_equal "grade.surface_missing", reasons.fetch("fac_A00000000003")
    assert_equal "grade.surface_missing", reasons.fetch("fac_A00000000004")
    assert_nil reasons.fetch("fac_A00000000006")
    assert_equal "grade.wall_leans", reasons.fetch("fac_B00000000001")
  end

  def test_a_surface_at_the_root_or_in_the_active_version_is_read_and_one_in_another_version_refuses
    v1 = version_group(10_000, "bvr_111111111111", "V1")
    v2 = version_group(20_000, "bvr_222222222222", "V2")
    box("A", 100, [0, 0, 4, 3], :into => v1.entities)
    box("B", 200, [0, 0, 4, 3], :into => v2.entities)
    root = surface_group(900, [-2, -2, 6, 5], 1.0)
    inside = surface_group(910, [-2, -2, 6, 5], 1.0, :into => v1.entities)
    other = surface_group(920, [-2, -2, 6, 5], 1.0, :into => v2.entities)
    BV.write_state(@model, :active_id => "bvr_111111111111", :order => %w[bvr_111111111111 bvr_222222222222])

    [[root.persistent_id], [v1.persistent_id, inside.persistent_id]].each do |path|
      rows = plan("grade" => { "surface" => [path] }).fetch("walls")
      assert_equal [[10_000, 100]] * 4, rows.map { |row| row.dig("reference", "zone_path") }
      assert_equal ["cut"], rows.map { |row| row.fetch("result") }.uniq
    end
    refused = query("grade" => { "surface" => [[v2.persistent_id, other.persistent_id]] })
    assert_equal %w[refused target.not_found], refused.values_at("status", "code")
  end

  # A locked active version answers target.locked for every site path, one into another version too.
  def test_a_locked_active_version_reads_its_own_surface_and_not_another_versions
    v1 = version_group(10_000, "bvr_111111111111", "V1", :locked => true)
    v2 = version_group(20_000, "bvr_222222222222", "V2")
    box("A", 100, [0, 0, 4, 3], :into => v1.entities)
    inside = surface_group(910, [-2, -2, 6, 5], 1.0, :into => v1.entities)
    other = surface_group(920, [-2, -2, 6, 5], 1.0, :into => v2.entities)
    BV.write_state(@model, :active_id => "bvr_111111111111", :order => %w[bvr_111111111111 bvr_222222222222])
    inside_path = [v1.persistent_id, inside.persistent_id]
    other_path = [v2.persistent_id, other.persistent_id]

    rows = plan("grade" => { "surface" => [inside_path] }).fetch("walls")
    assert_equal ["target.locked"], rows.map { |row| row.dig("reason", "code") }.uniq
    refused = query("grade" => { "surface" => [other_path] })
    assert_equal %w[refused target.not_found], refused.values_at("status", "code")
    Z::Grade::Settings::DEFINITION.store.write(@model, "kind" => "surface", "height_m" => nil,
                                                       "surface_paths" => [inside_path, other_path])
    assert_equal [other_path], get.fetch("missing")
  end

  def test_a_surface_inside_a_zone_empty_or_only_upright_is_invalid
    zone = box("A", 100, [0, 0, 4, 3])
    upright = Sketchup::Group.new(900, Sketchup::Entities.new([
      Sketchup::Face.new(901, {}, :points => [[0, -5, 0], [4, -5, 0], [4, -5, 1]].map { |point| metres(point) })
    ]))
    @model.entities << upright

    [[[100, zone.entities.to_a.first.persistent_id]], [], [[900]]].each do |paths|
      assert_equal %w[refused grade.surface_invalid],
                   query("grade" => { "surface" => paths }).values_at("status", "code"), paths.inspect
    end
  end

  def test_a_surface_over_the_triangle_limit_refuses
    box("A", 100, [0, 0, 4, 3])
    terrain = surface_group(900, [-2, -2, 6, 5], 1.0)
    mesh = Struct.new(:count_polygons).new(Z::Grade::TRIANGLE_LIMIT + 1)
    terrain.entities.to_a.first.define_singleton_method(:mesh) { |_flags = 0| mesh }

    result = query("grade" => { "surface" => [[900]] })

    assert_equal %w[refused grade.surface_too_large], result.values_at("status", "code")
  end

  def test_a_zone_in_a_turned_and_mirrored_group_is_cut_at_world_height
    turn = Geom::Transformation.new(TURNED_AND_MIRRORED)
    wrapper = Sketchup::Group.new(50, Sketchup::Entities.new, :transformation => turn)
    box("A", 100, [0, 0, 4, 3], :into => wrapper.entities)
    @model.entities << wrapper

    rows = plan("grade" => { "height_m" => 1.0 }).fetch("walls")

    assert_equal ["cut"], rows.map { |row| row.fetch("result") }.uniq
    assert_in_delta 14.0, rows.sum { |row| row.fetch("below_area_m2") }, 1.0e-9
  end

  def test_floors_below_grade_and_outdoors_are_listed_and_left_alone
    group = box("A", 100, [0, 0, 4, 3])
    rewrite(group.entities.to_a.grep(Sketchup::Face).first, "boundary_condition" => "Outdoors")

    summary = plan("grade" => { "height_m" => 1.0 }).fetch("summary")

    assert_equal ["fac_A00000000001"], summary.fetch("floors_below").map { |reference| reference.fetch("entity_id") }
    assert_equal 1, summary.fetch("floors_below_total")
    assert_equal 0, plan("grade" => { "height_m" => 0.0 }).dig("summary", "floors_below_total")
  end

  # The corners stand below grade, but a pit in the surface under the middle of the Floor is lower than it.
  def test_a_floor_over_a_pit_in_the_surface_is_not_below_grade
    group = box("A", 100, [0, 0, 10, 10], :bottom => 0.5)
    rewrite(group.entities.to_a.grep(Sketchup::Face).first, "boundary_condition" => "Outdoors")
    ring = [[-2, -2, 12, 3, 1.0], [-2, 7, 12, 12, 1.0], [-2, 3, 3, 7, 1.0], [7, 3, 12, 7, 1.0]]
    terrain = terrain_group(900, ring + [[3, 3, 7, 7, 0.0]])
    flat = terrain_group(950, ring + [[3, 3, 7, 7, 1.0]])

    pit = plan("grade" => { "surface" => [[terrain.persistent_id]] }).fetch("summary")
    level = plan("grade" => { "surface" => [[flat.persistent_id]] }).fetch("summary")

    assert_equal [0, 1], [pit, level].map { |summary| summary.fetch("floors_below_total") }
  end

  # A shaft through the middle of the Floor, over a pit in the surface: the Floor round it is still below grade.
  def test_a_floor_round_a_shaft_over_a_pit_is_below_grade
    group = box("A", 100, [0, 0, 10, 10], :bottom => 0.5)
    group.entities.erase_entities(group.entities.to_a.grep(Sketchup::Face).first)
    group.entities << face(199, [[0, 10, 0.5], [10, 10, 0.5], [10, 0, 0.5], [0, 0, 0.5]], "A", 1, "Floor", "Outdoors",
                           :holes => [[[4, 4, 0.5], [6, 4, 0.5], [6, 6, 0.5], [4, 6, 0.5]]])
    ring = [[-2, -2, 12, 4, 1.0], [-2, 6, 12, 12, 1.0], [-2, 4, 4, 6, 1.0], [6, 4, 12, 6, 1.0]]
    terrain = terrain_group(900, ring + [[4, 4, 6, 6, 0.0]])

    summary = plan("grade" => { "surface" => [[terrain.persistent_id]] }).fetch("summary")

    assert_equal 1, summary.fetch("floors_below_total")
  end

  def test_results_pages_only_those_walls_and_the_summary_still_counts_every_wall
    group = box("A", 100, [0, 0, 4, 3])
    glue_window(group, group.entities.to_a.grep(Sketchup::Face)[2], [1, 0, 0.5], [2, 0, 1.5])

    value = plan("grade" => { "height_m" => 1.0 }, "results" => %w[left exempt])

    rows = value.fetch("walls").map { |row| [row["result"], row.dig("reason", "code")] }
    assert_equal [["left", "grade.component_below"]], rows
    assert_equal [1, 3], [value.fetch("total"), value.dig("summary", "cut")]
  end

  def test_walls_are_paged_and_the_summary_counts_every_wall
    box("A", 100, [0, 0, 4, 3])
    box("B", 200, [10, 0, 14, 3])

    first = plan("grade" => { "height_m" => 1.0 }, "limit" => 3)
    second = plan("grade" => { "height_m" => 1.0 }, "limit" => 3, "cursor" => first.fetch("next_cursor"))

    lengths = [first, second].map { |page| page.fetch("walls").length }
    assert_equal [3, 3, 8, 8], lengths + [first.fetch("total"), first.dig("summary", "cut")]
    assert_empty first.fetch("walls").map { |row| row.fetch("reference") } &
                 second.fetch("walls").map { |row| row.fetch("reference") }
  end

  def test_get_answers_the_saved_grade_and_the_surface_paths_that_no_longer_resolve
    assert_equal({ "grade" => Z::Grade::Settings::DEFAULTS, "missing" => [], "surface_label" => nil }, get)

    surface_group(900, [-2, -2, 6, 5], 1.0)
    saved = { "kind" => "surface", "height_m" => nil, "surface_paths" => [[900], [901]] }
    Z::Grade::Settings::DEFINITION.store.write(@model, saved)

    assert_equal({ "grade" => saved, "missing" => [[901]], "surface_label" => "1 Group" }, get)
  end

  def test_a_face_grade_value_is_exempt_or_one_side_of_a_cut
    base = { "id" => "fac_A00000000001", "schema_version" => 1, "face_type" => "Wall",
             "boundary_condition" => "Ground" }
    valid = [{ "exempt" => true }, { "cut_id" => "grc_Ab12Cd34Ef56", "side" => "below" }]
    invalid = [{ "exempt" => false }, { "cut_id" => "grc_Ab12Cd34Ef56" }, { "exempt" => true, "side" => "above" },
               { "cut_id" => "grc_1", "side" => "below" }, { "cut_id" => "grc_Ab12Cd34Ef56", "side" => "left" }]

    valid.each { |grade| assert_empty Z::Faces::Schema.problems(base.merge("grade" => grade)) }
    invalid.each { |grade| refute_empty Z::Faces::Schema.problems(base.merge("grade" => grade)), grade.inspect }
    refute_includes Z::Faces::ExportProjection::EXPORTED_FIELDS, "grade"
  end

  private

  def query(params, name = "ph_composer.zones.grade.plan")
    PhComposer::API.query(:context => @context, :name => name, :params => params)
  end

  def plan(params)
    result = query(params)
    assert_equal "completed", result.fetch("status"), result.inspect
    result.fetch("value")
  end

  def get
    result = query({}, "ph_composer.zones.grade.get")
    assert_equal "completed", result.fetch("status"), result.inspect
    result.fetch("value")
  end
end
