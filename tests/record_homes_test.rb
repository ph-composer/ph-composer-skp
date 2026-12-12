# frozen_string_literal: true

require_relative "test_helper"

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

  private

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
                                  "existing" => false, "locked" => true, "copied_from_id" => "bvr_111111111111")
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
