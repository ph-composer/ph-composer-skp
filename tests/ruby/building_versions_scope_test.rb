# frozen_string_literal: true

require_relative "../test_helper"

# Core BuildingVersions index and Scope resolution (context/CONTRACTS.md, "Record homes and scopes").
class BuildingVersionsScopeTest < PhComposerTestCase
  BV = PhComposer::BuildingVersions
  Scope = PhComposer::Scope

  def setup
    super
    @model = Sketchup::Model.new
  end

  def test_index_walks_plain_groups_and_stops_at_version_zone_and_claiming_groups
    wrapper = group(10, "Wrapper")
    wrapper.locked = true
    v1_group = group(20, "Building 1", version_record("bvr_111111111111", "Option A"))
    bogus_inside_v1 = group(21, "Nested", version_record("bvr_999999999999", "Ignored"))
    v1_group.entities << bogus_inside_v1
    wrapper.entities << v1_group

    comp_wrapper = group(30, "Hidden Wrapper")
    comp_wrapper.hidden = true
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "Building Comp")
    comp_version = Sketchup::ComponentInstance.new(32, comp_def,
                                                   version_dictionaries("bvr_222222222222", "As Component"))
    comp_wrapper.entities << comp_version

    zone_group = group(40, "Loose Zone", { PhComposer::Zones::ZONE_DICTIONARY => { "record" => '{"id":"zon_1"}' } })
    zone_group.entities << group(41, "Nested Inside Zone", version_record("bvr_888888888888", "Ignored"))

    claiming_group = group(50, "Claimed",
                           { PhComposer::Spaces::SPACE_STORE.dictionary => { "record" => '{"id":"spc_1"}' } })
    claiming_group.entities << group(51, "Nested Inside Claim", version_record("bvr_777777777777", "Ignored"))

    @model.entities << wrapper << comp_wrapper << zone_group << claiming_group

    entries = BV.index(@model)

    assert_equal %w[bvr_111111111111 bvr_222222222222], entries.map(&:id)
    assert_equal [[10, 20], [30, 32]], entries.map(&:path)
    assert_equal [true, false], entries.map(&:group?)
    assert_equal [false, true], entries.map(&:component?)
    assert_equal [true, false], entries.map(&:locked_above)
    assert_equal [false, true], entries.map(&:hidden)
    refute PhComposer::Records::EntityStore.claimed?([v1_group])
  end

  def test_index_marks_unreadable_group_version_record_and_reads_valid_component_record
    bad_group = group(60, "Corrupt", { BV::VERSION_DICTIONARY => { "record" => "{not json" } })
    wrong_schema = group(61, "Wrong schema", version_record("bvr_333333333333", "Old", :schema_version => 9))
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "Comp")
    bad_comp = Sketchup::ComponentInstance.new(63, comp_def,
                                               { BV::VERSION_DICTIONARY => { "record" => "{not json" } })
    @model.entities << bad_group << wrong_schema << bad_comp

    entries = BV.index(@model)

    assert_equal %w[unreadable unreadable component], entries.map(&:state)
    assert entries[0].unreadable?
    assert entries[1].unreadable?
    assert entries[2].component?
    assert_nil entries[2].id
  end

  def test_unversioned_model_uses_root_scope_without_walking_entities
    @model.entities << group(70, "Box")
    before = @model.entities.each_count

    scope = Scope.active(@model)

    assert_equal before, @model.entities.each_count
    assert_equal :root, scope.state
    refute scope.versioned?
    assert scope.writable?
    assert_same @model.entities, scope.building_roots.first.entities
    assert_equal [], scope.building_roots.first.path
    assert_same @model, scope.read_holder_for(PhComposer::Zones::Options::SEGMENTS)
    assert_same @model, Scope.file(@model).read_holder_for(PhComposer::Zones::Options::SEGMENTS)
  end

  def test_active_named_version_file_outside_for_path_and_for_entity_scopes
    wrapper = group(100, "Wrapper")
    v1_group = group(101, "Existing", version_record("bvr_111111111111", "Existing", :existing => true))
    v1_child = group(102, "Zone 1")
    v1_group.entities << v1_child
    wrapper.entities << v1_group

    v2_group = group(201, "Retrofit", version_record("bvr_222222222222", "Retrofit"))
    v2_group.hidden = true
    v2_group.locked = true
    v2_child = group(202, "Zone 1")
    v2_group.entities << v2_child
    root_loose = group(301, "Loose Zone")

    @model.entities << wrapper << v2_group << root_loose
    write_model_state("bvr_111111111111", %w[bvr_111111111111 bvr_222222222222])

    active = Scope.active(@model)
    assert active.versioned?
    assert_equal :active, active.kind
    assert_equal :group, active.state
    assert_equal "bvr_111111111111", active.version_id
    assert_equal "Existing", active.version_name
    assert_same v1_group, active.group
    assert_equal [100, 101], active.building_roots.first.path
    assert_same v1_group.entities, active.building_roots.first.entities

    named = Scope.version(@model, "bvr_222222222222")
    assert_equal :version, named.kind
    assert_equal :group, named.state
    assert_same v2_group, named.group
    assert named.building_roots.first.locked, "Building Group's native lock applies unless waived for file-wide edits"
    refute named.allowing_version_lock.building_roots.first.locked

    path_scope = Scope.for_path(@model, [201, 202])
    assert_equal v2_group, path_scope.group
    assert_equal v2_group, Scope.for_entity(@model, v2_child).group
    assert_equal :outside, Scope.for_path(@model, [301]).state
    assert_equal :outside, Scope.for_entity(@model, root_loose).state
    assert_empty Scope.for_path(@model, [301]).building_roots

    assert_equal :file, Scope.file(@model).kind
    assert_same @model.entities, Scope.file(@model).building_roots.first.entities
  end

  def test_scope_equality_and_missing_version
    v1 = group(101, "Existing", version_record("bvr_111111111111", "Existing"))
    v2 = group(201, "Retrofit", version_record("bvr_222222222222", "Retrofit"))
    v2.entities << group(202, "Zone 1")
    @model.entities << v1 << v2
    write_model_state("bvr_111111111111", %w[bvr_111111111111 bvr_222222222222])

    active = Scope.active(@model)
    named = Scope.version(@model, "bvr_222222222222")
    assert named.same_version?(Scope.for_path(@model, [201, 202]))
    refute active.same_version?(named)
    assert Scope.path_resolver(@model).call([201, 202]).same_version?(named)
    missing_error = assert_raises(PhComposer::CodedError) { Scope.version(@model, "bvr_missing00000") }
    assert_equal "target.not_found", missing_error.code
  end

  def test_duplicate_version_ids_refuse_as_ambiguous
    v1a = group(110, "A", version_record("bvr_111111111111", "A"))
    v1b = group(111, "B", version_record("bvr_111111111111", "B"))
    @model.entities << v1a << v1b
    write_model_state("bvr_111111111111", %w[bvr_111111111111])

    assert_equal :ambiguous, Scope.active(@model).state
    error = assert_raises(PhComposer::CodedError) { Scope.version(@model, "bvr_111111111111") }
    assert_equal "target.ambiguous", error.code
  end

  def test_component_unreadable_missing_and_file_scopes_enforce_holder_rules
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "Comp")
    comp = Sketchup::ComponentInstance.new(121, comp_def, version_dictionaries("bvr_111111111111", "Comp"))
    bad = group(122, "Bad", { BV::VERSION_DICTIONARY => { "record" => "{bad" } })
    @model.entities << comp << bad

    version_kind = PhComposer::Zones::Options::SEGMENTS
    model_kind = PhComposer::Assemblies::Assembly::Schema::KIND

    write_model_state("bvr_111111111111", %w[bvr_111111111111])
    comp_scope = Scope.active(@model)
    assert_equal :component, comp_scope.state
    refute comp_scope.writable?
    assert_same comp, comp_scope.read_holder_for(version_kind)
    assert_same @model, comp_scope.read_holder_for(model_kind)
    comp_error = assert_raises(PhComposer::CodedError) { comp_scope.write_holder_for(version_kind) }
    assert_equal "target.wrong_kind", comp_error.code
    assert_match(/Nothing was written\.\z/, comp_error.message)

    write_model_state(nil, %w[bvr_111111111111])
    missing_scope = Scope.active(@model)
    assert_equal :missing, missing_scope.state
    assert_nil missing_scope.read_holder_for(version_kind)
    assert_empty missing_scope.building_roots
    missing_error = assert_raises(PhComposer::CodedError) { missing_scope.write_holder_for(version_kind) }
    assert_equal "target.not_found", missing_error.code

    unreadable_scope = Scope.for_entry(@model, BV.index(@model).last)
    assert_equal :unreadable, unreadable_scope.state
    assert_nil unreadable_scope.read_holder_for(version_kind)
    unreadable_error = assert_raises(PhComposer::CodedError) { unreadable_scope.write_holder_for(version_kind) }
    assert_equal "record.unreadable", unreadable_error.code

    file_scope = Scope.file(@model)
    assert_raises(PhComposer::InternalError) { file_scope.read_holder_for(version_kind) }
    assert_raises(PhComposer::InternalError) { file_scope.write_holder_for(version_kind) }
    assert_same @model, file_scope.read_holder_for(model_kind)
    assert_same @model, file_scope.write_holder_for(model_kind)
  end

  def test_non_string_version_mark_classifies_unreadable_without_breaking_healthy_versions
    v1 = group(201, "A", version_record("bvr_111111111111", "A"))
    non_string = group(202, "IntMark", { BV::VERSION_DICTIONARY => { "record" => 42 } })
    @model.entities << v1 << non_string
    write_model_state("bvr_111111111111", %w[bvr_111111111111])

    entries = BV.index(@model)
    assert_equal %w[group unreadable], entries.map(&:state)
    assert_equal "bvr_111111111111", Scope.active(@model).version_id
  end

  def test_active_scope_with_nil_active_id_and_snapshot_reads_avoid_extra_entity_walks
    v1 = group(203, "A", version_record("bvr_111111111111", "A"))
    @model.entities << v1
    write_model_state(nil, %w[bvr_111111111111])

    before = @model.entities.each_count
    missing = Scope.active(@model)
    assert_equal :missing, missing.state
    assert_equal before, @model.entities.each_count

    write_model_state("bvr_111111111111", %w[bvr_111111111111])
    PhComposer::SnapshotReads.shared do |reads|
      first = reads.active_scope(@model)
      after_first = @model.entities.each_count
      second = reads.active_scope(@model)
      assert_same first, second
      assert_equal after_first, @model.entities.each_count
    end
  end

  def test_component_version_preserves_version_dictionaries_in_geometry_snapshot
    seg_kind = PhComposer::Zones::Options::SEGMENTS
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "Comp")
    comp = Sketchup::ComponentInstance.new(204, comp_def, version_dictionaries("bvr_111111111111", "Comp").merge(
      seg_kind.store.dictionary => {
        "bsg_111111111111" => JSON.generate("id" => "bsg_111111111111", "schema_version" => 1,
                                            "name" => "Tower", "colour" => "#112233",
                                            "export_identifier" => "bseg_1111111111111111")
      }
    ))
    @model.entities << comp
    write_model_state("bvr_111111111111", %w[bvr_111111111111])

    snapshot = PhComposer::Export::GeometrySnapshot.capture(Scope.active(@model), :revision => 1)
    assert_equal ["bsg_111111111111"], snapshot.version_dictionaries.fetch(seg_kind.store.dictionary).keys
    assert_empty snapshot.model_dictionaries.fetch(seg_kind.store.dictionary, {})
  end

  def test_handler_request_with_changed_scope_derives_matching_engine
    v1 = group(205, "A", version_record("bvr_111111111111", "A"))
    v2 = group(206, "B", version_record("bvr_222222222222", "B"))
    @model.entities << v1 << v2
    write_model_state("bvr_111111111111", %w[bvr_111111111111 bvr_222222222222])
    v2_scope = Scope.version(@model, "bvr_222222222222")
    c2 = PhComposer::Records::ChangeSet.new
    b_eng = PhComposer::Records::Engine.new(v2_scope, PhComposer::Registry.current.catalog)
    seg_id = b_eng.propose_create(PhComposer::Zones::Options::SEGMENT_KIND, c2,
                                  :values => { "name" => "B Seg", "colour" => "#112233",
                                               "export_identifier" => "bseg_2222222222222222" })
    b_eng.apply(c2)

    session = PhComposer::Sessions.for(@model)
    req_a = PhComposer::HandlerRequest.for(session, :owner => "ph_composer.zones", :name => "probe.op")
    assert_empty req_a.engine.ids(PhComposer::Zones::Options::SEGMENT_KIND)

    req_b = req_a.with(:scope => v2_scope)
    assert_equal v2_scope, req_b.engine.scope
    assert_equal [seg_id], req_b.engine.ids(PhComposer::Zones::Options::SEGMENT_KIND)
  end

  def test_malformed_model_version_state_does_not_abort_menus_or_model_reads
    @model.set_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY, 42)

    scope = Scope.active(@model)
    assert_equal :unreadable, scope.state
    assert scope.versioned?

    session = PhComposer::Sessions.for(@model)
    static_groups = PhComposer::Commands.feature_groups(session, false) { |item| item.extensions_menu }
    refute_empty static_groups
    refute_nil PhComposer::Commands.feature_groups(session, true)

    context = PhComposer::API.connect(:session_id => session.id)
    colour_state = PhComposer::API.query(:context => context, :name => "ph_composer.colour_by.state", :params => {})
    assert_equal "completed", colour_state.fetch("status")

    write_refusal = PhComposer::API.invoke(
      :context => context, :name => "ph_composer.mechanical.ventilators.create",
      :params => { "values" => { "name" => "ERV" } },
      :request => { "sequence" => 1, "expected_revision" => session.revision }
    )
    assert_equal "refused", write_refusal.fetch("status")
    assert_equal "record.unreadable", write_refusal.fetch("code")
  end

  private

  def group(pid, name, dictionaries = {})
    Sketchup::Group.new(pid, Sketchup::Entities.new, dictionaries, :name => name)
  end

  def version_dictionaries(id, name, schema_version: 1, existing: false)
    {
      BV::VERSION_DICTIONARY => {
        "record" => JSON.generate("id" => id, "schema_version" => schema_version, "name" => name,
                                  "existing" => existing, "locked" => false, "copied_from_id" => nil)
      }
    }
  end

  def version_record(id, name, schema_version: 1, existing: false)
    version_dictionaries(id, name, :schema_version => schema_version, :existing => existing)
  end

  def write_model_state(active_id, order)
    @model.set_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY,
                         JSON.generate("schema_version" => 1, "active_id" => active_id, "order" => order))
  end
end
