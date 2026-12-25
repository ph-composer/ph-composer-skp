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

  # Adds a Group holding an Edge, since SketchUp erases one left empty, then raises what `failure` names, or nothing.
  AddGroupStep = Struct.new(:failure) do
    def descriptor
      { "name" => "add_group" }
    end

    def affected
      []
    end

    def apply(model, _slots)
      model.entities.add_group.entities.add_line(Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(1, 0, 0))
      raise ContributedExceptionTest.cyclic_refusal if failure == "cyclic"
      raise RAISED.fetch(failure), "/Users/example/private" if failure
    end
  end

  # A refusal whose detail holds itself, so it cannot be copied into an outcome.
  def self.cyclic_refusal
    detail = {}
    PhComposer::CodedError.new("validation.failed", "Refused.", detail.merge!("self" => detail))
  end

  # A scope whose check after the abort raises.
  class UncheckedScope < PhComposer::Operations::EntityScope
    def unchanged?(_model, _before)
      raise LoadError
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

  # A detail that holds itself cannot be copied into the store, and must not leave the request pending.
  def test_an_outcome_that_cannot_be_retained_is_replaced_by_one_that_can
    failed = change({ "cyclic" => true }, 1)

    assert_equal %w[failed operation.rollback_unverified unknown], failed.values_at("status", "code", "effect")
    assert_equal failed, change({ "cyclic" => true }, 1)
    assert_writable(2)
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
        common = { :description => "Raise as asked.", :params => OBJECT, :result => OBJECT, :refuses => [] }
        scope.query("test.raising.read", **common, &raising)
        scope.action("test.raising.change", **common, :undo_name => "Add Group",
                                                      :side_effects => "Adds a Group.") do |request, proposal|
          scope_class = request.params["unchecked"] ? UncheckedScope : PhComposer::Operations::EntityScope
          proposal.add_step(AddGroupStep.new(request.params["step"]), :scopes => [scope_class.new([])])
          raise ContributedExceptionTest.cyclic_refusal if request.params["cyclic"]

          raising.call(request)
        end
      end
    end
  end
end
