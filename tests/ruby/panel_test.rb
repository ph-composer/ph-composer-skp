# frozen_string_literal: true

require "minitest/mock"
require_relative "../test_helper"
require_relative "../support/test_feature"

# A feature whose snapshot section fails to read, as a buggy query or a result off its schema would.
module BrokenSectionFeature
  def self.install(registry)
    feature = registry.feature("test.broken", :contract_version => 1)
    feature.query("test.broken.read", :description => "Always fails.", :params => { "type" => "object" },
                                      :result => { "type" => "object" }, :refuses => []) do |_request|
      raise "section bug"
    end
    feature.snapshot_section("test.broken.section", :query => "test.broken.read")
  end
end

# The panel as one client of the public interface: the dialog's lifecycle, the snapshot it shows, the
# mutations it sends on the user's behalf, and what it refuses to do.
class PanelTest < PhComposerTestCase
  Panel = PhComposer::Panel
  PART = "test.fixture.part"

  def setup
    super
    PhComposer::Registry.install([TestFeature])
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
  end

  # ------------------------------------------------------------------ opening

  def test_the_extensions_menu_opens_the_panel_and_a_second_open_brings_it_forward
    PhComposer::Commands.install
    submenu = UI.menu("Extensions").entries.last
    command = submenu.entries.first

    assert_equal ["PH-Composer", "Open PH-Composer"], [submenu.name, command.menu_text]
    command.call
    dialog = Panel.show

    assert_equal Panel::PAGE, dialog.file
    assert File.exist?(Panel::PAGE), "the page ships beside the Ruby"
    assert_equal 1, dialog.bring_to_front_count
    assert dialog.visible?
  end

  def test_ready_publishes_the_shown_models_snapshot_with_every_registered_section
    dialog = open_panel

    snapshot = messages(dialog, "panel.snapshot").last
    assert_equal [@session.id, @session.revision], snapshot.values_at("session", "revision")
    assert_equal ["PH-Composer", PhComposer::VERSION], snapshot.values_at("product", "version")
    assert_equal "completed", snapshot.dig("sections", "test.fixture.parts", "status")
    assert_equal({ "unit_system" => "SI", "dimension_formats" => {} },
                 snapshot.fetch("preferences").slice("unit_system", "dimension_formats"))
    assert_equal [], snapshot.fetch("edit_path")
  end

  def test_snapshot_identifies_the_installed_build_with_and_without_an_active_model
    Dir.mktmpdir("phc-panel-build-") do |directory|
      record = File.join(directory, "build.json")
      identity = { "build" => "0123456789ab", "commit" => "a1b2c3d4e5f6-dirty" }
      File.write(record, JSON.generate(identity.merge("ruby_files" => ["extension.rb"])))
      PhComposer::BuildIdentity.reset_for_test
      PhComposer::BuildIdentity.record_path = record

      dialog = open_panel
      assert_equal identity, messages(dialog, "panel.snapshot").last.fetch("build")

      Sketchup.active_model = nil
      send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
      empty = messages(dialog, "panel.snapshot").last
      assert_nil empty.fetch("session")
      assert_equal identity, empty.fetch("build")
    end
  end

  def test_feedback_routes_without_reading_a_model_or_publishing_a_snapshot
    Sketchup.active_model = nil
    dialog = open_panel
    context = { "request_id" => "feedback:context", "active_tab" => "setup", "incident" => "PHC-3FA9C1" }
    draft = { "request_id" => "feedback:send", "category" => "bug", "message" => "A note\nfrom Setup",
              "active_tab" => "setup", "include_diagnostics" => false }

    Sketchup.stub(:active_model, -> { flunk "A feedback command accessed the active Model" }) do
      send_message(dialog, "feedback.context", context)
      about = messages(dialog, "feedback.context").last
      assert_equal "feedback:context", about.fetch("request_id")
      assert_equal %w[setup PHC-3FA9C1], about.fetch("about").values_at("active_tab", "incident")
      assert_nil about.fetch("preview_capture")
      assert_empty Sketchup::Http::Request.instances

      send_message(dialog, "feedback.submit", draft)
      request = Sketchup::Http::Request.instances.fetch(0)
      request.respond(202, '{"ok":true,"id":"fb_0123456789abcdef01234567"}')
      assert_equal %w[feedback:send sent accepted],
                   messages(dialog, "feedback.result").last.values_at("request_id", "status", "code")

      send_message(dialog, "feedback.mailto", draft.slice("category", "message", "active_tab"))
      assert_match(/\Amailto:phtools@bldgtyp.com\?/, UI.opened_urls.fetch(0))
      query = URI.decode_www_form(UI.opened_urls.fetch(0).split("?", 2).last).to_h
      assert_equal "A note\r\nfrom Setup\r\n\r\nActive tab: setup", query.fetch("body")
    end
    assert_equal 1, messages(dialog, "panel.snapshot").size
    assert_empty messages(dialog, "panel.delta")
  end

  def test_the_native_feedback_menu_opens_a_cold_panel_with_no_model
    PhComposer::Commands.install
    Sketchup.active_model = nil
    submenu = UI.menu("Extensions").entries.last
    label, open_feedback = submenu.entries.find { |entry| entry.is_a?(Array) && entry.first == "Send Feedback…" }
    refute Panel.open?
    assert_equal "Send Feedback…", label

    open_feedback.call
    dialog = Panel.show
    assert dialog.visible?
    assert_empty dialog.scripts
    send_message(dialog, "panel.ready", {})
    assert_nil messages(dialog, "panel.snapshot").last.fetch("session")
    assert_equal [{ "incident" => nil }], messages(dialog, "feedback.open")

    send_message(dialog, "panel.ready", {})
    assert_equal [{ "incident" => nil }], messages(dialog, "feedback.open"), "the cold request was consumed"
    open_feedback.call
    assert_equal 2, dialog.bring_to_front_count
    assert_equal [{ "incident" => nil }, { "incident" => nil }], messages(dialog, "feedback.open")
    assert_empty Sketchup::Http::Request.instances
  end

  def test_the_latest_feedback_request_waits_for_its_own_page
    Panel.open_feedback(:incident => "PHC-AAAAAA")
    first = Panel.show
    Panel.open_feedback(:incident => "PHC-BBBBBB")
    assert_empty messages(first, "feedback.open")
    send_message(first, "panel.ready", {})
    assert_equal [{ "incident" => "PHC-BBBBBB" }], messages(first, "feedback.open")

    first.close
    Panel.open_feedback(:incident => "PHC-CCCCCC")
    abandoned = Panel.show
    abandoned.close
    fresh = Panel.show
    send_message(abandoned, "panel.ready", {})
    send_message(fresh, "panel.ready", {})
    assert_empty messages(abandoned, "feedback.open")
    assert_empty messages(fresh, "feedback.open")
  end

  def test_feedback_cancel_requires_the_pending_id_and_closing_the_panel_cancels_the_request
    dialog = open_panel
    send_message(dialog, "feedback.submit", "request_id" => "feedback:send", "message" => "Pending feedback")
    request = Sketchup::Http::Request.instances.fetch(0)

    [{}, { "request_id" => nil }, { "request_id" => 1 }, { "request_id" => "feedback other" },
     { "request_id" => "feedback:other" }].each do |payload|
      send_message(dialog, "feedback.cancel", payload)
      assert_equal Sketchup::Http::STATUS_PENDING, request.status
    end
    send_message(dialog, "feedback.cancel", "request_id" => "feedback:send")
    assert_equal Sketchup::Http::STATUS_CANCELED, request.status

    send_message(dialog, "feedback.submit", "request_id" => "feedback:next", "message" => "Second draft")
    next_request = Sketchup::Http::Request.instances.fetch(1)
    dialog.close
    assert_equal Sketchup::Http::STATUS_CANCELED, next_request.status
    assert_empty messages(dialog, "feedback.result")
  end

  def test_feedback_context_failures_keep_the_request_id_and_refuse_the_context
    dialog = open_panel
    send_message(dialog, "feedback.context", "request_id" => "feedback:invalid", "active_tab" => "client-name")
    assert_equal %w[feedback:invalid refused invalid_context],
                 messages(dialog, "feedback.result").last.values_at("request_id", "status", "code")
    assert_empty messages(dialog, "feedback.context")
  end

  def test_the_edit_path_names_what_the_user_has_opened
    group = @model.entities.add_group
    group.name = "Level 1"
    @model.active_path = [group]
    dialog = open_panel

    assert_equal ["Level 1"], messages(dialog, "panel.snapshot").last.fetch("edit_path")
  end

  def test_selection_publishes_context_and_undeclared_sections_at_the_same_model_revision
    dialog = open_panel
    initial = messages(dialog, "panel.snapshot").last

    @model.selection.add(@model.entities.add_group)
    UI.run_timers
    @model.selection.clear
    UI.run_timers

    first, second = messages(dialog, "panel.delta")
    assert_equal [@session.id, initial.fetch("revision"), 1, 2],
                 first.values_at("session", "revision", "base_sequence", "presentation_sequence")
    assert_equal [initial.fetch("revision"), 2, 3],
                 second.values_at("revision", "base_sequence", "presentation_sequence")
    assert_equal 1, messages(dialog, "panel.snapshot").length
    sections = first.fetch("sections")
    assert_equal "selection.invalid", sections.dig("ph_composer.zones.faces.selected", "code")
    assert_equal [], sections.dig("ph_composer.windows.units.selected", "value", "units")
    %w[ph_composer.ducting.ducts.selected ph_composer.piping.pipes.selected ph_composer.thermal_bridges.edges.selected]
      .each { |name| assert_equal [], sections.dig(name, "value", "edges") }
    assert_equal "completed", sections.dig("test.fixture.parts", "status"), "a legacy contribution is refreshed"
    assert_equal "completed", sections.dig("ph_composer.library.provider_catalogs", "status")
    %w[ph_composer.zones.overview ph_composer.zones.faces.faces ph_composer.spaces.spaces
       ph_composer.windows.units ph_composer.mechanical.ventilators ph_composer.ducting.ducting_ventilators]
      .each { |name| refute sections.key?(name) }
    assert_equal first.dig("sections", "ph_composer.zones.faces.selection_change", "value", "generation") + 1,
                 second.dig("sections", "ph_composer.zones.faces.selection_change", "value", "generation")
  end

  def test_a_content_commit_before_navigation_keeps_both_revision_advances_and_refreshes_inventory
    Sketchup.version_value = "26.1.188"
    group = @model.entities.add_group
    group.name = "Level 1"
    dialog = open_panel
    before = @session.revision

    @model.start_operation("Edit at the root")
    @model.set_attribute("test", "value", 1)
    @model.commit_operation
    navigate_like_measured_host([group])
    count_snapshot_builds do |builds|
      UI.run_timers
      assert_includes builds.last, "ph_composer.zones.overview"
    end

    combined = messages(dialog, "panel.delta").last
    assert_equal [before + 3, ["Level 1"], 2], combined.values_at("revision", "edit_path", "presentation_sequence")
    assert combined.fetch("authoritative")
    navigate_like_measured_host(nil)
    UI.run_timers
    clean = messages(dialog, "panel.delta").last
    assert_equal [before + 5, [], 2, 3],
                 clean.values_at("revision", "edit_path", "base_sequence", "presentation_sequence")
    refute clean.fetch("sections").key?("ph_composer.zones.overview")

    @session.changed(:spaces, :copy_watch)
    UI.run_timers
    refreshed = messages(dialog, "panel.delta").last
    assert_equal [3, 4, true], refreshed.values_at("base_sequence", "presentation_sequence", "authoritative")
  end

  def test_opening_a_shared_group_refreshes_sibling_face_paths_even_if_the_opened_definition_did_not_change
    Sketchup.version_value = "26.1.188"
    contents = Sketchup::Entities.new([Sketchup::Face.new(111)])
    opened = Sketchup::Group.new(110, contents, :name => "Opened")
    sibling = Sketchup::Group.new(120, contents, :name => "Sibling")
    zone = Sketchup::Group.new(100, Sketchup::Entities.new([opened, sibling]), :name => "Zone 1")
    write_managed_zone(zone, :id => "zon_AAAAAAAAAAAA", :name => "Zone 1")
    @model.entities << zone
    @model.active_path = [zone]
    UI.run_timers
    dialog = open_panel
    before = @session.revision
    original_definition = opened.definition.persistent_id

    # The measured host kept the opened placement's definition and moved the sibling to a new one.
    sibling.make_unique
    navigate_like_measured_host([zone, opened])
    UI.run_timers

    assert_equal original_definition, opened.definition.persistent_id
    patch = messages(dialog, "panel.delta").last
    assert_equal [before + 2, ["Zone 1", "Opened"], 1, 2, true],
                 patch.values_at("revision", "edit_path", "base_sequence", "presentation_sequence", "authoritative")
    faces = "ph_composer.zones.faces.faces"
    splice = patch.fetch("row_splices").fetch(faces)
    assert_equal ["faces", 1, 1], splice.values_at("field", "start", "remove")
    rows = projected_sections(dialog).dig(faces, "value", "faces")
    assert_equal [[110, 111], [120, sibling.entities.to_a.first.persistent_id]],
                 rows.map { |row| row.dig("reference", "entity_path") }

    @model.selection.add(opened.entities.to_a.first)
    UI.run_timers
    refute messages(dialog, "panel.delta").last["authoritative"]
    @model.save_copy(File.join(Dir.tmpdir, "shared-group-recovery.skp"))
    UI.run_timers
    saved = messages(dialog, "panel.delta").last
    assert_equal [3, 4, true], saved.values_at("base_sequence", "presentation_sequence", "authoritative")
    refute saved.fetch("sections").key?(faces)
    refute saved.fetch("row_splices", {}).key?(faces)
    assert_matches_resync(dialog)
  end

  def test_opening_a_zone_shared_with_an_unplaced_definition_refreshes_its_shared_storage_state
    Sketchup.version_value = "26.1.188"
    contents = Sketchup::Entities.new([Sketchup::Face.new(111)])
    opened = Sketchup::Group.new(110, contents, :name => "Opened")
    sibling = Sketchup::Group.new(120, contents, :name => "Sibling")
    @model.definitions.add("Unused").entities << sibling
    write_managed_zone(opened, :id => "zon_AAAAAAAAAAAA", :name => "Zone 1")
    @model.entities << opened
    dialog = open_panel
    original_definition = opened.definition.persistent_id
    path = ["sections", "ph_composer.zones.overview", "value", "zones", 0, "state"]
    assert_equal "shared_definition", messages(dialog, "panel.snapshot").last.dig(*path)

    sibling.make_unique
    navigate_like_measured_host([opened])
    UI.run_timers

    assert_equal original_definition, opened.definition.persistent_id
    delta = messages(dialog, "panel.delta").last
    assert delta.fetch("authoritative")
    assert_equal "found", delta.dig(*path)
  end

  def test_the_refresh_after_busy_retries_unchanged_model_inventory
    pending = Struct.new(:pending?).new(true)
    @session.feature_state(:test_pending) { pending }
    dialog = open_panel
    assert_equal "session.busy", messages(dialog, "panel.snapshot").last.dig("sections", "test.fixture.parts", "code")

    pending[:pending?] = false
    @session.request_refresh
    UI.run_timers
    assert_equal "completed", messages(dialog, "panel.snapshot").last.dig("sections", "test.fixture.parts", "status")

    pending[:pending?] = true
    @session.request_refresh
    UI.run_timers
    assert_equal "session.busy", messages(dialog, "panel.delta").last.dig("sections", "test.fixture.parts", "code")

    pending[:pending?] = false
    @session.request_refresh
    UI.run_timers
    shown = messages(dialog, "panel.snapshot").last
    assert_equal [@session.revision, 4], shown.values_at("revision", "presentation_sequence")
    assert_equal "completed", shown.dig("sections", "ph_composer.zones.overview", "status")
  end

  def test_path_callbacks_without_a_verified_commit_pair_refresh_the_whole_model
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    group = @model.entities.add_group
    @model.active_path = [group]
    count_snapshot_builds do |builds|
      UI.run_timers
      assert_includes builds.last, "ph_composer.zones.overview"
    end

    # The commit was heard, but the callback that confirms the destination has not arrived.
    @model.instance_variable_set(:@active_path, nil)
    PhComposer::Sessions.transaction_committed(@model)
    count_snapshot_builds do |builds|
      UI.run_timers
      assert_includes builds.last, "ph_composer.zones.overview"
    end
    deltas = messages(dialog, "panel.delta")
    assert_equal [2, 3], deltas.map { |delta| delta.fetch("presentation_sequence") }
    assert deltas.all? { |delta| delta.fetch("authoritative") }
  end

  def test_a_stale_action_publishes_queued_path_and_selection_before_its_result
    Sketchup.version_value = "26.1.188"
    group = @model.entities.add_group
    group.name = "Level 1"
    dialog = open_panel
    stale = @session.revision
    navigate_like_measured_host([group])
    @model.selection.add(group.entities.add_group)

    send_message(dialog, "action.invoke", "request_id" => "after-nav", "session" => @session.id,
                                          "name" => "test.fixture.create", "params" => parts(1),
                                          "expected_revision" => stale)
    refute_predicate @session.refresh, :pending?
    assert_empty messages(dialog, "action.result")
    UI.run_timers
    assert_equal %w[panel.delta action.result], dialog.scripts.last(2).map { |script| decode(script).fetch("type") }
    assert_equal [@session.revision, ["Level 1"]],
                 messages(dialog, "panel.delta").last.values_at("revision", "edit_path")
    assert_equal "revision.stale", messages(dialog, "action.result").last.dig("outcome", "code")
    assert_empty PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART)

    @model.selection.clear
    UI.run_timers
    assert_equal [2, 3], messages(dialog, "panel.delta").last.values_at("base_sequence", "presentation_sequence")
  end

  def test_resync_uses_one_new_sequence_even_if_the_model_closed_and_a_new_page_starts_again
    dialog = open_panel
    @model.selection.add(@model.entities.add_group)
    UI.run_timers
    send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    assert_equal [@session.id, 3], messages(dialog, "panel.snapshot").last.values_at("session", "presentation_sequence")

    Sketchup.active_model = nil
    send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 3)
    assert_equal [[@session.id, 1], [@session.id, 3], [nil, 4]],
                 messages(dialog, "panel.snapshot").map { |payload|
                   payload.values_at("session", "presentation_sequence")
                 }

    dialog.close
    replacement = open_panel
    assert_equal [[nil, 1]], messages(replacement, "panel.snapshot").map { |p|
      p.values_at("session", "presentation_sequence")
    }
  end

  def test_a_repeated_ready_on_the_same_dialog_keeps_its_presentation_sequence
    dialog = open_panel
    @model.selection.add(@model.entities.add_group)
    UI.run_timers
    send_message(dialog, "panel.ready", {})
    @model.selection.clear
    UI.run_timers

    assert_equal 3, messages(dialog, "panel.snapshot").last.fetch("presentation_sequence")
    assert_equal [3, 4], messages(dialog, "panel.delta").last.values_at("base_sequence", "presentation_sequence")
  end

  def test_a_resync_without_a_displayed_model_publishes_the_current_model
    dialog = open_panel
    send_message(dialog, "panel.resync", "session" => nil, "base_sequence" => 0)

    assert_equal [[@session.id, 1], [@session.id, 2]], messages(dialog, "panel.snapshot").map { |shown|
      shown.values_at("session", "presentation_sequence")
    }
  end

  def test_a_failed_replacement_retries_the_full_inventory_on_the_next_refresh
    dialog = open_panel
    @model.selection.add(@model.entities.add_group)
    dialog.stub(:execute_script, ->(*) { raise IOError, "Panel delivery failed" }) do
      send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    end
    UI.run_timers

    assert_equal [1, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    assert_empty messages(dialog, "panel.delta")
  end

  def test_a_failed_delivery_for_the_former_model_cannot_invalidate_its_replacement
    dialog = open_panel
    other = switch_model_during_delivery(dialog, :failed => true)
    other.model.selection.add(other.model.entities.add_group)
    UI.run_timers

    shown = messages(dialog, "panel.snapshot").last
    assert_equal [other.id, 3], shown.values_at("session", "presentation_sequence")
    assert_equal [other.id, 3, 4],
                 messages(dialog, "panel.delta").last.values_at("session", "base_sequence", "presentation_sequence")
  end

  def test_a_successful_delivery_for_the_former_model_leaves_the_replacement_as_the_base
    dialog = open_panel
    other = switch_model_during_delivery(dialog, :failed => false)
    other.model.selection.add(other.model.entities.add_group)
    UI.run_timers

    snapshots = messages(dialog, "panel.snapshot").map { |shown| shown.values_at("session", "presentation_sequence") }
    assert_equal [[@session.id, 1], [@session.id, 2], [other.id, 3]], snapshots
    assert_equal [other.id, 3, 4],
                 messages(dialog, "panel.delta").last.values_at("session", "base_sequence", "presentation_sequence")
  end

  def test_a_queued_refresh_clears_the_closed_model_without_its_old_sections
    dialog = open_panel
    @model.selection.add(@model.entities.add_group)
    @model.close
    PhComposer::Sessions.all
    refute_predicate @session.refresh, :pending?
    UI.run_timers

    shown = messages(dialog, "panel.snapshot").last
    assert_equal [nil, {}, 2], shown.values_at("session", "sections", "presentation_sequence")
    assert_empty messages(dialog, "panel.delta")
  end

  def test_hidden_events_skip_snapshot_queries_and_restore_once_with_the_latest_revision_and_path
    Sketchup.version_value = "26.1.188"
    group = @model.entities.add_group
    group.name = "Level 1"
    dialog = open_panel
    revision = @session.revision

    count_snapshot_builds do |builds|
      @model.selection.add(group)
      visibility(dialog, "hidden")
      UI.run_timers
      @model.start_operation("External", true)
      @model.set_attribute("test", "value", 1)
      @model.commit_operation
      UI.run_timers

      assert_equal revision + 1, @session.revision
      assert_equal 1, @model.get_attribute("test", "value")
      assert_empty builds
      assert_empty messages(dialog, "panel.delta")

      visibility(dialog, "visible")
      navigate_like_measured_host([group])
      visibility(dialog, "visible")
      send_message(dialog, "panel.focus", {})
      UI.run_timers
      send_message(dialog, "panel.focus", {})

      assert_equal 1, builds.length
      assert_includes builds.first, "ph_composer.zones.overview"
      shown = messages(dialog, "panel.delta").last
      assert_equal [@session.revision, ["Level 1"], 1, 2, true],
                   shown.values_at("revision", "edit_path", "base_sequence", "presentation_sequence", "authoritative")
    end
  end

  def test_hidden_selection_only_catches_up_with_a_delta_when_the_last_visibility_is_visible
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    count_snapshot_builds do |builds|
      visibility(dialog, "hidden")
      @model.selection.add(@model.entities.add_group)
      visibility(dialog, "visible")
      visibility(dialog, "hidden")
      visibility(dialog, "hidden")
      send_message(dialog, "panel.focus", {})
      UI.run_timers
      assert_empty builds

      visibility(dialog, "visible")
      UI.run_timers
      assert_equal 1, builds.length
      refute_includes builds.first, "ph_composer.zones.overview"
      assert_equal [1, 2], messages(dialog, "panel.delta").last.values_at("base_sequence", "presentation_sequence")
    end
  end

  def test_background_refresh_continues_when_host_visibility_is_unverified
    dialog = open_panel
    count_snapshot_builds do |builds|
      visibility(dialog, "hidden")
      @model.selection.add(@model.entities.add_group)
      UI.run_timers
      Sketchup.version_value = "26.1.188"
      Sketchup.platform_value = :platform_win
      visibility(dialog, "hidden")
      visibility(dialog, "visible")
      @model.selection.clear
      UI.run_timers

      assert_equal 2, builds.length
      assert_equal [2, 3], messages(dialog, "panel.delta").map { |shown| shown.fetch("presentation_sequence") }
    end
  end

  def test_restore_replaces_a_closed_model_with_the_latest_active_model_once
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")

    count_snapshot_builds do |builds|
      other_model = Sketchup::Model.new
      Sketchup.active_model = other_model
      other_session = PhComposer::Sessions.for(other_model)
      PhComposer::Sessions.notify_refresh(other_session)
      @model.close
      PhComposer::Sessions.all
      UI.run_timers
      send_message(dialog, "panel.focus", {})
      assert_empty builds
      assert_equal @session.id, messages(dialog, "panel.snapshot").last.fetch("session")

      visibility(dialog, "visible")
      other_model.start_operation("Edit after restoring", true)
      other_model.commit_operation
      UI.run_timers

      assert_equal 1, builds.length
      assert_equal [[@session.id, 1], [other_session.id, 2]], messages(dialog, "panel.snapshot").map { |shown|
        shown.values_at("session", "presentation_sequence")
      }
      assert_equal other_session.revision, messages(dialog, "panel.snapshot").last.fetch("revision")
    end
  end

  def test_focus_during_restore_coalesces_for_the_in_flight_model_and_can_show_a_different_model
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    Sketchup.active_model = Sketchup::Model.new
    restoring = PhComposer::Sessions.current
    UI.run_timers
    latest = nil
    reentered = false
    write = dialog.method(:execute_script)
    deliver = ->(script) do
      write.call(script)
      message = decode(script)
      next unless message.fetch("type") == "panel.snapshot" && message.dig("payload", "session") == restoring.id
      next if reentered

      reentered = true
      send_message(dialog, "panel.focus", {})
      UI.run_timers
      Sketchup.active_model = Sketchup::Model.new
      latest = PhComposer::Sessions.current
      send_message(dialog, "panel.focus", {})
    end

    count_snapshot_builds do |builds|
      dialog.stub(:execute_script, deliver) do
        visibility(dialog, "visible")
        UI.run_timers
      end
      assert_equal 2, builds.count { |sections| sections.include?("ph_composer.zones.overview") }
    end

    assert_equal [[@session.id, 1], [restoring.id, 2], [latest.id, 3]], messages(dialog, "panel.snapshot").map { |shown|
      shown.values_at("session", "presentation_sequence")
    }
  end

  def test_detach_during_restore_does_not_republish_the_in_flight_replacement
    dialog, replacement = detach_during_restore(:fail_delivery => false)

    assert_equal [[@session.id, 1], [replacement.id, 2]], messages(dialog, "panel.snapshot").map { |shown|
      shown.values_at("session", "presentation_sequence")
    }
    assert_empty messages(dialog, "panel.delta")
  end

  def test_detach_during_a_failed_restore_retries_the_replacement
    dialog, replacement = detach_during_restore(:fail_delivery => true)

    assert_equal [[@session.id, 1], [replacement.id, 3]], messages(dialog, "panel.snapshot").map { |shown|
      shown.values_at("session", "presentation_sequence")
    }
    assert_empty messages(dialog, "panel.delta")
  end

  def test_hidden_detach_and_focus_leave_one_no_model_snapshot_for_restore
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    @model.close
    PhComposer::Sessions.all
    send_message(dialog, "panel.diagnostic", "event" => "panel_uncaught_error", "error_class" => "Error")
    UI.run_timers
    send_message(dialog, "panel.focus", {})
    assert_equal 1, messages(dialog, "panel.snapshot").length

    visibility(dialog, "visible")
    send_message(dialog, "panel.focus", {})
    UI.run_timers

    assert_equal 2, messages(dialog, "panel.snapshot").length
    shown = messages(dialog, "panel.snapshot").last
    assert_equal [nil, {}, 2], shown.values_at("session", "sections", "presentation_sequence")
  end

  def test_hidden_work_retries_on_restore_after_an_explicit_resync_failed
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    @model.selection.add(@model.entities.add_group)
    dialog.stub(:execute_script, ->(*) { raise IOError, "Panel delivery failed" }) do
      send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    end
    UI.run_timers

    visibility(dialog, "visible")
    UI.run_timers

    assert_equal [1, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    assert_empty messages(dialog, "panel.delta")
  end

  def test_a_failed_hidden_resync_retries_on_a_quiet_restore
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    dialog.stub(:execute_script, ->(*) { raise IOError, "Panel delivery failed" }) do
      send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    end

    visibility(dialog, "visible")
    UI.run_timers

    assert_equal [1, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    assert_empty messages(dialog, "panel.delta")
  end

  def test_a_busy_hidden_resync_retries_after_the_model_is_ready_on_restore
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    pending = Struct.new(:pending?).new(true)
    @session.feature_state(:test_pending) { pending }
    send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    assert_equal "session.busy", messages(dialog, "panel.snapshot").last.dig("sections", "test.fixture.parts", "code")

    pending[:pending?] = false
    visibility(dialog, "visible")
    UI.run_timers

    assert_equal [1, 2, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    assert_equal "completed", messages(dialog, "panel.snapshot").last.dig("sections", "test.fixture.parts", "status")
  end

  def test_focus_retries_a_failed_restore_for_the_same_model_without_a_new_model_event
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    visibility(dialog, "visible")
    @model.selection.add(@model.entities.add_group)
    dialog.stub(:execute_script, ->(*) { raise IOError, "Panel delivery failed" }) { UI.run_timers }

    2.times do
      send_message(dialog, "panel.focus", {})
      UI.run_timers
    end

    assert_equal [1, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    assert_empty messages(dialog, "panel.delta")
  end

  def test_focus_retries_a_busy_restore_for_the_same_model_without_a_new_model_event
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    pending = Struct.new(:pending?).new(true)
    @session.feature_state(:test_pending) { pending }
    visibility(dialog, "hidden")
    @model.selection.add(@model.entities.add_group)
    UI.run_timers
    visibility(dialog, "visible")
    UI.run_timers
    assert_equal "session.busy", messages(dialog, "panel.delta").last.dig("sections", "test.fixture.parts", "code")

    pending[:pending?] = false
    send_message(dialog, "panel.focus", {})
    UI.run_timers

    assert_equal [1, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    assert_equal "completed", messages(dialog, "panel.snapshot").last.dig("sections", "test.fixture.parts", "status")
  end

  def test_restore_sends_one_replacement_for_pending_resync_with_or_without_background_work
    Sketchup.version_value = "26.1.188"
    dialog = open_panel

    [false, true].each do |dirty|
      visibility(dialog, "hidden")
      @model.selection.add(@model.entities.add_group) if dirty
      send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
      visibility(dialog, "visible")
      visibility(dialog, "visible")
      UI.run_timers
    end

    assert_equal [1, 2, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    assert_empty messages(dialog, "panel.delta")
  end

  def test_an_explicit_resync_covers_a_queued_restore_resync
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    @model.selection.add(@model.entities.add_group)
    visibility(dialog, "visible")
    send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    UI.run_timers

    assert_equal [1, 2], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    assert_empty messages(dialog, "panel.delta")
  end

  def test_a_native_route_and_notice_wait_for_the_target_models_snapshot_after_restore
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    Sketchup.active_model = Sketchup::Model.new
    other = PhComposer::Sessions.current
    Panel.notice(other, "Ready to review.", :info)
    Panel.open_at(other, "test.fixture", { "record" => "part-2" })
    UI.run_timers
    assert_equal ["panel.snapshot"], dialog.scripts.map { |script| decode(script).fetch("type") }

    visibility(dialog, "visible")
    UI.run_timers

    publications = dialog.scripts.drop(1).map { |script| decode(script) }
    assert_equal %w[panel.snapshot panel.notice panel.navigate], publications.map { |item| item.fetch("type") }
    assert_equal [other.id] * 3, publications.map { |item| item.dig("payload", "session") }
    assert_equal({ "record" => "part-2" }, publications.last.dig("payload", "intent"))
  end

  def test_a_native_route_is_discarded_when_another_models_presentation_wins
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    other_model = Sketchup.active_model = Sketchup::Model.new
    other = PhComposer::Sessions.current
    Panel.open_at(other, "test.fixture", { "record" => "stale" })
    UI.run_timers

    Sketchup.active_model = @model
    PhComposer::Sessions.current.request_refresh
    visibility(dialog, "visible")
    send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    UI.run_timers
    assert_equal [@session.id, @session.id], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("session") }

    Sketchup.active_model = other_model
    PhComposer::Sessions.current.request_refresh
    UI.run_timers
    assert_equal other.id, messages(dialog, "panel.snapshot").last.fetch("session")
    assert_empty messages(dialog, "panel.navigate")

    Panel.open_at(other, "test.fixture", { "record" => "current" })
    assert_equal ["current"], messages(dialog, "panel.navigate").map { |item| item.dig("intent", "record") }
  end

  def test_a_native_route_requested_during_notice_delivery_replaces_an_older_queued_route
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    Sketchup.active_model = Sketchup::Model.new
    other = PhComposer::Sessions.current
    Panel.notice(other, "Ready to review.", :info)
    Panel.open_at(other, "test.fixture", { "record" => "older" })
    UI.run_timers
    write = dialog.method(:execute_script)
    deliver = ->(script) do
      write.call(script)
      if decode(script).fetch("type") == "panel.notice"
        Panel.open_at(other, "test.fixture", { "record" => "newer" })
      end
    end
    dialog.stub(:execute_script, deliver) do
      visibility(dialog, "visible")
      UI.run_timers
    end

    assert_equal %w[panel.snapshot panel.snapshot panel.notice panel.navigate],
                 dialog.scripts.map { |script| decode(script).fetch("type") }
    assert_equal "newer", messages(dialog, "panel.navigate").last.dig("intent", "record")
  end

  def test_a_native_route_waits_for_busy_restore_recovery_and_replaces_an_older_queued_route
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    Sketchup.active_model = Sketchup::Model.new
    other = PhComposer::Sessions.current
    pending = Struct.new(:pending?).new(true)
    other.feature_state(:test_pending) { pending }
    Panel.open_at(other, "test.fixture", { "record" => "older" })
    visibility(dialog, "visible")
    UI.run_timers
    assert_equal other.id, messages(dialog, "panel.snapshot").last.fetch("session")
    assert_equal "session.busy", messages(dialog, "panel.snapshot").last.dig("sections", "test.fixture.parts", "code")
    assert_empty messages(dialog, "panel.navigate")

    Panel.open_at(other, "test.fixture", { "record" => "newer" })
    assert_empty messages(dialog, "panel.navigate")
    pending[:pending?] = false
    other.request_refresh
    UI.run_timers

    publications = dialog.scripts.last(2).map { |script| decode(script) }
    assert_equal %w[panel.snapshot panel.navigate], publications.map { |item| item.fetch("type") }
    assert_equal "newer", publications.last.dig("payload", "intent", "record")
    assert_equal 1, messages(dialog, "panel.navigate").length
  end

  def test_reopening_discards_old_dialog_visibility_and_its_pending_presence_work
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    @model.close
    PhComposer::Sessions.all
    visibility(dialog, "visible")
    Panel.reopen
    replacement = open_panel
    visibility(dialog, "hidden")
    UI.run_timers

    assert_equal [[nil, 1]], messages(replacement, "panel.snapshot").map { |shown|
      shown.values_at("session", "presentation_sequence")
    }
    assert_equal 1, messages(dialog, "panel.snapshot").length
    other_model = Sketchup::Model.new
    Sketchup.active_model = other_model
    other_session = PhComposer::Sessions.for(other_model)
    UI.run_timers
    assert_equal [other_session.id, 2],
                 messages(replacement, "panel.snapshot").last.values_at("session", "presentation_sequence")
  end

  def test_hidden_action_and_status_wait_for_resync_and_cover_deferred_work
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    create(dialog, "first")
    visibility(dialog, "hidden")
    revision = @session.revision
    @model.start_operation("Edit while hidden", true)
    @model.commit_operation
    UI.run_timers

    send_message(dialog, "action.invoke", "request_id" => "stale", "session" => @session.id,
                                          "name" => "test.fixture.create", "params" => parts(1),
                                          "expected_revision" => revision)
    @model.selection.add(@model.entities.add_group)
    send_message(dialog, "action.status", "request_id" => "first", "session" => @session.id)
    UI.run_timers
    assert_equal ["first"], messages(dialog, "action.result").map { |result| result.fetch("request_id") }

    send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    replies = dialog.scripts.last(3).map { |script| decode(script) }
    assert_equal %w[panel.snapshot action.result action.result], replies.map { |reply| reply.fetch("type") }
    assert_equal [3, 3, 3], replies.map { |reply| reply.dig("payload", "presentation_sequence") }
    assert_equal @session.revision, replies.first.dig("payload", "revision")
    assert_equal ["stale", "revision.stale"], [replies[1].dig("payload", "request_id"),
                                               replies[1].dig("payload", "outcome", "code")]
    assert_equal ["first", revision], [replies.last.dig("payload", "request_id"),
                                       replies.last.dig("payload", "outcome", "revision")]
    assert_equal 1, PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART).length
    count_snapshot_builds do |builds|
      visibility(dialog, "visible")
      UI.run_timers
      assert_empty builds
    end
  end

  def test_background_work_during_explicit_delivery_stays_pending_for_restore
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    write = dialog.method(:execute_script)
    deliver = ->(script) do
      write.call(script)
      next unless decode(script).fetch("type") == "panel.snapshot"

      @model.selection.add(@model.entities.add_group)
      UI.run_timers
    end
    dialog.stub(:execute_script, deliver) do
      send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    end
    assert_empty messages(dialog, "panel.delta")

    visibility(dialog, "visible")
    UI.run_timers
    assert_equal 1, messages(dialog, "panel.delta").length
    assert_equal [2, 3], messages(dialog, "panel.delta").last.values_at("base_sequence", "presentation_sequence")
  end

  # ------------------------------------------------------------------ mutations

  def test_an_action_uses_the_panels_own_caller_and_answers_after_the_authoritative_snapshot
    dialog = open_panel
    before = dialog.scripts.length

    send_message(dialog, "action.invoke", "request_id" => "a:create:1", "session" => @session.id,
                                          "name" => "test.fixture.create", "params" => parts(1),
                                          "expected_revision" => @session.revision)

    assert_equal before, dialog.scripts.length
    assert_equal 1, PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART).length
    UI.run_timers

    published = dialog.scripts.drop(before).map { |script| decode(script).fetch("type") }
    result = messages(dialog, "action.result").last
    assert_equal %w[panel.delta action.result], published
    assert_equal ["a:create:1", @session.id], result.values_at("request_id", "session")
    assert_equal %w[completed committed], result.fetch("outcome").values_at("status", "effect")
    delta = messages(dialog, "panel.delta").last
    assert_equal [true, result.dig("outcome", "revision"), result.fetch("presentation_sequence")],
                 delta.values_at("authoritative", "revision", "presentation_sequence")
    assert_equal 1, @session.callers.count, "one panel caller for the session"
  end

  def test_each_panel_mutation_takes_the_next_sequence_so_none_is_mistaken_for_a_retry
    dialog = open_panel
    create(dialog, "r1")
    create(dialog, "r2")

    statuses = messages(dialog, "action.result").map { |result| result.dig("outcome", "status") }
    assert_equal %w[completed completed], statuses
    assert_equal 2, PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART).length
  end

  def test_a_waiting_result_keeps_the_outcome_the_action_returned
    dialog = open_panel
    outcome = PhComposer::Outcome.completed(:revision => @session.revision, :value => { "label" => +"Original" })
    PhComposer::API.stub(:invoke, outcome) { create(dialog, "r1", :wait => false) }
    outcome.dig("value", "label").replace("Changed before publication")
    assert_empty messages(dialog, "action.result")

    UI.run_timers

    assert_equal "Original", messages(dialog, "action.result").last.dig("outcome", "value", "label")
  end

  # REVIEW F04: a reply lost after the commit. Check status answers the retained outcome under the original
  # request id and runs nothing again.
  def test_check_status_answers_a_committed_change_without_running_it_again
    dialog = open_panel
    create(dialog, "r1")
    revision = @session.revision
    before = dialog.scripts.length

    send_message(dialog, "action.status", "request_id" => "r1", "session" => @session.id)
    UI.run_timers

    published = dialog.scripts.drop(before).map { |script| decode(script).fetch("type") }
    assert_equal %w[panel.delta action.result], published
    result = messages(dialog, "action.result").last
    assert_equal "r1", result.fetch("request_id")
    assert_equal %w[completed committed], result.fetch("outcome").values_at("status", "effect")
    assert_equal revision, @session.revision
    assert_equal 1, PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART).length
  end

  # A request lost before execution: messages arrive in order, so an id never tracked never ran.
  def test_check_status_for_a_request_the_host_never_received_says_nothing_ran
    dialog = open_panel

    send_message(dialog, "action.status", "request_id" => "lost", "session" => @session.id)
    UI.run_timers

    outcome = messages(dialog, "action.result").last.fetch("outcome")
    assert_equal %w[refused request.not_received none], outcome.values_at("status", "code", "effect")
    assert_equal 0, PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART).length
  end

  def test_check_status_keeps_a_waiting_admission_refusal_before_the_outcome_is_unavailable
    dialog = open_panel
    revision = @session.revision
    @session.stub(:gesture_reason, "Move is in progress.") { create(dialog, "busy", :wait => false) }
    assert_empty messages(dialog, "action.result")

    send_message(dialog, "action.status", "request_id" => "busy", "session" => @session.id)
    UI.run_timers

    results = messages(dialog, "action.result")
    assert_equal 1, results.length
    first = results.first
    assert_equal ["busy", 2], first.values_at("request_id", "presentation_sequence")
    assert_equal %w[busy session.busy none], first.fetch("outcome").values_at("status", "code", "effect")
    assert_equal revision, @session.revision
    assert_empty PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART)

    send_message(dialog, "action.status", "request_id" => "busy", "session" => @session.id)
    UI.run_timers

    last = messages(dialog, "action.result").last
    assert_equal ["busy", 3], last.values_at("request_id", "presentation_sequence")
    assert_equal %w[refused request.outcome_unavailable unknown],
                 last.fetch("outcome").values_at("status", "code", "effect")
  end

  def test_a_status_reply_in_progress_cannot_settle_a_reopened_pages_request_with_the_same_id
    dialog = open_panel
    create(dialog, "same-id")
    replacement = nil
    write = dialog.method(:execute_script)
    deliver = ->(script) do
      write.call(script)
      next unless decode(script).fetch("type") == "panel.delta"

      Panel.reopen
      replacement = open_panel
      create(replacement, "same-id")
      Panel.notice(@session, "For the current page.", :info)
    end
    dialog.stub(:execute_script, deliver) do
      send_message(dialog, "action.status", "request_id" => "same-id", "session" => @session.id)
      UI.run_timers
    end

    assert_equal 1, messages(dialog, "action.result").length
    assert_equal 1, messages(replacement, "action.result").length
    result = messages(replacement, "action.result").last
    assert_equal "same-id", result.fetch("request_id")
    assert_equal @session.revision, result.dig("outcome", "revision")
    assert_equal "For the current page.", messages(replacement, "panel.notice").last.fetch("message")
  end

  # Once an id has been dropped to keep the map bounded, a missing one may have run.
  def test_check_status_after_ids_were_dropped_does_not_claim_nothing_ran
    dialog = open_panel
    (PhComposer::PanelRequests::MAX_TRACKED + 1).times { |index| create(dialog, "r#{index}") }

    send_message(dialog, "action.status", "request_id" => "r0", "session" => @session.id)
    UI.run_timers

    outcome = messages(dialog, "action.result").last.fetch("outcome")
    assert_equal %w[refused request.outcome_unavailable unknown], outcome.values_at("status", "code", "effect")
  end

  # A reopened page numbers its ids from the start again; its first id is not the old page's.
  def test_a_reloaded_page_never_reads_an_earlier_pages_outcome
    dialog = open_panel
    create(dialog, "r1")
    send_message(dialog, "panel.ready", {})

    send_message(dialog, "action.status", "request_id" => "r1", "session" => @session.id,
                                          "expected_revision" => @session.revision)
    UI.run_timers

    outcome = messages(dialog, "action.result").last.fetch("outcome")
    assert_equal %w[refused request.not_received], outcome.values_at("status", "code")
  end

  def test_check_status_after_the_outcome_expired_keeps_the_effect_unknown
    dialog = open_panel
    now = 1000.0
    @session.outcomes.clock = -> { now }
    create(dialog, "r1")
    now += PhComposer::OutcomeStore::LIFETIME_SECONDS + 1

    send_message(dialog, "action.status", "request_id" => "r1", "session" => @session.id)
    UI.run_timers

    outcome = messages(dialog, "action.result").last.fetch("outcome")
    assert_equal %w[refused request.outcome_unavailable unknown], outcome.values_at("status", "code", "effect")
  end

  # REVIEW F02: a page failure reaches the Ruby log as a bounded record of fixed fields.
  def test_a_page_failure_is_logged_with_its_section_class_and_frames_and_nothing_else
    dialog = open_panel
    frames = [{ "file" => "html/panel.js", "line" => 270, "method" => "renderSection" }]

    send_message(dialog, "panel.diagnostic", "event" => "panel_render_failed", "section" => "test.fixture.list",
                                             "error_class" => "TypeError", "frames" => frames)
    send_message(dialog, "panel.diagnostic", "event" => "chosen_by_page", "section" => nil,
                                             "error_class" => "TypeError", "frames" => [])
    send_message(dialog, "panel.diagnostic", "event" => "panel_uncaught_error", "section" => "Zone North",
                                             "error_class" => "Zone North", "frames" => [{ "file" => "/Users/x" }])

    logged = PhComposer::Diagnostics.tail.map { |line| JSON.parse(line) }.select do |line|
      line.fetch("event").start_with?("panel_")
    end
    assert_equal %w[panel_render_failed panel_uncaught_error], logged.map { |line| line.fetch("event") }
    assert_equal ["test.fixture", "TypeError", frames], logged.first.values_at("stage", "error_class", "frames"),
                 "a section is named by the registered feature that owns it"
    assert_equal [nil, nil, []], logged.last.values_at("stage", "error_class", "frames"), "unaccepted values drop"
    assert_empty messages(dialog, "panel.failure")
  end

  def test_a_content_security_policy_violation_is_logged_as_its_fixed_event_and_class
    dialog = open_panel
    send_message(dialog, "panel.diagnostic", "event" => "panel_csp_violation", "section" => nil,
                                             "error_class" => "SecurityPolicyViolation", "frames" => [])

    logged = PhComposer::Diagnostics.tail.map { |line| JSON.parse(line) }.select do |line|
      line.fetch("event") == "panel_csp_violation"
    end
    rows = logged.map { |line| line.values_at("stage", "error_class", "frames") }
    assert_equal [[nil, "SecurityPolicyViolation", []]], rows
  end

  # A view command carries no expected revision, because it changes no record. The snapshot still
  # follows it, so a section reading what it changed repaints.
  def test_a_query_answers_without_snapshot_or_model_operation_and_rejects_other_sessions
    dialog = open_panel
    before = dialog.scripts.length
    operations = @model.operations.length
    send_message(dialog, "query.invoke", "request_id" => "a:read:1", "session" => @session.id,
                                         "name" => "test.fixture.total_length", "params" => {})
    assert_equal ["query.result"], dialog.scripts.drop(before).map { |script| decode(script).fetch("type") }
    result = messages(dialog, "query.result").last
    assert_equal ["a:read:1", @session.id], result.values_at("request_id", "session")
    assert_equal "completed", result.dig("outcome", "status")
    assert_equal operations, @model.operations.length
    send_message(dialog, "query.invoke", "request_id" => "a:read:2", "session" => "other",
                                         "name" => "test.fixture.total_length", "params" => {})
    assert_equal "session.inactive", messages(dialog, "query.result").last.dig("outcome", "code")
  end

  def test_registered_file_export_uses_export_grant_without_mutating_or_refreshing_model
    feature = Module.new do
      def self.install(registry)
        scope = registry.feature("test.file_export", :contract_version => 1)
        scope.file_export("test.file_export.write",
                          :description => "Synthetic file command.",
                          :params => { "type" => "object", "properties" => {},
                                       "required" => [], "additionalProperties" => false },
                          :result => { "type" => "object", "properties" => {}, "required" => [],
                                       "additionalProperties" => false }, :refuses => []) { |_request| {} }
      end
    end
    PhComposer::Registry.install([feature])
    dialog = open_panel
    before = dialog.scripts.length
    operations = @model.operations.length
    send_message(dialog, "file_export.invoke", "request_id" => "a:file:1", "session" => @session.id,
                                               "name" => "test.file_export.write", "params" => {})
    assert_equal ["file_export.result"], dialog.scripts.drop(before).map { |script| decode(script).fetch("type") }
    result = messages(dialog, "file_export.result").last
    assert_equal ["a:file:1", @session.id], result.values_at("request_id", "session")
    assert_equal "completed", result.dig("outcome", "status")
    assert_equal "none", result.dig("outcome", "effect")
    assert_equal operations, @model.operations.length
    send_message(dialog, "file_export.invoke", "request_id" => "a:file:2", "session" => "other",
                                               "name" => "test.file_export.write", "params" => {})
    assert_equal "session.inactive", messages(dialog, "file_export.result").last.dig("outcome", "code")
  end

  def test_a_view_command_answers_after_the_snapshot_and_leaves_the_revision_alone
    dialog = open_panel
    before = dialog.scripts.length
    revision = @session.revision

    send_message(dialog, "view.invoke", "request_id" => "a:look:1", "session" => @session.id,
                                        "name" => "test.fixture.look", "params" => { "count" => 1 })

    published = dialog.scripts.drop(before).map { |script| decode(script).fetch("type") }
    result = messages(dialog, "view.result").last
    assert_equal %w[panel.delta view.result], published
    assert_equal ["a:look:1", @session.id], result.values_at("request_id", "session")
    assert_equal "completed", result.dig("outcome", "status")
    delta = messages(dialog, "panel.delta").last
    assert_equal delta.fetch("presentation_sequence"), result.fetch("presentation_sequence")
    refute delta.key?("authoritative")
    refute delta.fetch("sections").key?("ph_composer.zones.overview")
    assert_equal revision, @session.revision
  end

  # Changing the selection raises a host event that would schedule a second identical snapshot; one
  # viewport click is one Model read.
  def test_a_view_command_that_changed_the_selection_leaves_no_second_snapshot_queued
    dialog = open_panel
    before = dialog.scripts.length

    send_message(dialog, "view.invoke", "request_id" => "a:look:1", "session" => @session.id,
                                        "name" => "test.fixture.look", "params" => { "count" => 1 })

    refute_predicate @session.refresh, :pending?
    assert_equal 1, dialog.scripts.drop(before).map { |script| decode(script).fetch("type") }
                          .count("panel.delta")
  end

  def test_a_view_command_received_during_result_delivery_does_not_deliver_the_first_result_again
    dialog = open_panel
    write = dialog.method(:execute_script)
    delivered_first = false
    deliver = lambda do |script|
      write.call(script)
      next if delivered_first || decode(script).fetch("type") != "view.result"

      delivered_first = true
      look(dialog, "second")
    end
    dialog.stub(:execute_script, deliver) { look(dialog, "first") }
    UI.run_timers

    assert_equal [["first", 2], ["second", 3]], messages(dialog, "view.result").map { |result|
      result.values_at("request_id", "presentation_sequence")
    }
    assert_equal [2, 3], messages(dialog, "panel.delta").map { |delta| delta.fetch("presentation_sequence") }
  end

  def test_a_result_delivery_that_raises_after_nested_publication_can_retry_after_focus
    dialog = open_panel
    write = dialog.method(:execute_script)
    failed_first = false
    deliver = lambda do |script|
      reply = decode(script)
      if !failed_first && reply.fetch("type") == "view.result"
        failed_first = true
        look(dialog, "second")
        raise IOError, "Panel delivery failed"
      end
      write.call(script)
    end
    dialog.stub(:execute_script, deliver) { look(dialog, "first") }
    UI.run_timers
    assert_equal ["second"], messages(dialog, "view.result").map { |result| result.fetch("request_id") }

    send_message(dialog, "panel.focus", {})
    UI.run_timers

    assert_equal [["second", 3], ["first", 4]], messages(dialog, "view.result").map { |result|
      result.values_at("request_id", "presentation_sequence")
    }
  end

  def test_approving_a_library_from_the_panel_answers_after_the_setup_delta
    dialog = open_panel
    params = { "label" => "Test library" }
    Dir.mktmpdir do |directory|
      UI.stub(:select_directory, directory) do
        send_message(dialog, "setup.invoke", "request_id" => "a:setup:1", "session" => @session.id,
                                             "name" => "ph_composer.locations.approve_folder", "params" => params)
      end
    end

    assert_equal %w[panel.delta setup.result], dialog.scripts.drop(1).map { |script| decode(script).fetch("type") }
    result = messages(dialog, "setup.result").last
    delta = messages(dialog, "panel.delta").last
    assert_equal ["a:setup:1", @session.id, 2], result.values_at("request_id", "session", "presentation_sequence")
    assert_equal "completed", result.dig("outcome", "status")
    assert_equal @session.revision, delta.fetch("revision")
    assert_equal [result.dig("outcome", "value", "id")],
                 delta.dig("sections", "ph_composer.locations.approved", "value", "locations").map { |row|
                   row.fetch("id")
                 }
    refute delta.key?("authoritative")
    refute delta.fetch("sections").key?("ph_composer.zones.overview")
  end

  # A section reading through a busy session refuses with the same reason, so republishing would
  # replace every section's good data with that refusal.
  def test_a_refused_view_command_publishes_no_snapshot
    dialog = open_panel
    work = Struct.new(:pending?).new(true)
    @session.feature_state(:api_test) { work }
    before = dialog.scripts.length

    send_message(dialog, "view.invoke", "request_id" => "a:look:1", "session" => @session.id,
                                        "name" => "test.fixture.look", "params" => { "count" => 1 })

    published = dialog.scripts.drop(before).map { |script| decode(script).fetch("type") }
    assert_equal ["view.result"], published
    assert_equal "busy", messages(dialog, "view.result").last.dig("outcome", "status")
  end

  def test_a_view_command_for_a_model_the_panel_no_longer_shows_is_refused
    dialog = open_panel

    send_message(dialog, "view.invoke", "request_id" => "a:look:1", "session" => "another-session",
                                        "name" => "test.fixture.look", "params" => { "count" => 1 })

    assert_equal %w[refused session.inactive],
                 messages(dialog, "view.result").last.fetch("outcome").values_at("status", "code")
  end

  def test_an_action_against_an_older_revision_is_refused_and_writes_nothing
    dialog = open_panel
    stale = @session.revision
    create(dialog, "r1")
    operations = @model.operations.length

    send_message(dialog, "action.invoke", "request_id" => "r2", "session" => @session.id,
                                          "name" => "test.fixture.create", "params" => parts(1),
                                          "expected_revision" => stale)
    UI.run_timers

    outcome = messages(dialog, "action.result").last.fetch("outcome")
    assert_equal %w[refused revision.stale none], outcome.values_at("status", "code", "effect")
    assert_equal operations, @model.operations.length
  end

  def test_an_action_for_a_model_the_panel_no_longer_shows_is_refused_and_writes_nothing
    dialog = open_panel
    other = Sketchup::Model.new
    Sketchup.active_model = other
    other_session = PhComposer::Sessions.for(other)
    operations = @model.operations.length

    send_message(dialog, "action.invoke", "request_id" => "r1", "session" => @session.id,
                                          "name" => "test.fixture.create", "params" => parts(1),
                                          "expected_revision" => @session.revision)

    result = messages(dialog, "action.result").last
    assert_equal @session.id, result.fetch("session")
    assert_equal %w[refused session.inactive none], result.fetch("outcome").values_at("status", "code", "effect")
    assert_match(/Nothing was written\.\z/, result.dig("outcome", "message"))
    assert_equal operations, @model.operations.length
    assert_equal other_session.id, messages(dialog, "panel.snapshot").last.fetch("session"),
                 "the page is brought up to the Model it should show"
    assert_equal ["warning", other_session.id], messages(dialog, "panel.notice").last.values_at("tone", "session"),
                 "and told why its change was not applied"
  end

  def test_the_undo_shortcut_steps_native_undo_and_redo_for_the_shown_model_only
    dialog = open_panel
    steps = []
    Sketchup.stub(:undo, -> { steps << :undo }) do
      Sketchup.stub(:redo, -> { steps << :redo }) do
        send_message(dialog, "panel.undo", "session" => "another-session")
        send_message(dialog, "panel.undo", "session" => @session.id)
        send_message(dialog, "panel.redo", "session" => @session.id)
        @session.stub(:busy_reason, "Another change to this Model is still running.") do
          send_message(dialog, "panel.undo", "session" => @session.id)
        end
        Sketchup.active_model = Sketchup::Model.new
        send_message(dialog, "panel.undo", "session" => @session.id)
      end
    end
    assert_equal %i[undo redo], steps, "an older page's, a busy session's or another Model's reaches nothing"
  end

  # Closing the active document fires no callback, so the panel learns of it from the next request or focus.
  def test_once_the_shown_model_closes_a_request_shows_no_model_and_focus_shows_the_next
    dialog = open_panel
    Sketchup.active_model = nil
    create(dialog, "c1")
    refused = messages(dialog, "action.result").last.fetch("outcome")
    assert_equal ["session.inactive", "#{PhComposer::PanelPresence::CLOSED} Nothing was written."],
                 refused.values_at("code", "message")
    assert_nil messages(dialog, "panel.snapshot").last.fetch("session"), "the panel shows no Model"
    before = messages(dialog, "panel.snapshot").length
    dialog.fire("ph_composer_message", envelope("panel.focus", {}))
    assert_equal before, messages(dialog, "panel.snapshot").length, "still none to show: nothing new"
    other = Sketchup::Model.new
    Sketchup.active_model = other
    dialog.fire("ph_composer_message", envelope("panel.focus", {}))
    assert_equal PhComposer::Sessions.for(other).id, messages(dialog, "panel.snapshot").last.fetch("session")
    Sketchup.active_model = nil
    dialog.fire("ph_composer_message", envelope("panel.focus", {}))
    before = messages(dialog, "panel.snapshot").length
    dialog.fire("ph_composer_message", envelope("panel.ready", {}))
    assert_equal before + 1, messages(dialog, "panel.snapshot").length, "a reloaded page learns there is none"
    assert_nil messages(dialog, "panel.snapshot").last.fetch("session")
  end

  def test_a_new_model_that_becomes_active_repaints_the_panel_without_an_activation_event
    dialog = open_panel
    other = Sketchup::Model.new
    Sketchup.active_model = other
    other_session = PhComposer::Sessions.for(other)

    UI.run_timers
    assert_equal other_session.id, messages(dialog, "panel.snapshot").last.fetch("session")
  end

  # ------------------------------------------------------------------ a switch no callback announced

  def test_an_open_panel_follows_a_model_switch_that_arrives_with_no_callback
    dialog = open_panel
    other = PhComposer::Sessions.for(Sketchup::Model.new)
    UI.run_timers
    activations = []
    unsubscribe = PhComposer::Sessions.on_host_event(:model_activated) { |session| activations << session.id }
    before = messages(dialog, "panel.snapshot").length

    Sketchup.active_model = other.model
    3.times { UI.run_timers }

    shown = messages(dialog, "panel.snapshot").drop(before).map { |snapshot| snapshot.fetch("session") }
    assert_equal [other.id], shown, "one snapshot however many ticks follow"
    assert_equal [other.id], activations, "features hear the switch once"
  ensure
    unsubscribe&.call
  end

  def test_a_return_to_the_first_model_before_the_next_tick_is_followed
    dialog = open_panel
    other = PhComposer::Sessions.for(Sketchup::Model.new)
    UI.run_timers
    resync = -> { send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1) }
    [-> { create(dialog, "between-ticks", :wait => false) }, resync].each do |ask|
      Sketchup.active_model = other.model
      ask.call
      assert_equal other.id, messages(dialog, "panel.snapshot").last.fetch("session")

      Sketchup.active_model = @model
      UI.run_timers
      assert_equal @session.id, messages(dialog, "panel.snapshot").last.fetch("session")
    end
  end

  def test_a_return_to_the_first_model_while_the_page_is_being_sent_the_other_is_followed
    dialog = open_panel
    other = PhComposer::Sessions.for(Sketchup::Model.new)
    UI.run_timers
    Sketchup.active_model = other.model
    deliver = dialog.method(:execute_script)
    return_during_delivery = lambda do |script|
      deliver.call(script)
      Sketchup.active_model = @model if decode(script).dig("payload", "session") == other.id
    end

    dialog.stub(:execute_script, return_during_delivery) { create(dialog, "stale", :wait => false) }
    UI.run_timers

    shown = messages(dialog, "panel.snapshot").map { |snapshot| snapshot.fetch("session") }
    assert_equal [@session.id, other.id, @session.id], shown
  end

  def test_a_switch_the_callback_announced_is_not_reported_again
    dialog = open_panel
    other = PhComposer::Sessions.for(Sketchup::Model.new)
    UI.run_timers
    Sketchup.active_model = other.model
    PhComposer::HostObservers::AppObserver.new.onActivateModel(other.model)
    sent = dialog.scripts.length

    UI.run_timers

    assert_equal other.id, messages(dialog, "panel.snapshot").last.fetch("session")
    assert_equal sent, dialog.scripts.length
  end

  def test_closing_the_last_model_shows_no_model_with_or_without_the_callback
    dialog = open_panel
    @model.close
    Sketchup.active_model = nil
    PhComposer::HostObservers::AppObserver.new.onActivateModel(nil)
    assert_nil messages(dialog, "panel.snapshot").last.fetch("session")

    Sketchup.active_model = Sketchup::Model.new
    UI.run_timers
    refute_nil messages(dialog, "panel.snapshot").last.fetch("session")
    Sketchup.active_model = nil
    UI.run_timers
    assert_nil messages(dialog, "panel.snapshot").last.fetch("session")
  end

  def test_nothing_watches_the_active_model_while_the_panel_is_closed_or_hidden
    assert_empty model_watches
    dialog = open_panel
    assert_equal 1, model_watches.length
    visibility(dialog, "hidden")
    assert_empty model_watches

    other = PhComposer::Sessions.for(Sketchup::Model.new)
    Sketchup.active_model = other.model
    UI.run_timers
    refute_equal other.id, messages(dialog, "panel.snapshot").last.fetch("session")
    visibility(dialog, "visible")
    UI.run_timers
    assert_equal other.id, messages(dialog, "panel.snapshot").last.fetch("session")
    assert_equal 1, model_watches.length

    dialog.fire("ph_composer_message", envelope("panel.ready", {}))
    assert_equal 1, model_watches.length, "a reloaded page keeps the one watch"
    dialog.close
    assert_empty model_watches
  end

  def test_a_write_from_a_panel_the_switch_has_not_reached_is_refused
    dialog = open_panel
    other = PhComposer::Sessions.for(Sketchup::Model.new)
    revisions = [@session, other].map(&:revision)
    Sketchup.active_model = other.model

    create(dialog, "stale")

    outcome = messages(dialog, "action.result").last.fetch("outcome")
    assert_equal ["session.inactive", "none"], outcome.values_at("code", "effect")
    assert_equal revisions, [@session, other].map(&:revision)
    shown = messages(dialog, "panel.snapshot").map { |snapshot| snapshot.fetch("session") }
    assert_equal [@session.id, other.id], shown, "the new Model is read and sent in full once"
  end

  def test_a_feature_that_fails_on_a_switch_changes_neither_the_refusal_nor_what_the_panel_shows
    dialog = open_panel
    other = PhComposer::Sessions.for(Sketchup::Model.new)
    third = PhComposer::Sessions.for(Sketchup::Model.new)
    UI.run_timers
    unsubscribe = PhComposer::Sessions.on_host_event(:model_activated) { |_session| raise "feature bug" }
    Sketchup.active_model = other.model

    assert_raises(RuntimeError) { create(dialog, "stale", :wait => false) }
    outcome = messages(dialog, "action.result").last.fetch("outcome")
    assert_equal ["session.inactive", "none"], outcome.values_at("code", "effect")

    Sketchup.active_model = third.model
    assert_raises(RuntimeError) { UI.run_timers }
    assert_equal third.id, messages(dialog, "panel.snapshot").last.fetch("session")
  ensure
    unsubscribe&.call
  end

  # ------------------------------------------------------------------ failures while answering

  def test_a_section_that_fails_to_read_reports_itself_and_the_action_result_still_arrives
    PhComposer::Registry.install([BrokenSectionFeature])
    dialog = open_panel
    create(dialog, "r1")

    snapshot = messages(dialog, "panel.delta").last
    assert_equal "failed", snapshot.dig("sections", "test.broken.section", "status")
    assert_equal "completed", snapshot.dig("sections", "test.fixture.parts", "status"), "other sections unaffected"
    assert_equal %w[r1 completed], messages(dialog, "action.result").last.then { |result|
      [result.fetch("request_id"), result.dig("outcome", "status")]
    }
  end

  def test_an_unexpected_error_still_answers_the_request_that_is_waiting
    dialog = open_panel
    PhComposer::API.stub(:invoke, ->(**) { raise "dispatcher bug" }) { create(dialog, "r1") }
    PhComposer::Preferences.stub(:set, ->(*, **) { raise IOError, "store unavailable" }) do
      send_message(dialog, "preferences.set", "request_id" => "p1", "key" => "unit_system", "value" => "IP")
    end

    outcome = messages(dialog, "action.result").last
    assert_equal ["r1", "failed", "unknown"], [outcome.fetch("request_id")] + outcome.fetch("outcome").values_at(
      "status", "effect"
    ), "a failure the panel cannot account for never claims the Model is unchanged"
    assert_equal %w[p1 failed], messages(dialog, "preferences.result").last.values_at("request_id", "status")
  end

  def test_a_missing_development_script_does_not_keep_the_first_snapshot_from_the_page
    Panel.add_development_script("/nonexistent/editor.js")
    dialog = open_panel

    assert_equal 1, messages(dialog, "panel.snapshot").length
  end

  # ------------------------------------------------------------------ lifecycle

  def test_a_closed_panels_page_is_ignored_and_reopening_starts_a_new_page
    dialog = open_panel
    dialog.close
    refute Panel.open?

    dialog.fire("ph_composer_message", envelope("action.invoke", "request_id" => "late", "session" => @session.id,
                                                                 "name" => "test.fixture.create", "params" => parts(1),
                                                                 "expected_revision" => @session.revision))
    reopened = open_panel

    refute_same dialog, reopened
    assert_empty messages(dialog, "action.result"), "nothing reaches a closed page"
    assert_equal 0, PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART).length
  end

  def test_a_host_change_refreshes_the_open_panel_once_the_coalesced_timer_runs
    dialog = open_panel
    @model.start_operation("External", true)
    @model.commit_operation

    UI.run_timers
    assert_equal 1, messages(dialog, "panel.snapshot").length
    deltas = messages(dialog, "panel.delta")
    assert_equal 1, deltas.length
    assert_equal [1, 2, @session.revision, true],
                 deltas.first.values_at("base_sequence", "presentation_sequence", "revision", "authoritative")
    assert_matches_resync(dialog)
  end

  def test_a_same_model_save_reads_all_sections_and_transfers_only_changed_outcomes_at_the_same_revision
    @model.path = File.join(Dir.tmpdir, "panel-save", "house.skp")
    dialog = open_panel
    @model.selection.add(@model.entities.add_group)
    UI.run_timers
    revision = @session.revision
    generation = @session.panel_generations.model_generation

    count_snapshot_builds do |builds|
      @model.save_copy(File.join(Dir.tmpdir, "panel-recovery.skp"))
      UI.run_timers
      assert_equal [PhComposer::Registry.current.panel_sections.map(&:name)], builds
    end

    assert_equal generation + 1, @session.panel_generations.model_generation
    shown = messages(dialog, "panel.delta").last
    assert_equal [2, 3, revision, true],
                 shown.values_at("base_sequence", "presentation_sequence", "revision", "authoritative")
    refute shown.fetch("sections").key?("ph_composer.zones.faces.faces")
    assert_matches_resync(dialog)
  end

  def test_save_as_with_the_same_file_name_starts_a_new_full_presentation
    @model.path = File.join(Dir.tmpdir, "original", "house.skp")
    dialog = open_panel
    @model.save(File.join(Dir.tmpdir, "copy", "house.skp"))
    UI.run_timers

    shown = messages(dialog, "panel.snapshot").last
    assert_equal ["house.skp", 2], shown.values_at("file_name", "presentation_sequence")
    assert_empty messages(dialog, "panel.delta")
  end

  def test_authoritative_refresh_preserves_whole_failed_sections_without_a_revision_stamp
    name = "test.fixture.parts"
    original = PhComposer::Snapshot.method(:section_outcome)
    refusal = PhComposer::Outcome.refused("fixture.denied", "Refused", :revision => nil)
    read = ->(query, section) { section.name == name ? refusal : original.call(query, section) }
    PhComposer::Snapshot.stub(:section_outcome, read) do
      dialog = open_panel
      commit_native_edit
      UI.run_timers

      shown = messages(dialog, "panel.delta").last
      assert shown.fetch("authoritative")
      assert_equal refusal, shown.dig("sections", name)
      assert_matches_resync(dialog)
    end
  end

  def test_a_resync_delivered_during_a_compact_refresh_remains_the_current_base
    dialog = open_panel
    deliver = dialog.method(:execute_script)
    reenter = lambda do |script|
      deliver.call(script)
      next unless decode(script).dig("payload", "authoritative")

      send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    end
    dialog.stub(:execute_script, reenter) do
      commit_native_edit
      UI.run_timers
    end

    assert_equal [1, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    @model.selection.add(@model.entities.add_group)
    UI.run_timers
    assert_equal [3, 4], messages(dialog, "panel.delta").last.values_at("base_sequence", "presentation_sequence")
  end

  def test_an_unversioned_refresh_rereads_context_and_undeclared_sections_in_the_same_snapshot
    dialog = open_panel
    inventory = "ph_composer.zones.overview"
    legacy = "test.fixture.parts"
    with_grouped_sections do |sections|
      commit_native_edit
      run_until_section(sections, legacy)
      assert_includes sections, inventory
      assert_equal 1, messages(dialog, "panel.snapshot").length
      generation = @session.panel_generations.model_generation

      @session.request_refresh
      UI.run_timers

      assert_equal generation, @session.panel_generations.model_generation
      assert_equal 1, sections.count(inventory)
      assert_equal 2, sections.count(legacy)
      assert_equal [@session.revision, 1, 2, true],
                   messages(dialog, "panel.delta").last.values_at("revision", "base_sequence",
                                                                  "presentation_sequence", "authoritative")
      assert_matches_resync(dialog)
    end
  end

  def test_repeated_native_selection_changes_preserve_model_reads_and_publish_latest_context
    face = Sketchup::Face.new(111)
    @model.entities << face
    dialog = open_panel
    inventory = "ph_composer.zones.overview"
    selection = "ph_composer.zones.faces.selection_change"
    with_grouped_sections do |sections|
      commit_native_edit
      run_until_section(sections, selection)
      assert_includes sections, inventory
      edit_revision = @session.revision

      5.times do |index|
        index.even? ? @model.selection.add(face) : @model.selection.clear
        2.times { UI.run_next_timer }
        assert_equal 1, dialog.scripts.length
      end
      run_until_section(sections, selection, :count => 2)
      @model.selection.clear
      @model.selection.add(face)
      UI.run_timers

      assert_equal [1, 3], [sections.count(inventory), sections.count(selection)]
      shown = messages(dialog, "panel.delta").last
      assert_equal [edit_revision, 1, 2, true],
                   shown.values_at("revision", "base_sequence", "presentation_sequence", "authoritative")
      assert_equal PhComposer::Zones::Faces::Selection.generation(@session).value,
                   shown.dig("sections", selection, "value", "generation")
      assert_equal "target.wrong_zone", shown.dig("sections", "ph_composer.zones.faces.selected", "code")
      assert_matches_resync(dialog)
    end
  end

  def test_a_second_native_edit_discards_model_reads_and_only_publishes_the_new_revision
    dialog = open_panel
    inventory = "ph_composer.zones.overview"
    with_grouped_sections do |sections|
      commit_native_edit
      run_until_section(sections, inventory)
      commit_native_edit
      UI.run_timers

      assert_equal 2, sections.count(inventory)
      assert_equal 1, messages(dialog, "panel.snapshot").length
      assert_equal [[1, 3, @session.revision, true]], sent_updates(dialog)
      assert_matches_resync(dialog)
    end
  end

  def test_a_save_discards_in_progress_model_reads_at_the_same_revision
    @model.path = File.join(Dir.tmpdir, "panel-save", "house.skp")
    dialog = open_panel
    inventory = "ph_composer.zones.overview"
    with_grouped_sections do |sections|
      commit_native_edit
      run_until_section(sections, inventory)
      revision = @session.revision
      @model.save_copy(File.join(Dir.tmpdir, "panel-recovery.skp"))
      UI.run_timers

      assert_equal revision, @session.revision
      assert_equal 2, sections.count(inventory)
      assert_equal 1, messages(dialog, "panel.snapshot").length
      assert_equal [[1, 3, revision, true]], sent_updates(dialog)
    end
  end

  def test_hiding_during_grouped_reads_stops_background_work_until_restore
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    with_grouped_sections do |sections|
      commit_native_edit
      run_first_section(sections)
      visibility(dialog, "hidden")
      commit_native_edit
      UI.run_timers

      assert_equal 1, sections.length
      assert_equal 1, dialog.scripts.length

      visibility(dialog, "visible")
      UI.run_timers

      assert_equal 1, messages(dialog, "panel.snapshot").length
      assert_equal [[1, 3, @session.revision, true]], sent_updates(dialog)
      assert_equal 2, sections.count(sections.first)
    end
  end

  def test_a_native_route_waits_for_the_grouped_snapshot_canceled_by_hiding
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    with_grouped_sections do |sections|
      commit_native_edit
      run_first_section(sections)
      visibility(dialog, "hidden")
      Panel.open_at(@session, "test.fixture", { "record" => "new" })
      UI.run_timers
      assert_empty messages(dialog, "panel.navigate")

      visibility(dialog, "visible")
      UI.run_timers

      replies = dialog.scripts.drop(1).map { |script| decode(script) }
      assert_equal %w[panel.delta panel.navigate], replies.map { |reply| reply.fetch("type") }
      assert_equal [[1, 3, @session.revision, true]], sent_updates(dialog)
      assert_equal @session.revision, replies.first.dig("payload", "revision")
      assert_equal "new", replies.last.dig("payload", "intent", "record")
    end
  end

  def test_a_native_route_waits_when_a_stale_grouped_turn_runs_before_the_pending_refresh
    dialog = open_panel
    with_grouped_sections do |sections|
      commit_native_edit
      run_first_section(sections)
      stale_turn = UI.timer_intervals.keys.last
      commit_native_edit
      assert UI.run_timer(stale_turn)
      assert @session.refresh.pending?
      Panel.open_at(@session, "test.fixture", { "record" => "latest" })
      assert_empty messages(dialog, "panel.navigate")

      UI.run_timers

      replies = dialog.scripts.drop(1).map { |script| decode(script) }
      assert_equal %w[panel.delta panel.navigate], replies.map { |reply| reply.fetch("type") }
      assert_equal [[1, 3, @session.revision, true]], sent_updates(dialog)
      assert_equal @session.revision, replies.first.dig("payload", "revision")
      assert_equal "latest", replies.last.dig("payload", "intent", "record")
    end
  end

  def test_a_native_colour_by_menu_change_rereads_the_legend_without_restarting_model_reads
    PhComposer::Commands.install
    menu = UI.menu("Extensions").entries.last.entries.grep(UI::Menu).find { |item| item.name == "Colour by" }
    readout = menu.entries.grep(Array).assoc("Show Spaces").last
    dialog = open_panel
    legend = "ph_composer.colour_by.legend"
    with_grouped_sections do |sections|
      commit_native_edit
      run_timers_until(legend) { sections.include?(legend) }
      assert_includes sections, legend
      assert_equal 1, messages(dialog, "panel.snapshot").length
      readout.call
      UI.run_timers

      shown = messages(dialog, "panel.delta").last
      assert_equal [1, 2, true], shown.values_at("base_sequence", "presentation_sequence", "authoritative")
      assert_equal 1, sections.count("ph_composer.zones.overview")
      assert_equal 2, sections.count(legend)
      readouts = shown.dig("sections", legend, "value", "readouts")
      refute readouts.find { |row| row.fetch("name") == "ph_composer.spaces.show" }.fetch("on")
    end
  end

  def test_a_native_library_approval_rereads_approved_locations_without_restarting_model_reads
    menu = PhComposer::Registry.current.menu_items.fetch("ph_composer.locations.approve_destination_menu")
    dialog = open_panel
    section = "ph_composer.locations.approved"
    with_grouped_sections do |sections|
      commit_native_edit
      run_timers_until(section) { sections.include?(section) }
      assert_includes sections, section
      assert_equal 1, messages(dialog, "panel.snapshot").length

      destination = File.join(Dir.tmpdir, "snapshot-benchmark.hbjson")
      UI.stub(:savepanel, destination) { menu.handler.call(@session) }
      UI.run_timers

      shown = messages(dialog, "panel.delta").last
      assert_equal [1, 2, true], shown.values_at("base_sequence", "presentation_sequence", "authoritative")
      assert_equal 1, sections.count("ph_composer.zones.overview")
      assert_equal 2, sections.count(section)
      approvals = shown.dig("sections", section, "value", "locations")
      assert_equal ["Export destination 1"], approvals.map { |row| row.fetch("label") }
    end
  end

  def test_hiding_while_context_lookup_prunes_another_model_runs_no_background_queries
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    closed = PhComposer::Sessions.for(Sketchup::Model.new)
    detach = PhComposer::Sessions.on_host_event(:session_detached) do |session|
      visibility(dialog, "hidden") if session.equal?(closed)
    end

    commit_native_edit
    @session.refresh.cancel
    Panel.refresh(@session)
    queued = UI.timer_intervals.keys.last
    closed.model.close

    count_snapshot_builds do |builds|
      assert UI.run_timer(queued)
      assert_empty builds
      assert_equal 1, dialog.scripts.length

      visibility(dialog, "visible")
      UI.run_timers
      assert_equal 1, builds.length
    end
    assert_equal [[1, 3, @session.revision, true]], sent_updates(dialog)
  ensure
    detach&.call
  end

  def test_hiding_during_admission_of_a_later_slice_never_starts_its_handler
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    closed = PhComposer::Sessions.for(Sketchup::Model.new)
    detach = PhComposer::Sessions.on_host_event(:session_detached) do |session|
      visibility(dialog, "hidden") if session.equal?(closed)
    end
    registry = PhComposer::Registry.current
    name = registry.snapshot_sections.values.fetch(1).query
    original = registry.queries.fetch(name)
    calls = 0
    query = original.dup
    query.handler = lambda do |request|
      calls += 1
      original.handler.call(request)
    end

    registry.stub(:queries, registry.queries.merge(name => query)) do
      with_grouped_sections do |sections|
        commit_native_edit
        run_first_section(sections)
        calls = 0
        closed.model.close
        UI.run_timers

        assert_equal 2, sections.length
        assert_equal 0, calls
        assert_equal 1, messages(dialog, "panel.snapshot").length
      end
    end
  ensure
    detach&.call
  end

  def test_closing_the_model_during_grouped_reads_cannot_repaint_its_replacement
    dialog = open_panel
    with_grouped_sections do |sections|
      commit_native_edit
      run_first_section(sections)
      @model.close
      Sketchup.active_model = Sketchup::Model.new
      latest = PhComposer::Sessions.current
      send_message(dialog, "panel.focus", {})
      UI.run_timers

      snapshots = messages(dialog, "panel.snapshot")
      assert_equal [@session.id, latest.id], snapshots.map { |shown| shown.fetch("session") }
      assert_equal latest.revision, snapshots.last.fetch("revision")
    end
  end

  def test_stale_action_and_status_share_the_current_background_build_without_writing
    dialog = open_panel
    revision = @session.revision
    with_grouped_sections do |sections|
      commit_native_edit
      run_first_section(sections)

      send_message(dialog, "action.invoke", "request_id" => "action:1", "session" => @session.id,
                                            "name" => "test.fixture.create", "params" => parts(1),
                                            "expected_revision" => revision)
      send_message(dialog, "action.status", "request_id" => "action:1", "session" => @session.id)
      assert_equal 1, sections.length
      assert_empty messages(dialog, "action.result")
      UI.run_timers
      replies = dialog.scripts.map { |script| decode(script) }.drop(1)

      assert_equal %w[panel.delta action.result], replies.map { |message| message.fetch("type") }
      assert_equal [true, @session.revision], replies.first.fetch("payload").values_at("authoritative", "revision")
      assert_equal "revision.stale", replies.last.dig("payload", "outcome", "code")
      assert_empty PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART)
    end
  end

  def test_a_view_command_updates_context_before_a_shared_action_publication_and_both_results
    dialog = open_panel
    with_grouped_sections do |sections|
      create(dialog, "edit", :wait => false)
      run_first_section(sections)
      send_message(dialog, "view.invoke", "request_id" => "locate", "session" => @session.id,
                                          "name" => "test.fixture.look", "params" => { "count" => 1 })
      assert_equal 1, sections.length
      assert_empty messages(dialog, "action.result")
      assert_empty messages(dialog, "view.result")
      UI.run_timers
      assert_equal 0, sections.count("ph_composer.zones.overview")
    end

    replies = dialog.scripts.drop(1).map { |script| decode(script) }
    assert_equal %w[panel.delta action.result view.result], replies.map { |reply| reply.fetch("type") }
    assert_equal [2, 2, 2], replies.map { |reply| reply.dig("payload", "presentation_sequence") }
    assert replies.first.dig("payload", "authoritative")
    assert_equal @session.revision, replies.first.dig("payload", "revision")
    assert_equal ["edit", "locate"], replies.drop(1).map { |reply| reply.dig("payload", "request_id") }
  end

  def test_a_failed_action_delta_leaves_its_correlated_reply_waiting_until_focus_recovers
    dialog = open_panel
    create(dialog, "edit", :wait => false)
    dialog.stub(:execute_script, ->(_script) { raise IOError, "Panel delivery failed" }) { UI.run_timers }
    assert_empty messages(dialog, "action.result")

    send_message(dialog, "panel.focus", {})
    UI.run_timers

    replies = dialog.scripts.drop(1).map { |script| decode(script) }
    assert_equal %w[panel.snapshot action.result], replies.map { |reply| reply.fetch("type") }
    assert_equal [3, 3], replies.map { |reply| reply.dig("payload", "presentation_sequence") }
    result = replies.last.fetch("payload")
    assert_equal ["edit", "committed"], [result.fetch("request_id"), result.dig("outcome", "effect")]
    assert_equal 1, PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART).length
  end

  def test_a_preference_changed_during_action_delivery_queues_a_replacement_before_the_result
    dialog = open_panel
    write = dialog.method(:execute_script)
    preference_sent = false
    deliver = lambda do |script|
      write.call(script)
      next if preference_sent || decode(script).dig("payload", "authoritative") != true

      preference_sent = true
      send_message(dialog, "preferences.set", "request_id" => "units", "key" => "unit_system", "value" => "IP")
    end
    dialog.stub(:execute_script, deliver) { create(dialog, "edit") }

    replies = dialog.scripts.drop(1).map { |script| decode(script) }
    assert_equal %w[panel.delta preferences.result panel.snapshot action.result],
                 replies.map { |reply| reply.fetch("type") }
    assert_equal "IP", replies[2].dig("payload", "preferences", "unit_system")
    assert_equal [3, 3], replies.last(2).map { |reply| reply.dig("payload", "presentation_sequence") }
    assert_equal "edit", replies.last.dig("payload", "request_id")
  end

  def test_switching_models_discards_the_reply_for_an_action_already_applied_to_the_former_model
    dialog = open_panel
    create(dialog, "edit", :wait => false)
    other = Sketchup::Model.new
    Sketchup.active_model = other
    send_message(dialog, "panel.focus", {})
    UI.run_timers

    assert_equal PhComposer::Sessions.current.id, messages(dialog, "panel.snapshot").last.fetch("session")
    assert_empty messages(dialog, "action.result")
    assert_empty messages(dialog, "panel.notice")
    assert_equal 1, PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(PART).length
    assert_empty PhComposer::Records::Engine.new(other, PhComposer::Registry.current.catalog).ids(PART)
  end

  def test_an_action_during_first_open_waits_for_a_snapshot_of_its_commit
    dialog = Panel.show
    write = dialog.method(:execute_script)
    invoked = false
    deliver = ->(script) do
      write.call(script)
      unless invoked
        invoked = true
        create(dialog, "first", :wait => false)
      end
    end
    dialog.stub(:execute_script, deliver) { send_message(dialog, "panel.ready", {}) }
    assert_empty messages(dialog, "action.result")

    UI.run_timers

    snapshots = messages(dialog, "panel.snapshot")
    result = messages(dialog, "action.result").last
    assert_equal [1, 2], snapshots.map { |snapshot| snapshot.fetch("presentation_sequence") }
    assert_equal ["first", 2], result.values_at("request_id", "presentation_sequence")
    assert_equal @session.revision, snapshots.last.fetch("revision")
  end

  def test_resync_inside_a_background_query_discards_the_build_without_a_query_failure
    dialog = open_panel
    registry = PhComposer::Registry.current
    name = registry.snapshot_sections.fetch("test.fixture.parts").query
    original = registry.queries.fetch(name)
    interrupted = false
    query = original.dup
    query.handler = lambda do |request|
      if !interrupted && request.params["kind"] == PART
        interrupted = true
        send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
      end
      original.handler.call(request)
    end

    errors = []
    registry.stub(:queries, registry.queries.merge(name => query)) do
      PhComposer::Diagnostics.stub(:exception, ->(event, *) { errors << event }) do
        commit_native_edit
        UI.run_timers
      end
    end

    assert interrupted
    assert_empty errors
    assert_equal [1, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
    assert_equal "completed", messages(dialog, "panel.snapshot").last.dig("sections", "test.fixture.parts", "status")
    assert_empty messages(dialog, "panel.delta")
  end

  def test_a_line_commit_resets_the_quiet_period_without_reading_sections
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    now = 0.0
    Process.stub(:clock_gettime, ->(*) { now }) do
      count_snapshot_builds do |builds|
        @model.tools.use_native_tool("SketchTool", 1)
        commit_native_edit
        @session.refresh.cancel
        Panel.refresh(@session)
        first = UI.timer_intervals.keys.last
        assert_in_delta 0.300, UI.timer_intervals.fetch(first), 0.001

        now += 0.200
        @model.tools.use_native_tool("MoveTool", 0)
        @session.operating { commit_native_edit }
        @session.refresh.cancel
        Panel.refresh(@session)
        follow_up = UI.timer_intervals.keys.last
        assert_in_delta 0.100, UI.timer_intervals.fetch(follow_up), 0.001

        now += 0.050
        @model.tools.use_native_tool("SketchTool", 1)
        commit_native_edit
        @session.refresh.cancel
        Panel.refresh(@session)
        last = UI.timer_intervals.keys.last
        assert_in_delta 0.300, UI.timer_intervals.fetch(last), 0.001
        refute UI.run_timer(first)
        refute UI.run_timer(follow_up)
        assert_empty builds

        now += 0.301
        UI.run_timers
        assert_equal 1, builds.length
      end
    end
    assert_equal 1, messages(dialog, "panel.snapshot").length
    assert_equal [[1, 4, @session.revision, true]], sent_updates(dialog)
  end

  def test_a_notice_never_opens_the_panel_and_waits_for_it_to_show_that_model
    @session.notice("Checked 4 parts.", :tone => :info)
    refute Panel.open?

    dialog = open_panel
    assert_equal [{ "session" => @session.id, "message" => "Checked 4 parts.", "tone" => "info" }],
                 messages(dialog, "panel.notice")
  end

  def test_a_malformed_message_is_answered_with_a_failure_and_changes_nothing
    dialog = open_panel
    dialog.fire("ph_composer_message", "{not json")
    dialog.fire("ph_composer_message", envelope("action.invoke", "surprise" => true))

    assert_equal ["The panel message is not JSON.", "The action.invoke payload carries surprise."],
                 messages(dialog, "panel.failure").map { |failure| failure.fetch("message") }
  end

  # ------------------------------------------------------------------ preferences

  def test_a_display_preference_is_remembered_without_touching_the_model
    dialog = open_panel
    @model.instance_variable_set(:@modified, false)
    revision = @session.revision
    operations = @model.operations.length

    send_message(dialog, "preferences.set", "request_id" => "p1", "key" => "unit_system", "value" => "IP")
    send_message(dialog, "preferences.set", "request_id" => "p2", "key" => "dimension_format", "value" => "ft-in",
                                            "scope" => "test.fixture.editor", "system" => "IP")

    results = messages(dialog, "preferences.result")
    assert_equal %w[completed completed], results.map { |result| result.fetch("status") }
    assert_equal "IP", results.last.dig("preferences", "unit_system")
    assert_equal({ "test.fixture.editor" => { "SI" => "mm", "IP" => "ft-in" } },
                 results.last.dig("preferences", "dimension_formats"))
    refute @model.modified?, "a preference never dirties the SKP"
    assert_equal [revision, operations], [@session.revision, @model.operations.length]
  end

  def test_an_invalid_preference_is_refused_with_its_reason
    dialog = open_panel
    send_message(dialog, "preferences.set", "request_id" => "p1", "key" => "unit_system", "value" => "metric")
    send_message(dialog, "preferences.set", "request_id" => "p2", "key" => "dimension_format", "value" => "mm",
                                            "scope" => "test.fixture.editor", "system" => "IP")

    assert_equal [["refused", "Display units must be SI or IP."], ["refused", "Choose a valid IP dimension format."]],
                 messages(dialog, "preferences.result").map { |result| result.values_at("status", "message") }
    assert_equal "SI", PhComposer::Preferences.unit_system
  end

  # ------------------------------------------------------------------ export

  def test_cancelling_the_export_destination_writes_nothing
    dialog = open_panel

    with_ready_export { send_message(dialog, "export.start", "request_id" => "export:1", "session" => @session.id) }

    assert_equal ["Export HBJSON", nil, "model.hbjson"], UI.last_savepanel
    outcome = messages(dialog, "export.result").last.fetch("outcome")
    assert_equal %w[cancelled export.cancelled none], outcome.values_at("status", "code", "effect")
    assert_equal "Export cancelled. Nothing was written.", outcome.fetch("message")
  end

  # Declining replacement preserves the pair and starts no runtime or task timers. On macOS the Save
  # sheet already asked about the HBJSON, so only another platform asks again.
  def test_declining_replacement_preserves_the_pair_and_starts_no_runtime
    dialog = open_panel
    Sketchup.platform_value = :platform_win
    Dir.mktmpdir("phc-export-destination") do |directory|
      destination = File.join(directory, "existing.hbjson")
      File.write(destination, "prior export")
      File.write(File.join(directory, "existing-export-report.html"), "prior report")
      before = destination_contents(directory)
      timers = UI.timer_count
      UI.selected_save_path = destination
      UI.messagebox_result = IDNO

      PhComposer::AssetServer.stub(:new, ->(*) { flunk "Export started the runtime server" }) do
        with_ready_export { send_message(dialog, "export.start", "request_id" => "export:2", "session" => @session.id) }
      end

      outcome = messages(dialog, "export.result").last
      assert_equal "export:2", outcome.fetch("request_id")
      assert_equal %w[cancelled export.cancelled none],
                   outcome.fetch("outcome").values_at("status", "code", "effect")
      assert_equal ["Replace the existing HBJSON and Export report beside it?"], UI.messages
      assert_equal before, destination_contents(directory)
      assert_equal timers, UI.timer_count
    end
  end

  # A destination the pair would refuse, half a prior pair or a name without .hbjson, is refused as soon
  # as the Save sheet returns: nothing asks to replace it and no runtime starts.
  def test_an_unusable_destination_is_refused_before_any_question
    dialog = open_panel
    Dir.mktmpdir("phc-export-destination") do |directory|
      File.write(File.join(directory, "lone-export-report.html"), "prior report")
      File.write(File.join(directory, "noext-export-report.html"), "prior report")
      before = destination_contents(directory)
      [["lone.hbjson", "Only one destination artifact exists"], ["noext", "must end in .hbjson"]]
        .each_with_index do |(name, message), index|
        UI.selected_save_path = File.join(directory, name)
        PhComposer::AssetServer.stub(:new, ->(*) { flunk "Export started the runtime server" }) do
          with_ready_export do
            send_message(dialog, "export.start", "request_id" => "export:unusable:#{index}", "session" => @session.id)
          end
        end
        outcome = messages(dialog, "export.result").last.fetch("outcome")
        assert_equal %w[refused export.refused none], outcome.values_at("status", "code", "effect")
        assert_includes outcome.fetch("message"), message
      end
      assert_empty UI.messages.to_a
      assert_equal before, destination_contents(directory)
    end
  end

  # Export METr asks for the METr file by name; the HBJSON and report take its stem. On macOS the Save sheet
  # asked about a METr file named as written, so only an existing HBJSON or report needs the one question,
  # which names all three files; declining it writes nothing and starts nothing.
  def test_export_metr_asks_for_its_file_and_one_question_names_all_three
    dialog = open_panel
    Sketchup.platform_value = :platform_osx
    Dir.mktmpdir("phc-export-metr") do |directory|
      chosen = File.join(directory, "house.metr.json")
      File.write(chosen, "prior METr")
      UI.selected_save_path = chosen
      started = []
      tasks = Object.new
      tasks.define_singleton_method(:start) { |**arguments| started << arguments and {} }
      PhComposer::Export::Tasks.stub(:for, tasks) do
        with_ready_export do
          send_message(dialog, "export.start", "request_id" => "metr:1", "session" => @session.id,
                                               "exporter" => "metr")
        end
      end
      assert_equal ["Export METr", nil, "model.metr.json"], UI.last_savepanel
      assert_empty UI.messages.to_a
      approval = started.last.fetch(:approval)
      assert_equal [File.join(directory, "house.hbjson"), true], [approval.path, approval.replace]
      assert_equal "metr", started.last.fetch(:exporter)

      File.write(File.join(directory, "house.hbjson"), "{}")
      File.write(File.join(directory, "house-export-report.html"), "<html></html>")
      before = destination_contents(directory)
      UI.messagebox_result = IDNO
      with_ready_export do
        send_message(dialog, "export.start", "request_id" => "metr:2", "session" => @session.id, "exporter" => "metr")
      end
      assert_equal ["Replace the existing METr file, HBJSON and Export report?\n\n" \
                    "house.metr.json\nhouse.hbjson\nhouse-export-report.html"], UI.messages
      assert_equal "export.cancelled", messages(dialog, "export.result").last.dig("outcome", "code")
      assert_equal before, destination_contents(directory)
    end
  end

  # A name typed without the suffix takes it, and the replace question then covers the METr file too, since the
  # Save sheet asked about another name.
  def test_a_metr_name_without_its_suffix_takes_it_and_is_asked_about
    dialog = open_panel
    Sketchup.platform_value = :platform_osx
    Dir.mktmpdir("phc-export-metr") do |directory|
      File.write(File.join(directory, "house.metr.json"), "prior METr")
      UI.selected_save_path = File.join(directory, "house")
      UI.messagebox_result = IDNO
      with_ready_export do
        send_message(dialog, "export.start", "request_id" => "metr:3", "session" => @session.id, "exporter" => "metr")
      end
      assert_equal 1, UI.messages.length
      assert_equal "export.cancelled", messages(dialog, "export.result").last.dig("outcome", "code")

      # Elsewhere the Save dialog's own question is not counted on: the METr file alone is asked about.
      Sketchup.platform_value = :platform_win
      UI.selected_save_path = File.join(directory, "house.metr.json")
      with_ready_export do
        send_message(dialog, "export.start", "request_id" => "metr:3w", "session" => @session.id, "exporter" => "metr")
      end
      assert_equal 2, UI.messages.length
    end
  end

  # The second exporter goes through the same dialog and question under its own suffix and label.
  def test_export_wufi_passive_asks_for_its_own_file
    dialog = open_panel
    Sketchup.platform_value = :platform_win
    Dir.mktmpdir("phc-export-wufi") do |directory|
      File.write(File.join(directory, "house.wufi.xml"), "prior XML")
      UI.selected_save_path = File.join(directory, "house.wufi.xml")
      UI.messagebox_result = IDNO
      with_ready_export do
        send_message(dialog, "export.start", "request_id" => "wufi:1", "session" => @session.id, "exporter" => "wufi")
      end
      assert_equal ["Export WUFI-Passive", nil, "model.wufi.xml"], UI.last_savepanel
      assert_equal ["Replace the existing WUFI-Passive file, HBJSON and Export report?\n\n" \
                    "house.wufi.xml\nhouse.hbjson\nhouse-export-report.html"], UI.messages
      assert_equal "prior XML", File.read(File.join(directory, "house.wufi.xml"))
    end
  end

  # A finding that blocks the METr file refuses Export METr before any dialog; one naming no exporter is refused.
  def test_export_metr_is_refused_before_a_dialog_while_a_finding_blocks_it
    dialog = open_panel
    blocker = { "code" => "climate.missing", "section" => "fixture", "object_id" => nil, "message" => "No climate.",
                "blocks_export" => false, "blocks" => ["metr"], "exporters" => ["metr"] }
    outcome = PhComposer::Outcome.completed(:revision => @session.revision,
                                            :value => { "findings" => [blocker], "repairs" => [] })
    PhComposer::API.stub(:export_preflight, outcome) do
      send_message(dialog, "export.start", "request_id" => "metr:4", "session" => @session.id, "exporter" => "metr")
      send_message(dialog, "export.start", "request_id" => "metr:5", "session" => @session.id,
                                           "exporter" => "review_format")
    end
    blocked, unknown = messages(dialog, "export.result").last(2).map { |result| result.fetch("outcome") }
    assert_equal "export.blocked", blocked.fetch("code")
    assert_includes blocked.fetch("message"), "block the METr file"
    assert_equal "params.invalid", unknown.fetch("code")
    assert_nil UI.last_savepanel
  end

  # The tab offers one Export button per declared exporter, so its preflight answer names each; and it reads a
  # finished run's report through the status read, part and cursor passed through.
  def test_the_panel_preflight_names_the_exporters_and_status_passes_a_report_read
    dialog = open_panel
    with_ready_export do
      send_message(dialog, "export.preflight", "request_id" => "export:pre", "session" => @session.id)
    end
    value = messages(dialog, "export.result").last.dig("outcome", "value")
    assert_equal [{ "name" => "metr", "label" => "METr", "format" => "METr JSON" },
                  { "name" => "wufi", "label" => "WUFI-Passive", "format" => "WUFI-Passive XML",
                    "note" => "Use it for projects already in certification with WUFI-Passive." }],
                 value.fetch("exporters")
    read = nil
    answer = lambda do |**args|
      read = args.reject { |key, _value| key == :context }
      PhComposer::Outcome.completed(:revision => @session.revision, :value => {})
    end
    PhComposer::API.stub(:export_status, answer) do
      send_message(dialog, "export.status", "request_id" => "export:report", "session" => @session.id,
                                            "task_id" => "task-1", "part" => "report", "cursor" => "c1")
    end
    assert_equal({ :task_id => "task-1", :part => "report", :cursor => "c1" }, read)
  end

  def test_blocking_preflight_stays_visible_and_opens_no_destination
    dialog = open_panel
    send_message(dialog, "export.start", "request_id" => "export:blocked", "session" => @session.id)
    outcome = messages(dialog, "export.result").last.fetch("outcome")
    assert_equal "export.blocked", outcome.fetch("code")
    assert_equal ["zone.none"], outcome.fetch("findings").select { |row|
      row.fetch("blocks_export")
    }.map { |row| row["code"] }
    assert_nil UI.last_savepanel
    assert_empty @model.operations
  end

  def test_preflight_is_repeated_after_selected_solve_before_starting_a_task
    dialog = open_panel
    repair = { "id" => "solve", "action" => "ph_composer.zones.solve_adjacency", "params" => {} }
    before = PhComposer::Outcome.completed(:revision => @session.revision,
                                           :value => { "findings" => [], "repairs" => [repair] })
    after = PhComposer::Outcome.completed(:revision => @session.revision, :value => {
      "repairs" => [], "findings" => [{ "code" => "face.invalid", "blocks_export" => true,
                                        "message" => "Invalid Face after Solve." }]
    })
    preflights = [before, after]
    calls = []
    Dir.mktmpdir("phc-revalidate") do |directory|
      UI.selected_save_path = File.join(directory, "model.hbjson")
      invoke = lambda do |**args|
        calls << args[:name]
        PhComposer::Outcome.completed(:revision => @session.revision)
      end
      PhComposer::API.stub(:export_preflight, ->(**) { preflights.shift }) do
        PhComposer::API.stub(:invoke, invoke) do
          PhComposer::Export::Tasks.stub(:for, ->(*) { flunk "Task started despite post-Solve blocker" }) do
            send_message(dialog, "export.start", "request_id" => "repair", "session" => @session.id,
                                                 "repairs" => ["solve"])
          end
        end
      end
      assert_empty Dir.children(directory)
    end
    assert_empty preflights
    assert_equal ["ph_composer.zones.solve_adjacency"], calls
    outcome = messages(dialog, "export.result").last.fetch("outcome")
    assert_equal "export.blocked", outcome.fetch("code")
    assert_equal "face.invalid", outcome.fetch("findings").first.fetch("code")
  end

  def test_export_for_a_model_the_panel_no_longer_shows_is_refused_without_a_dialog
    dialog = open_panel

    send_message(dialog, "export.start", "request_id" => "export:3", "session" => "another-session")

    assert_nil UI.last_savepanel
    assert_equal "session.inactive", messages(dialog, "export.result").last.dig("outcome", "code")
  end

  def test_an_export_that_fails_to_start_is_answered_as_a_failure_that_wrote_nothing
    dialog = open_panel
    PhComposer::Diagnostics.strict = false

    PhComposer::Export::Workflow.stub(:start, ->(_session, **) { raise IOError, "dialog failed" }) do
      send_message(dialog, "export.start", "request_id" => "export:4", "session" => @session.id)
    end

    outcome = messages(dialog, "export.result").last.fetch("outcome")
    assert_equal %w[failed operation.failed none], outcome.values_at("status", "code", "effect")
  end

  private

  def switch_model_during_delivery(dialog, failed:)
    other = Sketchup::Model.new
    other_session = PhComposer::Sessions.for(other)
    deliver = dialog.method(:execute_script)
    switched = false
    deliver_after_switch = lambda do |script|
      next deliver.call(script) if switched

      switched = true
      deliver.call(script) unless failed
      Sketchup.active_model = other
      send_message(dialog, "panel.focus", {})
      raise IOError, "The former Model's delivery failed" if failed
    end
    dialog.stub(:execute_script, deliver_after_switch) do
      send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
    end
    other_session
  end

  def navigate_like_measured_host(path)
    @model.instance_variable_set(:@active_path, path)
    PhComposer::Sessions.transaction_committed(@model)
    @model.active_path = path
  end

  def with_ready_export(&block)
    outcome = PhComposer::Outcome.completed(:revision => @session.revision,
                                            :value => { "findings" => [], "repairs" => [] })
    PhComposer::API.stub(:export_preflight, outcome, &block)
  end

  def destination_contents(directory)
    Dir.children(directory).sort.to_h do |name|
      path = File.join(directory, name)
      [name, [File.binread(path), File.mtime(path)]]
    end
  end

  def open_panel
    dialog = Panel.show
    dialog.fire("ph_composer_message", envelope("panel.ready", {}))
    dialog
  end

  def create(dialog, request_id, wait: true)
    send_message(dialog, "action.invoke", "request_id" => request_id, "session" => @session.id,
                                          "name" => "test.fixture.create", "params" => parts(1),
                                          "expected_revision" => @session.revision)
    UI.run_timers if wait
  end

  def look(dialog, request_id)
    send_message(dialog, "view.invoke", "request_id" => request_id, "session" => @session.id,
                                        "name" => "test.fixture.look", "params" => { "count" => 1 })
  end

  def parts(count)
    { "parts" => Array.new(count) { |index| { "label" => "Part #{index}", "length_mm" => 100.0 + index } } }
  end

  def send_message(dialog, type, payload)
    dialog.fire("ph_composer_message", envelope(type, payload))
  end

  def model_watches
    UI.timer_intervals.select { |_id, interval| interval == PhComposer::PanelModelWatch::INTERVAL }
  end

  def visibility(dialog, state)
    send_message(dialog, "panel.visibility", "state" => state)
  end

  def count_snapshot_builds
    build = PhComposer::Snapshot::Build.method(:new)
    builds = []
    recorder = ->(context, sections, session) do
      builds << sections.map(&:name)
      build.call(context, sections, session)
    end
    PhComposer::Snapshot::Build.stub(:new, recorder) { yield builds }
  end

  def with_grouped_sections
    read = PhComposer::Snapshot.method(:section_outcome)
    sections = []
    now = 0.0
    recorder = ->(query, section) do
      sections << section.name
      outcome = read.call(query, section)
      now += 0.050
      outcome
    end
    Process.stub(:clock_gettime, ->(*) { now }) do
      PhComposer::Snapshot.stub(:section_outcome, recorder) { yield sections }
    end
  end

  # The open panel's watch is always queued, so a read that never comes fails here instead of stepping forever.
  def run_timers_until(wanted)
    200.times do
      return if yield

      UI.run_next_timer
    end
    flunk "#{wanted} was not read within 200 timers"
  end

  def run_first_section(sections)
    run_timers_until("a section") { !sections.empty? }
    assert_equal 1, sections.length
  end

  def run_until_section(sections, name, count: 1)
    run_timers_until(name) { sections.count(name) >= count }
    assert_equal count, sections.count(name), name
  end

  def commit_native_edit
    @model.start_operation("Native edit")
    @model.set_attribute("test", "revision", @session.revision)
    @model.commit_operation
  end

  def detach_during_restore(fail_delivery:)
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    visibility(dialog, "hidden")
    Sketchup.active_model = Sketchup::Model.new
    replacement = PhComposer::Sessions.current
    UI.run_timers
    detached = false
    write = dialog.method(:execute_script)
    deliver = ->(script) do
      if !detached && decode(script).dig("payload", "session") == replacement.id
        detached = true
        @model.close
        PhComposer::Sessions.all
        UI.run_timers
        raise IOError, "Panel delivery failed" if fail_delivery
      end
      write.call(script)
    end
    dialog.stub(:execute_script, deliver) do
      visibility(dialog, "visible")
      UI.run_timers
    end
    [dialog, replacement]
  end

  def envelope(type, payload)
    JSON.generate("type" => type, "payload" => payload)
  end

  def messages(dialog, type)
    dialog.scripts.map { |script| decode(script) }.select { |item| item.fetch("type") == type }
          .map { |item| item.fetch("payload") }
  end

  # The base, sequence, revision and authority of every update the page was sent.
  def sent_updates(dialog)
    messages(dialog, "panel.delta").map do |sent|
      sent.values_at("base_sequence", "presentation_sequence", "revision", "authoritative")
    end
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
      when "panel.delta" then sections = apply_delta_to_sections(sections, payload)
      end
    end
    sections
  end

  def apply_delta_to_sections(sections, payload)
    if payload["authoritative"]
      sections.each_value { |outcome| outcome["revision"] = payload.fetch("revision") }
    end
    payload.fetch("row_splices", {}).each do |name, splice|
      rows = sections.fetch(name).fetch("value").fetch(splice.fetch("field"))
      rows[splice.fetch("start"), splice.fetch("remove")] = splice.fetch("rows")
    end
    sections.merge(payload.fetch("sections"))
  end

  def assert_matches_resync(dialog)
    expected = projected_sections(dialog)
    base = decode(dialog.scripts.last).fetch("payload").fetch("presentation_sequence")
    send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => base)
    replacement = messages(dialog, "panel.snapshot").last
    assert_equal base + 1, replacement.fetch("presentation_sequence")
    assert_equal expected, replacement.fetch("sections")
  end
end
