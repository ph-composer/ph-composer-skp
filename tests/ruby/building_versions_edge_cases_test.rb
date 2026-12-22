# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/construction_export_fixtures"
require_relative "../support/managed_zone_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/window_record_fixtures"

# Regression coverage for PR 1 review findings: mixed shading, locked ancestors, file-wide assembly
# usage, shared paired storage, metadata/extension copying, delete/existing guards, MutationScope fault
# detection, user_only agent boundary, background-model navigation, outside counts, and hidden wrappers.
class BuildingVersionsEdgeCasesTest < PhComposerTestCase
  include ConstructionExportFixtures
  include ManagedZoneFixtures
  include SpaceFixtures
  include WindowRecordFixtures

  BV = PhComposer::BuildingVersions
  INCHES = 1.0 / 0.0254

  def setup
    super
    PhComposer.compose
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = PhComposer::API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_mixed_shading_clear_and_selection_leave_out_locked_version_target
    fixture = seed_base_fixture
    v1_group = fixture.fetch(:v1_group)
    v1_shade = fixture.fetch(:v1_shade)
    site_shade = build_shade_group(80_000, "Site Shade", -5.0, -4.0)
    @model.entities << site_shade

    assert_equal "completed", invoke("ph_composer.building_versions.set_locked",
                                     "version_id" => fixture.fetch(:v1_id), "locked" => true).fetch("status")

    @model.selection.add(v1_group)
    @model.selection.add(site_shade)
    selection = query_value("ph_composer.shading.selection")
    rows = selection.fetch("entities").to_h { |row| [row.dig("reference", "entity_path"), row] }
    assert_equal "left_out", rows.fetch([v1_group.persistent_id]).dig("assign", "outcome")
    assert_equal "target.locked", rows.fetch([v1_group.persistent_id]).dig("clear", "code")
    assert_equal "unchanged", rows.fetch([site_shade.persistent_id]).dig("assign", "outcome")
    assert_equal "cleared", rows.fetch([site_shade.persistent_id]).dig("clear", "outcome")

    mixed = invoke("ph_composer.shading.clear",
                   "targets" => [{ "entity_path" => [v1_group.persistent_id, v1_shade.persistent_id] },
                                 { "entity_path" => [site_shade.persistent_id] }])
    assert_equal "completed", mixed.fetch("status"), mixed.inspect
    assert_equal [{ "entity_path" => [site_shade.persistent_id] }], mixed.dig("value", "cleared")
    assert_equal "target.locked", mixed.dig("value", "left_out").first.fetch("code")
  end

  def test_locked_plain_wrapper_blocks_version_record_writes_and_keeps_assembly_usage
    fixture = seed_base_fixture
    wrapper = Sketchup::Group.new(10_900, Sketchup::Entities.new([fixture.fetch(:v1_group)]), {},
                                  :name => "Wrapper", :locked => true)
    @model.entities.erase_entities(fixture.fetch(:v1_group))
    @model.entities << wrapper

    create_vent = invoke("ph_composer.mechanical.ventilators.create", "values" => { "name" => "Blocked" })
    assert_equal %w[refused target.locked], create_vent.values_at("status", "code")
  end

  def test_locked_inactive_version_stays_counted_in_file_wide_assembly_usage
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v2_id = invoke("ph_composer.building_versions.duplicate", "name" => "V2").dig("value", "id")
    assert_equal "completed", invoke("ph_composer.building_versions.set_locked",
                                     "version_id" => v1_id, "locked" => true).fetch("status")
    refute_nil v2_id

    full = query_value("ph_composer.zones.faces.assembly_usage")
    paged = query_value("ph_composer.zones.faces.assembly_usage.list")
    assert_nil full["incomplete_versions"]
    asm_id = fixture.fetch(:asm_id)
    assert_equal 12, full.fetch("assemblies").find { |r| r["assembly_id"] == asm_id }.fetch("face_count")
    assert_equal 12, paged.fetch("assemblies").find { |r| r["assembly_id"] == asm_id }.fetch("face_count")
  end

  def test_duplicate_refuses_paired_zones_in_component_without_mutating_source
    fixture = seed_base_fixture(:with_pair => true)
    v1_group = fixture.fetch(:v1_group)
    zones = fixture.fetch(:zones)
    zones.each { |zone| v1_group.entities.erase_entities(zone) }

    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new(zones), :name => "PairedZones")
    comp_inst = Sketchup::ComponentInstance.new(99_000, comp_def, {})
    v1_group.entities << comp_inst
    assert_equal "completed", invoke("ph_composer.building_versions.set_locked",
                                     "version_id" => fixture.fetch(:v1_id), "locked" => true).fetch("status")
    before = zones.first.entities.to_a.grep(Sketchup::Face).map { |f| PhComposer::Zones::Faces::FACE_STORE.read(f) }

    dup = invoke("ph_composer.building_versions.duplicate", "name" => "Copy From Comp")
    assert_equal %w[refused target.shared_definition], dup.values_at("status", "code")
    after = zones.first.entities.to_a.grep(Sketchup::Face).map { |f| PhComposer::Zones::Faces::FACE_STORE.read(f) }
    assert_equal before, after
  end

  def test_duplicate_copies_version_user_data_and_extension_data_and_refuses_unknown
    ext = PhComposer::Records::Extension.new(:namespace => "test.bv.meta", :schema_version => 1,
                                             :export_relevance => "local_only")
    feature = Module.new do
      define_singleton_method(:install) do |registry|
        registry.feature("test.bv", :contract_version => 1).extension(ext)
      end
    end
    PhComposer::Registry.install([feature])

    fixture = seed_base_fixture
    v1_group = fixture.fetch(:v1_group)
    record = BV::VERSION_STORE.read(v1_group)
    envelope = ext.envelope("note" => "kept")
    BV.write_record(v1_group, record.merge("user_data" => { "client" => "B" },
                                           "extension_data" => { "test.bv.meta" => envelope }))

    dup = invoke("ph_composer.building_versions.duplicate", "name" => "With Meta")
    assert_equal "completed", dup.fetch("status"), dup.inspect
    v2_entry = BV.index(@model).find { |entry| entry.id == dup.dig("value", "id") }
    assert_equal({ "client" => "B" }, v2_entry.record.fetch("user_data"))
    assert_equal envelope, v2_entry.record.dig("extension_data", "test.bv.meta")

    BV.write_record(v2_entry.entity, v2_entry.record.merge("extension_data" => {
      "unknown.ext" => { "schema_version" => 1, "payload" => { "x" => 1 }, "references" => [],
                         "export_relevance" => "required" }
    }))
    bad_dup = invoke("ph_composer.building_versions.duplicate", "name" => "Bad Ext")
    assert_equal %w[refused copy.rule_missing], bad_dup.values_at("status", "code")
  end

  def test_delete_and_set_existing_guard_against_component_and_unreadable_entries
    fixture = seed_base_fixture
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "ExistingComp")
    comp_ver = Sketchup::ComponentInstance.new(20_000, comp_def, version_dicts("bvr_COMP00000001", "Comp", true))
    bad_ver = Sketchup::Group.new(30_000, Sketchup::Entities.new, { BV::VERSION_DICTIONARY => { "record" => "{" } },
                                  :name => "Bad")
    @model.entities << comp_ver << bad_ver

    del = invoke("ph_composer.building_versions.delete", "version_id" => fixture.fetch(:v1_id))
    assert_equal %w[refused building_version.last_version], del.values_at("status", "code")

    dup = invoke("ph_composer.building_versions.duplicate", "name" => "V2")
    assert_equal "completed", dup.fetch("status"), dup.inspect
    set_ex = invoke("ph_composer.building_versions.set_existing",
                    "version_id" => dup.dig("value", "id"), "existing" => true)
    assert_equal %w[refused target.wrong_kind], set_ex.values_at("status", "code")
  end

  def test_rollback_fault_on_switch_detects_retained_model_state_and_visibility
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    invoke("ph_composer.building_versions.duplicate", "name" => "V2")

    @model.define_singleton_method(:commit_operation) { false }
    @model.define_singleton_method(:abort_operation) { false }
    outcome = invoke("ph_composer.building_versions.switch", "version_id" => v1_id)
    assert_equal "unknown", outcome.fetch("effect")
  end

  def test_mutation_scope_parent_paths_detects_unrolled_back_delete
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    invoke("ph_composer.building_versions.duplicate", "name" => "V2")

    @model.define_singleton_method(:commit_operation) { false }
    @model.define_singleton_method(:abort_operation) { false }
    del_outcome = invoke("ph_composer.building_versions.delete", "version_id" => v1_id)
    assert_equal %w[failed operation.rollback_unverified unknown],
                 del_outcome.values_at("status", "code", "effect")
  end

  def test_mutation_scope_parent_paths_detects_unrolled_back_loose_erasure
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v2_id = invoke("ph_composer.building_versions.duplicate", "name" => "V2").fetch("value").fetch("id")

    invoke("ph_composer.building_versions.switch", "version_id" => v1_id)
    @model.start_operation("Explode V1", true)
    BV.index(@model).find { |entry| entry.id == v1_id }.entity.explode
    @model.commit_operation

    orig_erase = BV::Steps.method(:erase_loose_children!)
    BV::Steps.define_singleton_method(:erase_loose_children!) do |model, parent_path, child_ids, label|
      orig_erase.call(model, parent_path, child_ids, label)
      raise "injected loose erasure fault"
    end

    begin
      control = invoke("ph_composer.building_versions.switch",
                       "version_id" => v2_id, "loose_action" => "delete")
      assert_equal "rolled_back", control.fetch("effect"), control.inspect

      @model.define_singleton_method(:abort_operation) { true }
      partial = invoke("ph_composer.building_versions.switch",
                       "version_id" => v2_id, "loose_action" => "delete")
      assert_equal %w[failed operation.rollback_unverified unknown],
                   partial.values_at("status", "code", "effect")
    ensure
      BV::Steps.define_singleton_method(:erase_loose_children!, orig_erase)
    end
  end

  def test_adopt_outside_rollback_detects_nested_wrapper_erasure
    fixture = seed_base_fixture
    zone_rec = PhComposer::Zones::ZONE_STORE.read(fixture.fetch(:zone_a))
    z_out = build_plain_zone(91_000, "zon_OUT000000001", fixture.fetch(:asm_id), zone_rec)
    loose_shade = build_shade_group(93_500, "Loose Wrapper Shade", -3.0, -2.0)
    mixed_wrapper = Sketchup::Group.new(93_000, Sketchup::Entities.new([z_out, loose_shade]), {}, :name => "Mixed")
    @model.entities << mixed_wrapper

    orig_abort = @model.method(:abort_operation)
    wrapper_pid = mixed_wrapper.persistent_id
    zone_pid = z_out.persistent_id
    model = @model
    @model.define_singleton_method(:commit_operation) { false }
    control = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal "rolled_back", control.fetch("effect"), control.inspect

    @model.define_singleton_method(:abort_operation) do
      orig_abort.call
      live_wrapper = model.entities.to_a.find { |entity| entity.persistent_id == wrapper_pid }
      live_zone = live_wrapper.entities.to_a.find { |entity| entity.persistent_id == zone_pid }
      live_wrapper.entities.delete(live_zone)
      true
    end

    outcome = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[failed operation.rollback_unverified unknown],
                 outcome.values_at("status", "code", "effect")
  end

  def test_adopt_outside_rollback_detects_retained_adjacency_pair_rewrite
    za, paired_face = seed_paired_root_zones

    orig_abort = @model.method(:abort_operation)
    zone_pid = za.persistent_id
    face_pid = paired_face.persistent_id
    model = @model
    @model.define_singleton_method(:commit_operation) { false }
    control = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal "rolled_back", control.fetch("effect"), control.inspect

    @model.define_singleton_method(:abort_operation) do
      orig_abort.call
      live_zone = model.entities.to_a.find { |entity| entity.persistent_id == zone_pid }
      live_face = live_zone.entities.to_a.find { |entity| entity.persistent_id == face_pid }
      rec = PhComposer::DeepCopy.call(PhComposer::Zones::Faces::FACE_STORE.read(live_face))
      rec["adjacency"]["self"]["zone_path"] = [99_999, zone_pid]
      PhComposer::Zones::Faces::FACE_STORE.write(live_face, rec)
      true
    end

    outcome = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal %w[failed operation.rollback_unverified unknown],
                 outcome.values_at("status", "code", "effect")
  end

  def seed_paired_root_zones
    asm_id = seed_export_construction
    seg = { "id" => "bsg_AAAAAAAAAAAA", "schema_version" => 1, "name" => "SegA", "colour" => "#1F7478",
            "export_identifier" => "bseg_edge_001" }
    PhComposer::Zones::Options::SEGMENTS.store.write(@model, seg)
    PhComposer::Zones::Options::LEVELS.store.write(
      @model, "id" => "lvl_AAAAAAAAAAAA", "schema_version" => 1, "name" => "L1", "colour" => "#225588"
    )
    PhComposer::Zones::Options::SETTINGS.store.write(
      @model, "id" => PhComposer::Zones::Options::SETTINGS_ID, "schema_version" => 1,
              "default_segment_id" => seg.fetch("id"), "source_model_id" => "zmo_AAAAAAAAAAAA"
    )
    za = build_plain_zone(10_100, "zon_AAAAAAAAAAAA", asm_id, seg_template(seg))
    zb = build_plain_zone(10_200, "zon_BBBBBBBBBBBB", asm_id, seg_template(seg), :x_range => [5, 10])
    @model.entities << za << zb
    refs = [{ "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [za.persistent_id] },
            { "zone_id" => "zon_BBBBBBBBBBBB", "zone_path" => [zb.persistent_id] }]
    assert_equal "completed", invoke("ph_composer.zones.solve_adjacency", "zones" => refs).fetch("status")
    paired = za.entities.grep(Sketchup::Face).find do |face|
      PhComposer::Zones::Faces::FACE_STORE.read(face)["boundary_condition"] == "Surface"
    end
    refute_nil paired
    [za, paired]
  end

  def test_finish_native_copy_rollback_detects_post_make_unique_deep_changes
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v1_group = fixture.fetch(:v1_group)
    copy = Sketchup::Group.new(
      95_000, v1_group.entities, version_dicts(v1_id, "V1", false),
      :name => v1_group.name,
      :transformation => Geom::Transformation.translation([25.0, 0.0, 0.0]) * v1_group.transformation
    )
    @model.entities << copy
    BV::CopyWatch.state(@session).reset

    orig_unique = BV.method(:make_unique_deep)
    BV.define_singleton_method(:make_unique_deep) do |root|
      orig_unique.call(root)
      raise "injected post make_unique fault"
    end

    begin
      control = invoke("ph_composer.building_versions.finish_native_copy",
                       "copy_path" => [copy.persistent_id], "source_id" => v1_id)
      assert_equal "rolled_back", control.fetch("effect"), control.inspect

      @model.define_singleton_method(:abort_operation) { true }
      outcome = invoke("ph_composer.building_versions.finish_native_copy",
                       "copy_path" => [copy.persistent_id], "source_id" => v1_id)
      assert_equal %w[failed operation.rollback_unverified unknown],
                   outcome.values_at("status", "code", "effect")
    ensure
      BV.define_singleton_method(:make_unique_deep, orig_unique)
    end
  end

  def test_finish_native_copy_rollback_detects_retained_copy_dictionary_after_abort
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v1_group = fixture.fetch(:v1_group)
    copy = Sketchup::Group.new(
      95_000, v1_group.entities, version_dicts(v1_id, "V1", false),
      :name => v1_group.name,
      :transformation => Geom::Transformation.translation([25.0, 0.0, 0.0]) * v1_group.transformation
    )
    @model.entities << copy
    BV::CopyWatch.state(@session).reset

    orig_abort = @model.method(:abort_operation)
    copy_pid = copy.persistent_id
    model = @model
    @model.define_singleton_method(:commit_operation) { false }
    control = invoke("ph_composer.building_versions.finish_native_copy",
                     "copy_path" => [copy_pid], "source_id" => v1_id)
    assert_equal "rolled_back", control.fetch("effect"), control.inspect

    @model.define_singleton_method(:abort_operation) do
      orig_abort.call
      live_copy = model.entities.to_a.find { |entity| entity.persistent_id == copy_pid }
      PhComposer::Zones::Options::SEGMENTS.store.write(
        live_copy, "id" => "bsg_RETAINED0001", "schema_version" => 1, "name" => "Retained",
                   "colour" => "#1F7478", "export_identifier" => "bseg_ret_001"
      )
      true
    end

    outcome = invoke("ph_composer.building_versions.finish_native_copy",
                     "copy_path" => [copy_pid], "source_id" => v1_id)
    assert_equal %w[failed operation.rollback_unverified unknown],
                 outcome.values_at("status", "code", "effect")
  end

  def test_pair_rewrite_and_parent_scopes_capture_linearly_without_rescanning_siblings
    root_wrappers = Array.new(40) do |idx|
      pid = 60_000 + (idx * 10)
      child = Sketchup::Group.new(pid + 1, Sketchup::Entities.new, {}, :name => "C#{idx}")
      Sketchup::Group.new(pid, Sketchup::Entities.new([child]), {}, :name => "W#{idx}")
    end
    root_wrappers.each { |wrapper| @model.entities << wrapper }
    face_paths = root_wrappers.map { |wrapper| [wrapper.persistent_id, wrapper.entities.to_a.first.persistent_id] }
    parent_paths = root_wrappers.map { |wrapper| [wrapper.persistent_id] }

    root_to_a_calls = 0
    entities = @model.entities
    orig_to_a = entities.method(:to_a)
    entities.define_singleton_method(:to_a) do
      root_to_a_calls += 1
      orig_to_a.call
    end

    pair_scope = PhComposer::Zones::Adjacency::PairRewriteScope.new(face_paths)
    parent_scope = BV::MutationScope.new(:parent_paths => parent_paths)

    pair_scope.capture(@model)
    assert_operator root_to_a_calls, :<=, 2, "PairRewriteScope#capture rescanned root #{root_to_a_calls} times"

    root_to_a_calls = 0
    parent_scope.capture(@model)
    assert_operator root_to_a_calls, :<=, 2, "MutationScope#capture rescanned root #{root_to_a_calls} times"
  end

  def test_version_operations_do_not_scan_building_group_entities_during_rollback_capture
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v1_group = fixture.fetch(:v1_group)
    v2_id = invoke("ph_composer.building_versions.duplicate", "name" => "V2").fetch("value").fetch("id")
    v2_group = BV.index(@model).find { |entry| entry.id == v2_id }.entity

    capturing = false
    group_entity_reads = 0
    [v1_group, v2_group].each do |grp|
      orig_entities = grp.method(:entities)
      grp.define_singleton_method(:entities) do
        group_entity_reads += 1 if capturing
        orig_entities.call
      end
    end

    orig_capture = PhComposer::Operations::Proposal.instance_method(:capture)
    PhComposer::Operations::Proposal.define_method(:capture) do |model|
      capturing = true
      orig_capture.bind_call(self, model)
    ensure
      capturing = false
    end

    begin
      [
        ["ph_composer.building_versions.switch", { "version_id" => v1_id }],
        ["ph_composer.building_versions.rename", { "version_id" => v1_id, "name" => "Renamed V1" }],
        ["ph_composer.building_versions.set_locked", { "version_id" => v1_id, "locked" => true }],
        ["ph_composer.building_versions.set_locked", { "version_id" => v1_id, "locked" => false }],
        ["ph_composer.building_versions.delete", { "version_id" => v2_id }]
      ].each do |action, params|
        group_entity_reads = 0
        res = invoke(action, params)
        assert_equal %w[completed committed], res.values_at("status", "effect"), "#{action}: #{res.inspect}"
        assert_equal 0, group_entity_reads, "#{action} read Building Group .entities during rollback capture"
      end
    ensure
      PhComposer::Operations::Proposal.define_method(:capture, orig_capture)
    end
  end

  def test_agent_access_refuses_user_only_actions_without_consuming_sequence
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v2_id = invoke("ph_composer.building_versions.duplicate", "name" => "V2").dig("value", "id")

    described = PhComposer::API.describe(:name => "ph_composer.building_versions.switch")
    assert_equal true, described["user_only"]
    assert_includes described.fetch("common_refusal_sets"), "user_only"

    executor = PhComposer::AgentAccess::Executor.new(:tools => PhComposer::AgentAccess::Tools::TABLE)
    issued = PhComposer::AgentAccess::Tokens.issue(:capabilities => %w[read view model_write])
    digest = PhComposer::AgentAccess::Tokens.digest(issued.fetch("token"))
    token = PhComposer::AgentAccess::Tokens.snapshot.fetch(digest)

    list_res = executor.call(token, "query", "session" => @session.id, "name" => "ph_composer.building_versions.list")
    assert_equal "completed", list_res.dig("structuredContent", "status")

    %w[duplicate switch delete set_locked].each do |action|
      res = executor.call(token, "invoke",
                          "session" => @session.id, "name" => "ph_composer.building_versions.#{action}",
                          "params" => { "version_id" => v1_id, "name" => "AgentCopy", "locked" => true },
                          "expected_revision" => @session.revision, "idempotency_key" => "k-#{action}")
      sc = res.fetch("structuredContent")
      assert_equal %w[refused access.user_required none], sc.values_at("status", "code", "effect")
      assert_includes sc.fetch("message"), "Nothing was written."
    end
    assert_equal v2_id, BV.state(@model).fetch("active_id")
  end

  def test_deleting_inactive_version_preserves_edit_path_and_background_model_refuses_planning
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v2_id = invoke("ph_composer.building_versions.duplicate", "name" => "V2").dig("value", "id")
    v2_group = BV.index(@model).find { |entry| entry.id == v2_id }.entity

    PhComposer::EditContext.enter(@model, [v2_group])
    del_v1 = invoke("ph_composer.building_versions.delete", "version_id" => v1_id)
    assert_equal "completed", del_v1.fetch("status"), del_v1.inspect
    assert_equal [v2_group], PhComposer::EditContext.current(@model)

    Sketchup.active_model = Sketchup::Model.new
    prev = PhComposer::API.preview(:context => @context, :name => "ph_composer.building_versions.duplicate",
                                   :params => { "name" => "Bg" })
    assert_equal %w[refused session.inactive], prev.values_at("status", "code")
    inv = invoke("ph_composer.building_versions.duplicate", "name" => "Bg")
    assert_equal %w[refused session.inactive], inv.values_at("status", "code")
  end

  def test_outside_count_excludes_spaces_and_wrappers_with_shading_and_hidden_wrapper_visibility
    fixture = seed_base_fixture
    zone_rec = PhComposer::Zones::ZONE_STORE.read(fixture.fetch(:zone_a))
    z1 = build_plain_zone(91_000, "zon_OUT000000001", fixture.fetch(:asm_id), zone_rec)
    z2 = build_plain_zone(92_000, "zon_OUT000000002", fixture.fetch(:asm_id), zone_rec)
    loose_shade_face = Sketchup::Face.new(93_001, {}, :points => box_points(-4, 0, -3, 1, 0, 1))
    PhComposer::Shading::Mark::STORE.write(
      loose_shade_face, "schema_version" => 1, "user_data" => {}, "extension_data" => {}
    )
    mixed_wrapper = Sketchup::Group.new(93_000, Sketchup::Entities.new([z1, z2, loose_shade_face]), {},
                                        :name => "Mixed")
    spc_floor = Sketchup::Face.new(94_001, {}, :points => box_points(1, 1, 2, 2, 0.1, 0.1))
    PhComposer::Spaces::FLOOR_SEGMENT_STORE.write(spc_floor, segment_record("A"))
    spc = space_group(94_003, space_record("A", :number => "1", :name => "S"),
                      [volume_group(94_002, volume_record("A"), [spc_floor])])
    @model.entities << mixed_wrapper << spc

    listed = query_value("ph_composer.building_versions.list")
    assert_equal 2, listed.fetch("outside_count")
    assert_equal [z1, z2, spc], BV.outside_groups(@model).map(&:first)

    hidden_wrapper = Sketchup::Group.new(95_000, Sketchup::Entities.new([fixture.fetch(:v1_group)]), {},
                                         :name => "Hidden Wrap")
    hidden_wrapper.hidden = true
    @model.entities.delete(fixture.fetch(:v1_group))
    @model.entities << hidden_wrapper
    v1_listed = query_value("ph_composer.building_versions.list")
    assert_equal false, v1_listed.fetch("visibility_agrees")
    assert v1_listed.fetch("versions").first.fetch("hidden")
  end

  def test_duplicate_succeeds_for_paired_face_inside_unique_nested_group
    fixture = seed_base_fixture(:with_pair => true)
    zones = fixture.fetch(:zones)
    zones.each do |zone|
      faces = zone.entities.to_a.grep(Sketchup::Face)
      faces.each { |face| zone.entities.erase_entities(face) }
      inner = Sketchup::Group.new(zone.persistent_id + 90, Sketchup::Entities.new(faces), {}, :name => "Inner")
      zone.entities << inner
    end
    solve_if_paired(fixture.fetch(:v1_group), zones)

    dup = invoke("ph_composer.building_versions.duplicate", "name" => "Nested Copy")
    assert_equal "completed", dup.fetch("status"), dup.inspect
    v2_entry = BV.index(@model).find { |entry| entry.id == dup.dig("value", "id") }
    v2_scope = PhComposer::Scope.active(@model)
    paired = PhComposer::Zones::Occurrences.zones(v2_scope).flat_map do |zone|
      PhComposer::Zones::Occurrences.faces(zone).select do |face|
        PhComposer::Zones::Faces::FACE_STORE.read(face.entity)&.fetch("boundary_condition", nil) == "Surface"
      end
    end
    assert_equal 2, paired.length
    paired.each do |occ|
      rec = PhComposer::Zones::Faces::FACE_STORE.read(occ.entity)
      assert_equal v2_entry.path.first, rec.dig("adjacency", "self", "zone_path").first
    end
  end

  def test_duplicate_validates_extension_references_against_source_version
    install_level_ref_extension
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v1_group = fixture.fetch(:v1_group)
    v2_id = invoke("ph_composer.building_versions.duplicate", "name" => "V2").dig("value", "id")
    v2_group = BV.index(@model).find { |entry| entry.id == v2_id }.entity

    v1_lvl = { "id" => "lvl_SOURCEONLY01", "schema_version" => 1, "name" => "Source L2", "colour" => "#334455" }
    PhComposer::Zones::Options::LEVELS.store.write(v1_group, v1_lvl)
    v2_lvl = { "id" => "lvl_ACTIVEONLY01", "schema_version" => 1, "name" => "Active L2", "colour" => "#554433" }
    PhComposer::Zones::Options::LEVELS.store.write(v2_group, v2_lvl)

    env_src = @level_ext.envelope("level_id" => "lvl_SOURCEONLY01")
    BV.write_record(v1_group,
                    BV::VERSION_STORE.read(v1_group).merge("extension_data" => { "test.bvref.level" => env_src }))
    ok = invoke("ph_composer.building_versions.duplicate", "name" => "From V1", "source_id" => v1_id)
    assert_equal "completed", ok.fetch("status"), ok.inspect

    env_bad = @level_ext.envelope("level_id" => "lvl_ACTIVEONLY01")
    BV.write_record(v1_group,
                    BV::VERSION_STORE.read(v1_group).merge("extension_data" => { "test.bvref.level" => env_bad }))
    bad = invoke("ph_composer.building_versions.duplicate", "name" => "Bad Ref", "source_id" => v1_id)
    assert_equal %w[refused reference.invalid], bad.values_at("status", "code")
  end

  def test_delete_rejects_ambiguous_successor_and_malformed_metadata_is_unreadable
    fixture = seed_base_fixture
    dup_b = Sketchup::Group.new(21_000, Sketchup::Entities.new, version_dicts("bvr_AMBIGUOUS001", "DupFirst", false),
                                :name => "DupFirst")
    dup_b2 = Sketchup::Group.new(22_000, Sketchup::Entities.new, version_dicts("bvr_AMBIGUOUS001", "DupSecond", false),
                                 :name => "DupSecond")
    bad_meta = Sketchup::Group.new(23_000, Sketchup::Entities.new, {
      BV::VERSION_DICTIONARY => { "record" => JSON.generate("id" => "bvr_BADMETA00001", "schema_version" => 1,
                                                            "name" => "BadMeta", "extension_data" => []) }
    }, :name => "BadMeta")
    @model.entities << dup_b << dup_b2 << bad_meta
    treat_duplicates_as_existing

    bad_entry = BV.index(@model).find { |entry| entry.entity.equal?(bad_meta) }
    assert_equal "unreadable", bad_entry.state
    del = invoke("ph_composer.building_versions.delete", "version_id" => fixture.fetch(:v1_id))
    assert_equal %w[refused building_version.last_version], del.values_at("status", "code")

    bad_prov = Sketchup::Group.new(24_000, Sketchup::Entities.new, {
      BV::VERSION_DICTIONARY => { "record" => JSON.generate("id" => "bvr_BADPROV00001", "schema_version" => 1,
                                                            "name" => "BadProv", "copied_from_id" => []) }
    }, :name => "BadProv")
    @model.entities << bad_prov
    assert_equal "unreadable", BV.index(@model).find { |entry| entry.entity.equal?(bad_prov) }.state
    states = query_value("ph_composer.building_versions.list").fetch("versions").map { |row| row.fetch("state") }
    assert_includes states, "unreadable"
    del_bad = invoke("ph_composer.building_versions.delete", "version_id" => fixture.fetch(:v1_id))
    assert_equal %w[refused building_version.last_version], del_bad.values_at("status", "code")
  end

  def test_delete_inactive_group_while_component_is_active_and_component_outside_count
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v2_id = invoke("ph_composer.building_versions.duplicate", "name" => "V2").dig("value", "id")
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "ActiveComp")
    comp_ver = Sketchup::ComponentInstance.new(25_000, comp_def, version_dicts("bvr_COMPACTIVE01", "Comp", false))
    @model.entities << comp_ver
    BV.write_state(@model, :active_id => "bvr_COMPACTIVE01", :order => ["bvr_COMPACTIVE01", v1_id, v2_id])

    del = invoke("ph_composer.building_versions.delete", "version_id" => v2_id)
    assert_equal "completed", del.fetch("status"), del.inspect
    assert_equal "bvr_COMPACTIVE01", del.dig("value", "active_id")

    zone_rec = PhComposer::Zones::ZONE_STORE.read(fixture.fetch(:zone_a))
    out_zone = build_plain_zone(96_000, "zon_OUTCOMP00001", fixture.fetch(:asm_id), zone_rec)
    wrap_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([out_zone]), :name => "WrapComp")
    @model.entities << Sketchup::ComponentInstance.new(96_100, wrap_def, {})
    assert_equal 1, query_value("ph_composer.building_versions.list").fetch("outside_count")
  end

  def test_version_extension_reference_blocks_deleting_referenced_level
    install_level_ref_extension
    fixture = seed_base_fixture
    v1_group = fixture.fetch(:v1_group)
    lvl_two = { "id" => "lvl_SOURCEONLY02", "schema_version" => 1, "name" => "Source L2", "colour" => "#334455" }
    PhComposer::Zones::Options::LEVELS.store.write(v1_group, lvl_two)
    env_src = @level_ext.envelope("level_id" => "lvl_SOURCEONLY02")
    BV.write_record(v1_group,
                    BV::VERSION_STORE.read(v1_group).merge("extension_data" => { "test.bvref.level" => env_src }))
    assert_equal "completed", invoke("ph_composer.building_versions.duplicate", "name" => "V2").fetch("status")

    del_lvl = invoke("ph_composer.zones.options.remove", "collection" => "level", "id" => "lvl_SOURCEONLY02",
                                                         "replacement_id" => nil)
    assert_equal %w[refused reference.in_use], del_lvl.values_at("status", "code")
  end

  def test_inactive_delete_refuses_removing_last_uniquely_addressable_group
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    dup_b1 = Sketchup::Group.new(27_000, Sketchup::Entities.new, version_dicts("bvr_AMBIGTWO0001", "A1", false),
                                 :name => "A1")
    dup_b2 = Sketchup::Group.new(28_000, Sketchup::Entities.new, version_dicts("bvr_AMBIGTWO0001", "A2", false),
                                 :name => "A2")
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "CompActive")
    comp_ver = Sketchup::ComponentInstance.new(29_000, comp_def, version_dicts("bvr_COMPACT00002", "Comp2", false))
    @model.entities << dup_b1 << dup_b2 << comp_ver
    treat_duplicates_as_existing
    BV.write_state(@model, :active_id => "bvr_COMPACT00002",
                           :order => ["bvr_COMPACT00002", v1_id, "bvr_AMBIGTWO0001"])
    del_last_unique = invoke("ph_composer.building_versions.delete", "version_id" => v1_id)
    assert_equal %w[refused building_version.last_version], del_last_unique.values_at("status", "code")
  end

  def test_duplicate_remaps_self_reference_and_refuses_nested_version_reference
    version_ext = PhComposer::Records::Extension.new(
      :namespace => "test.bvself.link", :schema_version => 1, :export_relevance => "local_only",
      :references => [{ "path" => "$.version_id", "target_kind" => BV::REFERENCE_KIND, "cardinality" => "one" }]
    )
    install_extension("test.bvself", version_ext, :requires => ["ph_composer.building_versions"])
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)
    v1_group = fixture.fetch(:v1_group)

    env = version_ext.envelope("version_id" => v1_id)
    BV.write_record(v1_group, BV::VERSION_STORE.read(v1_group).merge("extension_data" => { "test.bvself.link" => env }))
    dup = invoke("ph_composer.building_versions.duplicate", "name" => "Self Remapped")
    assert_equal "completed", dup.fetch("status"), dup.inspect
    v2_id = dup.dig("value", "id")
    v2_entry = BV.index(@model).find { |entry| entry.id == v2_id }
    assert_equal v2_id, v2_entry.record.dig("extension_data", "test.bvself.link", "payload", "version_id")

    zone = fixture.fetch(:zone_a)
    zone_ref = { "zone_id" => PhComposer::Zones::ZONE_STORE.read(zone).fetch("id"),
                 "zone_path" => [v1_group.persistent_id, zone.persistent_id] }
    assert_equal "completed", invoke("ph_composer.building_versions.switch", "version_id" => v1_id).fetch("status")
    meta_res = invoke("ph_composer.zones.update_metadata",
                      "updates" => [{ "reference" => zone_ref,
                                      "expected_metadata" => { "user_data" => {}, "extension_data" => {} },
                                      "extension_payloads" => { "test.bvself.link" => { "version_id" => v1_id } } }])
    assert_equal "completed", meta_res.fetch("status"), meta_res.inspect
    blocked = invoke("ph_composer.building_versions.duplicate", "name" => "Blocked Nested Ref")
    assert_equal %w[refused copy.rule_missing], blocked.values_at("status", "code")
  end

  def test_duplicate_blocks_shading_ref_allows_opaque_assembly_and_refuses_bad_face_ext
    version_ext = PhComposer::Records::Extension.new(
      :namespace => "test.bvshd.link", :schema_version => 1, :export_relevance => "local_only",
      :references => [{ "path" => "$.version_id", "target_kind" => BV::REFERENCE_KIND, "cardinality" => "one" }]
    )
    install_extension("test.bvshd", version_ext, :requires => ["ph_composer.building_versions"])
    fixture = seed_base_fixture
    v1_id = fixture.fetch(:v1_id)

    # Unused Model Assembly with an unreadable envelope does not block Duplicate.
    asm2_id = invoke("ph_composer.assemblies.assemblies.duplicate", "id" => fixture.fetch(:asm_id)).dig("value", "id")
    asm_store = PhComposer::Registry.current.record_kinds.fetch(PhComposer::Assemblies::ASSEMBLY_KIND).store
    asm_store.write(@model, asm_store.read(@model, asm2_id).merge("extension_data" => {
      "unknown.asm.ext" => { "schema_version" => 1 }
    }))
    assert_equal "completed", invoke("ph_composer.building_versions.duplicate", "name" => "Opaque Asm").fetch("status")

    assert_equal "completed", invoke("ph_composer.building_versions.switch", "version_id" => v1_id).fetch("status")
    v1_shade = fixture.fetch(:v1_shade)
    shade_store = PhComposer::Shading::Mark::STORE
    shade_rec = shade_store.read(v1_shade)
    shade_store.write(v1_shade, shade_rec.merge(
      "extension_data" => { "test.bvshd.link" => version_ext.envelope("version_id" => v1_id) }
    ))
    assert_equal %w[refused copy.rule_missing],
                 invoke("ph_composer.building_versions.duplicate", "name" => "Shade").values_at("status", "code")

    ["[]", "null"].each do |raw_json|
      v1_shade.set_attribute(shade_store.dictionary, shade_store.key, raw_json)
      assert_equal %w[refused record.unreadable],
                   invoke("ph_composer.building_versions.duplicate", "name" => "NonHash").values_at("status", "code")
    end
    shade_store.write(v1_shade, shade_rec)
    face = fixture.fetch(:zone_a).entities.to_a.grep(Sketchup::Face).first
    PhComposer::Zones::Faces::FACE_STORE.write(face, PhComposer::Zones::Faces::FACE_STORE.read(face).merge(
      "extension_data" => []
    ))
    assert_equal %w[refused copy.rule_missing],
                 invoke("ph_composer.building_versions.duplicate", "name" => "Bad Face Ext").values_at("status", "code")
  end

  def test_duplicate_with_self_ref_still_refuses_invalid_nested_extension_data
    self_ext = PhComposer::Records::Extension.new(
      :namespace => "test.bvself.link", :schema_version => 1, :export_relevance => "local_only",
      :references => [{ "path" => "$.version_id", "target_kind" => BV::REFERENCE_KIND, "cardinality" => "one" }]
    )
    face_ext = PhComposer::Records::Extension.new(
      :namespace => "test.bvface.bad", :schema_version => 1, :export_relevance => "local_only",
      :references => [{ "path" => "$.asm_id", "target_kind" => PhComposer::Assemblies::ASSEMBLY_KIND,
                        "cardinality" => "one" }]
    )
    install_extension("test.bvself", self_ext, :requires => ["ph_composer.building_versions"])
    install_extension("test.bvface", face_ext, :requires => ["ph_composer.zones"])
    fixture = seed_base_fixture
    v1_group = fixture.fetch(:v1_group)
    BV::VERSION_STORE.write(v1_group, BV::VERSION_STORE.read(v1_group).merge(
      "extension_data" => { "test.bvself.link" => self_ext.envelope("version_id" => fixture.fetch(:v1_id)) }
    ))

    face = fixture.fetch(:zone_a).entities.to_a.grep(Sketchup::Face).first
    orig_face = PhComposer::Zones::Faces::FACE_STORE.read(face)
    # Envelope references differ from installed declaration: self-ref on v1_group must not mask it.
    mismatched = face_ext.envelope("asm_id" => fixture.fetch(:asm_id)).merge("references" => [])
    PhComposer::Zones::Faces::FACE_STORE.write(face, orig_face.merge(
      "extension_data" => { "test.bvface.bad" => mismatched }
    ))
    assert_equal %w[refused copy.rule_missing],
                 invoke("ph_composer.building_versions.duplicate", "name" => "Mismatched").values_at("status", "code")

    PhComposer::Zones::Faces::FACE_STORE.write(face, orig_face.merge("extension_data" => []))
    assert_equal %w[refused copy.rule_missing],
                 invoke("ph_composer.building_versions.duplicate", "name" => "NonHash").values_at("status", "code")
  end

  def test_malformed_version_provenance_still_protects_assembly_from_deletion
    asm_ext = PhComposer::Records::Extension.new(
      :namespace => "test.bvasm.link", :schema_version => 1, :export_relevance => "local_only",
      :references => [{ "path" => "$.asm_id", "target_kind" => PhComposer::Assemblies::ASSEMBLY_KIND,
                        "cardinality" => "one" }]
    )
    install_extension("test.bvasm", asm_ext, :requires => ["ph_composer.assemblies"])
    fixture = seed_base_fixture
    v1_group = fixture.fetch(:v1_group)
    assert_equal "completed", invoke("ph_composer.building_versions.duplicate", "name" => "V2").fetch("status")

    dup_asm = invoke("ph_composer.assemblies.assemblies.duplicate", "id" => fixture.fetch(:asm_id))
    asm2_id = dup_asm.dig("value", "id")
    env = asm_ext.envelope("asm_id" => asm2_id)
    v1_rec = BV::VERSION_STORE.read(v1_group).merge("extension_data" => { "test.bvasm.link" => env })

    BV::VERSION_STORE.write(v1_group, v1_rec.merge("copied_from_id" => []))
    del_asm = invoke("ph_composer.assemblies.assemblies.delete", "id" => asm2_id)
    assert_equal %w[refused reference.in_use], del_asm.values_at("status", "code")
    assert_equal fixture.fetch(:v1_id), del_asm.dig("detail", "version_id")

    BV::VERSION_STORE.write(v1_group, v1_rec.merge("extension_data" => []))
    assert_equal %w[refused copy.rule_missing],
                 invoke("ph_composer.assemblies.assemblies.delete", "id" => asm2_id).values_at("status", "code")

    v1_group.set_attribute(BV::VERSION_DICTIONARY, BV::VERSION_STORE.key, "{bad")
    assert_equal %w[refused copy.rule_missing],
                 invoke("ph_composer.assemblies.assemblies.delete", "id" => asm2_id).values_at("status", "code")
  end

  private

  def seed_base_fixture(with_pair: false)
    asm_id = seed_export_construction
    v1_id = "bvr_111111111111"
    v1_group = Sketchup::Group.new(10_000, Sketchup::Entities.new, version_dicts(v1_id, "V1", false), :name => "V1")
    seg = { "id" => "bsg_AAAAAAAAAAAA", "schema_version" => 1, "name" => "SegA", "colour" => "#1F7478",
            "export_identifier" => "bseg_edge_001" }
    PhComposer::Zones::Options::SEGMENTS.store.write(v1_group, seg)
    PhComposer::Zones::Options::LEVELS.store.write(
      v1_group, "id" => "lvl_AAAAAAAAAAAA", "schema_version" => 1, "name" => "L1", "colour" => "#225588"
    )
    PhComposer::Zones::Options::SETTINGS.store.write(
      v1_group, "id" => PhComposer::Zones::Options::SETTINGS_ID, "schema_version" => 1,
                "default_segment_id" => seg.fetch("id"), "source_model_id" => "zmo_AAAAAAAAAAAA"
    )
    zone_a = build_plain_zone(10_100, "zon_AAAAAAAAAAAA", asm_id, seg_template(seg))
    zones = [zone_a]
    if with_pair
      zones << build_plain_zone(10_200, "zon_BBBBBBBBBBBB", asm_id, seg_template(seg), :x_range => [5, 10])
    end
    v1_shade = build_shade_group(10_400, "V1 Shade", -2.0, -1.0)
    (zones + [v1_shade]).each { |entity| v1_group.entities << entity }
    @model.entities << v1_group
    BV.write_state(@model, :active_id => v1_id, :order => [v1_id])
    solve_if_paired(v1_group, zones) if with_pair
    { :v1_id => v1_id, :v1_group => v1_group, :zone_a => zone_a, :zones => zones, :v1_shade => v1_shade,
      :asm_id => asm_id }
  end

  def solve_if_paired(v1_group, zones)
    refs = zones.map do |zone|
      { "zone_id" => PhComposer::Zones::ZONE_STORE.read(zone).fetch("id"),
        "zone_path" => [v1_group.persistent_id, zone.persistent_id] }
    end
    assert_equal "completed", invoke("ph_composer.zones.solve_adjacency", "zones" => refs).fetch("status")
  end

  def seg_template(seg)
    { "building_segment_id" => seg.fetch("id"), "level_id" => "lvl_AAAAAAAAAAAA", "ground_depth_mm" => 0.0,
      "choice_evidence" => { "source_model_id" => "zmo_AAAAAAAAAAAA",
                             "building_segment" => seg.slice(*PhComposer::Zones::Options::SEGMENT_EVIDENCE),
                             "level" => { "id" => "lvl_AAAAAAAAAAAA", "schema_version" => 1, "name" => "L1",
                                          "colour" => "#225588" } } }
  end

  def build_plain_zone(base_pid, id, asm_id, template, x_range: [0, 5])
    faces = build_box_faces(base_pid, asm_id, :x_range => x_range)
    zone = Sketchup::Group.new(base_pid + 50, Sketchup::Entities.new(faces), {}, :name => id)
    rec = { "id" => id, "schema_version" => PhComposer::Zones::ZONE_SCHEMA_VERSION, "name" => id,
            "building_segment_id" => template.fetch("building_segment_id"), "level_id" => template.fetch("level_id"),
            "ground_depth_mm" => 0.0, "choice_evidence" => template.fetch("choice_evidence"),
            "user_data" => {}, "extension_data" => {} }
    PhComposer::Zones::ZONE_STORE.write(zone, rec)
    stamp = PhComposer::Zones::Schema.stamp(rec)
    faces.each { |face| PhComposer::Zones::STAMP_STORE.write(face, stamp) }
    zone
  end

  def build_box_faces(base_pid, asm_id, x_range: [0, 5])
    x0, x1 = x_range.map { |val| val * INCHES }
    y0, y1, z0, z1 = [0, 4, 0, 3].map { |val| val * INCHES }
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
      PhComposer::Zones::Faces::FACE_STORE.write(
        face, "id" => format("fac_%011d%d", base_pid, idx), "schema_version" => 1, "face_type" => ft,
              "boundary_condition" => bc, "assembly_id" => asm_id, "user_data" => {}, "extension_data" => {}
      )
      face
    end
  end

  def box_points(x0, y0, x1, y1, z0, _z1)
    [[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0]].map do |x, y, z|
      Geom::Point3d.new(x * INCHES, y * INCHES, z * INCHES)
    end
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

  def version_dicts(id, name, existing)
    { BV::VERSION_DICTIONARY => { "record" => JSON.generate("id" => id, "schema_version" => 1, "name" => name,
                                                            "existing" => existing, "locked" => false,
                                                            "copied_from_id" => nil) } }
  end

  def query_value(name, params = {})
    res = PhComposer::API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", res["status"], "#{name}: #{res.inspect}"
    res.fetch("value")
  end

  def install_level_ref_extension
    @level_ext = PhComposer::Records::Extension.new(
      :namespace => "test.bvref.level", :schema_version => 1, :export_relevance => "local_only",
      :references => [{ "path" => "$.level_id", "target_kind" => PhComposer::Zones::Options::LEVEL_KIND,
                        "cardinality" => "one" }]
    )
    ext = @level_ext
    feature = Module.new do
      define_singleton_method(:install) do |registry|
        registry.feature("test.bvref", :contract_version => 1, :requires => ["ph_composer.zones"]).extension(ext)
      end
    end
    PhComposer::Registry.install([feature])
  end

  def install_extension(feature_id, extension, requires: [])
    feature = Module.new do
      define_singleton_method(:install) do |registry|
        registry.feature(feature_id, :contract_version => 1, :requires => requires).extension(extension)
      end
    end
    PhComposer::Registry.install([feature])
  end

  def invoke(name, params)
    PhComposer::API.invoke(:context => @context, :name => name, :params => params,
                           :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision })
  end
end
