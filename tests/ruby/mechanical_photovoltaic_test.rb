# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/box_zone_fixtures"
require_relative "../support/construction_export_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/zone_options"

# The photovoltaic Array catalog with the panel closed (context/CONTRACTS.md, "Mechanical equipment"): the kind and
# its blank values, the name it exports under, which Building Segment has it, stored on the Segment, and the actions
# that move it there in one Undo step with the Array. Zone A is in Building Segment Main, the Model's default, and
# Zone B in Annex. Every write goes through the public actions.
class MechanicalPhotovoltaicTest < PhComposerTestCase
  include BoxZoneFixtures
  include ConstructionExportFixtures
  include SpaceFixtures
  include ZoneOptionsSupport

  API = PhComposer::API
  M = PhComposer::Mechanical
  S = M::SegmentPhotovoltaics
  ARRAYS = "ph_composer.mechanical.photovoltaics"
  COMMON = { "notes" => "", "datasheet_links" => [], "source" => { "kind" => "manual" } }.freeze

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    @assembly_id = seed_export_construction
  end

  def test_a_new_array_is_blank_but_its_name_goes_to_the_default_segment_and_a_value_out_of_range_refuses
    two_segments
    id = create({ "name" => " Roof " })
    assert_match(/\Apva_[A-Za-z0-9]{12}\z/, id)
    assert_equal COMMON.merge("name" => "Roof", "location" => "on_site", "onsite_method" => "entered"), values(id)
    assert_equal({ "Main" => [id], "Annex" => [] }, lists)
    row = rows.fetch("Roof")
    assert_equal [segment("Main"), "Main", "Roof", nil, false, ["mechanical.pv_incomplete"]],
                 row.values_at("building_segment_id", "building_segment", "export_name", "credited_kwh",
                               "export_ready", "export_blockers")
    assert_equal [%w[mechanical.pv_incomplete warning false], %w[mechanical.pv_utilization_method warning false]],
                 row.fetch("findings").map { |found| found.values_at("code", "severity", "blocks_export").map(&:to_s) }
    assert_match(/Array “Roof” is set to Enter a factor\. /, row.fetch("findings").last.fetch("message"),
                 "a blank factor is not called entered")

    [{ "capacity_kw" => 0.0 }, { "capacity_kw" => -1.0 }, { "annual_production_kwh" => -1.0 },
     { "utilization_factor" => 1.5 }, { "utilization_factor" => -0.1 }].each do |bad|
      assert_equal %w[refused params.invalid],
                   invoke("#{ARRAYS}.create", "values" => { "name" => "X" }.merge(bad)).values_at("status", "code"),
                   bad.inspect
      assert_equal %w[refused params.invalid],
                   invoke("#{ARRAYS}.update", "id" => id, "values" => bad, "expected_values" => {})
                     .values_at("status", "code"), bad.inspect
    end
    assert_equal %w[refused validation.failed],
                 invoke("#{ARRAYS}.create", "values" => { "name" => "roof" }).values_at("status", "code")
    assert_equal({ "Main" => [id], "Annex" => [] }, lists, "a refused create adds nothing")
  end

  def test_a_complete_array_reads_its_credited_production_and_is_ready
    two_segments
    id = create({ "name" => "Roof", "capacity_kw" => 8.4, "annual_production_kwh" => 10_000.0,
                  "utilization_factor" => 0.75, "manufacturer" => "Sonnwerk" })
    row = rows.fetch("Roof")
    assert_equal ["Roof (8.4 kW, Sonnwerk)", 7500.0, true, []],
                 row.values_at("export_name", "credited_kwh", "export_ready", "export_blockers")
    assert_equal [%w[mechanical.pv_utilization_method warning]],
                 row.fetch("findings").map { |found| found.values_at("code", "severity") },
                 "Main is residential on Phius 2021 CORE, which asks for the calculator; the warning keeps it ready"
    assert_equal id, row.fetch("id")
  end

  def test_the_export_name_carries_the_capacity_and_maker_unless_the_name_holds_kw
    name = ->(values) { M::Photovoltaics.export_name({ "name" => "Roof" }.merge(values)) }
    assert_equal "Roof (50 kW, Maker)", name.call("capacity_kw" => 50.0, "manufacturer" => "Maker")
    assert_equal "Roof (7.25 kW)", name.call("capacity_kw" => 7.25)
    assert_equal "Roof (Maker)", name.call("manufacturer" => " Maker ")
    assert_equal "Roof", name.call("manufacturer" => "")
    ["Roof 50KW", "Roof 50 kWp", "Roof (kW)"].each do |typed|
      assert_equal typed, M::Photovoltaics.export_name("name" => typed, "capacity_kw" => 50.0, "manufacturer" => "M")
    end
    assert_equal "Hawkwood (50 kW)", M::Photovoltaics.export_name("name" => "Hawkwood", "capacity_kw" => 50.0),
                 "kw inside a word is not a unit"
  end

  def test_create_can_name_a_segment_or_none_and_with_no_zone_yet_the_array_has_none
    assert_nil query("ph_composer.zones.options.all").fetch("default_segment_id")
    loose = create({ "name" => "Loose" })
    assert_nil rows.fetch("Loose").fetch("building_segment_id"), "a Model with no Zone has no default Segment"
    two_segments
    annex = create({ "name" => "Annex roof" }, :building_segment_id => segment("Annex"))
    none = create({ "name" => "None" }, :building_segment_id => nil)
    assert_equal({ "Main" => [], "Annex" => [annex] }, lists)
    by_id = rows.values.to_h { |row| [row.fetch("id"), row.fetch("building_segment_id")] }
    assert_equal [nil, nil], by_id.values_at(loose, none)
    assert_equal %w[refused target.not_found],
                 invoke("#{ARRAYS}.create", "values" => { "name" => "Gone" },
                                            "building_segment_id" => "bsg_ZZZZZZZZZZZZ").values_at("status", "code")
    refute rows.key?("Gone"), "the refused Segment writes no Array either"
  end

  def test_assign_moves_an_array_between_segments_in_one_undo_step
    two_segments
    id = create({ "name" => "Roof" })
    operations = @model.operations.length
    assert_equal({ "id" => id, "building_segment_id" => segment("Annex") },
                 completed(invoke("#{ARRAYS}.assign", "id" => id, "building_segment_id" => segment("Annex"))))
    assert_equal operations + 1, @model.operations.length, "two Segments, one Undo step"
    assert_equal({ "Main" => [], "Annex" => [id] }, lists)
    @model.undo
    assert_equal({ "Main" => [id], "Annex" => [] }, lists, "Undo puts it back")
    completed(invoke("#{ARRAYS}.assign", "id" => id, "building_segment_id" => nil))
    assert_equal({ "Main" => [], "Annex" => [] }, lists)
    assert_equal %w[refused target.not_found],
                 invoke("#{ARRAYS}.assign", "id" => "pva_ZZZZZZZZZZZZ", "building_segment_id" => segment("Main"))
                   .values_at("status", "code")
  end

  def test_duplicate_goes_to_the_originals_segment_and_delete_takes_it_out_in_one_undo_step
    two_segments
    id = create({ "name" => "Roof", "annual_production_kwh" => 5000.0 }, :building_segment_id => segment("Annex"))
    copy = completed(invoke("#{ARRAYS}.duplicate", "id" => id)).fetch("id")
    assert_equal({ "Main" => [], "Annex" => [id, copy] }, lists)
    assert_equal [5000.0, { "kind" => "derived" }], values(copy).values_at("annual_production_kwh", "source")
    operations = @model.operations.length
    completed(invoke("#{ARRAYS}.delete", "id" => id))
    assert_equal operations + 1, @model.operations.length
    assert_equal({ "Main" => [], "Annex" => [copy] }, lists)
    refute rows.key?("Roof")
    @model.undo
    assert_equal({ "Main" => [], "Annex" => [id, copy] }, lists, "one Undo restores the Array and the list")
    assert rows.key?("Roof")
    assert_equal %w[refused target.changed],
                 invoke("#{ARRAYS}.delete", "id" => id, "expected_values" => { "annual_production_kwh" => 1.0 })
                   .values_at("status", "code")
    assert_equal({ "Main" => [], "Annex" => [id, copy] }, lists, "a stale delete writes nothing")
  end

  def test_a_segment_removed_with_its_arrays_leaves_them_in_none
    two_segments
    id = create({ "name" => "Roof" }, :building_segment_id => segment("Annex"))
    remove_segment("Annex", "Main")
    assert_equal({ "Main" => [] }, lists)
    row = rows.fetch("Roof")
    assert_nil row.fetch("building_segment_id")
    assert_includes row.fetch("findings").map { |found| found.fetch("code") }, "mechanical.pv_unassigned"
    completed(invoke("#{ARRAYS}.delete", "id" => id))
  end

  def test_a_target_segment_whose_list_is_not_understood_refuses_and_its_payload_stays
    two_segments
    id = create({ "name" => "Roof" })
    annex = segment("Annex")
    record = PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog).find(S::SEGMENT_KIND, annex)
    envelope = S::EXTENSION.envelope({ "array_ids" => [] }).merge("schema_version" => 9)
    engine = PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
    engine.kind(S::SEGMENT_KIND).store.write(@model, record.merge("extension_data" => { S::NAMESPACE => envelope }))
    assert_equal %w[refused extension.schema_unsupported],
                 invoke("#{ARRAYS}.assign", "id" => id, "building_segment_id" => annex).values_at("status", "code")
    assert_equal({ "Main" => [id], "Annex" => [] }, lists)
    completed(invoke("#{ARRAYS}.create", "values" => { "name" => "Other" }))
    completed(invoke("#{ARRAYS}.delete", "id" => id))
    stored = segments.find { |row| row.fetch("id") == annex }.dig("extension_data", S::NAMESPACE)
    assert_equal 9, stored.fetch("schema_version"), "writes elsewhere leave a list it does not understand as stored"
  end

  def test_assigning_an_array_to_the_segment_that_has_it_keeps_the_list_and_writes_nothing
    two_segments
    first = create({ "name" => "First" })
    second = create({ "name" => "Second" })
    revision = @session.revision
    completed(invoke("#{ARRAYS}.assign", "id" => first, "building_segment_id" => segment("Main")))
    assert_equal({ "Main" => [first, second], "Annex" => [] }, lists)
    assert_equal revision, @session.revision, "an unchanged list stages nothing"
  end

  # Only a metadata write puts one Array in two Segments. With one of them exporting no Zone, the read and duplicate
  # take the one the export credits, whichever id sorts first.
  def test_an_array_in_two_segments_reads_and_copies_to_the_one_with_an_exported_zone
    two_segments
    id = create({ "name" => "Roof", "annual_production_kwh" => 100.0, "utilization_factor" => 1.0 },
                :building_segment_id => segment("Main"))
    put_in("Annex", [id])
    idle, exporting = %w[Main Annex].sort_by { |name| segment(name) }
    zone = idle == "Main" ? "Zone A" : "Zone B"
    completed(invoke("ph_composer.zones.update_field", "field" => "building_segment", "value" => nil,
                                                       "targets" => [zone_target(zone)]))
    assert_equal [id], lists.fetch(exporting) & lists.fetch(idle)
    row = rows.fetch("Roof")
    assert_equal [segment(exporting), true], row.values_at("building_segment_id", "export_ready")
    copy = completed(invoke("#{ARRAYS}.duplicate", "id" => id)).fetch("id")
    assert_includes lists.fetch(exporting), copy
    refute_includes lists.fetch(idle), copy
  end

  def test_the_payload_validator_takes_array_ids_alone_each_once
    assert_empty S.problems("array_ids" => [])
    assert_empty S.problems("array_ids" => ["pva_Ab12Cd34Ef56"])
    assert_equal ["array_ids holds an id twice"], S.problems("array_ids" => ["pva_Ab12Cd34Ef56"] * 2)
    assert_equal ["array_ids must be a list of Array ids"], S.problems("array_ids" => ["pmp_Ab12Cd34Ef56"])
    assert_equal ["array_ids must be a list of Array ids"], S.problems({})
    assert_equal ["unknown fields x"], S.problems("array_ids" => [], "x" => 1)
  end

  private

  def two_segments
    @model.entities << box(1000, "A", "Zone A", "Main", [0, 5, 0, 4]) <<
      box(2000, "B", "Zone B", "Annex", [6, 10, 0, 4])
    adopt_zone_options
    assert_equal segment("Main"), query("ph_composer.zones.options.all").fetch("default_segment_id")
  end

  def create(values, building_segment_id: :default)
    params = { "values" => values }
    params["building_segment_id"] = building_segment_id unless building_segment_id == :default
    completed(invoke("#{ARRAYS}.create", params)).fetch("id")
  end

  def values(id)
    query("#{ARRAYS}.all").fetch("records").find { |row| row.fetch("id") == id }.fetch("values")
  end

  def rows
    query("#{ARRAYS}.all").fetch("records").to_h { |row| [row.dig("values", "name"), row] }
  end

  def segments
    query("ph_composer.zones.options.all").fetch("building_segments")
  end

  def segment(name)
    segments.find { |row| row.dig("values", "name") == name }.fetch("id")
  end

  # Each Segment's Arrays as stored, by name.
  def lists
    segments.to_h do |row|
      [row.dig("values", "name"), row.dig("extension_data", S::NAMESPACE, "payload", "array_ids") || []]
    end
  end

  def put_in(name, ids)
    row = segments.find { |item| item.dig("values", "name") == name }
    completed(invoke("ph_composer.records.update_metadata",
                     "updates" => [{ "reference" => { "kind" => S::SEGMENT_KIND, "id" => row.fetch("id") },
                                     "extension_payloads" => { S::NAMESPACE => { "array_ids" => ids } },
                                     "expected_metadata" => row.slice("user_data", "extension_data") }]))
  end

  def zone_target(name)
    row = query("ph_composer.zones.all").fetch("zones").find { |zone| zone.dig("values", "name") == name }
    { "reference" => row.fetch("reference"), "expected_values" => row.fetch("values") }
  end

  def remove_segment(name, replacement)
    options = segments.map do |row|
      { "id" => row.fetch("id"), "name" => row.dig("values", "name"), "colour" => row.dig("values", "colour") }
    end
    kept = options.reject { |option| option.fetch("name") == name }
    completed(invoke("ph_composer.zones.options.manage",
                     "collection" => "building_segment", "options" => kept, "expected_options" => options,
                     "default_segment_id" => segment(replacement), "expected_default_segment_id" => segment("Main"),
                     "replacements" => { segment(name) => segment(replacement) }))
  end

  def query(name, params = {})
    completed(API.query(:context => @context, :name => name, :params => params))
  end

  def completed(outcome)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.fetch("value")
  end

  def invoke(name, params)
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision })
  end
end
