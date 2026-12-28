# frozen_string_literal: true

require "json"
require "minitest/mock"
require_relative "../test_helper"
require_relative "../support/test_feature"

# How long the panel can go without an update while something keeps changing the Model. The clock is stubbed:
# each section read takes 50 ms and each timer 10 ms, so a full build is far longer than the gap between writes.
class PanelSustainedWritesTest < PhComposerTestCase
  WAIT_SECONDS = PhComposer::PanelDiscardClock::LIMIT_SECONDS
  SECTION_SECONDS = 0.050
  TIMER_SECONDS = 0.010
  MAX_TIMERS = 1_500
  # One section can start just inside the budget, and a turn can end with a check of the clock.
  ONE_TURN = PhComposer::PanelPublications::SECTION_BUDGET + SECTION_SECONDS + TIMER_SECONDS

  def setup
    super
    PhComposer::Registry.install([TestFeature])
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @writer = PhComposer::API.connect(:session_id => @session.id, :capabilities => %w[read model_write])
    @writes = 0
    @now = 0.0
    @turns = []
  end

  def test_a_users_result_follows_an_update_with_its_change_while_another_client_never_stops_writing
    dialog = open_panel
    with_slow_sections do
      send_action(dialog, "edit")
      changed = @session.revision
      run_with_writes_until { messages(dialog, "action.result").any? }

      assert_operator @now, :<=, wait_limit
      replies = dialog.scripts.drop(1).map { |script| decode(script) }
      assert_equal %w[panel.delta action.result], replies.map { |reply| reply.fetch("type") }
      assert_operator replies.first.dig("payload", "revision"), :>=, changed
      assert_equal ["edit", "committed"], [replies.last.dig("payload", "request_id"),
                                           replies.last.dig("payload", "outcome", "effect")]
    end
  end

  def test_a_status_check_is_answered_within_the_limit_and_does_not_restart_the_wait
    dialog = open_panel
    with_slow_sections do
      send_action(dialog, "edit")
      run_with_writes_until(:each_write => -> { send_status(dialog, "edit") }) do
        messages(dialog, "action.result").any?
      end

      assert_operator @now, :<=, wait_limit
      assert_equal "committed", messages(dialog, "action.result").last.dig("outcome", "effect")
    end
  end

  def test_the_tables_keep_updating_while_a_client_writes_and_the_user_asked_for_nothing
    dialog = open_panel
    with_slow_sections do
      write
      3.times do |index|
        started = @now
        run_with_writes_until { messages(dialog, "panel.delta").length > index }
        assert_operator @now - started, :<=, wait_limit
      end
      assert_equal @session.revision, messages(dialog, "panel.delta").last.fetch("revision")
    end
  end

  def test_an_edit_nothing_interrupts_keeps_short_turns_past_the_limit
    dialog = open_panel
    with_slow_sections do
      native_edit
      run_turns { messages(dialog, "panel.delta").any? }

      assert_operator @now, :>, WAIT_SECONDS
      assert_operator @turns.max, :<=, ONE_TURN
    end
  end

  def test_native_edits_alone_keep_short_turns_and_the_panel_catches_up_when_they_stop
    dialog = open_panel
    with_slow_sections do
      native_edit
      run_turns(:every => 4, :change => -> { native_edit }) { @now > wait_limit }
      assert_equal 1, dialog.scripts.length

      run_turns { messages(dialog, "panel.delta").any? }
      assert_operator @turns.max, :<=, ONE_TURN
      assert_equal @session.revision, messages(dialog, "panel.delta").last.fetch("revision")
    end
  end

  def test_a_waiting_result_is_delivered_during_native_edits
    dialog = open_panel
    with_slow_sections do
      send_action(dialog, "edit")
      run_turns(:every => 4, :change => -> { native_edit }) { messages(dialog, "action.result").any? }

      assert_operator @now, :<=, wait_limit
    end
  end

  def test_time_spent_hidden_does_not_count_toward_the_limit
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    with_slow_sections do
      send_action(dialog, "edit")
      run_turns(:every => 4, :change => -> { write }) { @now > WAIT_SECONDS / 2 }
      send_message(dialog, "panel.visibility", "state" => "hidden")
      write
      @now += 60
      @turns.clear
      send_message(dialog, "panel.visibility", "state" => "visible")
      run_turns { messages(dialog, "action.result").any? }

      assert_operator @turns.max, :<=, ONE_TURN
    end
  end

  def test_a_line_quiet_interval_still_comes_before_an_overdue_build
    Sketchup.version_value = "26.1.188"
    dialog = open_panel
    with_slow_sections do
      send_action(dialog, "edit")
      run_turns(:every => 4, :change => -> { write }) { @now > WAIT_SECONDS / 2 }
      @now += WAIT_SECONDS
      @model.tools.use_native_tool("SketchTool", 1)
      native_edit
      @session.refresh.cancel
      PhComposer::Panel.refresh(@session)

      assert_equal 1, dialog.scripts.length
      assert_in_delta 0.300, UI.timer_intervals.values.last, 0.001
      @now += 0.301
      run_turns { messages(dialog, "action.result").any? }
      assert_operator @turns.max, :>, 1.0
    end
  end

  def test_a_read_that_changes_the_model_costs_one_long_turn_for_each_wait
    dialog = open_panel
    with_slow_sections do
      send_action(dialog, "edit")
      @during_read = -> { native_edit }
      run_turns { @now > 20 * WAIT_SECONDS }
      assert_empty messages(dialog, "action.result")
      long_turns = @turns.count { |seconds| seconds > ONE_TURN }
      assert_operator @turns.max, :<=, whole_build
      assert_operator long_turns, :<=, @now / (WAIT_SECONDS + whole_build - ONE_TURN)

      @during_read = nil
      run_turns { messages(dialog, "action.result").any? }
    end
  end

  def test_a_status_check_past_the_limit_waits_for_deferred_work_to_settle
    dialog = open_panel
    with_slow_sections do
      send_action(dialog, "edit")
      run_turns(:every => 4, :change => -> { write }) { @now > WAIT_SECONDS / 2 }
      @now += WAIT_SECONDS
      watcher = Struct.new(:pending) { alias_method :pending?, :pending }.new(true)
      @session.feature_state("test.watcher") { watcher }
      UI.start_timer(0, false) { watcher.pending = false }
      native_edit
      send_status(dialog, "edit")
      assert_equal 1, dialog.scripts.length

      run_turns { messages(dialog, "action.result").any? }
    end
  end

  def test_only_the_first_pass_past_the_limit_is_one_long_turn
    face = Sketchup::Face.new(111)
    @model.entities << face
    dialog = open_panel
    with_slow_sections do
      send_action(dialog, "edit")
      run_turns(:every => 4, :change => -> { write }) { @now > WAIT_SECONDS / 2 }
      @now += WAIT_SECONDS
      write
      @during_read = lambda do
        @during_read = nil
        @model.selection.add(face)
      end
      @turns.clear
      run_turns { messages(dialog, "action.result").any? }

      assert_equal 1, @turns.count { |seconds| seconds > ONE_TURN }
    end
  end

  def test_a_repair_that_a_native_edit_causes_does_not_count_as_an_operation
    dialog = open_panel
    with_slow_sections do
      native_edit
      change = lambda do
        native_edit
        @session.mutate do
          native_edit
          true
        end
      end
      run_turns(:every => 4, :change => change) { @now > wait_limit }

      assert_equal 1, dialog.scripts.length
      assert_operator @turns.max, :<=, ONE_TURN
    end
  end

  def test_an_action_that_rolled_back_does_not_count_as_a_change
    RecordFixtures::FailingStore.writes_before_failure = 0
    outcome = PhComposer::API.invoke(
      :context => @writer, :name => "test.fixture.create", :params => part("Part"),
      :request => { "sequence" => 1, "expected_revision" => @session.revision }
    )

    assert_equal "rolled_back", outcome.fetch("effect")
    assert_equal 0, @session.actions_committed
  ensure
    RecordFixtures::FailingStore.writes_before_failure = nil
  end

  def test_another_model_does_not_inherit_the_wait
    dialog = open_panel
    with_slow_sections do
      send_action(dialog, "edit")
      run_turns(:every => 4, :change => -> { write }) { @now > WAIT_SECONDS / 2 }
      @now += WAIT_SECONDS
      other = Sketchup::Model.new
      Sketchup.active_model = other
      session = PhComposer::Sessions.current
      watcher = Struct.new(:pending) { alias_method :pending?, :pending }.new(true)
      session.feature_state("test.watcher") { watcher }
      send_message(dialog, "panel.focus", {})
      shown = dialog.scripts.length
      watcher.pending = false
      @turns.clear
      session.request_refresh
      run_turns { dialog.scripts.length > shown }

      assert_equal session.id, decode(dialog.scripts.last).dig("payload", "session")
      assert_operator @turns.max, :<=, ONE_TURN
    end
  end

  def test_an_edit_after_a_discarded_build_reads_and_sends_only_what_it_can_change
    dialog = open_panel
    write
    first = section_reads { UI.run_timers }
    write
    run_until_reserved
    write
    after_discard = section_reads { UI.run_timers }

    assert_equal first.uniq.sort, after_discard.uniq.sort
    assert_operator after_discard.uniq.length, :<, PhComposer::Registry.current.panel_sections.length
    assert_equal [[1, 2], [2, 4]], sequences(dialog, "panel.delta")
    assert_equal 1, messages(dialog, "panel.snapshot").length
    assert_equal @session.revision, messages(dialog, "panel.delta").last.fetch("revision")
    assert_equal ["test.fixture.parts"], sent_names(messages(dialog, "panel.delta").last)
  end

  def test_a_native_edit_after_a_discarded_build_reads_everything_and_sends_what_changed
    dialog = open_panel
    native_edit
    run_until_reserved
    native_edit
    reads = section_reads { UI.run_timers }

    assert_equal PhComposer::Registry.current.panel_sections.map(&:name).sort, reads.uniq.sort
    assert_equal [[1, 3]], sequences(dialog, "panel.delta")
    update = messages(dialog, "panel.delta").last
    assert update.fetch("authoritative")
    assert_empty sent_names(update)
  end

  def test_a_request_during_a_resync_is_followed_by_a_replacement_the_page_can_use
    dialog = open_panel
    write
    UI.run_timers
    sent = dialog.scripts.length
    with_slow_sections do
      @during_read = lambda do
        @during_read = nil
        send_action(dialog, "edit")
      end
      send_message(dialog, "panel.resync", "session" => @session.id, "base_sequence" => 1)
      UI.run_timers
    end

    replies = dialog.scripts.drop(sent).map { |script| decode(script).fetch("type") }
    assert_equal %w[panel.snapshot action.result], replies
  end

  def test_a_publication_that_failed_to_send_is_never_followed_by_an_update_on_the_older_one
    dialog = open_panel
    write
    dialog.stub(:execute_script, ->(_script) { raise IOError, "Panel delivery failed" }) { UI.run_timers }
    write
    UI.run_timers

    assert_empty messages(dialog, "panel.delta")
    assert_equal [1, 3], messages(dialog, "panel.snapshot").map { |shown| shown.fetch("presentation_sequence") }
  end

  private

  # Runs timers until a background build is reserved, and stops before it reads.
  def run_until_reserved
    publications = PhComposer::Panel.instance_variable_get(:@publications)
    run_turns { publications.instance_variable_get(:@background) }
  end

  # The sections an update carries, whole or as a splice of rows.
  def sent_names(update)
    (update.fetch("sections").keys + update.fetch("row_splices", {}).keys).sort
  end

  def sequences(dialog, type)
    messages(dialog, type).map { |shown| shown.values_at("base_sequence", "presentation_sequence") }
  end

  def section_reads(&block)
    read = PhComposer::Snapshot.method(:section_outcome)
    names = []
    recorder = ->(query, section) do
      names << section.name
      read.call(query, section)
    end
    PhComposer::Snapshot.stub(:section_outcome, recorder, &block)
    names
  end

  def whole_build
    (PhComposer::Registry.current.panel_sections.length * SECTION_SECONDS) + ONE_TURN
  end

  # A discard starts the clock and the first discard past the limit builds at once, so two partial builds and
  # one whole build can fall outside the limit itself.
  def wait_limit
    WAIT_SECONDS + (3 * whole_build)
  end

  def with_slow_sections(&block)
    read = PhComposer::Snapshot.method(:section_outcome)
    slow = ->(query, section) do
      outcome = read.call(query, section)
      @now += SECTION_SECONDS
      @during_read&.call
      outcome
    end
    Process.stub(:clock_gettime, ->(*) { @now }) { PhComposer::Snapshot.stub(:section_outcome, slow, &block) }
  end

  def run_with_writes_until(each_write: nil, &done)
    run_turns(:every => 4, :change => -> { write && each_write&.call }, &done)
  end

  # Runs one timer at a time, with a change before every `every`th, until the block answers true.
  def run_turns(every: nil, change: nil)
    MAX_TIMERS.times do |index|
      return if yield

      change.call if every && (index % every).zero?
      started = @now
      UI.run_next_timer
      @now += TIMER_SECONDS
      @turns << (@now - started)
    end
    flunk "nothing reached the panel in #{MAX_TIMERS} timers"
  end

  def write
    PhComposer::API.invoke(
      :context => @writer, :name => "test.fixture.create", :params => part("Part"),
      :request => { "sequence" => @writes += 1, "expected_revision" => @session.revision }
    ).tap { |outcome| assert_equal "committed", outcome.fetch("effect"), outcome.inspect }
  end

  def part(label)
    { "parts" => [{ "label" => label, "length_mm" => 100.0 }] }
  end

  def native_edit
    @model.start_operation("Native edit")
    @model.set_attribute("test", "revision", @session.revision)
    @model.commit_operation
  end

  def open_panel
    PhComposer::Panel.show.tap { |dialog| send_message(dialog, "panel.ready", {}) }
  end

  def send_action(dialog, request_id)
    send_message(dialog, "action.invoke", "request_id" => request_id, "session" => @session.id,
                                          "name" => "test.fixture.create",
                                          "params" => part("Mine"),
                                          "expected_revision" => @session.revision)
  end

  def send_status(dialog, request_id)
    send_message(dialog, "action.status", "request_id" => request_id, "session" => @session.id)
  end

  def send_message(dialog, type, payload)
    dialog.fire("ph_composer_message", JSON.generate("type" => type, "payload" => payload))
  end

  def messages(dialog, type)
    dialog.scripts.map { |script| decode(script) }.select { |item| item.fetch("type") == type }
          .map { |item| item.fetch("payload") }
  end

  def decode(script)
    JSON.parse(script[/receive\((.*)\)\z/m, 1])
  end
end
