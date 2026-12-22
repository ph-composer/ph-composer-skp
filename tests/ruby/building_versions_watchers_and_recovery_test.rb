# frozen_string_literal: true

require_relative "../test_helper"
require "open3"
require_relative "../support/construction_export_fixtures"
require_relative "../support/managed_zone_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/window_record_fixtures"

# Tests BV-S3 PR 3 watchers and recovery: Scene visibility restoration, native Building Group copy
# handling, lost-version detection (Explode/Delete/Empty/Reopen), Rebuild, Switch loose_action, and
# Discard Lost (BV-21, BV-22, BV-24, BV-36, BV-37, BV-38, BV-49, BV-50, BV-53, BV-57, BV-58).
class BuildingVersionsWatchersAndRecoveryTest < PhComposerTestCase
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
    @notices = []
    PhComposer::Sessions.on_notice { |session, msg, tone| @notices << [msg, tone] if session == @session }
  end

  def test_scene_watch_is_noop_when_visibility_agrees_or_unversioned_or_lost
    s1 = @model.pages.add("Cam 1")
    s2 = @model.pages.add("Cam 2")
    @model.pages.selected_page = s2
    refute BV::SceneWatch.state(@session).pending?

    v1, = seed_versioned_complete_building
    invoke("ph_composer.building_versions.duplicate", { "name" => "Option B" })
    rev_before = @session.revision
    @model.pages.selected_page = s1
    refute BV::SceneWatch.state(@session).pending?
    UI.run_timers
    assert_equal rev_before, @session.revision

    v2 = BV.ordered_entries(@model).find { |e| e.name == "Option B" }.entity
    v2.explode
    rev_lost = @session.revision
    v1.hidden = false
    @model.pages.selected_page = s2
    refute BV::SceneWatch.state(@session).pending?
    refute v1.hidden?
    assert_equal rev_lost, @session.revision
  end

  def test_scene_watch_restores_hidden_state_in_separate_undo_step_and_preserves_locks
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    v2_id = invoke("ph_composer.building_versions.duplicate", { "name" => "V2" }).dig("value", "id")
    v1 = BV.index(@model).find { |e| e.id == v1_id }.entity
    v2 = BV.index(@model).find { |e| e.id == v2_id }.entity
    assert_equal "completed", invoke("ph_composer.building_versions.switch", { "version_id" => v1_id }).fetch("status")

    @model.start_operation("Modeling Step", true)
    @model.entities << build_shade_group(91_000, "Prior Shade", -6.0, -5.0)
    @model.commit_operation
    rev_after_model = @session.revision

    v1.hidden = true
    v2.hidden = false
    v1.locked = true
    @model.pages.selected_page = @model.pages.add("Revealed V2")
    assert BV::SceneWatch.state(@session).pending?
    UI.run_timers

    refute v1.hidden?
    assert v2.hidden?
    assert v1.locked?, "Scene correction keeps existing native lock state intact"
    assert_operator @session.revision, :>, rev_after_model

    @model.undo
    v1_undone = BV.index(@model).find { |e| e.id == v1_id }.entity
    v2_undone = BV.index(@model).find { |e| e.id == v2_id }.entity
    assert v1_undone.hidden?
    refute v2_undone.hidden?
    refute_nil @model.entities.to_a.find { |e| e.persistent_id == 91_000 }
  end

  def test_native_copy_watch_finishes_two_copies_keeps_active_ids_and_hbjson_and_undoes
    seed_versioned_complete_building
    v1 = BV.index(@model).find { |e| e.id == BV.state(@model).fetch("active_id") }.entity
    before_hb = canonicalize_hbjson(export_canonical_hbjson(Scope.active(@model)))
    before_order = BV.state(@model).fetch("order")

    copy1 = simulate_native_copy(v1, Geom::Transformation.new)
    refute PhComposer::Zones::CopyWatch.state(@session).pending?
    refute PhComposer::Spaces::CopyWatch.state(@session).pending?
    assert BV::CopyWatch.state(@session).pending?
    UI.run_timers

    entries = BV.ordered_entries(@model)
    assert_equal 2, entries.length
    assert_equal before_order.first, BV.state(@model).fetch("active_id")
    assert_equal ["Building", "Building copy"], entries.map(&:name)
    c1_entry = entries.last
    assert_equal copy1.persistent_id, c1_entry.entity.persistent_id
    assert c1_entry.entity.hidden?
    assert c1_entry.entity.locked?
    assert_equal before_order.first, c1_entry.copied_from_id
    refute_equal c1_entry.id, before_order.first

    after_hb = canonicalize_hbjson(export_canonical_hbjson(Scope.for_entry(@model, c1_entry)))
    assert_equal before_hb, after_hb
    assert(@notices.any? { |msg, tone| tone == :info && msg.include?("Building copy") })

    simulate_native_copy(v1, Geom::Transformation.translation([40.0, 0.0, 0.0]))
    UI.run_timers
    assert_equal ["Building", "Building copy", "Building copy 2"], BV.ordered_entries(@model).map(&:name)

    @model.undo
    assert_equal ["Building", "Building copy"], BV.ordered_entries(@model).map(&:name)
    @model.undo
    assert_equal before_order, BV.state(@model).fetch("order")
  end

  def test_native_copy_watch_removes_unrecognised_and_refused_copies_without_leaving_duplicate_ids
    seed_versioned_complete_building
    v1_entry = BV.index(@model).first
    v1 = v1_entry.entity
    wrap_one_paired_face_in_component!(v1)

    simulate_native_copy(v1, Geom::Transformation.translation([15.0, 0.0, 0.0]))
    UI.run_timers
    assert_equal 1, BV.index(@model).length
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Use Duplicate") })

    # Ambiguous copy when two originals already share an id is removed cleanly.
    dup = Sketchup::Group.new(88_000, v1.entities, BV.snapshot_dictionaries(v1), :name => "Building")
    @model.entities << dup
    treat_duplicates_as_existing
    @notices.clear
    simulate_native_copy(v1, Geom::Transformation.translation([30.0, 0.0, 0.0]))
    UI.run_timers
    assert_equal 2, BV.index(@model).length
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Use Duplicate") })
  end

  def test_loss_watch_covers_ruby_explode_native_explode_and_undo_redo
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    v1 = BV.index(@model).first.entity

    # Explode (Ruby explode order: onExplode then commit).
    @model.start_operation("Explode Building", true)
    v1.explode
    @model.commit_operation
    lost = query("ph_composer.building_versions.list").dig("value", "lost")
    assert_equal v1_id, lost.fetch("id")
    assert_equal "Building", lost.fetch("name")
    assert_equal "exploded", lost.fetch("cause")
    assert lost.fetch("can_undo")
    assert lost.fetch("can_rebuild")
    assert_operator lost.fetch("loose_child_count"), :>=, 2

    assert_lost_refusals_and_stale_undo

    assert_equal %w[completed committed],
                 invoke("ph_composer.building_versions.rebuild", {}).values_at("status", "effect")
    assert_nil query("ph_composer.building_versions.list").dig("value", "lost")

    # Native Explode callback ordering: commit first, then onExplode.
    v1_rebuilt = BV.index(@model).first.entity
    @model.start_operation("Native Explode", true)
    destroy_group_without_explode(v1_rebuilt)
    @model.commit_operation
    assert_equal "deleted", query("ph_composer.building_versions.list").dig("value", "lost", "cause")
    @session.host_event(:model_exploded)
    assert_equal "exploded", query("ph_composer.building_versions.list").dig("value", "lost", "cause")

    @model.undo
    assert_nil query("ph_composer.building_versions.list").dig("value", "lost")
    @model.redo
    lost_redone = query("ph_composer.building_versions.list").dig("value", "lost")
    assert_equal "exploded", lost_redone.fetch("cause")
    assert lost_redone.fetch("can_undo")
  end

  def assert_lost_refusals_and_stale_undo
    @model.entities << box_group(95_000)
    assert_equal %w[refused target.not_found],
                 invoke("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [95_000] })
                   .values_at("status", "code")
    pipe_edge = Sketchup::Edge.new(96_001, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(0, 5, 0))
    @model.entities << pipe_edge
    assert_equal %w[refused target.not_found],
                 invoke("ph_composer.piping.groups.make",
                        { "edge_paths" => [[96_001]], "hot_water_system_id" => "hws_LEGACY000001" })
                   .values_at("status", "code")

    @model.start_operation("Unrelated Edit", true)
    @model.entities << box_group(97_000)
    @model.commit_operation
    lost_after = query("ph_composer.building_versions.list").dig("value", "lost")
    refute lost_after.fetch("can_undo")
    assert lost_after.fetch("can_rebuild")
  end

  def test_loss_watch_covers_delete_emptied_and_reopen
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")

    # Native Delete (no onExplode) -> cause "deleted", not rebuildable.
    v1 = BV.index(@model).first.entity
    @model.start_operation("Delete Building", true)
    @model.entities.erase_entities(v1)
    @model.commit_operation
    del_lost = query("ph_composer.building_versions.list").dig("value", "lost")
    assert_equal "deleted", del_lost.fetch("cause")
    refute del_lost.fetch("can_rebuild")
    assert_equal %w[refused building_version.not_rebuildable],
                 invoke("ph_composer.building_versions.rebuild", {}).values_at("status", "code")
    @model.undo

    # Emptied open Building Group -> cause "emptied", not rebuildable.
    v1_open = BV.index(@model).first.entity
    PhComposer::EditContext.enter(@model, [v1_open])
    @model.start_operation("Empty Building", true)
    v1_open.entities.erase_entities(*v1_open.entities.to_a)
    PhComposer::EditContext.enter_root(@model)
    @model.entities.erase_entities(v1_open)
    @model.commit_operation
    emp_lost = query("ph_composer.building_versions.list").dig("value", "lost")
    assert_equal "emptied", emp_lost.fetch("cause")
    refute emp_lost.fetch("can_rebuild")
    @model.undo

    # Reopen simulation (fresh session state without snapshot) -> cause "unknown".
    v1_live = BV.index(@model).first.entity
    @model.entities.erase_entities(v1_live)
    BV::LossWatch.state(@session).refresh_baseline
    reopened_lost = query("ph_composer.building_versions.list").dig("value", "lost")
    assert_equal({ "id" => v1_id, "name" => nil, "cause" => "unknown",
                   "can_undo" => false, "can_rebuild" => false, "loose_child_count" => 0 }, reopened_lost)
  end

  def test_rebuild_preserves_records_hbjson_and_undo_and_checks_refusals
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    v1 = BV.index(@model).first.entity
    before_hb = canonicalize_hbjson(export_canonical_hbjson(Scope.active(@model)))

    @model.start_operation("Explode Building", true)
    v1.explode
    @model.commit_operation

    z_a = @model.entities.to_a.find { |e| e.persistent_id == 10_100 }
    z_a.locked = true
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.building_versions.rebuild", {}).values_at("status", "code")
    z_a.locked = false

    twin_z = Sketchup::Group.new(77_000, z_a.entities)
    @model.entities << twin_z
    assert_equal %w[refused target.shared_definition],
                 invoke("ph_composer.building_versions.rebuild", {}).values_at("status", "code")
    @model.entities.erase_entities(twin_z)

    rebuilt = invoke("ph_composer.building_versions.rebuild", {})
    assert_equal %w[completed committed], rebuilt.values_at("status", "effect"), rebuilt.inspect
    assert_equal v1_id, rebuilt.dig("value", "id")
    rebuilt_entry = BV.index(@model).first
    refute_nil store(PhComposer::Mechanical::VENTILATOR_KIND).read(rebuilt_entry.entity, "vnt_LEGACY000001")
    assert_equal before_hb, canonicalize_hbjson(export_canonical_hbjson(Scope.active(@model)))

    @model.undo
    assert_equal "exploded", query("ph_composer.building_versions.list").dig("value", "lost", "cause")
  end

  def test_switch_loose_action_and_discard_lost_and_agent_user_only_gates
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    v2_id = invoke("ph_composer.building_versions.duplicate", { "name" => "V2" }).dig("value", "id")
    assert_equal "completed", invoke("ph_composer.building_versions.switch", { "version_id" => v1_id }).fetch("status")
    v1 = BV.index(@model).find { |e| e.id == v1_id }.entity

    @model.start_operation("Explode V1", true)
    v1.explode
    @model.commit_operation

    z_a = @model.entities.to_a.find { |e| e.persistent_id == 10_100 }
    z_a.locked = true
    assert_equal %w[refused target.locked],
                 invoke("ph_composer.building_versions.switch",
                        { "version_id" => v2_id, "loose_action" => "delete" }).values_at("status", "code")
    z_a.locked = false

    # Cannot discard_lost while V2 still exists.
    assert_equal %w[refused target.wrong_kind],
                 invoke("ph_composer.building_versions.discard_lost", {}).values_at("status", "code")

    switched = invoke("ph_composer.building_versions.switch",
                      { "version_id" => v2_id, "loose_action" => "delete" })
    assert_equal %w[completed committed], switched.values_at("status", "effect"), switched.inspect
    assert_operator switched.dig("value", "erased_loose_count"), :>=, 2
    assert_equal [v2_id], BV.state(@model).fetch("order")
    assert_equal 0, query("ph_composer.building_versions.list").dig("value", "outside_count")

    # Undoing switch restores loose children and switches away cleanly with loose_action "keep".
    @model.undo
    assert_equal "unknown", query("ph_composer.building_versions.list").dig("value", "lost", "cause")
    switch_keep = invoke("ph_composer.building_versions.switch",
                         { "version_id" => v2_id, "loose_action" => "keep" })
    assert_equal 0, switch_keep.dig("value", "erased_loose_count")
    assert_equal 2, query("ph_composer.building_versions.list").dig("value", "outside_count")
  end

  def test_discard_lost_and_agent_user_only_gates
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    v1 = BV.index(@model).find { |e| e.id == v1_id }.entity
    @model.start_operation("Explode Last", true)
    v1.explode
    @model.commit_operation

    discarded = invoke("ph_composer.building_versions.discard_lost", { "loose_action" => "keep" })
    assert_equal %w[completed committed], discarded.values_at("status", "effect")
    assert_nil BV.state(@model)
    assert_equal 2, query("ph_composer.building_versions.list").dig("value", "outside_count")
    @model.undo
    discarded_del = invoke("ph_composer.building_versions.discard_lost", { "loose_action" => "delete" })
    assert_operator discarded_del.dig("value", "erased_loose_count"), :>=, 2
    assert_nil BV.state(@model)

    assert_agent_user_only_refusals
  end

  def test_camera_only_scene_ignores_mismatched_hidden_flags_and_keeps_redo
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    invoke("ph_composer.building_versions.duplicate", { "name" => "V2" })
    invoke("ph_composer.building_versions.switch", { "version_id" => v1_id })
    v1 = BV.index(@model).find { |e| e.id == v1_id }.entity
    v1.hidden = true
    @model.pages.selected_page = @model.pages.add("Hidden Scene")
    UI.run_timers
    @model.undo
    refute_empty @model.instance_variable_get(:@redo_stack)

    cam = @model.pages.add("Cam Only")
    cam.use_hidden_objects = false
    rev_before = @session.revision
    @model.pages.selected_page = cam
    refute BV::SceneWatch.state(@session).pending?
    UI.run_timers
    assert_equal rev_before, @session.revision
    assert @model.redo
  end

  def test_scene_watch_unhides_wrapper_hiding_active_building_group
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    @model.start_operation("Wrap Building", true)
    wrapper = @model.entities.add_group([v1])
    @model.commit_operation
    wrapper.hidden = true

    refute BV.hidden_agrees?(@model)
    @model.pages.selected_page = @model.pages.add("Show Wrapper")
    assert BV::SceneWatch.state(@session).pending?
    UI.run_timers

    refute wrapper.hidden?
    refute v1.hidden?
    assert BV.hidden_agrees?(@model)
    assert query("ph_composer.building_versions.list").dig("value", "visibility_agrees")
  end

  def test_grouping_existing_ambiguous_or_mixed_versions_keeps_originals
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    v2_id = invoke("ph_composer.building_versions.duplicate", { "name" => "V2" }).dig("value", "id")
    v2 = BV.index(@model).find { |e| e.id == v2_id }.entity
    v1.locked = false
    dup = Sketchup::Group.new(88_100, v1.entities, BV.snapshot_dictionaries(v1), :name => "Building")
    @model.entities << dup
    treat_duplicates_as_existing

    @model.start_operation("Group Existing Versions", true)
    @model.entities.add_group([v1, dup, v2])
    @model.commit_operation
    refute BV::CopyWatch.state(@session).pending?
    UI.run_timers

    ids = BV.index(@model).map(&:id)
    assert_equal [BV.state(@model).fetch("order").first, BV.state(@model).fetch("order").first, v2_id].sort, ids.sort
    assert_empty(@notices.select { |_msg, tone| tone == :warning })
  end

  def test_open_copy_neither_aborts_native_step_nor_leaves_visible_inactive_version
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity

    events = []
    orig_abort = @model.method(:abort_operation)
    @model.define_singleton_method(:abort_operation) do
      events << :abort
      orig_abort.call
    end

    copy = simulate_native_copy(v1, Geom::Transformation.translation([20.0, 0.0, 0.0]))
    PhComposer::EditContext.enter(@model, [copy])
    UI.run_timers

    refute_includes events, :abort
    assert_equal 2, BV.index(@model).length
    assert_equal 1, BV.state(@model).fetch("order").length
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("open for editing") })
  end

  def test_copy_watch_erase_failure_commits_without_aborting_native_step
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    wrap_one_paired_face_in_component!(v1)
    events = []
    orig_abort = @model.method(:abort_operation)
    @model.define_singleton_method(:abort_operation) do
      events << :abort
      orig_abort.call
    end

    simulate_native_copy(v1, Geom::Transformation.translation([20.0, 0.0, 0.0]))
    orig_erase = @model.entities.method(:erase_entities)
    @model.entities.define_singleton_method(:erase_entities) do |*_args|
      raise ArgumentError, "injected erase failure after unlock"
    end
    copy_grp = BV.index(@model).last.entity
    copy_grp.locked = true
    UI.run_timers

    refute_includes events, :abort
    assert copy_grp.locked?
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Could not finish or remove") })

    @model.entities.define_singleton_method(:erase_entities) { |*args| orig_erase.call(*args) }
    @notices.clear
    BV::CopyWatch.state(@session).reset
    simulate_native_copy(v1, Geom::Transformation.translation([40.0, 0.0, 0.0]))
    orig_commit = @model.method(:commit_operation)
    @model.define_singleton_method(:commit_operation) do
      @current_operation&.name == "Remove Copied Building Group" ? false : orig_commit.call
    end
    UI.run_timers
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Could not finish or remove") })
    refute(@notices.any? { |msg, _tone| msg.include?("Removed unrecognised") })
  end

  def test_copied_wrapper_removal_handles_single_vs_multi_child_safely
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    @model.start_operation("Wrap V1", true)
    wrapper1 = @model.entities.add_group([v1])
    @model.commit_operation
    BV::CopyWatch.state(@session).reset

    copy_wrapper = Sketchup::Group.new(
      Sketchup::Entities.allocate_persistent_id, wrapper1.entities, {}, :name => "Wrapper Copy"
    )
    @model.entities << copy_wrapper
    UI.run_timers
    assert_equal 1, BV.index(@model).length
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Removed unrecognised") })

    # Adding an extra child inside wrapper makes automatic removal unsafe; leaves geometry + honest warning.
    @notices.clear
    wrapper1.entities << box_group(99_100)
    multi_copy = Sketchup::Group.new(
      Sketchup::Entities.allocate_persistent_id, wrapper1.entities, {}, :name => "Multi Copy"
    )
    @model.entities << multi_copy
    UI.run_timers
    assert_equal 2, BV.index(@model).length
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Could not finish or remove") })
  end

  def test_finish_native_copy_dispatch_reports_unverified_rollback_on_host_failure
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    v1 = BV.index(@model).first.entity
    copy = simulate_native_copy(v1, Geom::Transformation.translation([25.0, 0.0, 0.0]))
    BV::CopyWatch.state(@session).reset

    @model.define_singleton_method(:commit_operation) { false }
    @model.define_singleton_method(:abort_operation) { true }
    res = invoke("ph_composer.building_versions.finish_native_copy",
                 { "copy_path" => [copy.persistent_id], "source_id" => v1_id })
    assert_equal %w[failed operation.rollback_unverified unknown], res.values_at("status", "code", "effect")
  end

  def test_switch_loose_action_delete_closes_open_loose_zone_and_undoes
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    v2_id = invoke("ph_composer.building_versions.duplicate", { "name" => "V2" }).dig("value", "id")
    invoke("ph_composer.building_versions.switch", { "version_id" => v1_id })
    @model.start_operation("Explode V1", true)
    BV.index(@model).find { |e| e.id == v1_id }.entity.explode
    @model.commit_operation

    loose_zone = @model.entities.to_a.find { |e| e.persistent_id == 10_100 }
    PhComposer::EditContext.enter(@model, [loose_zone])
    sw = invoke("ph_composer.building_versions.switch", { "version_id" => v2_id, "loose_action" => "delete" })
    assert_equal %w[completed committed], sw.values_at("status", "effect")
    assert_empty PhComposer::EditContext.current(@model)
    assert_nil @model.entities.to_a.find { |e| e.persistent_id == 10_100 }

    @model.undo
    refute_nil @model.entities.to_a.find { |e| e.persistent_id == 10_100 }
  end

  def test_loss_watch_survives_activation_history_and_unrelated_explodes
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    @model.start_operation("Unrelated Explode", true)
    other = box_group(94_100)
    @model.entities << other
    @model.commit_operation
    @session.host_event(:model_exploded)

    @model.start_operation("Delete Building", true)
    @model.entities.erase_entities(v1)
    @model.commit_operation
    assert_equal "deleted", query("ph_composer.building_versions.list").dig("value", "lost", "cause")
    @model.undo

    v1_live = BV.index(@model).first.entity
    @model.start_operation("Explode Building", true)
    v1_live.explode
    @model.commit_operation
    @session.host_event(:model_activated)
    lost = query("ph_composer.building_versions.list").dig("value", "lost")
    assert_equal "exploded", lost.fetch("cause")
    assert lost.fetch("can_rebuild")
  end

  def test_loss_watch_preserves_original_snapshot_across_rebuild_and_can_undo_across_edits
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    @model.start_operation("Explode Building", true)
    v1.explode
    @model.commit_operation

    z_b = @model.entities.to_a.find { |e| e.persistent_id == 20_100 }
    @model.start_operation("Delete Loose Zone", true)
    @model.entities.erase_entities(z_b)
    @model.commit_operation
    @model.start_operation("Second Edit", true)
    @model.entities << box_group(93_100)
    @model.commit_operation
    @model.undo
    refute query("ph_composer.building_versions.list").dig("value", "lost", "can_undo")

    invoke("ph_composer.building_versions.rebuild", {})
    v1_rebuilt = BV.index(@model).first.entity
    @model.start_operation("Delete Rebuilt", true)
    @model.entities.erase_entities(v1_rebuilt)
    @model.commit_operation
    @model.undo
    @model.undo
    assert_operator query("ph_composer.building_versions.list").dig("value", "lost", "loose_child_count"), :>=, 3
    @model.undo
    assert_operator query("ph_composer.building_versions.list").dig("value", "lost", "loose_child_count"), :>=, 4
    rebuilt_all = invoke("ph_composer.building_versions.rebuild", {})
    assert_equal 0, query("ph_composer.building_versions.list").dig("value", "outside_count")
    assert_operator rebuilt_all.dig("value", "regrouped_count"), :>=, 4
  end

  def test_switch_shared_loose_and_discard_lost_inactive_refusals_match_declarations
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    v2_id = invoke("ph_composer.building_versions.duplicate", { "name" => "V2" }).dig("value", "id")
    invoke("ph_composer.building_versions.switch", { "version_id" => v1_id })
    v1 = BV.index(@model).find { |e| e.id == v1_id }.entity
    shared_ents = Sketchup::Entities.new
    Sketchup::Group.new(92_100, shared_ents)
    v1.entities << Sketchup::Group.new(92_101, shared_ents)
    BV::LossWatch.state(@session).refresh_baseline
    @model.start_operation("Explode V1", true)
    v1.explode
    @model.commit_operation

    sw_refused = invoke("ph_composer.building_versions.switch",
                        { "version_id" => v2_id, "loose_action" => "delete" })
    assert_equal %w[refused target.shared_definition], sw_refused.values_at("status", "code")

    invoke("ph_composer.building_versions.switch", { "version_id" => v2_id, "loose_action" => "keep" })
    @model.start_operation("Explode V2", true)
    BV.index(@model).find { |e| e.id == v2_id }.entity.explode
    @model.commit_operation
    PhComposer::EditContext.enter(@model, [@model.entities.to_a.find { |e| e.persistent_id == 10_100 }])
    Sketchup.active_model = Sketchup::Model.new
    discard_refused = invoke("ph_composer.building_versions.discard_lost", {})
    assert_equal %w[refused session.inactive], discard_refused.values_at("status", "code")
  end

  def test_hidden_tag_or_tag_folder_does_not_trigger_scene_correction_or_clear_redo
    seed_versioned_complete_building
    v1_id = BV.state(@model).fetch("active_id")
    invoke("ph_composer.building_versions.duplicate", { "name" => "V2" })
    invoke("ph_composer.building_versions.switch", { "version_id" => v1_id })

    @model.start_operation("Prior Step", true)
    @model.entities << box_group(91_500)
    @model.commit_operation
    @model.undo
    refute_empty @model.instance_variable_get(:@redo_stack)
    UI.run_timers

    v1 = BV.index(@model).find { |e| e.id == v1_id }.entity
    [Sketchup::Tag.new("Hidden", false),
     Sketchup::Tag.new("InHiddenFolder", true, Sketchup::LayerFolder.new("Hidden folder", false))].each do |tag|
      v1.layer = tag
      assert BV.index(@model).find { |e| e.id == v1_id }.hidden
      assert BV.hidden_agrees?(@model)
      @model.pages.selected_page = @model.pages.add("Tag #{tag.name}")
      refute BV::SceneWatch.state(@session).pending?
      UI.run_timers
    end
    assert @model.redo
  end

  def test_exploding_outer_group_around_existing_shared_wrappers_keeps_both_wrappers
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    @model.start_operation("Wrap Existing", true)
    w1 = @model.entities.add_group([v1])
    @model.commit_operation
    w2 = Sketchup::Group.new(Sketchup::Entities.allocate_persistent_id, w1.entities, {}, :name => "W2")
    @model.entities << w2
    treat_duplicates_as_existing

    @model.start_operation("Outer Group", true)
    outer = @model.entities.add_group([w1, w2])
    @model.commit_operation
    @model.start_operation("Explode Outer", true)
    outer.explode
    @model.commit_operation
    refute BV::CopyWatch.state(@session).pending?
    UI.run_timers

    assert_equal 2, BV.index(@model).length
  end

  def test_deferred_cleanup_ignores_queued_copy_when_original_gone_or_reided
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    simulate_native_copy(v1, Geom::Transformation.translation([20.0, 0.0, 0.0]))
    @model.entities.erase_entities(v1)
    UI.run_timers
    assert_equal 1, BV.index(@model).length

    # Replacing queued copy record with a distinct valid id also leaves it untouched.
    v_sole = BV.index(@model).first.entity
    BV::LossWatch.state(@session).refresh_baseline
    copy2 = simulate_native_copy(v_sole, Geom::Transformation.translation([40.0, 0.0, 0.0]))
    rec = BV::VERSION_STORE.read(copy2).merge("id" => "bvr_REIDED000001", "name" => "Distinct")
    BV.write_record(copy2, rec)
    UI.run_timers
    assert_equal 2, BV.index(@model).length
  end

  def test_coalesced_native_copies_before_one_timer_drain_save_both_copies
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    @model.start_operation("Copy Pair", true)
    @model.commit_operation
    2.times do |idx|
      copy = Sketchup::Group.new(
        Sketchup::Entities.allocate_persistent_id, v1.entities, BV.snapshot_dictionaries(v1),
        :name => v1.name.to_s, :transformation => Geom::Transformation.translation([20.0 * (idx + 1), 0.0, 0.0])
      )
      @model.entities << copy
    end
    UI.run_timers

    assert_equal ["Building", "Building copy", "Building copy 2"], BV.ordered_entries(@model).map(&:name)
    assert_empty(@notices.select { |_msg, tone| tone == :warning })

    @model.undo
    refute BV::CopyWatch.state(@session).pending?
    assert_equal ["Building"], BV.ordered_entries(@model).map(&:name)
    assert_equal :group, Scope.active(@model).state
    refute_empty @model.instance_variable_get(:@redo_stack)

    @model.redo
    redone = BV.ordered_entries(@model)
    assert_equal ["Building", "Building copy", "Building copy 2"], redone.map(&:name)
    assert_equal 3, redone.map(&:id).uniq.length
    assert redone[1..].all? { |entry| entry.entity.hidden? && entry.entity.locked? }
    assert_equal :group, Scope.active(@model).state
  end

  def test_cross_transaction_coalesced_copies_warn_on_undo_redo_and_before_drain
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    simulate_native_copy(v1, Geom::Transformation.translation([20.0, 0.0, 0.0]))
    simulate_native_copy(v1, Geom::Transformation.translation([40.0, 0.0, 0.0]))
    UI.run_timers
    assert_equal ["Building", "Building copy", "Building copy 2"], BV.ordered_entries(@model).map(&:name)

    @model.undo
    refute BV::CopyWatch.state(@session).pending?
    refute_empty @model.instance_variable_get(:@redo_stack)
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Undo left") })

    @model.undo
    assert_equal ["Building"], BV.ordered_entries(@model).map(&:name)
    assert_equal :group, Scope.active(@model).state

    @notices.clear
    @model.redo
    refute BV::CopyWatch.state(@session).pending?
    assert_equal :ambiguous, Scope.active(@model).state
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Redo restored") })
  end

  def test_undo_before_initial_timer_drain_warns_on_remaining_unfinished_copy
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    simulate_native_copy(v1, Geom::Transformation.translation([20.0, 0.0, 0.0]))
    simulate_native_copy(v1, Geom::Transformation.translation([40.0, 0.0, 0.0]))

    @model.undo
    refute BV::CopyWatch.state(@session).pending?
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Undo left") })
  end

  def test_wrapper_copy_pre_drain_undo_and_redo_warn_without_mutating_model
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    @model.start_operation("Wrap V1", true)
    wrapper1 = @model.entities.add_group([v1])
    @model.commit_operation
    BV::CopyWatch.state(@session).reset

    2.times do |idx|
      @model.start_operation("Copy Wrapper #{idx + 1}", true)
      @model.commit_operation
      copy = Sketchup::Group.new(
        Sketchup::Entities.allocate_persistent_id, wrapper1.entities, {}, :name => "Wrapper Copy #{idx + 1}"
      )
      @model.entities << copy
    end

    @model.undo
    refute BV::CopyWatch.state(@session).pending?
    assert_equal :ambiguous, Scope.active(@model).state
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Undo left") })

    @model.undo
    assert_equal :group, Scope.active(@model).state

    @notices.clear
    @model.redo
    refute BV::CopyWatch.state(@session).pending?
    assert_equal :ambiguous, Scope.active(@model).state
    assert(@notices.any? { |msg, tone| tone == :warning && msg.include?("Redo restored") })
  end

  def test_loss_watch_survives_transparent_zone_name_restore_before_undo_rebuild
    seed_versioned_complete_building
    PhComposer::Zones::Names.state(@session).baseline
    v1 = BV.index(@model).first.entity
    @model.start_operation("Explode Building", true)
    v1.explode
    @model.commit_operation
    invoke("ph_composer.building_versions.rebuild", {})

    zone_group = BV.index(@model).first.entity.entities.to_a.find { |e| e.persistent_id == 10_100 }
    @model.start_operation("Clear Zone Name", true)
    zone_group.name = ""
    @model.commit_operation
    UI.run_timers
    assert_equal "Zone A", BV.index(@model).first.entity.entities.to_a.find { |e| e.persistent_id == 10_100 }.name

    @model.undo
    @model.undo
    lost = query("ph_composer.building_versions.list").dig("value", "lost")
    assert_equal "exploded", lost.fetch("cause")
    assert lost.fetch("can_rebuild")
    assert_operator lost.fetch("loose_child_count"), :>=, 2
  end

  def test_loss_watch_ignores_transparent_followup_depth_and_owned_aborts
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    @model.start_operation("Explode Building", true)
    v1.explode
    @model.commit_operation
    invoke("ph_composer.building_versions.rebuild", {})
    v1_rebuilt = BV.index(@model).first.entity
    simulate_native_copy(v1_rebuilt, Geom::Transformation.translation([20.0, 0.0, 0.0]))
    UI.run_timers

    @model.undo
    @model.undo
    lost = query("ph_composer.building_versions.list").dig("value", "lost")
    assert_equal "exploded", lost.fetch("cause")
    assert lost.fetch("can_rebuild")

    invoke("ph_composer.building_versions.rebuild", {})
    @model.start_operation("Explode Again", true)
    BV.index(@model).first.entity.explode
    @model.commit_operation
    @model.start_operation("Edit After Explode", true)
    @model.entities << box_group(90_400)
    @model.commit_operation
    refute query("ph_composer.building_versions.list").dig("value", "lost", "can_undo")

    @model.define_singleton_method(:commit_operation) { false }
    invoke("ph_composer.building_versions.rebuild", {})
    refute query("ph_composer.building_versions.list").dig("value", "lost", "can_undo")
  end

  def test_loss_watch_preserves_recovery_and_redo_across_activation_and_reverse_explode
    seed_versioned_complete_building
    v1 = BV.index(@model).first.entity
    @model.start_operation("Explode Building", true)
    v1.explode
    @model.commit_operation
    invoke("ph_composer.building_versions.rebuild", {})
    @session.host_event(:model_activated)
    @model.undo
    assert_equal "exploded", query("ph_composer.building_versions.list").dig("value", "lost", "cause")

    @model.undo
    @session.host_event(:model_activated)
    @model.redo
    assert_equal "exploded", query("ph_composer.building_versions.list").dig("value", "lost", "cause")
    invoke("ph_composer.building_versions.rebuild", {})

    # Delete followed by unrelated Ruby Group#explode stays "deleted".
    @model.start_operation("Delete Building", true)
    @model.entities.erase_entities(BV.index(@model).first.entity)
    @model.commit_operation
    @model.start_operation("Unrelated Ruby Explode", true)
    unrelated = box_group(90_800)
    @model.entities << unrelated
    unrelated.explode
    @model.commit_operation
    del_lost = query("ph_composer.building_versions.list").dig("value", "lost")
    assert_equal "deleted", del_lost.fetch("cause")
    refute del_lost.fetch("can_rebuild")
  end

  private

  def invoke(name, params, digest: nil)
    @sequence += 1
    req = { "sequence" => @sequence, "expected_revision" => @session.revision }
    req["proposal_digest"] = digest if digest
    API.invoke(:context => @context, :name => name, :params => params, :request => req)
  end

  def query(name)
    API.query(:context => @context, :name => name)
  end

  def seed_versioned_complete_building
    seed_legacy_complete_building
    solve_legacy_pair!
    assert_equal "completed", invoke("ph_composer.building_versions.adopt_outside", {}).fetch("status")
    [BV.index(@model).first.entity]
  end

  def simulate_native_copy(source_group, xform)
    @model.start_operation("Copy", true)
    @model.commit_operation
    copy = Sketchup::Group.new(
      Sketchup::Entities.allocate_persistent_id, source_group.entities, BV.snapshot_dictionaries(source_group),
      :name => source_group.name.to_s, :transformation => xform * source_group.transformation
    )
    @model.entities << copy
    copy
  end

  def destroy_group_without_explode(group)
    parent = group.parent.entities
    members = group.entities.to_a
    parent.delete(group)
    members.each { |child| parent << child }
  end

  def wrap_one_paired_face_in_component!(building)
    z_a = building.entities.to_a.find { |e| e.persistent_id == 10_100 }
    face = z_a.entities.to_a.find { |e| FACE_STORE.read(e)&.key?("adjacency") }
    z_a.entities.delete(face)
    defn = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([face]), :name => "PairedFaceWrap")
    z_a.entities << Sketchup::ComponentInstance.new(87_100, defn, {})
  end

  def assert_agent_user_only_refusals
    executor = PhComposer::AgentAccess::Executor.new(:tools => PhComposer::AgentAccess::Tools::TABLE)
    issued = PhComposer::AgentAccess::Tokens.issue(:capabilities => %w[read view model_write])
    digest = PhComposer::AgentAccess::Tokens.digest(issued.fetch("token"))
    token = PhComposer::AgentAccess::Tokens.snapshot.fetch(digest)
    [%w[ph_composer.building_versions.rebuild {}],
     %w[ph_composer.building_versions.discard_lost {}],
     ["ph_composer.building_versions.finish_native_copy",
      '{"copy_path":[200],"source_id":"bvr_111111111111"}']].each do |op, raw|
      res = executor.call(token, "invoke",
                          "session" => @session.id, "name" => op, "params" => JSON.parse(raw),
                          "expected_revision" => @session.revision, "idempotency_key" => "agent-#{op}")
      assert_equal %w[refused access.user_required], res.fetch("structuredContent").values_at("status", "code"), op
    end
  end

  def export_canonical_hbjson(scope)
    extraction = PhComposer::Export::Collection.build(scope, :run_id => "watch-check")
    result = translate_hbjson(extraction.document)
    assert result.dig("summary", "publishable"), result.inspect
    JSON.parse(result.dig("canonical_model", "hbjson"))
  end

  def seed_legacy_complete_building
    asm_id = seed_export_construction
    hpo_id = seed_legacy_catalog_records
    wnt, defn = seed_legacy_window_type
    seg = seed_legacy_version_records(@model, hpo_id)
    build_legacy_zones_and_mep(asm_id, "ppt_PARITY000001", "dct_PARITY000001", "tbt_PARITY000001", wnt, defn, seg)
    @model.entities << build_shade_group(80_000, "Neighbor Shade", -5.0, -4.0)
  end

  def seed_legacy_catalog_records
    PhComposer::ThermalBridges::Type::KIND.store.write(
      @model, "id" => "tbt_PARITY000001", "schema_version" => 1, "name" => "TB Parity", "notes" => "",
              "datasheet_links" => [], "source" => { "kind" => "manual" }, "psi_w_mk" => 0.05, "group" => "15-Ambient"
    )
    PhComposer::Piping::PipeType::KIND.store.write(
      @model,
      PhComposer::Piping::PipeType.defaults("name" => "Pipe").merge("id" => "ppt_PARITY000001", "schema_version" => 1)
    )
    PhComposer::Ducting::DuctType::KIND.store.write(
      @model,
      PhComposer::Ducting::DuctType.defaults("name" => "Duct").merge("id" => "dct_PARITY000001", "schema_version" => 1)
    )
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
    glz = { "id" => "glz_LEGACY000001", "schema_version" => 1, "name" => "Glz", "ug_w_m2k" => 0.6, "g_value" => 0.5 }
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
    PhComposer::Windows::Units::DefinitionIndex.write(@model, { wnt.fetch("id") => defn.persistent_id },
                                                      :expected => {})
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
    store(PhComposer::Mechanical::VENTILATOR_KIND).write(
      holder,
      "id" => "vnt_LEGACY000001", "schema_version" => 1, "name" => "ERV Legacy", "sensible_heat_recovery" => 0.85,
      "latent_heat_recovery" => 0.0, "electric_efficiency_wh_m3" => 0.45, "frost_protection_reqd" => true,
      "temperature_below_defrost_used_c" => -5.0, "in_conditioned_space" => true, "quantity" => 1,
      "notes" => "", "datasheet_links" => [], "source" => { "kind" => "manual" }
    )
    store(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND).write(
      holder, "id" => "hws_LEGACY000001", "schema_version" => 1, "name" => "HWS", "notes" => "",
              "datasheet_links" => [], "source" => { "kind" => "manual" }
    )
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
  end

  def store(kind_or_id)
    kind_or_id.is_a?(String) ? PhComposer::Registry.current.record_kinds.fetch(kind_or_id).store : kind_or_id.store
  end

  def box_group(base)
    pts = [[0, 0, 0], [2, 0, 0], [2, 2, 0], [0, 2, 0]].map { |p| Geom::Point3d.new(*p) }
    face = Sketchup::Face.new(base + 1, {}, :points => pts, :normal => Geom::Vector3d.new(0, 0, -1))
    Sketchup::Group.new(base, Sketchup::Entities.new([face]))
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
end
