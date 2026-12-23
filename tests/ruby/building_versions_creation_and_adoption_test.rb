# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require_relative "../support/construction_export_fixtures"
require_relative "../support/managed_zone_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/window_record_fixtures"

# Tests First Zone wrapping, root Zone/Piping/Ducting adoption, and adopt_outside.
class BuildingVersionsCreationAndAdoptionTest < PhComposerTestCase
  include ConstructionExportFixtures
  include ManagedZoneFixtures
  include SpaceFixtures
  include WindowRecordFixtures

  API = PhComposer::API
  BV = PhComposer::BuildingVersions
  Scope = PhComposer::Scope
  ZONE_STORE = PhComposer::Zones::ZONE_STORE
  FACE_STORE = PhComposer::Zones::Faces::FACE_STORE
  STAMP_STORE = PhComposer::Zones::STAMP_STORE
  INCHES = 1.0 / 0.0254
  UUID_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
  PATH_ID_PATTERN = /\A(?:duct|duct_seg|pipe|pipe_seg|tb)_[0-9a-f]+\z/
  PYTHON_EXPORT = <<~PY
    import sys
    from ph_composer_translation.entry import export_json
    print(export_json(sys.stdin.read()))
  PY

  def setup
    super
    PhComposer.compose
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_first_zone_creates_building_group_migrates_defaults_stays_at_root_and_undoes
    enable_suggest_on_make(true)
    @model.entities << box_group(100)

    preview = API.preview(:context => @context, :name => "ph_composer.zones.make",
                          :params => { "parent_path" => [], "entity_ids" => [100] })
    assert_equal "completed", preview.fetch("status"), preview.inspect
    result = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] },
                    :digest => preview.fetch("proposal_digest"))

    assert_equal %w[completed committed], result.values_at("status", "effect")
    value = result.fetch("value")
    assert_equal [true, false, "Building"],
                 [value.fetch("created_version"), value.fetch("adopted_into_version"), value.fetch("version_name")]
    assert_match(/\Abvr_/, value.fetch("version_id"))
    assert_match(/\Azon_/, value.fetch("zone_id"))
    assert_nil @model.active_path

    building = Scope.active(@model).group
    assert_equal "Building", building.name
    assert_equal [value.fetch("version_id"), [value.fetch("version_id")]],
                 [BV.state(@model).fetch("active_id"), BV.state(@model).fetch("order")]
    assert_nil @model.attribute_dictionary(PhComposer::Zones::Options::SEGMENTS.store.dictionary)
    assert_nil @model.attribute_dictionary(PhComposer::Zones::Options::SETTINGS.store.dictionary)
    refute_empty PhComposer::Zones::Options::SETTINGS.store.ids(building)
    assert query("ph_composer.zones.faces.list").dig("value", "faces").all? { |row| row.dig("values", "face_type") }

    @model.undo
    assert_nil BV.state(@model)
    assert_equal [100], @model.entities.to_a.map(&:persistent_id)
    assert_nil ZONE_STORE.read(@model.entities.to_a.first)

    @model.redo
    assert_equal value.fetch("version_id"), BV.state(@model).fetch("active_id")
    assert_equal 1, Scope.active(@model).group.entities.grep(Sketchup::Group).length
    assert query("ph_composer.zones.faces.list").dig("value", "faces").all? { |row| row.dig("values", "face_type") }
  end

  def test_first_zone_with_loose_root_zone_and_version_records_migrates_only_version_records
    old_zone = box_group(200)
    ZONE_STORE.write(old_zone, managed_zone_record(:model => @model, :id => "zon_OLD000000001", :name => "Legacy"))
    asm_id = seed_export_construction
    vent = seed_version_extra_records(@model)
    @model.entities << old_zone << box_group(100)

    result = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] })
    assert_equal "completed", result.fetch("status"), result.inspect

    building = Scope.active(@model).group
    assert_equal [100], building.entities.to_a.map(&:persistent_id)
    assert_includes @model.entities.to_a.map(&:persistent_id), 200
    assert_equal 1, query("ph_composer.building_versions.list").dig("value", "outside_count")
    zone_names = query("ph_composer.zones.list").dig("value", "zones").map { |row| row.dig("values", "name") }
    assert_equal ["Zone 1"], zone_names

    assert_empty store(PhComposer::Mechanical::VENTILATOR_KIND).ids(@model)
    refute_nil store(PhComposer::Mechanical::VENTILATOR_KIND).read(building, vent.fetch("id"))
    refute_nil PhComposer::Assemblies::Assembly::Schema::KIND.store.read(@model, asm_id)
  end

  def test_root_make_zone_adopts_into_active_version_preserving_world_transform_and_undo
    enable_suggest_on_make(true)
    @model.entities << box_group(100)
    first = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] })
    building = Scope.active(@model).group
    building.transformation = Geom::Transformation.translation([50.0, 0.0, 0.0])

    loose_face = Sketchup::Face.new(301, {}, :points => wall_points(0, 0, 0, 2),
                                             :normal => Geom::Vector3d.new(0, -1, 0))
    root_group = Sketchup::Group.new(300, Sketchup::Entities.new([loose_face]), {},
                                     :transformation => Geom::Transformation.translation([0.0, 25.0, 0.0]))
    before_world = loose_face.outer_loop.vertices.map { |v| v.position.transform(root_group.transformation) }
    @model.entities << root_group

    adopted = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [300] })
    assert_equal %w[completed committed], adopted.values_at("status", "effect")
    val = adopted.fetch("value")
    assert_equal [false, true, first.dig("value", "version_id")],
                 [val.fetch("created_version"), val.fetch("adopted_into_version"), val.fetch("version_id")]

    placed_path = adopted.fetch("affected").find { |row| row["kind"] == "zone" }.dig("reference", "zone_path")
    placed = PhComposer::OccurrencePath.entity_at(@model, placed_path)
    world_xf = building.transformation * placed.transformation
    after_world = placed.entities.grep(Sketchup::Face).first.outer_loop.vertices.map do |v|
      v.position.transform(world_xf)
    end
    assert_equal before_world.map { |pt| coords(pt) }, after_world.map { |pt| coords(pt) }
    assert_equal "Wall", FACE_STORE.read(placed.entities.grep(Sketchup::Face).first).fetch("face_type")

    @model.undo
    restored_root = @model.entities.to_a.find { |entity| entity.persistent_id == 300 }
    refute_nil restored_root
    assert_nil ZONE_STORE.read(restored_root)
    assert_equal [0.0, 25.0, 0.0], restored_root.transformation.to_a[12, 3]

    # Inside active version: make_zone does not re-adopt.
    building = Scope.active(@model).group
    inner_group = box_group(400)
    building.entities << inner_group
    @model.active_path = [building]
    inner_res = invoke("ph_composer.zones.make", { "parent_path" => [building.persistent_id], "entity_ids" => [400] })
    assert_equal [false, false], inner_res.fetch("value").values_at("created_version", "adopted_into_version")
  end

  def test_root_make_zone_refusals_and_candidate_agreement
    @model.entities << box_group(100)
    invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] })
    building = Scope.active(@model).group
    candidate = box_group(200)
    @model.entities << candidate

    # Selecting Building Group or an outside Zone.
    assert_zone_make_refused([building], "target.wrong_kind")
    outside_zone = box_group(210)
    ZONE_STORE.write(outside_zone, managed_zone_record(:model => @model, :id => "zon_OUT000000001", :name => "Out"))
    @model.entities << outside_zone
    assert_zone_make_refused([outside_zone], "target.wrong_hierarchy")
    @model.entities.delete(outside_zone)

    # Inactive version edit path refused.
    v2 = seed_inactive_version("bvr_222222222222", "V2", 900)
    v2_loose = box_group(910)
    v2.entities << v2_loose
    @model.active_path = [v2]
    assert_zone_make_refused([v2_loose], "target.not_found", :parent_path => [v2.persistent_id])
    @model.active_path = nil

    # Locked / shared / missing / unreadable / component active Building Version.
    with_active_building_fault(:locked, candidate) { assert_root_zone_refusal(candidate, "target.locked") }
    with_active_building_fault(:shared, candidate) { assert_root_zone_refusal(candidate, "target.shared_definition") }
    with_active_building_fault(:unreadable, candidate) { assert_root_zone_refusal(candidate, "record.unreadable") }
    with_active_building_fault(:component, candidate) { assert_root_zone_refusal(candidate, "target.wrong_kind") }
    with_active_building_fault(:missing, candidate) { assert_root_zone_refusal(candidate, "target.not_found") }
  end

  def test_root_piping_and_ducting_adoption
    building, vnt, hws_id = setup_piping_ducting_version
    pipe_edge = Sketchup::Edge.new(401, Geom::Point3d.new(1, 0, 0), Geom::Point3d.new(1, 5, 0))
    duct_edge = Sketchup::Edge.new(501, Geom::Point3d.new(2, 0, 0), Geom::Point3d.new(2, 5, 0))
    @model.entities << pipe_edge << duct_edge

    @model.selection.clear
    @model.selection.add(pipe_edge)
    pipe_res = invoke("ph_composer.piping.groups.make",
                      { "edge_paths" => [[401]], "hot_water_system_id" => hws_id })
    assert_equal %w[completed committed], pipe_res.values_at("status", "effect"), pipe_res.inspect
    assert pipe_res.dig("value", "adopted_into_version")
    pipe_grp = building.entities.grep(Sketchup::Group).find { |g| PhComposer::Piping::Group::STORE.read(g) }
    refute_nil pipe_grp
    world_xf = building.transformation * pipe_grp.transformation
    assert_equal [[1.0, 0.0, 0.0], [1.0, 5.0, 0.0]],
                 [pipe_grp.entities.grep(Sketchup::Edge).first.start.position,
                  pipe_grp.entities.grep(Sketchup::Edge).first.end.position].map { |pt| coords(pt.transform(world_xf)) }

    @model.undo
    assert_includes @model.entities.to_a.map(&:persistent_id), 401
    building = Scope.active(@model).group

    @model.selection.clear
    @model.selection.add(duct_edge)
    duct_res = invoke("ph_composer.ducting.groups.make",
                      { "edge_paths" => [[501]], "ventilator_id" => vnt.fetch("id") })
    assert_equal %w[completed committed], duct_res.values_at("status", "effect"), duct_res.inspect
    assert duct_res.dig("value", "adopted_into_version"), duct_res.inspect
    duct_grp = building.entities.grep(Sketchup::Group).find { |g| PhComposer::Ducting::Group::STORE.read(g) }
    refute_nil duct_grp
  end

  def test_root_piping_and_ducting_adoption_refusals
    building, vnt, hws_id = setup_piping_ducting_version
    refute_nil building
    other_edge = Sketchup::Edge.new(601, Geom::Point3d.new(3, 0, 0), Geom::Point3d.new(3, 5, 0))
    @model.entities << other_edge
    assert_line_group_version_fault_refusals(other_edge, hws_id)

    outside_zone = box_group(700)
    out_edge = Sketchup::Edge.new(705, Geom::Point3d.new(4, 0, 0), Geom::Point3d.new(4, 5, 0))
    outside_zone.entities << out_edge
    ZONE_STORE.write(outside_zone, managed_zone_record(:model => @model, :id => "zon_OUT000000002", :name => "Out2"))
    @model.entities << outside_zone
    @model.active_path = [outside_zone]
    res_out = invoke("ph_composer.ducting.groups.make",
                     { "edge_paths" => [[700, 705]], "ventilator_id" => vnt.fetch("id") })
    assert_equal %w[refused ducting.group_in_zone], res_out.values_at("status", "code")

    v2 = seed_inactive_version("bvr_222222222222", "V2", 920)
    v2_edge = Sketchup::Edge.new(921, Geom::Point3d.new(5, 0, 0), Geom::Point3d.new(5, 5, 0))
    v2.entities << v2_edge
    @model.active_path = [v2]
    res_inact = invoke("ph_composer.piping.groups.make",
                       { "edge_paths" => [[v2.persistent_id, 921]], "hot_water_system_id" => hws_id })
    assert_equal %w[refused target.not_found], res_inact.values_at("status", "code")
  end

  def test_adopt_outside_legacy_file_preserves_hbjson_export_parity_pairs_and_undo
    asm_id = seed_legacy_complete_building
    left_id, right_id = solve_legacy_pair!

    before_extraction = PhComposer::Export::Collection.build(@model, :run_id => "legacy-before")
    assert_empty before_extraction.findings.select { |row| row["blocks_export"] }, before_extraction.findings.inspect
    before_result = translate_hbjson(before_extraction.document)
    assert before_result.dig("summary", "publishable"), before_result.inspect
    before_hbjson = JSON.parse(before_result.dig("canonical_model", "hbjson"))

    preview = API.preview(:context => @context, :name => "ph_composer.building_versions.adopt_outside", :params => {})
    assert_equal "completed", preview.fetch("status"), preview.inspect
    result = invoke("ph_composer.building_versions.adopt_outside", {},
                    :digest => preview.fetch("proposal_digest"))

    assert_equal %w[completed committed], result.values_at("status", "effect")
    value = result.fetch("value")
    assert value.fetch("created_version")
    assert_equal "Building", value.fetch("version_name")
    assert_operator value.fetch("adopted_count"), :>, 0

    building = Scope.active(@model).group
    refute_nil building
    root_ids = @model.entities.to_a.map(&:persistent_id)
    assert_equal [building.persistent_id, 80_000].sort, root_ids.sort
    assert PhComposer::Shading::Mark.marked?(@model.entities.to_a.find { |e| e.persistent_id == 80_000 })
    assert_empty PhComposer::Zones::Options::SEGMENTS.store.ids(@model)
    assert_empty store(PhComposer::Mechanical::VENTILATOR_KIND).ids(@model)
    refute_nil PhComposer::Assemblies::Assembly::Schema::KIND.store.read(@model, asm_id)
    assert_equal 0, query("ph_composer.building_versions.list").dig("value", "outside_count")
    paired_states = query("ph_composer.zones.faces.list")
                    .dig("value", "faces")
                    .select { |f| [left_id, right_id].include?(f.dig("reference", "entity_path").last) }
                    .map { |f| f.fetch("adjacency_state") }
    assert_equal %w[current current], paired_states

    after_extraction = PhComposer::Export::Collection.build(Scope.active(@model), :run_id => "legacy-after")
    assert_empty after_extraction.findings.select { |row| row["blocks_export"] }, after_extraction.findings.inspect
    after_result = translate_hbjson(after_extraction.document)
    assert after_result.dig("summary", "publishable"), after_result.inspect
    after_hbjson = JSON.parse(after_result.dig("canonical_model", "hbjson"))

    assert_equal canonicalize_hbjson(before_hbjson), canonicalize_hbjson(after_hbjson)

    @model.undo
    assert_nil BV.state(@model)
    assert_includes @model.entities.to_a.map(&:persistent_id), 80_000
    refute_nil @model.attribute_dictionary(PhComposer::Zones::Options::SEGMENTS.store.dictionary)
  end

  def test_adopt_outside_versioned_wrapper_duplicate_no_op_and_refusals
    assert_adopt_outside_empty_and_agent_refusals
    z1, z2 = seed_versioned_solved_pair!
    z2_entity = seed_outside_wrapper_and_duplicate!(z1)
    assert_adopt_outside_fault_refusals

    res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[completed committed], res.values_at("status", "effect")
    assert_equal [false, 3], res.fetch("value").values_at("created_version", "adopted_count")
    kept_wrapper = @model.entities.to_a.find { |e| e.persistent_id == 300 }
    assert_equal [320], kept_wrapper.entities.to_a.map(&:persistent_id)
    building_id = Scope.active(@model).group.persistent_id
    z1_live = PhComposer::OccurrencePath.entity_at(@model, [building_id, 100])
    adj_a = FACE_STORE.read(z1_live.entities.grep(Sketchup::Face).first).fetch("adjacency")
    assert_equal [building_id, 100], adj_a.dig("self", "zone_path")
    assert_equal [building_id, z2_entity.persistent_id], adj_a.dig("counterpart", "zone_path")

    noop = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[completed none], noop.values_at("status", "effect")
    assert_equal 0, noop.dig("value", "adopted_count")
    refute_nil z2
  end

  def test_adopt_outside_refuses_shared_wrapper_and_shared_named_outside_zone
    @model.entities << box_group(100)
    invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] })
    v2 = seed_inactive_version("bvr_222222222222", "V2", 900)
    shared_wrap = seed_shared_wrapper_in_inactive_and_root(v2)

    res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[refused target.shared_definition none], res.values_at("status", "code", "effect")
    assert_equal 1, PhComposer::Zones::Occurrences.zones(Scope.version(@model, "bvr_222222222222")).length
    @model.entities.erase_entities(shared_wrap)

    z_a = box_group(310)
    ZONE_STORE.write(z_a, managed_zone_record(:model => @model, :id => "zon_SHR000000001", :name => "NamedShared"))
    z_a.name = "NamedShared"
    z_b = Sketchup::Group.new(320, z_a.entities, {}, :name => "NamedShared")
    @model.entities << z_a << z_b
    assert_equal %w[refused target.shared_definition none],
                 invoke("ph_composer.building_versions.adopt_outside", {}).values_at("status", "code", "effect")
    assert_equal [311, 312], z_a.entities.to_a.map(&:persistent_id)
  end

  def test_adopt_outside_refuses_component_wrapped_zones_in_legacy_and_versioned_files
    comp_zone = box_group(310)
    ZONE_STORE.write(comp_zone, managed_zone_record(:model => @model, :id => "zon_CMP000000001", :name => "InComp"))
    defn = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([comp_zone]), :name => "CompWrap")
    direct = box_group(200)
    ZONE_STORE.write(direct, managed_zone_record(:model => @model, :id => "zon_DIR000000001", :name => "Direct"))
    @model.entities << direct
    @model.entities.add_instance(defn, Geom::Transformation.new)

    legacy_res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[refused target.wrong_kind none], legacy_res.values_at("status", "code", "effect")
    assert_nil BV.state(@model)

    @model.entities.erase_entities(defn.instances.first)
    @model.entities.erase_entities(direct)
    fresh = box_group(250)
    @model.entities << fresh
    first_res = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [fresh.persistent_id] })
    assert_equal %w[completed committed], first_res.values_at("status", "effect"), first_res.inspect
    assert first_res.dig("value", "created_version"), first_res.inspect
    refute_nil BV.state(@model)
    @model.entities.add_instance(defn, Geom::Transformation.new)
    ver_res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[refused target.wrong_kind none], ver_res.values_at("status", "code", "effect")
  end

  def test_adopt_outside_legacy_file_adopts_dual_marked_zone_with_shading_and_preserves_hbjson
    seed_legacy_complete_building
    solve_legacy_pair!
    z_a = @model.entities.to_a.find { |e| e.persistent_id == 10_100 }
    PhComposer::Shading::Mark::STORE.write(z_a, "schema_version" => 1, "user_data" => {}, "extension_data" => {})

    before_extraction = PhComposer::Export::Collection.build(@model, :run_id => "dual-before")
    before_result = translate_hbjson(before_extraction.document)
    assert before_result.dig("summary", "publishable"), before_result.inspect
    before_hbjson = JSON.parse(before_result.dig("canonical_model", "hbjson"))

    res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[completed committed], res.values_at("status", "effect"), res.inspect
    assert_equal 0, query("ph_composer.building_versions.list").dig("value", "outside_count")
    assert_equal ["Neighbor Shade"],
                 @model.entities.grep(Sketchup::Group).select { |g|
                   PhComposer::Shading::Mark::STORE.read(g)
                 }.map(&:name)

    after_extraction = PhComposer::Export::Collection.build(@model, :run_id => "dual-after")
    after_result = translate_hbjson(after_extraction.document)
    assert after_result.dig("summary", "publishable"), after_result.inspect
    after_hbjson = JSON.parse(after_result.dig("canonical_model", "hbjson"))
    assert_equal canonicalize_hbjson(before_hbjson), canonicalize_hbjson(after_hbjson)
  end

  def test_duplicate_commits_and_rewrites_paths_when_paired_zone_is_locked
    z1, = seed_versioned_solved_pair!
    z1_entity = PhComposer::OccurrencePath.entity_at(@model, z1.fetch("affected").last.dig("reference", "zone_path"))
    z1_entity.locked = true

    preview = API.preview(:context => @context, :name => "ph_composer.building_versions.duplicate",
                          :params => { "name" => "Copy" })
    assert_equal "completed", preview.fetch("status"), preview.inspect
    dup_res = invoke("ph_composer.building_versions.duplicate", { "name" => "Copy" },
                     :digest => preview.fetch("proposal_digest"))
    assert_equal %w[completed committed], dup_res.values_at("status", "effect"), dup_res.inspect
    dup_scope = Scope.active(@model)
    zones = PhComposer::Zones::Occurrences.zones(dup_scope)
    dup_face = PhComposer::Zones::Occurrences.faces(zones.first).find { |f|
      FACE_STORE.read(f.entity)&.key?("adjacency")
    }
    assert_equal dup_scope.entry.path, FACE_STORE.read(dup_face.entity).dig("adjacency", "self", "zone_path")[0, 1]
  end

  def test_adopt_outside_ignores_ambiguous_duplicate_id_when_active_paired_zone_is_locked
    z1, = seed_versioned_solved_pair!
    z1_entity = PhComposer::OccurrencePath.entity_at(@model, z1.fetch("affected").last.dig("reference", "zone_path"))
    z1_id = ZONE_STORE.read(z1_entity).fetch("id")
    z1_entity.locked = true

    dup_outside = box_group(500)
    ZONE_STORE.write(dup_outside, managed_zone_record(:model => @model, :id => z1_id, :name => "Dup"))
    @model.entities << dup_outside

    res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[completed committed], res.values_at("status", "effect"), res.inspect
    assert_equal 0, query("ph_composer.building_versions.list").dig("value", "outside_count")
  end

  def test_make_zone_and_candidates_ignore_zone_mark_inside_cutting_component
    marked = box_group(310)
    ZONE_STORE.write(marked, managed_zone_record(:model => @model, :id => "zon_CUT000000001", :name => "CutMarked"))
    cut_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([marked]), :name => "CutWindow")
    cut_def.behavior.cuts_opening = true
    cut_inst = Sketchup::ComponentInstance.new(305, cut_def)
    outer = box_group(300)
    outer.entities << cut_inst
    @model.entities << outer

    candidates = query("ph_composer.zones.make_candidates")
    row = candidates.dig("value", "candidates").find { |c| c.dig("make_zone", "entity_ids") == [300] }
    assert_nil row.fetch("refusal")
    res = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [300] })
    assert_equal %w[completed committed], res.values_at("status", "effect"), res.inspect
  end

  def test_adopt_outside_legacy_file_adopts_zone_nested_inside_shading_marked_wrapper
    seed_legacy_complete_building
    z_a = @model.entities.to_a.find { |e| e.persistent_id == 10_100 }
    shade = @model.entities.to_a.find { |e| e.persistent_id == 80_000 }
    @model.entities.delete(z_a)
    shade.entities << z_a
    solve_legacy_pair!

    assert_equal 2, query("ph_composer.building_versions.list").dig("value", "outside_count")
    before_extraction = PhComposer::Export::Collection.build(@model, :run_id => "nested-shade-before")
    before_result = translate_hbjson(before_extraction.document)
    assert before_result.dig("summary", "publishable"), before_result.inspect
    before_hbjson = JSON.parse(before_result.dig("canonical_model", "hbjson"))

    res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[completed committed], res.values_at("status", "effect"), res.inspect
    assert_equal 0, query("ph_composer.building_versions.list").dig("value", "outside_count")
    assert_includes @model.entities.to_a, shade
    refute_nil PhComposer::Shading::Mark::STORE.read(shade)
    assert_equal [80_001], shade.entities.to_a.map(&:persistent_id)
    assert_equal 2, query("ph_composer.zones.list").dig("value", "zones").length

    after_extraction = PhComposer::Export::Collection.build(@model, :run_id => "nested-shade-after")
    after_result = translate_hbjson(after_extraction.document)
    assert after_result.dig("summary", "publishable"), after_result.inspect
    after_hbjson = JSON.parse(after_result.dig("canonical_model", "hbjson"))
    assert_equal canonicalize_hbjson(before_hbjson), canonicalize_hbjson(after_hbjson)
  end

  def test_native_only_lock_on_active_building_group_refuses_adoption_make_zone_and_piping
    z1, = seed_versioned_solved_pair!
    z1_entity = PhComposer::OccurrencePath.entity_at(@model, z1.fetch("affected").last.dig("reference", "zone_path"))
    z1_id = ZONE_STORE.read(z1_entity).fetch("id")
    building = Scope.active(@model).group
    building.locked = true

    dup_outside = box_group(500)
    ZONE_STORE.write(dup_outside, managed_zone_record(:model => @model, :id => z1_id, :name => "Dup"))
    @model.entities << dup_outside
    assert_equal %w[refused target.locked],
                 API.preview(:context => @context, :name => "ph_composer.building_versions.adopt_outside",
                             :params => {}).values_at("status", "code")
    assert_equal %w[refused target.locked none],
                 invoke("ph_composer.building_versions.adopt_outside", {}).values_at("status", "code", "effect")
    assert_equal 1, query("ph_composer.building_versions.list").dig("value", "outside_count")

    PhComposer::Zones::Faces::Settings::STORE.write(@model, { "schema_version" => 1, "suggest_on_make" => false })
    fresh = box_group(600)
    @model.entities << fresh
    candidates = query("ph_composer.zones.make_candidates").dig("value", "candidates")
    row = candidates.find { |c| c.dig("make_zone", "entity_ids") == [600] }
    assert_equal "target.locked", row.dig("refusal", "code")
    assert_equal %w[refused target.locked none],
                 invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [600] })
                   .values_at("status", "code", "effect")

    pipe_edge = Sketchup::Edge.new(701, Geom::Point3d.new(1, 0, 0), Geom::Point3d.new(1, 5, 0))
    @model.entities << pipe_edge
    @model.selection.clear
    @model.selection.add(pipe_edge)
    assert_equal "target.locked",
                 query("ph_composer.piping.pipes.selection").dig("value", "make_refusal", "code")
    hws_id = seed_hws_record(building)
    assert_equal %w[refused target.locked none],
                 invoke("ph_composer.piping.groups.make",
                        { "edge_paths" => [[701]], "hot_water_system_id" => hws_id })
                   .values_at("status", "code", "effect")
  end

  def test_duplicate_refuses_malformed_face_records_before_writing
    z1, = seed_versioned_solved_pair!
    z1_entity = PhComposer::OccurrencePath.entity_at(@model, z1.fetch("affected").last.dig("reference", "zone_path"))
    face = z1_entity.entities.grep(Sketchup::Face).first
    malformed_face_samples(FACE_STORE.read(face)).each do |raw_value|
      face.set_attribute(FACE_STORE.dictionary, FACE_STORE.key, raw_value)
      rev_before = @session.revision
      preview = API.preview(:context => @context, :name => "ph_composer.building_versions.duplicate",
                            :params => { "name" => "Copy" })
      assert_equal %w[refused record.unreadable], preview.values_at("status", "code"), raw_value
      inv = invoke("ph_composer.building_versions.duplicate", { "name" => "Copy" })
      assert_equal %w[refused record.unreadable none], inv.values_at("status", "code", "effect"), raw_value
      assert_equal 1, BV.index(@model).length
      assert_equal rev_before, @session.revision
    end
  end

  def test_adopt_outside_refuses_malformed_face_records_before_writing
    seed_legacy_complete_building
    solve_legacy_pair!
    z_a = @model.entities.to_a.find { |e| e.persistent_id == 10_100 }
    paired_face = z_a.entities.to_a.find { |e| FACE_STORE.read(e)&.key?("adjacency") }
    malformed_face_samples(FACE_STORE.read(paired_face)).each do |raw_value|
      paired_face.set_attribute(FACE_STORE.dictionary, FACE_STORE.key, raw_value)
      preview = API.preview(:context => @context, :name => "ph_composer.building_versions.adopt_outside", :params => {})
      assert_equal %w[refused record.unreadable], preview.values_at("status", "code"), raw_value
      inv = invoke("ph_composer.building_versions.adopt_outside", {})
      assert_equal %w[refused record.unreadable none], inv.values_at("status", "code", "effect"), raw_value
      assert_nil BV.state(@model)
      assert_equal 2, query("ph_composer.building_versions.list").dig("value", "outside_count")
    end
  end

  def test_adopt_outside_refuses_locked_paired_zone_inside_unlocked_wrapper
    seed_legacy_complete_building
    solve_legacy_pair!
    z_a = @model.entities.to_a.find { |e| e.persistent_id == 10_100 }
    @model.entities.delete(z_a)
    z_a.locked = true
    wrapper = Sketchup::Group.new(300, Sketchup::Entities.new([z_a]))
    @model.entities << wrapper

    res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[refused target.locked none], res.values_at("status", "code", "effect")
    face = z_a.entities.to_a.find { |e| FACE_STORE.read(e)&.key?("adjacency") }
    assert_equal [10_100], FACE_STORE.read(face).dig("adjacency", "self", "zone_path")
  end

  def test_adopt_outside_refuses_locked_inner_subgroup_with_paired_face_in_legacy_file
    seed_legacy_complete_building
    z_a = @model.entities.to_a.find { |e| e.persistent_id == 10_100 }
    face = z_a.entities.to_a.find { |e| e.persistent_id == 10_004 }
    z_a.entities.delete(face)
    inner = Sketchup::Group.new(10_500, Sketchup::Entities.new([face]))
    z_a.entities << inner
    solve_legacy_pair!
    inner.locked = true

    res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[refused target.locked none], res.values_at("status", "code", "effect")
    assert_equal [10_100], FACE_STORE.read(face).dig("adjacency", "self", "zone_path")
    assert_equal 2, query("ph_composer.building_versions.list").dig("value", "outside_count")
  end

  def test_first_zone_migration_rollback_verifies_model_version_dictionaries
    seed_version_extra_records(@model)
    @model.entities << box_group(100)
    fail_on_migrate_abort! do
      res = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] })
      assert_equal "failed", res.fetch("status")
      refute_equal "rolled_back", res.fetch("effect")
      refute_includes res.fetch("message"), "No changes were retained."
    end
  end

  def test_malformed_inactive_zone_record_does_not_block_make_zone_or_candidates
    @model.entities << box_group(100)
    invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] })
    v2 = seed_inactive_version("bvr_222222222222", "V2", 900)
    bad = box_group(910)
    bad.set_attribute("ph_composer.zone", "record", "{broken")
    v2.entities << bad
    @model.entities << box_group(200)

    assert_equal "completed", query("ph_composer.zones.list").fetch("status")
    candidates = query("ph_composer.zones.make_candidates")
    assert_equal "completed", candidates.fetch("status")
    row = candidates.dig("value", "candidates").find { |c| c.dig("make_zone", "entity_ids") == [200] }
    assert_nil row.fetch("refusal")
    assert_equal %w[completed committed],
                 invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [200] })
                   .values_at("status", "effect")
  end

  def test_first_zone_succeeds_with_foreign_pasted_loose_zone_and_no_local_settings
    foreign = box_group(200)
    foreign_rec = {
      "id" => "zon_FOR000000001", "schema_version" => PhComposer::Zones::ZONE_SCHEMA_VERSION,
      "name" => "Foreign", "building_segment_id" => "bsg_FOREIGN00001", "level_id" => nil, "ground_depth_mm" => 0.0,
      "choice_evidence" => {
        "source_model_id" => "zmo_OTHERMODEL01",
        "building_segment" => { "id" => "bsg_FOREIGN00001", "schema_version" => 1, "name" => "Tower",
                                "colour" => "#1F7478", "export_identifier" => "bseg_other_001" },
        "level" => nil
      },
      "user_data" => {}, "extension_data" => {}
    }
    ZONE_STORE.write(foreign, foreign_rec)
    @model.entities << foreign << box_group(100)

    candidates = query("ph_composer.zones.make_candidates")
    row = candidates.dig("value", "candidates").find { |c| c.dig("make_zone", "entity_ids") == [100] }
    assert_nil row.fetch("refusal")
    res = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] })
    assert_equal %w[completed committed], res.values_at("status", "effect"), res.inspect
    assert_equal 1, query("ph_composer.building_versions.list").dig("value", "outside_count")
  end

  private

  def malformed_face_samples(base)
    [123, "bad", ""].map { |bad_id| JSON.generate(base.merge("id" => bad_id)) } +
      ['false', 'null', '{"id":"fac_\udc00"}']
  end

  def seed_shared_wrapper_in_inactive_and_root(inactive)
    z = box_group(310)
    ZONE_STORE.write(z, managed_zone_record(:model => @model, :id => "zon_SHW000000001", :name => "SharedIn"))
    shade = build_shade_group(320, "ShadeIn", -2.0, -1.0)
    v2_wrap = Sketchup::Group.new(301, Sketchup::Entities.new([z, shade]))
    inactive.entities << v2_wrap
    root_wrap = Sketchup::Group.new(302, v2_wrap.entities)
    @model.entities << root_wrap
    root_wrap
  end

  def fail_on_migrate_abort!
    model = @model
    vent_dict_name = store(PhComposer::Mechanical::VENTILATOR_KIND).dictionary
    orig_migrate = BV.method(:migrate_model_version_records)
    orig_abort = model.method(:abort_operation)
    BV.define_singleton_method(:migrate_model_version_records) do |target_model, target, catalog|
      orig_migrate.call(target_model, target, catalog)
      raise IOError, "forced migration failure"
    end
    model.define_singleton_method(:abort_operation) do
      orig_abort.call
      model.attribute_dictionary(vent_dict_name)&.delete_key("vnt_LEGACY000001")
      true
    end
    yield
  ensure
    BV.define_singleton_method(:migrate_model_version_records, orig_migrate)
    model.define_singleton_method(:abort_operation, orig_abort)
  end

  def setup_piping_ducting_version
    @model.entities << box_group(100)
    invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] })
    building = Scope.active(@model).group
    building.transformation = Geom::Transformation.translation([10.0, 20.0, 0.0])
    [building, seed_version_extra_records(building), seed_hws_record(building)]
  end

  def assert_line_group_version_fault_refusals(other_edge, hws_id)
    { :locked => "target.locked", :shared => "target.shared_definition", :unreadable => "record.unreadable",
      :component => "target.wrong_kind", :missing => "target.not_found" }.each do |fault, expected|
      with_active_building_fault(fault, other_edge) do
        @model.selection.clear
        @model.selection.add(other_edge)
        refusal = query("ph_composer.piping.pipes.selection").dig("value", "make_refusal")
        assert_equal expected, refusal.fetch("code"), "selection refusal mismatch for #{fault}"
        res = invoke("ph_composer.piping.groups.make",
                     { "edge_paths" => [[601]], "hot_water_system_id" => hws_id })
        assert_equal ["refused", expected], res.values_at("status", "code")
      end
    end
  end

  def assert_adopt_outside_empty_and_agent_refusals
    executor = PhComposer::AgentAccess::Executor.new(:tools => PhComposer::AgentAccess::Tools::TABLE)
    issued = PhComposer::AgentAccess::Tokens.issue(:capabilities => %w[read view model_write])
    digest = PhComposer::AgentAccess::Tokens.digest(issued.fetch("token"))
    token = PhComposer::AgentAccess::Tokens.snapshot.fetch(digest)
    agent_res = executor.call(token, "invoke",
                              "session" => @session.id, "name" => "ph_composer.building_versions.adopt_outside",
                              "params" => {}, "expected_revision" => @session.revision,
                              "idempotency_key" => "adopt-agent")
    assert_equal %w[refused access.user_required], agent_res.fetch("structuredContent").values_at("status", "code")
    empty_res = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[refused target.not_found], empty_res.values_at("status", "code")
  end

  def seed_versioned_solved_pair!
    @model.entities << adjacent_wall_group(100, 0, :east) << adjacent_wall_group(200, 0, :west)
    z1 = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [100] })
    z2 = invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [200] })
    classify_all_faces_wall_outdoors!
    solve_res = invoke("ph_composer.zones.solve_adjacency", {
      "zones" => query("ph_composer.zones.list").dig("value", "zones").map { |r| r.fetch("reference") }
    })
    assert_equal "committed", solve_res.fetch("effect")
    [z1, z2]
  end

  def seed_outside_wrapper_and_duplicate!(z1)
    z1_entity = PhComposer::OccurrencePath.entity_at(@model, z1.fetch("affected").last.dig("reference", "zone_path"))
    z1_id = ZONE_STORE.read(z1_entity).fetch("id")
    wrapper_zone = box_group(310)
    rec = managed_zone_record(:model => @model, :id => "zon_OUTWRAP00001", :name => "Wrapped")
    ZONE_STORE.write(wrapper_zone, rec)
    wrapper_shade = build_shade_group(320, "Wrapped Shade", -3.0, -2.0)
    wrapper = Sketchup::Group.new(300, Sketchup::Entities.new([wrapper_zone, wrapper_shade]))
    @dup_zone = box_group(500)
    ZONE_STORE.write(@dup_zone, managed_zone_record(:model => @model, :id => z1_id, :name => "Dup"))
    @model.entities << wrapper << legacy_pipe("ppt_PARITY000001") << @dup_zone
    PhComposer::OccurrencePath.entity_at(
      @model, query("ph_composer.zones.list").dig("value", "zones", 1, "reference", "zone_path")
    )
  end

  def assert_adopt_outside_fault_refusals
    @dup_zone.locked = true
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.building_versions.adopt_outside", {}).values_at("status", "code")
    @dup_zone.locked = false
    with_active_building_fault(:locked, @dup_zone) do
      assert_equal %w[refused target.locked],
                   invoke("ph_composer.building_versions.adopt_outside", {}).values_at("status", "code")
    end
    with_active_building_fault(:missing, @dup_zone) do
      assert_equal %w[refused target.not_found],
                   invoke("ph_composer.building_versions.adopt_outside", {}).values_at("status", "code")
    end
  end

  def enable_suggest_on_make(enabled)
    settings = PhComposer::Zones::Faces::Settings
    settings::STORE.write(@model, settings::DEFAULTS.merge("suggest_on_make" => enabled))
  end

  def invoke(name, params, digest: nil, context: @context)
    @sequence += 1
    req = { "sequence" => @sequence, "expected_revision" => @session.revision }
    req["proposal_digest"] = digest if digest
    API.invoke(:context => context, :name => name, :params => params, :request => req)
  end

  def query(name)
    API.query(:context => @context, :name => name)
  end

  def box_group(base)
    faces = [
      Sketchup::Face.new(base + 1, {}, :points => wall_points(0, 0, 0, 2), :normal => Geom::Vector3d.new(0, -1, 0)),
      Sketchup::Face.new(
        base + 2, {},
        :points => [[0, 0, 0], [0, 2, 0], [2, 2, 0], [2, 0, 0]].map { |p| Geom::Point3d.new(*p) },
        :normal => Geom::Vector3d.new(0, 0, -1)
      )
    ]
    Sketchup::Group.new(base, Sketchup::Entities.new(faces))
  end

  def wall_points(x0, y0, z0, size)
    coords = [[x0, y0, z0], [x0 + size, y0, z0], [x0 + size, y0, z0 + size], [x0, y0, z0 + size]]
    coords.map { |p| Geom::Point3d.new(*p) }
  end

  def adjacent_wall_group(base, x_offset, facing)
    pts = [[x_offset, 0, 0], [x_offset, 4 * INCHES, 0], [x_offset, 4 * INCHES, 3 * INCHES], [x_offset, 0, 3 * INCHES]]
    pts = pts.reverse if facing == :west
    face = Sketchup::Face.new(
      base + 1, {}, :points => pts.map { |p| Geom::Point3d.new(*p) },
                    :normal => Geom::Vector3d.new(facing == :east ? 1 : -1, 0, 0)
    )
    Sketchup::Group.new(base, Sketchup::Entities.new([face]))
  end

  def classify_all_faces_wall_outdoors!
    faces = query("ph_composer.zones.faces.list").dig("value", "faces")
    invoke("ph_composer.zones.faces.classify", {
      "faces" => faces.map { |f| f.fetch("reference") },
      "intent" => { "face_type" => { "mode" => "set", "value" => "Wall" },
                    "boundary_condition" => { "mode" => "set", "value" => "Outdoors" } },
      "expected_values" => {}
    })
  end

  def store(kind_or_id)
    kind_or_id.is_a?(String) ? PhComposer::Registry.current.record_kinds.fetch(kind_or_id).store : kind_or_id.store
  end

  def coords(pt)
    [pt.x, pt.y, pt.z]
  end

  def seed_hws_record(holder)
    hws_id = "hws_LEGACY000001"
    store(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND).write(
      holder, "id" => hws_id, "schema_version" => 1, "name" => "HWS", "notes" => "",
              "datasheet_links" => [], "source" => { "kind" => "manual" }
    )
    hws_id
  end

  def seed_version_extra_records(holder)
    vent = {
      "id" => "vnt_LEGACY000001", "schema_version" => 1, "name" => "ERV Legacy",
      "sensible_heat_recovery" => 0.85, "latent_heat_recovery" => 0.0, "electric_efficiency_wh_m3" => 0.45,
      "frost_protection_reqd" => true, "temperature_below_defrost_used_c" => -5.0,
      "in_conditioned_space" => true, "quantity" => 1, "notes" => "", "datasheet_links" => [],
      "source" => { "kind" => "manual" }
    }
    store(PhComposer::Mechanical::VENTILATOR_KIND).write(holder, vent)
    vent
  end

  def seed_inactive_version(id, name, pid)
    grp = Sketchup::Group.new(pid, Sketchup::Entities.new, {
      BV::VERSION_DICTIONARY => {
        "record" => JSON.generate("id" => id, "schema_version" => 1, "name" => name,
                                  "existing" => false, "locked" => true, "copied_from_id" => nil)
      }
    }, :name => name, :locked => true)
    @model.entities << grp
    state = BV.state(@model)
    BV.write_state(@model, :active_id => state.fetch("active_id"), :order => state.fetch("order") + [id])
    grp
  end

  def assert_zone_make_refused(entities, expected_code, parent_path: [])
    @model.selection.clear
    entities.each { |e| @model.selection.add(e) }
    res = invoke("ph_composer.zones.make",
                 { "parent_path" => parent_path, "entity_ids" => entities.map(&:persistent_id) })
    assert_equal ["refused", expected_code], res.values_at("status", "code")
  end

  def assert_root_zone_refusal(candidate, expected_code)
    assert_zone_make_refused([candidate], expected_code)
    assert_nil query("ph_composer.zones.list").dig("value", "make_zone")
    candidates = query("ph_composer.zones.make_candidates").dig("value", "candidates")
    row = candidates.find { |entry| entry.dig("make_zone", "entity_ids") == [candidate.persistent_id] }
    assert_equal expected_code, row&.dig("refusal", "code"), "make_candidates mismatch for #{expected_code}"
  end

  def with_active_building_fault(fault, _target)
    building = Scope.active(@model).group
    saved = inject_active_building_fault(building, fault)
    yield
  ensure
    restore_active_building_fault(building, fault, saved)
  end

  def inject_active_building_fault(building, fault)
    case fault
    when :locked then inject_locked_building_fault(building)
    when :shared
      twin = Sketchup::Group.new(9_990, building.entities)
      @model.entities << twin
      twin
    when :unreadable
      raw = @model.get_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY)
      @model.set_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY, "{broken")
      raw
    when :component then inject_component_building_fault(building)
    when :missing then inject_missing_building_fault(building)
    end
  end

  def inject_locked_building_fault(building)
    raw = building.get_attribute(BV::VERSION_DICTIONARY, "record")
    building.set_attribute(BV::VERSION_DICTIONARY, "record", JSON.generate(JSON.parse(raw).merge("locked" => true)))
    building.locked = true
    raw
  end

  def inject_component_building_fault(building)
    comp = Sketchup::ComponentInstance.new(9_991, Sketchup::ComponentDefinition.new(building.entities))
    comp.set_attribute(BV::VERSION_DICTIONARY, "record", building.get_attribute(BV::VERSION_DICTIONARY, "record"))
    @model.entities.erase_entities(building)
    @model.entities << comp
    comp
  end

  def inject_missing_building_fault(building)
    saved = building.get_attribute(BV::VERSION_DICTIONARY, "record")
    @model.entities.erase_entities(building)
    saved
  end

  def restore_active_building_fault(building, fault, saved)
    case fault
    when :locked
      building.set_attribute(BV::VERSION_DICTIONARY, "record", saved) if saved
      building.locked = false
    when :shared then @model.entities.erase_entities(saved) if saved
    when :unreadable then @model.set_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY, saved) if saved
    when :component
      @model.entities.erase_entities(saved) if saved
      @model.entities << building
    when :missing
      building.set_attribute(BV::VERSION_DICTIONARY, "record", saved) if saved
      @model.entities << building
    end
  end

  def seed_legacy_complete_building
    asm_id = seed_export_construction
    ppt_id = "ppt_PARITY000001"
    dct_id = "dct_PARITY000001"
    tbt_id = "tbt_PARITY000001"
    hpo_id = seed_legacy_catalog_records
    wnt, defn = seed_legacy_window_type
    seg = seed_legacy_version_records(@model, hpo_id)

    build_legacy_zones_and_mep(asm_id, ppt_id, dct_id, tbt_id, wnt, defn, seg)
    @model.entities << build_shade_group(80_000, "Neighbor Shade", -5.0, -4.0)
    asm_id
  end

  def seed_legacy_catalog_records
    PhComposer::ThermalBridges::Type::KIND.store.write(
      @model, "id" => "tbt_PARITY000001", "schema_version" => 1, "name" => "TB Parity", "notes" => "",
              "datasheet_links" => [], "source" => { "kind" => "manual" }, "psi_w_mk" => 0.05, "group" => "15-Ambient"
    )
    ppt = PhComposer::Piping::PipeType.defaults("name" => "Pipe Parity").merge("id" => "ppt_PARITY000001",
                                                                               "schema_version" => 1)
    PhComposer::Piping::PipeType::KIND.store.write(@model, ppt)
    dct = PhComposer::Ducting::DuctType.defaults("name" => "Duct Parity").merge("id" => "dct_PARITY000001",
                                                                                "schema_version" => 1)
    PhComposer::Ducting::DuctType::KIND.store.write(@model, dct)
    hpo_res = invoke("ph_composer.mechanical.heat_pumps.outdoor_equipment.create", {
      "values" => { "name" => "ODU Parity", "heating_cap_17f_kw" => 6.4, "heating_cap_47f_kw" => 7.3,
                    "cop_17f" => 2.4, "cop_47f" => 3.9, "cooling_rating_mode" => "eer_seer",
                    "cooling_cap_95f_kw" => 6.4, "eer" => 12.5, "seer" => 20.0 }
    })
    assert_equal "completed", hpo_res.fetch("status"), hpo_res.inspect
    hpo_res.dig("value", "id")
  end

  def seed_legacy_window_type
    frm = { "id" => "frm_LEGACY000001", "schema_version" => 1, "name" => "Frm", "width_m" => 0.1,
            "uf_w_m2k" => 1.0, "psi_g_w_mk" => 0.03 }
    glz = { "id" => "glz_LEGACY000001", "schema_version" => 1, "name" => "Glz", "ug_w_m2k" => 0.6,
            "g_value" => 0.5 }
    psi = { "id" => "psi_LEGACY000001", "schema_version" => 1, "name" => "Psi", "psi_w_mk" => 0.04 }
    PhComposer::Windows::Products::KINDS.fetch("frames").store.write(@model, frm)
    PhComposer::Windows::Products::KINDS.fetch("glazings").store.write(@model, glz)
    PhComposer::Windows::Products::KINDS.fetch("psi_install_types").store.write(@model, psi)
    PhComposer::Windows::Settings::SERVICE.store.write(
      @model, PhComposer::Windows::Settings::DEFAULTS.merge("default_psi_install_id" => "psi_LEGACY000001")
    )
    wnt = window_record("name" => "Legacy Win")
    wnt["elements"].first.merge!(
      "glazing_id" => "glz_LEGACY000001", "operation" => { "type" => "fixed", "directions" => [] },
      "frames" => PhComposer::Windows::Types::SIDES.to_h { |s| [s, "frm_LEGACY000001"] }
    )
    PhComposer::Windows::Types::KIND.store.write(@model, wnt)
    defn = PhComposer::Windows::Units::DefinitionWriter.create(
      :model => @model, :type => wnt, :plan => PhComposer::Windows::Units::DefinitionPlan.build(wnt)
    )
    PhComposer::Windows::Units::DefinitionIndex.write(
      @model, { wnt.fetch("id") => defn.persistent_id }, :expected => {}
    )
    [wnt, defn]
  end

  def seed_legacy_version_records(holder, hpo_id)
    seg = { "id" => "bsg_LEGACY000001", "schema_version" => 1, "name" => "SegA", "colour" => "#1F7478",
            "export_identifier" => "bseg_legacy_001" }
    PhComposer::Zones::Options::SEGMENTS.store.write(holder, seg)
    PhComposer::Zones::Options::LEVELS.store.write(
      holder, "id" => "lvl_LEGACY000001", "schema_version" => 1, "name" => "L1", "colour" => "#225588"
    )
    PhComposer::Zones::Options::SETTINGS.store.write(
      holder, "id" => PhComposer::Zones::Options::SETTINGS_ID, "schema_version" => 1,
              "default_segment_id" => seg.fetch("id"), "source_model_id" => "zmo_LEGACY000001"
    )
    seed_version_extra_records(holder)
    seed_hws_record(holder)
    store(PhComposer::Mechanical::HeatPumps::OutdoorUnits::KIND).write(
      holder, PhComposer::Mechanical::HeatPumps::OutdoorUnits.defaults(
        "name" => "HOU", "outdoor_equipment_id" => hpo_id
      ).merge("id" => "hou_LEGACY000001", "schema_version" => 1)
    )
    seg
  end

  def build_legacy_zones_and_mep(asm_id, ppt_id, dct_id, tbt_id, wnt, defn, seg)
    faces_a = legacy_box_faces(10_000, asm_id, "A", 0)
    faces_b = legacy_box_faces(20_000, asm_id, "B", 5 * INCHES)
    win = build_legacy_window(10_020, faces_a[4], wnt.fetch("id"), defn)
    tb = Sketchup::Edge.new(10_030, Geom::Point3d.new(0, 0, 3 * INCHES), Geom::Point3d.new(5 * INCHES, 0, 3 * INCHES))
    PhComposer::ThermalBridges::Assignment::STORE.write(
      tb, "id" => "tbe_LEGACY000001", "schema_version" => 1, "thermal_bridge_type_id" => tbt_id,
          "quantity" => 1.0, "user_data" => {}, "extension_data" => {}
    )
    PhComposer::Spaces::FLOOR_SEGMENT_STORE.write(faces_a.first, segment_record("A"))
    vol_a = volume_group(10_042, volume_record("A"), [faces_a.first])
    spc_a = space_group(
      10_043, space_record("A", :number => "101", :name => "Room A").merge("zone_id" => "zon_LEGACY000001"), [vol_a]
    )
    PhComposer::Spaces::FLOOR_SEGMENT_STORE.write(faces_b.first, segment_record("B"))
    vol_b = volume_group(20_042, volume_record("B"), [faces_b.first])
    spc_b = space_group(
      20_043, space_record("B", :number => "102", :name => "Room B").merge("zone_id" => "zon_LEGACY000002"), [vol_b]
    )

    z_a = legacy_zone(10_100, faces_a, [win, tb, spc_a], "Zone A", "zon_LEGACY000001", seg)
    z_b = legacy_zone(20_100, faces_b, [spc_b], "Zone B", "zon_LEGACY000002", seg)
    @model.entities << z_a << z_b << legacy_pipe(ppt_id) << legacy_duct(dct_id)
  end

  def legacy_box_faces(base_pid, asm_id, tag, x_offset)
    x0, x1, y0, y1, z0, z1 = [x_offset, x_offset + 5 * INCHES, 0, 4 * INCHES, 0, 3 * INCHES]
    specs = [
      ["Floor", "Ground", [0, 0, -1], [[x0, y0, z0], [x0, y1, z0], [x1, y1, z0], [x1, y0, z0]]],
      ["RoofCeiling", "Outdoors", [0, 0, 1], [[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]]],
      ["Wall", "Outdoors", [-1, 0, 0], [[x0, y0, z0], [x0, y0, z1], [x0, y1, z1], [x0, y1, z0]]],
      ["Wall", "Outdoors", [1, 0, 0], [[x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1]]],
      ["Wall", "Outdoors", [0, -1, 0], [[x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1]]],
      ["Wall", "Outdoors", [0, 1, 0], [[x0, y1, z0], [x0, y1, z1], [x1, y1, z1], [x1, y1, z0]]]
    ]
    specs.each_with_index.map do |(ft, bc, norm, pts), idx|
      face = Sketchup::Face.new(base_pid + idx + 1, {}, :points => pts.map { |p| Geom::Point3d.new(*p) },
                                                        :normal => Geom::Vector3d.new(*norm))
      FACE_STORE.write(face, "id" => "fac_#{tag}#{idx.to_s.rjust(11, '0')}", "schema_version" => 1,
                             "face_type" => ft, "boundary_condition" => bc, "assembly_id" => asm_id,
                             "user_data" => {}, "extension_data" => {})
      face
    end
  end

  def legacy_zone(pid, faces, children, name, zid, seg)
    grp = Sketchup::Group.new(pid, Sketchup::Entities.new(faces[1..] + children), {}, :name => name)
    rec = {
      "id" => zid, "schema_version" => PhComposer::Zones::ZONE_SCHEMA_VERSION, "name" => name,
      "building_segment_id" => seg.fetch("id"), "level_id" => "lvl_LEGACY000001", "ground_depth_mm" => 0.0,
      "choice_evidence" => {
        "source_model_id" => "zmo_LEGACY000001",
        "building_segment" => seg.slice(*PhComposer::Zones::Options::SEGMENT_EVIDENCE),
        "level" => { "id" => "lvl_LEGACY000001", "schema_version" => 1, "name" => "L1", "colour" => "#225588" }
      },
      "user_data" => {}, "extension_data" => {}
    }
    ZONE_STORE.write(grp, rec)
    stamp = PhComposer::Zones::Schema.stamp(rec)
    faces.each { |face| STAMP_STORE.write(face, stamp) }
    grp
  end

  def build_legacy_window(pid, south_face, wnt_id, defn)
    captured = PhComposer::FaceCapture.call(south_face, Geom::Transformation.new)
    plane = PhComposer::Windows::Placement::Plane.new(captured)
    axes = [plane.x_axis, plane.y_axis, plane.normal]
    inst = Sketchup::ComponentInstance.new(
      pid, defn, {},
      :transformation => Geom::Transformation.new(axes.flat_map { |a| a + [0] } + [1.5 * INCHES, 0, 2.5 * INCHES, 1]),
      :glued_to => south_face
    )
    PhComposer::Windows::Units::STORE.write(
      inst, "id" => "wun_LEGACY000001", "schema_version" => 1, "window_type_id" => wnt_id,
            "anchor" => "sill_center", "user_data" => {}
    )
    inst
  end

  def legacy_pipe(ppt_id)
    edge = Sketchup::Edge.new(10_201, Geom::Point3d.new(1 * INCHES, 1 * INCHES, 0),
                              Geom::Point3d.new(1 * INCHES, 1 * INCHES, 3 * INCHES))
    PhComposer::Piping::Assignment::STORE.write(
      edge, "id" => "ppe_LEGACY000001", "schema_version" => 1, "pipe_type_id" => ppt_id,
            "role" => "trunk", "multiplier" => 1, "demand_recirculation" => false, "user_data" => {}
    )
    grp = Sketchup::Group.new(10_200, Sketchup::Entities.new([edge]), {}, :name => "Pipe Group")
    PhComposer::Piping::Group::STORE.write(
      grp, "id" => "ppg_LEGACY000001", "schema_version" => 1, "hot_water_system_id" => "hws_LEGACY000001",
           "user_data" => {}
    )
    grp
  end

  def legacy_duct(dct_id)
    edge = Sketchup::Edge.new(10_301, Geom::Point3d.new(2 * INCHES, 1 * INCHES, 1 * INCHES),
                              Geom::Point3d.new(2 * INCHES, 4 * INCHES, 1 * INCHES))
    PhComposer::Ducting::Assignment::STORE.write(
      edge, "id" => "dce_LEGACY000001", "schema_version" => 1, "duct_type_id" => dct_id,
            "direction" => "outdoor_air", "quantity" => 1, "user_data" => {}
    )
    grp = Sketchup::Group.new(10_300, Sketchup::Entities.new([edge]), {}, :name => "Duct Group")
    PhComposer::Ducting::Group::STORE.write(
      grp, "id" => "dcg_LEGACY000001", "schema_version" => 1, "ventilator_id" => "vnt_LEGACY000001", "user_data" => {}
    )
    grp
  end

  def build_shade_group(pid, name, y_min, y_max)
    pts = [[0, y_max, 2], [2, y_max, 2], [2, y_min, 2], [0, y_min, 2]].map do |x, y, z|
      Geom::Point3d.new(x * INCHES, y * INCHES, z * INCHES)
    end
    face = Sketchup::Face.new(pid + 1, {}, :points => pts, :normal => Geom::Vector3d.new(0, 0, 1))
    grp = Sketchup::Group.new(pid, Sketchup::Entities.new([face]), {}, :name => name)
    PhComposer::Shading::Mark::STORE.write(grp, "schema_version" => 1, "user_data" => {}, "extension_data" => {})
    grp
  end

  def solve_legacy_pair!
    solve_res = invoke("ph_composer.zones.solve_adjacency", {
      "zones" => query("ph_composer.zones.list").dig("value", "zones").map { |r| r.fetch("reference") }
    })
    assert_equal "committed", solve_res.fetch("effect")
    [10_004, 20_003]
  end

  def translate_hbjson(document)
    repo_root = File.expand_path("../..", __dir__)
    env = { "PYTHONPATH" => File.join(repo_root, "src", "ph_composer", "python") }
    stdout, stderr, status = Open3.capture3(env, "uv", "run", "python", "-c", PYTHON_EXPORT,
                                            :stdin_data => JSON.generate(document), :chdir => repo_root)
    assert status.success?, "Python export failed (#{status}):\n#{stderr}"
    JSON.parse(stdout)
  end

  def strip_path_ids(value)
    case value
    when Hash then value.transform_values { |v| strip_path_ids(v) }
    when Array then value.map { |v| strip_path_ids(v) }
    when String then PATH_ID_PATTERN.match?(value) ? "<path_id>" : value
    else value
    end
  end

  def canonicalize_hbjson(value)
    case value
    when Hash
      value.each_with_object({}) do |(key, entry), out|
        norm_key = PATH_ID_PATTERN.match?(key) ? key.sub(/_[0-9a-f]+\z/, "_<path_id>") : key
        out[norm_key] = canonicalize_hbjson(entry)
      end
    when Array
      mapped = value.map { |entry| canonicalize_hbjson(entry) }
      if mapped.all? { |entry| entry.is_a?(Hash) && entry["identifier"].is_a?(String) }
        mapped.sort_by { |entry| entry.fetch("identifier") }
      else
        mapped
      end
    when String
      if UUID_PATTERN.match?(value) then "<uuid>"
      elsif PATH_ID_PATTERN.match?(value) then value.sub(/_[0-9a-f]+\z/, "_<path_id>")
      else value
      end
    else
      value
    end
  end
end
