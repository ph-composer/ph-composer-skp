# frozen_string_literal: true

require_relative "test_helper"
require_relative "support/space_fixtures"

# The pre-image a failed change is checked against (context/CONTRACTS.md, "Compound proposals"). A scope told
# its members only counts what is in a Group that holds no record, and still notices what a step could leave there.
class EntityScopeTest < PhComposerTestCase
  include SpaceFixtures

  API = PhComposer::API
  Scope = PhComposer::Operations::EntityScope

  def setup
    super
    @model = Sketchup.active_model
    @zone = zone_group(1000, "A", [Sketchup::Face.new(1001)])
    @drawing = Sketchup::Group.new(9002, Sketchup::Entities.new([edge(9100), edge(9101)]))
    @wrapper = Sketchup::Group.new(9001, Sketchup::Entities.new([@drawing]))
    @plain = Sketchup::Group.new(700, Sketchup::Entities.new([edge(702), Sketchup::Face.new(701)]))
    [@zone, @wrapper, @plain].each { |group| @model.entities << group }
    @session = PhComposer::Sessions.for(@model)
    UI.run_timers
  end

  def test_a_failed_make_zone_beside_a_drawing_is_a_verified_rollback
    outcome = failing_make(700)
    assert_equal %w[failed rolled_back], outcome.values_at("status", "effect"), outcome.inspect
    assert_equal [1000, 9001, 700], @model.entities.to_a.map(&:persistent_id)
  end

  def test_a_failed_make_zone_that_joins_the_active_version_is_a_verified_rollback
    @model.entities << Sketchup::Group.new(710, Sketchup::Entities.new([Sketchup::Face.new(711)]))
    UI.run_timers
    assert_equal "committed", make(710)["effect"]
    UI.run_timers
    held = @model.entities.to_a.map(&:persistent_id)
    outcome = failing_make(700)
    assert_equal %w[failed rolled_back], outcome.values_at("status", "effect"), outcome.inspect
    assert_equal held, @model.entities.to_a.map(&:persistent_id)
  end

  def test_only_a_group_without_records_outside_the_members_is_counted
    assert unchanged_after { move(@drawing.entities[0]) }, "a drawing's geometry is not read"
    refute unchanged_after { move(@plain.entities[0]) }, "a member is read whole"
    inside = Sketchup::Group.new(1010, Sketchup::Entities.new([edge(1011)]))
    @zone.entities << inside
    @zone.entities << edge(1012)
    UI.run_timers
    refute unchanged_after { move(@zone.entities[2]) }, "a Group holding a record is read whole"
  end

  def test_what_a_step_leaves_in_a_counted_group_is_still_noticed
    refute(unchanged_after { @wrapper.entities << Sketchup::Group.new(9300, Sketchup::Entities.new([])) })
    refute(unchanged_after { @wrapper.name = "Renamed" })
    refute(unchanged_after { @wrapper.transformation = Geom::Transformation.translation([1.0, 0.0, 0.0]) })
    # A record left behind, at the same count, with the session's own readings not told of it.
    refute(unchanged_after { @drawing.set_attribute("ph_composer.zone", "record", "{}") })
    @drawing.delete_attribute("ph_composer.zone", "record")
    refute(unchanged_after { @drawing.entities[0].set_attribute("ph_composer.zone_stamp", "record", "{}") })
  end

  def test_two_steps_on_one_path_are_captured_once_as_the_wider_of_the_two
    whole = Scope.new([])
    one, other = [[700], [701]].map { |ids| Scope.new([], :members => ids) }
    assert_equal [700, 701], one.merge(other).members
    assert_nil one.merge(whole).members
    assert_nil whole.merge(one).members

    proposal = PhComposer::Operations::Proposal.new
    step = Struct.new(:descriptor).new({})
    proposal.add_step(step, :scopes => [one])
    proposal.add_step(step, :scopes => [whole])
    proposal.capture(@model)
    move(@drawing.entities[0])
    refute proposal.unchanged?(@model, PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog))
  end

  private

  def make(id)
    @context ||= API.connect(:session_id => @session.id)
    @sequence = @sequence.to_i + 1
    API.invoke(:context => @context, :name => "ph_composer.zones.make",
               :params => { "parent_path" => [], "entity_ids" => [id] },
               :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  def failing_make(id)
    PhComposer::Zones::Names.stub(:track, ->(*) { raise IOError, "injected" }) { make(id) }
  end

  def edge(id)
    Sketchup::Edge.new(id, Geom::Point3d.new(id, 0, 0), Geom::Point3d.new(id, 1, 0))
  end

  def move(entity)
    entity.transform!(Geom::Transformation.translation([5.0, 0.0, 0.0]))
  end

  def unchanged_after
    scope = Scope.new([], :members => [700])
    before = scope.capture(@model)
    assert scope.unchanged?(@model, before)
    yield
    scope.unchanged?(@model, before)
  end
end
