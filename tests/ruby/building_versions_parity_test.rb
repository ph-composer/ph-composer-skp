# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require_relative "../support/construction_export_fixtures"
require_relative "../support/managed_zone_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/window_record_fixtures"

# Two-version identical-identity parity and one-version vs. root HBJSON export parity.
class BuildingVersionsParityTest < PhComposerTestCase
  include ConstructionExportFixtures
  include ManagedZoneFixtures
  include SpaceFixtures
  include WindowRecordFixtures

  BV = PhComposer::BuildingVersions
  Scope = PhComposer::Scope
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
    @context = PhComposer::API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_two_version_identical_ids_are_isolated_across_reads_and_preflight
    fixture = seed_two_version_identical_building

    assert_active_tables_isolated
    assert_preflight_isolated(fixture)
    assert_named_version_reads(fixture)
  end

  def test_two_version_identical_ids_isolate_references_watches_type_edits_and_wrappers
    fixture = seed_two_version_identical_building

    assert_reference_homes(fixture)
    assert_watches_and_segment_uniqueness(fixture)
    assert_model_window_type_update_reaches_both_versions(fixture)
    assert_wrapper_and_component_version_resolution(fixture)
  end

  def test_one_version_model_exports_exact_hbjson_of_same_building_at_root
    seed_root_building_for_parity
    root_extraction = PhComposer::Export::Collection.build(@model, :run_id => "parity-root")
    assert_empty root_extraction.findings.select { |row| row["blocks_export"] }
    root_result = translate_hbjson(root_extraction.document)
    assert root_result.dig("summary", "publishable"), root_result.inspect
    root_hbjson = JSON.parse(root_result.dig("canonical_model", "hbjson"))

    wrap_root_building_into_one_version!("bvr_111111111111", "Base Version")

    ver_extraction = PhComposer::Export::Collection.build(Scope.active(@model), :run_id => "parity-version")
    assert_empty ver_extraction.findings.select { |row| row["blocks_export"] }
    ver_result = translate_hbjson(ver_extraction.document)
    assert ver_result.dig("summary", "publishable"), ver_result.inspect
    ver_hbjson = JSON.parse(ver_result.dig("canonical_model", "hbjson"))

    assert_equal strip_path_ids(root_extraction.document.fetch("sections")),
                 strip_path_ids(ver_extraction.document.fetch("sections"))
    assert_equal canonicalize_hbjson(root_hbjson), canonicalize_hbjson(ver_hbjson)
  end

  # Zone, Window, thermal bridge, Space, piping, ducting and shading beside a drawing that holds no record: the walk
  # passes it by at the root and in the Building Group, and no section misses it.
  def test_a_drawing_that_holds_no_record_changes_no_section
    seed_root_building_for_parity
    root = extraction_beside_a_drawing(@model.entities, [70_000])
    wrap_root_building_into_one_version!("bvr_111111111111", "Base Version")
    group = Scope.active(@model).group
    version = extraction_beside_a_drawing(group.entities, [90_000, 70_000])

    [root, version].each { |plain, beside| assert_equal plain, beside }
    filled = JSON.parse(root.first).fetch("sections").reject { |_name, section| section.fetch("records").empty? }.keys
    %w[zones windows thermal_bridges spaces piping ducting shading].each do |feature|
      assert(filled.any? { |name| name.start_with?("ph_composer.#{feature}.") }, "#{feature} has nothing to miss")
    end
  end

  def test_cross_version_zone_adoption_refusal_and_single_version_adoption
    fixture = seed_two_version_identical_building
    v2_only_level = seed_pasted_zone_needing_adoption(fixture)

    options = query_value("ph_composer.zones.options.all")
    adoption = options.fetch("adoption")
    assert adoption.fetch("required"), options.inspect
    assert_includes adoption.fetch("sources").map { |row| row.fetch("name") }, "V2 Penthouse"

    zone_vals = { "name" => "Pasted From V2", "building_segment_id" => fixture.fetch(:seg_id),
                  "level_id" => v2_only_level, "ground_depth_mm" => 0.0 }
    edit_res = invoke("ph_composer.zones.update",
                      "reference" => { "zone_id" => "zon_BBBBBBBBBBBB",
                                       "zone_path" => [fixture.fetch(:v1_group).persistent_id, 19_900] },
                      "values" => zone_vals.merge("name" => "Denied"), "expected_values" => zone_vals)
    assert_equal %w[refused zone.options_adoption_required], edit_res.values_at("status", "code")
    assert(PhComposer::Export.preflight_findings(@session).any? do |row|
      row["blocks_export"] && row.fetch("code") == "zone.options_adoption_required"
    end)

    v2_engine = PhComposer::Records::Engine.new(Scope.version(@model, fixture.fetch(:v2_id)),
                                                PhComposer::Registry.current.catalog)
    v1_levels_before = options.fetch("levels").length
    v2_levels_before = v2_engine.ids(PhComposer::Zones::Options::LEVEL_KIND).sort
    mappings = adoption.fetch("sources").map do |source|
      target = source.fetch("collection") == "building_segment" ? fixture.fetch(:seg_id) : nil
      { "source" => source.fetch("key"), "target_id" => target,
        "name" => source.fetch("name"), "colour" => source.fetch("colour") }
    end
    assert_equal "completed", invoke("ph_composer.zones.options.adopt", "mappings" => mappings).fetch("status")
    refute query_value("ph_composer.zones.options.all").dig("adoption", "required")
    assert_equal v1_levels_before + 1, query_value("ph_composer.zones.options.all").fetch("levels").length
    assert_equal v2_levels_before, v2_engine.ids(PhComposer::Zones::Options::LEVEL_KIND).sort
  end

  def test_face_classify_and_window_operations_reach_both_versions
    fixture = seed_two_version_identical_building
    face = fixture.fetch(:v1_zone).entities.to_a.grep(Sketchup::Face).first
    face_rec = PhComposer::Zones::Faces::FACE_STORE.read(face)
    face_ref = { "zone_id" => "zon_AAAAAAAAAAAA",
                 "zone_path" => [fixture.fetch(:v1_group).persistent_id, fixture.fetch(:v1_zone).persistent_id],
                 "entity_path" => [face.persistent_id], "entity_id" => face_rec.fetch("id") }

    classify = invoke("ph_composer.zones.faces.classify",
                      "faces" => [face_ref], "expected_values" => {},
                      "intent" => { "face_type" => { "mode" => "set", "value" => "Wall" },
                                    "boundary_condition" => { "mode" => "set", "value" => "Outdoors" } })
    assert_equal "completed", classify.fetch("status"), classify.inspect
    clear = invoke("ph_composer.zones.faces.clear_classification",
                   "faces" => [face_ref.merge("entity_id" => classify.dig("value", "face_ids", 0))])
    assert_equal "completed", clear.fetch("status"), clear.inspect

    resize = invoke("ph_composer.windows.types.update",
                    "id" => fixture.fetch(:wnt_id), "values" => { "rows_m" => [1.2] },
                    "expected_values" => { "rows_m" => fixture.fetch(:wnt_record).fetch("rows_m") })
    assert_equal "completed", resize.fetch("status"), resize.inspect

    v1_unit = PhComposer::Windows::Units::Occurrences.all(Scope.active(@model)).first
    v1_unit.entity.definition.name = "Edited Primary"
    assert_equal "completed",
                 invoke("ph_composer.windows.units.reset_to_type", "units" => [v1_unit.reference]).fetch("status")

    wnt_del = invoke("ph_composer.windows.types.delete",
                     "id" => fixture.fetch(:wnt_id), "replacement_id" => nil, "expected_values" => {})
    assert_equal "completed", wnt_del.fetch("status"), wnt_del.inspect
    assert_empty PhComposer::Windows::Units::Occurrences.all(Scope.file(@model))
  end

  def test_shared_type_deletes_reach_both_versions
    fixture = seed_two_version_identical_building
    assert_equal "completed",
                 invoke("ph_composer.thermal_bridges.types.delete",
                        "id" => fixture.fetch(:tbt_id), "replacement_id" => nil,
                        "expected_values" => {}).fetch("status")

    asm2_res = invoke("ph_composer.assemblies.assemblies.create",
                      "values" => { "name" => "Wall Replacement", "type" => "Wall",
                                    "exterior_condition" => "Outdoors", "orientation" => "first_layer_outside",
                                    "layers" => [{ "id" => "lyr_RRRRRRRRRRRR", "thickness_mm" => 100.0,
                                                   "segments" => [{ "id" => "seg_RRRRRRRRRRRR", "width_mm" => 1000.0,
                                                                    "material_id" => "mat_Wool00000001",
                                                                    "is_continuous_insulation" => false,
                                                                    "steel_stud_spacing_mm" => nil }] }] })
    assert_equal "completed", asm2_res.fetch("status"), asm2_res.inspect
    unlock_fixture_volumes!(fixture)
    asm_del = invoke("ph_composer.assemblies.assemblies.delete",
                     "id" => fixture.fetch(:asm_id), "replacement_id" => asm2_res.dig("value", "id"),
                     "expected_values" => {})
    assert_equal "completed", asm_del.fetch("status"), asm_del.inspect
    assert_equal "completed",
                 invoke("ph_composer.piping.pipe_types.delete",
                        "id" => fixture.fetch(:ppt_id), "replacement_id" => nil,
                        "expected_values" => {}).fetch("status")
    assert_equal "completed",
                 invoke("ph_composer.ducting.duct_types.delete",
                        "id" => fixture.fetch(:dct_id), "replacement_id" => nil,
                        "expected_values" => {}).fetch("status")
  end

  def test_explicit_paths_refuse_inactive_versions_and_read_only_targets
    fixture = seed_two_version_identical_building
    v2_rect = add_v2_convert_rectangle(fixture.fetch(:v2_group))
    rev_before = @session.revision
    v2_scope = Scope.version(@model, fixture.fetch(:v2_id))
    v2_units_before = PhComposer::Windows::Units::Occurrences.all(v2_scope).length
    v1_units_before = PhComposer::Windows::Units::Occurrences.all(Scope.active(@model)).length

    review = PhComposer::API.query(:context => @context, :name => "ph_composer.windows.units.convert_review",
                                   :params => { "paths" => [[20_000, 99_890]] })
    assert_empty review.dig("value", "groups")
    assert_equal 1, review.dig("value", "left_out").length

    convert = invoke("ph_composer.windows.units.convert",
                     "groups" => [{ "sources" => [{ "path" => [20_000, 99_890], "digest" => "sha256:bad" }] }])
    assert_equal "refused", convert.fetch("status")
    assert_includes fixture.fetch(:v2_group).entities.to_a, v2_rect
    assert_equal [v1_units_before, v2_units_before, rev_before],
                 [PhComposer::Windows::Units::Occurrences.all(Scope.active(@model)).length,
                  PhComposer::Windows::Units::Occurrences.all(v2_scope).length, @session.revision]

    v2_pipe_ref = { "group_id" => "ppg_AAAAAAAAAAAA", "group_path" => [20_000, 20_200] }
    assert_equal 20_200, PhComposer::LineGroups::GroupTarget.locate(
      PhComposer::Piping::LINE_GROUP, v2_scope, v2_pipe_ref, :mutable => false
    ).entity.persistent_id
    unlink = invoke("ph_composer.piping.groups.unlink",
                    "targets" => [{ "reference" => v2_pipe_ref,
                                    "expected_values" => { "hot_water_system_id" => "hws_AAAAAAAAAAAA" } }])
    assert_equal %w[refused target.not_found], unlink.values_at("status", "code")
    assert_equal rev_before, @session.revision
    assert_shading_clear_refusals(fixture, rev_before)
  end

  def test_locked_active_space_nav_root_window_exclusion_and_locate
    fixture = seed_two_version_identical_building
    fixture.fetch(:v1_group).locked = true
    space_ref = { "space_id" => "spc_AAAAAAAAAAAA", "entity_path" => [10_000, 10_100, 10_043] }
    open_res = PhComposer::API.view(:context => @context, :name => "ph_composer.spaces.context.open",
                                    :params => { "reference" => space_ref })
    assert_equal %w[refused target.locked], open_res.values_at("status", "code")

    locate_res = PhComposer::API.view(:context => @context, :name => "ph_composer.spaces.locate",
                                      :params => { "reference" => space_ref })
    assert_equal "completed", locate_res.fetch("status"), locate_res.inspect
    assert_empty locate_res.dig("value", "path")
    assert_equal [fixture.fetch(:v1_group)], @model.selection.to_a
    fixture.fetch(:v1_group).locked = false

    v2_win_locate = PhComposer::API.view(
      :context => @context, :name => "ph_composer.windows.units.locate",
      :params => { "units" => [{ "unit_id" => "wun_AAAAAAAAAAAA", "entity_path" => [20_000, 20_100, 20_020] }] }
    )
    assert_equal "completed", v2_win_locate.fetch("status"), v2_win_locate.inspect
    assert_empty v2_win_locate.dig("value", "units")
    face_ref = { "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [20_000, 20_100],
                 "entity_path" => [20_002], "entity_id" => "fac_000000000002" }
    v2_scope = Scope.version(@model, fixture.fetch(:v2_id))
    assert_equal 20_002, PhComposer::Zones::Occurrences.resolve_face(v2_scope, face_ref).entity.persistent_id
    v2_face_locate = PhComposer::API.view(:context => @context, :name => "ph_composer.zones.faces.locate",
                                          :params => { "faces" => [face_ref] })
    assert_equal({ "found" => 0, "missing" => 1 }, v2_face_locate.fetch("value"))
  end

  def test_loose_root_window_exclusion_and_watcher_isolation
    fixture = seed_two_version_identical_building
    bad_v2_unit = Sketchup::ComponentInstance.new(
      29_920, fixture.fetch(:wnt_defn), { PhComposer::Windows::Units::STORE.dictionary => { "record" => "{broken" } }
    )
    fixture.fetch(:v2_group).entities << bad_v2_unit
    v1_unit = PhComposer::Windows::Units::Occurrences.all(Scope.active(@model)).first
    rename_v1 = invoke("ph_composer.windows.units.rename",
                       "unit" => v1_unit.reference, "name" => "North Win", "expected_name" => v1_unit.entity.name)
    assert_equal "completed", rename_v1.fetch("status"), rename_v1.inspect

    loose_win = Sketchup::ComponentInstance.new(88_020, fixture.fetch(:wnt_defn), {})
    PhComposer::Windows::Units::STORE.write(
      loose_win, "id" => "wun_AAAAAAAAAAAA", "schema_version" => 1,
                 "window_type_id" => fixture.fetch(:wnt_id), "anchor" => "sill_center", "user_data" => {}
    )
    @model.entities << loose_win
    findings = PhComposer::Export.preflight_findings(@session).select do |row|
      row.fetch("blocks_export") && row.fetch("section") != "ph_composer.certification"
    end
    assert_empty findings, findings.inspect
    @model.entities.delete(loose_win)

    space_watch = @session.feature_state(:spaces_copy_watch)
    space_watch.added(fixture.fetch(:v1_space))
    refute space_watch.pending?
    assert_unreadable_v2_zone_does_not_suppress_v1_copies(fixture)
  end

  def test_warm_line_inventories_match_live_reads_with_edges_in_two_versions
    seed_two_version_identical_building
    names = %w[ph_composer.piping.pipe_types ph_composer.piping.piping_systems
               ph_composer.ducting.duct_types ph_composer.ducting.ducting_ventilators
               ph_composer.thermal_bridges.types]
    sections = PhComposer::Registry.current.snapshot_sections.values_at(*names)
    live = sections.to_h { |section| [section.name, query_value(section.query)] }
    PhComposer::Snapshot.build(@context, :sections => sections)
    no_walk = ->(*) { flunk "repeated an Edge walk with unchanged geometry" }
    warm = PhComposer::LineGroups::Scan.stub(:walk, no_walk) do
      PhComposer::ThermalBridges::Assignment::Target.stub(:each_tagged, no_walk) do
        PhComposer::Snapshot.build(@context, :sections => sections.reverse)
      end
    end
    live.each { |name, rows| assert_equal rows, warm.dig("sections", name, "value"), name }
    assert_panel_occurrence_counts_populated
    counts = @session.feature_state([:panel_occurrence_counts, PhComposer::ThermalBridges::EDGE_KIND]) { nil }
    assert_equal({ "tbe_AAAAAAAAAAAA" => 1 }, counts.current(["tbe_AAAAAAAAAAAA"]))
  end

  def test_file_wide_usage_and_locked_wrapper_line_group_refusals
    fixture = seed_two_version_identical_building

    faces_all = query_value("ph_composer.zones.faces.all")
    assert_equal 6, faces_all.fetch("faces").length
    usage_row = faces_all.fetch("assembly_usage").find { |row| row.fetch("assembly_id") == fixture.fetch(:asm_id) }
    assert_equal 6, usage_row.fetch("face_count")

    pipe_types = nil
    duct_types = nil
    reads = PhComposer::SnapshotReads.new(@session.panel_generations.model_generation)
    begin
      pipe_types, duct_types = query_inventory_types_in_snapshot(reads)
    ensure
      reads.close
    end
    assert_panel_occurrence_counts_populated
    pipe_row = pipe_types.find { |row| row.fetch("id") == fixture.fetch(:ppt_id) }
    assert_in_delta 3.0, pipe_row.fetch("used_length_m"), 1e-6

    duct_row = duct_types.find { |row| row.fetch("id") == fixture.fetch(:dct_id) }
    assert_in_delta 3.0, duct_row.fetch("used_length_m"), 1e-6

    pipe_list = query_value("ph_composer.piping.groups.list")
    refute(pipe_list.fetch("groups").any? { |row| row.fetch("copied") })

    wrapper = Sketchup::Group.new(95_001, Sketchup::Entities.new([fixture.fetch(:v1_group)]), {},
                                  :name => "LockedWrapper", :locked => true)
    @model.entities.delete(fixture.fetch(:v1_group))
    @model.entities << wrapper

    wrapped_pipes = query_value("ph_composer.piping.groups.list").fetch("groups")
    assert_equal "target.locked", wrapped_pipes.first.dig("write_refusal", "code")
    wrapped_ducts = query_value("ph_composer.ducting.groups.list").fetch("groups")
    assert_equal "target.locked", wrapped_ducts.first.dig("write_refusal", "code")
  end

  def test_pipe_and_duct_type_file_usage_reports_mixed_inactive_only_and_unused
    fixture = seed_two_version_identical_building
    ppt_id = fixture.fetch(:ppt_id)
    dct_id = fixture.fetch(:dct_id)

    assert_mixed_type_usage(fixture, ppt_id, dct_id)

    # Remove only V1's line groups so the active version reads 0 m while V2 still references both types.
    v1_group = fixture.fetch(:v1_group)
    v1_group.entities.to_a.select { |e| [10_200, 10_300].include?(e.persistent_id) }.each do |grp|
      v1_group.entities.delete(grp)
    end
    assert_in_delta 0.0, type_row("ph_composer.piping.pipe_types.all", ppt_id).fetch("used_length_m"), 1e-6
    assert_in_delta 0.0, type_row("ph_composer.ducting.duct_types.all", dct_id).fetch("used_length_m"), 1e-6

    inactive_pipe = query_value("ph_composer.piping.pipe_types.usage", "id" => ppt_id)
    assert_equal 1, inactive_pipe.fetch("count")
    assert_in_delta 3.0, inactive_pipe.fetch("used_length_m"), 1e-6
    assert_equal [fixture.fetch(:v2_id)], inactive_pipe.fetch("versions").map { |v| v.fetch("id") }

    inactive_duct = query_value("ph_composer.ducting.duct_types.usage", "id" => dct_id)
    assert_equal 1, inactive_duct.fetch("count")
    assert_in_delta 3.0, inactive_duct.fetch("used_length_m"), 1e-6
    assert_equal [fixture.fetch(:v2_id)], inactive_duct.fetch("versions").map { |v| v.fetch("id") }

    assert_equal "reference.in_use", invoke("ph_composer.piping.pipe_types.delete", "id" => ppt_id).fetch("code")
    assert_equal "reference.in_use", invoke("ph_composer.ducting.duct_types.delete", "id" => dct_id).fetch("code")

    unused_pipe = invoke("ph_composer.piping.pipe_types.create",
                         "values" => { "name" => "Unused Pipe" }).dig("value", "id")
    unused_usage = query_value("ph_composer.piping.pipe_types.usage", "id" => unused_pipe)
    assert_equal 0, unused_usage.fetch("count")
    assert_in_delta 0.0, unused_usage.fetch("used_length_m"), 1e-6
    assert_empty unused_usage.fetch("versions")
    refute unused_usage.fetch("incomplete")

    assert_equal "completed",
                 invoke("ph_composer.piping.pipe_types.delete",
                        "id" => ppt_id, "replacement_id" => nil, "expected_values" => {}).fetch("status")
    assert_equal "completed",
                 invoke("ph_composer.ducting.duct_types.delete",
                        "id" => dct_id, "replacement_id" => nil, "expected_values" => {}).fetch("status")
  end

  def assert_mixed_type_usage(fixture, ppt_id, dct_id)
    mixed_pipe = query_value("ph_composer.piping.pipe_types.usage", "id" => ppt_id)
    assert_equal 2, mixed_pipe.fetch("count")
    assert_in_delta 6.0, mixed_pipe.fetch("used_length_m"), 1e-6
    assert_equal [[fixture.fetch(:v1_id), true], [fixture.fetch(:v2_id), false]],
                 mixed_pipe.fetch("versions").map { |v| [v.fetch("id"), v.fetch("active")] }

    mixed_duct = query_value("ph_composer.ducting.duct_types.usage", "id" => dct_id)
    assert_equal 2, mixed_duct.fetch("count")
    assert_in_delta 6.0, mixed_duct.fetch("used_length_m"), 1e-6
    assert_equal 2, mixed_duct.fetch("versions").length
  end

  def type_row(query_name, id)
    query_value(query_name).fetch("records").find { |row| row.fetch("id") == id }
  end

  def test_type_file_usage_handles_unreadable_and_duplicate_version_ids
    fixture = seed_two_version_identical_building
    ppt_id = fixture.fetch(:ppt_id)
    dct_id = fixture.fetch(:dct_id)
    v2_group = fixture.fetch(:v2_group)

    # Corrupt V2's version metadata while V2 still holds matching pipe and duct assignments.
    v2_group.set_attribute(BV::VERSION_DICTIONARY, "record", "{not valid json")
    unreadable_pipe = query_value("ph_composer.piping.pipe_types.usage", "id" => ppt_id)
    assert unreadable_pipe.fetch("incomplete")
    assert_equal 2, unreadable_pipe.fetch("count")
    assert_equal [fixture.fetch(:v1_id)], unreadable_pipe.fetch("versions").map { |v| v.fetch("id") }

    unreadable_duct = query_value("ph_composer.ducting.duct_types.usage", "id" => dct_id)
    assert unreadable_duct.fetch("incomplete")
    assert_equal 2, unreadable_duct.fetch("count")
    assert_equal [fixture.fetch(:v1_id)], unreadable_duct.fetch("versions").map { |v| v.fetch("id") }

    # Duplicate version id across two Building Groups keeps counts per Group and drops empty Group.
    dup_attrs = version_dicts(fixture.fetch(:v1_id), "V2 Copy").dig(BV::VERSION_DICTIONARY, "record")
    v2_group.set_attribute(BV::VERSION_DICTIONARY, "record", dup_attrs)
    v2_group.entities.to_a.select { |e| [20_200, 20_300].include?(e.persistent_id) }.each do |grp|
      v2_group.entities.delete(grp)
    end
    write_model_state(fixture.fetch(:v1_id), [fixture.fetch(:v1_id)])

    dup_pipe = query_value("ph_composer.piping.pipe_types.usage", "id" => ppt_id)
    assert dup_pipe.fetch("incomplete")
    assert_equal 1, dup_pipe.fetch("count")
    assert_in_delta 3.0, dup_pipe.fetch("used_length_m"), 1e-6
    assert_equal [{ "id" => fixture.fetch(:v1_id), "name" => "V1", "active" => false,
                    "count" => 1, "used_length_m" => 3.0 }], dup_pipe.fetch("versions")

    dup_duct = query_value("ph_composer.ducting.duct_types.usage", "id" => dct_id)
    assert dup_duct.fetch("incomplete")
    assert_equal 1, dup_duct.fetch("count")
    assert_in_delta 3.0, dup_duct.fetch("used_length_m"), 1e-6
    assert_equal 1, dup_duct.fetch("versions").length
  end

  def test_type_file_usage_keeps_shared_wrapper_placement_counts_separate
    fixture = seed_two_version_identical_building
    ppt_id = fixture.fetch(:ppt_id)
    dct_id = fixture.fetch(:dct_id)
    v1_group = fixture.fetch(:v1_group)

    @model.entities.delete(v1_group)
    @model.entities.delete(fixture.fetch(:v2_group))
    shared_inner = v1_group.entities
    w1 = Sketchup::Group.new(95_001, Sketchup::Entities.new([v1_group]), {}, :name => "Wrap 1")
    v1_copy = Sketchup::Group.new(v1_group.persistent_id, shared_inner,
                                  version_dicts(fixture.fetch(:v1_id), "V1"), :name => "V1")
    w2 = Sketchup::Group.new(95_002, Sketchup::Entities.new([v1_copy]), {}, :name => "Wrap 2")
    @model.entities << w1 << w2
    treat_duplicates_as_existing
    write_model_state(fixture.fetch(:v1_id), [fixture.fetch(:v1_id)])

    pipe_usage = query_value("ph_composer.piping.pipe_types.usage", "id" => ppt_id)
    assert pipe_usage.fetch("incomplete")
    assert_equal 2, pipe_usage.fetch("count")
    assert_in_delta 6.0, pipe_usage.fetch("used_length_m"), 1e-6
    assert_equal [1, 1], pipe_usage.fetch("versions").map { |v| v.fetch("count") }

    duct_usage = query_value("ph_composer.ducting.duct_types.usage", "id" => dct_id)
    assert duct_usage.fetch("incomplete")
    assert_equal 2, duct_usage.fetch("count")
    assert_in_delta 6.0, duct_usage.fetch("used_length_m"), 1e-6
    assert_equal [1, 1], duct_usage.fetch("versions").map { |v| v.fetch("count") }
  end

  def test_inactive_metadata_and_repair_protection
    fixture = seed_two_version_identical_building
    v2_scope = Scope.version(@model, fixture.fetch(:v2_id))
    v2_unit = PhComposer::Windows::Units::Occurrences.all(v2_scope).first
    rev_before = @session.revision

    meta_refusal = invoke(
      "ph_composer.windows.units.update_metadata",
      "updates" => [{ "reference" => v2_unit.reference, "user_data" => { "new" => 1 },
                      "expected_metadata" => { "user_data" => {}, "extension_data" => {} } }]
    )
    assert_equal %w[refused target.not_found], meta_refusal.values_at("status", "code")
    assert_equal({}, PhComposer::Windows::Units::STORE.read(v2_unit.entity).fetch("user_data"))
    assert_equal rev_before, @session.revision

    v2_dup = add_duplicate_zone(fixture.fetch(:v2_group), 20_100, 29_800, "Zone v2 Dup")
    repair_ref = invoke("ph_composer.zones.repair_identity", "zone_path" => [20_000, 29_800])
    assert_equal %w[refused target.not_found], repair_ref.values_at("status", "code")
    assert_equal "zon_AAAAAAAAAAAA", PhComposer::Zones::ZONE_STORE.read(v2_dup).fetch("id")
    indep_ref = invoke("ph_composer.zones.make_independent", "zone_path" => [20_000, 29_800])
    assert_equal %w[refused target.not_found], indep_ref.values_at("status", "code")
    assert_equal "zon_AAAAAAAAAAAA", PhComposer::Zones::ZONE_STORE.read(v2_dup).fetch("id")
    assert_equal rev_before, @session.revision
  end

  def test_active_native_lock_blocks_writes_but_allows_export
    fixture = seed_two_version_identical_building
    fixture.fetch(:v1_group).locked = true
    v1_face_ref = { "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [10_000, 10_100],
                    "entity_path" => [10_002], "entity_id" => "fac_000000000002" }
    clear_refusal = invoke("ph_composer.zones.faces.clear_classification", "faces" => [v1_face_ref])
    assert_equal %w[refused target.locked], clear_refusal.values_at("status", "code")
    v1_unit = PhComposer::Windows::Units::Occurrences.all(Scope.active(@model)).first
    rename_refusal = invoke("ph_composer.windows.units.rename",
                            "unit" => v1_unit.reference, "name" => "Locked",
                            "expected_name" => v1_unit.entity.name)
    assert_equal %w[refused target.locked], rename_refusal.values_at("status", "code")
    assert_equal "completed", query_value_raw("ph_composer.zones.export_preflight").fetch("status")
    assert_empty PhComposer::Export::Collection.build(Scope.active(@model), :run_id => "locked-native")
                                               .findings.select { |row| row["blocks_export"] }
  end

  def test_locked_flag_version_exports_without_blockers
    fixture = seed_two_version_identical_building
    v2_group = fixture.fetch(:v2_group)
    v2_id = fixture.fetch(:v2_id)
    v2_group.set_attribute(
      BV::VERSION_DICTIONARY, BV::VERSION_STORE.key,
      JSON.generate("id" => v2_id, "schema_version" => 1, "name" => "V2",
                    "existing" => false, "locked" => true, "copied_from_id" => nil)
    )
    v2_scope = Scope.version(@model, v2_id)
    assert_empty PhComposer::Export::Collection.build(v2_scope, :run_id => "locked-v2")
                                               .findings.select { |row| row["blocks_export"] }

    write_model_state(v2_id, [fixture.fetch(:v1_id), v2_id])
    preflight = query_value("ph_composer.zones.export_preflight")
    assert_empty preflight.fetch("findings").select { |f| f.fetch("blocks_export") }, preflight.inspect
    assert_empty PhComposer::Export::Collection.build(Scope.active(@model),
                                                      :run_id => "locked-v2-active")
                                               .findings.select { |row| row["blocks_export"] }
  end

  def test_explicit_reads_and_inactive_corruption_isolation
    fixture = seed_two_version_identical_building
    v2_group = fixture.fetch(:v2_group)
    v2_id = fixture.fetch(:v2_id)
    PhComposer::Zones::Options::LEVELS.store.write(
      v2_group, "id" => "lvl_AAAAAAAAAAAA", "schema_version" => 1, "name" => "V2 Attic", "colour" => "#225588"
    )

    v2_face_path = [20_000, 20_100, 20_002]
    assert_nil query_value("ph_composer.zones.containment", "paths" => [v2_face_path]).dig("paths", 0, "zone")
    assert_empty query_value("ph_composer.zones.faces.host_context", "paths" => [v2_face_path]).fetch("faces")
    assert_v2_line_group_reads_refused

    v2_req = PhComposer::HandlerRequest.for(
      @session, :owner => PhComposer::Zones::FEATURE_ID, :name => "ph_composer.zones.containment",
                :scope => Scope.version(@model, v2_id)
    )
    assert_equal "V2 Attic",
                 PhComposer::Zones.containment(v2_req, :paths => [v2_face_path]).dig("paths", 0, "zone", "level")

    add_corrupt_v2_face(v2_group)
    assert_equal 6, query_value("ph_composer.zones.faces.all").fetch("faces").length
    assert_empty query_value("ph_composer.programs.export_preflight").fetch("findings")
                                                                     .select { |f| f.fetch("blocks_export") }
    assert_empty PhComposer::Export.preflight_findings(@session).select { |row|
      row.fetch("blocks_export") && row.fetch("section") != "ph_composer.certification"
    }
  end

  def test_shading_component_selection_and_nested_version_boundaries
    fixture = seed_two_version_identical_building
    v2_group = fixture.fetch(:v2_group)
    comp_shade = build_shade_group(96_400, "CompShade", -4.0, -3.0)
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([comp_shade]), :name => "CompV")
    comp_ver = Sketchup::ComponentInstance.new(96_000, comp_def, version_dicts("bvr_333333333333", "CompV"))
    @model.entities << comp_ver
    write_model_state(fixture.fetch(:v1_id), [fixture.fetch(:v1_id), fixture.fetch(:v2_id), "bvr_333333333333"])
    @model.selection.clear
    @model.selection.add(comp_ver)
    sel_res = query_value("ph_composer.shading.selection")
    assert_equal "left_out", sel_res.dig("entities", 0, "assign", "outcome")
    assert_equal "target.wrong_kind", sel_res.dig("entities", 0, "assign", "code")

    v1_shade_path = [10_000, 10_400]
    mixed_clear = invoke("ph_composer.shading.clear",
                         "targets" => [{ "entity_path" => v1_shade_path }, { "entity_path" => [96_000, 96_400] }])
    assert_equal "completed", mixed_clear.fetch("status"), mixed_clear.inspect
    assert_equal [{ "entity_path" => v1_shade_path }], mixed_clear.dig("value", "cleared")
    assert_equal "target.wrong_kind", mixed_clear.dig("value", "left_out", 0, "code")

    assert_nested_version_boundaries_refused(fixture, v2_group)
  end

  def query_value_raw(name, params = {})
    PhComposer::API.query(:context => @context, :name => name, :params => params)
  end

  def query_inventory_types_in_snapshot(reads)
    dispatch = PhComposer::Dispatch.new
    pipe_res = dispatch.query(@context, "ph_composer.piping.pipe_types.all", {}, :snapshot_reads => reads)
    assert_equal "completed", pipe_res.fetch("status")
    duct_res = dispatch.query(@context, "ph_composer.ducting.duct_types.all", {}, :snapshot_reads => reads)
    assert_equal "completed", duct_res.fetch("status")
    [pipe_res.dig("value", "records"), duct_res.dig("value", "records")]
  end

  def assert_panel_occurrence_counts_populated
    assert_equal({ "ppe_AAAAAAAAAAAA" => 1 },
                 @session.feature_state([:panel_occurrence_counts, PhComposer::Piping::PIPE_KIND]) { nil }
                         .current(["ppe_AAAAAAAAAAAA"]))
    assert_equal({ "dce_AAAAAAAAAAAA" => 1 },
                 @session.feature_state([:panel_occurrence_counts, PhComposer::Ducting::DUCT_KIND]) { nil }
                         .current(["dce_AAAAAAAAAAAA"]))
  end

  def add_duplicate_zone(version_group, zone_pid, dup_pid, name)
    zone_rec = PhComposer::Zones::ZONE_STORE.read(
      version_group.entities.to_a.find { |e| e.persistent_id == zone_pid }
    )
    dup = Sketchup::Group.new(
      dup_pid, Sketchup::Entities.new,
      { PhComposer::Zones::ZONE_STORE.dictionary => { "record" => JSON.generate(zone_rec) } }, :name => name
    )
    version_group.entities << dup
    dup
  end

  def assert_v2_line_group_reads_refused
    v2_pipe_group_ref = { "group_id" => "ppg_AAAAAAAAAAAA", "group_path" => [20_000, 20_200] }
    v2_pipe_edge_ref = v2_pipe_group_ref.merge("entity_path" => [20_000, 20_200, 20_201],
                                               "entity_id" => "ppe_AAAAAAAAAAAA")
    assert_equal "target.not_found", assert_raises(PhComposer::CodedError) {
      PhComposer::LineGroups::GroupTarget.locate(PhComposer::Piping::LINE_GROUP, Scope.active(@model),
                                                 v2_pipe_group_ref, :mutable => false)
    }.code
    assert_equal "target.not_found", assert_raises(PhComposer::CodedError) {
      PhComposer::LineGroups::EdgeTarget.locate(PhComposer::Piping::LINE_GROUP, Scope.active(@model),
                                                v2_pipe_edge_ref, :mutable => false)
    }.code
  end

  def add_corrupt_v2_face(v2_group)
    bad_v2_face = Sketchup::Face.new(
      29_910, { PhComposer::Zones::Faces::FACE_STORE.dictionary => { "record" => "{broken" } },
      :points => [[0, 0, 0], [1, 0, 0], [1, 1, 0]].map { |p| Geom::Point3d.new(*p) },
      :normal => Geom::Vector3d.new(0, 0, 1)
    )
    v2_group.entities.to_a.find { |e| e.persistent_id == 20_100 }.entities << bad_v2_face
  end

  def assert_nested_version_boundaries_refused(fixture, v2_group)
    nested_comp_shade = build_shade_group(98_400, "NestedCompShade", -7.0, -6.0)
    nested_comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([nested_comp_shade]), :name => "NCV")
    nested_comp = Sketchup::ComponentInstance.new(98_000, nested_comp_def, version_dicts("bvr_444444444444", "NCV"))
    nested_bad_rect = add_v2_convert_rectangle(v2_group)
    v2_group.entities.delete(nested_bad_rect)
    nested_bad_pipe = build_pipe_group(99_000, fixture.fetch(:ppt_id))
    nested_bad = Sketchup::Group.new(99_500, Sketchup::Entities.new([nested_bad_rect, nested_bad_pipe]),
                                     { BV::VERSION_DICTIONARY => { "record" => "{broken" } },
                                     :name => "NestedBad")
    fixture.fetch(:v1_group).entities << nested_comp << nested_bad

    nested_clear = invoke("ph_composer.shading.clear", "targets" => [{ "entity_path" => [10_000, 98_000, 98_400] }])
    assert_equal %w[refused target.wrong_kind], nested_clear.values_at("status", "code")
    nested_review = query_value("ph_composer.windows.units.convert_review",
                                "paths" => [[10_000, 99_500, 99_890]])
    assert_empty nested_review.fetch("groups")
    assert_equal 1, nested_review.fetch("left_out").length
    nested_unlink = invoke("ph_composer.piping.groups.unlink",
                           "targets" => [{ "reference" => { "group_id" => "ppg_AAAAAAAAAAAA",
                                                            "group_path" => [10_000, 99_500, 99_200] },
                                           "expected_values" => { "hot_water_system_id" => "hws_AAAAAAAAAAAA" } }])
    assert_equal %w[refused target.not_found], nested_unlink.values_at("status", "code")
  end

  def test_zone_relative_face_paths_reject_nested_version_boundaries
    fixture = seed_two_version_identical_building
    face_10002 = fixture.fetch(:v1_zone).entities.to_a.find { |e| e.persistent_id == 10_002 }
    fixture.fetch(:v1_zone).entities.delete(face_10002)
    nested_ver = Sketchup::Group.new(99_600, Sketchup::Entities.new([face_10002]),
                                     { BV::VERSION_DICTIONARY => { "record" => "{broken" } },
                                     :name => "NestedInZone")
    fixture.fetch(:v1_zone).entities << nested_ver

    assert_equal 5, query_value("ph_composer.zones.faces.all").fetch("faces").length
    refusal = invoke("ph_composer.zones.faces.clear_classification",
                     "faces" => [{ "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [10_000, 10_100],
                                   "entity_path" => [99_600, 10_002], "entity_id" => "fac_000000000002" }])
    assert_equal %w[refused target.not_found], refusal.values_at("status", "code")
    assert_equal "fac_000000000002", PhComposer::Zones::Faces::FACE_STORE.read(face_10002).fetch("id")
  end

  def test_locked_record_flag_refuses_writes_when_natively_unlocked
    fixture = seed_two_version_identical_building
    v2_group = fixture.fetch(:v2_group)
    v2_group.locked = false
    set_version_locked!(v2_group, fixture.fetch(:v2_id), "V2", true)

    wt_refusal = invoke("ph_composer.windows.types.delete",
                        "id" => fixture.fetch(:wnt_id), "replacement_id" => nil, "expected_values" => {})
    assert_equal %w[refused target.locked], wt_refusal.values_at("status", "code")
    assert_equal 1, PhComposer::Windows::Units::Occurrences.all(Scope.version(@model, fixture.fetch(:v2_id))).length

    set_version_locked!(fixture.fetch(:v1_group), fixture.fetch(:v1_id), "V1", true)
    v1_unit = PhComposer::Windows::Units::Occurrences.all(Scope.active(@model)).first
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.windows.units.rename",
                        "unit" => v1_unit.reference, "name" => "X",
                        "expected_name" => v1_unit.entity.name).values_at("status", "code")
    assert_empty PhComposer::Export::Collection.build(Scope.active(@model), :run_id => "locked-flag")
                                               .findings.select { |row| row["blocks_export"] }
  end

  def test_panel_face_inventory_never_measures_inactive_versions
    fixture = seed_two_version_identical_building
    unlock_fixture_volumes!(fixture)
    faces = PhComposer::Zones::Faces
    measure = faces::Geometry.method(:measure)
    count = 0
    counted = lambda do |face|
      count += 1
      measure.call(face)
    end
    no_walk = ->(*) { flunk "the panel walked an inactive version" }
    sections = PhComposer::Registry.current.panel_sections
    2.times do |pass|
      count = 0
      faces.stub(:inactive_assembly_rows, no_walk) do
        result = faces::Geometry.stub(:measure, counted) { PhComposer::Snapshot.build(@context, :sections => sections) }
        assert_equal 6, result.dig("sections", "ph_composer.zones.faces.faces", "value", "faces").length
      end
      assert_equal 6, count
      clear_v1_assembly(fixture.fetch(:v1_zone), fixture.fetch(:asm_id)) if pass.zero?
    end
  end

  def test_file_wide_assembly_usage_reports_inactive_and_incomplete_versions
    fixture = seed_two_version_identical_building
    unlock_fixture_volumes!(fixture)
    asm_id = fixture.fetch(:asm_id)

    usage = query_value("ph_composer.zones.faces.assembly_usage")
    assert_equal 12, usage.fetch("assemblies").find { |r| r.fetch("assembly_id") == asm_id }.fetch("face_count")
    listed = query_value("ph_composer.zones.faces.assembly_usage.list").fetch("assemblies")
    list_row = listed.find { |r| r.fetch("assembly_id") == asm_id }
    assert_equal 12, list_row.fetch("face_count")
    assert_equal 6, query_value("ph_composer.zones.faces.all").fetch("assembly_usage").first.fetch("face_count")

    clear_v1_assembly(fixture.fetch(:v1_zone), asm_id)
    assert_empty query_value("ph_composer.zones.faces.all").fetch("assembly_usage")
    inactive_only = query_value("ph_composer.zones.faces.assembly_usage").fetch("assemblies")
    assert_equal 6, inactive_only.find { |r| r.fetch("assembly_id") == asm_id }.fetch("face_count")

    add_corrupt_v2_face(fixture.fetch(:v2_group))
    incomplete = query_value("ph_composer.zones.faces.assembly_usage")
    assert_equal ["V2"], incomplete.fetch("incomplete_versions")
    assert_equal 6, incomplete.fetch("assemblies").find { |r| r.fetch("assembly_id") == asm_id }.fetch("face_count")
  end

  def set_version_locked!(group, id, name, locked)
    group.set_attribute(
      BV::VERSION_DICTIONARY, BV::VERSION_STORE.key,
      JSON.generate("id" => id, "schema_version" => 1, "name" => name,
                    "existing" => false, "locked" => locked, "copied_from_id" => nil)
    )
  end

  def clear_v1_assembly(v1_zone, asm_id)
    targets = query_value("ph_composer.zones.faces.all").fetch("faces").map do |row|
      { "reference" => row.fetch("reference"),
        "expected_values" => { "assembly_id" => asm_id } }
    end
    assert targets.length == 6 && v1_zone
    res = invoke("ph_composer.zones.faces.assign_assembly", "targets" => targets, "assembly_id" => nil)
    assert_equal "completed", res.fetch("status"), res.inspect
  end

  private

  def seed_pasted_zone_needing_adoption(fixture)
    v2_engine = PhComposer::Records::Engine.new(Scope.version(@model, fixture.fetch(:v2_id)),
                                                PhComposer::Registry.current.catalog)
    changes = PhComposer::Records::ChangeSet.new
    level_id = v2_engine.propose_create(PhComposer::Zones::Options::LEVEL_KIND, changes,
                                        :values => { "name" => "V2 Penthouse", "colour" => "#336699" })
    v2_engine.apply(changes)
    pasted_face = Sketchup::Face.new(19_901, {})
    pasted_zone = Sketchup::Group.new(19_900, Sketchup::Entities.new([pasted_face]), {}, :name => "Pasted")
    pasted_rec = {
      "id" => "zon_BBBBBBBBBBBB", "schema_version" => PhComposer::Zones::ZONE_SCHEMA_VERSION,
      "name" => "Pasted From V2", "building_segment_id" => fixture.fetch(:seg_id),
      "level_id" => level_id, "ground_depth_mm" => 0.0,
      "choice_evidence" => {
        "source_model_id" => "zmo_AAAAAAAAAAAA",
        "building_segment" => { "id" => fixture.fetch(:seg_id), "schema_version" => 1, "name" => "SegA",
                                "colour" => "#1F7478", "export_identifier" => "bseg_parity_shared_001" },
        "level" => { "id" => level_id, "schema_version" => 1, "name" => "V2 Penthouse", "colour" => "#336699" }
      },
      "user_data" => {}, "extension_data" => {}
    }
    PhComposer::Zones::ZONE_STORE.write(pasted_zone, pasted_rec)
    PhComposer::Zones::STAMP_STORE.write(pasted_face, PhComposer::Zones::Schema.stamp(pasted_rec))
    fixture.fetch(:v1_group).entities << pasted_zone
    level_id
  end

  def unlock_fixture_volumes!(fixture)
    [fixture.fetch(:v1_group), fixture.fetch(:v2_group)].each do |ver_group|
      ver_group.entities.to_a.grep(Sketchup::Group).each do |zone|
        zone.entities.to_a.grep(Sketchup::Group).each do |sub|
          sub.entities.to_a.grep(Sketchup::Group).each { |vol| vol.locked = false }
        end
      end
    end
  end

  def add_v2_convert_rectangle(v2_group)
    south_pts = [[1 * INCHES, 0, 1 * INCHES], [2 * INCHES, 0, 1 * INCHES],
                 [2 * INCHES, 0, 2 * INCHES], [1 * INCHES, 0, 2 * INCHES]]
    rect = Sketchup::Face.new(99_890, {}, :points => south_pts.map { |p| Geom::Point3d.new(*p) },
                                          :normal => Geom::Vector3d.new(0, -1, 0))
    v2_group.entities << rect
    rect
  end

  def assert_shading_clear_refusals(fixture, rev_before)
    v2_shade = fixture.fetch(:v2_group).entities.to_a.find { |e| e.persistent_id == 20_400 }
    clear_v2 = invoke("ph_composer.shading.clear", "targets" => [{ "entity_path" => [20_000, 20_400] }])
    assert_equal %w[refused target.not_found], clear_v2.values_at("status", "code")
    assert PhComposer::Shading::Mark.marked?(v2_shade)
    assert_equal rev_before, @session.revision

    comp_shade = build_shade_group(96_400, "CompShade", -4.0, -3.0)
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([comp_shade]), :name => "CompV")
    comp_ver = Sketchup::ComponentInstance.new(96_000, comp_def, version_dicts("bvr_333333333333", "CompV"))
    bad_shade = build_shade_group(97_400, "BadShade", -6.0, -5.0)
    bad_ver = Sketchup::Group.new(97_000, Sketchup::Entities.new([bad_shade]),
                                  { BV::VERSION_DICTIONARY => { "record" => "{broken" } },
                                  :name => "BadV", :locked => true)
    @model.entities << comp_ver << bad_ver
    write_model_state(fixture.fetch(:v1_id), [fixture.fetch(:v1_id), fixture.fetch(:v2_id), "bvr_333333333333"])

    [[96_000, 96_400, comp_shade, "target.wrong_kind"],
     [97_000, 97_400, bad_shade, "record.unreadable"]].each do |ver_pid, shade_pid, shade, code|
      res = invoke("ph_composer.shading.clear", "targets" => [{ "entity_path" => [ver_pid, shade_pid] }])
      assert_equal ["refused", code], res.values_at("status", "code")
      assert PhComposer::Shading::Mark.marked?(shade)
    end
  end

  def assert_unreadable_v2_zone_does_not_suppress_v1_copies(fixture)
    bad_v2_zone = Sketchup::Group.new(29_900, Sketchup::Entities.new,
                                      { PhComposer::Zones::ZONE_STORE.dictionary => { "record" => "{broken" } },
                                      :name => "BadV2Zone")
    fixture.fetch(:v2_group).entities << bad_v2_zone
    v1_zone_rec = PhComposer::Zones::ZONE_STORE.read(fixture.fetch(:v1_zone))
    v1_copy = Sketchup::Group.new(
      19_800, Sketchup::Entities.new,
      { PhComposer::Zones::ZONE_STORE.dictionary => { "record" => JSON.generate(v1_zone_rec) } },
      :name => "Zone v1 Copy"
    )
    fixture.fetch(:v1_group).entities << v1_copy
    zone_watch = @session.feature_state(:zones_copy_watch)
    assert_equal [[10_000, 19_800]], zone_watch.send(:copies, [19_800])
  end

  def assert_active_tables_isolated
    v1_queries = query_all_tables
    assert_equal %w[zon_AAAAAAAAAAAA], v1_queries[:zones].map { |row| row.fetch("id") }
    assert_equal ["Zone v1"], v1_queries[:zones].map { |row| row.dig("values", "name") }
    assert v1_queries[:zones].none? { |row| row.fetch("copied", false) }
    assert_equal %w[SegA], v1_queries[:segments].map { |row| row.dig("values", "name") }
    assert_equal %w[spc_AAAAAAAAAAAA], v1_queries[:spaces].map { |row| row.fetch("id") }
    assert v1_queries[:spaces].none? { |row| row.fetch("copied", false) }
    assert_equal %w[wun_AAAAAAAAAAAA], v1_queries[:units].map { |row| row.fetch("id") }
    assert v1_queries[:units].none? { |row| row.fetch("copied", false) }
    assert_equal %w[vnt_AAAAAAAAAAAA], v1_queries[:ventilators].map { |row| row.fetch("id") }
    assert_equal %w[hws_AAAAAAAAAAAA], v1_queries[:hws].map { |row| row.fetch("id") }
    assert_equal %w[hou_AAAAAAAAAAAA], v1_queries[:hous].map { |row| row.fetch("id") }
    assert_equal 1, v1_queries[:tb_runs].length
    assert_equal 1, v1_queries[:pipe_systems].length
    assert_equal 1, v1_queries[:duct_vents].length
    assert_equal ["Neighbor Shade", "V1 Shade"], v1_queries[:shading_components].sort
  end

  def assert_preflight_isolated(fixture)
    findings = PhComposer::Export.preflight_findings(@session)
    blocking = findings.select { |row|
      row.fetch("blocks_export") && row.fetch("section") != "ph_composer.certification"
    }
    assert_empty blocking, "Expected no blocking duplicate-ID findings in active version: #{blocking.inspect}"

    v2_scope = Scope.version(@model, fixture.fetch(:v2_id))
    assert v2_scope.writable?
    v2_findings = PhComposer::Export.preflight_findings(@session, :scope => v2_scope)
    v2_blocking = v2_findings.select do |row|
      row.fetch("blocks_export") && row.fetch("section") != "ph_composer.certification"
    end
    assert_empty v2_blocking, "Expected no blocking findings in v2: #{v2_blocking.inspect}"
  end

  def assert_named_version_reads(fixture)
    v2_scope = Scope.version(@model, fixture.fetch(:v2_id))
    v2_req = PhComposer::HandlerRequest.for(@session, :owner => "ph_composer.zones", :name => "probe.v2",
                                                      :scope => v2_scope)
    assert_equal ["Zone v2"],
                 PhComposer::Zones.list(v2_req).fetch("zones").map { |row| row.dig("values", "name") }
    v2_shading = PhComposer::Shading::Inventory.list(v2_req.with(:owner => "ph_composer.shading"))
                                               .fetch("components")
                                               .map { |row| row.fetch("display_name") }.sort
    assert_equal ["Neighbor Shade", "V2 Shade"], v2_shading
    exp_findings = PhComposer::Export::Collection.build(v2_scope, :run_id => "v2-check").findings
    assert_empty exp_findings.select { |f| f["blocks_export"] && f.fetch("section") != "ph_composer.certification" }
  end

  def assert_reference_homes(fixture)
    engine_v1 = PhComposer::Records::Engine.new(Scope.active(@model), PhComposer::Registry.current.catalog)
    wnt_refs = engine_v1.incoming_references(PhComposer::Windows::Types::KIND.id, fixture.fetch(:wnt_id))
    assert_equal 2, wnt_refs.count { |ref| ref.kind == PhComposer::Windows::Units::TARGET.id }
    assert_equal %w[bvr_111111111111 bvr_222222222222], wnt_refs.map(&:version_id).sort

    seg_refs = engine_v1.incoming_references(PhComposer::Zones::Options::SEGMENT_KIND, fixture.fetch(:seg_id))
    assert_equal [[fixture.fetch(:v1_group).persistent_id, fixture.fetch(:v1_zone).persistent_id]],
                 seg_refs.select { |ref| ref.kind == PhComposer::Zones::REFERENCE_KIND }.map(&:key)
  end

  def assert_watches_and_segment_uniqueness(fixture)
    zone_copy_watch = @session.feature_state(:zones_copy_watch)
    assert_empty zone_copy_watch.send(:copies, [fixture.fetch(:v1_zone).persistent_id])
    space_copy_watch = @session.feature_state(:spaces_copy_watch)
    assert_empty space_copy_watch.send(:copies, [fixture.fetch(:v1_space).persistent_id])

    dup_seg = invoke("ph_composer.zones.options.create",
                     "collection" => "building_segment",
                     "values" => { "name" => "SegA", "colour" => "#654321" })
    assert_equal "refused", dup_seg.fetch("status")
    assert_equal "zone.option_duplicate", dup_seg.fetch("code")
  end

  def assert_model_window_type_update_reaches_both_versions(fixture)
    type_update = invoke("ph_composer.windows.types.update",
                         "id" => fixture.fetch(:wnt_id),
                         "values" => { "name" => "Updated Triple" },
                         "expected_values" => { "name" => fixture.fetch(:wnt_record).fetch("name") })
    assert_equal "completed", type_update.fetch("status"), type_update.inspect
    assert_equal 2, PhComposer::Windows::Units::Occurrences.all(Scope.file(@model)).length
  end

  def assert_wrapper_and_component_version_resolution(fixture)
    wrapper = Sketchup::Group.new(95_001, Sketchup::Entities.new([fixture.fetch(:v1_group)]), {}, :name => "Wrapper")
    @model.entities.delete(fixture.fetch(:v1_group))
    @model.entities << wrapper
    wrapped_scope = Scope.active(@model)
    assert_equal :group, wrapped_scope.state
    assert_equal [95_001, fixture.fetch(:v1_group).persistent_id, fixture.fetch(:v1_zone).persistent_id],
                 PhComposer::Zones::Occurrences.zones(wrapped_scope).first.path

    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "AsComp")
    comp_ver = Sketchup::ComponentInstance.new(96_001, comp_def, version_dicts("bvr_333333333333", "AsComp"))
    @model.entities << comp_ver
    write_model_state(fixture.fetch(:v1_id), [fixture.fetch(:v1_id), fixture.fetch(:v2_id), "bvr_333333333333"])
    comp_scope = Scope.version(@model, "bvr_333333333333")
    assert_equal :component, comp_scope.state
    refute comp_scope.writable?
  end

  def query_all_tables
    zones = query_value("ph_composer.zones.list").fetch("zones")
    options = query_value("ph_composer.zones.options.all")
    spaces = query_value("ph_composer.spaces.list").fetch("spaces")
    units = query_value("ph_composer.windows.units.list").fetch("units")
    vnts = query_value("ph_composer.mechanical.ventilators.all").fetch("records")
    hws = query_value("ph_composer.mechanical.hot_water_systems.all").fetch("records")
    hous = query_value("ph_composer.mechanical.heat_pumps.outdoor_units.all").fetch("records")
    tb_runs = query_value("ph_composer.thermal_bridges.schedule.list").fetch("runs")
    pipe_systems = query_value("ph_composer.piping.systems").fetch("systems")
    duct_vents = query_value("ph_composer.ducting.ventilators").fetch("ventilators")
    shading = query_value("ph_composer.shading.list").fetch("components").map { |row| row.fetch("display_name") }
    { :zones => zones, :segments => options.fetch("building_segments"), :spaces => spaces, :units => units,
      :ventilators => vnts, :hws => hws, :hous => hous, :tb_runs => tb_runs,
      :pipe_systems => pipe_systems, :duct_vents => duct_vents, :shading_components => shading }
  end

  def query_value(name, params = {})
    res = PhComposer::API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", res["status"], "#{name}: #{res.inspect}"
    res.fetch("value")
  end

  def seed_shared_catalog_for_parity
    asm_id = seed_export_construction
    seed_line_and_tb_types
    hpo_id = seed_heat_pump_outdoor_model
    wnt_record, defn = seed_window_type_and_products
    { :asm_id => asm_id, :tbt_id => "tbt_PARITY000001", :ppt_id => "ppt_PARITY000001", :dct_id => "dct_PARITY000001",
      :hpo_id => hpo_id, :wnt_id => wnt_record.fetch("id"), :wnt_record => wnt_record, :wnt_defn => defn }
  end

  def seed_line_and_tb_types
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
  end

  def seed_heat_pump_outdoor_model
    hpo_res = invoke("ph_composer.mechanical.heat_pumps.outdoor_equipment.create",
                     "values" => { "name" => "ODU Parity", "heating_cap_17f_kw" => 6.4, "heating_cap_47f_kw" => 7.3,
                                   "cop_17f" => 2.4, "cop_47f" => 3.9, "cooling_rating_mode" => "eer_seer",
                                   "cooling_cap_95f_kw" => 6.4, "eer" => 12.5, "seer" => 20.0 })
    assert_equal "completed", hpo_res.fetch("status"), hpo_res.inspect
    hpo_res.dig("value", "id")
  end

  def seed_window_type_and_products
    frm = { "id" => "frm_AAAAAAAAAAAA", "schema_version" => 1, "name" => "Frame", "width_m" => 0.1,
            "uf_w_m2k" => 1.0, "psi_g_w_mk" => 0.03 }
    glz = { "id" => "glz_AAAAAAAAAAAA", "schema_version" => 1, "name" => "Glazing", "ug_w_m2k" => 0.6,
            "g_value" => 0.5 }
    psi = { "id" => "psi_AAAAAAAAAAAA", "schema_version" => 1, "name" => "Standard", "psi_w_mk" => 0.04 }
    PhComposer::Windows::Products::KINDS.fetch("frames").store.write(@model, frm)
    PhComposer::Windows::Products::KINDS.fetch("glazings").store.write(@model, glz)
    PhComposer::Windows::Products::KINDS.fetch("psi_install_types").store.write(@model, psi)
    PhComposer::Windows::Settings::SERVICE.store.write(
      @model, PhComposer::Windows::Settings::DEFAULTS.merge("default_psi_install_id" => "psi_AAAAAAAAAAAA")
    )
    wnt_record = window_record("name" => "Parity Window")
    wnt_record["elements"].first.merge!(
      "glazing_id" => "glz_AAAAAAAAAAAA",
      "frames" => PhComposer::Windows::Types::SIDES.to_h { |side| [side, "frm_AAAAAAAAAAAA"] },
      "operation" => { "type" => "fixed", "directions" => [] }
    )
    PhComposer::Windows::Types::KIND.store.write(@model, wnt_record)
    plan = PhComposer::Windows::Units::DefinitionPlan.build(wnt_record)
    defn = PhComposer::Windows::Units::DefinitionWriter.create(:model => @model, :type => wnt_record, :plan => plan)
    PhComposer::Windows::Units::DefinitionIndex.write(@model, { wnt_record.fetch("id") => defn.persistent_id },
                                                      :expected => {})
    [wnt_record, defn]
  end

  def build_version_entities(base_pid, shared:, zone_name:, shade_name:, holder:)
    seg = seed_version_records(holder, shared)
    faces = build_box_faces(base_pid, shared.fetch(:asm_id))
    win_inst = build_window_instance(base_pid, faces[4], shared)
    tb_edge = build_tb_edge(base_pid, shared.fetch(:tbt_id))
    spc_grp = build_space_group(base_pid, faces.first)
    zone_group = build_zone_group(base_pid, faces, [win_inst, tb_edge, spc_grp], :name => zone_name, :seg => seg)
    pipe_grp = build_pipe_group(base_pid, shared.fetch(:ppt_id))
    duct_grp = build_duct_group(base_pid, shared.fetch(:dct_id))
    vshade_grp = build_shade_group(base_pid + 400, shade_name, -2.0, -1.0)
    { :entities => [zone_group, pipe_grp, duct_grp, vshade_grp],
      :zone => zone_group, :space => spc_grp, :seg_id => seg.fetch("id") }
  end

  def seed_version_records(holder, shared)
    seg = { "id" => "bsg_AAAAAAAAAAAA", "schema_version" => 1, "name" => "SegA", "colour" => "#1F7478",
            "export_identifier" => "bseg_parity_shared_001" }
    PhComposer::Zones::Options::SEGMENTS.store.write(holder, seg)
    PhComposer::Zones::Options::LEVELS.store.write(
      holder, "id" => "lvl_AAAAAAAAAAAA", "schema_version" => 1, "name" => "L1", "colour" => "#225588"
    )
    PhComposer::Zones::Options::SETTINGS.store.write(
      holder, "id" => PhComposer::Zones::Options::SETTINGS_ID, "schema_version" => 1,
              "default_segment_id" => seg.fetch("id"), "source_model_id" => "zmo_AAAAAAAAAAAA"
    )
    store(PhComposer::Mechanical::VENTILATOR_KIND).write(
      holder, "id" => "vnt_AAAAAAAAAAAA", "schema_version" => 1, "name" => "ERV Parity",
              "sensible_heat_recovery" => 0.85, "latent_heat_recovery" => 0.0, "electric_efficiency_wh_m3" => 0.45,
              "frost_protection_reqd" => true, "temperature_below_defrost_used_c" => -5.0,
              "in_conditioned_space" => true, "quantity" => 1, "notes" => "", "datasheet_links" => [],
              "source" => { "kind" => "manual" }
    )
    store(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND).write(
      holder, "id" => "hws_AAAAAAAAAAAA", "schema_version" => 1, "name" => "HWS Parity", "notes" => "",
              "datasheet_links" => [], "source" => { "kind" => "manual" }
    )
    store(PhComposer::Mechanical::HeatPumps::OutdoorUnits::KIND).write(
      holder, PhComposer::Mechanical::HeatPumps::OutdoorUnits.defaults(
        "name" => "HOU Parity", "outdoor_equipment_id" => shared.fetch(:hpo_id)
      ).merge("id" => "hou_AAAAAAAAAAAA", "schema_version" => 1)
    )
    seg
  end

  def build_box_faces(base_pid, asm_id)
    x0, x1, y0, y1, z0, z1 = [0, 5, 0, 4, 0, 3].map { |val| val * INCHES }
    face_specs = [
      ["Floor", "Ground", [0, 0, -1], [[x0, y0, z0], [x0, y1, z0], [x1, y1, z0], [x1, y0, z0]]],
      ["RoofCeiling", "Outdoors", [0, 0, 1], [[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]]],
      ["Wall", "Outdoors", [-1, 0, 0], [[x0, y0, z0], [x0, y0, z1], [x0, y1, z1], [x0, y1, z0]]],
      ["Wall", "Outdoors", [1, 0, 0], [[x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1]]],
      ["Wall", "Outdoors", [0, -1, 0], [[x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1]]],
      ["Wall", "Outdoors", [0, 1, 0], [[x0, y1, z0], [x0, y1, z1], [x1, y1, z1], [x1, y1, z0]]]
    ]
    face_specs.each_with_index.map do |(ft, bc, norm, pts), idx|
      face = Sketchup::Face.new(base_pid + idx + 1, {}, :points => pts.map { |p| Geom::Point3d.new(*p) },
                                                        :normal => Geom::Vector3d.new(*norm))
      PhComposer::Zones::Faces::FACE_STORE.write(
        face, "id" => "fac_#{(idx + 1).to_s.rjust(12, '0')}", "schema_version" => 1,
              "face_type" => ft, "boundary_condition" => bc, "assembly_id" => asm_id,
              "user_data" => {}, "extension_data" => {}
      )
      face
    end
  end

  def build_window_instance(base_pid, south_face, shared)
    plane = PhComposer::Windows::Placement::Plane.new(
      PhComposer::FaceCapture.call(south_face, Geom::Transformation.new)
    )
    axes = [plane.x_axis, plane.y_axis, plane.normal]
    win_inst = Sketchup::ComponentInstance.new(
      base_pid + 20, shared.fetch(:wnt_defn), {},
      :transformation => Geom::Transformation.new(axes.flat_map { |a| a + [0] } + [1.5 * INCHES, 0, 2.5 * INCHES, 1]),
      :glued_to => south_face
    )
    PhComposer::Windows::Units::STORE.write(
      win_inst, "id" => "wun_AAAAAAAAAAAA", "schema_version" => 1,
                "window_type_id" => shared.fetch(:wnt_id), "anchor" => "sill_center", "user_data" => {}
    )
    win_inst
  end

  def build_tb_edge(base_pid, tbt_id)
    tb_edge = Sketchup::Edge.new(base_pid + 30, Geom::Point3d.new(0, 0, 3 * INCHES),
                                 Geom::Point3d.new(5 * INCHES, 0, 3 * INCHES))
    PhComposer::ThermalBridges::Assignment::STORE.write(
      tb_edge, "id" => "tbe_AAAAAAAAAAAA", "schema_version" => 1, "thermal_bridge_type_id" => tbt_id,
               "quantity" => 1.0, "user_data" => {}, "extension_data" => {}
    )
    tb_edge
  end

  def build_space_group(base_pid, floor_face)
    PhComposer::Spaces::FLOOR_SEGMENT_STORE.write(floor_face, segment_record("A"))
    vol_grp = volume_group(base_pid + 42, volume_record("A"), [floor_face])
    space_group(base_pid + 43, space_record("A", :number => "101", :name => "Room A")
                                 .merge("zone_id" => "zon_AAAAAAAAAAAA"), [vol_grp])
  end

  def build_zone_group(base_pid, faces, extra_children, name:, seg:)
    zone_group = Sketchup::Group.new(base_pid + 100, Sketchup::Entities.new(faces[1..] + extra_children),
                                     {}, :name => name)
    zrec = {
      "id" => "zon_AAAAAAAAAAAA", "schema_version" => PhComposer::Zones::ZONE_SCHEMA_VERSION,
      "name" => name, "building_segment_id" => "bsg_AAAAAAAAAAAA", "level_id" => "lvl_AAAAAAAAAAAA",
      "ground_depth_mm" => 0.0,
      "choice_evidence" => {
        "source_model_id" => "zmo_AAAAAAAAAAAA",
        "building_segment" => seg.slice(*PhComposer::Zones::Options::SEGMENT_EVIDENCE),
        "level" => { "id" => "lvl_AAAAAAAAAAAA", "schema_version" => 1, "name" => "L1", "colour" => "#225588" }
      },
      "user_data" => {}, "extension_data" => {}
    }
    PhComposer::Zones::ZONE_STORE.write(zone_group, zrec)
    stamp = PhComposer::Zones::Schema.stamp(zrec)
    faces.each { |face| PhComposer::Zones::STAMP_STORE.write(face, stamp) }
    zone_group
  end

  def build_pipe_group(base_pid, ppt_id)
    p0 = Geom::Point3d.new(1 * INCHES, 1 * INCHES, 0)
    p1 = Geom::Point3d.new(1 * INCHES, 1 * INCHES, 3 * INCHES)
    pipe_edge = Sketchup::Edge.new(base_pid + 201, p0, p1)
    PhComposer::Piping::Assignment::STORE.write(
      pipe_edge, "id" => "ppe_AAAAAAAAAAAA", "schema_version" => 1, "pipe_type_id" => ppt_id,
                 "role" => "trunk", "multiplier" => 1, "demand_recirculation" => false, "user_data" => {}
    )
    pipe_grp = Sketchup::Group.new(base_pid + 200, Sketchup::Entities.new([pipe_edge]), {}, :name => "Pipe Group")
    PhComposer::Piping::Group::STORE.write(
      pipe_grp, "id" => "ppg_AAAAAAAAAAAA", "schema_version" => 1,
                "hot_water_system_id" => "hws_AAAAAAAAAAAA", "user_data" => {}
    )
    pipe_grp
  end

  def build_duct_group(base_pid, dct_id)
    p0 = Geom::Point3d.new(2 * INCHES, 1 * INCHES, 1 * INCHES)
    p1 = Geom::Point3d.new(2 * INCHES, 4 * INCHES, 1 * INCHES)
    duct_edge = Sketchup::Edge.new(base_pid + 301, p0, p1)
    PhComposer::Ducting::Assignment::STORE.write(
      duct_edge, "id" => "dce_AAAAAAAAAAAA", "schema_version" => 1, "duct_type_id" => dct_id,
                 "direction" => "outdoor_air", "quantity" => 1, "user_data" => {}
    )
    duct_grp = Sketchup::Group.new(base_pid + 300, Sketchup::Entities.new([duct_edge]), {}, :name => "Duct Group")
    PhComposer::Ducting::Group::STORE.write(
      duct_grp, "id" => "dcg_AAAAAAAAAAAA", "schema_version" => 1,
                "ventilator_id" => "vnt_AAAAAAAAAAAA", "user_data" => {}
    )
    duct_grp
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

  def build_neighbor_shade
    pts = [[-5, 0, 0], [-5, 4, 0], [-5, 4, 3], [-5, 0, 3]].map do |x, y, z|
      Geom::Point3d.new(x * INCHES, y * INCHES, z * INCHES)
    end
    face = Sketchup::Face.new(80_001, {}, :points => pts, :normal => Geom::Vector3d.new(1, 0, 0))
    grp = Sketchup::Group.new(80_000, Sketchup::Entities.new([face]), {}, :name => "Neighbor Shade")
    PhComposer::Shading::Mark::STORE.write(grp, "schema_version" => 1, "user_data" => {}, "extension_data" => {})
    grp
  end

  def seed_two_version_identical_building
    shared = seed_shared_catalog_for_parity
    v1_id = "bvr_111111111111"
    v2_id = "bvr_222222222222"
    v1_group = Sketchup::Group.new(10_000, Sketchup::Entities.new, version_dicts(v1_id, "V1"), :name => "V1")
    v2_group = Sketchup::Group.new(20_000, Sketchup::Entities.new, version_dicts(v2_id, "V2"),
                                   :name => "V2", :locked => true)
    v2_group.hidden = true
    v1_built = build_version_entities(10_000, :shared => shared, :zone_name => "Zone v1",
                                              :shade_name => "V1 Shade", :holder => v1_group)
    v2_built = build_version_entities(20_000, :shared => shared, :zone_name => "Zone v2",
                                              :shade_name => "V2 Shade", :holder => v2_group)
    v1_built.fetch(:entities).each { |entity| v1_group.entities << entity }
    v2_built.fetch(:entities).each { |entity| v2_group.entities << entity }

    @model.entities << v1_group << v2_group << build_neighbor_shade
    write_model_state(v1_id, [v1_id, v2_id])

    shared.merge(:v1_id => v1_id, :v2_id => v2_id, :v1_group => v1_group, :v2_group => v2_group,
                 :v1_zone => v1_built.fetch(:zone), :v1_space => v1_built.fetch(:space),
                 :seg_id => v1_built.fetch(:seg_id))
  end

  def seed_root_building_for_parity
    shared = seed_shared_catalog_for_parity
    root_built = build_version_entities(10_000, :shared => shared, :zone_name => "Parity Zone",
                                                :shade_name => "Root Shade", :holder => @model)
    root_built.fetch(:entities).each do |entity|
      next if entity.persistent_id == 10_400

      @model.entities << entity
    end
    @model.entities << build_neighbor_shade
  end

  def wrap_root_building_into_one_version!(id, name)
    site_shade = @model.entities.to_a.select { |entity| PhComposer::Shading::Mark.marked?(entity) }
    building_entities = @model.entities.to_a - site_shade
    building_entities.each { |entity| @model.entities.delete(entity) }

    ver_group = Sketchup::Group.new(90_000, Sketchup::Entities.new(building_entities), version_dicts(id, name),
                                    :name => name)
    PhComposer::Registry.current.record_kinds.values.select { |kind| kind.home == :version }.each do |kind|
      dict = kind.store.dictionary
      source = @model.attribute_dictionary(dict)
      next unless source

      source.each { |k, v| ver_group.set_attribute(dict, k, v) }
      @model.delete_attribute(dict)
    end
    @model.entities << ver_group
    write_model_state(id, [id])
  end

  # The extraction as text without the drawing and with it at `path`, which the snapshot must not hold.
  def extraction_beside_a_drawing(entities, path)
    extract = -> { JSON.generate(PhComposer::Export::Collection.build(@model, :run_id => "drawing").document) }
    plain = extract.call
    edges = Array.new(3) do |index|
      Sketchup::Edge.new(70_010 + index, Geom::Point3d.new(index, 0, 0), Geom::Point3d.new(index, 1, 0))
    end
    drawing = Sketchup::Group.new(70_000, Sketchup::Entities.new(edges + [Sketchup::Face.new(70_020)]))
    entities << drawing
    @session.host_event(:transaction_committed)
    UI.run_timers
    snapshot = PhComposer::Export::GeometrySnapshot.capture(@model, :revision => 1)
    assert_empty(snapshot.entries.select { |entry| entry.path[0, path.length] == path })
    beside = extract.call
    entities.delete(drawing)
    [plain, beside]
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

  def store(kind_or_id)
    kind_or_id.is_a?(String) ? PhComposer::Registry.current.record_kinds.fetch(kind_or_id).store : kind_or_id.store
  end

  def version_dicts(id, name)
    {
      BV::VERSION_DICTIONARY => {
        "record" => JSON.generate("id" => id, "schema_version" => 1, "name" => name,
                                  "existing" => false, "locked" => false, "copied_from_id" => nil)
      }
    }
  end

  def write_model_state(active_id, order)
    @model.set_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY,
                         JSON.generate("schema_version" => 1, "active_id" => active_id, "order" => order))
  end

  def invoke(name, params)
    PhComposer::API.invoke(
      :context => @context, :name => name, :params => params,
      :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision }
    )
  end
end
