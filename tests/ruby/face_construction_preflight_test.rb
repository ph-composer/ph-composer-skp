# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/assembly_assignment_fixtures"
require_relative "../support/construction_export_fixtures"

class FaceConstructionPreflightTest < PhComposerTestCase
  include AssemblyAssignmentFixtures
  include ConstructionExportFixtures

  def setup
    super
    assignment_setup
    assignment_zone(800)
    assignment_classify(assignment_faces, "face_type" => { "mode" => "set", "value" => "Wall" },
                                          "boundary_condition" => { "mode" => "set", "value" => "Outdoors" })
  end

  def findings
    assignment_query("#{FACE_PREFIX}.export_preflight").fetch("findings")
  end

  def test_missing_and_incomplete_assembly_block_the_named_face_with_locate
    missing = findings.find { |row| row["code"] == "construction.missing" }
    assert missing.fetch("blocks_export")
    assert_equal assignment_faces.first.fetch("reference"), missing.dig("locate", "params", "faces").first
    id = assignment_assembly("Empty")
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params(assignment_faces, id))
    incomplete = findings.find { |row| row["code"] == "construction.incomplete" }
    assert incomplete.fetch("blocks_export")
    # The sentence names the Assembly as the user knows it and carries no record id; the Face is the
    # finding's object.
    assert_equal "This Face's Assembly Empty is not finished: A Layer-Segment has no Material.",
                 incomplete.fetch("message")
    refute_includes incomplete.fetch("message"), id
    assert_match(/\Afac_/, incomplete.fetch("object_id"))
    assert_equal "This Face has no Assembly.", missing.fetch("message")
  end

  def test_dangling_and_invalid_references_have_distinct_blocking_rows
    face = assignment_building.entities.to_a.first.entities.to_a.first
    record = STORE.read(face).merge("assembly_id" => "asm_Dangling0001")
    STORE.write(face, record)
    assert_equal ["construction.dangling"], findings.map { |row| row.fetch("code") }
    kind = PhComposer::Assemblies::Assembly::Schema::KIND
    kind.store.write(@model, "id" => record.fetch("assembly_id"), "schema_version" => 1, "name" => 42)
    assert_equal ["construction.invalid"], findings.map { |row| row.fetch("code") }
  end

  def test_no_boundary_omission_has_no_assembly_blocker
    assignment_classify(assignment_faces, "boundary_condition" => { "mode" => "clear" })
    assert_equal ["face.boundary_unassigned"], findings.map { |row| row.fetch("code") }
    refute findings.first.fetch("blocks_export")
  end

  def test_honeybee_translation_constraints_block_only_through_emitted_assignment
    id = seed_export_construction
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params(assignment_faces, id))
    assert_empty findings
    kind = PhComposer::Assemblies::Materials::Schema::KIND
    material = kind.store.read(@model, "mat_Wool00000001")
    kind.store.write(@model, material.merge("specific_heat_j_kgk" => 99))
    assert_equal ["construction.incomplete"], findings.map { |row| row.fetch("code") }
    assert_includes findings.first.fetch("message"), "100 J/kgK"
    record_rows = assignment_query("ph_composer.assemblies.export_preflight").fetch("findings")
    refute record_rows.any? { |row| row.fetch("blocks_export") }
    kind.store.write(@model, material)
    assembly_kind = PhComposer::Assemblies::Assembly::Schema::KIND
    assembly = assembly_kind.store.read(@model, id)
    template = assembly.fetch("layers").first
    assembly["layers"] = 10.times.map do |index|
      layer = PhComposer::DeepCopy.call(template)
      layer["id"] = format("lyr_%012d", index)
      layer.fetch("segments").first["id"] = format("seg_%012d", index)
      layer
    end
    assembly_kind.store.write(@model, assembly)
    assert_empty findings
    last = PhComposer::DeepCopy.call(template)
    last["id"] = "lyr_999999999999"
    last.fetch("segments").first["id"] = "seg_999999999999"
    assembly.fetch("layers") << last
    assembly_kind.store.write(@model, assembly)
    assert_equal ["construction.incomplete"], findings.map { |row| row.fetch("code") }
    assert_includes findings.first.fetch("message"), "10 thermal Layers"
    record_rows = assignment_query("ph_composer.assemblies.export_preflight").fetch("findings")
    refute record_rows.any? { |row| row.fetch("blocks_export") }
  end

  def test_stale_surface_omission_has_no_assembly_requirement
    rows = assignment_pair(2000).select { |row| row.dig("values", "boundary_condition") == "Surface" }
    id = assignment_assembly("Empty assigned to omitted Surface")
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params(rows, id))
    zone_ids = assignment_query("ph_composer.zones.list").fetch("zones").map { |row| row.dig("reference", "zone_path") }
    group = PhComposer::OccurrencePath.entity_at(@model, zone_ids.last)
    group.transformation = Geom::Transformation.translation([10, 0, 0])
    pair_ids = rows.map { |row| row.fetch("reference").fetch("entity_id") }
    pair_findings = findings.select { |row| pair_ids.include?(row.fetch("object_id")) }
    assert_equal ["adjacency.stale"], pair_findings.map { |row| row.fetch("code") }.uniq
    refute pair_findings.any? { |row| row.fetch("blocks_export") }
  end

  def test_an_unassigned_interior_pair_within_one_building_segment_needs_no_assembly
    ids = surface_ids(assignment_pair(2100))
    assert_empty findings.select { |row| ids.include?(row.fetch("object_id")) }
  end

  def test_an_unassigned_interior_pair_across_building_segments_blocks_on_both_sides
    ids = surface_ids(assignment_pair(2200))
    zone_paths = assignment_query("ph_composer.zones.list")
                 .fetch("zones").map { |row| row.dig("reference", "zone_path") }
    move_to_new_segment(zone_paths.last)
    rows = findings.select { |row| ids.include?(row.fetch("object_id")) }
    assert_equal [["construction.missing", true]] * 2, rows.map { |row| row.values_at("code", "blocks_export") }
    assert_equal "This interior Face joins two Building-Segments, so it needs an Assembly.", rows.first["message"]
  end

  def test_a_pair_that_does_not_hold_one_assembly_reversed_blocks
    rows = assignment_pair(2300).select { |row| row.dig("values", "boundary_condition") == "Surface" }
    id = assignment_assembly("Unfinished but present")
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params([rows.first], id))
    second_zone_path = assignment_query("ph_composer.zones.list").fetch("zones").last.dig("reference", "zone_path")
    entity = PhComposer::OccurrencePath.entity_at(@model, second_zone_path).entities.to_a.first
    STORE.write(entity, STORE.read(entity).tap { |row| row.delete("assembly_reversed") })
    mismatch = findings.select { |row| row.fetch("code") == "face.assembly_pair_mismatch" }
    assert_equal 2, mismatch.length
    assert mismatch.all? { |row| row.fetch("blocks_export") }
  end

  def test_ground_film_on_a_stack_that_continues_outdoors_explains_grade_reuse
    outdoors = assignment_faces.first
    second_zone, = assignment_zone(2400)
    ground = assignment_faces.find { |face| face.dig("reference", "zone_path") == assignment_zone_path(second_zone) }
    assignment_classify([ground], "face_type" => { "mode" => "set", "value" => "Wall" },
                                  "boundary_condition" => { "mode" => "set", "value" => "Ground" })
    assembly = assembly_with_film("Ground")
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params(assignment_faces, assembly))

    rows = findings
    assert_equal [["face.assembly_exterior_condition_mismatch", outdoors.dig("reference", "entity_id"), false]],
                 rows.map { |row| row.values_at("code", "object_id", "blocks_export") }
    row = rows.first
    assert_includes row.fetch("message"), "This Face's Boundary condition is Outdoors."
    assert_includes row.fetch("message"), "Exterior condition is Ground"
    assert_includes row.fetch("message"), "exterior film resistance for its effective U-value"
    assert_includes row.fetch("message"), "continues across grade"
    assert_includes row.fetch("message"), "correct the Face boundary or assign an Assembly"
    assert_equal [outdoors.fetch("reference")], row.dig("locate", "params", "faces")
  end

  def test_attached_zone_film_guidance_names_only_the_authored_surface_side
    pair = assignment_pair(2500).select { |face| face.dig("values", "boundary_condition") == "Surface" }
    assembly = assembly_with_film("AttachedZone")
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params([pair.first], assembly))

    paired_faces = assignment_faces.select { |face| face.dig("values", "boundary_condition") == "Surface" }
    assert_equal [[assembly, nil], [assembly, true]],
                 paired_faces.map { |face| face.fetch("values").values_at("assembly_id", "assembly_reversed") }
    pair_findings = findings.select { |row| surface_ids(pair).include?(row.fetch("object_id")) }
    assert_equal [["face.assembly_exterior_condition_mismatch", pair.first.dig("reference", "entity_id"), false]],
                 pair_findings.map { |row| row.values_at("code", "object_id", "blocks_export") }
    message = pair_findings.first.fetch("message")
    assert_includes message, "This Face's Boundary condition is Surface."
    assert_includes message, "Exterior condition is Attached zone"
    assert_includes message, "both sides use one Assembly with one side reversed"
  end

  # An interior Assembly is right on a Surface pair and wrong anywhere else, and never makes a Face a Surface.
  def test_an_interior_assembly_matches_a_surface_pair_and_warns_on_an_outdoor_face
    pair = assignment_pair(2500).select { |face| face.dig("values", "boundary_condition") == "Surface" }
    assembly = assembly_with_film("Surface")
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params([pair.first], assembly))
    assert_empty findings.select { |row| surface_ids(pair).include?(row.fetch("object_id")) }

    outdoors = assignment_faces.find { |face| face.dig("values", "boundary_condition") == "Outdoors" }
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params([outdoors], assembly))
    row = findings.find { |finding| finding.fetch("object_id") == outdoors.dig("reference", "entity_id") }
    assert_equal "face.assembly_exterior_condition_mismatch", row.fetch("code")
    assert_includes row.fetch("message"), "Exterior condition is Interior"
  end

  def test_a_ventilated_cladding_film_mismatch_still_warns
    id = seed_export_construction
    assignment_classify(assignment_faces, "boundary_condition" => { "mode" => "set", "value" => "Adiabatic" })
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params(assignment_faces, id))

    rows = findings
    assert_equal [["face.assembly_exterior_condition_mismatch", false]],
                 rows.map { |row| row.values_at("code", "blocks_export") }
    message = rows.first.fetch("message")
    assert_includes message, "This Face's Boundary condition is To neighbour."
    assert_includes message, "Exterior condition is Ventilated cladding"
    assert_includes message, "correct the Face boundary or assign an Assembly"
  end

  def move_to_new_segment(zone_path)
    all = assignment_query("ph_composer.zones.options.all")
    before = all.fetch("building_segments").map do |row|
      { "id" => row.fetch("id"), "name" => row.dig("values", "name"), "colour" => row.dig("values", "colour") }
    end
    default = all.fetch("default_segment_id")
    added = assignment_invoke("ph_composer.zones.options.manage",
                              "collection" => "building_segment", "expected_options" => before,
                              "options" => before + [{ "id" => "new:annex", "name" => "Annex", "colour" => "#336699" }],
                              "default_segment_id" => default, "expected_default_segment_id" => default,
                              "replacements" => {})
    assert_equal "completed", added.fetch("status"), added.inspect
    zone = assignment_query("ph_composer.zones.list").fetch("zones").find do |row|
      row.dig("reference", "zone_path") == zone_path
    end
    values = zone.fetch("values").merge("building_segment_id" => added.dig("value", "created_ids", "new:annex"))
    moved = assignment_invoke("ph_composer.zones.update", "reference" => zone.fetch("reference"),
                                                          "expected_values" => zone.fetch("values"), "values" => values)
    assert_equal "completed", moved.fetch("status"), moved.inspect
  end

  def surface_ids(rows)
    rows.select { |row| row.dig("values", "boundary_condition") == "Surface" }
        .map { |row| row.dig("reference", "entity_id") }
  end

  def test_complete_assembly_and_explicit_mismatch_are_nonblocking
    fixture = JSON.parse(File.read(File.join(TESTS_ROOT, "fixtures", "assemblies", "authoring.json")))
    fixture.fetch("materials").each { |row| PhComposer::Assemblies::Materials::Schema::KIND.store.write(@model, row) }
    row = fixture.fetch("assemblies").find { |entry| entry["id"] == "asm_Single000001" }
    PhComposer::Assemblies::Assembly::Schema::KIND.store.write(@model, row.merge("type" => "Floor"))
    assignment_invoke("#{FACE_PREFIX}.assign_assembly", assignment_params(assignment_faces, row.fetch("id")))
    assert_equal ["face.assembly_type_mismatch"], findings.map { |finding| finding.fetch("code") }
    refute findings.first.fetch("blocks_export")
    assert_equal "This Face's type is Wall; its Assembly's type is Floor.", findings.first.fetch("message")
  end

  def assembly_with_film(exterior)
    id = seed_export_construction
    before = { "exterior_condition" => "Outdoors", "ventilated_cladding" => true }
    values = { "exterior_condition" => exterior, "ventilated_cladding" => false }
    result = assignment_invoke("#{ASSEMBLY_PREFIX}.update", "id" => id, "values" => values, "expected_values" => before)
    assert_equal "completed", result.fetch("status"), result.inspect
    id
  end
end
