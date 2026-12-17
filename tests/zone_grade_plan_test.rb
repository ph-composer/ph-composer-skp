# frozen_string_literal: true

require_relative "test_helper"
require_relative "support/managed_zone_fixtures"

# `ph_composer.zones.grade.plan` and `grade.get` over Models of box-shaped Zones: which walls a grade cuts, which
# it leaves wholly Ground or Outdoors, and why one is left whole. Reads only.
class ZoneGradePlanTest < PhComposerTestCase
  include ManagedZoneFixtures

  Z = PhComposer::Zones
  BV = PhComposer::BuildingVersions
  INCHES = 1.0 / 0.0254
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
    assert_equal({ "cut" => 4, "ground" => 4, "outdoors" => 4, "exempt" => 0, "left" => 0, "boundary_changes" => 4,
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
    assert_equal({ "grade" => Z::Grade::Settings::DEFAULTS, "missing" => [] }, get)

    surface_group(900, [-2, -2, 6, 5], 1.0)
    saved = { "kind" => "surface", "height_m" => nil, "surface_paths" => [[900], [901]] }
    Z::Grade::Settings::DEFINITION.store.write(@model, saved)

    assert_equal({ "grade" => saved, "missing" => [[901]] }, get)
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

  def metres(point)
    Geom::Point3d.new(*point.map { |value| value * INCHES })
  end

  def face(persistent_id, loop_m, letter, number, face_type, boundary, holes: [])
    face = Sketchup::Face.new(persistent_id, {}, :points => loop_m.map { |point| metres(point) },
                                                 :holes => holes.map { |hole| hole.map { |point| metres(point) } })
    id = format("fac_%<letter>s%<number>011d", :letter => letter, :number => number)
    Z::Faces::FACE_STORE.write(face, "id" => id, "schema_version" => 1, "face_type" => face_type,
                                     "boundary_condition" => boundary)
    face
  end

  # A Zone that is a box between two heights: Floor (Ground), roof, then the walls south, east, north and west,
  # each facing out. Face persistent ids follow the Zone's, from 1.
  def box(letter, persistent_id, (x0, y0, x1, y1), bottom: 0.0, top: 3.0, into: @model.entities, locked: false)
    corners = [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]
    faces = [face(persistent_id + 1, corners.reverse.map { |x, y| [x, y, bottom] }, letter, 1, "Floor", "Ground"),
             face(persistent_id + 2, corners.map { |x, y| [x, y, top] }, letter, 2, "RoofCeiling", "Outdoors")]
    corners.zip(corners.rotate).each_with_index do |((ax, ay), (bx, by)), index|
      loop = [[ax, ay, bottom], [bx, by, bottom], [bx, by, top], [ax, ay, top]]
      faces << face(persistent_id + 3 + index, loop, letter, 3 + index, "Wall", "Outdoors")
    end
    group = Sketchup::Group.new(persistent_id, Sketchup::Entities.new(faces), :name => "Zone #{letter}",
                                                                              :locked => locked)
    write_managed_zone(group, :id => "zon_#{letter * 12}", :name => "Zone #{letter}", :faces => faces)
    into << group
    group
  end

  def rewrite(face, values)
    record = Z::Faces::FACE_STORE.read(face)
    Z::Faces::FACE_STORE.write(face, record.merge(values))
  end

  # A window glued to `host`: a component whose one Face spans the two world corners given, in metres.
  def glue_window(group, host, low, high)
    outline = [low, [high[0], low[1], low[2]], high, [low[0], low[1], high[2]]]
    definition = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([
      Sketchup::Face.new(group.persistent_id + 90, {}, :points => outline.map { |point| metres(point) })
    ]))
    instance = group.entities.add_instance(definition, Geom::Transformation.new)
    instance.glued_to = host
    instance
  end

  # A Group holding one level square Face at `height_m`, as a drawn grade surface.
  def surface_group(persistent_id, (x0, y0, x1, y1), height_m, into: @model.entities)
    points = [[x0, y0], [x1, y0], [x1, y1], [x0, y1]].map { |x, y| metres([x, y, height_m]) }
    square = Sketchup::Face.new(persistent_id + 1, {}, :points => points)
    group = Sketchup::Group.new(persistent_id, Sketchup::Entities.new([square]))
    into << group
    group
  end

  # A Group holding level rectangles [x0, y0, x1, y1, z], as a stepped grade surface.
  def terrain_group(persistent_id, rectangles)
    faces = rectangles.each_with_index.map do |(x0, y0, x1, y1, z), index|
      points = [[x0, y0], [x1, y0], [x1, y1], [x0, y1]].map { |x, y| metres([x, y, z]) }
      Sketchup::Face.new(persistent_id + 1 + index, {}, :points => points)
    end
    group = Sketchup::Group.new(persistent_id, Sketchup::Entities.new(faces))
    @model.entities << group
    group
  end

  def version_group(persistent_id, id, name, locked: false)
    record = JSON.generate("id" => id, "schema_version" => 1, "name" => name, "existing" => false, "locked" => locked,
                           "copied_from_id" => nil)
    dictionaries = { BV::VERSION_DICTIONARY => { "record" => record } }
    group = Sketchup::Group.new(persistent_id, Sketchup::Entities.new, dictionaries, :name => name)
    @model.entities << group
    group
  end
end
