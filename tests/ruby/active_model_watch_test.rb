# frozen_string_literal: true

require_relative "../test_helper"

# A switch of Model that SketchUp does not announce (context/SKETCHUP_HOST_BEHAVIOR.md) reaches the session layer's
# listeners with no panel open, for as long as a Model is open.
class ActiveModelWatchTest < PhComposerTestCase
  Sessions = PhComposer::Sessions
  ActiveModelWatch = PhComposer::ActiveModelWatch

  def setup
    super
    @model = Sketchup.active_model
    watch_active_model
    @activations = []
    @unsubscribe = Sessions.on_host_event(:model_activated) { |session| @activations << session.model }
  end

  def teardown
    @unsubscribe.call
    super
  end

  def test_a_switch_with_no_callback_reaches_listeners_once_with_the_panel_closed
    refute PhComposer::Panel.open?
    other = open_model
    Sketchup.active_model = other

    3.times { UI.run_timers }

    assert_equal [other], @activations
  end

  def test_colour_by_looks_again_at_a_model_shown_with_no_callback
    other = open_model
    invalidations = 0
    service = PhComposer::ColourBy.for(Sessions.for(other))
    service.stub(:invalidate!, ->(**) { invalidations += 1 }) do
      Sketchup.active_model = other
      3.times { UI.run_timers }
    end

    assert_equal 1, invalidations
  end

  def test_a_switch_the_callback_announced_reaches_listeners_once
    other = open_model
    Sketchup.active_model = other
    PhComposer::HostObservers::AppObserver.new.onActivateModel(other)

    3.times { UI.run_timers }

    assert_equal [other], @activations
  end

  def test_the_watch_ends_with_the_last_model_and_returns_with_the_next
    @model.close
    Sketchup.active_model = nil
    UI.run_timers
    assert_empty watches

    Sketchup.active_model = Sketchup::Model.new
    PhComposer::HostObservers::AppObserver.new.onNewModel(Sketchup.active_model)
    assert_equal 1, watches.length
  end

  # SketchUp 2026 names no active Model after the active one closes until another window comes forward.
  def test_the_watch_stays_while_another_model_is_open_and_none_is_active
    other = open_model
    @model.close
    Sketchup.active_model = nil
    2.times { UI.run_timers }
    assert_equal 1, watches.length

    Sketchup.active_model = other
    UI.run_timers
    assert_equal [other], @activations

    # The last window can close without its Model ever being the active one.
    Sketchup.active_model = nil
    UI.run_timers
    other.close
    UI.run_timers
    assert_empty watches
  end

  def test_loading_the_extension_again_leaves_one_watch
    2.times { load File.join(SOURCE_ROOT, "ph_composer", "extension.rb") }
    assert_equal 1, watches.length

    2.times do
      Sessions.reset
      assert_empty watches
      Sessions.open_active
    end
    open_model
    assert_equal 1, watches.length
  end

  private

  def open_model
    Sketchup::Model.new.tap { |model| Sessions.for(model) }
  end

  def watches
    UI.timer_intervals.select { |_id, interval| interval == ActiveModelWatch::INTERVAL }
  end
end
