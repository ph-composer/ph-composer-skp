# frozen_string_literal: true

require "delegate"
require_relative "../test_helper"

# The session reports each Group or ComponentInstance added to any container as `container_added`, for
# reconcilers that must see a native copy arrive (context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit
# contexts"). The subscriber here is synthetic: the watch names no feature.
class ContainerWatchTest < PhComposerTestCase
  def setup
    super
    @model = Sketchup.active_model
    @nested = Sketchup::Group.new(11, Sketchup::Entities.new([]))
    @model.entities << Sketchup::Group.new(10, Sketchup::Entities.new([@nested]))
    @session = PhComposer::Sessions.for(@model)
    @added = []
    @unsubscribe = PhComposer::Sessions.on_host_event(:container_added) { |_session, entity| @added << entity }
  end

  def teardown
    @unsubscribe.call
    super
  end

  def test_an_addition_at_any_depth_is_reported_with_the_entity
    root = Sketchup::Group.new(20, Sketchup::Entities.new([]))
    @model.entities << root
    @nested.entities << Sketchup::Face.new(30)
    deep = Sketchup::Group.new(31, Sketchup::Entities.new([]))
    @nested.entities << deep
    root.entities << Sketchup::Group.new(32, Sketchup::Entities.new([]))
    assert_equal [20, 31, 32], @added.map(&:persistent_id)
  end

  def test_an_addition_the_host_deleted_before_the_walk_is_passed_by_and_other_errors_are_logged
    logged = []
    watch = PhComposer::ContainerWatch.for(@session)
    PhComposer::Diagnostics.stub(:exception, ->(event, error, *_rest) { logged << [event, error.message] }) do
      gone = Sketchup::Group.new(40, Sketchup::Entities.new([]))
      gone.define_singleton_method(:entities) { raise TypeError, "reference to deleted Entities" }
      watch.added(gone)
      assert_empty logged, "a copy undone before its callback ran is nothing to report"
      broken = Sketchup::Group.new(41, Sketchup::Entities.new([]))
      broken.define_singleton_method(:entities) { raise TypeError, "wrong argument type" }
      watch.added(broken)
    end
    assert_equal [["container_added", "wrong argument type"]], logged
  end

  def test_a_container_that_appears_without_an_addition_is_observed_after_the_next_commit
    later = Sketchup::Group.new(40, Sketchup::Entities.new([]))
    @nested.entities.instance_variable_get(:@values) << later
    @session.host_event(:transaction_committed)
    UI.run_timers
    later.entities << Sketchup::Group.new(41, Sketchup::Entities.new([]))
    assert_equal [41], @added.map(&:persistent_id)
  end

  # The host answers a new Ruby wrapper from every Group#entities call (context/SKETCHUP_HOST_BEHAVIOR.md,
  # "Observers and edit contexts"); a definition two placements share is still observed once.
  def test_a_shared_definition_is_observed_once_through_fresh_wrappers
    inner = Sketchup::Entities.new([])
    placements = [60, 61].map { |id| Sketchup::Group.new(id, inner) }
    placements.each { |group| group.define_singleton_method(:entities) { SimpleDelegator.new(inner) } }
    @model.entities << Sketchup::Group.new(62, Sketchup::Entities.new(placements))
    2.times do
      @session.host_event(:transaction_committed)
      UI.run_timers
    end
    observers = inner.instance_variable_get(:@observers)
    assert_equal 1, observers.count { |observer| observer.is_a?(PhComposer::ContainerWatch::Observer) }
  end

  def test_observer_type_errors_other_than_deleted_entities_are_not_suppressed
    error = TypeError.new("wrong observer argument")
    @model.entities.stub(:remove_observer, ->(_observer) { raise error }) do
      assert_same error, assert_raises(TypeError) { PhComposer::ContainerWatch.for(@session).detach }
    end
  end

  def test_a_detached_session_reports_nothing
    PhComposer::Sessions.detach(@model)
    @model.entities << Sketchup::Group.new(50, Sketchup::Entities.new([]))
    assert_empty @added
  end

  def test_definitions_by_instance_skips_inactive_versions_while_observers_cover_every_version
    v1_inner = Sketchup::Group.new(71, Sketchup::Entities.new([]))
    v2_inner = Sketchup::Group.new(73, Sketchup::Entities.new([]))
    v1_id = "bvr_111111111111"
    v2_id = "bvr_222222222222"
    v1 = Sketchup::Group.new(70, Sketchup::Entities.new([v1_inner]),
                             version_attrs(v1_id, "V1"), :name => "V1")
    v2 = Sketchup::Group.new(72, Sketchup::Entities.new([v2_inner]),
                             version_attrs(v2_id, "V2"), :name => "V2", :locked => true)
    v2.hidden = true
    @model.entities << v1 << v2
    @model.set_attribute(PhComposer::BuildingVersions::MODEL_DICTIONARY,
                         PhComposer::BuildingVersions::MODEL_KEY,
                         JSON.generate("schema_version" => 1, "active_id" => v1_id, "order" => [v1_id, v2_id]))

    watch = PhComposer::ContainerWatch.for(@session)
    watch.discover
    inventory = watch.definitions_by_instance
    assert inventory.by_instance.key?(71)
    refute inventory.by_instance.key?(72)
    refute inventory.by_instance.key?(73)

    # Switch active version and immediately add inside V2 before timers run: V2 stays observed.
    @added.clear
    v1.locked = true
    v1.hidden = true
    v2.locked = false
    v2.hidden = false
    @model.set_attribute(PhComposer::BuildingVersions::MODEL_DICTIONARY,
                         PhComposer::BuildingVersions::MODEL_KEY,
                         JSON.generate("schema_version" => 1, "active_id" => v2_id, "order" => [v1_id, v2_id]))
    @session.host_event(:transaction_committed)
    v2_inner.entities << Sketchup::Group.new(75, Sketchup::Entities.new([]))
    assert_equal [75], @added.map(&:persistent_id)

    # Bulk plain Group additions must not rebuild BuildingVersions.index per addition.
    index_calls = 0
    original_index = PhComposer::BuildingVersions.method(:index)
    PhComposer::BuildingVersions.stub(:index, lambda { |model|
      index_calls += 1
      original_index.call(model)
    }) do
      50.times { |i| @model.entities << Sketchup::Group.new(200 + i, Sketchup::Entities.new([])) }
    end
    assert_equal 0, index_calls
  end

  private

  def version_attrs(id, name)
    {
      PhComposer::BuildingVersions::VERSION_DICTIONARY => {
        "record" => JSON.generate("id" => id, "schema_version" => 1, "name" => name,
                                  "existing" => false, "locked" => false, "copied_from_id" => nil)
      }
    }
  end
end
