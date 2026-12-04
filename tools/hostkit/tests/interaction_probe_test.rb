# frozen_string_literal: true

require_relative "../interaction_probe"

class InteractionProbeTest < PhComposerTestCase
  Probe = PhComposerInteractionProbe

  def teardown
    Probe.stop
    super
  end

  def test_stop_removes_timer_and_next_capture_rejects_an_old_frame
    timers = UI.timer_count
    old = Probe.start.fetch(:capture)
    execute("panel.snapshot")
    assert_equal timers + 1, UI.timer_count
    assert_raises(ArgumentError) { Probe.start }
    assert_equal ["panel.script"], Probe.stop.fetch(:events).map { |row| row.fetch(:name) }
    assert_equal timers, UI.timer_count
    assert_nil Probe.capture

    current = Probe.start.fetch(:capture)
    execute("panel.delta")
    Probe.capture.panel(JSON.generate([old, 1, "frame", 5, 25, "visible", "applied", true]))
    Probe.capture.panel(JSON.generate([current, 1, "receive", 5, 20, "visible", "applied", true]))
    Probe.capture.panel(JSON.generate([current, 2, "frame", 5, 25, "visible", "applied", true]))
    Probe.capture.panel("malformed")
    events = Probe.stop.fetch(:events)
    assert_equal %w[panel.script web.receive], events.map { |row| row.fetch(:name) }
    assert_equal "partial", events.first.fetch(:message_type)
    assert_equal 20, events.last.fetch(:ms)
    assert_equal timers, UI.timer_count
  end

  def test_wiring_preserves_snapshot_expression_and_leaves_other_messages_alone
    Probe.install
    type = "panel.snapshot"
    payload = { "revision" => 1 }
    original = PhComposer::PanelMessages.script(type, payload)
    notice = PhComposer::PanelMessages.script("panel.notice", {})
    timers = UI.timer_count
    dialog = PhComposer::Panel.show
    Probe.start
    wrapped = PhComposer::PanelMessages.script(type, payload)
    assert_includes wrapped, original
    assert_equal notice, PhComposer::PanelMessages.script("panel.notice", {})
    dialog.execute_script(wrapped.dup) # Only the script object built for this delivery belongs to its sample.
    capture = Probe.capture
    now = 100
    dialog.define_singleton_method(:execute_script) { |_script| now += 17 }
    capture.stub(:now, -> { now }) do
      dialog.execute_script(wrapped)
    end
    events = Probe.stop.fetch(:events)
    assert_equal %w[panel.encode panel.script], events.map { |row| row.fetch(:name) }
    assert_equal [100, 17, false], events.last.values_at(:at_ms, :ms, :failed)
    assert_equal original.bytesize, events.last.fetch(:bytes)
    assert_equal original, PhComposer::PanelMessages.script(type, payload)
    assert_equal timers, UI.timer_count
  end

  def test_snapshot_script_and_handler_calls_share_the_build_id_without_params
    Probe.start
    dialog = PhComposer::Panel.show
    dialog.fire("ph_composer_message", JSON.generate("type" => "panel.ready"))
    events = Probe.stop.fetch(:events)
    build = events.find { |row| row.fetch(:name) == "snapshot.build" }.fetch(:build)
    message = events.find { |row| row.fetch(:name) == "panel.script" }
    assert_equal build, message.fetch(:build)
    assert_equal "full", message.fetch(:message_type)
    assert_includes message.fetch(:sections), "ph_composer.zones.faces.selected"
    assert_equal "refused", message.fetch(:sections).fetch("ph_composer.zones.faces.selected")
    handlers = events.select { |row| row.fetch(:name) == "query.handler" }
    assert_includes handlers.select { |row| row.fetch(:inventory) }.map { |row| row.fetch(:query) },
                    "ph_composer.zones.inventory"
    assert handlers.all? { |row| row[:build] == build && row[:params_id].is_a?(Integer) && !row.key?(:params) }
    sections = events.select { |row| row.fetch(:name) == "snapshot.section" }
    assert sections.any? { |row| row[:section] == "ph_composer.zones.faces.selected" && row[:outcome] == "refused" }
  end

  def test_a_selection_delta_shares_a_new_build_id_and_runs_no_inventory_handlers
    Probe.install
    panel = PhComposer::Panel
    dialog = panel.show
    dialog.fire("ph_composer_message", JSON.generate("type" => "panel.ready"))
    session = PhComposer::Sessions.current
    Probe.start
    session.model.selection.add(session.model.entities.add_group)
    panel.refresh(session)

    events = Probe.stop.fetch(:events)
    build = events.find { |row| row.fetch(:name) == "snapshot.build" }.fetch(:build)
    message = events.find { |row| row.fetch(:name) == "panel.script" }
    assert_equal ["partial", build], message.values_at(:message_type, :build)
    assert_includes message.fetch(:sections), "ph_composer.zones.faces.selected"
    refute_includes message.fetch(:sections), "ph_composer.zones.overview"
    handlers = events.select { |row| row.fetch(:name) == "query.handler" }
    assert_equal 0, handlers.count { |row| row.fetch(:inventory) }
    assert_empty Probe::CONTEXTUAL_READS - handlers.map { |row| row.fetch(:query) }
  end

  def test_a_suppressed_refresh_records_no_publication
    panel = PhComposer::Panel
    session = PhComposer::Sessions.current
    Sketchup.stub(:platform, :platform_osx) do
      Sketchup.stub(:version, "26.1.188") do
        dialog = panel.show
        dialog.fire("ph_composer_message", JSON.generate("type" => "panel.ready"))
        dialog.fire("ph_composer_message", JSON.generate("type" => "panel.visibility",
                                                         "payload" => { "state" => "hidden" }))

        Probe.start
        session.model.selection.add(session.model.entities.add_group)
        panel.refresh(session)
        names = Probe.stop.fetch(:events).map { |row| row.fetch(:name) }

        assert_empty names & %w[panel.snapshot panel.script snapshot.build snapshot.section query.handler]
      end
    end
  end

  def test_a_grouped_publication_uses_one_build_id_across_turns
    work = Struct.new(:build).new(Object.new)
    section = Struct.new(:name, :query).new("test.section", "test.query")
    Probe.start
    2.times do |index|
      Probe.capture.grouped_publication(work) do
        assert Probe.capture.grouped_builder?(work.build)
        Probe.capture.slice { Probe.capture.section(section) { { "status" => "completed" } } }
        execute("panel.snapshot") if index == 1
      end
    end

    events = Probe.stop.fetch(:events)
    assert_equal %w[snapshot.section snapshot.slice panel.snapshot.turn snapshot.section snapshot.slice panel.script
                    panel.snapshot.turn snapshot.build panel.snapshot], events.map { |event| event.fetch(:name) }
    assert_equal [1], events.filter_map { |event| event[:build] }.uniq
    total = events.find { |event| event.fetch(:name) == "snapshot.build" }
    assert_operator total.fetch(:wall_ms), :>=, total.fetch(:ms)
  end

  def test_canceling_a_suspended_read_keeps_its_timing_and_build_id
    work = Struct.new(:build).new(Object.new)
    section = Struct.new(:name, :query).new("test.section", "test.query")
    Probe.start
    capture = Probe.capture
    reader = Fiber.new { capture.section(section) { Fiber.yield } }
    capture.grouped_publication(work) { capture.slice { reader.resume } }
    assert_raises(Interrupt) { reader.raise(Interrupt) }
    capture.end_grouped(work)

    events = Probe.stop.fetch(:events)
    assert_equal %w[snapshot.slice panel.snapshot.turn snapshot.section snapshot.discarded],
                 events.map { |event| event.fetch(:name) }
    assert_equal [1, 1, 1, 1], events.map { |event| event.fetch(:build) }
    assert_equal "elapsed", events[2].fetch(:timing)
    assert_equal "failed", events[2].fetch(:outcome)
  end

  def test_discarded_turn_does_not_charge_the_synchronous_replacement
    work = Struct.new(:build).new(Object.new)
    capture = Probe::Capture.new(1, 25, nil)
    now = 0
    capture.stub(:now, -> { now }) do
      capture.grouped_publication(work) { capture.slice { now += 10 } }
      now = 20
      capture.grouped_publication(work) do
        now += 2
        capture.end_grouped(work)
        capture.publication do
          capture.build { now += 100 }
          execute("panel.snapshot", capture)
        end
      end
    end

    events = capture.result.fetch(:events)
    discarded = events.find { |event| event.fetch(:name) == "snapshot.discarded" }
    replacement = events.find { |event| event.fetch(:name) == "panel.snapshot" }
    assert_equal 12, discarded.fetch(:ms)
    assert_equal 22, discarded.fetch(:wall_ms)
    assert_equal 100, replacement.fetch(:ms)
  end

  def test_canceled_slice_counts_active_work_on_both_sides_of_a_synchronous_replacement
    work = Struct.new(:build).new(Object.new)
    capture = Probe::Capture.new(1, 25, nil)
    now = 0
    capture.stub(:now, -> { now }) do
      capture.grouped_publication(work) do
        capture.slice do
          now += 10
          capture.end_grouped(work)
          capture.publication do
            capture.build { now += 100 }
            execute("panel.snapshot", capture)
          end
          now += 25
        end
      end
    end

    events = capture.result.fetch(:events)
    turns = events.select { |event| event.fetch(:name) == "panel.snapshot.turn" }
    assert_equal [[0, 10], [110, 25]], turns.map { |event| event.values_at(:at_ms, :ms) }
    assert_equal 35, events.find { |event| event.fetch(:name) == "snapshot.slice" }.fetch(:ms)
    assert_equal 35, events.find { |event| event.fetch(:name) == "snapshot.discarded" }.fetch(:ms)
    assert_equal 100, events.find { |event| event.fetch(:name) == "panel.snapshot" }.fetch(:ms)
  end

  def test_page_identity_requires_a_callback_from_the_current_dialog
    Probe.install
    dialog = PhComposer::Panel.show
    Probe.load_page(dialog)
    identity = Probe.source_identity
    sha = identity.fetch(:sources).fetch("interaction_probe.js")
    assert_equal Digest::SHA256.hexdigest(File.binread(Probe::PANEL_SCRIPT)), sha
    refute_equal PhComposer::Panel::PAGE, dialog.file
    assert_equal File.binread(PhComposer::Panel::PAGE), File.binread(dialog.file)
    assert_includes File.binread(File.join(File.dirname(dialog.file), "panel.js")), "perf.reducer("
    assert_includes dialog.scripts.last, sha
    assert_nil identity.fetch(:page_sha256)
    dialog.fire(Probe::PANEL_READY_CALLBACK, "bad hash")
    assert_nil Probe.source_identity.fetch(:page_sha256)
    dialog.fire(Probe::PANEL_READY_CALLBACK, sha)
    assert_equal sha, Probe.source_identity.fetch(:page_sha256)
    PhComposer::Panel.reopen
    assert_nil Probe.source_identity.fetch(:page_sha256)
  end

  def test_renderer_failure_receipt_survives_the_bridge
    run = Probe.start.fetch(:capture)
    execute("panel.snapshot")
    Probe.capture.panel(JSON.generate([run, 1, "receive", 5, 20, "visible", "render_failed", false]))
    receipt = Probe.stop.fetch(:events).last
    assert_equal "web.receive", receipt.fetch(:name)
    assert_equal "render_failed", receipt.fetch(:disposition)
    assert_equal false, receipt.fetch(:matched)
  end

  def test_repaint_and_message_timings_keep_their_sample_and_do_not_include_unaccepted_labels
    run = Probe.start.fetch(:capture)
    execute("panel.delta")
    section = ["section", "zones.overview", 6, 2]
    timings = [[section, ["section", "disallowed label", 6, 2], ["reducer", nil, 5, 1]], 1]
    Probe.capture.panel(JSON.generate([run, 1, "receive", 5, 4, "visible", "applied", true, timings]))
    Probe.capture.panel(JSON.generate([run, 1, "repaint", 10, 4, "visible", "applied", true, [[section], 0]]))
    Probe.capture.panel(JSON.generate([run, 1, "repaint_frame", 10, 20, "hidden", "superseded", false]))
    result = Probe.stop
    assert_equal 1, result.fetch(:dropped)
    events = result.fetch(:events)
    assert_equal %w[panel.script web.receive web.section web.phase web.repaint web.section web.repaint_frame],
                 events.map { |event| event.fetch(:name) }
    assert_equal [1, nil], events[2].values_at(:message, :repaint)
    assert_equal [nil, 1], events[5].values_at(:message, :repaint)
    assert_equal ["hidden", "superseded", false], events.last.values_at(:visibility, :disposition, :matched)
  end

  def test_command_result_is_distinct_from_its_script_and_the_current_snapshot
    Probe.install
    panel = PhComposer::Panel
    dialog = panel.show
    dialog.fire("ph_composer_message", JSON.generate("type" => "panel.ready"))
    run = Probe.start.fetch(:capture)
    scripted = dialog.scripts.length
    dialog.fire("ph_composer_message", JSON.generate("type" => "action.invoke", "payload" => {
      "request_id" => "private request", "name" => "unknown", "session" => PhComposer::Sessions.current.id,
      "expected_revision" => PhComposer::Sessions.current.revision
    }))
    assert_equal scripted, dialog.scripts.length
    20.times do
      break if dialog.scripts.length >= scripted + 2 || !UI.run_next_timer
    end
    Probe.capture.panel(JSON.generate([run, 2, "command_result", 50, 3, "visible", "applied", nil]))
    events = Probe.stop.fetch(:events)
    command = events.find { |event| event.fetch(:name) == "panel.command" }
    scripts = events.select { |event| event.fetch(:name) == "panel.script" }
    assert_equal %w[panel.delta action.result], scripts.map { |event| event.fetch(:type) }
    assert_equal [nil, 1], scripts.map { |event| event.fetch(:request) }
    assert_equal 1, command.fetch(:request)
    assert_equal "refused", scripts.last.fetch(:outcome)
    assert_equal scripts.last.fetch(:message), events.last.fetch(:message)
    refute_includes JSON.generate(events), "private request"
  end

  def test_command_result_uses_its_paired_request_type_and_id_after_the_handler_returns
    Probe.start
    capture = Probe.capture
    capture.command("action.invoke", "private shared ID") { true }
    capture.command("view.invoke", "private shared ID") do
      execute_result("action.result", "private shared ID")
      execute_result("action.result", "private unrelated ID")
    end
    execute_result("view.result", "private shared ID")

    events = Probe.stop.fetch(:events)
    scripts = events.select { |event| event.fetch(:name) == "panel.script" }
    assert_equal [1, nil, 2], scripts.map { |event| event[:request] }
    refute_includes JSON.generate(events), "private"
  end

  def test_failed_span_does_not_swallow_the_original_exception
    Probe.start
    assert_raises(ArgumentError) { Probe.capture.span("host.test") { raise ArgumentError, "failure" } }
    assert_equal true, Probe.stop.fetch(:events).first.fetch(:failed)
  end

  def test_capture_caps_records_and_counts_the_remainder
    Probe.start
    (Probe::LIMIT + 2).times { Probe.capture.tick }
    result = Probe.stop
    assert_equal Probe::LIMIT, result.fetch(:events).size
    assert_equal 2, result.fetch(:dropped)
  end

  private

  def execute(type, capture = Probe.capture)
    script = capture.wire("example()", type, {})
    capture.execute(script) { true }
  end

  def execute_result(type, request_id)
    capture = Probe.capture
    script = capture.wire("example()", type, { "request_id" => request_id })
    capture.execute(script) { true }
  end
end

class InteractionProbeLifecycleTest < PhComposerTestCase
  Probe = PhComposerInteractionProbe

  def teardown
    Probe.stop
    super
  end

  def test_activation_error_rolls_back_capture_and_timer
    Probe.install
    dialog = PhComposer::Panel.show
    timers = UI.timer_count
    fail_next = true
    dialog.define_singleton_method(:execute_script) do |script|
      if fail_next && script.include?(".activate(")
        fail_next = false
        raise IOError, "activation fault"
      end
    end

    assert_raises(IOError) { Probe.start }
    assert_nil Probe.capture
    assert_equal timers, UI.timer_count
    assert_equal Probe.start.fetch(:capture), Probe.stop.fetch(:capture)
  end

  def test_deactivation_error_preserves_the_finalized_trace
    Probe.install
    dialog = PhComposer::Panel.show
    timers = UI.timer_count
    run = Probe.start.fetch(:capture)
    Probe.capture.tick
    dialog.define_singleton_method(:execute_script) { |script| raise IOError if script.include?(".deactivate(") }

    result = Probe.stop
    assert_equal run, result.fetch(:capture)
    assert_equal ["host.timer_gap"], result.fetch(:events).map { |event| event.fetch(:name) }
    assert_equal true, result.fetch(:page_deactivation_failed)
    assert_nil Probe.capture
    assert_equal timers, UI.timer_count
  end

  def test_failed_script_dispatch_leaves_the_grouped_build_discarded
    work = Struct.new(:build).new(Object.new)
    capture = Probe::Capture.new(1, 25, nil)
    now = 0
    capture.stub(:now, -> { now }) do
      capture.grouped_publication(work) do
        capture.slice { now += 1 }
        capture.end_grouped(work)
        script = capture.wire("example()", "panel.snapshot", {})
        assert_raises(IOError) do
          capture.execute(script) do
            now += 5
            raise IOError, "send fault"
          end
        end
      end
    end

    events = capture.result.fetch(:events)
    assert_equal %w[snapshot.slice panel.script panel.snapshot.turn snapshot.discarded],
                 events.map { |event| event.fetch(:name) }
    assert_equal [1, 5, true], events[1].values_at(:at_ms, :ms, :failed)
  end
end
