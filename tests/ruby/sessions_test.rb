# frozen_string_literal: true

require_relative "../test_helper"

class SessionsTest < PhComposerTestCase
  Sessions = PhComposer::Sessions

  def test_every_open_model_keeps_its_own_session_across_activation
    first = Sketchup.active_model
    second = Sketchup::Model.new
    first_session = Sessions.for(first)
    second_session = Sessions.for(second)

    notify_app(:onActivateModel, second)
    notify_app(:onActivateModel, first)

    refute_equal first_session.id, second_session.id
    assert_same first_session, Sessions.find(first_session.id)
    assert_same second_session, Sessions.find(second_session.id)
  end

  def test_a_closed_models_session_is_dropped_and_its_observers_removed
    model = Sketchup::Model.new
    session = Sessions.for(model)

    model.close

    assert_nil Sessions.find(session.id)
    refute_includes model.observers, session.observers.model
    refute session.valid?
  end

  def test_a_session_whose_observers_were_never_attached_still_detaches
    model = Sketchup::Model.new
    session = PhComposer::ModelSession.new(model)
    Sessions.send(:sessions)[model.object_id] = session

    assert Sessions.detach(model)
    refute session.valid?
  end

  # An extension's state object can fail as its Model closes. What the others gave SketchUp is let go all the same.
  def test_a_state_that_fails_to_detach_is_logged_and_the_others_still_detach
    model = Sketchup::Model.new
    session = Sessions.for(model)
    failing = Object.new.tap { |state| state.define_singleton_method(:detach) { raise NotImplementedError, "no" } }
    detached = []
    session.feature_state(:failing) { failing }
    session.feature_state(:last) { Object.new.tap { |state| state.define_singleton_method(:detach) { detached << 1 } } }
    session.request_refresh
    refresh_timer = session.refresh.instance_variable_get(:@timer)
    logged = []

    PhComposer::Diagnostics.stub(:exception, ->(event, error) { logged << [event, error.class] }) do
      model.close
      Sessions.all
    end

    assert_equal [["session_detach", NotImplementedError]], logged
    assert_equal [1], detached
    refute UI.run_timer(refresh_timer), "the host no longer holds the refresh"
  end

  # A closed Model's view raises when asked, as SketchUp's did on 26.1.188 (context/SKETCHUP_HOST_BEHAVIOR.md):
  # pruning it never raises, and its session still drops its deferred work.
  def test_pruning_a_closed_model_whose_view_raises_still_detaches_its_session
    model = Sketchup::Model.new
    session = Sessions.for(model)
    deferred = session.feature_state(:test) { PhComposer::DeferredWork.new(session) { |_jobs| nil } }
    deferred.queue(:job, 1)
    model.define_singleton_method(:valid?) { false }
    model.define_singleton_method(:active_view) { raise TypeError, "reference to deleted Model" }

    assert_nil Sessions.find(session.id)
    refute session.valid?
    refute deferred.pending?
  end

  def test_installing_registers_the_observer_and_opening_the_active_model_creates_its_session
    created = []
    unsubscribe = Sessions.on_host_event(:session_created) { |session| created << session }
    Sessions.reset
    assert_empty created
    Sessions.open_active
    assert_equal [Sketchup.active_model], created.map(&:model)
  ensure
    unsubscribe&.call
  end

  # The host can create a Model's session before its file has loaded, so opening it reports again.
  def test_opening_a_model_reports_model_opened_to_its_existing_session
    model = Sketchup.active_model
    session = Sessions.for(model)
    opened = []
    unsubscribe = Sessions.on_host_event(:model_opened) { |reported| opened << reported }
    notify_app(:onOpenModel, model)
    assert_equal [session], opened
  ensure
    unsubscribe&.call
  end

  def test_reopening_a_file_creates_a_new_session_identity
    model = Sketchup.active_model
    model.save("/tmp/ph-composer-sessions.skp")
    before = Sessions.for(model).id

    Sketchup.open_file("/tmp/ph-composer-sessions.skp")

    refute_equal before, Sessions.for(Sketchup.active_model).id
  end

  def test_the_revision_starts_at_one_and_advances_on_external_commits_undo_redo_and_path_changes
    model = Sketchup.active_model
    session = Sessions.for(model)
    assert_equal 1, session.revision

    model.start_operation("External edit")
    model.set_attribute("test", "value", 1)
    model.commit_operation
    assert_equal 2, session.revision

    model.undo
    model.redo
    model.active_path = []
    assert_equal 5, session.revision
  end

  def test_only_a_native_line_commit_on_the_measured_host_delays_background_panel_work
    model = Sketchup.active_model
    session = Sessions.for(model)
    model.tools.use_native_tool("SketchTool", 1)
    assert_equal 0.0, session.panel_line_quiet_remaining
    session.host_event(:transaction_committed)
    assert_equal 0.0, session.panel_line_quiet_remaining

    Sketchup.version_value = "26.1.188"
    session.host_event(:transaction_committed)
    assert_operator session.panel_line_quiet_remaining, :>, 0.0
    session.host_event(:transaction_undone)
    assert_equal 0.0, session.panel_line_quiet_remaining
    session.host_event(:transaction_committed)
    session.host_event(:transaction_redone)
    assert_equal 0.0, session.panel_line_quiet_remaining

    session.operating { session.host_event(:transaction_committed) }
    assert_equal 0.0, session.panel_line_quiet_remaining
    model.tools.use_native_tool("MoveTool", 1)
    session.host_event(:transaction_committed)
    assert_equal 0.0, session.panel_line_quiet_remaining
  end

  def test_selection_and_save_do_not_advance_the_revision
    model = Sketchup.active_model
    session = Sessions.for(model)

    model.selection.add(Sketchup::Face.new(1)) if model.selection.respond_to?(:add)
    model.save("/tmp/ph-composer-sessions-save.skp")

    assert_equal 1, session.revision
  end

  def test_an_own_mutation_advances_the_revision_once_whenever_its_commit_callback_arrives
    model = Sketchup.active_model
    session = Sessions.for(model)

    session.mutate do
      PhComposer::ModelOperation.perform(model, "Own edit") { model.set_attribute("test", "value", 1) }
      true
    end

    assert_equal 2, session.revision
  end

  # The same own commit with its callback delivered after the mutation returns, as SketchUp does
  # for user actions (context/SKETCHUP_HOST_BEHAVIOR.md): recognized, then a later commit counts.
  def test_an_own_commit_whose_callback_arrives_later_is_recognized_once
    model = Sketchup.active_model
    session = Sessions.for(model)
    observers = model.observers.dup
    observers.each { |observer| model.remove_observer(observer) }

    session.mutate do
      PhComposer::ModelOperation.perform(model, "Own edit") { model.set_attribute("test", "value", 1) }
      true
    end
    observers.each { |observer| model.add_observer(observer) }
    session.host_event(:transaction_committed)
    assert_equal 2, session.revision

    session.host_event(:transaction_committed)
    assert_equal 3, session.revision
  end

  # SketchUp reports the transactions of an operation on a Model it is not showing to the shown Model's
  # observers, naming the shown Model (context/SKETCHUP_HOST_BEHAVIOR.md). The session inside its own
  # operation claims them: the shown Model's revision stays, and the hidden Model's next edit still counts.
  def test_an_operation_on_a_model_not_shown_reported_to_the_shown_model_is_its_own
    shown = Sketchup.active_model
    hidden = Sketchup::Model.new
    shown_session = Sessions.for(shown)
    hidden_session = Sessions.for(hidden)
    revisions = [shown_session.revision, hidden_session.revision]

    hidden_session.mutate do
      shown_session.observers.model.onTransactionCommit(shown)
      true
    end
    assert_equal [revisions[0], revisions[1] + 1], [shown_session.revision, hidden_session.revision]

    hidden_session.observers.model.onTransactionCommit(hidden)
    assert_equal revisions[1] + 2, hidden_session.revision
  end

  # The hidden Model's own commit whose callback reaches the shown Model's observer after the mutation
  # returns: the hidden session takes it as its own, so no stale own commit is left to swallow its next
  # outside change, and the shown Model's revision advances, since SketchUp does not say which Model it was.
  def test_a_later_own_commit_of_a_model_not_shown_is_taken_there_and_still_advances_the_shown_model
    shown = Sketchup.active_model
    shown_session = Sessions.for(shown)
    hidden_session = Sessions.for(Sketchup::Model.new)
    hidden_session.mutate { true }
    revisions = [shown_session.revision, hidden_session.revision]

    shown_session.observers.model.onTransactionCommit(shown)
    assert_equal [revisions[0] + 1, revisions[1]], [shown_session.revision, hidden_session.revision]

    shown_session.observers.model.onTransactionCommit(shown)
    assert_equal [revisions[0] + 2, revisions[1] + 1], [shown_session.revision, hidden_session.revision]
  end

  # SketchUp reports an outside script's operation on a Model it is not showing to the shown Model's
  # observers (context/SKETCHUP_HOST_BEHAVIOR.md), so with two Models open a commit nothing owns may be
  # either one's: every open session's revision advances.
  def test_a_commit_no_operation_owns_advances_every_open_sessions_revision
    shown = Sketchup.active_model
    shown_session = Sessions.for(shown)
    hidden_session = Sessions.for(Sketchup::Model.new)
    revisions = [shown_session.revision, hidden_session.revision]

    shown_session.observers.model.onTransactionCommit(shown)

    assert_equal revisions.map(&:succ), [shown_session.revision, hidden_session.revision]
  end

  # The other sessions get the revision alone: host events, the export generation and deferred work follow
  # the Model SketchUp names, so an edit of the shown Model does not abort a hidden Model's export.
  def test_the_other_sessions_get_only_a_revision_for_a_commit_no_operation_owns
    shown = Sketchup.active_model
    shown_session = Sessions.for(shown)
    hidden_session = Sessions.for(Sketchup::Model.new)
    generation = hidden_session.export_generation
    heard = []
    unsubscribe = Sessions.on_host_event(:transaction_committed) { |session| heard << session }

    shown_session.observers.model.onTransactionCommit(shown)

    assert_equal [[shown_session], generation], [heard, hidden_session.export_generation]
  ensure
    unsubscribe&.call
  end

  # Native Undo and Redo act on the shown Model only, so their callbacks stay with it.
  def test_undo_and_redo_with_two_models_open_advance_only_the_shown_session
    shown = Sketchup.active_model
    shown_session = Sessions.for(shown)
    hidden_session = Sessions.for(Sketchup::Model.new)
    revisions = [shown_session.revision, hidden_session.revision]

    shown_session.observers.model.onTransactionUndo(shown)
    shown_session.observers.model.onTransactionRedo(shown)

    assert_equal [revisions[0] + 2, revisions[1]], [shown_session.revision, hidden_session.revision]
  end

  # SketchUp 26.1.188 reports an aborted operation as an Undo (context/SKETCHUP_HOST_BEHAVIOR.md);
  # inside the session's own operation that is its abort and changes nothing.
  def test_the_undo_callback_for_an_own_abort_does_not_advance_the_revision
    model = Sketchup.active_model
    session = Sessions.for(model)

    assert_raises(IOError) do
      session.mutate do
        PhComposer::ModelOperation.perform(model, "Own edit") { raise IOError, "failed" }
      end
    end

    assert_equal 1, session.revision
  end

  def test_a_commit_followed_by_an_exception_still_advances_the_revision
    model = Sketchup.active_model
    session = Sessions.for(model)

    assert_raises(RuntimeError) do
      session.mutate do
        PhComposer::ModelOperation.perform(model, "Own edit") { model.set_attribute("test", "value", 1) }
        raise "after the commit"
      end
    end

    assert_equal 2, session.revision
  end

  def test_a_mutation_that_commits_nothing_leaves_the_revision
    session = Sessions.for(Sketchup.active_model)

    session.mutate { false }

    assert_equal 1, session.revision
  end

  def test_a_session_is_busy_for_a_whole_change_or_while_a_feature_state_has_pending_work
    session = Sessions.for(Sketchup.active_model)
    assert_nil session.busy_reason

    during = nil
    session.exclusive { during = session.busy_reason }
    assert_nil session.busy_reason
    assert_match(/still running/, during)

    work = Struct.new(:pending?).new(true)
    session.feature_state(:sessions_test) { work }
    assert_match(/deferred work/, session.busy_reason)
  end

  private

  def notify_app(callback, model)
    Sketchup.instance_variable_get(:@observers).each do |observer|
      observer.public_send(callback, model) if observer.respond_to?(callback)
    end
  end
end
