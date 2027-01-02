# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/grade_fixtures"

# Split walls at grade run again: the pieces of an earlier cut joined into one outline (Zones::Grade::Rejoin), and
# `ph_composer.zones.grade.split` joining them and cutting at the new grade, with each record kept on its side.
class ZoneGradeRejoinTest < PhComposerTestCase
  include GradeFixtures

  Z = PhComposer::Zones
  REJOIN = Z::Grade::Rejoin
  STORE = Z::Faces::FACE_STORE
  ACTION = "ph_composer.zones.grade.split"
  TOLERANCE = Z::Adjacency::POINT_TOLERANCE_M
  SOUTH = [0.0, -1.0, 0.0].freeze

  def setup
    super
    PhComposer.compose
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = PhComposer::API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def teardown
    Sketchup::Entities.merge_survivor = nil
    super
  end

  # Pure: the outline.

  def test_two_pieces_sharing_the_old_line_join_into_the_wall_without_its_ends
    below = piece([[0, 0, 0], [4, 0, 0], [4, 0, 1], [0, 0, 1]])
    above = piece([[0, 0, 1], [4, 0, 1], [4, 0, 3], [0, 0, 3]])

    loops = REJOIN.outline([below, above], TOLERANCE)

    assert_equal 1, loops.length
    assert_equal [[0, 0, 0], [0, 0, 3], [4, 0, 0], [4, 0, 3]], loops.first.map { |point| point.map(&:round) }.sort
  end

  # The line stepped at x = 2, so the pieces share only part of each side they meet along.
  def test_pieces_cut_along_a_step_join_where_they_share_only_part_of_a_side
    below = piece([[0, 0, 0], [4, 0, 0], [4, 0, 2], [2, 0, 2], [2, 0, 1], [0, 0, 1]])
    above = piece([[0, 0, 1], [2, 0, 1], [2, 0, 2], [4, 0, 2], [4, 0, 3], [0, 0, 3]])

    loops = REJOIN.outline([below, above], TOLERANCE)

    assert_equal 1, loops.length
    assert_equal 4, loops.first.length
    assert_in_delta 12.0, PhComposer::FaceGeometry.area_m2(loops), 1.0e-9
  end

  def test_a_hole_wholly_in_one_piece_stays_in_the_joined_wall
    below = piece([[0, 0, 0], [4, 0, 0], [4, 0, 1], [0, 0, 1]])
    above = piece([[0, 0, 1], [4, 0, 1], [4, 0, 3], [0, 0, 3]], :holes => [[[1, 0, 1.5], [1, 0, 2.5], [3, 0, 2.5],
                                                                            [3, 0, 1.5]]])

    loops = REJOIN.outline([below, above], TOLERANCE)

    assert_equal [4, 4], loops.map(&:length)
    assert_in_delta 10.0, PhComposer::FaceGeometry.area_m2(loops), 1.0e-9
  end

  def test_pieces_that_meet_only_at_a_corner_or_lie_in_two_planes_are_not_one_wall
    corner = [piece([[0, 0, 0], [2, 0, 0], [2, 0, 1], [0, 0, 1]]), piece([[2, 0, 1], [4, 0, 1], [4, 0, 2], [2, 0, 2]])]
    planes = [piece([[0, 0, 0], [4, 0, 0], [4, 0, 1], [0, 0, 1]]),
              piece([[0, 0.5, 1], [4, 0.5, 1], [4, 0.5, 3], [0, 0.5, 3]])]

    assert_nil REJOIN.outline(corner, TOLERANCE)
    assert_nil REJOIN.outline(planes, TOLERANCE)
  end

  # Pure: whose record each new piece takes.

  def test_each_new_piece_takes_the_old_piece_on_its_side_it_overlaps_most_and_a_second_is_a_copy
    members = [REJOIN::Member.new(:side => "below", :loops_uw => [rectangle(0, 0, 4, 1)]),
               REJOIN::Member.new(:side => "above", :loops_uw => [rectangle(0, 1, 1, 3)]),
               REJOIN::Member.new(:side => "above", :loops_uw => [rectangle(1, 1, 4, 3)])]
    below = [[rectangle(0, 0, 4, 2)]]
    above = [[rectangle(0, 2, 1, 3)], [rectangle(1, 2, 4, 3)]]

    sources = REJOIN.sources(below, above, members)

    assert_equal [["below", 0, 0, true], ["above", 0, 1, true], ["above", 1, 2, true]],
                 sources.map { |source| source.to_h.values_at(:side, :shape, :member, :keeps_id) }
    sources = REJOIN.sources(below, [[rectangle(0, 2, 2, 3)], [rectangle(2, 2, 4, 3)]], members.first(2))
    assert_equal [true, true, false], sources.map(&:keeps_id)
  end

  # Run again.

  def test_raising_the_grade_joins_each_cut_wall_and_cuts_it_again_with_each_id_on_its_side
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    before = sides(group)

    result = split("grade" => { "height_m" => 2.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 4, result.dig("value", "summary", "cut")
    assert_equal 10, faces(group).length
    assert_equal before.transform_values(&:keys), sides(group).transform_values(&:keys)
    below = walls(group).select { |record| record.dig("grade", "side") == "below" }
    assert_in_delta 28.0, area(group, below), 1.0e-6
    assert_empty duplicate_ids(group)
  end

  def test_lowering_the_grade_off_the_wall_leaves_each_wall_one_outdoors_face_with_the_record_from_above
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    above_ids = walls(group).select { |record| record.dig("grade", "side") == "above" }.map { |r| r.fetch("id") }

    result = split("grade" => { "height_m" => -1.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 6, faces(group).length
    assert_equal above_ids.sort, walls(group).map { |record| record.fetch("id") }.sort
    assert_equal [["Outdoors", nil]], walls(group).map { |record| record.values_at("boundary_condition", "grade") }.uniq
    removed = result.fetch("affected").select { |change| change.fetch("change") == "removed" }
    assert_equal 4, removed.length
  end

  def test_different_assemblies_above_and_below_stay_on_their_sides
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    faces(group).each do |face|
      side = STORE.read(face).dig("grade", "side")
      rewrite(face, "assembly_id" => side == "below" ? "asm_below0000000" : "asm_above0000000") if side
    end

    split("grade" => { "height_m" => 2.5 })

    assert_equal({ "below" => ["asm_below0000000"], "above" => ["asm_above0000000"] },
                 walls(group).group_by { |record| record.dig("grade", "side") }
                             .transform_values { |records| records.map { |r| r.fetch("assembly_id") }.uniq })
  end

  # The grade rises over the middle of the wall above its top, giving two pieces above; a flat grade then gives one.
  def test_three_pieces_become_two_and_the_id_no_piece_keeps_goes
    group = box("A", 100, [0, 0, 4, 3])
    terrain = terrain_group(900, [[-2, -2, 1, 5, 0.5], [1, -2, 3, 5, 3.5], [3, -2, 6, 5, 0.5]])
    split("grade" => { "surface" => [[terrain.persistent_id]] })
    south = faces(group).find { |face| face.persistent_id == 103 }
    cut_id = STORE.read(south).dig("grade", "cut_id")
    old = walls(group).select { |record| record.dig("grade", "cut_id") == cut_id }.map { |r| r.fetch("id") }
    assert_equal 3, old.length

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    pieces = walls(group).select { |record| (record.fetch("id") == "fac_A00000000003") || old.include?(record["id"]) }
    assert_equal({ "above" => 1, "below" => 1 }, pieces.map { |record| record.dig("grade", "side") }.tally)
    assert_equal 1, pieces.map { |record| record.dig("grade", "cut_id") }.uniq.length
    assert_equal 1, (old - pieces.map { |record| record.fetch("id") }).length
    assert_empty duplicate_ids(group)
  end

  def test_a_piece_since_set_to_adiabatic_is_not_joined
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    south_below = pieces_of(group, 103).find { |face| STORE.read(face).dig("grade", "side") == "below" }
    rewrite(south_below, "boundary_condition" => "Adiabatic")

    split("grade" => { "height_m" => 2.0 })

    assert_equal "Adiabatic", STORE.read(south_below).fetch("boundary_condition")
    assert_includes faces(group), south_below
    assert_equal 11, faces(group).length
  end

  def test_a_record_on_the_old_line_leaves_the_wall_in_its_pieces
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    south = pieces_of(group, 103)
    line = group.entities.to_a.grep(Sketchup::Edge).find { |edge| (edge.faces & south).length == 2 }
    line.set_attribute("ph_composer.thermal_bridge", "record", "{}")

    result = split("grade" => { "height_m" => 2.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal ["grade.line_assigned"], result.dig("value", "left").map { |row| row.dig("reason", "code") }
    assert_equal south.map(&:persistent_id), result.dig("value", "left", 0, "joins")
                                                   .map { |reference| reference.fetch("entity_path").last }
    assert_equal south, pieces_of(group, 103)
  end

  def test_a_face_id_a_record_may_name_is_not_removed_and_the_wall_stays_in_its_pieces
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    ids = walls(group).map { |record| record.fetch("id") }
    store = Z::ZONE_STORE
    store.write(group, store.read(group).merge("extension_data" => { "opaque.fixture" => { "payload" => {} } }))

    result = split("grade" => { "height_m" => -1.0 })

    assert_equal "completed", result.fetch("status"), result.inspect
    assert_equal ["copy.rule_missing"], result.dig("value", "left").map { |row| row.dig("reason", "code") }.uniq
    assert_equal ids.sort, walls(group).map { |record| record.fetch("id") }.sort
  end

  def test_a_face_id_another_record_names_is_not_removed_and_the_wall_stays_in_its_pieces
    register_extension(NAMING_EXTENSION)
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    below = pieces_of(group, 103).find { |face| STORE.read(face).dig("grade", "side") == "below" }
    named = STORE.read(below).fetch("id")
    store = Z::ZONE_STORE
    envelope = NAMING_EXTENSION.envelope("face" => named)
    store.write(group, store.read(group).merge("extension_data" => { NAMING_EXTENSION.namespace => envelope }))

    result = split("grade" => { "height_m" => -1.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal ["reference.in_use"], result.dig("value", "left").map { |row| row.dig("reason", "code") }
    assert_equal named, STORE.read(below).fetch("id")
    assert_equal 2, pieces_of(group, 103).length
    assert_equal 7, faces(group).length
  end

  def test_a_grade_moved_by_five_millimetres_cuts_again
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })

    result = split("grade" => { "height_m" => 1.005 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    below = walls(group).select { |record| record.dig("grade", "side") == "below" }
    assert_in_delta 14.07, area(group, below), 1.0e-6
  end

  def test_a_stepped_surface_run_twice_changes_nothing_the_second_time
    box("A", 100, [0, 0, 4, 3])
    terrain = terrain_group(900, [[-2, -2, 2, 5, 0.5], [2, -2, 6, 5, 1.5]])
    split("grade" => { "surface" => [[terrain.persistent_id]] })

    result = split("grade" => { "surface" => [[terrain.persistent_id]] })

    assert_equal %w[completed none], result.values_at("status", "effect")
  end

  def test_pieces_whose_old_line_also_bounds_a_third_face_are_cut_as_they_stand
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    south = pieces_of(group, 103)
    below = south.find { |face| STORE.read(face).dig("grade", "side") == "below" }
    kept = STORE.read(below)
    third = add_third_face(group, south)
    line = group.entities.to_a.grep(Sketchup::Edge).find { |edge| edge.faces.include?(third) }

    result = split("grade" => { "height_m" => 2.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_includes faces(group), third
    assert_includes group.entities.to_a, line
    assert_equal kept, STORE.read(below)
    assert_equal 4, result.dig("value", "summary", "cut")
  end

  def test_the_join_refuses_an_old_line_that_bounds_a_third_face_and_erases_nothing
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    south = pieces_of(group, 103)
    third = add_third_face(group, south)
    occurrences = south.map do |face|
      Z::FaceOccurrence.new(:entity => face, :transform => Geom::Transformation.new, :entities => group.entities)
    end
    edges = group.entities.to_a.grep(Sketchup::Edge).length

    error = assert_raises(PhComposer::CodedError) { Z::FaceSplit.join(occurrences, [[[0, 0, 0]]]) }

    assert_equal "geometry.split_failed", error.code
    assert_equal edges, group.entities.to_a.grep(Sketchup::Edge).length
    assert_includes faces(group), third
  end

  def test_leaving_out_a_wall_that_was_cut_joins_it_outdoors
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    below = pieces_of(group, 103).find { |face| STORE.read(face).dig("grade", "side") == "below" }

    split("grade" => { "height_m" => 1.0 }, "exempt" => [face_reference(group, below)])

    south = faces(group).select { |face| STORE.read(face).fetch("id") == "fac_A00000000003" }
    assert_equal 1, south.length
    assert_equal [{ "exempt" => true }, "Outdoors"], STORE.read(south.first).values_at("grade", "boundary_condition")
    assert_in_delta 12.0, area(group, [STORE.read(south.first)]), 1.0e-6
    assert_equal 9, faces(group).length
  end

  def test_records_follow_their_sides_whichever_face_the_host_keeps_when_the_line_is_erased
    %i[first last new].each do |survivor|
      Sketchup::Entities.merge_survivor = survivor
      group = box("A", 100, [0, 0, 4, 3])
      split("grade" => { "height_m" => 1.0 })
      before = sides(group)

      result = split("grade" => { "height_m" => 2.0 })

      assert_equal "committed", result.fetch("effect"), "#{survivor}: #{result.inspect}"
      assert_equal before.transform_values(&:keys), sides(group).transform_values(&:keys), survivor
      @model.entities.erase_entities(group)
    end
  end

  def test_a_window_above_both_lines_stays_glued_to_the_piece_above_and_unmoved
    group = box("G", 200, [10, 0, 14, 3])
    window = glue_window(group, faces(group)[2], [11, 0, 2.2], [12, 0, 2.8])
    matrix = window.transformation.to_a
    split("grade" => { "height_m" => 1.0 })

    result = split("grade" => { "height_m" => 2.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal %w[Outdoors above], STORE.read(window.glued_to).values_at("boundary_condition")
                                          .push(STORE.read(window.glued_to).dig("grade", "side"))
    assert_includes faces(group), window.glued_to
    assert_equal matrix, window.transformation.to_a
  end

  def test_one_undo_returns_the_pieces_of_the_earlier_cut
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    before = snapshot(group)

    split("grade" => { "height_m" => 2.0 })
    @model.undo

    assert_equal before, snapshot(live(group))
  end

  def test_a_thermal_bridge_on_a_corner_heals_when_the_wall_is_whole_again
    group = box("A", 100, [0, 0, 4, 3])
    dictionaries = { "ph_composer.thermal_bridge" => { "record" => "{}" } }
    group.entities << Sketchup::Edge.new(190, metres([4, 0, 0]), metres([4, 0, 3]), dictionaries)
    split("grade" => { "height_m" => 1.0 })
    split("grade" => { "height_m" => 2.0 })
    assert_equal [2, 3.0], tagged(group)

    split("grade" => { "height_m" => -1.0 })

    assert_equal [1, 3.0], tagged(group)
  end

  def test_a_thermal_bridge_assigned_to_only_one_half_of_a_corner_keeps_the_wall_in_its_pieces
    group = box("A", 100, [0, 0, 4, 3])
    group.entities << Sketchup::Edge.new(190, metres([4, 0, 0]), metres([4, 0, 3]))
    split("grade" => { "height_m" => 1.0 })
    new_half = group.entities.to_a.grep(Sketchup::Edge).find do |edge|
      edge.persistent_id != 190 &&
        (edge.start.position.x * 0.0254 - 4.0).abs < 1.0e-6 &&
        (edge.end.position.x * 0.0254 - 4.0).abs < 1.0e-6
    end
    refute_nil new_half
    new_half.set_attribute("ph_composer.thermal_bridge", "record", "{}")

    result = split("grade" => { "height_m" => -1.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    # South and east walls meet corner (4, 0, 1); both stay in their pieces so healing does not drop the record.
    assert_equal %w[grade.line_assigned grade.line_assigned],
                 result.dig("value", "left").map { |row| row.dig("reason", "code") }
    assert(result.dig("value", "left").all? { |row| row.dig("reason", "message").include?("perimeter Edge") })
    assert_equal [1, 2.0], tagged(group)
  end

  def test_an_assigned_east_seam_keeps_the_corner_unhealed_so_south_still_joins
    group = box("A", 100, [0, 0, 4, 3])
    group.entities << Sketchup::Edge.new(190, metres([4, 0, 0]), metres([4, 0, 3]))
    split("grade" => { "height_m" => 1.0 })
    new_half = group.entities.to_a.grep(Sketchup::Edge).find do |edge|
      edge.persistent_id != 190 &&
        (edge.start.position.x * 0.0254 - 4.0).abs < 1.0e-6 &&
        (edge.end.position.x * 0.0254 - 4.0).abs < 1.0e-6
    end
    refute_nil new_half
    new_half.set_attribute("ph_composer.thermal_bridge", "record", "{}")
    east = pieces_of(group, 104)
    east_seam = group.entities.to_a.grep(Sketchup::Edge).find { |edge| (edge.faces & east).length == 2 }
    east_seam.set_attribute("ph_composer.thermal_bridge", "record", "{}")

    result = split("grade" => { "height_m" => -1.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    # East stays in its pieces for its own seam record, keeping corner (4, 0, 1) unhealed so south joins cleanly.
    assert_equal ["grade.line_assigned"], result.dig("value", "left").map { |row| row.dig("reason", "code") }
    assert_equal 7, faces(group).length
    assert_includes group.entities.to_a, new_half
    assert new_half.attribute_dictionary("ph_composer.thermal_bridge")
  end

  def test_the_plan_reads_a_joined_wall_as_one_row_naming_its_pieces
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })

    value = PhComposer::API.query(:context => @context, :name => "ph_composer.zones.grade.plan",
                                  :params => { "grade" => { "height_m" => 2.0 } }).fetch("value")

    rows = value.fetch("walls")
    assert_equal [4, [2] * 4], [rows.length, rows.map { |row| row.fetch("joins").length }]
    assert_equal 4, value.dig("summary", "cut")
    standing = PhComposer::API.query(:context => @context, :name => "ph_composer.zones.grade.plan",
                                     :params => { "grade" => { "height_m" => 1.0 } }).dig("value", "walls")
    assert_equal [[false, nil]] * 8, standing.map { |row| row.values_at("changes", "joins") }
    assert_equal 10, faces(group).length
  end

  private

  # An extension whose data names one Face by its id, so removing that id is refused.
  NAMING_EXTENSION = PhComposer::Records::Extension.new(
    :namespace => "test.fixture.names_face", :schema_version => 1,
    :references => [{ "path" => "$.face", "target_kind" => Z::Faces::REFERENCE_KIND, "cardinality" => "one" }]
  )

  def register_extension(*extensions)
    fixture = Module.new do
      define_singleton_method(:install) do |registry|
        feature = registry.feature("test.fixture", :contract_version => 1)
        extensions.each { |extension| feature.extension(extension) }
      end
    end
    PhComposer::Registry.install([fixture])
  end

  # A level Face inside the box whose edge is the old line between the south wall's pieces, as a floor meeting the
  # wall there would be.
  def add_third_face(group, south)
    line = group.entities.to_a.grep(Sketchup::Edge).find { |edge| (edge.faces & south).length == 2 }
    third = Sketchup::Face.new(199, {}, :points => [[1, 0, 1], [3, 0, 1], [3, 1, 1], [1, 1, 1]].map { |p| metres(p) })
    group.entities << third
    line.attach_face(third)
    third
  end

  def piece(outer, holes: [])
    PhComposer::FaceGeometry.build(:loops_m => [outer.map { |point| point.map(&:to_f) }] +
                                               holes.map { |hole| hole.map { |point| point.map(&:to_f) } },
                                   :normal => SOUTH)
  end

  def rectangle(u0, w0, u1, w1)
    [[u0, w0], [u1, w0], [u1, w1], [u0, w1]].map { |point| point.map(&:to_f) }
  end

  def split(params)
    @sequence += 1
    PhComposer::API.invoke(:context => @context, :name => ACTION, :params => params,
                           :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  def face_reference(group, face)
    { "zone_id" => "zon_#{group.name[-1] * 12}", "zone_path" => [group.persistent_id],
      "entity_path" => [face.persistent_id], "entity_id" => STORE.read(face).fetch("id") }
  end

  # Each wall's pieces by Face id, keyed by side, read from the box's four walls in turn.
  def sides(group)
    walls(group).group_by { |record| record.dig("grade", "side") }
                .transform_values { |records| records.to_h { |record| [record.fetch("id"), true] } }
  end

  # The Faces of the wall whose first piece has `persistent_id`: every piece with its `cut_id`.
  def pieces_of(group, persistent_id)
    cut_id = STORE.read(faces(group).find { |face| face.persistent_id == persistent_id }).dig("grade", "cut_id")
    faces(group).select { |face| STORE.read(face).dig("grade", "cut_id") == cut_id }
  end

  def duplicate_ids(group)
    records(group).map { |record| record.fetch("id") }.tally.select { |_id, count| count > 1 }.keys
  end

  def tagged(group)
    edges = group.entities.to_a.grep(Sketchup::Edge).select do |edge|
      edge.attribute_dictionary("ph_composer.thermal_bridge")
    end
    [edges.length, edges.sum { |edge| (edge.end.position - edge.start.position).length * 0.0254 }.round(9)]
  end

  def snapshot(group)
    faces(group).map do |face|
      area_m2 = PhComposer::FaceCapture.call(face, Geom::Transformation.new).area_m2
      [face.persistent_id, STORE.read(face), area_m2.round(9)]
    end.sort_by(&:first)
  end

  def live(entity)
    @model.entities.to_a.find { |found| found.persistent_id == entity.persistent_id }
  end

  def walls(group)
    records(group).select { |record| record.fetch("face_type") == "Wall" }
  end

  def faces(group)
    group.entities.to_a.grep(Sketchup::Face)
  end

  def records(group)
    faces(group).map { |face| STORE.read(face) }
  end

  def area(group, records)
    ids = records.map { |record| record.fetch("id") }
    faces(group).select { |face| ids.include?(STORE.read(face).fetch("id")) }
                .sum { |face| PhComposer::FaceCapture.call(face, Geom::Transformation.new).area_m2 }
  end
end
