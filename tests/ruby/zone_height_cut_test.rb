# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/grade_fixtures"

# `ph_composer.zones.faces.split_at_height`: cutting chosen walls at one or more heights while keeping each piece's
# boundary condition, Assembly and data, moving or removing an earlier cut, Window handling, Undo/Redo, and
# interactions with Split walls at grade and Solve adjacencies.
class ZoneHeightCutTest < PhComposerTestCase
  include GradeFixtures

  Z = PhComposer::Zones
  HC = Z::HeightCut
  STORE = Z::Faces::FACE_STORE
  ACTION = "ph_composer.zones.faces.split_at_height"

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

  # --------------------------------------------------------------------------- pure geometry

  def test_pure_single_and_multi_height_cuts_produce_ordered_bands
    rect = [[[0.0, 0.0, 0.0], [4.0, 0.0, 0.0], [4.0, 0.0, 6.0], [0.0, 0.0, 6.0]]]
    normal = [0.0, -1.0, 0.0]

    single = HC::GeometryPure.cut(:loops_m => rect, :normal => normal, :heights_m => [1.0])
    assert_equal :cut, single.status
    assert_equal [0, 1], single.shapes.map(&:band)
    assert_in_delta 4.0, single.line_m, 1.0e-6

    band = HC::GeometryPure.cut(:loops_m => rect, :normal => normal, :heights_m => [3.2, 2.8])
    assert_equal :cut, band.status
    assert_equal [0, 1, 2], band.shapes.map(&:band)
    assert_equal [11.2, 1.6, 11.2], band.shapes.map { |shape| shape.area_m2.round(6) }
    assert_in_delta 8.0, band.line_m, 1.0e-6
  end

  def test_pure_cut_absorbs_slivers_and_detects_holes_and_level_walls
    rect = [[[0.0, 0.0, 0.0], [4.0, 0.0, 0.0], [4.0, 0.0, 3.0], [0.0, 0.0, 3.0]]]
    normal = [0.0, -1.0, 0.0]
    sliver = HC::GeometryPure.cut(:loops_m => rect, :normal => normal, :heights_m => [0.005])
    assert_equal :whole, sliver.status
    assert_equal 1, sliver.shapes.length

    holed = [rect.first, [[1.0, 0.0, 1.0], [1.0, 0.0, 2.0], [3.0, 0.0, 2.0], [3.0, 0.0, 1.0]]]
    crossed = HC::GeometryPure.cut(:loops_m => holed, :normal => normal, :heights_m => [1.5])
    assert_equal :hole_crossed, crossed.status

    clear = HC::GeometryPure.cut(:loops_m => holed, :normal => normal, :heights_m => [0.5, 2.5])
    assert_equal :cut, clear.status
    assert_equal [1, 2, 1], clear.shapes.map { |shape| shape.loops_uw.length }

    flat = [[[0.0, 0.0, 1.0], [4.0, 0.0, 1.0], [4.0, 3.0, 1.0], [0.0, 3.0, 1.0]]]
    level = HC::GeometryPure.cut(:loops_m => flat, :normal => [0.0, 0.0, 1.0], :heights_m => [1.0])
    assert_equal :wall_level, level.status
  end

  def test_pure_sources_preserve_bands_across_large_moves_and_keep_largest_on_remove
    members = [HC::GeometryPure::Member.new(:band => 0, :loops_uw => [rect_uw(0, 0, 4, 0.5)]),
               HC::GeometryPure::Member.new(:band => 1, :loops_uw => [rect_uw(0, 0.5, 4, 3.0)])]
    moved = [HC::GeometryPure::Shape.new(:band => 0, :loops_uw => [rect_uw(0, 0, 4, 2.5)], :area_m2 => 10.0),
             HC::GeometryPure::Shape.new(:band => 1, :loops_uw => [rect_uw(0, 2.5, 4, 3.0)], :area_m2 => 2.0)]

    sources = HC::GeometryPure.sources(moved, members)
    assert_equal [[0, true], [1, true]], sources.map { |source| [source.member, source.keeps_id] }

    whole = [HC::GeometryPure::Shape.new(:band => nil, :loops_uw => [rect_uw(0, 0, 4, 3.0)], :area_m2 => 12.0)]
    removed = HC::GeometryPure.sources(whole, members)
    assert_equal [[1, true]], removed.map { |source| [source.member, source.keeps_id] }
  end

  # --------------------------------------------------------------------------- cutting chosen walls

  def test_cuts_chosen_walls_and_keeps_both_parts_outdoors_with_data
    register_extension(COPY_EXTENSION)
    group = box("A", 100, [0, 0, 4, 3])
    south, east = faces(group)[2, 2]
    envelope = COPY_EXTENSION.envelope("marker" => "fac_A00000000003")
    rewrite(south, "assembly_id" => "asm_wall00000001", "opaque_shading_factor" => 0.65,
                   "grade" => { "exempt" => true }, "user_data" => { "firm.note" => "stem" },
                   "extension_data" => { COPY_EXTENSION.namespace => envelope })

    result = invoke("faces" => [face_reference(group, south)], "height_m" => 0.9)

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal({ "cut" => 1, "joined" => 0, "unchanged" => 0, "left" => 0, "changes" => 1 },
                 result.dig("value", "summary"))
    assert_equal 7, faces(group).length
    assert_equal "Outdoors", STORE.read(east).fetch("boundary_condition")
    assert_nil STORE.read(east)["height_cut"]

    cut_pieces = records(group).select { |record| record["height_cut"] }
    assert_equal 2, cut_pieces.length
    assert_equal [0, 1], cut_pieces.map { |record| record.dig("height_cut", "band") }.sort
    assert_equal 1, cut_pieces.map { |record| record.dig("height_cut", "cut_id") }.uniq.length
    assert_match(/\Ahct_[0-9a-f]{12}\z/, cut_pieces.first.dig("height_cut", "cut_id"))
    assert_equal ["Outdoors"], cut_pieces.map { |record| record.fetch("boundary_condition") }.uniq
    assert_equal ["asm_wall00000001"], cut_pieces.map { |record| record.fetch("assembly_id") }.uniq
    assert_equal [0.65], cut_pieces.map { |record| record.fetch("opaque_shading_factor") }.uniq
    assert_equal [{ "exempt" => true }], cut_pieces.map { |record| record.fetch("grade") }.uniq
    assert_equal [{ "firm.note" => "stem" }], cut_pieces.map { |record| record.fetch("user_data") }.uniq
    assert_equal ["fac_A00000000003"],
                 cut_pieces.map { |r| r.dig("extension_data", COPY_EXTENSION.namespace, "payload", "marker") }.uniq
    assert_equal 2, cut_pieces.map { |record| record.fetch("id") }.uniq.length
    assert_empty duplicate_ids(group)
  end

  def test_keeps_ground_adiabatic_and_attached_zone_boundaries_on_cut_pieces
    group = box("A", 100, [0, 0, 4, 3])
    south, east, north = faces(group)[2, 3]
    rewrite(south, "boundary_condition" => "Ground")
    rewrite(east, "boundary_condition" => "Adiabatic")
    rewrite(north, "boundary_condition" => "AttachedZone", "attached_zone_id" => "atz_Ab12Cd34Ef56")

    result = invoke("faces" => [south, east, north].map { |f| face_reference(group, f) }, "height_m" => 1.0)

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 3, result.dig("value", "summary", "cut")
    by_cut = records(group).select { |r| r["height_cut"] }.group_by { |r| r.dig("height_cut", "cut_id") }
    assert_equal 3, by_cut.length
    boundaries = by_cut.values.map { |pair| pair.map { |r| [r["boundary_condition"], r["attached_zone_id"]] }.uniq }
    assert_equal [[["Adiabatic", nil]], [["AttachedZone", "atz_Ab12Cd34Ef56"]], [["Ground", nil]]],
                 boundaries.sort_by { |entry| entry.first.first }
  end

  def test_multiple_heights_cut_a_floor_band_in_one_undo_step
    group = box("A", 100, [0, 0, 4, 3], :bottom => 0.0, :top => 6.0)
    south = faces(group)[2]

    result = invoke("faces" => [face_reference(group, south)], "heights_m" => [2.8, 3.2])

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 1, result.dig("value", "summary", "cut")
    assert_equal 3, result.dig("value", "walls", 0, "piece_count")
    pieces = records(group).select { |record| record["height_cut"] }
    assert_equal [0, 1, 2], pieces.map { |record| record.dig("height_cut", "band") }.sort
    assert_equal ["Outdoors"], pieces.map { |record| record.fetch("boundary_condition") }.uniq
    assert_equal ["Split Walls at Height"], @model.operation_starts.map(&:first)
    assert_empty duplicate_ids(group)
  end

  def test_preview_matches_invoke_and_writes_nothing
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    params = { "faces" => [face_reference(group, south)], "height_m" => 1.0 }

    previewed = PhComposer::API.preview(:context => @context, :name => ACTION, :params => params)

    assert_equal "completed", previewed.fetch("status"), previewed.inspect
    assert_equal 1, previewed.dig("value", "summary", "cut")
    assert_equal 6, faces(group).length

    committed = invoke(params)
    assert_equal previewed.fetch("value"), committed.fetch("value")
  end

  def test_one_undo_restores_all_pieces_records_and_window_glue_and_redo_reapplies
    group = box("A", 100, [0, 0, 4, 3])
    south, east = faces(group)[2, 2]
    window = glue_window(group, south, [1.0, 0.0, 1.5], [2.0, 0.0, 2.5])
    matrix = window.transformation.to_a

    result = invoke("faces" => [south, east].map { |f| face_reference(group, f) }, "height_m" => 1.0)
    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 8, faces(group).length
    assert_equal 1, STORE.read(window.glued_to).dig("height_cut", "band")

    @model.undo
    restored = live(group)
    assert_equal 6, faces(restored).length
    assert_nil STORE.read(live(south))["height_cut"]
    assert_equal south.persistent_id, live(window).glued_to.persistent_id
    assert_equal matrix, live(window).transformation.to_a

    @model.redo
    redone = live(group)
    assert_equal 8, faces(redone).length
    assert_equal 1, STORE.read(live(window).glued_to).dig("height_cut", "band")
    assert_equal matrix, live(window).transformation.to_a
  end

  def test_no_op_run_writes_nothing_and_adds_no_undo_step
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    starts = @model.operation_starts.length

    outside = invoke("faces" => [face_reference(group, south)], "height_m" => 5.0)
    assert_equal "completed", outside.fetch("status")
    assert_equal "none", outside.fetch("effect")
    assert_equal 1, outside.dig("value", "summary", "unchanged")
    assert_equal starts, @model.operation_starts.length

    invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)
    undo_count = @model.operation_starts.length
    pieces = cut_faces(group)

    same = invoke("faces" => pieces.map { |f| face_reference(group, f) }, "height_m" => 1.0)
    assert_equal "none", same.fetch("effect")
    assert_equal 0, same.dig("value", "summary", "changes")
    assert_equal undo_count, @model.operation_starts.length
  end

  # --------------------------------------------------------------------------- moving and removing cuts

  def test_moving_a_cut_joins_and_recuts_preserving_assemblies_and_ids_from_one_piece
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "height_m" => 0.9)
    pieces = cut_faces(group).sort_by { |face| STORE.read(face).dig("height_cut", "band") }
    low_id = STORE.read(pieces[0]).fetch("id")
    high_id = STORE.read(pieces[1]).fetch("id")
    rewrite(pieces[0], "assembly_id" => "asm_stem00000001")
    rewrite(pieces[1], "assembly_id" => "asm_fram00000002")

    # Naming only the lower piece still finds its sibling and moves the cut.
    result = invoke("faces" => [face_reference(group, pieces[0])], "height_m" => 1.4)

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 1, result.dig("value", "summary", "cut")
    assert_equal 2, result.dig("value", "walls", 0, "joins").length
    after = cut_faces(group).sort_by { |face| STORE.read(face).dig("height_cut", "band") }
    assert_equal [low_id, high_id], after.map { |face| STORE.read(face).fetch("id") }
    assert_equal %w[asm_stem00000001 asm_fram00000002], after.map { |face| STORE.read(face).fetch("assembly_id") }
    assert_in_delta 5.6, face_area(after[0]), 1.0e-6
    assert_in_delta 6.4, face_area(after[1]), 1.0e-6
    assert_empty duplicate_ids(group)
  end

  def test_moving_a_floor_band_preserves_all_three_bands
    group = box("A", 100, [0, 0, 4, 3], :bottom => 0.0, :top => 6.0)
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "heights_m" => [2.8, 3.2])
    before = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    %w[asm_low000000001 asm_band00000002 asm_top000000003].each_with_index do |asm, index|
      rewrite(before[index], "assembly_id" => asm)
    end
    ids = before.map { |f| STORE.read(f).fetch("id") }

    result = invoke("faces" => [face_reference(group, before[1])], "heights_m" => [2.6, 3.1])

    assert_equal "committed", result.fetch("effect"), result.inspect
    after = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    assert_equal ids, after.map { |f| STORE.read(f).fetch("id") }
    assert_equal %w[asm_low000000001 asm_band00000002 asm_top000000003],
                 after.map { |f| STORE.read(f).fetch("assembly_id") }
  end

  def test_moving_a_floor_band_without_overlap_keeps_its_id_and_assembly
    group = box("A", 100, [0, 0, 4, 3], :bottom => 0.0, :top => 6.0)
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "heights_m" => [1.0, 1.5])
    before = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    %w[asm_low000000001 asm_band00000002 asm_top000000003].each_with_index do |asm, index|
      rewrite(before[index], "assembly_id" => asm, "user_data" => { "band" => index })
    end
    ids = before.map { |f| STORE.read(f).fetch("id") }

    # Move the floor band from 1.0..1.5 m to 3.0..3.5 m (zero overlap with old band 1).
    result = invoke("faces" => [face_reference(group, before[1])], "heights_m" => [3.0, 3.5])

    assert_equal "committed", result.fetch("effect"), result.inspect
    after = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    assert_equal ids, after.map { |f| STORE.read(f).fetch("id") }
    assert_equal %w[asm_low000000001 asm_band00000002 asm_top000000003],
                 after.map { |f| STORE.read(f).fetch("assembly_id") }
    assert_equal [{ "band" => 0 }, { "band" => 1 }, { "band" => 2 }],
                 after.map { |f| STORE.read(f).fetch("user_data") }
  end

  def test_changing_band_count_assigns_records_by_maximum_overlap
    group = box("A", 100, [0, 0, 4, 3], :bottom => 0.0, :top => 6.0)
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "heights_m" => [1.0, 3.0])
    before = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    %w[asm_low000000001 asm_mid000000002 asm_top000000003].each_with_index do |asm, index|
      rewrite(before[index], "assembly_id" => asm)
    end
    top_id = STORE.read(before[2]).fetch("id")

    # Replace 2 cuts (3 bands: 0..1, 1..3, 3..6) with 1 cut at 2.5 m (2 bands: 0..2.5, 2.5..6).
    # Upper piece (2.5..6) overlaps old top band (3..6, 3 m) far more than old middle band (2.5..3, 0.5 m).
    result = invoke("faces" => [face_reference(group, before[0])], "height_m" => 2.5)

    assert_equal "committed", result.fetch("effect"), result.inspect
    after = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    assert_equal 2, after.length
    assert_equal [top_id, "asm_top000000003"], STORE.read(after[1]).values_at("id", "assembly_id")
  end

  def test_rejoining_preserves_seam_when_grade_classified_lower_piece_as_ground
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)
    grade_res = api_invoke("ph_composer.zones.grade.split", "grade" => { "height_m" => 1.0 })
    assert_equal "committed", grade_res.fetch("effect"), grade_res.inspect

    pieces = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    assert_equal %w[Ground Outdoors], pieces.map { |f| STORE.read(f).fetch("boundary_condition") }

    # Removing the height cut must NOT erase the seam that now separates Ground from Outdoors.
    result = invoke("faces" => pieces.map { |f| face_reference(group, f) }, "height_m" => nil)

    assert_equal "none", result.fetch("effect"), result.inspect
    assert_equal %w[Ground Outdoors], cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
                                                      .map { |f| STORE.read(f).fetch("boundary_condition") }
  end

  def test_repeating_and_moving_cuts_on_remaining_outdoors_bands_after_grade_preserves_records
    group = box("A", 100, [0, 0, 4, 3], :bottom => 0.0, :top => 6.0)
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "heights_m" => [1.0, 3.0])
    pieces = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    %w[asm_low000000001 asm_mid000000002 asm_top000000003].each_with_index do |asm, index|
      rewrite(pieces[index], "assembly_id" => asm, "user_data" => { "band" => index })
    end
    mid_id = STORE.read(pieces[1]).fetch("id")
    top_id = STORE.read(pieces[2]).fetch("id")

    grade_res = api_invoke("ph_composer.zones.grade.split", "grade" => { "height_m" => 1.0 })
    assert_equal "committed", grade_res.fetch("effect"), grade_res.inspect

    # Repeating [1.0, 3.0] on an Outdoors piece (stored bands 1 and 2) must be a no-op and keep top's record.
    repeated = invoke("faces" => [face_reference(group, pieces[1])], "heights_m" => [1.0, 3.0])
    assert_equal "none", repeated.fetch("effect"), repeated.inspect
    assert_equal [top_id, "asm_top000000003", { "band" => 2 }],
                 STORE.read(pieces[2]).values_at("id", "assembly_id", "user_data")

    # Moving the cut to 4.0 m on the Outdoors pieces preserves both Outdoors bands' IDs and Assemblies.
    moved = invoke("faces" => [face_reference(group, pieces[1])], "height_m" => 4.0)
    assert_equal "committed", moved.fetch("effect"), moved.inspect
    outdoors = cut_faces(group).select { |f| STORE.read(f)["boundary_condition"] == "Outdoors" }
                               .sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    assert_equal [[mid_id, "asm_mid000000002"], [top_id, "asm_top000000003"]],
                 outdoors.map { |f| STORE.read(f).values_at("id", "assembly_id") }
  end

  def test_moving_a_disconnected_notched_band_without_overlap_keeps_both_legs_records
    # Wall with a 1 m wide, 5 m tall bottom notch leaving a 2 m left leg (x=0..2) and a 3 m right leg (x=3..6).
    notched = [[0, 0, 0], [2, 0, 0], [2, 0, 5], [3, 0, 5], [3, 0, 0], [6, 0, 0], [6, 0, 6], [0, 0, 6]]
    wall = face(601, notched, "N", 1, "Wall", "Outdoors")
    group = Sketchup::Group.new(600, Sketchup::Entities.new([wall]), :name => "Zone N")
    write_managed_zone(group, :id => "zon_NNNNNNNNNNNN", :name => "Zone N", :faces => [wall])
    @model.entities << group

    invoke("faces" => [face_reference(group, wall)], "heights_m" => [1.0, 1.5])
    min_x = ->(f) { PhComposer::FaceCapture.call(f, Geom::Transformation.new).outer_loop.map(&:first).min }
    band1 = cut_faces(group).select { |f| STORE.read(f).dig("height_cut", "band") == 1 }.sort_by(&min_x)
    assert_equal 2, band1.length
    left_id = STORE.read(band1[0]).fetch("id")
    right_id = STORE.read(band1[1]).fetch("id")
    rewrite(band1[0], "assembly_id" => "asm_left00000001")
    rewrite(band1[1], "assembly_id" => "asm_rght00000002")

    # Move the band to [3.0, 3.5] (zero vertical overlap with [1.0, 1.5]): each leg keeps its own ID and Assembly.
    result = invoke("faces" => [face_reference(group, band1[0])], "heights_m" => [3.0, 3.5])
    assert_equal "committed", result.fetch("effect"), result.inspect
    after_band1 = cut_faces(group).select { |f| STORE.read(f).dig("height_cut", "band") == 1 }.sort_by(&min_x)
    assert_equal [[left_id, "asm_left00000001"], [right_id, "asm_rght00000002"]],
                 after_band1.map { |f| STORE.read(f).values_at("id", "assembly_id") }
  end

  def test_splitting_one_piece_while_another_leg_ends_does_not_steal_disappearing_record
    stepped = [[0, 0, 0], [7, 0, 0], [7, 0, 3], [6, 0, 3], [6, 0, 1.5], [5, 0, 1.5],
               [5, 0, 6], [3, 0, 6], [3, 0, 2], [2, 0, 2], [2, 0, 6], [0, 0, 6]]
    wall = face(611, stepped, "P", 1, "Wall", "Outdoors")
    group = Sketchup::Group.new(610, Sketchup::Entities.new([wall]), :name => "Zone P")
    write_managed_zone(group, :id => "zon_PPPPPPPPPPPP", :name => "Zone P", :faces => [wall])
    @model.entities << group

    invoke("faces" => [face_reference(group, wall)], "heights_m" => [1.75, 4.0])
    min_x = ->(f) { PhComposer::FaceCapture.call(f, Geom::Transformation.new).outer_loop.map(&:first).min }
    band1 = cut_faces(group).select { |f| STORE.read(f).dig("height_cut", "band") == 1 }.sort_by(&min_x)
    assert_equal 2, band1.length
    rewrite(band1[0], "assembly_id" => "asm_main00000001")
    rewrite(band1[1], "assembly_id" => "asm_stub00000002")

    # Moving to [3.5, 4.5] splits the main U-shaped piece into two while the short right leg (z<=3) ends below.
    # Both new band-1 pieces overlap the main piece and must copy asm_main, never asm_stub.
    result = invoke("faces" => [face_reference(group, band1[0])], "heights_m" => [3.5, 4.5])
    assert_equal "committed", result.fetch("effect"), result.inspect
    after_band1 = cut_faces(group).select { |f| STORE.read(f).dig("height_cut", "band") == 1 }
    assert_equal 2, after_band1.length
    assert_equal ["asm_main00000001"], after_band1.map { |f| STORE.read(f).fetch("assembly_id") }.uniq
  end

  def test_moving_diagonal_notched_legs_without_overlap_preserves_left_and_right_records
    # Parallel diagonal legs (x shifted by +z) so moving [1, 1.5] -> [3, 3.5] puts new left where old right was.
    diagonal = [[0, 0, 0], [1, 0, 0], [6, 0, 5], [7, 0, 5], [2, 0, 0], [3, 0, 0], [9, 0, 6], [6, 0, 6]]
    wall = face(621, diagonal, "D", 1, "Wall", "Outdoors")
    group = Sketchup::Group.new(620, Sketchup::Entities.new([wall]), :name => "Zone D")
    write_managed_zone(group, :id => "zon_DDDDDDDDDDDD", :name => "Zone D", :faces => [wall])
    @model.entities << group

    invoke("faces" => [face_reference(group, wall)], "heights_m" => [1.0, 1.5])
    min_x = ->(f) { PhComposer::FaceCapture.call(f, Geom::Transformation.new).outer_loop.map(&:first).min }
    band1 = cut_faces(group).select { |f| STORE.read(f).dig("height_cut", "band") == 1 }.sort_by(&min_x)
    assert_equal 2, band1.length
    left_id = STORE.read(band1[0]).fetch("id")
    right_id = STORE.read(band1[1]).fetch("id")
    rewrite(band1[0], "assembly_id" => "asm_left00000001")
    rewrite(band1[1], "assembly_id" => "asm_rght00000002")

    result = invoke("faces" => [face_reference(group, band1[0])], "heights_m" => [3.0, 3.5])
    assert_equal "committed", result.fetch("effect"), result.inspect
    after_band1 = cut_faces(group).select { |f| STORE.read(f).dig("height_cut", "band") == 1 }.sort_by(&min_x)
    assert_equal [[left_id, "asm_left00000001"], [right_id, "asm_rght00000002"]],
                 after_band1.map { |f| STORE.read(f).values_at("id", "assembly_id") }
  end

  def test_changed_band_count_tie_breaks_equal_overlap_by_highest_band
    group = box("A", 100, [0, 0, 4, 3], :bottom => 0.0, :top => 6.0)
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "heights_m" => [3.0, 4.0])
    before = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    %w[asm_low000000001 asm_mid000000002 asm_top000000003].each_with_index do |asm, index|
      rewrite(before[index], "assembly_id" => asm)
    end
    mid_id = STORE.read(before[1]).fetch("id")

    # Change [3, 4] to [2, 4, 5]: the new 2..4 m piece overlaps old band 0 (0..3, total 12 m²) by 4 m² and old
    # band 1 (3..4, total 4 m²) by 4 m². Equal overlap must tie-break to the higher band (band 1), not larger area.
    result = invoke("faces" => [face_reference(group, before[0])], "heights_m" => [2.0, 4.0, 5.0])
    assert_equal "committed", result.fetch("effect"), result.inspect
    after = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
    assert_equal [mid_id, "asm_mid000000002"], STORE.read(after[1]).values_at("id", "assembly_id")
  end

  def test_rejoining_does_not_erase_a_later_native_cut_after_repair_split_face
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)
    low = cut_faces(group).find { |f| STORE.read(f).dig("height_cut", "band") == 0 }
    low_id = STORE.read(low).fetch("id")

    # Draw a native cut at 0.5 m across the lower band and repair its copied Face id.
    group.entities.add_line(metres([0, 0, 0.5]), metres([4, 0, 0.5]))
    repaired = api_invoke("ph_composer.zones.repair_split_face",
                          "zone" => zone_reference(group), "face_id" => low_id,
                          "zones" => [zone_reference(group)], "retaining_entity_path" => [low.persistent_id])
    assert_equal "committed", repaired.fetch("effect"), repaired.inspect
    assert_equal 3, cut_faces(group).length
    native_piece = cut_faces(group).find { |f| STORE.read(f).dig("height_cut", "band") == 0 && f != low }
    rewrite(native_piece, "assembly_id" => "asm_hand00000001")

    # Removing the height cut must NOT erase the native 0.5 m seam or its Assembly.
    result = invoke("faces" => cut_faces(group).map { |f| face_reference(group, f) }, "height_m" => nil)

    assert_equal "none", result.fetch("effect"), result.inspect
    assert_equal 3, cut_faces(group).length
    assert_includes cut_faces(group).map { |f| STORE.read(f)["assembly_id"] }, "asm_hand00000001"
  end

  def test_heights_m_is_bounded_and_out_of_range_heights_are_skipped
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    too_many = invoke("faces" => [face_reference(group, south)], "heights_m" => (1..101).map(&:to_f))
    assert_equal %w[refused params.invalid], too_many.values_at("status", "code")

    out_of_range = invoke("faces" => [face_reference(group, south)],
                          "heights_m" => (1..50).map { |n| -n.to_f } + (4..53).map(&:to_f))
    assert_equal "none", out_of_range.fetch("effect")
    assert_equal 1, out_of_range.dig("value", "summary", "unchanged")
  end

  def test_removing_a_cut_joins_into_one_face_for_every_host_merge_survivor
    [:first, :last, :new].each do |survivor|
      Sketchup::Entities.merge_survivor = survivor
      group = box("A", 100, [0, 0, 4, 3])
      south = faces(group)[2]
      window = glue_window(group, south, [1.0, 0.0, 1.5], [2.0, 0.0, 2.5])
      matrix = window.transformation.to_a
      invoke("faces" => [face_reference(group, south)], "height_m" => 0.9)
      pieces = cut_faces(group).sort_by { |f| STORE.read(f).dig("height_cut", "band") }
      upper_id = STORE.read(pieces[1]).fetch("id")
      rewrite(pieces[1], "assembly_id" => "asm_fram00000002")

      result = invoke("faces" => [face_reference(group, pieces[0])], "height_m" => nil)

      assert_equal "committed", result.fetch("effect"), "survivor=#{survivor}: #{result.inspect}"
      assert_equal 1, result.dig("value", "summary", "joined")
      assert_equal 6, faces(group).length
      joined = faces(group).find { |f| STORE.read(f).fetch("id") == upper_id }
      refute_nil joined, "survivor=#{survivor}"
      assert_nil STORE.read(joined)["height_cut"]
      assert_equal "Outdoors", STORE.read(joined).fetch("boundary_condition")
      assert_equal "asm_fram00000002", STORE.read(joined).fetch("assembly_id")
      assert_same joined, window.glued_to
      assert_equal matrix, window.transformation.to_a
      @model.entities.erase_entities(group)
    end
  end

  def test_removing_cut_with_empty_heights_or_height_outside_wall_joins_pieces
    group = box("A", 100, [0, 0, 4, 3])
    south, east = faces(group)[2, 2]
    invoke("faces" => [south, east].map { |f| face_reference(group, f) }, "height_m" => 1.0)
    south_piece = cut_faces(group).find { |f| STORE.read(f).fetch("id") == "fac_A00000000003" }
    east_piece = cut_faces(group).find { |f| STORE.read(f).fetch("id") == "fac_A00000000004" }

    r1 = invoke("faces" => [face_reference(group, south_piece)], "heights_m" => [])
    assert_equal 1, r1.dig("value", "summary", "joined")

    r2 = invoke("faces" => [face_reference(group, east_piece)], "height_m" => 5.0)
    assert_equal 1, r2.dig("value", "summary", "joined")
    assert_equal 6, faces(group).length
  end

  def test_record_on_old_cut_line_leaves_wall_in_its_pieces
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)
    pieces = cut_faces(group)
    line = group.entities.to_a.grep(Sketchup::Edge).find { |edge| (edge.faces & pieces).length == 2 }
    line.set_attribute("ph_composer.thermal_bridge", "record", "{}")

    result = invoke("faces" => [face_reference(group, pieces.first)], "height_m" => 1.5)

    assert_equal "none", result.fetch("effect")
    assert_equal ["face.cut_line_assigned"], result.dig("value", "left").map { |row| row.dig("reason", "code") }
    assert_equal 7, faces(group).length
  end

  def test_record_on_only_one_half_of_healed_perimeter_edge_keeps_wall_in_its_pieces
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    group.entities << Sketchup::Edge.new(190, metres([4, 0, 0]), metres([4, 0, 3]))
    invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)
    new_half = group.entities.to_a.grep(Sketchup::Edge).find do |edge|
      edge.persistent_id != 190 &&
        (edge.start.position.x * 0.0254 - 4.0).abs < 1.0e-6 &&
        (edge.end.position.x * 0.0254 - 4.0).abs < 1.0e-6
    end
    refute_nil new_half
    new_half.set_attribute("ph_composer.thermal_bridge", "record", "{}")

    result = invoke("faces" => [face_reference(group, cut_faces(group).first)], "height_m" => nil)

    assert_equal "none", result.fetch("effect"), result.inspect
    left = result.dig("value", "left", 0)
    assert_equal "face.cut_line_assigned", left.dig("reason", "code")
    assert_includes left.dig("reason", "message"), "perimeter Edge"
    assert_equal 7, faces(group).length
    assert new_half.attribute_dictionary("ph_composer.thermal_bridge")
  end

  def test_differing_record_payloads_on_both_halves_of_perimeter_edge_keep_wall_in_its_pieces
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    original = Sketchup::Edge.new(190, metres([4, 0, 0]), metres([4, 0, 3]))
    group.entities << original
    invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)
    new_half = group.entities.to_a.grep(Sketchup::Edge).find do |edge|
      edge.persistent_id != 190 &&
        (edge.start.position.x * 0.0254 - 4.0).abs < 1.0e-6 &&
        (edge.end.position.x * 0.0254 - 4.0).abs < 1.0e-6
    end
    refute_nil new_half
    payload_a = JSON.generate("id" => "tbe_111111111111", "thermal_bridge_type_id" => "tbt_111111111111",
                              "quantity" => 1)
    payload_b = JSON.generate("id" => "tbe_222222222222", "thermal_bridge_type_id" => "tbt_222222222222",
                              "quantity" => 1)
    original.set_attribute("ph_composer.thermal_bridge", "record", payload_a)
    new_half.set_attribute("ph_composer.thermal_bridge", "record", payload_b)

    result = invoke("faces" => [face_reference(group, cut_faces(group).first)], "height_m" => nil)

    assert_equal "none", result.fetch("effect"), result.inspect
    left = result.dig("value", "left", 0)
    assert_equal "face.cut_line_assigned", left.dig("reason", "code")
    assert_includes left.dig("reason", "message"), "perimeter Edge"
    assert_equal payload_a, original.get_attribute("ph_composer.thermal_bridge", "record")
    assert_equal payload_b, new_half.get_attribute("ph_composer.thermal_bridge", "record")
  end

  def test_removing_one_cut_next_to_retained_adjacent_seam_joins_without_healing_corner
    group = box("A", 100, [0, 0, 4, 3])
    south, east = faces(group)[2, 2]
    group.entities << Sketchup::Edge.new(190, metres([4, 0, 0]), metres([4, 0, 3]))
    invoke("faces" => [south, east].map { |f| face_reference(group, f) }, "height_m" => 1.0)
    new_half = group.entities.to_a.grep(Sketchup::Edge).find do |edge|
      edge.persistent_id != 190 &&
        (edge.start.position.x * 0.0254 - 4.0).abs < 1.0e-6 &&
        (edge.end.position.x * 0.0254 - 4.0).abs < 1.0e-6
    end
    refute_nil new_half
    new_half.set_attribute("ph_composer.thermal_bridge", "record", "{}")
    south_piece = cut_faces(group).find { |f| STORE.read(f).fetch("id") == "fac_A00000000003" }

    # Removing only south's cut leaves east's seam meeting (4, 0, 1), so the corner does not heal and south joins.
    result = invoke("faces" => [face_reference(group, south_piece)], "height_m" => nil)

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 1, result.dig("value", "summary", "joined")
    assert_includes group.entities.to_a, new_half
    assert new_half.attribute_dictionary("ph_composer.thermal_bridge")
  end

  def test_mixed_batch_joins_south_when_assigned_east_seam_prevents_corner_heal
    group = box("A", 100, [0, 0, 4, 3])
    south, east = faces(group)[2, 2]
    group.entities << Sketchup::Edge.new(190, metres([4, 0, 0]), metres([4, 0, 3]))
    invoke("faces" => [south, east].map { |f| face_reference(group, f) }, "height_m" => 1.0)
    new_half = group.entities.to_a.grep(Sketchup::Edge).find do |edge|
      edge.persistent_id != 190 &&
        (edge.start.position.x * 0.0254 - 4.0).abs < 1.0e-6 &&
        (edge.end.position.x * 0.0254 - 4.0).abs < 1.0e-6
    end
    refute_nil new_half
    new_half.set_attribute("ph_composer.thermal_bridge", "record", "{}")
    east_cut_id = STORE.read(cut_faces(group).find { |f| STORE.read(f).fetch("id") == "fac_A00000000004" })
                       .dig("height_cut", "cut_id")
    east_pieces = cut_faces(group).select { |f| STORE.read(f).dig("height_cut", "cut_id") == east_cut_id }
    east_seam = group.entities.to_a.grep(Sketchup::Edge).find { |edge| (edge.faces & east_pieces).length == 2 }
    east_seam.set_attribute("ph_composer.thermal_bridge", "record", "{}")
    south_piece = cut_faces(group).find { |f| STORE.read(f).fetch("id") == "fac_A00000000003" }

    # Both walls requested, but east is refused for its own seam record; that retained seam keeps the corner
    # from healing so south joins cleanly while preserving the tagged corner half.
    result = invoke("faces" => [face_reference(group, south_piece), face_reference(group, east_pieces.first)],
                    "height_m" => nil)

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 1, result.dig("value", "summary", "joined")
    assert_equal 1, result.dig("value", "summary", "left")
    assert_equal ["face.cut_line_assigned"], result.dig("value", "left").map { |row| row.dig("reason", "code") }
    assert_includes group.entities.to_a, new_half
    assert new_half.attribute_dictionary("ph_composer.thermal_bridge")
  end

  def test_identical_record_on_both_halves_of_perimeter_edge_heals_cleanly
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    group.entities << Sketchup::Edge.new(190, metres([4, 0, 0]), metres([4, 0, 3]),
                                         "ph_composer.thermal_bridge" => { "record" => "{}" })
    invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)

    result = invoke("faces" => [face_reference(group, cut_faces(group).first)], "height_m" => nil)

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 1, result.dig("value", "summary", "joined")
    tagged = group.entities.to_a.grep(Sketchup::Edge).select do |edge|
      edge.attribute_dictionary("ph_composer.thermal_bridge")
    end
    assert_equal 1, tagged.length
  end

  def test_face_id_removal_blocked_by_opaque_extension_leaves_wall_in_its_pieces
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)
    Z::ZONE_STORE.write(group, Z::ZONE_STORE.read(group).merge(
      "extension_data" => { "opaque.fixture" => { "payload" => {} } }
    ))
    piece = cut_faces(group).first

    result = invoke("faces" => [face_reference(group, piece)], "height_m" => nil)

    assert_equal "none", result.fetch("effect")
    assert_equal ["copy.rule_missing"], result.dig("value", "left").map { |row| row.dig("reason", "code") }
    assert_equal 7, faces(group).length
  end

  # --------------------------------------------------------------------------- windows and glued components

  def test_windows_below_between_above_and_touching_cut_heights_stay_glued_to_their_pieces
    group = box("A", 100, [0, 0, 4, 3], :bottom => 0.0, :top => 6.0)
    south = faces(group)[2]
    win_low = glue_window(group, south, [0.5, 0.0, 0.9], [1.5, 0.0, 2.8]) # head sits right on 2.8 m
    win_high = glue_window(group, south, [2.0, 0.0, 3.2], [3.0, 0.0, 5.0]) # sill sits right on 3.2 m

    result = invoke("faces" => [face_reference(group, south)], "heights_m" => [2.8, 3.2])

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 1, result.dig("value", "summary", "cut")
    assert_equal 0, STORE.read(win_low.glued_to).dig("height_cut", "band")
    assert_equal 2, STORE.read(win_high.glued_to).dig("height_cut", "band")
  end

  def test_window_crossing_cut_height_leaves_its_wall_whole_with_clear_reason
    group = box("A", 100, [0, 0, 4, 3])
    south, east = faces(group)[2, 2]
    window = glue_window(group, south, [1.0, 0.0, 0.8], [2.0, 0.0, 2.0])

    result = invoke("faces" => [south, east].map { |f| face_reference(group, f) }, "height_m" => 1.0)

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 1, result.dig("value", "summary", "cut")
    assert_equal 1, result.dig("value", "summary", "left")
    left = result.dig("value", "left", 0)
    assert_equal "face.cut_component_crossed", left.dig("reason", "code")
    assert_includes left.dig("reason", "message"), "crosses"
    assert_same south, window.glued_to
    assert_nil STORE.read(south)["height_cut"]
  end

  def test_window_with_middle_off_every_piece_leaves_wall_whole
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    glue_window(group, south, [3.5, 0.0, 1.5], [4.8, 0.0, 2.5])

    result = invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)

    assert_equal "none", result.fetch("effect")
    assert_equal ["face.cut_component_crossed"], result.dig("value", "left").map { |row| row.dig("reason", "code") }
  end

  # --------------------------------------------------------------------------- refusals and blockers

  def test_refuses_invalid_params_non_wall_and_surface_faces
    group = box("A", 100, [0, 0, 4, 3])
    floor_face = faces(group)[0]
    south = faces(group)[2]

    neither = invoke("faces" => [face_reference(group, south)])
    assert_equal %w[refused validation.failed], neither.values_at("status", "code")

    both = invoke("faces" => [face_reference(group, south)], "height_m" => 1.0, "heights_m" => [1.0])
    assert_equal %w[refused validation.failed], both.values_at("status", "code")

    too_close = invoke("faces" => [face_reference(group, south)], "heights_m" => [1.0, 1.005])
    assert_equal %w[refused validation.failed], too_close.values_at("status", "code")

    not_wall = invoke("faces" => [face_reference(group, floor_face)], "height_m" => 1.0)
    assert_equal %w[refused validation.failed], not_wall.values_at("status", "code")

    rewrite(south, "boundary_condition" => "Surface",
                   "adjacency" => { "schema_version" => 1, "pair_id" => "adj_111111111111",
                                    "self" => face_reference(group, south),
                                    "counterpart" => face_reference(group, faces(group)[3]) })
    surface = invoke("faces" => [face_reference(group, south)], "height_m" => 1.0)
    assert_equal %w[refused validation.failed], surface.values_at("status", "code")
  end

  def test_wall_touching_another_zone_locked_zone_and_uncopyable_extension_are_left_whole
    a = box("A", 100, [0, 0, 4, 3])
    _b = box("B", 200, [4, 0, 8, 3])
    locked = box("L", 300, [10, 0, 14, 3], :locked => true)
    east_touching = faces(a)[3]
    south_bad_ext = faces(a)[2]
    rewrite(south_bad_ext, "extension_data" => { "test.missing.face" => { "schema_version" => 1, "payload" => {} } })
    locked_south = faces(locked)[2]
    north_open = faces(a)[4]

    refs = [east_touching, south_bad_ext, locked_south, north_open].map do |f|
      face_reference(f == locked_south ? locked : a, f)
    end
    result = invoke("faces" => refs, "height_m" => 1.0)

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 1, result.dig("value", "summary", "cut")
    assert_equal 3, result.dig("value", "summary", "left")
    assert_equal %w[copy.rule_missing face.cut_touches_zone target.locked],
                 result.dig("value", "left").map { |row| row.dig("reason", "code") }.sort
  end

  def test_locked_building_version_refuses_split
    version = version_group(10_000, "bvr_111111111111", "V1", :locked => true)
    group = box("A", 100, [0, 0, 4, 3], :into => version.entities)
    PhComposer::BuildingVersions.write_state(@model, :active_id => "bvr_111111111111",
                                                     :order => %w[bvr_111111111111])

    result = invoke("faces" => [face_reference(group, faces(group)[2])], "height_m" => 1.0)

    assert_equal %w[refused target.locked none], result.values_at("status", "code", "effect")
  end

  # --------------------------------------------------------------------------- interactions

  def test_height_cut_above_grade_split_preserves_both_cuts_across_grade_rerun
    group = box("A", 100, [0, 0, 4, 3])
    grade_res = api_invoke("ph_composer.zones.grade.split", "grade" => { "height_m" => 0.5 })
    assert_equal "committed", grade_res.fetch("effect")

    upper_south = faces(group).find do |f|
      r = STORE.read(f)
      r["face_type"] == "Wall" && r.dig("grade", "side") == "above" &&
        r.fetch("id") == "fac_A00000000003"
    end
    refute_nil upper_south

    hc_res = invoke("faces" => [face_reference(group, upper_south)], "height_m" => 1.2)
    assert_equal "committed", hc_res.fetch("effect"), hc_res.inspect
    stem_pieces = cut_faces(group)
    assert_equal 2, stem_pieces.length
    assert(stem_pieces.all? { |f| STORE.read(f)["grade"].nil? && STORE.read(f)["boundary_condition"] == "Outdoors" })

    # Re-running grade.split at the same grade (0.5 m) leaves the stem-wall cut untouched.
    rerun = api_invoke("ph_composer.zones.grade.split", "grade" => { "height_m" => 0.5 })
    assert_equal "none", rerun.fetch("effect"), rerun.inspect
    assert_equal 2, cut_faces(group).length

    # Moving the stem-wall cut touches only the two upper Outdoors pieces, leaving the Ground basement wall intact.
    moved = invoke("faces" => [face_reference(group, stem_pieces.first)], "height_m" => 1.5)
    assert_equal "committed", moved.fetch("effect"), moved.inspect
    ground_walls = records(group).select { |r| r["face_type"] == "Wall" && r["boundary_condition"] == "Ground" }
    assert_equal 4, ground_walls.length
  end

  def test_grade_split_and_solve_adjacency_clear_height_cut_when_rewriting_face
    a = box("A", 100, [0, 0, 4, 3])
    south = faces(a)[2]
    invoke("faces" => [face_reference(a, south)], "height_m" => 2.0)
    assert_equal 2, cut_faces(a).length

    # Grade split cutting through the lower piece clears height_cut on the pieces it cuts.
    grade_res = api_invoke("ph_composer.zones.grade.split", "grade" => { "height_m" => 0.8 })
    assert_equal "committed", grade_res.fetch("effect")
    grade_cut = records(a).select { |r| r.dig("grade", "cut_id") }
    assert(grade_cut.none? { |r| r.key?("height_cut") })

    # Solve adjacency clears height_cut when a piece becomes a Surface pair.
    west_a = faces(a).find { |f| STORE.read(f).fetch("id") == "fac_A00000000006" }
    cut_west = invoke("faces" => [face_reference(a, west_a)], "height_m" => 1.5)
    assert_equal "committed", cut_west.fetch("effect")
    _c = box("C", 300, [-4, 0, 0, 3])
    solved = api_invoke("ph_composer.zones.solve_adjacency",
                        "zones" => [zone_reference(a), zone_reference(_c)])
    assert_equal "committed", solved.fetch("effect"), solved.inspect
    surfaces = records(a).select { |r| r["boundary_condition"] == "Surface" }
    assert(surfaces.any?, "expected Surface faces after Solve")
    assert(surfaces.none? { |r| r.key?("height_cut") })
  end

  def test_leaning_wall_cuts_cleanly_while_level_wall_and_crossed_hole_stay_whole
    sloped_loop = [[0, 0, 0], [4, 0, 0], [4, 0.5, 3], [0, 0.5, 3]]
    level_loop = [[0, 10, 1], [4, 10, 1], [4, 13, 1], [0, 13, 1]]
    holed_loop = [[10, 0, 0], [14, 0, 0], [14, 0, 3], [10, 0, 3]]
    hole = [[11, 0, 1], [11, 0, 2], [13, 0, 2], [13, 0, 1]]
    f_lean = face(501, sloped_loop, "S", 1, "Wall", "Outdoors")
    f_flat = face(502, level_loop, "S", 2, "Wall", "Outdoors")
    f_hole = face(503, holed_loop, "S", 3, "Wall", "Outdoors", :holes => [hole])
    group = Sketchup::Group.new(500, Sketchup::Entities.new([f_lean, f_flat, f_hole]), :name => "Zone S")
    write_managed_zone(group, :id => "zon_SSSSSSSSSSSS", :name => "Zone S", :faces => [f_lean, f_flat, f_hole])
    @model.entities << group

    refs = [f_lean, f_flat, f_hole, f_lean].map { |f| face_reference(group, f) } # duplicate f_lean deduplicated
    result = invoke("faces" => refs, "height_m" => 1.5)

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 1, result.dig("value", "summary", "cut")
    assert_equal 2, result.dig("value", "summary", "left")
    assert_equal 3, result.dig("value", "walls_total")
    assert_equal %w[face.cut_wall_hole face.cut_wall_level],
                 result.dig("value", "left").map { |row| row.dig("reason", "code") }.sort
  end

  def test_stale_wall_between_preview_and_step_apply_refuses_target_changed
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    params = { "faces" => [face_reference(group, south)], "height_m" => 1.0 }
    preview = PhComposer::API.preview(:context => @context, :name => ACTION, :params => params)
    assert_equal "completed", preview.fetch("status"), preview.inspect
    revision = @session.revision
    rewrite(south, "assembly_id" => "asm_drift0000001")

    @sequence += 1
    result = PhComposer::API.invoke(:context => @context, :name => ACTION, :params => params,
                                    :request => { "sequence" => @sequence, "expected_revision" => revision,
                                                  "proposal_digest" => preview.fetch("proposal_digest") })

    assert_equal %w[refused proposal.changed none], result.values_at("status", "code", "effect")
    assert_equal 6, faces(group).length

    # Directly verify SplitStep itself refuses target.changed when a Face changes after planning.
    proposal = PhComposer::Operations::Proposal.new
    request = PhComposer::HandlerRequest.for(@session, :owner => Z::FEATURE_ID, :name => ACTION,
                                                       :params => params, :proposal => proposal)
    HC::Split.call(request, proposal, params)
    rewrite(south, "assembly_id" => "asm_drift0000002")

    error = assert_raises(PhComposer::CodedError) { proposal.apply(@model, request.engine) }
    assert_equal "target.changed", error.code
    assert_equal 6, faces(group).length
  end

  private

  def live(entity)
    groups = @model.entities.to_a.grep(Sketchup::Group)
    (groups + groups.flat_map { |group| group.entities.to_a })
      .find { |found| found.persistent_id == entity.persistent_id }
  end

  COPY_EXTENSION = PhComposer::Records::Extension.new(:namespace => "test.fixture.face_copy", :schema_version => 1)

  def register_extension(*extensions)
    fixture = Module.new do
      define_singleton_method(:install) do |registry|
        feature = registry.feature("test.fixture", :contract_version => 1)
        extensions.each { |extension| feature.extension(extension) }
      end
    end
    PhComposer::Registry.install([fixture])
  end

  def invoke(params)
    api_invoke(ACTION, params)
  end

  def api_invoke(name, params)
    @sequence += 1
    PhComposer::API.invoke(:context => @context, :name => name, :params => params,
                           :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  def zone_reference(group)
    { "zone_id" => Z::ZONE_STORE.read(group).fetch("id"), "zone_path" => [group.persistent_id] }
  end

  def faces(group)
    group.entities.to_a.grep(Sketchup::Face)
  end

  def records(group)
    faces(group).map { |face| STORE.read(face) }
  end

  def cut_faces(group)
    faces(group).select { |face| STORE.read(face)&.key?("height_cut") }
  end

  def face_reference(group, face)
    { "zone_id" => Z::ZONE_STORE.read(group).fetch("id"), "zone_path" => [group.persistent_id],
      "entity_path" => [face.persistent_id], "entity_id" => STORE.read(face).fetch("id") }
  end

  def face_area(face)
    PhComposer::FaceCapture.call(face, Geom::Transformation.new).area_m2
  end

  def duplicate_ids(group)
    records(group).map { |record| record.fetch("id") }.tally.select { |_id, count| count > 1 }
  end

  def rect_uw(u0, w0, u1, w1)
    [[u0.to_f, w0.to_f], [u1.to_f, w0.to_f], [u1.to_f, w1.to_f], [u0.to_f, w1.to_f]]
  end
end
