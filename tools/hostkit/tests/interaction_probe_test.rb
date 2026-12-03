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
    Probe.capture.wire("original()")
    assert_equal timers + 1, UI.timer_count
    assert_raises(ArgumentError) { Probe.start }
    assert_equal ["panel.script"], Probe.stop.fetch(:events).map { |row| row.fetch(:name) }
    assert_equal timers, UI.timer_count
    assert_nil Probe.capture

    current = Probe.start.fetch(:capture)
    Probe.capture.wire("nextMessage()")
    Probe.capture.panel(JSON.generate([old, 1, "frame", 5, 25, "visible"]))
    Probe.capture.panel(JSON.generate([current, 1, "receive", 5, 20, "visible"]))
    Probe.capture.panel(JSON.generate([current, 2, "frame", 5, 25, "visible"]))
    Probe.capture.panel("malformed")
    events = Probe.stop.fetch(:events)
    assert_equal %w[panel.script web.receive], events.map { |row| row.fetch(:name) }
    assert_equal 20, events.last.fetch(:ms)
    assert_equal timers, UI.timer_count
  end

  def test_wiring_preserves_snapshot_expression_and_leaves_other_messages_alone
    type = "panel.snapshot"
    payload = { "revision" => 1 }
    original = PhComposer::PanelMessages.script(type, payload)
    notice = PhComposer::PanelMessages.script("panel.notice", {})
    Probe.start
    assert_includes PhComposer::PanelMessages.script(type, payload), original
    assert_equal notice, PhComposer::PanelMessages.script("panel.notice", {})
    events = Probe.stop.fetch(:events)
    assert_equal %w[panel.encode panel.script], events.map { |row| row.fetch(:name) }
    assert_equal original.bytesize, events.last.fetch(:bytes)
    assert_equal original, PhComposer::PanelMessages.script(type, payload)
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
end
