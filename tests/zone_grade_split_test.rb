# frozen_string_literal: true

require_relative "test_helper"
require_relative "support/grade_fixtures"

# `ph_composer.zones.grade.split` over Models of box-shaped Zones: the cut, each piece's record, the glue, the
# walls left whole, and one Undo step for all of it.
class ZoneGradeSplitTest < PhComposerTestCase
  include GradeFixtures

  Z = PhComposer::Zones
  STORE = Z::Faces::FACE_STORE
  ACTION = "ph_composer.zones.grade.split"

  def setup
    super
    PhComposer.compose
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = PhComposer::API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_a_height_cuts_each_wall_ground_below_and_outdoors_above
    group = box("A", 100, [0, 0, 4, 3])

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    walls = records(group).select { |record| record.fetch("face_type") == "Wall" }
    assert_equal 8, walls.length
    below, above = walls.partition { |record| record.dig("grade", "side") == "below" }
    assert_equal [%w[Ground], %w[Outdoors]], [below, above].map { |side| side.map { |r| r["boundary_condition"] }.uniq }
    assert_in_delta 14.0, area(group, below), 1.0e-6
    assert_in_delta 28.0, area(group, above), 1.0e-6
    assert_equal 4, walls.map { |record| record.dig("grade", "cut_id") }.uniq.length
    assert_equal 4, result.dig("value", "summary", "cut")
    assert_equal({ "kind" => "height", "height_m" => 1.0, "surface_paths" => [] }, Z::Grade::Settings.read(@model))
  end

  def test_the_piece_left_on_the_original_face_keeps_its_id_and_every_other_piece_takes_a_fresh_one
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    pieces_before = faces(group).length

    split("grade" => { "height_m" => 1.0 })

    ids = records(group).map { |record| record.fetch("id") }
    assert_equal ids.uniq, ids
    assert_equal pieces_before + 4, ids.length
    assert_equal "fac_A00000000003", STORE.read(south).fetch("id")
    assert_equal "above", STORE.read(south).dig("grade", "side")
    sibling = records(group).find do |record|
      record.dig("grade", "cut_id") == STORE.read(south).dig("grade", "cut_id") && record != STORE.read(south)
    end
    assert_match(/\Afac_[0-9a-f]{12}\z/, sibling.fetch("id"))
    assert_equal "below", sibling.dig("grade", "side")
    assert_empty duplicate_ids
  end

  def test_both_pieces_keep_user_data_assembly_and_extension_data
    register_extension(COPY_EXTENSION)
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    envelope = COPY_EXTENSION.envelope("marker" => "fac_A00000000003")
    rewrite(south, "user_data" => { "firm.note" => "kept" },
                   "extension_data" => { COPY_EXTENSION.namespace => envelope })

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    pieces = records(group).select { |record| record["user_data"] }
    assert_equal 2, pieces.length
    assert_equal [{ "firm.note" => "kept" }], pieces.map { |record| record.fetch("user_data") }.uniq
    assert_equal ["fac_A00000000003"],
                 pieces.map { |record|
                   record.dig("extension_data", COPY_EXTENSION.namespace, "payload", "marker")
                 }.uniq
  end

  def test_data_an_extension_cannot_copy_leaves_its_wall_whole_and_the_rest_are_cut
    group = box("A", 100, [0, 0, 4, 3])
    south = faces(group)[2]
    rewrite(south, "extension_data" => { "test.missing.face" => { "schema_version" => 1, "payload" => {} } })

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal ["copy.rule_missing"], result.dig("value", "left").map { |row| row.dig("reason", "code") }
    assert_equal 1, result.dig("value", "left_total")
    assert_equal "Outdoors", STORE.read(south).fetch("boundary_condition")
    assert_nil STORE.read(south)["grade"]
    assert_equal 3, result.dig("value", "summary", "cut")
  end

  def test_a_window_above_the_line_is_glued_to_the_piece_above_whichever_piece_kept_the_original_face
    [[1.0, [11, 0, 1.2], [12, 0, 2.4]], [2.0, [11, 0, 2.2], [12, 0, 2.8]]].each do |height, low, high|
      group = box("G", 200, [10, 0, 14, 3])
      south = faces(group)[2]
      window = glue_window(group, south, low, high)
      matrix = window.transformation.to_a

      result = split("grade" => { "height_m" => height })

      assert_equal "committed", result.fetch("effect"), result.inspect
      host = window.glued_to
      assert_equal %w[Outdoors above], STORE.read(host).values_at("boundary_condition").push(STORE.read(host)
                                                                                          .dig("grade", "side"))
      assert_equal matrix, window.transformation.to_a
      @model.entities.erase_entities(group)
    end
  end

  def test_a_window_reaching_below_grade_leaves_its_wall_whole
    group = box("G", 200, [10, 0, 14, 3])
    south = faces(group)[2]
    window = glue_window(group, south, [11, 0, 0.5], [12, 0, 1.5])

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal ["grade.component_below"], result.dig("value", "left").map { |row| row.dig("reason", "code") }
    assert_same south, window.glued_to
    assert_equal "Outdoors", STORE.read(south).fetch("boundary_condition")
  end

  def test_walls_wholly_below_or_above_change_boundary_and_are_not_cut
    low = box("B", 200, [10, 0, 14, 3], :bottom => -6.0, :top => -3.0)
    high = box("C", 300, [20, 0, 24, 3], :bottom => 5.0, :top => 8.0)
    rewrite(faces(high)[2], "boundary_condition" => "Ground")

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal 6, faces(low).length
    assert_equal 6, faces(high).length
    assert_equal ["Ground"], walls(low).map { |record| record.fetch("boundary_condition") }.uniq
    assert_equal ["Outdoors"], walls(high).map { |record| record.fetch("boundary_condition") }.uniq
    assert(walls(low).none? { |record| record["grade"] })
    assert_equal 5, result.dig("value", "summary", "boundary_changes")
  end

  def test_a_wall_left_out_is_marked_and_outdoors_and_one_taken_back_is_cut
    group = box("A", 100, [0, 0, 4, 3])
    south, east = faces(group)[2, 2]
    rewrite(south, "grade" => { "exempt" => true }, "boundary_condition" => "Ground")
    east_reference = face_reference(group, east)

    split("grade" => { "height_m" => 1.0 }, "exempt" => [east_reference])

    assert_equal [{ "exempt" => true }, "Outdoors"], STORE.read(south).values_at("grade", "boundary_condition")
    assert_equal [{ "exempt" => true }, "Outdoors"], STORE.read(east).values_at("grade", "boundary_condition")
    assert_equal 8, faces(group).length

    split("grade" => { "height_m" => 1.0 }, "include" => [face_reference(group, south)])

    assert_equal "above", STORE.read(south).dig("grade", "side")
    assert_equal({ "exempt" => true }, STORE.read(east).fetch("grade"))
  end

  def test_a_locked_zone_is_left_whole_and_the_others_are_cut
    locked = box("L", 100, [0, 0, 4, 3], :locked => true)
    open = box("A", 200, [10, 0, 14, 3])

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal ["target.locked"], result.dig("value", "left").map { |row| row.dig("reason", "code") }.uniq
    assert_equal 6, faces(locked).length
    assert_equal 10, faces(open).length
  end

  def test_a_locked_building_version_refuses_the_split_and_writes_nothing
    version = version_group(10_000, "bvr_111111111111", "V1", :locked => true)
    group = box("A", 100, [0, 0, 4, 3], :into => version.entities)
    PhComposer::BuildingVersions.write_state(@model, :active_id => "bvr_111111111111",
                                                     :order => %w[bvr_111111111111])

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal %w[refused target.locked none], result.values_at("status", "code", "effect")
    assert_equal 6, faces(group).length
  end

  def test_one_undo_restores_every_face_record_and_window_and_redo_applies_them_again
    group = box("G", 200, [10, 0, 14, 3])
    south = faces(group)[2]
    window = glue_window(group, south, [11, 0, 2.2], [12, 0, 2.8])
    before = snapshot(group)
    starts = @model.operation_starts.length

    split("grade" => { "height_m" => 2.0 })
    after = snapshot(group)

    assert_equal starts + 1, @model.operation_starts.length
    @model.undo
    assert_equal before, snapshot(live(group))
    assert_equal Z::Grade::Settings::DEFAULTS, Z::Grade::Settings.read(@model)
    @model.redo
    assert_equal after, snapshot(live(group))
    refute_equal south.persistent_id, live(window).glued_to.persistent_id
  end

  def test_a_run_with_nothing_to_change_adds_no_undo_step
    box("A", 100, [0, 0, 4, 3], :bottom => 5.0, :top => 8.0)
    starts = @model.operation_starts.length

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal %w[completed none], result.values_at("status", "effect")
    assert_equal starts, @model.operation_starts.length
    assert_equal Z::Grade::Settings::DEFAULTS, Z::Grade::Settings.read(@model)
  end

  def test_a_split_run_twice_at_one_height_changes_nothing_the_second_time
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    starts = @model.operation_starts.length

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal %w[completed none], result.values_at("status", "effect")
    assert_equal starts, @model.operation_starts.length
    assert_equal 10, faces(group).length
  end

  def test_a_saved_grade_other_than_the_one_expected_refuses
    box("A", 100, [0, 0, 4, 3])
    expected = { "kind" => "height", "height_m" => 0.5, "surface_paths" => [] }

    result = split("grade" => { "height_m" => 1.0 }, "expected_grade" => expected)

    assert_equal %w[refused target.changed none], result.values_at("status", "code", "effect")
  end

  def test_a_preview_made_stale_by_a_later_edit_is_refused
    group = box("A", 100, [0, 0, 4, 3])
    params = { "grade" => { "height_m" => 1.0 } }
    preview = PhComposer::API.preview(:context => @context, :name => ACTION, :params => params)
    assert_equal "completed", preview.fetch("status"), preview.inspect
    revision = @session.revision
    glue_window(group, faces(group)[2], [1, 0, 1.5], [2, 0, 2.5])

    @sequence += 1
    result = PhComposer::API.invoke(:context => @context, :name => ACTION, :params => params,
                                    :request => { "sequence" => @sequence, "expected_revision" => revision,
                                                  "proposal_digest" => preview.fetch("proposal_digest") })

    assert_equal %w[refused proposal.changed none], result.values_at("status", "code", "effect")
    assert_equal 6, faces(group).length
  end

  def test_a_failed_cut_rolls_back_every_wall
    group = box("A", 100, [0, 0, 4, 3])
    calls = 0
    group.entities.define_singleton_method(:add_line) do |from, to|
      calls += 1
      raise IOError, "the host refused the cut" if calls > 2

      super(from, to)
    end

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal %w[failed operation.failed rolled_back], result.values_at("status", "code", "effect")
    group = live(group)
    assert_equal 6, faces(group).length
    assert_equal ["Outdoors"], walls(group).map { |record| record.fetch("boundary_condition") }.uniq
    assert_equal Z::Grade::Settings::DEFAULTS, Z::Grade::Settings.read(@model)
  end

  def test_a_thermal_bridge_on_an_edge_the_line_crosses_keeps_its_total_length
    group = box("A", 100, [0, 0, 4, 3])
    dictionaries = { "ph_composer.thermal_bridge" => { "record" => "{}" } }
    group.entities << Sketchup::Edge.new(190, metres([4, 0, 0]), metres([4, 0, 3]), dictionaries)

    split("grade" => { "height_m" => 1.0 })

    tagged = group.entities.to_a.grep(Sketchup::Edge).select { |edge|
      edge.attribute_dictionary("ph_composer.thermal_bridge")
    }
    assert_equal 2, tagged.length
    assert_in_delta 3.0, tagged.sum { |edge| (edge.end.position - edge.start.position).length * 0.0254 }, 1.0e-9
  end

  def test_solve_pairs_the_pieces_of_a_split_and_drops_their_grade
    box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    box("B", 200, [4, 0, 8, 3], :bottom => 1.0, :top => 3.0)

    result = invoke("ph_composer.zones.solve_adjacency",
                    "zones" => [zone_reference("A", 100), zone_reference("B", 200)])

    assert_equal "committed", result.fetch("effect"), result.inspect
    paired = all_faces.select { |face| face.dig("values", "boundary_condition") == "Surface" }
    assert_equal 2, paired.length
    assert(paired.none? { |face| face.dig("values", "grade") })
    assert_equal ["current"], paired.map { |face| face.fetch("adjacency_state") }.uniq
  end

  def test_a_stepped_surface_cuts_a_wall_along_its_step
    group = box("A", 100, [0, 0, 4, 3])
    terrain = terrain_group(900, [[-2, -2, 2, 5, 0.5], [2, -2, 6, 5, 1.5]])

    result = split("grade" => { "surface" => [[terrain.persistent_id]] })

    assert_equal "committed", result.fetch("effect"), result.inspect
    south = faces(group)[2]
    cut_id = STORE.read(south).dig("grade", "cut_id")
    below = records(group).find { |record| record["grade"] == { "cut_id" => cut_id, "side" => "below" } }
    assert_in_delta 4.0, area(group, [below]), 1.0e-6
    below_face = faces(group).find { |face| STORE.read(face) == below }
    assert_equal 6, below_face.outer_loop.vertices.length
    assert_equal({ "kind" => "surface", "height_m" => nil, "surface_paths" => [[900]] },
                 Z::Grade::Settings.read(@model))
  end

  def test_a_split_after_solve_leaves_the_pair_current
    box("A", 100, [0, 0, 4, 3])
    box("B", 200, [4, 0, 8, 3])
    invoke("ph_composer.zones.solve_adjacency", "zones" => [zone_reference("A", 100), zone_reference("B", 200)])

    result = split("grade" => { "height_m" => 1.0 })

    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 6, result.dig("value", "summary", "cut")
    paired = all_faces.select { |face| face.dig("values", "boundary_condition") == "Surface" }
    assert_equal 2, paired.length
    assert_equal ["current"], paired.map { |face| face.fetch("adjacency_state") }.uniq
  end

  private

  COPY_EXTENSION = PhComposer::Records::Extension.new(:namespace => "test.fixture.face_copy", :schema_version => 1)

  def split(params)
    @sequence += 1
    PhComposer::API.invoke(:context => @context, :name => ACTION, :params => params,
                           :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  def invoke(name, params)
    @sequence += 1
    PhComposer::API.invoke(:context => @context, :name => name, :params => params,
                           :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  def register_extension(extension)
    fixture = Module.new do
      define_singleton_method(:install) do |registry|
        registry.feature("test.fixture", :contract_version => 1).extension(extension)
      end
    end
    PhComposer::Registry.install([fixture])
  end

  def all_faces
    PhComposer::API.query(:context => @context, :name => "ph_composer.zones.faces.all").dig("value", "faces")
  end

  def zone_reference(letter, persistent_id)
    { "zone_id" => "zon_#{letter * 12}", "zone_path" => [persistent_id] }
  end

  def face_reference(group, face)
    zone_reference(group.name[-1], group.persistent_id)
      .merge("entity_path" => [face.persistent_id], "entity_id" => STORE.read(face).fetch("id"))
  end

  def duplicate_ids
    ids = @model.entities.to_a.grep(Sketchup::Group).flat_map { |group| records(group).map { |r| r.fetch("id") } }
    ids.tally.select { |_id, count| count > 1 }.keys
  end

  # Every Face's persistent id, record and area, and every instance's glue, as one comparable value.
  def snapshot(group)
    faces = faces(group).map do |face|
      [face.persistent_id, STORE.read(face),
       PhComposer::FaceCapture.call(face, Geom::Transformation.new).area_m2.round(9)]
    end
    glue = group.entities.to_a.grep(Sketchup::ComponentInstance).map do |instance|
      [instance.persistent_id, instance.glued_to&.persistent_id, instance.transformation.to_a]
    end
    [faces.sort_by(&:first), glue]
  end

  # The entity with this one's persistent id, as the Model holds it after an Undo or a rollback restored it.
  def live(entity)
    groups = @model.entities.to_a.grep(Sketchup::Group)
    (groups + groups.flat_map { |group|
      group.entities.to_a
    }).find { |found| found.persistent_id == entity.persistent_id }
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
