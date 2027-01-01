# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/window_record_fixtures"
require_relative "../support/assembly_assignment_fixtures"

# Rewriting an existing Window definition in place and undoing or redoing that rewrite schedules a
# coalesced post-transaction `active_view.refresh` so SketchUp 2027 repaints cached pane materials
# (context/SKETCHUP_HOST_BEHAVIOR.md).
class WindowViewRefreshTest < PhComposerTestCase
  include WindowRecordFixtures
  include AssemblyAssignmentFixtures

  M = 1 / 0.0254

  def setup
    super
    assignment_setup
    PhComposer::Registry.install([W]) unless PhComposer::Registry.installed?(W::FEATURE_ID)
  end

  def place_window_type
    points = [[0, 0, 0], [8, 0, 0], [8, 0, 6], [0, 0, 6]].map { |point| Geom::Point3d.new(*point.map { |v| v * M }) }
    face = Sketchup::Face.new(1001, {}, :points => points)
    group = Sketchup::Group.new(1000, Sketchup::Entities.new([face]))
    @model.entities << group
    assert_equal "completed", assignment_invoke("ph_composer.zones.make", "parent_path" => [],
                                                                          "entity_ids" => [1000]).fetch("status")
    host = assignment_faces.first.fetch("reference")
    type_id = assignment_invoke("ph_composer.windows.types.create",
                                "values" => { "name" => "Refresh test", "rows_m" => [1.8],
                                              "columns_m" => [1.2] }).fetch("value").fetch("id")
    placed = assignment_invoke("ph_composer.windows.units.place", "placements" => [
      { "host" => host, "type_id" => type_id, "anchor" => "sill_center",
        "offsets" => { "x_m" => 2.0, "y_m" => 0.5 } }
    ])
    assert_equal "completed", placed.fetch("status"), placed.inspect
    UI.run_timers
    type_id
  end

  def test_first_placement_does_not_schedule_a_view_refresh
    before = @model.active_view.refreshes
    place_window_type
    assert_equal before, @model.active_view.refreshes
  end

  def test_switching_export_as_on_placed_type_schedules_post_commit_view_refresh
    type_id = place_window_type
    element_id = assignment_query("ph_composer.windows.types.all").fetch("records")
                                                                  .find { |row| row["id"] == type_id }
                                                                  .dig("values", "elements").first.fetch("id")
    before = @model.active_view.refreshes

    outcome = assignment_invoke("ph_composer.windows.types.grid.set_element_export",
                                "id" => type_id, "element_id" => element_id, "expected_values" => {},
                                "export_as" => "opaque_door")
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    assert_equal before, @model.active_view.refreshes

    UI.run_timers
    assert_equal before + 1, @model.active_view.refreshes
  end

  def test_repeated_rewrites_in_one_tick_coalesce_to_one_view_refresh
    type_id = place_window_type
    element_id = assignment_query("ph_composer.windows.types.all").fetch("records")
                                                                  .find { |row| row["id"] == type_id }
                                                                  .dig("values", "elements").first.fetch("id")
    before = @model.active_view.refreshes

    %w[opaque_door through_wall_equipment opaque_door].each do |choice|
      outcome = assignment_invoke("ph_composer.windows.types.grid.set_element_export",
                                  "id" => type_id, "element_id" => element_id, "expected_values" => {},
                                  "export_as" => choice)
      assert_equal "completed", outcome.fetch("status"), outcome.inspect
    end
    assert_equal before, @model.active_view.refreshes

    UI.run_timers
    assert_equal before + 1, @model.active_view.refreshes
  end

  def test_undo_and_redo_refresh_view_when_model_has_window_definitions
    place_window_type
    before = @model.active_view.refreshes

    @session.host_event(:transaction_undone)
    assert_equal before, @model.active_view.refreshes
    UI.run_timers
    assert_equal before + 1, @model.active_view.refreshes

    @session.host_event(:transaction_redone)
    UI.run_timers
    assert_equal before + 2, @model.active_view.refreshes
  end

  def test_undo_and_redo_do_not_refresh_view_without_window_definitions
    before = @model.active_view.refreshes

    @session.host_event(:transaction_undone)
    @session.host_event(:transaction_redone)
    UI.run_timers

    assert_equal before, @model.active_view.refreshes
  end

  def test_unreadable_definition_index_does_not_raise_on_undo
    @model.set_attribute(W::Units::DefinitionIndex::STORE.dictionary, W::Units::DefinitionIndex::STORE.key, "{bad")
    before = @model.active_view.refreshes

    @session.host_event(:transaction_undone)
    UI.run_timers

    assert_equal before, @model.active_view.refreshes
  end

  def test_session_detach_cancels_pending_view_refresh
    place_window_type
    before = @model.active_view.refreshes
    state = W::Units::ViewRefresh.state(@session)

    @session.host_event(:transaction_undone)
    assert state.scheduled?
    @session.detach
    refute state.scheduled?
    UI.run_timers

    assert_equal before, @model.active_view.refreshes
  end
end
