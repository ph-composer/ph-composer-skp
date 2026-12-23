# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/space_fixtures"

# A walk that reads only records passes by a Group or component that holds none (Records::RecordFree). A wrong
# skip would lose a Zone, a Space or a shading Group without a word, so each way a record gets into a Group that
# was passed by has its test here, and the last one compares every read with the plain walk over random edits.
class RecordFreeTest < PhComposerTestCase
  include SpaceFixtures

  API = PhComposer::API
  Occurrences = PhComposer::Zones::Occurrences
  RecordFree = PhComposer::Records::RecordFree

  # An Entities collection that counts how often its members are enumerated.
  class CountedEntities < Sketchup::Entities
    attr_reader :reads

    # One series of ids with every other collection's.
    def self.allocate_persistent_id
      Sketchup::Entities.allocate_persistent_id
    end

    def each(&block)
      @reads = reads.to_i + 1
      super
    end

    def to_a
      @reads = reads.to_i + 1
      super
    end
  end

  def setup
    super
    @model = Sketchup.active_model
    reference_model
    # The drawing sits two Groups down, so a record in it is found only if every container above is entered.
    @drawing = Sketchup::Group.new(9002, CountedEntities.new(Array.new(5) { |index| edge(9100 + index) }))
    @site = Sketchup::Group.new(9001, Sketchup::Entities.new([@drawing]), {}, :locked => true)
    @model.entities << @site
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    UI.run_timers
    warm
  end

  # ------------------------------------------------------------------------------------- what is passed by

  def test_edits_make_zone_and_reads_do_not_enumerate_a_group_without_records
    plain = Sketchup::Group.new(700, Sketchup::Entities.new([Sketchup::Face.new(701)]))
    @model.entities << plain
    before = @drawing.entities.reads

    @session.host_event(:transaction_committed)
    UI.run_timers
    %w[ph_composer.spaces.all ph_composer.zones.all ph_composer.zones.inventory].each { |name| query(name) }
    PhComposer::ContainerWatch.for(@session).definitions_by_instance
    made = invoke("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [700])
    assert_equal "committed", made["effect"], made.inspect
    UI.run_timers
    query("ph_composer.spaces.all")

    assert_equal before, @drawing.entities.reads
    assert_equal [made.dig("value", "zone_id")], zone_ids
  end

  def test_without_a_session_nothing_is_passed_by
    refute RecordFree.for(Sketchup::Model.new).skip?(@site)
    assert skipped?(@site)
  end

  def test_a_collection_the_session_does_not_observe_is_never_passed_by
    @drawing.entities.instance_variable_get(:@values) << Sketchup::Group.new(9200, Sketchup::Entities.new([edge(9201)]))
    refute skipped?(@site), "a Group no callback reported is not observed until the next commit"
    @session.host_event(:transaction_committed)
    UI.run_timers
    assert skipped?(@site)
  end

  # ------------------------------------------------------------------------------------- records coming in

  def test_a_pasted_zone_is_found_at_once_and_after_the_commit
    @drawing.entities << zone("P")
    assert_includes zone_ids, "zon_PPPPPPPPPPPP"
    @session.host_event(:transaction_committed)
    UI.run_timers
    assert_includes zone_ids, "zon_PPPPPPPPPPPP"
  end

  def test_a_zone_that_arrives_with_no_callback_is_found_by_the_length
    @drawing.entities.instance_variable_get(:@values) << zone("P")
    assert_includes zone_ids, "zon_PPPPPPPPPPPP"
  end

  def test_a_zone_that_replaces_an_edge_is_found_though_the_length_stays
    @drawing.entities.delete(@drawing.entities[0])
    @drawing.entities << zone("P")
    assert_includes zone_ids, "zon_PPPPPPPPPPPP"
  end

  # A native copy is reported after its commit. With one Edge gone as a Space came, a read inside the commit cannot
  # tell; the totals drawn then are drawn again when the addition arrives.
  def test_space_totals_drawn_before_a_late_addition_are_drawn_again_with_it
    readout = -> { PhComposer::ColourBy.for(@session).instance_variable_get(:@readout_drawings).to_s.length }
    observer = @drawing.entities.instance_variable_get(:@observers).first
    values = @drawing.entities.instance_variable_get(:@values)
    space = space_group(9360, space_record("P", :number => "9").merge("zone_id" => "zon_AAAAAAAAAAAA"),
                        [volume_group(9361, volume_record("P"),
                                      [floor_face(9362, rectangle(0, 9, 2, 2), segment_record("P"))])])
    warm
    plain = edge(9366)
    values[0, 2] = [plain, space]
    [plain, space].each { |entity| entity.parent_entities = @drawing.entities }
    assert skipped?(@site), "nothing has told of it yet"
    @session.host_event(:transaction_committed)
    before = readout.call
    # The Edge is reported first and drops the reading; the Space still has to be drawn.
    [plain, space].each { |entity| observer.onElementAdded(@drawing.entities, entity) }
    UI.run_timers
    assert_operator readout.call, :>, before
    assert_includes space_ids, "spc_PPPPPPPPPPPP"

    events = []
    unsubscribe = PhComposer::Sessions.on_host_event(:record_added) { |_session| events << :record_added }
    @drawing.entities << edge(9363)
    @drawing.entities << Sketchup::Group.new(9364, Sketchup::Entities.new([edge(9365)]))
    UI.run_timers
    assert_empty events, "an addition without a record draws nothing again"
  ensure
    unsubscribe&.call
  end

  def test_a_group_moved_in_and_out_is_found_once_each_time
    moved = zone("P")
    @model.entities << moved
    warm
    @drawing.entities << moved
    assert_equal [[9001, 9002, moved.persistent_id]], zone_paths("zon_PPPPPPPPPPPP")
    @model.entities << moved
    assert_equal [[moved.persistent_id]], zone_paths("zon_PPPPPPPPPPPP")
    assert skipped?(@site)
  end

  def test_a_record_written_on_a_group_already_inside_is_read_live
    inner = Sketchup::Group.new(9300, Sketchup::Entities.new([edge(9301)]))
    @drawing.entities << inner
    warm
    assert skipped?(@site)
    # Straight to the entity, as a copied dictionary is: no store and no callback.
    inner.set_attribute("ph_composer.space", "record", JSON.generate(space_record("P", :number => "1")))
    assert_includes space_ids, "spc_PPPPPPPPPPPP"
  end

  # One Edge grouped leaves the length as it was, and SketchUp may report the addition only after the operation.
  def test_a_group_made_and_marked_before_its_addition_is_reported_is_found
    values = @drawing.entities.instance_variable_get(:@values)
    made = Sketchup::Group.new(9350, Sketchup::Entities.new([values.pop]))
    made.parent_entities = @drawing.entities
    values << made
    SPACES::SPACE_STORE.write(made, space_record("P", :number => "1"))
    assert_includes space_ids, "spc_PPPPPPPPPPPP"
  end

  def test_pasted_stamped_faces_are_offered_for_restore
    face = Sketchup::Face.new(9400)
    PhComposer::Zones::STAMP_STORE.write(face, managed_zone_stamp(:zone_id => "zon_QQQQQQQQQQQQ"))
    @drawing.entities << face
    assert_includes PhComposer::Zones::Repair.orphans(@model).map { |row| row.fetch("zone_id") }, "zon_QQQQQQQQQQQQ"
  end

  def test_a_record_a_store_writes_on_a_face_inside_is_found_and_its_deletion_lets_the_group_be_passed_by_again
    face = Sketchup::Face.new(9400)
    @drawing.entities << face
    warm
    assert skipped?(@site)
    record = segment_record("P")
    SPACES::FLOOR_SEGMENT_STORE.write(face, record)
    assert_equal [record], SPACES::Occurrences.scan(@model).misplaced_segments.map(&:record)
    SPACES::FLOOR_SEGMENT_STORE.delete(face)
    assert skipped?(@site)
  end

  def test_an_explode_that_leaves_a_zone_behind_is_found
    wrapper = Sketchup::Group.new(9500, Sketchup::Entities.new([zone("P")]))
    @drawing.entities << wrapper
    wrapper.explode
    assert_equal [[9001, 9002]], zone_paths("zon_PPPPPPPPPPPP").map { |path| path[0...-1] }
  end

  # The Zone's arrival is not reported and the length stays: only the wrapper's end shows it.
  def test_an_explode_of_a_group_already_read_is_found_without_its_addition
    wrapper = Sketchup::Group.new(9500, Sketchup::Entities.new([edge(9501)]))
    @drawing.entities << wrapper
    warm
    assert skipped?(@site)
    values = @drawing.entities.instance_variable_get(:@values)
    released = zone("P")
    values[values.index(wrapper)] = released
    wrapper.define_singleton_method(:valid?) { false }
    assert_equal [[9001, 9002, released.persistent_id]], zone_paths("zon_PPPPPPPPPPPP")
  end

  def test_a_copy_made_unique_is_read_by_its_own_contents
    copy = Sketchup::Group.new(9003, @drawing.entities)
    @site.entities << copy
    warm
    copy.make_unique
    copy.entities << zone("P")
    assert_equal [[9001, 9003]], zone_paths("zon_PPPPPPPPPPPP").map { |path| path[0...-1] }
  end

  def test_an_edited_component_and_a_swapped_definition_are_found_at_every_placement
    plain = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([edge(9601)]))
    holding = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([zone("P")]))
    first, second = [9610, 9611].map { |id| Sketchup::ComponentInstance.new(id, plain) }
    [first, second].each { |instance| @drawing.entities << instance }
    warm
    assert skipped?(@site)

    second.definition = holding
    assert_equal [[9001, 9002, 9611]], zone_paths("zon_PPPPPPPPPPPP").map { |path| path[0...-1] }
    second.definition = plain
    plain.entities << zone("Q")
    assert_equal [[9001, 9002, 9610], [9001, 9002, 9611]],
                 zone_paths("zon_QQQQQQQQQQQQ").map { |path| path[0...-1] }
  end

  def test_undo_and_redo_read_everything_again
    @model.start_operation("Paste", true)
    @drawing.entities << zone("P")
    @model.commit_operation
    assert_includes zone_ids, "zon_PPPPPPPPPPPP"
    @model.undo
    refute_includes zone_ids, "zon_PPPPPPPPPPPP"
    @model.redo
    assert_includes zone_ids, "zon_PPPPPPPPPPPP"
  end

  def test_nothing_is_passed_by_between_an_undo_redo_or_open_and_the_pass_that_observes_again
    %i[transaction_undone transaction_redone model_opened model_activated].each do |event|
      assert skipped?(@site)
      PhComposer::ContainerWatch.for(@session).host_event(event)
      refute skipped?(@site), event.to_s
      UI.run_timers
    end
    assert skipped?(@site)
    observers = @drawing.entities.instance_variable_get(:@observers)
    assert_equal 1, observers.length, "each collection is observed once again, not twice"
  end

  # SketchUp reports nothing when a Model closes (context/SKETCHUP_HOST_BEHAVIOR.md); the session goes at the next read
  # of the registry, and with it every observer and every kept reading.
  # A collection deleted and restored by Undo before the next pass has lost its observer.
  def test_a_collection_restored_by_undo_is_observed_again
    @model.start_operation("Erase", true)
    @model.entities.delete(@site)
    @model.commit_operation
    @model.undo
    UI.run_timers
    site = @model.entities.to_a.find { |entity| entity.persistent_id == 9001 }
    drawing = site.entities.to_a.first
    values = drawing.entities.instance_variable_get(:@values)
    record = JSON.generate(managed_zone_record(:id => "zon_PPPPPPPPPPPP"))
    warm
    assert skipped?(site)
    # An Edge out and a Zone in, reported only to the observers the collection has.
    arrived = Sketchup::Group.new(9370, Sketchup::Entities.new([]))
    arrived.parent_entities = drawing.entities
    values[0] = arrived
    arrived.set_attribute("ph_composer.zone", "record", record)
    drawing.entities.instance_variable_get(:@observers).each { |item| item.onElementAdded(drawing.entities, arrived) }
    assert_includes zone_ids, "zon_PPPPPPPPPPPP"
  end

  def test_a_closed_model_keeps_no_observer_and_no_reading
    collections = [@model.entities, @site.entities, @drawing.entities]
    watch = PhComposer::ContainerWatch.for(@session)
    refute_empty watch.record_free.instance_variable_get(:@readings)
    @model.close(true)
    PhComposer::Sessions.all
    attached = collections.sum do |entities|
      entities.instance_variable_get(:@observers).count { |item| item.is_a?(PhComposer::ContainerWatch::Observer) }
    end
    assert_equal 0, attached
    assert_empty watch.record_free.instance_variable_get(:@readings)
    refute RecordFree.for(@model).skip?(@site)
  end

  # An outside script can write the extension's dictionary on a loose Face, which SketchUp reports to nobody.
  def test_an_export_preflight_reads_every_container_again
    face = Sketchup::Face.new(9400)
    @drawing.entities << face
    warm
    face.set_attribute("ph_composer.floor_segment", "record", JSON.generate(segment_record("P")))
    assert_empty SPACES::Occurrences.scan(@model).misplaced_segments
    API.export_preflight(:context => @context)
    refute_empty SPACES::Occurrences.scan(@model).misplaced_segments
  end

  def test_a_commit_that_may_belong_to_another_open_model_reads_every_container_again
    free = RecordFree.for(@model)
    refute_empty free.instance_variable_get(:@readings)
    @session.unattributed_commit
    assert_empty free.instance_variable_get(:@readings)
  end

  def test_an_unreadable_record_inside_is_still_reported
    broken = Sketchup::Group.new(9700, Sketchup::Entities.new([]))
    @drawing.entities << broken
    warm
    broken.set_attribute("ph_composer.zone", "record", "{not json")
    error = assert_raises(PhComposer::CodedError) { zone_ids }
    assert_equal "record.unreadable", error.code
  end

  # ------------------------------------------------------------------- geometry without a record still counts

  def test_a_face_drawn_in_the_group_becomes_a_zone
    face = floor_face(9800, rectangle(0, 0, 2, 2))
    @site.locked = false
    @drawing.entities << face
    @model.active_path = [@site, @drawing]
    warm
    result = invoke("ph_composer.zones.make", "parent_path" => [9001, 9002], "entity_ids" => [9800])
    assert_equal "committed", result["effect"], result.inspect
    assert_equal [result.dig("value", "zone_id")], zone_ids
  end

  def test_a_face_drawn_in_the_group_becomes_a_space
    @site.locked = false
    @drawing.entities << floor_face(9800, rectangle(0, 0, 2, 2))
    @model.active_path = [@site, @drawing]
    warm
    result = invoke("ph_composer.spaces.create", "faces" => [[9001, 9002, 9800]], "name" => "Drawn",
                                                 "zone" => { "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [1000] })
    assert_equal "committed", result["effect"], result.inspect
    assert_equal 5, space_ids.length
  end

  def test_a_plain_group_inside_a_zone_still_gives_the_zone_its_faces
    zone = Occurrences.zones(@model).first
    inner = Sketchup::Group.new(9900, Sketchup::Entities.new([Sketchup::Face.new(9901)]))
    zone.entity.entities << inner
    warm
    assert skipped?(inner)
    assert_includes Occurrences.faces(zone).map(&:path), [9900, 9901]
  end

  def test_a_shading_mark_reaches_the_faces_of_plain_groups_below_it
    inner = Sketchup::Group.new(9910, Sketchup::Entities.new([Sketchup::Face.new(9911)]))
    tree = Sketchup::Group.new(9905, Sketchup::Entities.new([inner]))
    @drawing.entities << tree
    warm
    assert_empty shading_paths
    PhComposer::Shading::Mark::STORE.write(tree, PhComposer::Shading::Mark::RECORD)
    assert_equal [[9001, 9002, 9905, 9910, 9911]], shading_paths
  end

  # ---------------------------------------------------------------------------------- against the plain walk

  def test_every_read_agrees_with_the_plain_walk_over_random_edits
    random = Random.new(789)
    @next_id = 50_000
    150.times do |step|
      edit = %i[paste_group paste_zone paste_face write_face move erase explode swap undo commit].sample(
        :random => random
      )
      send("random_#{edit}", random)
      assert_equal plain_reads, reads, "after step #{step}, #{edit}"
    end
  end

  private

  def edge(id)
    Sketchup::Edge.new(id, Geom::Point3d.new(id, 0, 0), Geom::Point3d.new(id, 1, 0))
  end

  def zone(letter, id = Sketchup::Entities.allocate_persistent_id)
    zone_group(id, letter, [Sketchup::Face.new(Sketchup::Entities.allocate_persistent_id)])
  end

  def warm
    query("ph_composer.zones.inventory")
    query("ph_composer.spaces.all")
  end

  def skipped?(container)
    RecordFree.for(@model).skip?(container)
  end

  def zone_ids
    Occurrences.zones(@model).map { |zone| zone.record.fetch("id") }
  end

  def zone_paths(id)
    Occurrences.zones(@model).select { |zone| zone.record.fetch("id") == id }.map(&:path)
  end

  def space_ids
    SPACES::Occurrences.scan(@model).spaces.map { |space| space.record.fetch("id") }
  end

  def shading_paths
    found = []
    PhComposer::Shading::Inventory.shading_faces(@model) { |_face, path, _transform, _name| found << path }
    found
  end

  def query(name, params = {})
    result = API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", result.fetch("status"), result.inspect
    result.fetch("value")
  end

  def invoke(name, params)
    @sequence += 1
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  def reads
    scan = SPACES::Occurrences.scan(@model)
    { "zones" => Occurrences.zones(@model).map(&:path), "spaces" => scan.spaces.map(&:path),
      "segments" => scan.misplaced_segments.map(&:path),
      "rows" => PhComposer::Zones::Options::Inventory.rows(@model).map { |row| row.fetch(:path) },
      "faces" => PhComposer::Zones::Faces::ReferenceTargets.entries(@model).map(&:key),
      "shading" => shading_paths,
      "outside" => PhComposer::BuildingVersions.outside_entries(@model).map(&:path) }
  end

  def plain_reads
    registry = RecordFree.instance_variable_get(:@registry)
    RecordFree.registry = nil
    reads
  ensure
    RecordFree.registry = registry
  end

  # Every Group under the drawing, itself included, as the Model now holds them.
  def groups(entity = @model.entities.to_a.find { |item| item.persistent_id == 9001 }, found = [])
    found << entity
    entity.entities.to_a.grep(Sketchup::Group).each { |child| groups(child, found) }
    found
  end

  def next_id
    @next_id += 1
  end

  def in_operation
    @model.start_operation("Edit", true)
    yield
    @model.commit_operation
    UI.run_timers
  end

  def random_paste_group(random)
    in_operation { groups.sample(:random => random).entities << Sketchup::Group.new(next_id, plain_contents) }
  end

  def plain_contents
    Sketchup::Entities.new([edge(next_id), Sketchup::Group.new(next_id, Sketchup::Entities.new([edge(next_id)]))])
  end

  def random_paste_zone(random)
    letter = ("a".."z").to_a.sample(:random => random)
    in_operation { groups.sample(:random => random).entities << zone(letter, next_id) }
  end

  def random_paste_face(random)
    face = Sketchup::Face.new(next_id)
    PhComposer::Shading::Mark::STORE.write(face, PhComposer::Shading::Mark::RECORD) if random.rand(2).zero?
    in_operation { groups.sample(:random => random).entities << face }
  end

  def random_write_face(random)
    face = groups.flat_map { |group| group.entities.to_a.grep(Sketchup::Face) }.sample(:random => random)
    return unless face

    in_operation { SPACES::FLOOR_SEGMENT_STORE.write(face, segment_record("W")) }
  end

  def random_move(random)
    moved, target = groups.drop(1).sample(2, :random => random)
    return if target.nil? || groups(moved).include?(target)

    in_operation { target.entities << moved }
  end

  def random_erase(random)
    group = groups.drop(2).sample(:random => random)
    in_operation { group.parent_entities.delete(group) } if group
  end

  def random_explode(random)
    group = groups.drop(2).sample(:random => random)
    in_operation { group.explode } if group
  end

  # One entity out and a Zone in, inside one operation: the length alone would not show it.
  def random_swap(random)
    target = groups.sample(:random => random)
    in_operation do
      target.entities.delete(target.entities[0]) if target.entities.length.positive?
      target.entities << zone("s", next_id)
    end
  end

  # The stub's Undo makes every collection again without its observers, as SketchUp does a definition it restores.
  def random_undo(_random)
    @model.undo
    UI.run_timers
  end

  def random_commit(_random)
    @session.host_event(:transaction_committed)
    UI.run_timers
  end
end
