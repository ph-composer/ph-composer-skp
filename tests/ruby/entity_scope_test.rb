# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/space_fixtures"

# The pre-image a failed change is checked against (context/CONTRACTS.md, "Compound proposals"). A scope told
# its members only counts what is in a Group that holds no record, and still notices what a step could leave there.
class EntityScopeTest < PhComposerTestCase
  include SpaceFixtures

  API = PhComposer::API
  Scope = PhComposer::Operations::EntityScope

  # Reading a drawing's records never needs an endpoint. Fingerprinting its geometry does.
  class DrawingEdge < Sketchup::Edge
    attr_reader :read

    def start
      @read = true
      super
    end
  end

  def setup
    super
    @model = Sketchup.active_model
    @zone = zone_group(1000, "A", [Sketchup::Face.new(1001)])
    @probe = DrawingEdge.new(9100, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(1, 0, 0))
    @drawing = Sketchup::Group.new(9002, Sketchup::Entities.new([@probe, edge(9101)]))
    @wrapper = Sketchup::Group.new(9001, Sketchup::Entities.new([@drawing]))
    @plain = Sketchup::Group.new(700, Sketchup::Entities.new([edge(702), Sketchup::Face.new(701)]))
    [@zone, @wrapper, @plain].each { |group| @model.entities << group }
    @session = PhComposer::Sessions.for(@model)
    UI.run_timers
  end

  def test_create_space_at_root_and_outside_an_open_zone_skip_the_drawing
    @model.entities << Sketchup::Face.new(800)
    committed_beside_drawing("ph_composer.spaces.create", "faces" => [[800]])
    @model.active_path = [@zone]
    committed_beside_drawing("ph_composer.spaces.create", "faces" => [[1000, 1001]])
  end

  def test_make_piping_and_ducting_groups_skip_the_drawing_even_when_erasing_a_face
    %w[piping ducting].zip(%w[hot_water_system ventilator]).each_with_index do |(kind, link), index|
      created = invoke("ph_composer.mechanical.#{link}s.create", "values" => { "name" => "System" })
      id = created.fetch("value").fetch("id")
      lines = (1..4).map { |n| edge(800 + index * 10 + n) }
      lines.each { |line| @model.entities << line }
      @model.entities << Sketchup::Face.new(805 + index * 10, :edges => lines)
      params = { "#{link}_id" => id, "edge_paths" => lines.map { |line| [line.persistent_id] } }
      made = committed_beside_drawing("ph_composer.#{kind}.groups.make", params)
      assert_equal 1, made.dig("value", "removed_faces")
    end
  end

  def test_shading_inside_a_component_captures_the_component_and_skips_the_drawing
    inside = DrawingEdge.new(812, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(1, 0, 0))
    definition = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([Sketchup::Face.new(811), inside]))
    @model.entities << Sketchup::ComponentInstance.new(810, definition)
    UI.run_timers
    committed_beside_drawing("ph_composer.shading.assign", "targets" => [{ "entity_path" => [810, 811] }])
    assert inside.read
  end

  def test_classifying_faces_in_two_root_zones_skips_the_drawing
    @model.entities << zone_group(1100, "B", [Sketchup::Face.new(1101)])
    UI.run_timers
    paths = [[1000, 1001], [1100, 1101]]
    @context = API.connect(:session_id => @session.id)
    hosts = API.query(:context => @context, :name => "ph_composer.zones.faces.host_context",
                      :params => { "paths" => paths })
    faces = hosts.dig("value", "faces").map { |row| row.fetch("reference") }
    intent = { "face_type" => { "mode" => "set", "value" => "Wall" } }
    outcome = committed_beside_drawing("ph_composer.zones.faces.classify", "faces" => faces, "intent" => intent)
    assert_equal 2, outcome.dig("value", "face_ids").length
  end

  def test_a_misplaced_floor_segment_at_the_root_can_still_be_unmarked
    @model.entities << floor_face(800, rectangle(0, 0, 3, 2), segment_record("X"))
    reference = { "floor_segment_id" => "fsg_XXXXXXXXXXXX", "entity_path" => [800] }
    committed_beside_drawing("ph_composer.spaces.floors.unmark", "floor_segments" => [reference])
  end

  def test_members_are_grouped_by_their_immediate_parent
    scopes = Scope.for_members([[700], [9001, 9002], [1000], [700]])
    assert_equal({ [] => [700, 1000], [9001] => [9002] }, scopes.to_h { |scope| [scope.path, scope.members] })
  end

  def test_failed_create_space_checks_the_face_and_its_loose_edges_after_abort
    line = edge(801)
    @model.entities << line << Sketchup::Face.new(800, :edges => [line])
    abort_operation = @model.method(:abort_operation)
    incomplete = lambda do
      abort_operation.call.tap { move(@model.entities.to_a.grep(Sketchup::Edge).first) }
    end
    PhComposer::Spaces::Names.stub(:space, ->(*) { raise IOError, "injected" }) do
      outcome = @model.stub(:abort_operation, incomplete) { invoke("ph_composer.spaces.create", "faces" => [[800]]) }
      assert_equal %w[unknown operation.rollback_unverified], outcome.values_at("effect", "code"), outcome.inspect
    end
  end

  def test_a_loose_edge_outside_the_members_is_still_checked
    line = edge(801)
    @model.entities << line
    refute unchanged_after { move(line) }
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
    invoke("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [id])
  end

  def committed_beside_drawing(name, params)
    outcome = invoke(name, params)
    assert_equal "committed", outcome["effect"], outcome.inspect
    refute @probe.read, name
    outcome
  end

  def invoke(name, params)
    @context ||= API.connect(:session_id => @session.id)
    @sequence = @sequence.to_i + 1
    API.invoke(:context => @context, :name => name, :params => params,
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
