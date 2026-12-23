# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/box_zone_fixtures"
require_relative "../support/construction_export_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/zone_options"

# The photovoltaic export over a reference model: Zones A and B, 3 m boxes in Building Segment Main, each with one
# Space, and Zone C in Building Segment Annex with none. Main has Roof south (8.4 kW, 10,200 kWh a year at 75%, with
# its maker and user_data) and Carport 6 kW (7,000 kWh at 100%); Annex has Annex roof (3,000 kWh at 50%, no capacity).
# The golden feeds the Python section and the PHX round trip (tests/python/test_photovoltaic_sections.py,
# test_photovoltaics_phx_round_trip.py).
class MechanicalPhotovoltaicExportTest < PhComposerTestCase
  include BoxZoneFixtures
  include ConstructionExportFixtures
  include FixtureFiles
  include SpaceFixtures
  include ZoneOptionsSupport

  API = PhComposer::API
  M = PhComposer::Mechanical
  X = M::PhotovoltaicExport
  ARRAYS = "ph_composer.mechanical.photovoltaics"
  FIXTURES = File.join(TESTS_ROOT, "fixtures", "mechanical")
  GOLDEN = File.join(FIXTURES, "photovoltaic_extraction.json")
  # The result fields the contributor declares, for the Python section's test to hold its rows to.
  RESULT_FIELDS = File.join(FIXTURES, "photovoltaic_result_fields.json")
  USER_DATA = { "maker_ref" => "PV-ROOF" }.freeze

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    @ids = {}
    @assembly_id = seed_export_construction
  end

  def test_the_reference_exports_each_array_once_on_its_segments_first_zone_and_owns_the_golden
    reference
    extraction = extract
    rows = arrays(extraction).to_h { |row| [row.fetch("id"), row] }
    roof, carport, annex = @ids.values_at("Roof south", "Carport 6 kW", "Annex roof")
    assert_equal [annex, carport, roof].sort, rows.keys
    assert_equal [roof, zone_id("A"), "Main", "Roof south (8.4 kW, Sonnwerk)", 8.4, 10_200.0, 0.75, USER_DATA],
                 rows.fetch(roof).values_at("identifier", "zone_id", "segment", "display_name", "capacity_kw",
                                            "annual_production_kwh", "utilization_factor", "user_data")
    assert_equal ["Carport 6 kW", zone_id("A"), false], [rows.fetch(carport).fetch("display_name"),
                                                         rows.fetch(carport).fetch("zone_id"),
                                                         rows.fetch(carport).key?("user_data")],
                 "a name holding kW is left as typed"
    assert_equal ["Annex roof", zone_id("C"), "Annex", 0.0],
                 rows.fetch(annex).values_at("display_name", "zone_id", "segment", "capacity_kw"),
                 "a blank capacity exports as 0 and adds nothing to the name"
    assert_equal [roof, "on_site", "entered", nil],
                 rows.fetch(roof).values_at("identifier", "location", "onsite_method", "offsite_kind")
    assert_equal [["mechanical.pv_capacity_missing", annex]] +
                 [annex, carport, roof].sort.map { |id| ["mechanical.pv_utilization_method", id] },
                 notes(extraction).sort, "both Segments are residential on Phius 2021 CORE: it asks for the calculator"
    assert_equal notes(extraction).sort, preflight_rows.map { |row| row.values_at("code", "object_id") }.sort
    write_or_compare(GOLDEN, stable(extraction.document))
    write_or_compare(RESULT_FIELDS, X::RESULT_FIELDS)
  end

  def test_an_incomplete_or_unassigned_array_is_noted_left_out_and_located
    reference
    roof = @ids.fetch("Roof south")
    completed(invoke("#{ARRAYS}.update", "id" => roof, "values" => { "utilization_factor" => nil },
                                         "expected_values" => {}))
    zero = create({ "name" => "Zero", "annual_production_kwh" => 0.0, "utilization_factor" => 1.0 })
    loose = create({ "name" => "Loose", "annual_production_kwh" => 100.0, "utilization_factor" => 1.0 },
                   :segment => nil)
    extraction = extract
    refute_includes arrays(extraction).map { |row| row.fetch("id") }, roof
    found = notes(extraction)
    assert_includes found, ["mechanical.pv_incomplete", roof]
    assert_includes found, ["mechanical.pv_incomplete", zero]
    assert_includes found, ["mechanical.pv_unassigned", loose]
    refute_includes found, ["mechanical.pv_capacity_missing", loose], "an unassigned Array gives only that finding"
    assert_match(/Array “Roof south” needs its utilization factor, so the export leaves it out/,
                 note_message(extraction, roof))
    assert_match(/needs its annual production, above 0/, note_message(extraction, zero))
    rows = preflight_rows
    assert_equal notes(extraction).sort, rows.map { |row| row.values_at("code", "object_id") }.sort
    assert(rows.none? { |row| row.fetch("blocks_export") })
    assert_equal({ "name" => M::Locate::NAME, "params" => { "photovoltaic_ids" => [loose] } },
                 rows.find { |row| row.fetch("object_id") == loose }.fetch("locate"))
  end

  def test_the_locate_command_opens_the_arrays_table_narrowed_to_the_named_array
    reference
    opened = []
    @session.define_singleton_method(:open_in_panel) { |owner, intent| opened << [owner, intent] }
    roof = @ids.fetch("Roof south")
    completed(API.view(:context => @context, :name => M::Locate::NAME, :params => { "photovoltaic_ids" => [roof] }))
    assert_equal [["ph_composer.mechanical", { "photovoltaic_ids" => [roof] }]], opened
  end

  def test_a_segment_whose_zones_are_all_left_out_leaves_its_arrays_unassigned
    reference
    completed(invoke("ph_composer.zones.update_field", "field" => "building_segment", "value" => nil,
                                                       "targets" => [zone_target("Zone C")]))
    extraction = extract
    annex = @ids.fetch("Annex roof")
    refute_includes arrays(extraction).map { |row| row.fetch("id") }, annex
    assert_includes notes(extraction), ["mechanical.pv_unassigned", annex]
    assert_equal notes(extraction).sort, preflight_rows.map { |row| row.values_at("code", "object_id") }.sort
  end

  # Only a metadata write can put one Array in two Segments: create, duplicate and assign move it.
  def test_one_array_in_two_segments_blocks_the_export_and_the_preflight
    reference
    roof = @ids.fetch("Roof south")
    segment = segment_id("Annex")
    payload = { "array_ids" => [@ids.fetch("Annex roof"), roof] }
    completed(invoke("ph_composer.records.update_metadata",
                     "updates" => [{ "reference" => { "kind" => M::SegmentPhotovoltaics::SEGMENT_KIND,
                                                      "id" => segment },
                                     "extension_payloads" => { M::SegmentPhotovoltaics::NAMESPACE => payload },
                                     "expected_metadata" => metadata_of(segment) }]))
    error = assert_raises(PhComposer::Export::Blocked) { extract }
    assert_equal "mechanical.pv_across_segments", error.code
    assert_match(/Array “Roof south” is in 2 Building Segments \(Annex, Main\), so its production would count twice/,
                 error.message)
    assert_includes preflight_rows.map { |row| row.values_at("code", "object_id", "blocks_export") },
                    ["mechanical.pv_across_segments", roof, true]
  end

  def test_the_report_lists_each_array_with_its_location_utilization_and_credited_production_by_segment
    entered = { "location" => "on_site", "onsite_method" => "entered", "offsite_kind" => nil }
    result = { X::SECTION => { "photovoltaics" => [
      { "building_segment_id" => "bsg_M", "segment" => "Main", "display_name" => "Roof south (8.4 kW, Sonnwerk)",
        "id" => "a", "capacity_kw" => 8.4, "annual_production_kwh" => 10_200.0, "utilization_factor" => 0.75 }
        .merge(entered),
      { "building_segment_id" => "bsg_M", "segment" => "Main", "display_name" => "Carport 6 kW", "id" => "b",
        "capacity_kw" => 6.0, "annual_production_kwh" => 7000.0, "utilization_factor" => 1.0 }.merge(entered),
      { "building_segment_id" => "bsg_A", "segment" => "Annex", "display_name" => "Annex roof", "id" => "c",
        "capacity_kw" => 0.0, "annual_production_kwh" => 3000.0, "utilization_factor" => 0.5 }.merge(entered),
      { "building_segment_id" => "bsg_A", "segment" => "Annex", "display_name" => "Annex garage", "id" => "d",
        "capacity_kw" => 2.0, "annual_production_kwh" => 2000.0, "utilization_factor" => 1.0,
        "location" => "on_site", "onsite_method" => "calculator", "offsite_kind" => nil },
      { "building_segment_id" => "bsg_O", "segment" => "Off", "display_name" => "Solar farm", "id" => "e",
        "capacity_kw" => 50.0, "annual_production_kwh" => 60_000.0, "utilization_factor" => 1.0,
        "location" => "off_site", "onsite_method" => nil, "offsite_kind" => "community" }
    ] } }
    html, = M::PhotovoltaicReport.report(result.fetch(X::SECTION), "SI")
    assert_includes html, "<h2>Photovoltaics</h2>"
    cells = html.scan(%r{<tr>(.*?)</tr>}).flatten.drop(1).map { |row| row.scan(%r{<td>(.*?)</td>}).flatten }
    on_site = ["On-site", "Entered factor"]
    in_metr = M::PhotovoltaicReport::IN_METR
    assert_equal [["Annex", "Annex garage", "2 kW", "2000 kWh/yr", "On-site", "PV utilization calculator", in_metr,
                   in_metr],
                  ["Annex", "Annex roof", "None", "3000 kWh/yr", *on_site, "50%", "1500 kWh/yr"],
                  ["Annex", "Total", "", "5000 kWh/yr", "", "", "", ""],
                  ["Main", "Carport 6 kW", "6 kW", "7000 kWh/yr", *on_site, "100%", "7000 kWh/yr"],
                  ["Main", "Roof south (8.4 kW, Sonnwerk)", "8.4 kW", "10,200 kWh/yr", *on_site, "75%", "7650 kWh/yr"],
                  ["Main", "Total", "", "17,200 kWh/yr", "", "", "", "14,650 kWh/yr"],
                  ["Off", "Solar farm", "50 kW", "60,000 kWh/yr", "Off-site", "Community", in_metr, in_metr],
                  ["Off", "Total", "", "60,000 kWh/yr", "", "", "", ""]], cells
  end

  def test_a_segment_list_naming_an_array_not_in_the_model_blocks_and_an_unreadable_array_blocks_as_unreadable
    reference
    engine = PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
    annex = segment_id("Annex")
    record = engine.find(M::SegmentPhotovoltaics::SEGMENT_KIND, annex)
    write_list(engine, record, M::SegmentPhotovoltaics::EXTENSION.envelope("array_ids" => ["pva_ZZZZZZZZZZZZ"]))
    assert_includes preflight_rows.map { |row| row.values_at("code", "object_id", "blocks_export") },
                    ["mechanical.item_missing", annex, true]
    assert_equal "mechanical.item_missing", assert_raises(PhComposer::Export::Blocked) { extract }.code

    engine.kind(M::SegmentPhotovoltaics::SEGMENT_KIND).store.write(@model, record)
    roof = @ids.fetch("Roof south")
    engine.kind(M::PHOTOVOLTAIC_KIND).store.write(@model, engine.find(M::PHOTOVOLTAIC_KIND, roof)
                                                                .merge("utilization_factor" => 2.0))
    assert_equal "record.unreadable", assert_raises(PhComposer::CodedError) { extract }.code
    rows = preflight_rows.map { |row| row.values_at("code", "object_id", "blocks_export") }
    assert_includes rows, ["record.unreadable", roof, true]
    refute(rows.any? { |code, _id, _blocks| code == "mechanical.item_missing" }, rows.inspect)
  end

  def test_a_segment_list_this_version_does_not_understand_blocks_the_export
    reference
    engine = PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
    annex = segment_id("Annex")
    record = engine.find(M::SegmentPhotovoltaics::SEGMENT_KIND, annex)
    newer = M::SegmentPhotovoltaics::EXTENSION.envelope("array_ids" => []).merge("schema_version" => 9)
    write_list(engine, record, newer)
    assert_equal "extension.schema_unsupported", assert_raises(PhComposer::CodedError) { extract }.code
    blocking = query("ph_composer.zones.export_preflight").fetch("findings").select do |row|
      row.fetch("blocks_export") && row.fetch("object_id") == annex
    end
    refute_empty blocking, "Zones' metadata check blocks on the Segment"
  end

  def test_the_privacy_allowlist_admits_only_the_declared_rows
    row = X::RESULT_FIELDS.fetch("photovoltaics").to_h { |key| [key, "x"] }
    result = { "schema_version" => 1, "run_id" => "r", "state" => "complete",
               "summary" => { "objects" => 1, "unavailable" => 0, "findings" => 0, "publishable" => true },
               "sections" => [], "findings" => [], X::SECTION => { "photovoltaics" => [row] } }
    assert PhComposer::Export::Privacy.validate!(result)
    error = assert_raises(PhComposer::CodedError) do
      tampered = { "photovoltaics" => [row.merge("model" => "x")] }
      PhComposer::Export::Privacy.validate!(result.merge(X::SECTION => tampered))
    end
    assert_equal "export.privacy_undeclared", error.code
  end

  private

  def reference
    @model.entities << box(1000, "A", "Zone A", "Main", [0, 5, 0, 4]) <<
      box(2000, "B", "Zone B", "Main", [6, 10, 0, 4]) <<
      box(3000, "C", "Zone C", "Annex", [11, 15, 0, 4], :space => false)
    adopt_zone_options
    create({ "name" => "Roof south", "capacity_kw" => 8.4, "annual_production_kwh" => 10_200.0,
             "utilization_factor" => 0.75, "manufacturer" => "Sonnwerk" }, :user_data => USER_DATA)
    create({ "name" => "Carport 6 kW", "capacity_kw" => 6.0, "annual_production_kwh" => 7000.0,
             "utilization_factor" => 1.0 })
    create({ "name" => "Annex roof", "annual_production_kwh" => 3000.0, "utilization_factor" => 0.5 },
           :segment => segment_id("Annex"))
  end

  def create(values, user_data: nil, segment: segment_id("Main"))
    params = { "values" => values, "building_segment_id" => segment }
    params["user_data"] = user_data if user_data
    @ids[values.fetch("name")] = completed(invoke("#{ARRAYS}.create", params)).fetch("id")
  end

  def segment_id(name)
    query("ph_composer.zones.options.all").fetch("building_segments")
                                          .find { |row| row.dig("values", "name") == name }.fetch("id")
  end

  def write_list(engine, record, envelope)
    engine.kind(M::SegmentPhotovoltaics::SEGMENT_KIND).store
          .write(@model, record.merge("extension_data" => { M::SegmentPhotovoltaics::NAMESPACE => envelope }))
  end

  def metadata_of(segment)
    row = query("ph_composer.zones.options.all").fetch("building_segments").find { |item| item.fetch("id") == segment }
    row.slice("user_data", "extension_data")
  end

  def zone_id(letter)
    "zon_#{letter * 12}"
  end

  def zone_target(name)
    row = query("ph_composer.zones.all").fetch("zones").find { |zone| zone.dig("values", "name") == name }
    { "reference" => row.fetch("reference"), "expected_values" => row.fetch("values") }
  end

  def extract
    PhComposer::Export::Collection.build(@model, :run_id => "mechanical-photovoltaic-export")
  end

  def arrays(extraction)
    extraction.document.dig("sections", X::SECTION, "records")
  end

  # This section's notes, as `[code, object_id]`.
  def notes(extraction)
    extraction.findings.select do |row|
      row.fetch("section") == X::SECTION && row.fetch("code").start_with?("mechanical.")
    end.map { |row| row.values_at("code", "object_id") }
  end

  def note_message(extraction, id)
    extraction.findings.find { |row| row.fetch("section") == X::SECTION && row.fetch("object_id") == id }
              .fetch("message")
  end

  # The photovoltaic export's rows of the mechanical preflight.
  def preflight_rows
    rows = completed(API.query(:context => @context, :name => M::Preflight::NAME, :params => {})).fetch("findings")
    rows.select { |row| row.fetch("section") == X::SECTION }
  end

  # The document with the ids each run mints renumbered by name: Building Segments and every Array, so the golden
  # compares.
  def stable(document)
    fixed = {}
    segments = query("ph_composer.zones.options.all").fetch("building_segments").map do |row|
      [row.dig("values", "name"), row.fetch("id")]
    end
    (segments + @ids.to_a).sort.each_with_index do |(_name, id), index|
      fixed[id] = format("#{id[0, 3]}_FIXED%<number>07d", :number => index + 1)
    end
    pattern = /(?<![A-Za-z0-9])(?:bsg|pva)_[A-Za-z0-9]{12}(?![A-Za-z0-9])/
    stable = JSON.parse(JSON.generate(document).gsub(pattern) { |id| fixed.fetch(id, id) })
    stable.fetch("sections").each_value { |section| section.fetch("records").sort_by! { |row| row.fetch("id").to_s } }
    stable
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
