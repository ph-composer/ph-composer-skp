# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/grade_fixtures"
require_relative "../support/window_record_fixtures"
require_relative "../support/zone_options"
require_relative "../../src/ph_composer/features/windows/export"

# Authoring, batch validation, lifecycle (reclassify, Solve adjacencies, Split walls at grade, native split,
# Zone copy), and export section v3 behavior for Face `opaque_shading_factor` (#1103).
class FaceOpaqueShadingTest < PhComposerTestCase
  include GradeFixtures
  include WindowRecordFixtures
  include ZoneOptionsSupport

  API = PhComposer::API
  Z = PhComposer::Zones
  FACES = Z::Faces
  STORE = FACES::FACE_STORE
  INCH_TO_M = 0.0254

  def setup
    super
    PhComposer.compose
    @model = Sketchup.active_model
    settings = FACES::Settings
    settings::STORE.write(@model, settings::DEFAULTS.merge("suggest_on_make" => false))
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_set_zero_fractional_explicit_one_clear_undo_redo_and_reopen
    group = box("A", 100, [0, 0, 4, 3])
    south_row = face_rows.find { |row| row.dig("reference", "entity_id") == "fac_A00000000003" }
    roof_row = face_rows.find { |row| row.dig("values", "face_type") == "RoofCeiling" }
    refute south_row.fetch("values").key?("opaque_shading_factor")
    refute roof_row.fetch("values").key?("opaque_shading_factor")

    # Set 0 (numeric zero survives as 0.0, never substituted or dropped).
    zero_res = set_shading([south_row], 0, :expected => south_row.fetch("values"))
    assert_equal %w[completed committed], zero_res.values_at("status", "effect")
    read = find_face("fac_A00000000003")
    assert_equal true, read.fetch("values").key?("opaque_shading_factor")
    assert_equal 0.0, read.dig("values", "opaque_shading_factor")

    # RoofCeiling facing Outdoors is eligible; test fractional 0.4.
    roof_res = set_shading([roof_row], 0.4, :expected => roof_row.fetch("values"))
    assert_equal %w[completed committed], roof_res.values_at("status", "effect")
    assert_in_delta 0.4, find_face(roof_row.dig("reference", "entity_id")).dig("values", "opaque_shading_factor"), 1e-9

    # Explicit 1 is stored and distinct from unset.
    one_res = set_shading([read], 1, :expected => read.fetch("values"))
    assert_equal %w[completed committed], one_res.values_at("status", "effect")
    explicit_one = find_face("fac_A00000000003")
    assert_equal true, explicit_one.fetch("values").key?("opaque_shading_factor")
    assert_equal 1.0, explicit_one.dig("values", "opaque_shading_factor")

    # Undo restores 0.0; Redo restores 1.0.
    @model.undo
    assert_equal 0.0, find_face("fac_A00000000003").dig("values", "opaque_shading_factor")
    @model.redo
    assert_equal 1.0, find_face("fac_A00000000003").dig("values", "opaque_shading_factor")

    # Save and reopen preserves explicit 1.0 and 0.4 while leaving other walls unset.
    reopened_ctx = reopen_session("/tmp/ph-composer-opaque-shading.skp")
    south_after = list_face(reopened_ctx, "fac_A00000000003")
    roof_after = list_face(reopened_ctx, roof_row.dig("reference", "entity_id"))
    east_after = list_face(reopened_ctx, "fac_A00000000004")
    assert_equal 1.0, south_after.dig("values", "opaque_shading_factor")
    assert_in_delta 0.4, roof_after.dig("values", "opaque_shading_factor"), 1e-9
    refute east_after.fetch("values").key?("opaque_shading_factor")

    # Clearing removes the stored key and restores the legacy unset default.
    cleared = invoke_ctx(reopened_ctx, 1, "ph_composer.zones.faces.classify", {
      "faces" => [south_after.fetch("reference")],
      "intent" => { "opaque_shading_factor" => { "mode" => "clear" } },
      "expected_values" => south_after.fetch("values")
    })
    assert_equal %w[completed committed], cleared.values_at("status", "effect")
    refute list_face(reopened_ctx, "fac_A00000000003").fetch("values").key?("opaque_shading_factor")
    assert_equal 6, group.entities.grep(Sketchup::Face).length
  end

  def test_outdoors_floor_is_eligible_and_invalid_numbers_refuse_without_writing
    box("A", 100, [0, 0, 4, 3])
    floor = face_rows.find { |row| row.dig("values", "face_type") == "Floor" }
    # Reclassify Floor to Outdoors and set 0.25 in one classify call.
    made_outdoors = invoke("ph_composer.zones.faces.classify", {
      "faces" => [floor.fetch("reference")],
      "intent" => {
        "boundary_condition" => { "mode" => "set", "value" => "Outdoors" },
        "opaque_shading_factor" => { "mode" => "set", "value" => 0.25 }
      },
      "expected_values" => floor.fetch("values")
    })
    assert_equal %w[completed committed], made_outdoors.values_at("status", "effect")
    assert_in_delta 0.25, find_face(floor.dig("reference", "entity_id")).dig("values", "opaque_shading_factor"), 1e-9

    # Invalid numeric values refuse cleanly and leave the stored 0.25 untouched.
    current = find_face(floor.dig("reference", "entity_id"))
    [-0.01, 1.01, "0.5", true, false].each do |bad|
      refused = invoke("ph_composer.zones.faces.classify", {
        "faces" => [current.fetch("reference")],
        "intent" => { "opaque_shading_factor" => { "mode" => "set", "value" => bad } }
      })
      assert_equal %w[refused params.invalid none], refused.values_at("status", "code", "effect"),
                   "expected refusal for #{bad.inspect}"
    end
    [Float::NAN, Float::INFINITY].each do |bad|
      refused = invoke("ph_composer.zones.faces.classify", {
        "faces" => [current.fetch("reference")],
        "intent" => { "opaque_shading_factor" => { "mode" => "set", "value" => bad } }
      })
      assert_equal %w[refused request.malformed none], refused.values_at("status", "code", "effect"),
                   "expected refusal for #{bad.inspect}"
    end
    assert_in_delta 0.25, find_face(floor.dig("reference", "entity_id")).dig("values", "opaque_shading_factor"), 1e-9
  end

  def test_batch_edit_is_one_undo_step_and_invalid_batch_refuses_all_naming_invalid_faces
    box("A", 100, [0, 0, 4, 3])
    walls = face_rows.select { |row| row.dig("values", "face_type") == "Wall" }
    floor = face_rows.find { |row| row.dig("values", "face_type") == "Floor" }
    assert_equal "Ground", floor.dig("values", "boundary_condition")

    # Invalid batch (2 valid Outdoors walls + 1 Ground floor) refuses whole before mutating any Face.
    ops_before = @model.operations.length
    refused = set_shading([walls[0], floor, walls[1]], 0.4)
    assert_equal %w[refused face.opaque_shading_ineligible none], refused.values_at("status", "code", "effect")
    assert_includes refused.fetch("message"), floor.dig("reference", "entity_id")
    assert_equal [floor.fetch("reference")], refused.dig("detail", "faces")
    assert_equal ops_before, @model.operations.length
    refute find_face(walls[0].dig("reference", "entity_id")).fetch("values").key?("opaque_shading_factor")
    refute find_face(walls[1].dig("reference", "entity_id")).fetch("values").key?("opaque_shading_factor")

    # Valid batch over two Outdoors walls applies in one Undo operation.
    ok = set_shading([walls[0], walls[1]], 0.4)
    assert_equal %w[completed committed], ok.values_at("status", "effect")
    assert_equal ops_before + 1, @model.operations.length
    assert_equal [0.4, 0.4], [walls[0], walls[1]].map { |w|
      find_face(w.dig("reference", "entity_id")).dig("values", "opaque_shading_factor")
    }
    @model.undo
    [walls[0], walls[1]].each do |w|
      refute find_face(w.dig("reference", "entity_id")).fetch("values").key?("opaque_shading_factor")
    end
  end

  def test_air_boundary_is_ineligible_for_opaque_shading
    group = box("A", 100, [0, 0, 4, 3])
    air_entity = group.entities.grep(Sketchup::Face)[4]
    air_record = STORE.read(air_entity)
    STORE.write(air_entity, air_record.merge("face_type" => "AirBoundary"))
    air_row = find_face(air_record.fetch("id"))
    assert_equal "face.opaque_shading_ineligible", set_shading([air_row], 0.5).fetch("code")
  end

  def test_reclassifying_off_outdoors_surfaces_ignored_finding_and_omits_export
    box("A", 100, [0, 0, 4, 3])
    wall = find_face("fac_A00000000003")
    other_id = "fac_A00000000004"
    assert_equal "completed", set_shading([wall], 0.0).fetch("status")
    assert_equal "completed", set_shading([find_face(other_id)], 0.4).fetch("status")

    # Reclassify other_wall from Outdoors to Ground: value stays on record, flagged ignored, omitted from export.
    reclassified = invoke("ph_composer.zones.faces.classify", {
      "faces" => [find_face(other_id).fetch("reference")],
      "intent" => { "boundary_condition" => { "mode" => "set", "value" => "Ground" } }
    })
    assert_equal "completed", reclassified.fetch("status")

    row_after = find_face(other_id)
    assert_equal 0.4, row_after.dig("values", "opaque_shading_factor")
    ignored = row_after.fetch("findings").find { |f| f.fetch("code") == "face.opaque_shading_ignored" }
    refute_nil ignored
    assert_includes ignored.fetch("message"), "Ground"

    # Export preflight reports non-blocking face.opaque_shading_ignored.
    preflight = query("ph_composer.zones.faces.export_preflight").dig("value", "findings")
    pf_ignored = preflight.find do |f|
      f.fetch("code") == "face.opaque_shading_ignored" && f.fetch("object_id") == other_id
    end
    refute_nil pf_ignored
    assert_equal false, pf_ignored.fetch("blocks_export")

    # Export section v3 emits 0.0 on the Outdoors wall, omits ignored 0.4 on the Ground wall, omits unset walls.
    collection = PhComposer::Export::Collection.build(@model, :run_id => "run_opaque_shading")
    section = collection.document.fetch("sections").fetch(FACES::ExportProjection::SECTION)
    assert_equal 3, section.fetch("version")
    exported_by_id = section.fetch("records").to_h { |r| [r.fetch("id"), r] }
    assert_equal 0.0, exported_by_id.fetch("fac_A00000000003").fetch("opaque_shading_factor")
    refute exported_by_id.fetch(other_id).key?("opaque_shading_factor")
    refute exported_by_id.fetch("fac_A00000000006").key?("opaque_shading_factor")

    # Clear removes the ignored override and clears the finding.
    cleared = invoke("ph_composer.zones.faces.classify", {
      "faces" => [row_after.fetch("reference")],
      "intent" => { "opaque_shading_factor" => { "mode" => "clear" } }
    })
    assert_equal "completed", cleared.fetch("status")
    row_cleared = find_face(other_id)
    refute row_cleared.fetch("values").key?("opaque_shading_factor")
    assert_empty row_cleared.fetch("findings").select { |f| f.fetch("code") == "face.opaque_shading_ignored" }
  end

  def test_solve_adjacencies_strips_override_on_paired_surface_and_keeps_it_on_exterior_remainder
    # Full overlap: two touching boxes sharing the x=4 plane; both shared walls start Outdoors with 0.3 / 0.6.
    box("A", 100, [0, 0, 4, 3])
    box("B", 200, [4, 0, 8, 3])
    east_a = find_face("fac_A00000000004") # x=4 wall of A
    west_b = find_face("fac_B00000000006") # x=4 wall of B
    south_a = find_face("fac_A00000000003") # exterior south wall of A
    assert_equal "completed", set_shading([east_a], 0.3).fetch("status")
    assert_equal "completed", set_shading([west_b], 0.6).fetch("status")
    assert_equal "completed", set_shading([south_a], 0.0).fetch("status")

    zones = query("ph_composer.zones.list").dig("value", "zones").map { |z| z.fetch("reference") }
    solved = invoke("ph_composer.zones.solve_adjacency", { "zones" => zones })
    assert_equal %w[completed committed], solved.values_at("status", "effect")
    assert_empty solved.fetch("findings")

    east_a_after = find_face("fac_A00000000004")
    west_b_after = find_face("fac_B00000000006")
    south_a_after = find_face("fac_A00000000003")
    assert_equal "Surface", east_a_after.dig("values", "boundary_condition")
    assert_equal "Surface", west_b_after.dig("values", "boundary_condition")
    refute east_a_after.fetch("values").key?("opaque_shading_factor")
    refute west_b_after.fetch("values").key?("opaque_shading_factor")
    assert_equal 0.0, south_a_after.dig("values", "opaque_shading_factor")
  end

  def test_partial_overlap_solve_strips_paired_piece_and_preserves_exterior_remainder
    # Zone A x=[0,4], y=[0,6]; Zone B x=[4,8], y=[0,3]. The shared half on x=4 becomes Surface (no factor),
    # while A's exterior remainder y=[3,6] stays Outdoors and keeps 0.4.
    box("A", 100, [0, 0, 4, 6])
    box("B", 200, [4, 0, 8, 3])
    east_a = find_face("fac_A00000000004")
    assert_equal "completed", set_shading([east_a], 0.4).fetch("status")

    zones = query("ph_composer.zones.list").dig("value", "zones").map { |z| z.fetch("reference") }
    solved = invoke("ph_composer.zones.solve_adjacency", { "zones" => zones })
    assert_equal %w[completed committed], solved.values_at("status", "effect")
    assert_empty solved.fetch("findings")

    a_faces = face_rows.select { |row| row.dig("reference", "zone_id") == "zon_AAAAAAAAAAAA" }
    paired_a = a_faces.select { |row| row.dig("values", "boundary_condition") == "Surface" }
    assert_equal 1, paired_a.length
    refute paired_a.first.fetch("values").key?("opaque_shading_factor")

    # Remainder east wall piece kept 0.4.
    shaded_a = a_faces.select { |row| row.dig("values", "opaque_shading_factor") == 0.4 }
    assert_equal 1, shaded_a.length
    assert_equal "Outdoors", shaded_a.first.dig("values", "boundary_condition")
  end

  def test_partitioned_adjacency_strips_paired_pieces_and_preserves_exterior_remainder
    # Zone A x=[0,4], y=[0,9] meets Zone B y=[0,3] and Zone C y=[3,6] along x=4 (PartitionAndPairStep).
    box("A", 100, [0, 0, 4, 9])
    box("B", 200, [4, 0, 8, 3])
    box("C", 300, [4, 3, 8, 6])
    assert_equal "completed", set_shading([find_face("fac_A00000000004")], 0.4).fetch("status")

    zones = query("ph_composer.zones.list").dig("value", "zones").map { |z| z.fetch("reference") }
    solved = invoke("ph_composer.zones.solve_adjacency", { "zones" => zones })
    assert_equal %w[completed committed], solved.values_at("status", "effect")
    assert_empty solved.fetch("findings")

    a_faces = face_rows.select { |row| row.dig("reference", "zone_id") == "zon_AAAAAAAAAAAA" }
    paired_a = a_faces.select { |row| row.dig("values", "boundary_condition") == "Surface" }
    assert_equal 2, paired_a.length
    assert paired_a.none? { |row| row.fetch("values").key?("opaque_shading_factor") }

    shaded_a = a_faces.select { |row| row.dig("values", "opaque_shading_factor") == 0.4 }
    assert_equal 1, shaded_a.length
    assert_equal "Outdoors", shaded_a.first.dig("values", "boundary_condition")
  end

  def test_split_walls_at_grade_keeps_override_above_grade_and_strips_below_grade
    group = box("A", 100, [0, 0, 4, 3])
    south = find_face("fac_A00000000003")
    assert_equal "completed", set_shading([south], 0.4).fetch("status")

    result = split("grade" => { "height_m" => 1.0 })
    assert_equal "committed", result.fetch("effect"), result.inspect

    south_pieces = face_records(group).select do |rec|
      rec.fetch("face_type") == "Wall" && rec.dig("grade", "cut_id")
    end
    above = south_pieces.select { |r| r.dig("grade", "side") == "above" && r["opaque_shading_factor"] == 0.4 }
    below = south_pieces.select { |r| r.dig("grade", "side") == "below" }
    assert_equal 1, above.length
    assert below.none? { |r| r.key?("opaque_shading_factor") }
  end

  def test_grade_split_strips_ignored_override_on_wall_already_ground_before_reexposure
    box("A", 100, [0, 0, 4, 3])
    south = find_face("fac_A00000000003")
    assert_equal "completed", set_shading([south], 0.4).fetch("status")
    assert_equal "completed", invoke("ph_composer.zones.faces.classify", {
      "faces" => [find_face("fac_A00000000003").fetch("reference")],
      "intent" => { "boundary_condition" => { "mode" => "set", "value" => "Ground" } }
    }).fetch("status")
    assert_equal 0.4, find_face("fac_A00000000003").dig("values", "opaque_shading_factor")

    # Apply grade wholly above the wall: strips the stale override even though the wall was already Ground.
    assert_equal "committed", split("grade" => { "height_m" => 5.0 }).fetch("effect")
    refute find_face("fac_A00000000003").fetch("values").key?("opaque_shading_factor")

    # Lowering grade later re-exposes the wall as Outdoors without reviving the old 0.4 factor.
    assert_equal "committed", split("grade" => { "height_m" => -1.0 }).fetch("effect")
    reexposed = find_face("fac_A00000000003")
    assert_equal "Outdoors", reexposed.dig("values", "boundary_condition")
    refute reexposed.fetch("values").key?("opaque_shading_factor")
  end

  def test_native_split_repair_and_zone_copy_preserve_override_independently
    group = box("A", 100, [0, 0, 4, 3])
    south_row = find_face("fac_A00000000003")
    assert_equal "completed", set_shading([south_row], 0.4).fetch("status")

    # Simulate native SketchUp split copying the Face record onto a second piece, then repair split identities.
    south_entity = group.entities.grep(Sketchup::Face).find { |f| STORE.read(f)&.fetch("id") == "fac_A00000000003" }
    split_copy = Sketchup::Face.new(199, {}, :points => south_entity.vertices.map(&:position),
                                             :normal => south_entity.normal)
    STORE.write(split_copy, STORE.read(south_entity))
    Z::STAMP_STORE.write(split_copy, Z::STAMP_STORE.read(south_entity))
    group.entities << split_copy

    zone_ref = query("ph_composer.zones.list").dig("value", "zones", 0, "reference")
    repaired = invoke("ph_composer.zones.repair_split_face", {
      "zone" => zone_ref, "face_id" => "fac_A00000000003", "zones" => [zone_ref],
      "retaining_entity_path" => [south_entity.persistent_id]
    })
    assert_equal %w[completed committed], repaired.values_at("status", "effect")
    piece_ids = repaired.dig("value", "pieces").map { |p| p.dig("after", "entity_id") }
    assert_equal 2, piece_ids.uniq.length
    piece_ids.each do |pid|
      assert_in_delta 0.4, find_face(pid).dig("values", "opaque_shading_factor"), 1e-9
    end

    # Editing one split piece leaves the other at 0.4.
    second_id = (piece_ids - ["fac_A00000000003"]).first
    assert_equal "completed", set_shading([find_face(second_id)], 0.0).fetch("status")
    assert_in_delta 0.4, find_face("fac_A00000000003").dig("values", "opaque_shading_factor"), 1e-9
    assert_equal 0.0, find_face(second_id).dig("values", "opaque_shading_factor")
  end

  def test_zone_copy_make_independent_preserves_override_locally_without_affecting_original
    original = box("A", 100, [0, 0, 4, 3])
    assert_equal "completed", set_shading([find_face("fac_A00000000003")], 0.4).fetch("status")

    # Duplicate the Zone Group in the active building (separate storage with copied Zone & Face records).
    copied_faces = original.entities.grep(Sketchup::Face).each_with_index.map do |face, idx|
      dup_face = Sketchup::Face.new(301 + idx, {}, :points => face.vertices.map(&:position), :normal => face.normal)
      STORE.write(dup_face, STORE.read(face))
      Z::STAMP_STORE.write(dup_face, Z::STAMP_STORE.read(face))
      dup_face
    end
    copy_group = Sketchup::Group.new(300, Sketchup::Entities.new(copied_faces), :name => "A copy")
    Z::ZONE_STORE.write(copy_group, Z::ZONE_STORE.read(original))
    @model.entities << copy_group
    treat_duplicates_as_existing(@model)

    repaired = invoke("ph_composer.zones.repair_identity", { "zone_path" => [300] })
    assert_equal %w[completed committed], repaired.values_at("status", "effect")

    copy_rows = face_rows.select { |row| row.dig("reference", "zone_path").last == 300 }
    copied_shaded = copy_rows.find { |row| row.dig("values", "opaque_shading_factor") == 0.4 }
    refute_nil copied_shaded
    refute_equal "fac_A00000000003", copied_shaded.dig("reference", "entity_id")

    # Changing the copy's Face to 0.0 leaves the original Face at 0.4.
    assert_equal "completed", set_shading([copied_shaded], 0.0).fetch("status")
    assert_in_delta 0.4, find_face("fac_A00000000003").dig("values", "opaque_shading_factor"), 1e-9
    assert_equal 0.0, find_face(copied_shaded.dig("reference", "entity_id")).dig("values", "opaque_shading_factor")
  end

  def test_shared_definition_make_independent_preserves_override_locally
    original = box("A", 100, [0, 0, 4, 3])
    assert_equal "completed", set_shading([find_face("fac_A00000000003")], 0.4).fetch("status")

    copy = Sketchup::Group.new(400, original.entities, :name => "A shared copy")
    Z::ZONE_STORE.write(copy, Z::ZONE_STORE.read(original))
    @model.entities << copy
    treat_duplicates_as_existing(@model)

    isolated = invoke("ph_composer.zones.make_independent", { "zone_path" => [400] })
    assert_equal %w[completed committed], isolated.values_at("status", "effect")
    assert isolated.dig("value", "storage_isolated")

    copy_rows = face_rows.select { |row| row.dig("reference", "zone_path").last == 400 }
    copied_shaded = copy_rows.find { |row| row.dig("values", "opaque_shading_factor") == 0.4 }
    refute_nil copied_shaded
    refute_equal "fac_A00000000003", copied_shaded.dig("reference", "entity_id")

    assert_equal "completed", set_shading([copied_shaded], 0.0).fetch("status")
    assert_in_delta 0.4, find_face("fac_A00000000003").dig("values", "opaque_shading_factor"), 1e-9
    assert_equal 0.0, find_face(copied_shaded.dig("reference", "entity_id")).dig("values", "opaque_shading_factor")
  end

  def test_host_override_never_transfers_to_hosted_window_export
    group = box("A", 100, [0, 0, 8, 6], :top => 6.0)
    south_face = group.entities.grep(Sketchup::Face).find { |f| STORE.read(f)&.fetch("id") == "fac_A00000000003" }
    unit, type, products, settings = build_hosted_window(group, south_face)

    before = assess_window(south_face, type, products, settings)
    assert_equal "completed", set_shading([find_face("fac_A00000000003")], 0.0).fetch("status")
    after = assess_window(south_face, type, products, settings)

    assert_equal before.apertures, after.apertures
    assert_equal before.constructions, after.constructions
    refute PhComposer::Windows::Units.read(unit).key?("opaque_shading_factor")
    assert after.apertures.none? { |row| row.key?("opaque_shading_factor") }
    assert after.constructions.none? { |row| row.key?("opaque_shading_factor") }
  end

  def test_large_invalid_batch_refusal_stays_bounded_under_agent_access_budget
    group = box("A", 100, [0, 0, 4, 3])
    template = group.entities.grep(Sketchup::Face).first
    249.times do |idx|
      extra = Sketchup::Face.new(1000 + idx, {}, :points => template.vertices.map(&:position),
                                                 :normal => template.normal)
      STORE.write(extra, STORE.read(template).merge("id" => format("fac_G%011d", idx + 1)))
      Z::STAMP_STORE.write(extra, Z::STAMP_STORE.read(template))
      group.entities << extra
    end
    ground_rows = face_rows.select { |row| row.dig("values", "boundary_condition") == "Ground" }
    assert_equal 250, ground_rows.length

    refused = set_shading(ground_rows, 0.4)
    assert_equal %w[refused face.opaque_shading_ineligible none], refused.values_at("status", "code", "effect")
    assert_equal 250, refused.dig("detail", "total_ineligible")
    assert_equal true, refused.dig("detail", "truncated")
    assert_equal 50, refused.dig("detail", "faces").length
    assert_operator JSON.generate(refused).bytesize, :<, PhComposer::Pages::REPLY_BYTES
  end

  def test_host_override_never_transfers_to_shared_assembly_or_shading_object
    box("A", 100, [0, 0, 4, 3])
    south = find_face("fac_A00000000003")
    east = find_face("fac_A00000000004")

    # Assign a real Assembly to both walls, then set opaque_shading_factor on south only.
    asm = invoke("ph_composer.assemblies.assemblies.create", {
      "values" => { "name" => "Ext Wall", "type" => "Wall", "exterior_condition" => "Outdoors" }
    }).dig("value", "id")
    targets = [south, east].map { |r| { "reference" => r.fetch("reference"), "expected_values" => r.fetch("values") } }
    assert_equal "completed", invoke("ph_composer.zones.faces.assign_assembly", {
      "assembly_id" => asm, "targets" => targets
    }).fetch("status")
    assert_equal "completed", set_shading([find_face("fac_A00000000003")], 0.0).fetch("status")

    # East wall sharing the Assembly remains unset; Assembly record has no opaque_shading_factor.
    refute find_face("fac_A00000000004").fetch("values").key?("opaque_shading_factor")
    asm_row = query("ph_composer.assemblies.assemblies.all").dig("value", "records").find { |r| r.fetch("id") == asm }
    refute asm_row.fetch("values").key?("opaque_shading_factor")

    # A separate Shading Face carries no opaque_shading_factor in the shading export section.
    shade_pts = [[0, 0, 5], [4, 0, 5], [4, 3, 5], [0, 3, 5]].map { |pt| metres(pt) }
    shade_face = Sketchup::Face.new(901, {}, :points => shade_pts, :normal => Geom::Vector3d.new(0, 0, 1))
    shade_group = Sketchup::Group.new(900, Sketchup::Entities.new([shade_face]), :name => "Roof Shade")
    PhComposer::Shading::Mark::STORE.write(shade_group, { "schema_version" => 1 })
    @model.entities << shade_group
    collection = PhComposer::Export::Collection.build(@model, :run_id => "run_shade_isolation")
    shades = collection.document.dig("sections", "ph_composer.shading.export.shades", "records")
    assert_equal 1, shades.length
    refute shades.first.key?("opaque_shading_factor")
  end

  private

  def query(name, params = {})
    API.query(:context => @context, :name => name, :params => params)
  end

  def invoke(name, params = {}, digest = nil)
    @sequence += 1
    req = { "sequence" => @sequence, "expected_revision" => @session.revision }
    req["proposal_digest"] = digest if digest
    API.invoke(:context => @context, :name => name, :params => params, :request => req)
  end

  def split(params)
    invoke("ph_composer.zones.grade.split", params)
  end

  def face_records(group)
    group.entities.grep(Sketchup::Face).filter_map { |face| STORE.read(face) }
  end

  def face_rows
    query("ph_composer.zones.faces.all").dig("value", "faces")
  end

  def find_face(id)
    face_rows.find { |row| row.dig("reference", "entity_id") == id }
  end

  def set_shading(rows, value, expected: nil)
    params = {
      "faces" => rows.map { |row| row.fetch("reference") },
      "intent" => { "opaque_shading_factor" => { "mode" => "set", "value" => value } }
    }
    params["expected_values"] = expected if expected
    invoke("ph_composer.zones.faces.classify", params)
  end

  def reopen_session(path)
    @model.save(path)
    Sketchup.open_file(path)
    API.connect(:session_id => PhComposer::Sessions.for(Sketchup.active_model).id)
  end

  def list_face(context, id)
    rows = API.query(:context => context, :name => "ph_composer.zones.faces.list").dig("value", "faces")
    rows.find { |row| row.dig("reference", "entity_id") == id }
  end

  def build_hosted_window(group, host_face)
    type = window_record
    type["elements"].first.merge!(
      "glazing_id" => "glz_AAAAAAAAAAAA", "operation" => { "type" => "fixed", "directions" => [] },
      "frames" => W::Types::SIDES.to_h { |side| [side, "frm_AAAAAAAAAAAA"] }
    )
    products = {
      "frames" => { "frm_AAAAAAAAAAAA" => { "id" => "frm_AAAAAAAAAAAA", "name" => "Frame",
                                            "width_m" => 0.1, "uf_w_m2k" => 1.0, "psi_g_w_mk" => 0.03 } },
      "glazings" => { "glz_AAAAAAAAAAAA" => { "id" => "glz_AAAAAAAAAAAA", "name" => "Glazing",
                                              "ug_w_m2k" => 0.6, "g_value" => 0.5 } },
      "psi_install_types" => { "psi_AAAAAAAAAAAA" => { "id" => "psi_AAAAAAAAAAAA", "name" => "Standard",
                                                       "psi_w_mk" => 0.04 } }
    }
    settings = W::Settings::DEFAULTS.merge("default_psi_install_id" => "psi_AAAAAAAAAAAA",
                                           "default_install_depth_m" => 0.1)
    plan = W::Units::DefinitionPlan.build(type)
    definition = W::Units::DefinitionWriter.create(:model => @model, :type => type, :plan => plan)
    W::Units::DefinitionIndex.write(@model, { type["id"] => definition.persistent_id }, :expected => {})
    plane = W::Placement::Plane.new(PhComposer::FaceCapture.call(host_face, Geom::Transformation.new))
    axes = [plane.x_axis, plane.y_axis, plane.normal]
    transform = Geom::Transformation.new(axes.flat_map { |a| a + [0] } + [1.5 / INCH_TO_M, 0, 2.5 / INCH_TO_M, 1])
    unit = group.entities.add_instance(definition, transform)
    unit.glued_to = host_face
    W::Units.write(unit, { "id" => "wun_AAAAAAAAAAAA", "schema_version" => 1,
                           "window_type_id" => type["id"], "anchor" => "sill_center" })
    [unit, type, products, settings]
  end

  def assess_window(host_face, type, products, settings)
    snap = PhComposer::Export::GeometrySnapshot.capture(@model, :revision => 0)
    entry = snap.entries.find { |e| e.kind == "face" && e.path.last == host_face.persistent_id }
    PhComposer::Windows::ExportProjection.assess(
      :snapshot => snap, :types => { type["id"] => type }, :products => products, :settings => settings,
      :faces => [{ "path" => entry.path, "geometry" => entry.geometry, "zone_id" => "zon_AAAAAAAAAAAA",
                   "left_out" => false, "record" => STORE.read(host_face) }]
    )
  end

  def invoke_ctx(context, sequence, name, params)
    rev = API.query(:context => context, :name => "ph_composer.zones.list").fetch("revision")
    API.invoke(:context => context, :name => name, :params => params,
               :request => { "sequence" => sequence, "expected_revision" => rev })
  end
end
