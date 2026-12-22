# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require_relative "../support/construction_export_fixtures"
require_relative "../support/managed_zone_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/window_record_fixtures"

# Building Versions lifecycle operations, Locked enforcement, host events, and Duplicate HBJSON parity.
class BuildingVersionsOperationsTest < PhComposerTestCase
  include ConstructionExportFixtures
  include ManagedZoneFixtures
  include SpaceFixtures
  include WindowRecordFixtures

  BV = PhComposer::BuildingVersions
  Scope = PhComposer::Scope
  INCHES = 1.0 / 0.0254
  UUID_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
  PATH_ID_PATTERN = /\A(?:duct|duct_seg|pipe|pipe_seg|shd|tb)_[0-9a-f]+\z/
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

  def test_list_reports_order_copied_from_name_outside_count_and_visibility_agreement
    fixture = seed_version_fixture(:with_storey => true, :with_pair => false)
    v1_id = fixture.fetch(:v1_id)
    v1_group = fixture.fetch(:v1_group)

    loose_face = Sketchup::Face.new(91_001, {}, :points => box_points(20, 0, 21, 1, 0, 1))
    loose_zone = Sketchup::Group.new(91_000, Sketchup::Entities.new([loose_face]), {}, :name => "Loose Zone")
    PhComposer::Zones::ZONE_STORE.write(loose_zone, fixture.fetch(:zone_record).merge("id" => "zon_LOOSE0000001"))
    @model.entities << loose_zone << build_neighbor_shade

    dup = invoke("ph_composer.building_versions.duplicate", "name" => "Option B")
    assert_equal "completed", dup.fetch("status"), dup.inspect
    v2_id = dup.dig("value", "id")

    assert_equal "completed", invoke("ph_composer.building_versions.rename",
                                     "version_id" => v1_id, "name" => "Renamed Base").fetch("status")

    listed = query_value("ph_composer.building_versions.list")
    assert listed.fetch("versioned")
    assert_equal v2_id, listed.fetch("active_id")
    assert listed.fetch("visibility_agrees")
    assert_equal 1, listed.fetch("outside_count")
    assert_equal [v1_id, v2_id], listed.fetch("versions").map { |row| row.fetch("id") }

    v1_row, v2_row = listed.fetch("versions")
    assert_equal ["Renamed Base", false, true, nil, nil],
                 v1_row.values_at("name", "active", "hidden", "copied_from_id", "copied_from_name")
    assert_equal ["Option B", true, false, v1_id, "Renamed Base"],
                 v2_row.values_at("name", "active", "hidden", "copied_from_id", "copied_from_name")

    v1_group.hidden = false
    assert_equal false, query_value("ph_composer.building_versions.list").fetch("visibility_agrees")
  end

  def test_duplicate_preserves_ids_nested_storeys_pairs_and_canonical_hbjson_through_undo_redo
    fixture = seed_version_fixture(:with_storey => true, :with_pair => true)
    v1_id = fixture.fetch(:v1_id)
    v1_group = fixture.fetch(:v1_group)

    # Preview and invoke agree when duplicating from an open edit context inside the source version.
    PhComposer::EditContext.enter(@model, [v1_group, fixture.fetch(:storey), fixture.fetch(:zone_a)])
    preview = PhComposer::API.preview(:context => @context, :name => "ph_composer.building_versions.duplicate",
                                      :params => { "name" => "Option B" })
    assert_equal "completed", preview.fetch("status"), preview.inspect

    dup = PhComposer::API.invoke(
      :context => @context, :name => "ph_composer.building_versions.duplicate",
      :params => { "name" => "Option B" },
      :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision,
                    "proposal_digest" => preview.fetch("proposal_digest") }
    )
    assert_equal "completed", dup.fetch("status"), dup.inspect
    v2_id = dup.dig("value", "id")
    assert_equal [], PhComposer::EditContext.current(@model)

    assert_copy_isolated(v1_id, v2_id)
    assert_surface_pairs_scoped(v1_id, v2_id)
    assert_hbjson_matches(v1_id, v2_id)

    # One native Undo removes the copy and restores V1 visibility and active mark; Redo brings V2 back.
    @model.undo
    @session.host_event(:transaction_undone)
    assert_equal v1_id, BV.state(@model).fetch("active_id")
    restored = BV.index(@model)
    assert_equal 1, restored.length
    refute restored.first.entity.hidden?
    refute restored.first.entity.locked?

    @model.redo
    @session.host_event(:transaction_redone)
    assert_equal v2_id, BV.state(@model).fetch("active_id")
    assert_equal 2, BV.index(@model).length
  end

  def test_duplicate_copies_locked_version_into_unlocked_non_existing_copy_and_refuses_bad_names
    fixture = seed_version_fixture(:with_storey => false, :with_pair => false)
    v1_id = fixture.fetch(:v1_id)

    assert_equal "completed", invoke("ph_composer.building_versions.set_existing",
                                     "version_id" => v1_id, "existing" => true).fetch("status")
    assert_equal "completed", invoke("ph_composer.building_versions.set_locked",
                                     "version_id" => v1_id, "locked" => true).fetch("status")

    blank = invoke("ph_composer.building_versions.duplicate", "name" => "   ")
    assert_equal %w[refused validation.failed], blank.values_at("status", "code")

    same_name = invoke("ph_composer.building_versions.duplicate", "name" => "  v1  ")
    assert_equal %w[refused building_version.duplicate_name], same_name.values_at("status", "code")

    dup = invoke("ph_composer.building_versions.duplicate", "name" => "Option A", "source_id" => v1_id)
    assert_equal "completed", dup.fetch("status"), dup.inspect
    rows = query_value("ph_composer.building_versions.list").fetch("versions")
    assert_equal [true, true, false], rows.first.values_at("existing", "locked", "active")
    assert_equal [false, false, true], rows.last.values_at("existing", "locked", "active")
  end

  def test_switch_rename_reorder_and_set_existing
    fixture = seed_version_fixture(:with_storey => false, :with_pair => false)
    v1_id = fixture.fetch(:v1_id)
    v1_group = fixture.fetch(:v1_group)

    v2_id = invoke("ph_composer.building_versions.duplicate", "name" => "V2").dig("value", "id")
    v3_id = invoke("ph_composer.building_versions.duplicate", "name" => "V3").dig("value", "id")

    # Lock V1 and confirm Switch to V1 keeps V1 locked in SketchUp while making it active.
    assert_equal "completed", invoke("ph_composer.building_versions.set_locked",
                                     "version_id" => v1_id, "locked" => true).fetch("status")
    PhComposer::EditContext.enter(@model, [BV.index(@model).find { |e| e.id == v3_id }.entity])
    switched = invoke("ph_composer.building_versions.switch", "version_id" => v1_id)
    assert_equal "completed", switched.fetch("status"), switched.inspect
    assert_equal [], PhComposer::EditContext.current(@model)
    assert_equal v1_id, BV.state(@model).fetch("active_id")
    refute v1_group.hidden?
    assert v1_group.locked?

    # Locked version stays renamable and reorderable, and maintains single Existing invariant.
    assert_equal "completed", invoke("ph_composer.building_versions.rename",
                                     "version_id" => v1_id, "name" => "Existing Locked").fetch("status")
    assert_equal "Existing Locked", v1_group.name
    assert_equal "completed", invoke("ph_composer.building_versions.reorder",
                                     "order" => [v3_id, v1_id, v2_id]).fetch("status")
    assert_equal [v3_id, v1_id, v2_id], version_ids_in_order
    assert_equal %w[refused params.invalid],
                 invoke("ph_composer.building_versions.reorder",
                        "order" => [v3_id, v1_id]).values_at("status", "code")

    assert_equal "completed", invoke("ph_composer.building_versions.set_existing",
                                     "version_id" => v1_id, "existing" => true).fetch("status")
    assert_equal "completed", invoke("ph_composer.building_versions.set_existing",
                                     "version_id" => v2_id, "existing" => true).fetch("status")
    versions = query_value("ph_composer.building_versions.list").fetch("versions")
    existing = versions.select { |row| row["existing"] }.map { |row| row.fetch("id") }
    assert_equal [v2_id], existing
  end

  def test_delete_refuses_last_and_locked_and_activates_next_through_undo
    fixture = seed_version_fixture(:with_storey => false, :with_pair => false)
    v1_id = fixture.fetch(:v1_id)

    del_last = invoke("ph_composer.building_versions.delete", "version_id" => v1_id)
    assert_equal %w[refused building_version.last_version], del_last.values_at("status", "code")

    v2_id = invoke("ph_composer.building_versions.duplicate", "name" => "V2").dig("value", "id")
    v3_id = invoke("ph_composer.building_versions.duplicate", "name" => "V3").dig("value", "id")
    assert_equal "completed", invoke("ph_composer.building_versions.reorder",
                                     "order" => [v3_id, v1_id, v2_id]).fetch("status")
    assert_equal "completed", invoke("ph_composer.building_versions.set_locked",
                                     "version_id" => v1_id, "locked" => true).fetch("status")

    del_locked = invoke("ph_composer.building_versions.delete", "version_id" => v1_id)
    assert_equal %w[refused target.locked], del_locked.values_at("status", "code")

    assert_equal "completed", invoke("ph_composer.building_versions.switch", "version_id" => v2_id).fetch("status")
    del_v2 = invoke("ph_composer.building_versions.delete", "version_id" => v2_id)
    assert_equal "completed", del_v2.fetch("status"), del_v2.inspect
    assert_equal [v3_id, v1_id], version_ids_in_order
    assert_equal v1_id, del_v2.dig("value", "active_id")

    @model.undo
    @session.host_event(:transaction_undone)
    assert_equal v2_id, BV.state(@model).fetch("active_id")
    assert_equal [v3_id, v1_id, v2_id], BV.state(@model).fetch("order")
  end

  def test_locked_active_version_refuses_writes_across_entities_and_version_records
    fixture = seed_version_fixture(:with_storey => false, :with_pair => false)
    v1_id = fixture.fetch(:v1_id)
    v1_group = fixture.fetch(:v1_group)
    zone = fixture.fetch(:zone_a)
    site_shade = build_neighbor_shade
    @model.entities << site_shade

    dup = invoke("ph_composer.building_versions.duplicate", "name" => "V2").dig("value", "id")
    assert_equal "completed", invoke("ph_composer.building_versions.switch", "version_id" => v1_id).fetch("status")

    PhComposer::EditContext.enter(@model, [v1_group, zone])
    locked_res = invoke("ph_composer.building_versions.set_locked", "version_id" => v1_id, "locked" => true)
    assert_equal "completed", locked_res.fetch("status"), locked_res.inspect
    assert_equal [], PhComposer::EditContext.current(@model)
    assert v1_group.locked?

    assert_locked_zone_and_records_refused(fixture)
    assert_locked_occurrences_refused(v1_group, site_shade)

    # Unlocking V1 re-enables edits, and file-wide Window Type updates stay unlocked throughout.
    assert_equal "completed", invoke("ph_composer.building_versions.set_locked",
                                     "version_id" => v1_id, "locked" => false).fetch("status")
    wnt_res = invoke("ph_composer.windows.types.update",
                     "id" => fixture.fetch(:wnt_id), "values" => { "rows_m" => [1.3] },
                     "expected_values" => { "rows_m" => fixture.fetch(:wnt_record).fetch("rows_m") })
    assert_equal "completed", wnt_res.fetch("status")
    refute_nil dup
  end

  def test_host_observers_publish_model_exploded_and_scene_changed_events
    events = []
    PhComposer::Sessions.on_host_event(:model_exploded) { |session| events << [:exploded, session.id] }
    PhComposer::Sessions.on_host_event(:scene_changed) { |_session, from, to| events << [:scene, from&.name, to&.name] }

    grp = Sketchup::Group.new(95_000, Sketchup::Entities.new([Sketchup::Face.new(95_001)]))
    @model.entities << grp
    grp.explode
    assert_equal [[:exploded, @session.id]], events

    events.clear
    s1 = @model.pages.add("Scene 1")
    s2 = @model.pages.add("Scene 2")
    Sketchup::Pages.fire_frame_change(s1, s2, 0.5)
    assert_empty events

    @model.pages.selected_page = s2
    assert_equal [[:scene, nil, "Scene 2"]], events
    Sketchup::Pages.fire_frame_change(s1, s2, 1.0)
    assert_equal [[:scene, nil, "Scene 2"], [:scene, "Scene 1", "Scene 2"]], events
  end

  private

  def version_ids_in_order
    query_value("ph_composer.building_versions.list").fetch("versions").map { |row| row.fetch("id") }
  end

  def assert_copy_isolated(v1_id, v2_id)
    entries = BV.index(@model)
    v1_entry = entries.find { |entry| entry.id == v1_id }
    v2_entry = entries.find { |entry| entry.id == v2_id }
    assert v1_entry.entity.hidden? && v1_entry.entity.locked?
    refute v2_entry.entity.hidden?
    refute v2_entry.entity.locked?

    v2_scope = Scope.active(@model)
    assert_equal 2, PhComposer::Zones::Occurrences.zones(v2_scope).length
    v2_units = PhComposer::Windows::Units::Occurrences.all(v2_scope)
    assert_equal 1, v2_units.length
    assert v2_units.first.entity.glued_to.is_a?(Sketchup::Face)
    assert_equal 1, PhComposer::Spaces::Occurrences.scan(v2_scope).volumes.length
    assert PhComposer::Spaces::Occurrences.scan(v2_scope).volumes.first.entity.locked?
  end

  def assert_surface_pairs_scoped(v1_id, v2_id)
    entries = BV.index(@model)
    v1_root = entries.find { |entry| entry.id == v1_id }.path.first
    v2_root = entries.find { |entry| entry.id == v2_id }.path.first
    v2_scope = Scope.active(@model)
    v1_scope = Scope.version(@model, v1_id)

    v2_pairs = collect_surface_pairs(v2_scope)
    assert_equal 2, v2_pairs.length
    v2_pairs.each do |zone, rec|
      %w[self counterpart].each do |side|
        endpoint = rec.dig("adjacency", side)
        assert_equal v2_root, endpoint.fetch("zone_path").first
        refute_nil PhComposer::Zones::Occurrences.resolve_face(v2_scope, endpoint, :mutable => true)
      end
      refute_nil PhComposer::Zones::Occurrences.resolve_zone(v2_scope, zone.reference, :mutable => true)
    end
    v1_pairs = collect_surface_pairs(v1_scope)
    assert_equal 2, v1_pairs.length
    v1_pairs.each do |_zone, rec|
      assert_equal v1_root, rec.dig("adjacency", "self", "zone_path").first
      assert_equal v1_root, rec.dig("adjacency", "counterpart", "zone_path").first
    end
  end

  def collect_surface_pairs(scope)
    PhComposer::Zones::Occurrences.zones(scope).flat_map do |zone|
      PhComposer::Zones::Occurrences.faces(zone).filter_map do |face|
        rec = PhComposer::Zones::Faces::FACE_STORE.read(face.entity)
        [zone, rec] if rec&.fetch("boundary_condition", nil) == "Surface"
      end
    end
  end

  def assert_hbjson_matches(v1_id, _v2_id)
    v1_doc = PhComposer::Export::Collection.build(Scope.version(@model, v1_id), :run_id => "bv-dup-v1")
    v2_doc = PhComposer::Export::Collection.build(Scope.active(@model), :run_id => "bv-dup-v2")
    assert_empty v1_doc.findings.select { |row| row["blocks_export"] }
    assert_empty v2_doc.findings.select { |row| row["blocks_export"] }
    v1_hbjson = JSON.parse(translate_hbjson(v1_doc.document).dig("canonical_model", "hbjson"))
    v2_hbjson = JSON.parse(translate_hbjson(v2_doc.document).dig("canonical_model", "hbjson"))
    assert_equal canonicalize_hbjson(v1_hbjson), canonicalize_hbjson(v2_hbjson)
  end

  def assert_locked_zone_and_records_refused(fixture)
    v1_group = fixture.fetch(:v1_group)
    zone = fixture.fetch(:zone_a)
    zone_rec = PhComposer::Zones::ZONE_STORE.read(zone)
    zone_vals = zone_rec.slice("name", "building_segment_id", "level_id", "ground_depth_mm")
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.zones.update",
                        "reference" => { "zone_id" => zone_rec.fetch("id"),
                                         "zone_path" => [v1_group.persistent_id, zone.persistent_id] },
                        "values" => zone_vals.merge("name" => "Edited"),
                        "expected_values" => zone_vals).values_at("status", "code")

    face = zone.entities.to_a.grep(Sketchup::Face).first
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.zones.faces.classify",
                        "faces" => [{ "zone_id" => zone_rec.fetch("id"),
                                      "zone_path" => [v1_group.persistent_id, zone.persistent_id],
                                      "entity_path" => [face.persistent_id],
                                      "entity_id" => PhComposer::Zones::Faces::FACE_STORE.read(face).fetch("id") }],
                        "intent" => { "face_type" => { "mode" => "set", "value" => "Wall" } },
                        "expected_values" => {}).values_at("status", "code")

    assert_locked_version_records_refused(fixture.fetch(:seg_id))
  end

  def assert_locked_version_records_refused(seg_id)
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.mechanical.ventilators.create",
                        "values" => { "name" => "Blocked ERV" }).values_at("status", "code")
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.programs.dwellings.create",
                        "values" => { "name" => "Blocked Dwelling" }).values_at("status", "code")
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.zones.faces.attached_zone.save",
                        "values" => { "name" => "Garage", "kind" => "garage",
                                      "temperature_reduction_factor" => 0.5 }).values_at("status", "code")
    segs = query_value("ph_composer.zones.options.all").fetch("building_segments")
    seg_opts = segs.map do |row|
      { "id" => row.fetch("id"), "name" => row.dig("values", "name"), "colour" => row.dig("values", "colour") }
    end
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.zones.options.manage",
                        "collection" => "building_segment",
                        "options" => seg_opts + [{ "id" => "new:1", "name" => "Seg2", "colour" => "#112233" }],
                        "expected_options" => seg_opts, "default_segment_id" => seg_id,
                        "expected_default_segment_id" => seg_id, "replacements" => {}).values_at("status", "code")
  end

  def assert_locked_occurrences_refused(v1_group, site_shade)
    v1_space = PhComposer::Spaces::Occurrences.scan(Scope.active(@model)).spaces.first
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.spaces.update",
                        "reference" => v1_space.reference, "values" => { "name" => "Blocked Room" },
                        "expected_values" => { "name" => v1_space.record.fetch("name") }).values_at("status", "code")

    v1_unit = PhComposer::Windows::Units::Occurrences.all(Scope.active(@model)).first
    unit_res = invoke("ph_composer.windows.units.rename",
                      "unit" => v1_unit.reference, "name" => "W-Blocked",
                      "expected_name" => v1_unit.entity.name.to_s)
    assert_equal %w[refused target.locked], unit_res.values_at("status", "code")

    assert_locked_line_groups_refused
    v1_shade = v1_group.entities.to_a.find { |entity| entity.name == "V1 Shade" }
    shade_res = invoke("ph_composer.shading.clear",
                       "targets" => [{ "entity_path" => [v1_group.persistent_id, v1_shade.persistent_id] }])
    assert_equal %w[refused target.locked], shade_res.values_at("status", "code")
    site_res = invoke("ph_composer.shading.clear", "targets" => [{ "entity_path" => [site_shade.persistent_id] }])
    assert_equal "completed", site_res.fetch("status")
  end

  def assert_locked_line_groups_refused
    v1_pipe = PhComposer::LineGroups::GroupTarget.entries(PhComposer::Piping::LINE_GROUP, Scope.active(@model)).first
    pipe_res = invoke("ph_composer.piping.groups.unlink",
                      "targets" => [{ "reference" => { "group_id" => v1_pipe.record.fetch("id"),
                                                       "group_path" => v1_pipe.key },
                                      "expected_values" => {
                                        "hot_water_system_id" => v1_pipe.record.fetch("hot_water_system_id")
                                      } }])
    assert_equal %w[refused target.locked], pipe_res.values_at("status", "code")

    v1_duct = PhComposer::LineGroups::GroupTarget.entries(PhComposer::Ducting::LINE_GROUP, Scope.active(@model)).first
    duct_res = invoke("ph_composer.ducting.groups.unlink",
                      "targets" => [{ "reference" => { "group_id" => v1_duct.record.fetch("id"),
                                                       "group_path" => v1_duct.key },
                                      "expected_values" => {
                                        "ventilator_id" => v1_duct.record.fetch("ventilator_id")
                                      } }])
    assert_equal %w[refused target.locked], duct_res.values_at("status", "code")
  end

  def seed_version_fixture(with_storey:, with_pair:)
    shared = seed_shared_catalog_for_parity
    v1_id = "bvr_111111111111"
    v1_group = Sketchup::Group.new(10_000, Sketchup::Entities.new, version_dicts(v1_id, "V1"), :name => "V1")
    seg = seed_version_records(v1_group, shared)

    faces_a = build_box_faces(10_000, shared.fetch(:asm_id), :x_range => [0, 5])
    win_inst = build_window_instance(10_000, faces_a[4], shared)
    tb_edge = build_tb_edge(10_000, shared.fetch(:tbt_id))
    space_floor = Sketchup::Face.new(10_041, {}, :points => box_points(0.5, 0.5, 4.5, 3.5, 0.1, 0.1),
                                                 :normal => Geom::Vector3d.new(0, 0, 1))
    spc_grp = build_space_group(10_000, space_floor, "zon_AAAAAAAAAAAA", "101", "Room A")
    container = build_version_container(v1_group, with_storey, with_pair, faces_a, [win_inst, tb_edge],
                                        spc_grp, seg, shared)
    @model.entities << v1_group
    BV.write_state(@model, :active_id => v1_id, :order => [v1_id])
    solve_pair_if_requested(container) if with_pair

    shared.merge(:v1_id => v1_id, :v1_group => v1_group, :storey => container[:storey], :zone_a => container[:zone_a],
                 :zone_record => PhComposer::Zones::ZONE_STORE.read(container[:zone_a]), :seg_id => seg.fetch("id"))
  end

  def build_version_container(v1_group, with_storey, with_pair, faces_a, extra, spc_grp, seg, shared)
    zone_a = build_zone_group(10_000, faces_a, extra, :id => "zon_AAAAAAAAAAAA", :name => "Zone A", :seg => seg)
    children = [zone_a, spc_grp]
    zone_b = nil
    if with_pair
      faces_b = build_box_faces(11_000, shared.fetch(:asm_id), :x_range => [5, 10], :fac_prefix => "fac_B")
      zone_b = build_zone_group(11_000, faces_b, [], :id => "zon_BBBBBBBBBBBB", :name => "Zone B", :seg => seg)
      children << zone_b
    end
    storey = with_storey ? Sketchup::Group.new(10_500, Sketchup::Entities.new(children), {}, :name => "Level 1") : nil
    top = storey ? [storey] : children
    (top + [build_pipe_group(10_000, shared.fetch(:ppt_id)), build_duct_group(10_000, shared.fetch(:dct_id)),
            build_shade_group(10_400, "V1 Shade", -2.0, -1.0)]).each { |entity| v1_group.entities << entity }
    { :v1_group => v1_group, :storey => storey, :zone_a => zone_a, :zone_b => zone_b }
  end

  def solve_pair_if_requested(container)
    prefix = [container[:v1_group].persistent_id]
    prefix << container[:storey].persistent_id if container[:storey]
    solve = invoke("ph_composer.zones.solve_adjacency",
                   "zones" => [{ "zone_id" => "zon_AAAAAAAAAAAA",
                                 "zone_path" => prefix + [container[:zone_a].persistent_id] },
                               { "zone_id" => "zon_BBBBBBBBBBBB",
                                 "zone_path" => prefix + [container[:zone_b].persistent_id] }])
    assert_equal "completed", solve.fetch("status"), solve.inspect
    refute_empty solve.dig("value", "pair_ids")
  end

  def box_points(x0, y0, x1, y1, z0, _z1)
    [[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0]].map do |x, y, z|
      Geom::Point3d.new(x * INCHES, y * INCHES, z * INCHES)
    end
  end

  def query_value(name, params = {})
    res = PhComposer::API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", res["status"], "#{name}: #{res.inspect}"
    res.fetch("value")
  end

  def seed_shared_catalog_for_parity
    asm_id = seed_export_construction
    PhComposer::ThermalBridges::Type::KIND.store.write(
      @model, "id" => "tbt_PARITY000001", "schema_version" => 1, "name" => "TB Parity", "notes" => "",
              "datasheet_links" => [], "source" => { "kind" => "manual" }, "psi_w_mk" => 0.05, "group" => "15-Ambient"
    )
    pipe_defaults = PhComposer::Piping::PipeType.defaults("name" => "Pipe Parity")
    PhComposer::Piping::PipeType::KIND.store.write(@model, pipe_defaults.merge("id" => "ppt_PARITY000001",
                                                                               "schema_version" => 1))
    duct_defaults = PhComposer::Ducting::DuctType.defaults("name" => "Duct Parity")
    PhComposer::Ducting::DuctType::KIND.store.write(@model, duct_defaults.merge("id" => "dct_PARITY000001",
                                                                                "schema_version" => 1))
    hpo_id = invoke("ph_composer.mechanical.heat_pumps.outdoor_equipment.create",
                    "values" => { "name" => "ODU Parity", "heating_cap_17f_kw" => 6.4, "heating_cap_47f_kw" => 7.3,
                                  "cop_17f" => 2.4, "cop_47f" => 3.9, "cooling_rating_mode" => "eer_seer",
                                  "cooling_cap_95f_kw" => 6.4, "eer" => 12.5, "seer" => 20.0 }).dig("value", "id")
    wnt_record, defn = seed_window_type_and_products
    { :asm_id => asm_id, :tbt_id => "tbt_PARITY000001", :ppt_id => "ppt_PARITY000001", :dct_id => "dct_PARITY000001",
      :hpo_id => hpo_id, :wnt_id => wnt_record.fetch("id"), :wnt_record => wnt_record, :wnt_defn => defn }
  end

  def seed_window_type_and_products
    PhComposer::Windows::Products::KINDS.fetch("frames").store.write(
      @model, "id" => "frm_AAAAAAAAAAAA", "schema_version" => 1, "name" => "Frame", "width_m" => 0.1,
              "uf_w_m2k" => 1.0, "psi_g_w_mk" => 0.03
    )
    PhComposer::Windows::Products::KINDS.fetch("glazings").store.write(
      @model, "id" => "glz_AAAAAAAAAAAA", "schema_version" => 1, "name" => "Glazing", "ug_w_m2k" => 0.6,
              "g_value" => 0.5
    )
    PhComposer::Windows::Products::KINDS.fetch("psi_install_types").store.write(
      @model, "id" => "psi_AAAAAAAAAAAA", "schema_version" => 1, "name" => "Standard", "psi_w_mk" => 0.04
    )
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

  def build_box_faces(base_pid, asm_id, x_range:, fac_prefix: "fac_0")
    x0, x1 = x_range.map { |val| val * INCHES }
    y0, y1, z0, z1 = [0, 4, 0, 3].map { |val| val * INCHES }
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
        face, "id" => "#{fac_prefix}#{(idx + 1).to_s.rjust(12 - (fac_prefix.length - 4), '0')}",
              "schema_version" => 1, "face_type" => ft, "boundary_condition" => bc, "assembly_id" => asm_id,
              "user_data" => {}, "extension_data" => {}
      )
      face
    end
  end

  def build_window_instance(base_pid, south_face, shared)
    capture = PhComposer::FaceCapture.call(south_face, Geom::Transformation.new)
    plane = PhComposer::Windows::Placement::Plane.new(capture)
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

  def build_space_group(base_pid, floor_face, zone_id, number, name)
    PhComposer::Spaces::FLOOR_SEGMENT_STORE.write(floor_face, segment_record("A"))
    vol_grp = volume_group(base_pid + 42, volume_record("A"), [floor_face])
    space_group(base_pid + 43, space_record("A", :number => number, :name => name).merge("zone_id" => zone_id),
                [vol_grp])
  end

  def build_zone_group(base_pid, faces, extra_children, id:, name:, seg:)
    zone_group = Sketchup::Group.new(base_pid + 100, Sketchup::Entities.new(faces + extra_children), {}, :name => name)
    zrec = {
      "id" => id, "schema_version" => PhComposer::Zones::ZONE_SCHEMA_VERSION, "name" => name,
      "building_segment_id" => "bsg_AAAAAAAAAAAA", "level_id" => "lvl_AAAAAAAAAAAA", "ground_depth_mm" => 0.0,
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
    pipe_edge = Sketchup::Edge.new(base_pid + 201, Geom::Point3d.new(1 * INCHES, 1 * INCHES, 0),
                                   Geom::Point3d.new(1 * INCHES, 1 * INCHES, 3 * INCHES))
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
    duct_edge = Sketchup::Edge.new(base_pid + 301, Geom::Point3d.new(2 * INCHES, 1 * INCHES, 1 * INCHES),
                                   Geom::Point3d.new(2 * INCHES, 4 * INCHES, 1 * INCHES))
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

  def translate_hbjson(document)
    repo_root = File.expand_path("../..", __dir__)
    env = { "PYTHONPATH" => File.join(repo_root, "src", "ph_composer", "python") }
    stdout, stderr, status = Open3.capture3(env, "uv", "run", "python", "-c", PYTHON_EXPORT,
                                            :stdin_data => JSON.generate(document), :chdir => repo_root)
    assert status.success?, "Python export failed (#{status}):\n#{stderr}"
    JSON.parse(stdout)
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
    { BV::VERSION_DICTIONARY => { "record" => JSON.generate("id" => id, "schema_version" => 1, "name" => name,
                                                            "existing" => false, "locked" => false,
                                                            "copied_from_id" => nil) } }
  end

  def invoke(name, params)
    PhComposer::API.invoke(
      :context => @context, :name => name, :params => params,
      :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision }
    )
  end
end
