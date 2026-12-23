# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/space_fixtures"

# One export preflight walks the Zones once however many contributors ask (HandlerRequest#shared_walk,
# Zones::Index.for), and answers what each contributor answers when it walks alone.
class SharedWalkTest < PhComposerTestCase
  include SpaceFixtures

  API = PhComposer::API
  Occurrences = PhComposer::Zones::Occurrences

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
  end

  def test_an_aggregate_preflight_walks_the_zones_once
    awkward_model
    walks = count(Occurrences, :scan_zones) { assert_equal "completed", preflight.fetch("status") }
    assert_equal 1, walks
    walks = count(Occurrences, :scan_zones) { PhComposer::Export.preflight_findings(@session) }
    assert_equal 1, walks
  end

  def test_the_zones_inventory_walks_the_model_once_for_zones_and_once_for_restore_offers
    awkward_model
    before = @model.entities.each_count
    outcome = API.query(:context => @context, :name => "ph_composer.zones.inventory")
    assert_equal %w[zone.component zone.ownership_conflict],
                 outcome.dig("value", "findings").map { |finding| finding.fetch("code") }
    assert_equal 2, @model.entities.each_count - before
  end

  def test_the_shared_pass_answers_what_each_contributor_answers_alone
    awkward_model
    shared = preflight.fetch("value")
    codes = shared.fetch("findings").map { |finding| finding.fetch("code") }
    %w[zone.component zone.ownership_conflict zone.left_out space.zone_left_out].each do |code|
      assert_includes codes, code
    end
    %w[findings repairs].each { |list| assert_equal alone.flat_map { |value| value.fetch(list) }, shared.fetch(list) }
  end

  # Each contributor meets the refusal itself: a failed walk is not kept, so the next one walks again.
  def test_a_zone_that_cannot_be_read_refuses_every_reader_of_the_pass
    awkward_model
    @model.entities.to_a.first.set_attribute("ph_composer.zone", "record", "{")
    PhComposer::SnapshotReads.shared do |reads|
      walks = count(Occurrences, :scan_zones) do
        2.times do
          error = assert_raises(PhComposer::CodedError) do
            PhComposer::Zones::Index.for(request(reads, PhComposer::Scope.active(@model))).zones
          end
          assert_equal "record.unreadable", error.code
        end
      end
      assert_equal 2, walks
    end
  end

  def test_a_walk_is_kept_for_one_pass_by_scope_and_never_after_a_failure
    kept = nil
    PhComposer::SnapshotReads.shared do |reads|
      kept = reads
      assert_raises(PhComposer::CodedError) { reads.walk(:key) { raise PhComposer::CodedError.new("x", "x") } }
      assert_equal 1, reads.walk(:key) { 1 }
      assert_equal 1, reads.walk(:key) { flunk "walked again" }
      first, second = [PhComposer::Scope.active(@model), PhComposer::Scope.file(@model)].map do |scope|
        PhComposer::Zones::Index.for(request(reads, scope))
      end
      refute_same first, second
      assert_same first, PhComposer::Zones::Index.for(request(reads, first.scope))
    end
    assert_equal 2, kept.walk(:key) { 2 }, "a closed pass keeps nothing"
  end

  # A panel build can pause between UI turns while the user edits, so it holds no live entity.
  def test_a_build_that_can_pause_keeps_no_walk
    reads = PhComposer::SnapshotReads.new(0) { |_can_yield| nil }
    assert_equal 1, reads.walk(:key) { 1 }
    assert_equal 2, reads.walk(:key) { 2 }
  end

  def test_the_shared_index_hands_out_lists_no_reader_can_change
    awkward_model
    index = PhComposer::Zones::Index.new(@model)
    assert_raises(FrozenError) { index.zones.clear }
    assert_raises(FrozenError) { index.zones.first.path = [] }
    assert_raises(FrozenError) { index.strays.clear }
  end

  private

  # A Zone holding a Space, a Zone in no Building Segment holding another, a Zone record on a component and a Zone
  # on a Space's Group: every state a contributor treats apart from a plain Zone.
  def awkward_model
    left_out = zone_group(2000, "O", [floor_face(2900, rectangle(20, 0, 5, 5)), space(2100, "F", 21)])
    write_managed_zone(left_out, :id => "zon_OOOOOOOOOOOO", :name => "Left out", :building_segment => nil)
    component = Sketchup::ComponentInstance.new(3000, Sketchup::ComponentDefinition.new(Sketchup::Entities.new))
    write_managed_zone(component, :id => "zon_CCCCCCCCCCCC", :name => "Component", :building_segment => "Main Building")
    claimed = space(4000, "H", 31)
    write_managed_zone(claimed, :id => "zon_DDDDDDDDDDDD", :name => "Claimed", :building_segment => "Main Building")
    @model.entities << zone_group(1000, "A", [floor_face(1900, rectangle(0, 0, 5, 5)), space(1100, "L", 1)])
    @model.entities << left_out << component << claimed
  end

  def space(id, letter, west)
    space_group(id, space_record(letter, :number => id.to_s),
                [volume_group(id + 10, volume_record(letter), [floor_face(id + 11, rectangle(west, 1, 1, 1),
                                                                          segment_record(letter))])])
  end

  def contributors
    PhComposer::Registry.current.export_contributors.values.sort_by(&:name).filter_map(&:preflight)
  end

  def alone
    contributors.map do |name|
      outcome = API.query(:context => @context, :name => name)
      assert_equal "completed", outcome["status"], "#{name}: #{outcome['message']}"
      outcome.fetch("value")
    end
  end

  def preflight
    API.export_preflight(:context => @context)
  end

  def request(reads, scope)
    PhComposer::HandlerRequest.for(@session, :owner => "ph_composer.zones", :name => "probe", :scope => scope,
                                             :snapshot_reads => reads)
  end

  def count(owner, name, &block)
    calls = 0
    original = owner.method(name)
    counted = lambda do |*args, **kwargs|
      calls += 1
      original.call(*args, **kwargs)
    end
    owner.stub(name, counted, &block)
    calls
  end
end
