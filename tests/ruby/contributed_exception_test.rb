# frozen_string_literal: true

require_relative "../test_helper"

# What dispatch answers when a contributed handler or step raises something that is not a StandardError, such
# as an outside feature's unimplemented method or failed `require` (context/CONTRACTS.md, "Retries").
class ContributedExceptionTest < PhComposerTestCase
  API = PhComposer::API
  OBJECT = { "type" => "object" }.freeze
  PASSING = Class.new(Exception) # stands for Interrupt, which ends Minitest
  RAISED = { "not_implemented" => NotImplementedError, "load" => LoadError, "stack" => SystemStackError,
             "passing" => PASSING }.freeze

  KIND = PhComposer::Records::RecordKind.new(
    :id => "test.raising.record", :label => "Test record", :schema_version => 1, :id_prefix => "trr", :fields => [],
    :store => PhComposer::Records::DictionaryStore.new("test.raising.record")
  )

  # Adds a Group holding an Edge, since SketchUp erases one left empty, then raises what `failure` names, or nothing.
  # `unread` names the method that raises when dispatch reads it, "cyclic" an `affected` that cannot be copied.
  AddGroupStep = Struct.new(:failure, :unread) do
    def descriptor
      raise NotImplementedError if unread == "descriptor"

      { "name" => "add_group" }
    end

    def affected
      raise NotImplementedError if unread == "affected"

      [].tap { |rows| rows << rows if unread == "cyclic" }
    end

    def apply(model, _slots)
      model.entities.add_group.entities.add_line(Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(1, 0, 0))
      raise ContributedExceptionTest.cyclic_refusal if failure == "cyclic"
      return PhComposer::ModelOperation.perform(model, "Nested") { true } if failure == "nested"

      raise RAISED.fetch(failure), "/Users/example/private" if failure
    end
  end

  # A refusal whose detail holds itself, so it cannot be copied into an outcome.
  def self.cyclic_refusal
    detail = {}
    PhComposer::CodedError.new("validation.failed", "Refused.", detail.merge!("self" => detail))
  end

  def self.scope(params)
    case params["capture"]
    when "load" then UnreadableScope.new([], LoadError)
    when "coded" then UnreadableScope.new([], PhComposer::CodedError.new("target.not_found", "It is gone."))
    when "user" then UnreadableScope.new([], PhComposer::UserError.new("It is gone."))
    when "slow" then SlowScope.new([])
    when "cyclic" then UnreadableScope.new([], cyclic_refusal)
    else (params["unchecked"] ? UncheckedScope : PhComposer::Operations::EntityScope).new([])
    end
  end

  # A scope during whose capture a permission lapses.
  class SlowScope < PhComposer::Operations::EntityScope
    attr_reader :lapsed

    def capture(_model)
      super.tap { @lapsed = true }
    end
  end

  # A scope whose check after the abort raises.
  class UncheckedScope < PhComposer::Operations::EntityScope
    def unchanged?(_model, _before)
      raise LoadError
    end
  end

  # A scope that cannot be read before the operation: unfinished, or refusing with a code.
  class UnreadableScope < PhComposer::Operations::EntityScope
    def initialize(path, error)
      super(path)
      @error = error
    end

    def capture(_model)
      raise @error
    end
  end

  def setup
    super
    PhComposer::Registry.install([probe])
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
  end

  def test_a_handler_that_raises_one_fails_with_no_effect_and_its_retry_repeats_the_outcome
    %w[not_implemented load stack].each.with_index(1) do |failure, sequence|
      failed = change({ "handler" => failure }, sequence)

      assert_equal %w[failed operation.failed none], failed.values_at("status", "code", "effect"), failure
      assert_equal RAISED.fetch(failure).name, failed.dig("detail", "error_class")
      refute_includes JSON.generate(failed), "/Users/"
      assert_equal failed, change({ "handler" => failure }, sequence)
    end
    assert_writable(4)
  end

  def test_a_step_that_raises_one_rolls_back_and_its_retry_repeats_the_outcome
    %w[not_implemented load stack].each.with_index(1) do |failure, sequence|
      failed = change({ "step" => failure }, sequence)

      assert_equal %w[failed operation.failed rolled_back], failed.values_at("status", "code", "effect"), failure
      assert_equal RAISED.fetch(failure).name, failed.dig("detail", "error_class")
      assert_empty @model.entities.to_a
      assert_equal failed, change({ "step" => failure }, sequence)
    end
    assert_writable(4)
  end

  # Interrupt and SystemExit are not answered for: they reach the caller, once the request has an outcome.
  def test_any_other_exception_reaches_the_caller_after_the_request_is_retained
    %w[handler step].each.with_index(1) do |place, sequence|
      revision = @session.revision
      assert_raises(PASSING) { change({ place => "passing" }, sequence, revision) }

      assert_empty @model.entities.to_a, place
      retried = change({ place => "passing" }, sequence, revision)
      assert_equal %w[failed operation.rollback_unverified unknown], retried.values_at("status", "code", "effect")
    end
    assert_writable(3)
  end

  # The change is already committed and retained, so the answer still says so.
  def test_a_subscriber_that_raises_one_does_not_change_the_outcome
    unsubscribe = PhComposer::Sessions.on_change { |*_change| raise NotImplementedError }

    committed = change({}, 1)

    assert_equal %w[completed committed], committed.values_at("status", "effect")
    assert_equal committed, API.outcome(:context => @context, :request => { "sequence" => 1 })
  ensure
    unsubscribe&.call
  end

  # `affected` is read while the operation can still be aborted, so what cannot be answered is never committed.
  def test_a_step_whose_affected_cannot_be_read_rolls_back
    %w[affected cyclic].each.with_index(1) do |unread, sequence|
      revision = @session.revision
      failed = change({ "unread" => unread }, sequence)

      assert_equal %w[failed operation.failed rolled_back], failed.values_at("status", "code", "effect"), unread
      assert_equal [revision, []], [@session.revision, @model.entities.to_a]
      assert_equal failed, change({ "unread" => unread }, sequence)
    end
    assert_writable(3)
  end

  # Records are written after every step, so both kinds of write are undone.
  def test_a_step_whose_affected_cannot_be_read_rolls_back_a_record_written_beside_it
    failed = change({ "unread" => "affected", "record" => true }, 1)

    assert_equal %w[failed operation.failed rolled_back], failed.values_at("status", "code", "effect")
    assert_equal [[], []], [KIND.store.ids(@model), @model.entities.to_a]
    assert_equal "completed", change({ "record" => true }, 2).fetch("status")
    assert_equal 1, KIND.store.ids(@model).length
  end

  def test_what_raises_before_the_operation_opens_has_no_effect
    refused = %w[refused validation.failed none]
    { { "unread" => "descriptor" } => %w[failed operation.failed none],
      { "capture" => "load" } => %w[failed operation.failed none],
      { "capture" => "coded" } => %w[refused target.not_found none],
      { "capture" => "user" } => refused,
      { "capture" => "cyclic" } => refused }.each.with_index(1) do |(params, expected), sequence|
      failed = change(params, sequence)

      assert_equal expected, failed.values_at("status", "code", "effect"), params.inspect
      assert_empty @model.operations
      assert_equal failed, change(params, sequence)
    end
    assert_writable(6)
  end

  # Nothing opened, so there is nothing to abort or check.
  def test_an_operation_that_does_not_open_has_no_effect
    aborts = 0
    @model.define_singleton_method(:abort_operation) { aborts += 1 }
    revision = @session.revision
    [-> { false }, -> { raise "broken" }].each.with_index(1) do |start, sequence|
      @model.define_singleton_method(:start_operation) { |*_args| start.call }
      failed = change({}, sequence)

      assert_equal %w[failed operation.failed none], failed.values_at("status", "code", "effect")
      assert_equal [revision, [], 0], [@session.revision, @model.entities.to_a, aborts]
      assert_equal failed, change({}, sequence)
    end
    %i[start_operation abort_operation].each { |name| @model.singleton_class.remove_method(name) }
    assert_writable(3)
  end

  def test_a_refused_commit_answers_what_the_check_after_the_abort_found
    @model.define_singleton_method(:commit_operation) { false }
    { {} => %w[failed operation.failed rolled_back],
      { "unchecked" => true } => %w[failed operation.rollback_unverified unknown] }
      .each.with_index(1) do |(params, expected), sequence|
      failed = change(params, sequence)

      assert_equal expected, failed.values_at("status", "code", "effect")
      assert_empty @model.entities.to_a
      assert_equal failed, change(params, sequence)
    end
    @model.singleton_class.remove_method(:commit_operation)
    assert_writable(3)
  end

  # The step's own start is refused with the error a refused outer start raises, but the change had opened.
  def test_a_step_whose_own_operation_is_refused_rolls_back
    failed = change({ "step" => "nested" }, 1)

    assert_equal %w[failed operation.failed rolled_back], failed.values_at("status", "code", "effect")
    assert_equal "PhComposer::ModelOperation::OperationError", failed.dig("detail", "error_class")
    assert_empty @model.entities.to_a
    assert_equal failed, change({ "step" => "nested" }, 1)
    assert_writable(2)
  end

  # A time-bound permission can lapse while the digest or the pre-image is read, so its check follows both.
  def test_a_commit_check_runs_after_the_last_step_or_scope_call_before_the_operation
    refused = change({ "capture" => "slow" }, 1)

    assert_equal %w[refused target.not_found none], refused.values_at("status", "code", "effect")
    assert_empty @model.operations
    assert_equal refused, change({ "capture" => "slow" }, 1)
    assert_writable(2)
  end

  def test_a_rollback_check_that_raises_one_is_reported_as_unknown
    failed = change({ "step" => "load", "unchecked" => true }, 1)

    assert_equal %w[failed operation.rollback_unverified unknown], failed.values_at("status", "code", "effect")
    assert_equal failed, change({ "step" => "load", "unchecked" => true }, 1)
    assert_writable(2)
  end

  # The effect is what the check after the abort found, whatever the step's own refusal carried.
  def test_a_step_refusal_that_cannot_be_copied_keeps_the_rollback_effect
    rolled_back = change({ "step" => "cyclic" }, 1)
    assert_equal ["rolled_back", { "cause" => "validation.failed", "detail" => nil }],
                 [rolled_back.fetch("effect"), rolled_back.fetch("detail").slice("cause", "detail")]
    assert_equal rolled_back, change({ "step" => "cyclic" }, 1)

    @model.define_singleton_method(:abort_operation) { true }
    unknown = change({ "step" => "cyclic" }, 2)
    assert_equal %w[operation.rollback_unverified unknown], unknown.values_at("code", "effect")
    assert_equal unknown, change({ "step" => "cyclic" }, 2)
  end

  # Nothing was written, whatever the refusal carried, so the answer keeps its code and leaves the detail out.
  def test_a_handler_refusal_that_cannot_be_copied_keeps_its_code_and_effect
    refused = change({ "cyclic" => true }, 1)

    assert_equal ["refused", "validation.failed", "none", nil], refused.values_at("status", "code", "effect", "detail")
    assert_equal refused, change({ "cyclic" => true }, 1)
    assert_writable(2)
  end

  # An outcome the store cannot copy must not leave the request pending.
  def test_an_outcome_that_cannot_be_retained_is_replaced_by_one_that_can
    cyclic = {}
    cyclic["self"] = cyclic
    unknown = { "effect" => "unknown" }

    answered = @session.outcomes.retaining("caller", 1, "digest", :name => "probe", :unanswered => -> { unknown }) do
      cyclic
    end

    assert_equal [unknown, unknown], [answered, @session.outcomes.retained("caller", 1)]
  end

  def test_a_read_or_a_preview_that_raises_one_is_a_failed_outcome
    params = { "handler" => "not_implemented" }
    [API.query(:context => @context, :name => "test.raising.read", :params => params),
     API.preview(:context => @context, :name => "test.raising.change", :params => params)].each do |failed|
      assert_equal %w[failed operation.failed none], failed.values_at("status", "code", "effect")
      assert_equal "NotImplementedError", failed.dig("detail", "error_class")
    end
  end

  private

  def assert_writable(sequence)
    assert_nil @session.busy_reason
    assert_equal %w[completed committed], change({}, sequence).values_at("status", "effect")
    assert_equal 1, @model.entities.to_a.length
  end

  # A retry repeats the whole request; none of these failures moves the revision.
  def change(params, sequence, revision = @session.revision)
    API.invoke(:context => @context, :name => "test.raising.change", :params => params,
               :request => { "sequence" => sequence, "expected_revision" => revision })
  end

  def probe
    raising = lambda do |request|
      failure = request.params["handler"]
      raise RAISED.fetch(failure), "/Users/example/private" if failure

      {}
    end
    Module.new do
      define_singleton_method(:name) { "RaisingProbe" }
      define_singleton_method(:install) do |registry|
        scope = registry.feature("test.raising", :contract_version => 1)
        scope.record_kind(KIND)
        common = { :description => "Raise as asked.", :params => OBJECT, :result => OBJECT,
                   :refuses => %w[target.not_found validation.failed] }
        scope.query("test.raising.read", **common, &raising)
        scope.action("test.raising.change", **common, :undo_name => "Add Group",
                                                      :side_effects => "Adds a Group.") do |request, proposal|
          step = AddGroupStep.new(*request.params.values_at("step", "unread"))
          touched = ContributedExceptionTest.scope(request.params)
          proposal.add_step(step, :scopes => [touched])
          proposal.add_commit_check do
            lapsed = touched.is_a?(SlowScope) && touched.lapsed
            raise PhComposer::CodedError.new("target.not_found", "It is gone.") if lapsed
          end
          request.engine.propose_create(KIND.id, proposal, :values => {}) if request.params["record"]
          raise ContributedExceptionTest.cyclic_refusal if request.params["cyclic"]

          raising.call(request)
        end
      end
    end
  end
end
