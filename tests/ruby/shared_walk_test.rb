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

  def test_an_aggregate_preflight_walks_the_records_and_the_spaces_once
    awkward_model
    check = PhComposer::Export::MetadataCheck
    assert_equal 1, count(check, :walk_carriers) { assert_equal "completed", preflight.fetch("status") }
    assert_equal 1, count(PhComposer::Spaces::Occurrences, :scan) { preflight }
  end

  def test_an_aggregate_preflight_captures_the_export_snapshot_once
    awkward_model
    snapshots = PhComposer::Export::GeometrySnapshot
    assert_equal 1, count(snapshots, :capture) { assert_equal "completed", preflight.fetch("status") }
    assert_equal 1, count(snapshots, :capture) { PhComposer::Export.preflight_findings(@session) }
  end

  # A refusal is kept for the pass: the whole capture, then the Zones alone for the Foundation interface check.
  def test_a_refused_export_snapshot_is_captured_once
    awkward_model
    @model.entities << edge_group_under_a_singular_transform
    snapshots = PhComposer::Export::GeometrySnapshot
    assert_equal 2, count(snapshots, :capture) { assert_equal "completed", preflight.fetch("status") }
    assert_equal 2, count(snapshots, :capture) { PhComposer::Export.preflight_findings(@session) }
  end

  # With no pass to share a whole capture, a reader captures only the part it asks for.
  def test_a_foundation_check_on_its_own_captures_the_zones_alone
    awkward_model
    snapshots = PhComposer::Export::GeometrySnapshot
    kept = []
    capture = snapshots.method(:capture)
    snapshots.stub(:capture, ->(scope, **options) { capture.call(scope, **options).tap { kept << options[:keep] } }) do
      API.query(:context => @context, :name => "ph_composer.foundation_interface.export_preflight")
    end
    assert_equal [PhComposer::FoundationInterface::Live::ZONE_CONTAINER], kept
  end

  # The Foundation interface check reads the Zones alone, so geometry the export refuses outside them leaves its
  # Ground row, and geometry refused inside one drops it. The Windows check reports the refusal both times.
  def test_refused_geometry_answers_each_contributor_as_it_does_alone
    awkward_model
    zone = zone_group(5000, "G", [ground_face(5900)])
    @model.entities << zone
    codes = [@model.entities, zone.entities].map do |entities|
      singular = edge_group_under_a_singular_transform
      entities << singular
      shared = PhComposer::SnapshotReads.shared { |reads| contributors.to_h { |name| [name, answer(name, reads)] } }
      assert_equal(contributors.to_h { |name| [name, answer(name, nil)] }, shared)
      entities.erase_entities([singular])
      %w[foundation_interface windows].map do |feature|
        shared.fetch("ph_composer.#{feature}.export_preflight").fetch("findings").map { |row| row.fetch("code") }
      end
    end
    assert_equal [[["foundation_interface.missing"], ["geometry.invalid"]], [[], ["geometry.invalid"]]], codes
  end

  # The metadata problems one walk finds for three contributors: on a Space, a Volume, a Floor Segment and an Edge,
  # none inside the Zone left out, and each once though a component places its Edge twice.
  def test_every_contributor_reads_its_own_records_from_the_one_walk
    awkward_model
    spaces = PhComposer::Spaces
    reserved = { "ph_composer" => { "x" => 1 } }
    [[spaces::SPACE_STORE, 1100], [spaces::VOLUME_STORE, 1110], [spaces::FLOOR_SEGMENT_STORE, 1111],
     [spaces::SPACE_STORE, 2100]].each do |store, id|
      entity = find(@model.entities, id)
      store.write(entity, store.read(entity).merge("user_data" => reserved))
    end
    tagged_edge_placed_twice
    codes = %w[export.blocked extension.unavailable]
    rows = preflight.dig("value", "findings").select { |row| codes.include?(row["code"]) }
    assert_equal %w[fsg_LLLLLLLLLLLL spc_LLLLLLLLLLLL tbe_CCCCCCCCCCCC vol_LLLLLLLLLLLL],
                 rows.map { |row| row.fetch("object_id") }.sort
    assert_equal alone.flat_map { |value| value.fetch("findings") }, preflight.dig("value", "findings")
  end

  # Extraction reads the Model breadth first, so a Space at the root is reported before one inside a Zone.
  def test_the_record_walk_reports_one_stores_problems_breadth_first
    awkward_model
    store = PhComposer::Spaces::SPACE_STORE
    [1100, 4000].each do |id|
      entity = find(@model.entities, id)
      store.write(entity, store.read(entity).merge("user_data" => { "ph_composer" => { "x" => 1 } }))
    end
    rows = preflight.dig("value", "findings").select { |row| row["code"] == "export.blocked" }
    assert_equal %w[spc_HHHHHHHHHHHH spc_LLLLLLLLLLLL], rows.map { |row| row.fetch("object_id") }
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

  # Each row of a copied Zone says whether Make Zone independent would act, which compares every Zone's id. The
  # handlers run directly: the public read waits for the copy watcher, which would repair the copy first.
  def test_copied_zones_are_checked_without_walking_again
    @model.entities << zone_group(1000, "A", [floor_face(1900, rectangle(0, 0, 5, 5))])
    @model.entities << zone_group(2000, "A", [floor_face(2900, rectangle(9, 0, 5, 5))])
    rows = nil
    walks = count(Occurrences, :scan_zones) { rows = answer("ph_composer.zones.inventory", nil).fetch("zones") }
    assert_equal [true, true], rows.map { |row| row.dig("independence", "available") }
    assert_equal 1, walks
    assert_equal 1, count(Occurrences, :scan_zones) { PhComposer::Export.preflight_findings(@session) }
  end

  # A failed walk is not kept, so each contributor meets the refusal itself and reports it its own way: some as a
  # blocking finding, some as their refusal.
  def test_a_zone_that_cannot_be_read_answers_each_contributor_as_it_does_alone
    awkward_model
    @model.entities.to_a.first.set_attribute("ph_composer.zone", "record", "{")
    alone = contributors.to_h { |name| [name, answer(name, nil)] }
    shared = PhComposer::SnapshotReads.shared { |reads| contributors.to_h { |name| [name, answer(name, reads)] } }
    assert_equal alone, shared
    assert_equal "record.unreadable", shared.fetch("ph_composer.certification.export_preflight")
    assert_includes shared.fetch("ph_composer.spaces.export_preflight").fetch("findings").map { |row| row["code"] },
                    "record.unreadable"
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
      other = PhComposer::Zones::Index.for(request(reads, PhComposer::Scope.active(Sketchup::Model.new)))
      refute_same first, other, "another Model's Scope is another walk"
    end
    assert_equal 2, kept.walk(:key) { 2 }, "a closed pass keeps nothing"
  end

  # A panel build can pause between UI turns while the user edits, so it holds no live entity.
  def test_a_build_that_can_pause_keeps_no_walk
    reads = PhComposer::SnapshotReads.new(0) { |_can_yield| nil }
    assert_equal 1, reads.walk(:key) { 1 }
    assert_equal 2, reads.walk(:key) { 2 }
  end

  def test_a_kept_walk_hands_out_nothing_a_reader_can_change
    awkward_model
    index = PhComposer::Zones::Index.new(@model, :shared => true)
    assert_raises(FrozenError) { index.zones.clear }
    assert_raises(FrozenError) { index.zones.first.path = [] }
    assert_raises(FrozenError) { index.zones.first.path << 1 }
    assert_raises(FrozenError) { index.zones.first.record.fetch("choice_evidence").clear }
    assert_raises(FrozenError) { index.strays.first.last << 1 }
    assert_raises(FrozenError) { index.faces(index.zones.first).first.path << 1 }
    refute index.zones.first.entity.frozen?
    space = PhComposer::SnapshotReads.shared do |reads|
      PhComposer::Spaces::Occurrences.shared(request(reads, PhComposer::Scope.active(@model))).spaces.first
    end
    assert_raises(FrozenError) { space.volumes.first.segments.clear }
    assert_raises(FrozenError) { space.volumes.first.record["number"] = 9 }
    assert_raises(FrozenError) { space.path << 1 }
    refute space.entity.frozen?
  end

  def test_a_shared_export_snapshot_hands_out_nothing_a_reader_can_change
    awkward_model
    @model.set_attribute("ph_composer.settings", "record", "{}")
    pane = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([floor_face(6100, rectangle(0, 0, 1, 1))]))
    @model.entities << Sketchup::ComponentInstance.new(6000, pane, { "ph_composer.test" => { "record" => "{}" } })
    snapshot = PhComposer::SnapshotReads.shared do |reads|
      PhComposer::Export::GeometrySnapshot.shared(request(reads, PhComposer::Scope.active(@model)))
    end
    parts = [snapshot.entries, snapshot.model_dictionaries, snapshot.version_dictionaries]
    assert_empty(parts.flat_map { |part| thawed(part) })
    assert(snapshot.entries.any? { |entry| entry.native&.dig("definition", "entities", 0, "geometry", "loops_m") })
  end

  # A panel refresh reads every Zone and Space and keeps neither walk, so it freezes and copies no record.
  def test_a_panel_build_freezes_no_walk
    awkward_model
    assert_equal 0, count(PhComposer::Spaces::Occurrences, :freeze_scan) { PhComposer::Snapshot.build(@context) }
    [nil, PhComposer::SnapshotReads.new(0) { |_can_yield| nil }].each do |reads|
      active = request(reads, PhComposer::Scope.active(@model))
      refute PhComposer::Zones::Index.for(active).zones.first.record.frozen?
      refute PhComposer::Spaces::Occurrences.shared(active).spaces.first.record.frozen?
    end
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

  # Every value in `value` that can still be changed.
  def thawed(value)
    inside = case value
             when Hash then value.values
             when Array, Struct then value.to_a
             else []
             end
    (value.frozen? ? [] : [value]) + inside.flat_map { |item| thawed(item) }
  end

  def ground_face(id)
    face = floor_face(id, rectangle(40, 0, 5, 5))
    PhComposer::Zones::Faces::FACE_STORE.write(
      face, "id" => "fac_GGGGGGGGGGGG", "schema_version" => 1, "face_type" => "Floor", "boundary_condition" => "Ground",
            "assembly_id" => nil, "user_data" => {}, "extension_data" => {}
    )
    face
  end

  # Geometry the export snapshot refuses to read. The Group carries a record, or the walk would pass it by.
  def edge_group_under_a_singular_transform
    edge = Sketchup::Edge.new(9001, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(1, 0, 0))
    Sketchup::Group.new(9000, Sketchup::Entities.new([edge]), { "ph_composer.test" => { "record" => "{}" } },
                        :transformation => Geom::Transformation.scaling(0, 1, 1))
  end

  def tagged_edge_placed_twice
    edge = Sketchup::Edge.new(901, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(10, 0, 0))
    envelope = { "schema_version" => 1, "payload" => {}, "export_relevance" => "required" }
    PhComposer::ThermalBridges::Assignment::STORE.write(
      edge, "id" => "tbe_CCCCCCCCCCCC", "schema_version" => 1, "thermal_bridge_type_id" => "tbt_CCCCCCCCCCCC",
            "quantity" => 1, "user_data" => {}, "extension_data" => { "test.req" => envelope }
    )
    definition = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([edge]))
    [902, 903].each { |id| @model.entities << Sketchup::ComponentInstance.new(id, definition) }
  end

  def find(entities, id)
    entities.to_a.each do |entity|
      return entity if entity.persistent_id == id

      inside = PhComposer::OccurrencePath.contents(entity)
      found = inside && find(inside, id)
      return found if found
    end
    nil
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

  # One contributor's preflight as the aggregate runs it, or the code it refuses with.
  def answer(name, reads)
    declaration = PhComposer::Registry.current.queries.fetch(name)
    declaration.handler.call(PhComposer::HandlerRequest.for(@session, :owner => declaration.owner, :name => name,
                                                                      :snapshot_reads => reads))
  rescue PhComposer::CodedError => error
    error.code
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
