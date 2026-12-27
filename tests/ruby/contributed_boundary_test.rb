# frozen_string_literal: true

require_relative "../test_helper"

# The boundaries besides dispatch that run contributed code: a host follow-up, the calls one contributor makes on
# another, the native menus and Setup entries, and `install`. Each contains what an outside feature's unimplemented
# method or failed `require` raises, which is not a StandardError (context/TECH_STACK.md, "Errors").
class ContributedBoundaryTest < PhComposerTestCase
  API = PhComposer::API
  Commands = PhComposer::Commands
  OBJECT = { "type" => "object" }.freeze
  KIND = "probe.base.item"
  APPLY = "probe.base.apply"
  FOLLOW = "probe.base.follow"
  TRANSITION = "probe.base.moved"
  DICTIONARY = "probe_steps"
  PASSING = Class.new(Exception) # stands for Interrupt, which ends Minitest
  ERRORS = [NotImplementedError, LoadError, SystemStackError].freeze

  # Writes one Model attribute, restorable, and raises what it is given while applying or restoring. It keeps the
  # Model from `apply`, so it cannot restore what it never applied. The Model holds the order of the restores.
  Step = Struct.new(:key, :on_apply, :on_restore, keyword_init: true) do
    def descriptor
      { "name" => "write", "key" => key }
    end

    def affected
      []
    end

    def apply(model, _slots)
      @model = model
      model.set_attribute(DICTIONARY, key, "written")
      raise on_apply if on_apply
    end

    def restore
      raise on_restore if on_restore
      raise "#{key} was asked to restore and never applied" unless @model

      @model.set_attribute(DICTIONARY, key, "restored")
      @model.set_attribute(DICTIONARY, "order", [*@model.get_attribute(DICTIONARY, "order"), key])
    end
  end

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
  end

  def test_a_follow_up_step_that_raises_one_restores_the_earlier_steps_and_closes_the_operation
    ERRORS.each do |error|
      install([Step.new(:key => "first"), Step.new(:key => "second", :on_apply => error)])

      result = PhComposer::HostFollowUp.run(@session, FOLLOW, [{}])

      assert_equal ["failed", true], result.values_at("status", "restored"), error.name
      assert_equal %w[restored restored], written("first", "second")
      assert_joined_and_writable
    end
  end

  def test_a_restore_that_raises_one_is_reported_and_the_other_steps_still_restore
    install([Step.new(:key => "first"), Step.new(:key => "second", :on_restore => LoadError),
             Step.new(:key => "third", :on_apply => NotImplementedError)])

    result = PhComposer::HostFollowUp.run(@session, FOLLOW, [{}])

    assert_equal ["failed", false], result.values_at("status", "restored")
    assert_equal %w[restored written restored], written("first", "second", "third")
    assert_joined_and_writable
  end

  def test_a_follow_up_restores_only_the_steps_it_started_last_first
    install([Step.new(:key => "first"), Step.new(:key => "second", :on_apply => IOError), Step.new(:key => "third")])

    result = PhComposer::HostFollowUp.run(@session, FOLLOW, [{}])

    assert_equal ["failed", true], result.values_at("status", "restored")
    assert_equal ["restored", "restored", nil], written("first", "second", "third")
    assert_equal [%w[second first]], written("order")
    refute_includes PhComposer::Diagnostics.tail.join, "follow_up_restore"
    assert_joined_and_writable
  end

  # Interrupt and SystemExit are not answered for, but the operation still closes with nothing half written.
  def test_any_other_exception_in_a_follow_up_reaches_the_caller_after_the_steps_restore
    install([Step.new(:key => "first"), Step.new(:key => "second", :on_apply => PASSING), Step.new(:key => "third")])

    assert_raises(PASSING) { PhComposer::HostFollowUp.run(@session, FOLLOW, [{}]) }

    assert_equal ["restored", "restored", nil], written("first", "second", "third")
    refute_includes PhComposer::Diagnostics.tail.join, "follow_up_restore"
    assert_joined_and_writable
  end

  def test_a_handler_that_rescues_one_from_another_contributor_commits_nothing
    install
    assert_equal "committed", invoke({})["effect"]
    %w[participant retargeter transition].each do |from|
      failed = invoke("from" => from)

      assert_equal %w[failed operation.failed none], failed.values_at("status", "code", "effect"), from
      assert_equal "NotImplementedError", failed.dig("detail", "error_class")
      assert_equal 1, items.length, from
    end
    assert_equal "committed", invoke({})["effect"]
  end

  def test_a_menu_test_that_raises_one_costs_only_its_own_item
    install_menus
    scope = Commands.feature_groups(@session, true) { false }.to_h.fetch("Probe")

    assert_equal ["probe.menu.kept"], scope.map(&:name)
    assert_includes PhComposer::Diagnostics.tail.join, "menu_failed"
  end

  def test_a_toolbar_item_that_raises_one_costs_only_its_own_button
    Commands.reset_for_test
    Commands.install
    added = 0
    Commands.toolbar.define_singleton_method(:add_item) do |command|
      added += 1
      raise NotImplementedError if added == 1

      super(command)
    end
    install_feature("probe.bar") do |scope|
      %w[broken kept].each do |name|
        scope.toolbar_item("probe.bar.#{name}", :label => name, :icon_mac => "/a.pdf", :icon_win => "/a.svg",
                                                :state => ->(_session) { raise LoadError }) { |_session| nil }
      end
    end

    assert_equal ["probe.bar.kept"], Commands.toolbar_commands.keys
    assert_equal MF_UNCHECKED, Commands.toolbar_commands.fetch("probe.bar.kept").validation_proc.call
  end

  def test_a_setup_summary_that_raises_one_costs_only_its_own_line
    install_menus

    listed = PhComposer::SetupEntries.list(@session).select { |entry| entry["name"].start_with?("probe.") }

    assert_equal [["probe.menu.broken", nil], ["probe.menu.kept", "Ready"]],
                 listed.map { |entry| entry.values_at("name", "summary") }
  end

  def test_an_install_that_raises_one_is_refused_by_name_and_the_next_feature_installs
    error = assert_raises(PhComposer::RegistrationError) do
      PhComposer::Registry.install([feature("Broken") { |_registry| raise LoadError, "cannot load such file" }])
    end

    assert_equal ["Broken could not install: cannot load such file"], error.diagnostics.map(&:message)
    install_menus
    assert PhComposer::Registry.installed?("probe.menu")
  end

  # The observer callback that published the event must not raise into SketchUp.
  def test_a_host_event_subscriber_that_raises_one_is_logged
    unsubscribe = PhComposer::Sessions.on_host_event(:container_added) { raise NotImplementedError }

    @model.entities << Sketchup::Group.new(20, Sketchup::Entities.new([]))

    assert_includes PhComposer::Diagnostics.tail.join, "container_added"
  ensure
    unsubscribe&.call
  end

  private

  def feature(name = "Probe", &install)
    Module.new do
      define_singleton_method(:name) { name }
      define_singleton_method(:install, &install)
    end
  end

  def install_feature(id, **options)
    PhComposer::Registry.install([feature { |registry| yield registry.feature(id, :contract_version => 1, **options) }])
  end

  # The base feature's `follow` proposes `steps`; its `apply` stages an item, then rescues what the contributor
  # named by `from` raises. The outside feature contributes the retargeter and the transition.
  def install(steps = [])
    PhComposer::Registry.reset
    kind = item_kind
    common = { :description => "Test only.", :params => OBJECT, :result => OBJECT, :refuses => [],
               :side_effects => "Test only." }
    install_feature("probe.base") do |scope|
      scope.record_kind(kind)
      scope.proposal_participant("probe.base.join", :description => "Raise.", :params => OBJECT, :result => OBJECT,
                                                    :refuses => [], :examples => [{}]) { raise NotImplementedError }
      scope.action(FOLLOW, **common, :undo_name => "Follow") do |_request, proposal|
        steps.each { |step| proposal.add_step(step, :scopes => []) }
        {}
      end
      scope.action(APPLY, **common, :undo_name => "Apply", :participants => ["probe.base.join"],
                                    :transitions => [TRANSITION]) do |request, proposal|
        request.engine.propose_create(KIND, proposal, :values => { "label" => "One" })
        call_contributor(request)
        {}
      end
    end
    install_feature("probe.outside", :requires => ["probe.base"]) do |scope|
      scope.reference_retargeter("probe.outside.retarget", :target_kind => KIND) { |*_args| raise NotImplementedError }
      scope.transition_contributor("probe.outside.moved", :transition => TRANSITION) { raise NotImplementedError }
    end
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def item_kind
    label = PhComposer::Records::Field.new(:key => "label", :schema => { "type" => "string" }, :required => true)
    PhComposer::Records::RecordKind.new(:id => KIND, :label => "Item", :schema_version => 1, :id_prefix => "pri",
                                        :fields => [label])
  end

  def call_contributor(request)
    case request.params["from"]
    when "participant" then request.participate("probe.base.join")
    when "retargeter" then request.retarget_references(KIND, :from => items.first, :to => nil)
    when "transition" then request.contribute_transition(TRANSITION, {})
    end
  rescue NotImplementedError
    nil # The caller recovers; the proposal does not.
  end

  def install_menus
    install_feature("probe.menu") do |scope|
      raising = ->(_argument) { raise NotImplementedError }
      scope.menu_item("probe.menu.broken", :label => "Broken", :menu => "Probe", :in_setup => true,
                                           :available => raising, :summary => raising) { |_session| nil }
      scope.menu_item("probe.menu.kept", :label => "Kept", :menu => "Probe", :in_setup => true,
                                         :summary => ->(_session) { "Ready" }) { |_session| nil }
    end
  end

  def invoke(params)
    API.invoke(:context => @context, :name => APPLY, :params => params,
               :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision })
  end

  def items
    PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).ids(KIND)
  end

  def written(*keys)
    keys.map { |key| @model.get_attribute(DICTIONARY, key) }
  end

  # The follow-up committed rather than aborted, which would undo the user's own step, and the next write completes.
  def assert_joined_and_writable
    refute_includes @model.operations.map(&:last), :aborted
    assert_nil @session.busy_reason
    assert_equal %w[completed committed], invoke({}).values_at("status", "effect")
  end
end
