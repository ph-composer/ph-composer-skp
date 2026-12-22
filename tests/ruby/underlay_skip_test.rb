# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/space_fixtures"

# A Group carrying the underlay mark is passed by, unread, by every scan and export, whatever is drawn in it
# (context/CONTRACTS.md, "Underlays" and "Geometry records"). Its contents count and refuse every read, so a walk that
# forgets the skip fails here by name. Run with UNDERLAY_TRACE=1 to print the walk that read it.
class UnderlaySkipTest < PhComposerTestCase
  include SpaceFixtures

  API = PhComposer::API
  BV = PhComposer::BuildingVersions
  STORE = PhComposer::Underlays::Schema::STORE
  UNDERLAY_ID = 9001

  # Raised by a read of the underlay's contents once armed. A walk that rescues it still leaves a count.
  class UnderlayRead < StandardError; end

  # The drawing's Edges, which count and refuse each enumeration once armed. Its length stays readable: a count
  # of what is directly in a Group is how a rollback check fingerprints one it passes by.
  class RaisingEntities < Sketchup::Entities
    attr_accessor :armed
    attr_reader :reads

    def self.allocate_persistent_id
      Sketchup::Entities.allocate_persistent_id
    end

    %i[each to_a [] include? grep].each do |name|
      define_method(name) do |*arguments, &block|
        if armed
          @reads = reads.to_i + 1
          warn caller.grep(%r{src/ph_composer}).first(4).join("\n  ") + "\n" if ENV["UNDERLAY_TRACE"]
          raise UnderlayRead, "#{name} read the underlay's contents"
        end
        super(*arguments, &block)
      end
    end
  end

  def setup
    super
    @model = Sketchup.active_model
    reference_model
    @drawing = RaisingEntities.new(drawing_contents)
    @underlay = Sketchup::Group.new(UNDERLAY_ID, @drawing, {}, :locked => true, :name => "First floor")
    STORE.write(@underlay, underlay_record)
    @model.entities << @underlay
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    UI.run_timers
    @drawing.armed = true
  end

  def teardown
    @drawing.armed = false
    super
  end

  def test_the_drawing_is_not_a_browsable_container
    result = API.query(:context => @context, :name => "ph_composer.context.children",
                       :params => { "path" => [UNDERLAY_ID] })
    assert_equal "target.wrong_kind", result.fetch("code")
    assert_unread
  end

  def test_duplicate_refuses_a_drawing_moved_inside_a_version
    version_the_model
    move_underlay_into(PhComposer::Scope.active(@model).group)
    outcome = invoke("ph_composer.building_versions.duplicate", "name" => "Copy")
    assert_equal "validation.failed", outcome.fetch("code")
    assert_equal 1, BV.index(@model).length
    assert_unread
  end

  def test_every_query_preflight_and_colour_by_mode_passes_the_underlay_by
    run_every_read("the root")
  end

  # The reference Zones' Faces are unclassified and would block export, so only the drawing stays. The Zone
  # record drawn in it would reach the document if the snapshot went in.
  def test_a_full_export_passes_the_underlay_by
    without_raising { [1000, 2000].each { |id| @model.entities.delete(root(id)) } }
    scope = PhComposer::Scope.active(@model)
    snapshot = PhComposer::Export::GeometrySnapshot.capture(scope, :revision => @session.revision)
    assert_empty snapshot.entries.select { |entry| entry.path.first == UNDERLAY_ID }
    document = JSON.generate(PhComposer::Export::Collection.build(scope, :run_id => "underlay").document)
    refute_includes document, "und_Ab12Cd34Ef56"
    refute_includes document, "zon_UUUUUUUUUUUU"
    assert_unread
  end

  def test_commits_undo_and_make_zone_pass_the_underlay_by
    @model.entities << Sketchup::Group.new(700, Sketchup::Entities.new([Sketchup::Face.new(701)]))
    @session.host_event(:transaction_committed)
    @session.host_event(:transaction_undone)
    UI.run_timers
    made = invoke("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [700])
    assert_equal "committed", made["effect"], made.inspect
    UI.run_timers
    assert_unread
  end

  # Reads that list the Model show the Group and its mark, and do not go inside: SketchUp measures a Group's
  # volume from what it holds.
  def test_listing_the_model_shows_the_underlay_and_its_mark_without_measuring_it
    @underlay.define_singleton_method(:volume) { raise UnderlayRead, "volume read the underlay's contents" }
    row = query("ph_composer.context.children").fetch("children").find { |child| child["persistent_id"] == UNDERLAY_ID }
    assert_equal [false, 7], row.values_at("solid", "child_count")
    assert_equal [{ "dictionary" => "ph_composer.underlay", "key" => "record", "claims" => true }], row.fetch("records")
    assert_unread
  end

  # A native copy arrives as an addition after its commit, which every copy watch hears; neither the drawing's copy
  # nor a Group pasted around it is read inside.
  def test_a_pasted_copy_and_a_group_around_the_drawing_are_passed_by
    copy = Sketchup::Group.new(9002, @drawing, copy_mark)
    wrapper = Sketchup::Group.new(8000, Sketchup::Entities.new([Sketchup::Group.new(9003, @drawing, copy_mark)]))
    [copy, wrapper].each { |entity| @model.entities << entity }
    @session.host_event(:transaction_committed)
    UI.run_timers
    query("ph_composer.zones.inventory")
    assert_unread
  end

  # An underlay belongs at the Model root, but a user can move one anywhere; no walk that starts inside a Zone, a
  # shading-marked Group or a Building Group reads it either.
  def test_every_read_passes_the_underlay_by_wherever_it_is_moved
    shaded = Sketchup::Group.new(8100, Sketchup::Entities.new([Sketchup::Face.new(8101)]))
    PhComposer::Shading::Mark::STORE.write(shaded, PhComposer::Shading::Mark::RECORD)
    without_raising { @model.entities << shaded }
    [root(1000), shaded].each { |holder| move_underlay_into(holder) }
    version_the_model
    move_underlay_into(PhComposer::Scope.active(@model).group)
  end

  def test_creating_a_space_in_a_zone_holding_the_underlay_passes_it_by
    zone = root(1000)
    without_raising do
      @model.entities.delete(@underlay)
      zone.entities << @underlay << floor_face(8800, rectangle(0, 10, 2, 2))
      @model.active_path = [zone]
    end
    result = invoke("ph_composer.spaces.create", "faces" => [[1000, 8800]], "name" => "Store",
                                                 "zone" => { "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [1000] })
    assert_equal "committed", result["effect"], result.inspect
    assert_unread
  end

  # A step that names no members has its rollback check read the whole Model; the drawing is fingerprinted by its
  # own row and the count of what is directly in it.
  def test_a_rollback_check_over_the_whole_model_counts_the_underlay
    scope = PhComposer::Operations::EntityScope.new([])
    before = scope.capture(@model)
    assert scope.unchanged?(@model, before)
    without_raising { @drawing << Sketchup::Edge.new(9500, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(0, 2, 0)) }
    refute scope.unchanged?(@model, before), "an Edge added to the drawing still shows"
    assert_unread
  end

  def test_solve_split_repair_and_removal_checks_pass_the_underlay_by
    scope = PhComposer::Scope.active(@model)
    refute_includes PhComposer::Zones::Adjacency.send(:scoped_face_id_counts, scope).keys, nil
    refute PhComposer::Zones::Adjacency.send(:scoped_endpoint_survives?, scope,
                                             "entity_path" => [9400, 9401], "entity_id" => "fac_missing00001")
    assert_equal({ :ids => 0, :original_pid => 0 },
                 PhComposer::Zones::SplitIdentityRepair.live_identity_counts(scope, "fac_missing00001", 9401))
    wrapper = Sketchup::Group.new(8000, Sketchup::Entities.new([@underlay]))
    assert PhComposer::Records::EntityStore.claimed_within?([wrapper])
    error = assert_raises(PhComposer::CodedError) do
      PhComposer::Records::EntityStore.check_subtree_removal!(wrapper, [8000], :owned => [])
    end
    assert_equal [[8000, UNDERLAY_ID]], error.detail.fetch("records").map { |row| row.fetch("path") }
    assert_unread
  end

  def test_an_underlay_is_never_a_grade_surface
    grade = PhComposer::Zones::Grade::SelectedSurface
    scope = PhComposer::Scope.active(@model)
    error = assert_raises(PhComposer::CodedError) { grade.read(scope, [[UNDERLAY_ID]]) }
    assert_equal "grade.surface_invalid", error.code
    without_raising do
      @model.entities.delete(@underlay)
      @model.entities << Sketchup::Group.new(8000, Sketchup::Entities.new([floor_face(8001, rectangle(40, 0, 9, 9)),
                                                                           @underlay]))
    end
    refute_empty grade.read(scope, [[8000]]).triangles, "a Group beside the drawing still reads"
    assert_unread
  end

  def test_a_damaged_mark_still_skips
    @underlay.set_attribute(STORE.dictionary, STORE.key, "{not json")
    assert PhComposer::Records::EntityStore.skips_walk?(@underlay)
    assert PhComposer::Records::RecordFree.for(@model).skip?(@underlay)
    assert PhComposer::Records::RecordFree::NONE.skip?(@underlay), "it holds without a session"
    query("ph_composer.zones.inventory")
    query("ph_composer.spaces.all")
    assert_unread
  end

  # With a grid to check against, the check still decides before reading: a drawing not yet placed, asked for
  # or not, and one whose mark cannot be read are never read inside.
  def test_the_grid_check_never_reads_a_drawing_not_placed_or_one_it_cannot_read
    grid = { "lines" => [{ "label" => "A", "points_m" => [[0, 0], [0, 9]] }],
             "heights" => [{ "label" => "First floor", "height_m" => 3.2 }] }
    PhComposer::Underlays::Grid::SETTINGS.store.write(@model, grid)
    every = query("ph_composer.underlays.grid.check").fetch("underlays")
    assert_equal [["und_Ab12Cd34Ef56", "not_placed"]], every.map { |row| row.values_at("id", "result") }
    named = query("ph_composer.underlays.grid.check", "ids" => ["und_Ab12Cd34Ef56"])
    assert_equal "not_placed", named.fetch("underlays").first.fetch("result")
    @underlay.set_attribute(STORE.dictionary, STORE.key, "{not json")
    assert_empty query("ph_composer.underlays.grid.check").fetch("underlays")
    assert_unread
  end

  # Unlocked, so the claim is what refuses.
  def test_make_zone_and_set_as_shading_refuse_the_underlay
    @underlay.locked = false
    made = invoke("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [UNDERLAY_ID])
    shaded = invoke("ph_composer.shading.assign", "targets" => [{ "entity_path" => [UNDERLAY_ID] }])
    assert_equal %w[refused target.wrong_kind], made.values_at("status", "code")
    assert_match(/already belongs to PH-Composer/, made.fetch("message"))
    assert_equal %w[refused target.wrong_kind], shaded.values_at("status", "code")
    assert_match(/Another feature owns this Group/, shaded.fetch("message"))
    refute PhComposer::Shading::Mark.marked?(@underlay)
    assert_unread
  end

  def test_a_versioned_model_leaves_the_underlay_outside_unlisted_and_uncopied
    version_the_model
    refute_includes BV.outside_entries(@model).map { |entry| entry.path.first }, UNDERLAY_ID
    assert_equal 2, BV.outside_count(@model), "the reference Zones, not the one drawn in the underlay"
    scope = PhComposer::Scope.active(@model)
    assert scope.skip_outside_version?(@underlay)
    refute scope.enter_site_container?(@underlay)

    adopted = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal "committed", adopted["effect"], adopted.inspect
    assert_empty BV.outside_entries(@model)
    copied = invoke("ph_composer.building_versions.duplicate", "name" => "Copy")
    assert_equal "committed", copied["effect"], copied.inspect

    assert_equal 2, BV.index(@model).length
    assert_equal [@underlay], @model.entities.to_a.select { |entity| STORE.marks?(entity) }
    assert_same @model.entities, @underlay.parent_entities
    assert_unread
  end

  def test_a_group_wrapping_a_zone_and_the_underlay_offers_the_zone_and_not_the_drawing
    version_the_model
    without_raising do
      zone = root(2000)
      [zone, @underlay].each { |entity| @model.entities.delete(entity) }
      @model.entities << Sketchup::Group.new(8000, Sketchup::Entities.new([zone, @underlay]))
    end

    assert_equal [[1000], [8000, 2000]], BV.outside_entries(@model).map(&:path).sort
    assert_unread
  end

  def test_an_owner_cannot_remove_a_drawing_that_now_contains_a_zone
    without_raising do
      error = assert_raises(PhComposer::CodedError) do
        PhComposer::Records::EntityStore.check_subtree_removal!(@underlay, [UNDERLAY_ID], :owned => [STORE])
      end
      assert_equal "target.foreign_records", error.code
    end
  end

  def test_a_merged_rollback_scope_keeps_the_explicit_target_in_either_order
    scope = PhComposer::Operations::EntityScope
    whole = scope.new([])
    member = scope.for_member([UNDERLAY_ID])
    without_raising do
      [whole.merge(member), member.merge(whole)].each_with_index do |merged, index|
        before = merged.capture(@model)
        @drawing.to_a.first.set_attribute(STORE.dictionary, "probe", index)
        refute merged.unchanged?(@model, before)
      end
    end
  end

  private

  def version_the_model
    @model.entities << Sketchup::Group.new(700, Sketchup::Entities.new([floor_face(701, rectangle(30, 0, 2, 2))]))
    made = invoke("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [700])
    assert_equal "committed", made["effect"], made.inspect
    assert BV.state(@model)
  end

  def move_underlay_into(holder)
    without_raising do
      @underlay.parent_entities.delete(@underlay)
      holder.entities << @underlay
    end
    @session.host_event(:transaction_committed)
    run_every_read(holder.name.empty? ? holder.persistent_id : holder.name)
  end

  def root(id)
    @model.entities.to_a.find { |entity| entity.persistent_id == id }
  end

  def without_raising
    @drawing.armed = false
    yield
  ensure
    @drawing.armed = true
  end

  # Every registered query that needs no params, the export preflight and every Colour-by mode.
  def run_every_read(where)
    registry = PhComposer::Registry.current
    names = registry.queries.values.select { |query| Array(query.params&.fetch("required", [])).empty? }.map(&:name)
    refute_empty names
    names.sort.each do |name|
      outcome = API.query(:context => @context, :name => name, :params => {})
      refute_equal "failed", outcome.fetch("status"), "#{name} at #{where}: #{outcome.inspect}"
    end
    outcome = API.export_preflight(:context => @context)
    refute_equal "failed", outcome.fetch("status"), "preflight at #{where}: #{outcome.inspect}"
    registry.colour_modes.each_key do |mode|
      on = API.view(:context => @context, :name => "ph_composer.colour_by.activate", :params => { "mode" => mode })
      refute_equal "failed", on.fetch("status"), "#{mode} at #{where}: #{on.inspect}"
    end
    API.view(:context => @context, :name => "ph_composer.colour_by.activate", :params => { "mode" => nil })
    assert_unread(where)
  end

  # Deferred passes run first, so a read a timer makes counts too.
  def assert_unread(where = "the root")
    UI.run_timers
    assert_nil @drawing.reads, "a walk read inside the underlay at #{where}"
  end

  def copy_mark
    { STORE.dictionary => { STORE.key => JSON.generate(underlay_record) } }
  end

  def underlay_record
    { "schema_version" => 1, "id" => "und_Ab12Cd34Ef56", "kind" => "plan", "file_name" => "first-floor.dxf",
      "source_sha256" => "0" * 64, "fit" => nil, "tag_persistent_id" => nil }
  end

  # Anything a drawing can hold: Edges, a Face, a Group, and a Zone record someone drew in, none of it read.
  def drawing_contents
    edges = Array.new(4) do |index|
      Sketchup::Edge.new(9100 + index, Geom::Point3d.new(index, 0, 0), Geom::Point3d.new(index, 1, 0))
    end
    edges + [floor_face(9200, rectangle(20, 20, 2, 2)),
             Sketchup::Group.new(9300, Sketchup::Entities.new([Sketchup::Face.new(9301)])),
             zone_group(9400, "U", [Sketchup::Face.new(9401)])]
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
end
