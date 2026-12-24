# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/construction_export_fixtures"
require_relative "../support/managed_zone_fixtures"

# The export snapshot passes by a Group or component that holds no record and has none above it, such as a drawing
# nobody marked as an underlay (Export::GeometrySnapshot.walk). A wrong skip would drop part of a Zone's envelope or a
# Shade from the file without a word, so each arrangement that must still be read has its test here.
class ExportRecordFreeTest < PhComposerTestCase
  include ConstructionExportFixtures
  include ManagedZoneFixtures

  API = PhComposer::API
  BV = PhComposer::BuildingVersions
  Snapshot = PhComposer::Export::GeometrySnapshot
  RecordFree = PhComposer::Records::RecordFree
  FACES = PhComposer::Zones::Faces::ExportProjection::SECTION
  SHADES = PhComposer::Shading::ExportSection::SECTION
  MARK = PhComposer::Shading::Mark::STORE
  FACE_STORE = PhComposer::Zones::Faces::FACE_STORE
  INCHES = 1 / 0.0254
  DRAWING = 9000
  # What a test unlike any feature leaves on an entity: no store knows it.
  UNKNOWN = "ph_composer.test_uninstalled"

  # An Edge that counts how often its ends are read, which is what capturing it takes.
  class CountedEdge < Sketchup::Edge
    class << self
      attr_accessor :reads
    end

    def start
      self.class.reads += 1
      super
    end
  end

  def setup
    super
    PhComposer.compose
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @assembly_id = seed_export_construction
    @model.entities << zone_with_a_nested_wall << marked_neighbour
    observe
  end

  # ------------------------------------------------------------------------------------ what is passed by

  def test_a_drawing_at_the_root_leaves_the_extraction_byte_for_byte_the_same
    before = extraction
    @model.entities << drawing
    assert_passed_by([DRAWING])
    assert_equal before, extraction
  end

  def test_a_drawing_inside_plain_groups_leaves_the_extraction_byte_for_byte_the_same
    before = extraction
    @model.entities << group(8000, [group(8100, [drawing]), loose_face(8200)])
    assert_passed_by([8000])
    assert_equal before, extraction
  end

  # A Zone beside the drawing keeps their Group read, and only the drawing is passed by.
  def test_a_drawing_beside_a_zone_in_a_plain_group_is_passed_by_alone
    zone = @model.entities.to_a.find { |entity| entity.persistent_id == 1000 }
    @model.entities.delete(zone)
    storey = group(8000, [zone])
    @model.entities << storey
    before = extraction
    storey.entities << drawing
    assert_passed_by([8000, DRAWING])
    assert_includes paths(snapshot), [8000, 1000, 1050, 1006]
    assert_equal before, extraction
  end

  def test_a_component_placed_twice_is_passed_by_at_both_places_and_read_inside_a_zone
    before = extraction
    definition = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([loose_face(7001)]), :name => "Block")
    placed = [7100, 7200].map { |id| Sketchup::ComponentInstance.new(id, definition) }
    placed.each { |instance| @model.entities << instance }
    observe
    placed.each { |instance| assert skipped?(instance) }
    assert_empty(paths(snapshot).select { |path| [7100, 7200].include?(path.first) })
    assert_equal before, extraction

    @model.entities.delete(placed.last)
    zone.entities << placed.last
    observe
    found = paths(snapshot)
    refute_includes found, [7100, 7001]
    assert_includes found, [1000, 7200, 7001], "a Zone's own Face, unclassified, may be in a component"
  end

  # The version's record and the catalog records it keeps are on the Building Group. Neither says what a Face is.
  def test_a_drawing_inside_the_building_group_and_outside_its_zones_is_passed_by
    building = version_the_model
    assert_includes building.attribute_dictionaries.map(&:name), segment_dictionary
    before = extraction
    building.entities << drawing
    assert_passed_by([90_000, DRAWING])
    assert_includes paths(snapshot), [90_000, 1000, 1050, 1006]
    assert_equal before, extraction
  end

  # The same with the Building Group the first Make Zone creates, and every dictionary it leaves there.
  def test_a_drawing_inside_the_building_group_make_zone_creates_is_passed_by
    @model.entities.delete(zone)
    @model.entities << group(700, [loose_face(701)])
    observe
    made = API.invoke(:context => @context, :name => "ph_composer.zones.make",
                      :params => { "parent_path" => [], "entity_ids" => [700] },
                      :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "committed", made["effect"], made.inspect
    building = PhComposer::Scope.active(@model).group
    refute_nil building
    building.entities << drawing
    assert_passed_by([building.persistent_id, DRAWING])
  end

  # ------------------------------------------------------------------------------------ what is still read

  def test_a_zone_keeps_the_faces_of_a_plain_group_inside_it
    assert_includes paths(snapshot), [1000, 1050, 1006]
    assert_equal 6, records(FACES).length
    # The unclassified Face of a Group that holds no record at all is the Zone's as well.
    zone.entities << group(1060, [loose_face(1061)])
    observe
    assert skipped?(zone.entities.to_a.last), "nothing but the Zone above it keeps it read"
    assert_includes paths(snapshot), [1000, 1060, 1061]
  end

  def test_a_marked_shading_group_keeps_the_faces_of_plain_groups_inside_it
    plain = @model.entities.to_a.find { |entity| entity.persistent_id == 3000 }.entities.to_a.last
    assert skipped?(plain), "nothing but the mark above it keeps it read"
    assert_equal [[3000, 3001], [3000, 3010, 3020, 3021]].map { |path| shade_id(path) }.sort,
                 records(SHADES).map { |record| record.fetch("id") }.sort
  end

  # A mark on the Building Group itself reaches what is inside it, whatever else the Group carries.
  def test_another_record_on_the_building_group_keeps_everything_in_it_read
    building = version_the_model
    building.entities << drawing
    observe
    # The last is named as a catalog kind's dictionary is, and no installed kind has it.
    [[MARK.dictionary, JSON.generate("schema_version" => 1)], [UNKNOWN, "1"],
     ["ph_composer.records.external_shape", "{}"]].each do |dictionary, text|
      building.set_attribute(dictionary, "record", text)
      assert_includes paths(snapshot), [90_000, DRAWING, 9001], dictionary
      building.delete_attribute(dictionary)
      assert_nil building.get_attribute(dictionary, "record")
    end
  end

  # An extension that is not installed left its data deep in the drawing, on a loose Face or on a Group.
  def test_an_unregistered_dictionary_deep_in_a_group_keeps_it_read
    refute_includes PhComposer::Dictionaries.names, UNKNOWN
    [loose_face(9801), group(9802, [])].each do |holder|
      holder.set_attribute(UNKNOWN, "record", "{}")
      outer = group(9700, [loose_face(9701), group(9750, [holder])])
      @model.entities << outer
      observe
      refute skipped?(outer)
      found = paths(snapshot)
      assert_includes found, [9700, 9701]
      assert_includes found, [9700, 9750, holder.persistent_id]
      @model.entities.delete(outer)
    end
  end

  # ------------------------------------------------------------------------------------ how much is read

  def test_no_edge_of_a_drawing_passed_by_is_captured
    @model.entities << drawing
    observe
    CountedEdge.reads = 0
    snapshot
    extraction
    assert_equal "completed", API.export_preflight(:context => @context).fetch("status")
    assert_equal 0, CountedEdge.reads

    zone.entities << drawing(9500)
    observe
    snapshot
    assert_operator CountedEdge.reads, :>, 0, "the count sees an Edge that is captured"
  end

  # The metadata walk of a preflight reads each collection once to learn it is empty of records, and no more.
  def test_an_export_enumerates_a_drawing_once
    held = drawing
    reads = count_reads(held.entities)
    @model.entities << held
    observe
    before = reads.call
    extraction
    assert_equal 1, reads.call - before
    before = reads.call
    API.export_preflight(:context => @context)
    assert_equal 1, reads.call - before
  end

  # Each container passed by is one tick, so a slice stays bounded however many there are.
  def test_a_slice_counts_each_container_passed_by
    200.times { |index| @model.entities << group(20_000 + (index * 2), [loose_face(20_001 + (index * 2))]) }
    observe
    cursor = Snapshot::Cursor.new(@model)
    cursor.advance(:limit => 50, :budget_seconds => 10)
    assert_equal 50, cursor.count
    refute cursor.done?
  end

  def test_a_partial_snapshot_agrees_with_the_same_part_of_the_whole
    @model.entities << group(8000, [drawing])
    zone.entities << group(1060, [loose_face(1061)])
    observe
    keep = PhComposer::Zones::ExportProjection.method(:zone_container?)
    partial = Snapshot.capture(@model, :revision => 1, :keep => keep)
    assert_equal snapshot.part(keep).entries.map(&:to_h), partial.entries.map(&:to_h)
    assert_includes paths(partial), [1000, 1060, 1061]
  end

  # ------------------------------------------------------------------------------------ geometry the export refuses

  def test_broken_geometry_blocks_the_export_only_where_the_export_reads
    flat = Geom::Transformation.scaling(0, 1, 1)
    @model.entities << Sketchup::Group.new(DRAWING, Sketchup::Entities.new([edge(9001)]), :transformation => flat)
    observe
    snapshot
    refute_includes preflight_codes, "geometry.invalid"

    zone.entities << Sketchup::Group.new(9500, Sketchup::Entities.new([edge(9501)]), :transformation => flat)
    observe
    assert_equal "geometry.invalid", assert_raises(PhComposer::CodedError) { snapshot }.code
    assert_includes preflight_codes, "geometry.invalid"
  end

  # ------------------------------------------------------------------------------------ fresh answers

  # A script's own write on a loose Face is reported to nobody, so a kept reading does not know of it.
  def test_an_export_and_its_preflight_read_a_drawing_again
    held = drawing
    @model.entities << held
    observe
    write = ->(id) { held.entities.to_a.find { |item| item.persistent_id == id }.set_attribute(UNKNOWN, "record", "1") }
    assert skipped?(held)
    write.call(9002)
    assert skipped?(held), "the kept reading is stale"
    builder = PhComposer::Export::Collection::Builder.new(@model, :run_id => "fresh")
    refute skipped?(held)
    builder.advance until builder.instance_variable_get(:@cursor).done?
    assert_includes builder.instance_variable_get(:@cursor).entries.map(&:path), [DRAWING, 9002]
  end

  def test_the_direct_collection_reads_a_drawing_again
    held = drawing
    @model.entities << held
    observe
    assert skipped?(held)
    held.entities.to_a.find { |item| item.persistent_id == 9002 }.set_attribute(UNKNOWN, "record", "1")
    extraction
    refute skipped?(held)
  end

  # One contributor's preflight, asked for by itself, reports the record on its first answer.
  def test_a_contributors_own_preflight_reads_a_drawing_again
    held = drawing
    @model.entities << held
    observe
    assert skipped?(held)
    store = PhComposer::Windows::Units::STORE
    held.entities.to_a.find { |item| item.persistent_id == 9002 }.set_attribute(store.dictionary, store.key, "{broken")
    answer = API.query(:context => @context, :name => "ph_composer.windows.export_preflight", :params => {})
    assert_equal ["record.unreadable"], answer.dig("value", "findings").map { |row| row.fetch("code") }
  end

  # A Group arrives in the drawing between two slices, before the walk reaches the drawing and then after it has
  # passed it by. Before, the walk enters. After, only the export generation shows it, which the task checks ahead of
  # every slice (export_tasks_test).
  def test_a_record_that_arrives_between_two_slices_is_never_lost
    held = drawing
    @model.entities << held
    300.times { |index| @model.entities << loose_face(30_000 + index) }
    observe
    [[1, 9300], [20, 9400]].each do |ticks, id|
      cursor = Snapshot::Cursor.new(@model)
      cursor.advance(:limit => ticks, :budget_seconds => 10)
      passed = cursor.entries.any? { |entry| entry.path == [30_000] }
      assert_equal ticks > 1, passed
      refute cursor.done?
      generation = @session.export_generation
      arrive(held, id)
      assert_operator @session.export_generation, :>, generation
      cursor.advance(:limit => 500, :budget_seconds => 10) until cursor.done?
      assert_equal !passed, cursor.entries.map(&:path).include?([DRAWING, id, id + 1])
      held.entities.delete(held.entities.to_a.last)
      observe
    end
  end

  # After an Undo or an open nothing is known until the container watch has found every collection again.
  def test_a_walk_before_the_watch_has_looked_again_reads_everything
    @model.entities << drawing
    observe
    before = extraction
    PhComposer::ContainerWatch.for(@session).host_event(:transaction_undone)
    assert_includes paths(snapshot), [DRAWING, 9001]
    assert_equal before, extraction
  end

  private

  def observe
    @session.host_event(:transaction_committed)
    UI.run_timers
  end

  def snapshot
    Snapshot.capture(@model, :revision => 1)
  end

  def paths(captured)
    captured.entries.map(&:path)
  end

  # A marked Group pasted into `holder`.
  def arrive(holder, id)
    arrived = group(id, [loose_face(id + 1)])
    @model.start_operation("Paste", true)
    holder.entities << arrived
    arrived.set_attribute(MARK.dictionary, MARK.key, JSON.generate("schema_version" => 1))
    @model.commit_operation
  end

  # What the translation is given, as the bytes it is sent.
  def extraction
    built = PhComposer::Export::Collection.build(@model, :run_id => "record-free")
    JSON.generate([built.document, built.findings])
  end

  def records(section)
    document = PhComposer::Export::Collection.build(@model, :run_id => "record-free").document
    document.dig("sections", section, "records")
  end

  def preflight_codes
    API.export_preflight(:context => @context).dig("value", "findings").map { |row| row.fetch("code") }
  end

  def skipped?(container)
    RecordFree.for(@model).skip?(container)
  end

  # The container at `path` is one the session can answer for, and nothing at or below it is in the snapshot.
  def assert_passed_by(path)
    observe
    entity = path.inject(@model) do |holder, id|
      holder.entities.to_a.find { |item| item.persistent_id == id }
    end
    assert skipped?(entity), "the session does not know the Group holds no record"
    assert_empty(paths(snapshot).select { |found| found[0, path.length] == path })
  end

  def shade_id(path)
    PhComposer::Shading::ExportSection.identifier(path)
  end

  def segment_dictionary
    PhComposer::Zones::Options::SEGMENTS.store.dictionary
  end

  def zone
    @model.entities.to_a.find { |entity| entity.persistent_id == 1000 }
  end

  def count_reads(entities)
    reads = 0
    entities.define_singleton_method(:each) do |&block|
      reads += 1 if block
      super(&block)
    end
    -> { reads }
  end

  # Edges, a Face, a Group and a component placed twice, as an imported plan holds them. No record anywhere.
  def drawing(id = DRAWING)
    block = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([edge(id + 51)]), :name => "Door")
    group(id, [edge(id + 1), loose_face(id + 2), group(id + 10, [edge(id + 11), loose_face(id + 12)]),
               Sketchup::ComponentInstance.new(id + 60, block), Sketchup::ComponentInstance.new(id + 61, block)])
  end

  def group(id, contents)
    Sketchup::Group.new(id, Sketchup::Entities.new(contents))
  end

  def edge(id)
    CountedEdge.reads ||= 0
    CountedEdge.new(id, point([id, 0, 0]), point([id, 1, 0]))
  end

  def loose_face(id)
    face(id, [[50, 0, 0], [51, 0, 0], [51, 1, 0], [50, 1, 0]])
  end

  def face(id, loop)
    Sketchup::Face.new(id, {}, :points => loop.map { |xyz| point(xyz) })
  end

  def point(xyz)
    Geom::Point3d.new(*xyz.map { |value| value * INCHES })
  end

  # A classified 5 x 5 x 3 m Zone whose last wall is in a plain Group of its own.
  def zone_with_a_nested_wall
    loops = [[[0, 0, 0], [0, 5, 0], [5, 5, 0], [5, 0, 0]], [[0, 0, 3], [5, 0, 3], [5, 5, 3], [0, 5, 3]],
             [[0, 0, 0], [0, 0, 3], [0, 5, 3], [0, 5, 0]], [[5, 0, 0], [5, 5, 0], [5, 5, 3], [5, 0, 3]],
             [[0, 0, 0], [5, 0, 0], [5, 0, 3], [0, 0, 3]], [[0, 5, 0], [0, 5, 3], [5, 5, 3], [5, 5, 0]]]
    kinds = [%w[Floor Ground], %w[RoofCeiling Outdoors]] + ([%w[Wall Outdoors]] * 4)
    faces = loops.zip(kinds).each_with_index.map do |(loop, (type, condition)), index|
      classified = face(1001 + index, loop)
      FACE_STORE.write(classified, "id" => "fac_AAAAAAAAAAA#{index}", "schema_version" => 1, "face_type" => type,
                                   "boundary_condition" => condition, "assembly_id" => @assembly_id,
                                   "user_data" => {}, "extension_data" => {})
      classified
    end
    holder = group(1000, faces.first(5) + [group(1050, [faces.last])])
    write_managed_zone(holder, :faces => faces, :id => "zon_AAAAAAAAAAAA", :name => "Zone A",
                               :building_segment => "Main_Building", :level => "L1")
    holder
  end

  # A marked Group of one Face, and one two plain Groups down.
  def marked_neighbour
    neighbour = group(3000, [face(3001, [[20, 0, 0], [21, 0, 0], [21, 0, 1], [20, 0, 1]]),
                             group(3010, [group(3020, [face(3021, [[22, 0, 0], [23, 0, 0], [23, 0, 1],
                                                                   [22, 0, 1]])])])])
    MARK.write(neighbour, "schema_version" => 1)
    neighbour
  end

  # Moves the Zone into a Building Group with the catalog records a version keeps, as the first Make Zone does.
  def version_the_model
    moved = zone
    @model.entities.delete(moved)
    record = BV.build_record(:id => "bvr_111111111111", :name => "Base")
    building = Sketchup::Group.new(90_000, Sketchup::Entities.new([moved]), :name => "Base")
    BV.write_record(building, record)
    BV.migrate_model_version_records(@model, building, PhComposer::Registry.current.catalog)
    @model.entities << building
    BV.write_state(@model, :active_id => "bvr_111111111111", :order => ["bvr_111111111111"])
    observe
    assert_equal :group, PhComposer::Scope.active(@model).state
    building
  end
end
