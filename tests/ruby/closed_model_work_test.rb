# frozen_string_literal: true

require_relative "../test_helper"

# Work queued for a Model that closes before the work runs. Nothing reads the session registry in between, so the
# closed session is still in it with its timers queued.
class ClosedModelWorkTest < PhComposerTestCase
  Sessions = PhComposer::Sessions

  # SketchUp shows the next Model as each one closes, all in one call (context/SKETCHUP_HOST_BEHAVIOR.md).
  def test_closing_several_models_in_one_call_raises_and_logs_nothing
    models = Array.new(5) { Sketchup::Model.new }
    models.each { |model| Sessions.for(model) }
    UI.run_timers
    observer = PhComposer::HostObservers::AppObserver.new

    models.each do |model|
      Sketchup.active_model = model
      observer.onActivateModel(model)
      model.close
    end

    logged = []
    PhComposer::Diagnostics.stub(:exception, ->(event, _error, *) { logged << event }) { UI.run_timers }
    assert_empty logged
  end

  def test_deferred_work_for_a_closed_model_is_dropped_by_its_timer_and_by_a_settle
    [-> { UI.run_timers }, nil].each do |by_timer|
      session = Sessions.for(Sketchup::Model.new)
      runs = 0
      work = PhComposer::DeferredWork.new(session) { |_jobs| runs += 1 }
      work.queue(:job, 1)
      session.model.close

      by_timer ? by_timer.call : work.settle

      assert_equal 0, runs
      refute work.pending?
    end
  end

  def test_a_timer_for_a_session_does_nothing_once_its_model_has_closed
    session = Sessions.for(Sketchup::Model.new)
    ran = []
    PhComposer::CoalescedTimer.new(session).schedule { ran << :session }
    PhComposer::CoalescedTimer.new.schedule { ran << :plain }
    session.model.close

    UI.run_timers

    assert_equal [:plain], ran
  end
end
