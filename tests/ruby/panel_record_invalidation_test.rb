# frozen_string_literal: true

require "digest"
require "json"
require_relative "../test_helper"
require_relative "../support/assembly_record_fixtures"

class PanelRecordInvalidationTest < PhComposerTestCase
  include AssemblyRecordFixtures

  def setup
    super
    Sketchup.reset
    PhComposer.reset_for_test
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @ctx = PhComposer::API.connect(
      :session_id => @session.id,
      :capabilities => %w[read view model_write setup export]
    )
    @seq = 0
  end

  def test_pure_assembly_edits_skip_unrelated_sections_match_full_snapshot_and_splice_rows
    mat_a = create_material("Wool", 0.04)
    mat_b = create_material("Wood", 0.13)
    asm_id = create_assembly("Wall A")
    create_assembly("Wall B")
    dialog = open_shipped_panel

    initial_wall_count = projected_sections(dialog).dig("ph_composer.assemblies.assemblies", "value", "records").size
    assert_equal 2, initial_wall_count

    assembly_edit_specs(asm_id, mat_a, mat_b).each do |action_suffix, build_params|
      verify_pure_assembly_edit(dialog, asm_id, action_suffix, build_params)
    end
  end

  def test_renaming_a_pump_transfers_only_its_row_and_reconstructs_the_full_snapshot
    section = "ph_composer.mechanical.pumps"
    ids = %w[East West].map do |name|
      invoke_api("#{section}.create", { "values" => { "name" => name } }).dig("value", "id")
    end
    dialog = open_shipped_panel
    before = dialog.scripts.size
    invoke_panel_action(dialog, "#{section}.update", {
      "id" => ids.first, "values" => { "name" => "East revised" }, "expected_values" => { "name" => "East" }
    })
    delta = dialog.scripts.drop(before).map { |s| decode(s) }.find { |m| m["type"] == "panel.delta" }
    refute delta.dig("payload", "sections").key?(section)
    splice = delta.dig("payload", "row_splices", section)
    assert_equal "records", splice.fetch("field")
    assert_equal [ids.first], splice.fetch("rows").map { |row| row.fetch("id") }
    assert_full_snapshot_parity(dialog, "after Pump rename")
  end

  def test_context_delta_followed_by_record_edit_maintains_full_snapshot_parity
    Sketchup.version_value = "26.1.188"
    group = @model.entities.add_group
    group.name = "Level 1"
    mat_id = create_material("Board", 0.14)
    asm_id = create_assembly("Wall")
    dialog = open_shipped_panel

    # Advance revision through a verified non-authoritative navigation context delta.
    before_nav = dialog.scripts.size
    @model.instance_variable_set(:@active_path, [group])
    PhComposer::Sessions.transaction_committed(@model)
    @model.active_path = [group]
    UI.run_timers
    nav_delta = dialog.scripts.drop(before_nav).map { |s| decode(s) }.find { |m| m["type"] == "panel.delta" }
    refute_nil nav_delta, "expected a context-only panel.delta"
    refute nav_delta.dig("payload", "authoritative"), "navigation delta must stay non-authoritative"
    refute nav_delta.dig("payload", "sections").key?("ph_composer.zones.overview"),
           "navigation delta must omit model-only sections"

    rev_asm = find_assembly(asm_id)
    read_sections = record_section_reads do
      invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.segments.set_material", {
        "id" => asm_id, "layer_id" => rev_asm.dig("layers", 0, "id"),
        "segment_id" => rev_asm.dig("layers", 0, "segments", 0, "id"),
        "material_id" => mat_id, "expected_values" => expected(rev_asm)
      })
    end

    refute_includes read_sections, "ph_composer.zones.overview",
                    "section dependency map must survive an intervening context delta"
    assert_full_snapshot_parity(dialog, "record edit after active_path_changed")
  end

  def test_same_feature_direct_dictionary_read_invalidates_on_pure_record_write
    direct_feature = build_direct_dict_feature
    PhComposer::Registry.install([direct_feature])
    dialog = open_shipped_panel
    assert_equal [], projected_sections(dialog).dig("test.direct.notes", "value", "notes")

    read_sections = record_section_reads do
      invoke_panel_action(dialog, "test.direct.add_note", { "text" => "hello" })
    end

    assert_includes read_sections, "test.direct.notes"
    refute_includes read_sections, "ph_composer.zones.overview"
    assert_equal ["hello"], projected_sections(dialog).dig("test.direct.notes", "value", "notes")
    assert_full_snapshot_parity(dialog, "direct dictionary read after pure record write")
  end

  def test_an_untracked_section_keeps_its_fallback_even_when_the_owner_opts_out
    PhComposer::Registry.install([build_direct_dict_feature(:untracked => true)])
    dialog = open_shipped_panel
    reads = record_section_reads do
      invoke_panel_action(dialog, "test.direct.add_note", { "text" => "After" })
    end
    assert_includes reads, "test.direct.notes"
    assert_equal ["After"], projected_sections(dialog).dig("test.direct.notes", "value", "notes")
  end

  def test_zero_to_one_create_refreshes_assemblies_and_materials
    dialog = open_shipped_panel
    assert_empty projected_sections(dialog).dig("ph_composer.assemblies.materials", "value", "records")
    assert_empty projected_sections(dialog).dig("ph_composer.assemblies.assemblies", "value", "records")

    invoke_panel_action(dialog, "ph_composer.assemblies.materials.create", {
      "values" => { "name" => "First Mat", "category" => "insulation", "conductivity_w_mk" => 0.04 }
    })
    assert_equal 1, projected_sections(dialog).dig("ph_composer.assemblies.materials", "value", "records").size
    assert_full_snapshot_parity(dialog, "0->1 material create")

    invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.create", {
      "values" => { "name" => "First Wall", "type" => "Wall", "exterior_condition" => "Outdoors" }
    })
    assert_equal 1, projected_sections(dialog).dig("ph_composer.assemblies.assemblies", "value", "records").size
    assert_full_snapshot_parity(dialog, "0->1 assembly create")
  end

  def test_assembly_type_edit_rereads_face_assignments_and_updates_mismatch_findings
    zone_group = add_zone_box(0, 0, 0)
    invoke_api("ph_composer.zones.make", {
      "parent_path" => [], "entity_ids" => [zone_group.persistent_id]
    })
    face_ref = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all")
                              .dig("value", "faces").first.fetch("reference")
    invoke_api("ph_composer.zones.faces.classify", {
      "faces" => [face_ref], "expected_values" => {},
      "intent" => { "face_type" => { "mode" => "set", "value" => "Wall" },
                    "boundary_condition" => { "mode" => "set", "value" => "Outdoors" } }
    })
    face_ref = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all")
                              .dig("value", "faces").first.fetch("reference")
    asm_id = create_assembly("Envelope Wall")
    invoke_api("ph_composer.zones.faces.assign_assembly", {
      "targets" => [{ "reference" => face_ref, "expected_values" => {} }],
      "assembly_id" => asm_id
    })
    dialog = open_shipped_panel

    before_faces = projected_sections(dialog).dig("ph_composer.zones.faces.faces", "value", "faces")
    before_face = before_faces.find { |f| f.dig("values", "assembly_id") == asm_id }
    refute_nil before_face
    assert_empty before_face.fetch("findings")

    read_sections = record_section_reads do
      invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.update", {
        "id" => asm_id,
        "values" => { "type" => "RoofCeiling" },
        "expected_values" => { "type" => "Wall" }
      })
    end

    assert_includes read_sections, "ph_composer.zones.faces.faces"
    after_faces = projected_sections(dialog).dig("ph_composer.zones.faces.faces", "value", "faces")
    after_face = after_faces.find { |f| f.dig("values", "assembly_id") == asm_id }
    refute_empty after_face.fetch("findings"), "mismatch finding should update after assembly type edit"
    assert_full_snapshot_parity(dialog, "assembly type edit with assigned face")
  end

  def test_undo_redo_native_edit_and_step_bearing_actions_rebuild_all_model_sections
    asm_id = create_assembly("Wall")
    dialog = open_shipped_panel

    rev_asm = find_assembly(asm_id)
    invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.update", {
      "id" => asm_id, "values" => { "notes" => "updated" }, "expected_values" => { "notes" => rev_asm["notes"] }
    })

    # Native edit
    read_native = record_section_reads do
      @model.start_operation("Native", true)
      @model.entities.add_group
      @model.commit_operation
      @session.host_event(:transaction_committed)
      UI.run_timers
    end
    assert_includes read_native, "ph_composer.zones.overview"

    # Undo
    read_undo = record_section_reads do
      @session.host_event(:transaction_undone)
      @session.request_refresh
      UI.run_timers
    end
    assert_includes read_undo, "ph_composer.zones.overview"

    # Redo
    read_redo = record_section_reads do
      @session.host_event(:transaction_redone)
      @session.request_refresh
      UI.run_timers
    end
    assert_includes read_redo, "ph_composer.zones.overview"

    # Step-bearing action (zones.make)
    zone_group = add_zone_box(500, 0, 0)
    read_step = record_section_reads do
      invoke_panel_action(dialog, "ph_composer.zones.make", {
        "parent_path" => [], "entity_ids" => [zone_group.persistent_id]
      })
    end
    assert_includes read_step, "ph_composer.zones.overview"
    assert_full_snapshot_parity(dialog, "after step-bearing action")
  end

  def test_zone_settings_refresh_suggestions_without_remeasuring_and_undo_restores_them
    face = Sketchup::Face.new(111, {}, :normal => Geom::Vector3d.new(0.7071, 0, 0.7071))
    group = Sketchup::Group.new(110, Sketchup::Entities.new([face]))
    @model.entities << group
    invoke_api("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [110] })
    dialog = open_shipped_panel
    suggested = lambda do
      projected_sections(dialog).dig("ph_composer.zones.faces.faces", "value", "faces", 0, "suggested", "face_type")
    end
    assert_equal "RoofCeiling", suggested.call
    defaults = PhComposer::Zones::Faces::Settings::DEFAULTS
    count = count_geometry_measures do
      invoke_panel_action(dialog, "ph_composer.zones.settings.update",
                          { "values" => defaults.merge("roof_angle_deg" => 30.0), "expected_values" => defaults })
    end
    assert_equal 0, count
    assert_equal "Wall", suggested.call
    assert_full_snapshot_parity(dialog, "changed Zone thresholds")
    @model.undo
    UI.run_timers
    assert_equal "RoofCeiling", suggested.call
    @model.redo
    UI.run_timers
    assert_equal "Wall", suggested.call
  end

  def test_failed_action_with_no_write_still_rebuilds_the_model
    dialog = open_shipped_panel
    outcome = PhComposer::Outcome.refused("operation.failed", "Cannot prepare.",
                                          :status => "failed", :revision => @session.revision)
    reads = record_section_reads do
      PhComposer::API.stub(:invoke, outcome) do
        send_panel(dialog, "action.invoke", {
          "request_id" => "req:failed", "session" => @session.id, "expected_revision" => @session.revision,
          "name" => "ph_composer.project.details.update", "params" => {}
        })
        UI.run_timers
      end
    end
    assert_equal PhComposer::Registry.current.panel_sections.size, reads.size
    assert_equal "failed", decode(dialog.scripts.last).dig("payload", "outcome", "status")
  end

  def test_snapshot_materials_single_pass_uses_matches_material_uses_helper
    mat_a = create_material("Mat A", 0.04)
    mat_b = create_material("Mat B", 0.13)
    asm_1 = create_assembly("Asm 1")
    asm_2 = create_assembly("Asm 2")
    seed_material_uses(asm_1, asm_2, mat_a, mat_b)

    result = PhComposer::API.query(:context => @ctx, :name => "ph_composer.assemblies.materials.all", :params => {})
    rows = result.dig("value", "records")
    engine = PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
    assemblies = PhComposer::DefinitionLists.read(engine, PhComposer::Assemblies::ASSEMBLY_KIND,
                                                  engine.ids(PhComposer::Assemblies::ASSEMBLY_KIND)).first

    rows.each do |row|
      record = engine.find(PhComposer::Assemblies::MATERIAL_KIND, row.fetch("id"))
      expected_uses = PhComposer::Assemblies::Snapshot.material_uses(record, assemblies)
      assert_equal expected_uses, row.fetch("uses")
      assert_equal expected_uses.length, row.fetch("use_count")
    end
  end

  def test_thermal_preview_with_material_findings_matches_without
    materials = fixture_materials
    materials["mat_no_k"] = materials.fetch(material_id("wool")).merge("id" => "mat_no_k")
    materials["mat_no_k"].delete("conductivity_w_mk")
    materials["mat_bad"] = { "id" => "mat_bad", "name" => "Bad", "category" => "bogus" }
    findings = materials.transform_values { |record| PhComposer::Assemblies::Validation.material(record) }

    cases = [
      fixture_assembly(reference_layers),
      fixture_assembly([[100, [[1000, nil]]]]),
      fixture_assembly([[100, [[1000, "missing"]]]]),
      fixture_assembly([[1, [[1000, "membrane"]]]]),
      fixture_assembly([[100, [[1000, "wool"]]]]).tap do |asm|
        asm["layers"][0]["segments"][0]["material_id"] = "mat_no_k"
      end,
      fixture_assembly([[100, [[1000, "wool"]]]]).tap do |asm|
        asm["layers"][0]["segments"][0]["material_id"] = "mat_bad"
      end
    ]

    cases.each do |asm|
      without = PhComposer::Assemblies::Thermal.preview(asm, materials)
      with = PhComposer::Assemblies::Thermal.preview(asm, materials, :material_findings => findings)
      assert_equal without, with
    end
  end

  def test_assigned_faces_skip_geometry_only_consumers_and_zero_geometry_measure_on_assembly_edit
    asm_id, dialog = setup_assigned_face_panel("Wall", "Outdoors")
    mat_id = create_material("Cellulose", 0.038)
    measure_calls = 0
    orig_measure = PhComposer::Zones::Faces::Geometry.method(:measure)
    read_sections = nil
    stub_measure = lambda do |*args|
      measure_calls += 1
      orig_measure.call(*args)
    end
    PhComposer::Zones::Faces::Geometry.stub(:measure, stub_measure) do
      read_sections = record_section_reads do
        asm = find_assembly(asm_id)
        invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.segments.set_material",
                            segment_params(asm_id, asm, :index => 0, :material_id => mat_id))
      end
    end

    assert_equal 0, measure_calls, "pure Assembly edit must not re-measure Face geometry"
    %w[ph_composer.windows.unit_areas ph_composer.programs.occupancy ph_composer.programs.common_areas
       ph_composer.mechanical.ventilators].each do |consumer|
      refute_includes read_sections, consumer, "geometry-only consumer #{consumer} must be skipped"
    end
    assert_full_snapshot_parity(dialog, "assigned face material edit")

    invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.update", {
      "id" => asm_id, "values" => { "type" => "RoofCeiling" }, "expected_values" => { "type" => "Wall" }
    })
    after_face = projected_sections(dialog).dig("ph_composer.zones.faces.faces", "value", "faces")
                                           .find { |f| f.dig("values", "assembly_id") == asm_id }
    assert_includes after_face.fetch("findings").map { |f| f["code"] }, "face.assembly_type_mismatch"
    assert_full_snapshot_parity(dialog, "assigned face type mismatch update")
  end

  def test_attached_zone_resolution_tracks_its_kind_only_in_full_face_reads
    _, dialog = setup_assigned_face_panel("Wall", "Outdoors")
    assign_attached_zone(dialog)
    @session.panel_generations.model_changed
    kind = PhComposer::Zones::Faces::AttachedZone::KIND_ID
    consumers = %w[ph_composer.windows.unit_areas ph_composer.programs.occupancy ph_composer.programs.common_areas
                   ph_composer.mechanical.ventilators]
    sections = PhComposer::Registry.current.snapshot_sections.values_at(*consumers, "ph_composer.zones.faces.faces")
    %w[cold warm].each do |pass|
      observed = {}
      PhComposer::Snapshot.build(@ctx, :sections => sections, :record_kinds => observed)
      assert_includes observed.fetch("ph_composer.zones.faces.faces"), kind, pass
      consumers.each { |name| refute_includes observed.fetch(name), kind, "#{name} #{pass}" }
    end
  end

  def test_face_geometry_survives_attached_zone_update_and_invalidates_on_native_edit
    asm_id, dialog = setup_assigned_face_panel("Wall", "Outdoors")
    az_id = assign_attached_zone(dialog)
    assert_full_snapshot_parity(dialog, "after attached zone assignment")

    warm_calls = count_geometry_measures do
      invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.update", {
        "id" => asm_id, "values" => { "name" => "Envelope Wall Renamed" },
        "expected_values" => { "name" => "Envelope Wall" }
      })
    end
    assert_equal 0, warm_calls, "warm cache hit must not re-measure face geometry"
    assert_warm_record_kind("ph_composer.zones.faces.faces", PhComposer::Zones::Faces::AttachedZone::KIND_ID)

    verify_attached_zone_invalidation(dialog, az_id)
    verify_native_face_invalidation(dialog)
  end

  def test_assemblies_snapshot_cache_matches_uncached_across_edits_deletes_and_corrupt_record
    mat_id = create_material("Cork", 0.04)
    asm_1 = create_assembly("Wall 1")
    asm_2 = create_assembly("Wall 2")
    dialog = open_shipped_panel

    assign_material(asm_1, 0, 0, mat_id)
    UI.run_timers
    assert_assemblies_match_uncached("after material assign")

    asm_1_before = projected_sections(dialog).dig("ph_composer.assemblies.assemblies", "value", "records")
                                             .find { |r| r["id"] == asm_1 }
    verify_incremental_assembly_and_material_refresh(dialog, asm_1, asm_2, mat_id, asm_1_before)

    invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.delete", {
      "id" => asm_2, "replacement_id" => nil
    })
    assert_assemblies_match_uncached("after assembly delete")

    dict = @model.attribute_dictionary(PhComposer::Assemblies::Assembly::Schema::KIND.store.dictionary, true)
    dict["asm_Mismatch01"] = dict[asm_1]
    dict["asm_Corrupt00001"] = "{not json"
    @session.panel_generations.model_changed
    @session.request_refresh
    UI.run_timers
    assert_assemblies_match_uncached("with mismatched dictionary key and corrupt assembly record")
  end

  # Zones' Face inventory reads Assemblies' records (context/EXTENSIBILITY.md, "Snapshot section work"): it
  # observes that kind on a cold and a warm read, re-reads once for an Assembly type edit and not at all for an
  # unrelated Window Frame, and neither edit re-measures Face geometry.
  def test_a_cross_feature_read_observes_its_kinds_and_rereads_only_for_a_related_edit
    asm_id, dialog = setup_assigned_face_panel("Wall", "Outdoors")
    faces = "ph_composer.zones.faces.faces"
    @session.panel_generations.model_changed
    cold = count_geometry_measures { assert_observed_record_kind(faces, PhComposer::Assemblies::ASSEMBLY_KIND) }
    warm = count_geometry_measures { assert_observed_record_kind(faces, PhComposer::Assemblies::ASSEMBLY_KIND) }
    assert_operator cold, :>, 0, "a cold read measures Face geometry"
    assert_equal 0, warm, "a warm read reuses the measured Faces"
    @session.request_refresh
    UI.run_timers

    related = edit_counts(dialog, "ph_composer.assemblies.assemblies.update", {
      "id" => asm_id, "values" => { "type" => "RoofCeiling" }, "expected_values" => { "type" => "Wall" }
    })
    unrelated = edit_counts(dialog, "ph_composer.windows.frames.create", { "values" => { "name" => "Frame" } })

    assert_equal [true, 1, 0], related.values_at(:delta, :queries, :geometry), "Assembly edit"
    assert_equal [false, 0, 0], unrelated.values_at(:delta, :queries, :geometry), "Window Frame create"
    assert_full_snapshot_parity(dialog, "related and unrelated edits")
  end

  # A warm read reports the record kinds its cold read observed, so a cache hit never narrows invalidation.
  def test_every_model_section_observes_the_same_kinds_cold_and_warm
    setup_assigned_face_panel("Wall", "Outdoors")
    sections = PhComposer::Registry.current.snapshot_sections.values.select do |section|
      section.dependencies.is_a?(Array) && section.dependencies.include?(:model)
    end
    @session.panel_generations.model_changed
    cold = {}
    warm = {}
    PhComposer::Snapshot.build(@ctx, :sections => sections, :record_kinds => cold)
    PhComposer::Snapshot.build(@ctx, :sections => sections, :record_kinds => warm)

    assert_equal cold, warm
    concrete = cold.values.select { |kinds| kinds.is_a?(Enumerable) && !kinds.to_a.empty? }
    refute_empty concrete, "at least one section observes a named record kind"
  end

  private

  # Whether the edit's panel.delta carries the Face inventory, how often its query ran across the action
  # result and the delta, and how many Faces it measured.
  def edit_counts(dialog, name, params)
    faces = PhComposer::Registry.current.snapshot_sections.fetch("ph_composer.zones.faces.faces")
    before = dialog.scripts.size
    queries = nil
    geometry = count_geometry_measures { queries = count_query_calls { invoke_panel_action(dialog, name, params) } }
    deltas = dialog.scripts.drop(before).map { |script| decode(script) }.select { |m| m["type"] == "panel.delta" }
    refute_empty deltas, "#{name} publishes a panel.delta"
    { :delta => deltas.any? { |delta| delta.dig("payload", "sections").key?(faces.name) },
      :queries => queries[faces.query], :geometry => geometry }
  end

  def count_query_calls
    registry = PhComposer::Registry.current
    calls = Hash.new(0)
    counted = registry.queries.transform_values do |declaration|
      handler = declaration.handler
      declaration.dup.tap do |query|
        query.handler = lambda do |request|
          calls[declaration.name] += 1
          handler.call(request)
        end
      end
    end
    registry.stub(:queries, counted) { yield }
    calls
  end

  def assign_attached_zone(_dialog)
    az_id = invoke_api("ph_composer.zones.faces.attached_zone.save", {
      "values" => { "name" => "Garage", "kind" => "garage", "temperature_reduction_factor" => 0.9 }
    }).dig("value", "id")
    face_ref = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all")
                              .dig("value", "faces").first.fetch("reference")
    invoke_api("ph_composer.zones.faces.classify", {
      "faces" => [face_ref], "expected_values" => {},
      "intent" => { "boundary_condition" => { "mode" => "set", "value" => "AttachedZone" },
                    "attached_zone_id" => { "mode" => "set", "value" => az_id } }
    })
    UI.run_timers
    az_id
  end

  def verify_attached_zone_invalidation(dialog, az_id)
    az_read = nil
    az_calls = count_geometry_measures do
      az_read = record_section_reads do
        invoke_panel_action(dialog, "ph_composer.zones.faces.attached_zone.save", {
          "id" => az_id,
          "values" => { "name" => "Garage", "kind" => "garage", "temperature_reduction_factor" => 0.85 },
          "expected_values" => { "name" => "Garage", "kind" => "garage", "temperature_reduction_factor" => 0.9 }
        })
      end
    end
    assert_includes az_read, "ph_composer.zones.faces.faces",
                    "warm cache hit must still record AttachedZone dependency"
    assert_equal 0, az_calls, "AttachedZone edits must resolve against the measured Faces"
    assert_full_snapshot_parity(dialog, "after attached zone update")

    building = @model.entities.grep(Sketchup::Group).find { |g| g.name == "Building" }
    refute_nil building
    building.attribute_dictionary(PhComposer::Zones::Faces::AttachedZone::STORE.dictionary, true)[az_id] = "{not json"
    @session.panel_generations.record_kinds_changed([PhComposer::Zones::Faces::AttachedZone::KIND_ID])
    @session.request_refresh
    UI.run_timers
    panel_faces = projected_sections(dialog).dig("ph_composer.zones.faces.faces", "value")
    fresh_faces = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all").fetch("value")
    assert_equal "invalid", panel_faces.fetch("faces").first.fetch("attached_zone_state")
    assert_equal fresh_faces, panel_faces
  end

  def verify_native_face_invalidation(dialog)
    before_count = projected_sections(dialog).dig("ph_composer.zones.faces.faces", "value", "faces").size
    building = @model.entities.grep(Sketchup::Group).find { |g| g.name == "Building" }
    zone_group = building.entities.grep(Sketchup::Group).first
    refute_nil zone_group
    native_calls = count_geometry_measures do
      @model.start_operation("Native", true)
      zone_group.entities.add_face([
        Geom::Point3d.new(0, 0, 50), Geom::Point3d.new(100, 0, 50),
        Geom::Point3d.new(100, 100, 50), Geom::Point3d.new(0, 100, 50)
      ])
      @model.commit_operation
      @session.host_event(:transaction_committed)
      UI.run_timers
    end
    assert_operator native_calls, :>, 0, "native geometry edit must invalidate cached face inventory"
    after_panel_faces = projected_sections(dialog).dig("ph_composer.zones.faces.faces", "value")
    after_fresh_faces = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all").fetch("value")
    assert_equal before_count + 1, after_panel_faces.fetch("faces").size
    assert_equal after_fresh_faces, after_panel_faces
  end

  def verify_incremental_assembly_and_material_refresh(dialog, asm_1, asm_2, mat_id, asm_1_before)
    asm_edit_previews = count_thermal_previews do
      invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.update", {
        "id" => asm_2, "values" => { "name" => "Wall 2 Revised" },
        "expected_values" => { "name" => "Wall 2" }
      })
    end
    assert_equal 1, asm_edit_previews, "editing one assembly must recompute only that assembly"
    assert_warm_record_kind("ph_composer.assemblies.assemblies", PhComposer::Assemblies::MATERIAL_KIND)
    assert_warm_record_kind("ph_composer.assemblies.assemblies", PhComposer::Assemblies::ASSEMBLY_KIND)
    assert_assemblies_match_uncached("after single assembly edit")

    mat_read = nil
    mat_edit_previews = count_thermal_previews do
      mat_read = record_section_reads do
        invoke_panel_action(dialog, "ph_composer.assemblies.materials.update", {
          "id" => mat_id, "values" => { "conductivity_w_mk" => 0.045 },
          "expected_values" => { "conductivity_w_mk" => 0.04 }
        })
      end
    end
    assert_includes mat_read, "ph_composer.assemblies.assemblies",
                    "warm cache hit must still record material dependency"
    assert_equal 1, mat_edit_previews, "only Wall 1 uses this Material"
    asm_1_after = projected_sections(dialog).dig("ph_composer.assemblies.assemblies", "value", "records")
                                            .find { |r| r["id"] == asm_1 }
    refute_equal asm_1_before.dig("display", "thermal"), asm_1_after.dig("display", "thermal")
    assert_assemblies_match_uncached("after material conductivity edit")
  end

  def assert_warm_record_kind(section_name, expected_kind)
    assert_observed_record_kind(section_name, expected_kind, "warm read")
  end

  def assert_observed_record_kind(section_name, expected_kind, label = "read")
    sec = PhComposer::Registry.current.snapshot_sections.fetch(section_name)
    observed = {}
    PhComposer::Snapshot.build(@ctx, :sections => [sec], :record_kinds => observed)
    assert_includes observed.fetch(section_name), expected_kind,
                    "#{label} of #{section_name} must record #{expected_kind}"
  end

  def count_geometry_measures
    orig = PhComposer::Zones::Faces::Geometry.method(:measure)
    calls = 0
    PhComposer::Zones::Faces::Geometry.stub(:measure, lambda { |*args|
      calls += 1
      orig.call(*args)
    }) { yield }
    calls
  end

  def count_thermal_previews
    orig = PhComposer::Assemblies::Thermal.method(:preview)
    calls = 0
    PhComposer::Assemblies::Thermal.stub(:preview, lambda { |*args, **kwargs|
      calls += 1
      orig.call(*args, **kwargs)
    }) { yield }
    calls
  end

  def setup_assigned_face_panel(face_type, boundary)
    zone_group = add_zone_box(0, 0, 0)
    invoke_api("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [zone_group.persistent_id] })
    face_ref = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all")
                              .dig("value", "faces").first.fetch("reference")
    invoke_api("ph_composer.zones.faces.classify", {
      "faces" => [face_ref], "expected_values" => {},
      "intent" => { "face_type" => { "mode" => "set", "value" => face_type },
                    "boundary_condition" => { "mode" => "set", "value" => boundary } }
    })
    face_ref = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all")
                              .dig("value", "faces").first.fetch("reference")
    asm_id = create_assembly("Envelope Wall")
    invoke_api("ph_composer.zones.faces.assign_assembly", {
      "targets" => [{ "reference" => face_ref, "expected_values" => {} }], "assembly_id" => asm_id
    })
    [asm_id, open_shipped_panel]
  end

  def assert_assemblies_match_uncached(label)
    asm_secs = PhComposer::Registry.current.snapshot_sections.values.select do |sec|
      %w[ph_composer.assemblies.assemblies ph_composer.assemblies.materials].include?(sec.name)
    end
    uncached = nil
    PhComposer::Assemblies::Snapshot.stub(:cacheable?, false) do
      uncached = PhComposer::Snapshot.build(@ctx, :sections => asm_secs).fetch("sections")
    end
    cached = PhComposer::Snapshot.build(@ctx, :sections => asm_secs).fetch("sections")
    %w[ph_composer.assemblies.assemblies ph_composer.assemblies.materials].each do |section|
      assert_equal "completed", uncached.dig(section, "status"), "uncached #{section} failed #{label}"
      assert_equal "completed", cached.dig(section, "status"), "cached #{section} failed #{label}"
      assert_equal uncached.dig(section, "value"), cached.dig(section, "value"),
                   "#{section} cache mismatch #{label}"
    end
  end

  def build_direct_dict_feature(untracked: false)
    store = PhComposer::Records::DictionaryStore.new("test.direct.note")
    kind = PhComposer::Records::RecordKind.new(
      :id => "test.direct.note", :id_prefix => "ntd", :label => "Direct note", :schema_version => 1,
      :store => store, :home => :model,
      :fields => [PhComposer::Records::Field.new(:key => "text", :schema => { "type" => "string" }, :required => true)]
    )
    Module.new do
      define_singleton_method(:install) do |registry|
        feature = registry.feature("test.direct", :contract_version => 1)
        feature.record_kind(kind)
        feature.query("test.direct.notes.all", :description => "Read notes via store.", :refuses => [],
                                               :params => { "type" => "object" }, :examples => [{}],
                                               :result => { "type" => "object" }) do |request|
          request.snapshot_reads&.mark_untracked if untracked
          notes = store.ids(request.model).filter_map { |id| store.read(request.model, id)&.fetch("text") }
          { "notes" => notes }
        end
        feature.snapshot_section("test.direct.notes", :query => "test.direct.notes.all", :dependencies => [:model],
                                                      :tracked_only => untracked)
        feature.action("test.direct.add_note", :description => "Add note.", :refuses => [],
                                               :params => { "type" => "object", "required" => ["text"] },
                                               :examples => [{ "text" => "note" }],
                                               :result => { "type" => "object" }, :undo_name => "Add Note",
                                               :side_effects => "Creates one note.") do |request, proposal|
          id = request.engine.propose_create("test.direct.note", proposal,
                                             :values => { "text" => request.params.fetch("text") })
          { "id" => id }
        end
      end
    end
  end

  def assembly_edit_specs(asm_id, mat_a, mat_b)
    [
      ["segments.add", ->(asm) { segment_params(asm_id, asm, :width_mm => 300.0) }],
      ["segments.set_material", ->(asm) { segment_params(asm_id, asm, :index => 0, :material_id => mat_a) }],
      ["segments.update", ->(asm) { segment_params(asm_id, asm, :index => 0, :values => { "width_mm" => 400.0 }) }],
      ["layers.update", ->(asm) {
        { "id" => asm_id, "layer_id" => asm.dig("layers", 0, "id"), "thickness_mm" => 150.0,
          "expected_values" => expected(asm) }
      }],
      ["segments.set_material", ->(asm) { segment_params(asm_id, asm, :index => 0, :material_id => mat_b) }],
      ["segments.remove", ->(asm) { segment_params(asm_id, asm, :index => -1) }]
    ]
  end

  def segment_params(asm_id, asm, index: nil, **extra)
    params = { "id" => asm_id, "layer_id" => asm.dig("layers", 0, "id"), "expected_values" => expected(asm) }
    params["segment_id"] = asm.dig("layers", 0, "segments", index, "id") if index
    extra.each { |key, value| params[key.to_s] = value }
    params
  end

  def verify_pure_assembly_edit(dialog, asm_id, action_suffix, build_params)
    params = build_params.call(find_assembly(asm_id))
    before_count = dialog.scripts.size
    read_sections = record_section_reads do
      invoke_panel_action(dialog, "ph_composer.assemblies.assemblies.#{action_suffix}", params)
    end
    %w[ph_composer.zones.overview ph_composer.windows.units ph_composer.spaces.spaces
       ph_composer.mechanical.ventilators].each do |unrelated|
      refute_includes read_sections, unrelated, "#{action_suffix} should skip #{unrelated}"
    end
    delta = dialog.scripts.drop(before_count).map { |s| decode(s) }.find { |m| m["type"] == "panel.delta" }
    refute_nil delta, "#{action_suffix} should publish panel.delta"
    assert_equal true, delta.dig("payload", "authoritative")
    splice = delta.dig("payload", "row_splices", "ph_composer.assemblies.assemblies")
    refute_nil splice, "#{action_suffix} should emit row_splice for assemblies"
    assert_equal ["records", 1], [splice.fetch("field"), splice.fetch("rows").size]
    assert_full_snapshot_parity(dialog, action_suffix)
  end

  def seed_material_uses(asm_1, asm_2, mat_a, mat_b)
    assign_material(asm_1, 0, 0, mat_a)
    a1 = find_assembly(asm_1)
    invoke_api("ph_composer.assemblies.assemblies.segments.add", segment_params(asm_1, a1, :width_mm => 200.0))
    assign_material(asm_1, 0, 1, mat_a)
    assign_material(asm_2, 0, 0, mat_a)
    a2 = find_assembly(asm_2)
    invoke_api("ph_composer.assemblies.assemblies.layers.add",
               { "id" => asm_2, "index" => 1, "thickness_mm" => 50.0, "expected_values" => expected(a2) })
    assign_material(asm_2, 1, 0, mat_b)
  end

  def assign_material(asm_id, layer_index, segment_index, mat_id)
    asm = find_assembly(asm_id)
    invoke_api("ph_composer.assemblies.assemblies.segments.set_material", {
      "id" => asm_id, "layer_id" => asm.dig("layers", layer_index, "id"),
      "segment_id" => asm.dig("layers", layer_index, "segments", segment_index, "id"),
      "material_id" => mat_id, "expected_values" => expected(asm)
    })
  end

  def create_material(name, conductivity)
    invoke_api("ph_composer.assemblies.materials.create", {
      "values" => {
        "name" => name, "category" => "insulation",
        "conductivity_w_mk" => conductivity, "density_kg_m3" => 40, "specific_heat_j_kgk" => 1000
      }
    }).dig("value", "id")
  end

  def create_assembly(name)
    invoke_api("ph_composer.assemblies.assemblies.create", {
      "values" => { "name" => name, "type" => "Wall", "exterior_condition" => "Outdoors" }
    }).dig("value", "id")
  end

  def find_assembly(id)
    engine = PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
    engine.find(PhComposer::Assemblies::ASSEMBLY_KIND, id)
  end

  def expected(asm)
    { "layers" => asm["layers"], "orientation" => asm["orientation"], "air_barrier" => asm["air_barrier"] }
  end

  def add_zone_box(x_offset, y_offset, z_offset)
    group = @model.entities.add_group
    pts = [
      Geom::Point3d.new(x_offset, y_offset, z_offset),
      Geom::Point3d.new(x_offset + 100, y_offset, z_offset),
      Geom::Point3d.new(x_offset + 100, y_offset + 100, z_offset),
      Geom::Point3d.new(x_offset, y_offset + 100, z_offset)
    ]
    group.entities.add_face(pts)
    group
  end

  def invoke_api(name, params)
    @seq += 1
    res = PhComposer::API.invoke(
      :context => @ctx, :name => name, :params => params,
      :request => { "sequence" => @seq, "expected_revision" => @session.revision }
    )
    assert_equal "completed", res["status"], "#{name} failed: #{res.inspect}"
    res
  end

  def open_shipped_panel
    PhComposer::Panel.reset_for_test
    dialog = PhComposer::Panel.show
    send_panel(dialog, "panel.ready", {})
    dialog
  end

  def send_panel(dialog, type, payload)
    dialog.callbacks.fetch("ph_composer_message").call(dialog, JSON.generate("type" => type, "payload" => payload))
  end

  def invoke_panel_action(dialog, name, params)
    @seq += 1
    send_panel(dialog, "action.invoke", {
      "request_id" => "req:#{@seq}", "session" => @session.id,
      "expected_revision" => @session.revision, "name" => name, "params" => params
    })
    UI.run_timers
    result = dialog.scripts.map { |s| decode(s) }.reverse.find do |m|
      m["type"] == "action.result" && m.dig("payload", "request_id") == "req:#{@seq}"
    end
    refute_nil result, "missing action.result for #{name}"
    assert_equal "completed", result.dig("payload", "outcome", "status"), "#{name} refused: #{result.inspect}"
    result
  end

  def record_section_reads
    original = PhComposer::Snapshot.method(:section_outcome)
    seen = []
    recorder = lambda do |query, section|
      seen << section.name
      original.call(query, section)
    end
    PhComposer::Snapshot.stub(:section_outcome, recorder) { yield }
    seen
  end

  def decode(script)
    JSON.parse(script[/receive\((.*)\)\z/m, 1])
  end

  def projected_sections(dialog)
    sections = {}
    dialog.scripts.each do |script|
      message = decode(script)
      payload = message.fetch("payload")
      case message.fetch("type")
      when "panel.snapshot" then sections = payload.fetch("sections")
      when "panel.delta" then sections = apply_delta(sections, payload)
      end
    end
    sections
  end

  def apply_delta(sections, payload)
    if payload["authoritative"]
      sections.each_value { |outcome| outcome["revision"] = payload.fetch("revision") }
    end
    payload.fetch("row_splices", {}).each do |name, splice|
      rows = sections.fetch(name).fetch("value").fetch(splice.fetch("field"))
      rows[splice.fetch("start"), splice.fetch("remove")] = splice.fetch("rows")
    end
    sections.merge(payload.fetch("sections"))
  end

  def assert_full_snapshot_parity(dialog, label)
    incremental = projected_sections(dialog)
    aliases = dialog.scripts.map { |script| decode(script) }.reverse.find do |message|
      message.fetch("type") == "panel.snapshot"
    end.fetch("payload").fetch("section_aliases", {})
    aliases.each { |name, source| incremental[name] = incremental.fetch(source) }
    full = PhComposer::Snapshot.build(@ctx).fetch("sections")
    assert_equal full.keys.sort, incremental.keys.sort
    incremental = full.keys.to_h { |name| [name, incremental.fetch(name)] }
    assert_equal Digest::SHA256.hexdigest(JSON.generate(full)),
                 Digest::SHA256.hexdigest(JSON.generate(incremental)),
                 "SHA-256 mismatch vs full Snapshot.build after #{label}"
  end
end
