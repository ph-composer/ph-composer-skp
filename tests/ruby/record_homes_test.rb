# frozen_string_literal: true

require_relative "../test_helper"

# RecordKind and ReferenceTarget homes, :model -> :version refusal, and per-version storage isolation
# (context/CONTRACTS.md, "Record homes and scopes").
class RecordHomesTest < PhComposerTestCase
  BV = PhComposer::BuildingVersions
  R = PhComposer::Records
  Scope = PhComposer::Scope

  VERSION_HOME_KINDS = [
    PhComposer::Zones::Options::SEGMENT_KIND,
    PhComposer::Zones::Options::LEVEL_KIND,
    PhComposer::Zones::Options::SETTINGS_KIND,
    PhComposer::Zones::Faces::AttachedZone::KIND_ID,
    PhComposer::Programs::DWELLING_KIND,
    PhComposer::Mechanical::VENTILATOR_KIND,
    PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND,
    PhComposer::Mechanical::HOT_WATER_HEATER_KIND,
    PhComposer::Mechanical::HOT_WATER_TANK_KIND,
    PhComposer::Mechanical::HP_OUTDOOR_UNIT_KIND,
    PhComposer::Mechanical::HP_INDOOR_UNIT_KIND,
    PhComposer::Mechanical::ELECTRIC_HEATER_KIND,
    PhComposer::Mechanical::FAN_KIND,
    PhComposer::Mechanical::PUMP_KIND
  ].freeze

  def setup
    super
    @model = Sketchup::Model.new
  end

  def test_shipped_record_kinds_publish_expected_homes_in_discover_and_describe
    discovered = PhComposer::API.discover.fetch("record_kinds").to_h { |row| [row.fetch("id"), row.fetch("home")] }

    VERSION_HOME_KINDS.each do |kind_id|
      assert_equal "version", discovered.fetch(kind_id), kind_id
      assert_equal "version", PhComposer::API.describe(:name => kind_id).fetch("home"), kind_id
    end
    assert_equal "model", discovered.fetch(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND)
    assert_equal "model", discovered.fetch(PhComposer::Mechanical::HP_INDOOR_EQUIPMENT_KIND)
    assert_equal "model", discovered.fetch(PhComposer::Assemblies::ASSEMBLY_KIND)
    assert_equal "model", discovered.fetch(PhComposer::Programs::PROGRAM_KIND)
  end

  def test_registration_refuses_model_kind_or_target_referencing_version_kind
    bad_kind = R::RecordKind.new(
      :id => "test.bad.model_ref", :label => "Bad", :schema_version => 1, :id_prefix => "tbm",
      :home => :model,
      :fields => [R::Reference.new(:key => "segment_id", :target_kind => PhComposer::Zones::Options::SEGMENT_KIND,
                                   :cardinality => "one", :required => true)]
    )
    feature = Module.new do
      define_singleton_method(:install) do |registry|
        scope = registry.feature("test.bad", :contract_version => 1, :requires => ["ph_composer.zones"])
        scope.record_kind(bad_kind)
      end
    end

    error = assert_raises(PhComposer::RegistrationError) { PhComposer::Registry.install([feature]) }
    assert_equal "registration.schema_invalid", error.diagnostics.first.code

    bad_target = R::ReferenceTarget.new(
      :id => "test.bad_target.ref", :label => "Bad target", :schema_version => 1, :home => :model,
      :values => { "type" => "object", "properties" => { "segment_id" => { "type" => "string" } } },
      :references => [R::Reference.new(:key => "segment_id", :target_kind => PhComposer::Zones::Options::SEGMENT_KIND,
                                       :cardinality => "one")],
      :records => ->(_model) { [] }, :validate => ->(_record) { [] }
    )
    target_feature = Module.new do
      define_singleton_method(:install) do |registry|
        scope = registry.feature("test.bad_target", :contract_version => 1, :requires => ["ph_composer.zones"])
        scope.reference_target(bad_target)
      end
    end

    target_error = assert_raises(PhComposer::RegistrationError) { PhComposer::Registry.install([target_feature]) }
    assert_equal "registration.schema_invalid", target_error.diagnostics.first.code
  end

  def test_runtime_refuses_model_record_extension_referencing_version_record
    setup_two_versions
    seg_id, item_id = seed_cross_reference_fixture
    engine = R::Engine.new(Scope.active(@model), PhComposer::Registry.current.catalog)

    refusal = assert_raises(PhComposer::CodedError) do
      engine.propose_metadata_update("test.cross.item", item_id, R::ChangeSet.new,
                                     "reference" => { "kind" => "test.cross.item", "id" => item_id },
                                     "extension_payloads" => { "test.cross.ref" => { "segment_id" => seg_id } },
                                     "expected_metadata" => { "user_data" => {}, "extension_data" => {} })
    end
    assert_equal "reference.invalid", refusal.code

    batch = R::ChangeSet.new
    engine.propose_metadata_update("test.cross.item", item_id, batch,
                                   "reference" => { "kind" => "test.cross.item", "id" => item_id },
                                   "user_data" => { "note" => "ok" },
                                   "expected_metadata" => { "user_data" => {}, "extension_data" => {} })
    restage_refusal = assert_raises(PhComposer::CodedError) do
      engine.propose_metadata_update("test.cross.item", item_id, batch,
                                     "reference" => { "kind" => "test.cross.item", "id" => item_id },
                                     "extension_payloads" => { "test.cross.ref" => { "segment_id" => seg_id } },
                                     "expected_metadata" => { "user_data" => { "note" => "ok" },
                                                              "extension_data" => {} })
    end
    assert_equal "reference.invalid", restage_refusal.code
  end

  def test_runtime_refuses_model_metadata_extension_referencing_version_record
    v1_group = setup_two_versions.first
    seg_id, = seed_cross_reference_fixture
    session = PhComposer::Sessions.for(@model)
    context = PhComposer::API.connect(:session_id => session.id)

    outcome = PhComposer::API.invoke(
      :context => context, :name => PhComposer::ModelMetadata::UPDATE_METADATA,
      :params => { "extension_payloads" => { "test.cross.ref" => { "segment_id" => seg_id } },
                   "expected_metadata" => { "user_data" => {}, "extension_data" => {} } },
      :request => { "sequence" => 1, "expected_revision" => session.revision }
    )

    assert_equal "refused", outcome.fetch("status")
    assert_equal "reference.invalid", outcome.fetch("code")
    assert v1_group.attribute_dictionary(PhComposer::Zones::Options::SEGMENTS.store.dictionary)
  end

  def test_legacy_unscoped_reference_target_receives_model
    received = []
    @model.entities << Sketchup::Group.new(77, Sketchup::Entities.new)
    target = R::ReferenceTarget.new(
      :id => "outside.legacy.object", :label => "Legacy object",
      :occurrence => { "type" => "object", "properties" => { "path" => { "type" => "array" } } },
      :records => lambda do |model|
        received << [:records, model.class]
        [R::ReferenceEntry.new(
          :kind => "outside.legacy.object", :key => [77],
          :record => { "id" => "leg_77", "count" => model.entities.to_a.length }
        )]
      end,
      :locate_index => ->(model) { received << [:locate_index, model.class] and model.entities.to_a.length },
      :locate => lambda do |model, reference, mutable:, index:|
        received << [:locate, model.class, mutable, index]
        R::LocatedEntity.new(:kind => "outside.legacy.object", :reference => reference,
                             :entity => model.entities.to_a.first, :entities => model.entities,
                             :transform => Geom::Transformation.new, :parent_path => [])
      end,
      :validate => ->(_record) { [] }
    )
    feature = Module.new do
      define_singleton_method(:install) do |reg|
        reg.feature("outside.legacy", :contract_version => 1).reference_target(target)
      end
    end
    PhComposer::Registry.install([feature])

    installed = PhComposer::Registry.current.catalog.reference_target("outside.legacy.object")
    refute installed.scoped
    [Scope.active(@model), @model].each do |arg|
      assert_equal 1, installed.entries(arg).length
      idx = installed.locate_index(arg)
      assert_equal 77, installed.locate(arg, { "path" => [77] }, :mutable => false, :index => idx).entity.persistent_id
    end
    assert_equal [[:records, Sketchup::Model], [:locate_index, Sketchup::Model], [:locate, Sketchup::Model, false, 1],
                  [:records, Sketchup::Model], [:locate_index, Sketchup::Model], [:locate, Sketchup::Model, false, 1]],
                 received
  end

  def test_registration_refuses_scoped_model_home_reference_target
    bad_scoped = R::ReferenceTarget.new(
      :id => "outside.bad_scoped.object", :label => "Bad scoped model target", :home => :model, :scoped => true,
      :records => ->(_arg) { [] }, :validate => ->(_record) { [] }
    )
    bad_feature = Module.new do
      define_singleton_method(:install) do |registry|
        registry.feature("outside.bad_scoped", :contract_version => 1).reference_target(bad_scoped)
      end
    end
    error = assert_raises(PhComposer::RegistrationError) { PhComposer::Registry.install([bad_feature]) }
    assert_equal "registration.schema_invalid", error.diagnostics.first.code
  end

  def test_version_kinds_live_on_building_group_while_equipment_models_stay_on_model
    v1_group, v2_group = setup_two_versions
    catalog = PhComposer::Registry.current.catalog
    v1_engine = R::Engine.new(Scope.active(@model), catalog)
    v2_engine = R::Engine.new(Scope.version(@model, "bvr_222222222222"), catalog)

    changes = R::ChangeSet.new
    vnt_id = v1_engine.propose_create(PhComposer::Mechanical::VENTILATOR_KIND, changes,
                                      :values => PhComposer::Mechanical::Ventilators.defaults("name" => "ERV 1"))
    hpo_id = v1_engine.propose_create(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND, changes,
                                      :values => PhComposer::Mechanical::HeatPumps::OutdoorEquipment.defaults(
                                        "name" => "HP Outdoor Model"
                                      ))
    hou_id = v1_engine.propose_create(PhComposer::Mechanical::HP_OUTDOOR_UNIT_KIND, changes,
                                      :values => PhComposer::Mechanical::HeatPumps::OutdoorUnits.defaults(
                                        "name" => "HP Unit 1", "outdoor_equipment_id" => hpo_id
                                      ))
    v1_engine.apply(changes)

    assert_equal [vnt_id], v1_engine.ids(PhComposer::Mechanical::VENTILATOR_KIND)
    assert_empty v2_engine.ids(PhComposer::Mechanical::VENTILATOR_KIND)
    assert_nil @model.attribute_dictionary(PhComposer::Mechanical::Ventilators::KIND.store.dictionary)
    assert v1_group.attribute_dictionary(PhComposer::Mechanical::Ventilators::KIND.store.dictionary)
    assert_nil v2_group.attribute_dictionary(PhComposer::Mechanical::Ventilators::KIND.store.dictionary)

    assert_equal [hpo_id], v1_engine.ids(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND)
    assert_equal [hpo_id], v2_engine.ids(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND)
    assert_equal [hou_id], v1_engine.ids(PhComposer::Mechanical::HP_OUTDOOR_UNIT_KIND)
    assert_empty v2_engine.ids(PhComposer::Mechanical::HP_OUTDOOR_UNIT_KIND)

    # Identical record ids can exist independently in v1 and v2.
    same_id_record = v1_engine.find(PhComposer::Mechanical::VENTILATOR_KIND, vnt_id)
    PhComposer::Mechanical::Ventilators::KIND.store.write(v2_group, same_id_record.merge("name" => "ERV in v2"))
    assert_equal "ERV 1", v1_engine.find(PhComposer::Mechanical::VENTILATOR_KIND, vnt_id).fetch("name")
    assert_equal "ERV in v2", v2_engine.find(PhComposer::Mechanical::VENTILATOR_KIND, vnt_id).fetch("name")
  end

  def test_incoming_references_scans_all_versions_for_model_targets_and_one_version_for_version_targets
    _v1_group, v2_group = setup_two_versions
    catalog = PhComposer::Registry.current.catalog
    v1_engine = R::Engine.new(Scope.active(@model), catalog)
    v2_engine = R::Engine.new(Scope.version(@model, "bvr_222222222222"), catalog)

    # Shared Model equipment used ONLY in inactive v2 blocks deletion from v1 and names v2.
    c1 = R::ChangeSet.new
    hpo_id = v1_engine.propose_create(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND, c1,
                                      :values => PhComposer::Mechanical::HeatPumps::OutdoorEquipment.defaults(
                                        "name" => "Shared ODU"
                                      ))
    v1_engine.apply(c1)

    c2 = R::ChangeSet.new
    v2_engine.propose_create(PhComposer::Mechanical::HP_OUTDOOR_UNIT_KIND, c2,
                             :values => PhComposer::Mechanical::HeatPumps::OutdoorUnits.defaults(
                               "name" => "V2 Unit", "outdoor_equipment_id" => hpo_id
                             ))
    v2_engine.apply(c2)

    error = assert_raises(PhComposer::CodedError) do
      v1_engine.propose_delete(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND, hpo_id, R::ChangeSet.new)
    end
    assert_equal "reference.in_use", error.code
    assert_match(/Option B/, error.message)
    assert_equal "bvr_222222222222", error.detail.fetch("version_id")

    # A :version System with identical id in v1 and v2: referenced in v2 only -> deleting in v1 succeeds.
    c3 = R::ChangeSet.new
    hws_id = v1_engine.propose_create(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND, c3,
                                      :values => PhComposer::Mechanical::HotWater::Systems.defaults("name" => "DHW"))
    v1_engine.apply(c3)

    hws_record = v1_engine.find(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND, hws_id)
    PhComposer::Mechanical::HotWater::Systems::KIND.store.write(v2_group, hws_record)
    c4 = R::ChangeSet.new
    v2_engine.propose_create(PhComposer::Mechanical::HOT_WATER_HEATER_KIND, c4,
                             :values => PhComposer::Mechanical::HotWater::Heaters.defaults(
                               "name" => "Heater", "hot_water_system_id" => hws_id
                             ))
    v2_engine.apply(c4)

    delete_v1 = R::ChangeSet.new
    v1_engine.propose_delete(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND, hws_id, delete_v1)
    v1_engine.apply(delete_v1)
    assert_empty v1_engine.ids(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND)
    assert_equal [hws_id], v2_engine.ids(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND)
  end

  def test_version_to_version_reference_only_in_other_version_is_refused
    _v1_group, v2_group = setup_two_versions
    seed_cross_reference_fixture
    catalog = PhComposer::Registry.current.catalog
    v1_engine = R::Engine.new(Scope.active(@model), catalog)
    v2_engine = R::Engine.new(Scope.version(@model, "bvr_222222222222"), catalog)

    c_sys = R::ChangeSet.new
    b_only_sys = v2_engine.propose_create(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND, c_sys,
                                          :values => PhComposer::Mechanical::HotWater::Systems.defaults("name" => "B"))
    b_only_seg = v2_engine.propose_create(PhComposer::Zones::Options::SEGMENT_KIND, c_sys,
                                          :values => { "name" => "Seg B", "colour" => "#445566",
                                                       "export_identifier" => "bseg_2222222222222222" })
    v2_engine.apply(c_sys)

    core_refusal = assert_raises(PhComposer::CodedError) do
      v1_engine.propose_create(PhComposer::Mechanical::HOT_WATER_HEATER_KIND, R::ChangeSet.new,
                               :values => PhComposer::Mechanical::HotWater::Heaters.defaults(
                                 "name" => "A Heater", "hot_water_system_id" => b_only_sys
                               ))
    end
    assert_equal "reference.invalid", core_refusal.code
    assert_empty v1_engine.ids(PhComposer::Mechanical::HOT_WATER_HEATER_KIND)
    assert_nil v2_group.attribute_dictionary(PhComposer::Mechanical::HotWater::Heaters::KIND.store.dictionary)

    c_vnt = R::ChangeSet.new
    vnt_id = v1_engine.propose_create(PhComposer::Mechanical::VENTILATOR_KIND, c_vnt,
                                      :values => PhComposer::Mechanical::Ventilators.defaults("name" => "ERV"))
    v1_engine.apply(c_vnt)

    ext_refusal = assert_raises(PhComposer::CodedError) do
      v1_engine.propose_metadata_update(PhComposer::Mechanical::VENTILATOR_KIND, vnt_id, R::ChangeSet.new,
                                        "reference" => { "kind" => PhComposer::Mechanical::VENTILATOR_KIND,
                                                         "id" => vnt_id },
                                        "extension_payloads" => { "test.cross.ref" => { "segment_id" => b_only_seg } },
                                        "expected_metadata" => { "user_data" => {}, "extension_data" => {} })
    end
    assert_equal "reference.invalid", ext_refusal.code
    assert_equal({}, v1_engine.find(PhComposer::Mechanical::VENTILATOR_KIND, vnt_id).fetch("extension_data", {}))
  end

  def test_damaged_version_mark_does_not_hide_surviving_references_from_model_deletion
    _v1_group, v2_group = setup_two_versions
    catalog = PhComposer::Registry.current.catalog
    v1_engine = R::Engine.new(Scope.active(@model), catalog)
    v2_engine = R::Engine.new(Scope.version(@model, "bvr_222222222222"), catalog)

    c1 = R::ChangeSet.new
    hpo_id = v1_engine.propose_create(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND, c1,
                                      :values => PhComposer::Mechanical::HeatPumps::OutdoorEquipment.defaults(
                                        "name" => "Shared ODU"
                                      ))
    v1_engine.apply(c1)

    c2 = R::ChangeSet.new
    v2_engine.propose_create(PhComposer::Mechanical::HP_OUTDOOR_UNIT_KIND, c2,
                             :values => PhComposer::Mechanical::HeatPumps::OutdoorUnits.defaults(
                               "name" => "B Unit", "outdoor_equipment_id" => hpo_id
                             ))
    v2_engine.apply(c2)

    [42, "{bad-json"].each do |bad_mark|
      v2_group.set_attribute(BV::VERSION_DICTIONARY, BV::VERSION_STORE.key, bad_mark)
      error = assert_raises(PhComposer::CodedError) do
        v1_engine.propose_delete(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND, hpo_id, R::ChangeSet.new)
      end
      assert_equal "reference.in_use", error.code
    end
    assert_equal [hpo_id], v1_engine.ids(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND)
  end

  def test_model_deletion_checks_root_faces_after_last_version_exploded_and_projects_retargets_once
    v1_group, v2_group = setup_two_versions
    model_engine = R::Engine.new(Scope.file(@model), PhComposer::Registry.current.catalog)
    asm_id, rep_id = create_two_assemblies(model_engine)

    face_record = { "id" => "fac_111111111111", "schema_version" => 1, "face_type" => "Wall",
                    "boundary_condition" => "Outdoors", "assembly_id" => asm_id }
    v1_group.entities << build_zone_with_face(300, 301, face_record)
    v2_group.entities << build_zone_with_face(310, 311, face_record.merge("id" => "fac_222222222222",
                                                                          "assembly_id" => rep_id))

    refusal = assert_raises(PhComposer::CodedError) do
      model_engine.propose_delete(PhComposer::Assemblies::ASSEMBLY_KIND, asm_id, R::ChangeSet.new)
    end
    assert_equal "reference.in_use", refusal.code

    projected_b = assert_raises(PhComposer::CodedError) do
      model_engine.propose_delete(
        PhComposer::Assemblies::ASSEMBLY_KIND, rep_id, R::ChangeSet.new,
        :reference_plan => R::ReferencePlan.new(:entries => [R::ReferenceEntry.new(
          :kind => PhComposer::Zones::Faces::REFERENCE_KIND, :key => [v2_group.persistent_id, 310, 311],
          :record => face_record.merge("id" => "fac_222222222222", "assembly_id" => rep_id,
                                       "user_data" => { "note" => ["kept"] })
        )])
      )
    end
    assert_equal "reference.in_use", projected_b.code
    assert_match(/Option B/, projected_b.message)
    assert_equal "bvr_222222222222", projected_b.detail.fetch("version_id")

    plan = R::ReferencePlan.new(:entries => [R::ReferenceEntry.new(
      :kind => PhComposer::Zones::Faces::REFERENCE_KIND, :key => [v1_group.persistent_id, 300, 301],
      :record => face_record.merge("assembly_id" => rep_id)
    )])
    delete_with_retarget = R::ChangeSet.new
    model_engine.propose_delete(PhComposer::Assemblies::ASSEMBLY_KIND, asm_id, delete_with_retarget,
                                :reference_plan => plan)
    model_engine.apply(delete_with_retarget)
    refute_includes model_engine.ids(PhComposer::Assemblies::ASSEMBLY_KIND), asm_id

    @model.entities.erase_entities(v1_group, v2_group)
    @model.entities << build_zone_with_face(400, 401, face_record.merge("assembly_id" => rep_id))

    exploded_refusal = assert_raises(PhComposer::CodedError) do
      model_engine.propose_delete(PhComposer::Assemblies::ASSEMBLY_KIND, rep_id, R::ChangeSet.new)
    end
    assert_equal "reference.in_use", exploded_refusal.code
  end

  def test_unreadable_model_version_state_preserves_root_reference_deletion_guard
    catalog = PhComposer::Registry.current.catalog
    engine = R::Engine.new(Scope.active(@model), catalog)
    c1 = R::ChangeSet.new
    hpo_id = engine.propose_create(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND, c1,
                                   :values => PhComposer::Mechanical::HeatPumps::OutdoorEquipment.defaults(
                                     "name" => "Root ODU Model"
                                   ))
    engine.apply(c1)
    c2 = R::ChangeSet.new
    engine.propose_create(PhComposer::Mechanical::HP_OUTDOOR_UNIT_KIND, c2,
                          :values => PhComposer::Mechanical::HeatPumps::OutdoorUnits.defaults(
                            "name" => "Root ODU", "outdoor_equipment_id" => hpo_id
                          ))
    engine.apply(c2)

    bad_states = [42, "{bad", '{"schema_version":1}', '{"schema_version":1,"active_id":"!","order":[]}']
    bad_states.each_with_index do |bad, idx|
      @model.set_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY, bad)
      session = PhComposer::Sessions.for(@model)
      context = PhComposer::API.connect(:session_id => session.id)
      outcome = PhComposer::API.invoke(
        :context => context, :name => "ph_composer.mechanical.heat_pumps.outdoor_equipment.delete",
        :params => { "id" => hpo_id },
        :request => { "sequence" => idx + 1, "expected_revision" => session.revision }
      )
      assert_equal "refused", outcome.fetch("status")
      assert_equal "reference.in_use", outcome.fetch("code")
    end
    assert_equal [hpo_id], R::Engine.new(Scope.file(@model), catalog)
                                    .ids(PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND)
  end

  def test_version_action_on_component_version_refuses_with_declared_code
    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "Comp")
    atz_record = { "id" => "atz_Ab12Cd34Ef56", "schema_version" => 1, "name" => "Garage",
                   "kind" => "garage", "temperature_reduction_factor" => 0.5 }
    comp = Sketchup::ComponentInstance.new(501, comp_def, {
      BV::VERSION_DICTIONARY => {
        "record" => JSON.generate("id" => "bvr_111111111111", "schema_version" => 1, "name" => "Comp",
                                  "existing" => false, "locked" => false, "copied_from_id" => nil)
      },
      PhComposer::Zones::Faces::AttachedZone::STORE.dictionary => {
        "atz_Ab12Cd34Ef56" => JSON.generate(atz_record)
      }
    })
    @model.entities << comp
    @model.set_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY,
                         JSON.generate("schema_version" => 1, "active_id" => "bvr_111111111111",
                                       "order" => %w[bvr_111111111111]))

    session = PhComposer::Sessions.for(@model)
    context = PhComposer::API.connect(:session_id => session.id)
    outcome = PhComposer::API.invoke(
      :context => context, :name => "ph_composer.mechanical.ventilators.create",
      :params => { "values" => { "name" => "ERV" } },
      :request => { "sequence" => 1, "expected_revision" => session.revision }
    )
    assert_equal "refused", outcome.fetch("status")
    assert_equal "target.wrong_kind", outcome.fetch("code")

    described = PhComposer::API.describe(:name => "ph_composer.mechanical.ventilators.create")
    assert_equal "Creates one version-owned definition.", described.fetch("side_effects")
    assert_includes described.fetch("refuses").map { |row| row.fetch("code") }, "target.wrong_kind"

    save_refusal = PhComposer::API.invoke(
      :context => context, :name => "ph_composer.zones.faces.attached_zone.save",
      :params => { "values" => { "name" => "Garage", "kind" => "garage", "temperature_reduction_factor" => 0.5 } },
      :request => { "sequence" => 2, "expected_revision" => session.revision }
    )
    assert_equal "target.wrong_kind", save_refusal.fetch("code")

    dup_refusal = PhComposer::API.invoke(
      :context => context, :name => "ph_composer.zones.faces.attached_zone.duplicate",
      :params => { "ids" => ["atz_Ab12Cd34Ef56"] },
      :request => { "sequence" => 3, "expected_revision" => session.revision }
    )
    assert_equal "target.wrong_kind", dup_refusal.fetch("code")
  end

  private

  def create_two_assemblies(model_engine)
    changes = R::ChangeSet.new
    layers = [{ "id" => "lyr_111111111111", "thickness_mm" => 100.0,
                "segments" => [{ "id" => "seg_111111111111", "width_mm" => 100.0, "material_id" => nil,
                                 "is_continuous_insulation" => true, "steel_stud_spacing_mm" => nil }] }]
    ids = %w[Wall Wall\ 2].map do |name|
      model_engine.propose_create(PhComposer::Assemblies::ASSEMBLY_KIND, changes,
                                  :values => { "name" => name, "type" => "Wall", "exterior_condition" => "Outdoors",
                                               "orientation" => "first_layer_outside", "layers" => layers })
    end
    model_engine.apply(changes)
    ids
  end

  def build_zone_with_face(zone_pid, face_pid, face_record)
    face_dict = { PhComposer::Zones::Faces::FACE_STORE.dictionary => { "record" => JSON.generate(face_record) } }
    face = Sketchup::Face.new(face_pid, face_dict)
    zone_record = { "id" => "zon_111111111111", "schema_version" => 3, "name" => "Z1",
                    "building_segment_id" => nil, "level_id" => nil, "ground_depth_mm" => 0.0,
                    "choice_evidence" => { "building_segment" => nil, "level" => nil,
                                           "source_model_id" => "mdl_111111111111" } }
    zone_dict = { PhComposer::Zones::ZONE_STORE.dictionary => { "record" => JSON.generate(zone_record) } }
    Sketchup::Group.new(zone_pid, Sketchup::Entities.new([face]), zone_dict, :name => "Z1")
  end

  def seed_cross_reference_fixture
    ext = R::Extension.new(
      :namespace => "test.cross.ref", :schema_version => 1, :export_relevance => "local_only",
      :references => [{ "path" => "$.segment_id", "target_kind" => PhComposer::Zones::Options::SEGMENT_KIND,
                        "cardinality" => "one" }]
    )
    model_kind = R::RecordKind.new(
      :id => "test.cross.item", :label => "Cross item", :schema_version => 1, :id_prefix => "tci",
      :home => :model, :fields => [R::Field.new(:key => "name", :schema => { "type" => "string" }, :required => true)]
    )
    feature = Module.new do
      define_singleton_method(:install) do |registry|
        scope = registry.feature("test.cross", :contract_version => 1, :requires => ["ph_composer.zones"])
        scope.extension(ext)
        scope.record_kind(model_kind)
      end
    end
    PhComposer::Registry.install([feature])

    engine = R::Engine.new(Scope.active(@model), PhComposer::Registry.current.catalog)
    changes = R::ChangeSet.new
    seg_id = engine.propose_create(PhComposer::Zones::Options::SEGMENT_KIND, changes,
                                   :values => { "name" => "S1", "colour" => "#112233",
                                                "export_identifier" => "bseg_1111111111111111" })
    item_id = engine.propose_create("test.cross.item", changes, :values => { "name" => "Item" })
    engine.apply(changes)
    [seg_id, item_id]
  end

  def setup_two_versions
    v1 = Sketchup::Group.new(10, Sketchup::Entities.new, {
      BV::VERSION_DICTIONARY => {
        "record" => JSON.generate("id" => "bvr_111111111111", "schema_version" => 1, "name" => "Option A",
                                  "existing" => false, "locked" => false, "copied_from_id" => nil)
      }
    }, :name => "Option A")
    v2 = Sketchup::Group.new(20, Sketchup::Entities.new, {
      BV::VERSION_DICTIONARY => {
        "record" => JSON.generate("id" => "bvr_222222222222", "schema_version" => 1, "name" => "Option B",
                                  "existing" => false, "locked" => false, "copied_from_id" => "bvr_111111111111")
      }
    }, :name => "Option B")
    v2.hidden = true
    v2.locked = true
    @model.entities << v1 << v2
    @model.set_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY,
                         JSON.generate("schema_version" => 1, "active_id" => "bvr_111111111111",
                                       "order" => %w[bvr_111111111111 bvr_222222222222]))
    [v1, v2]
  end
end
