# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/box_zone_fixtures"
require_relative "../support/construction_export_fixtures"
require_relative "../support/segment_certification"
require_relative "../support/space_fixtures"
require_relative "../support/zone_options"

# The Fan export over ACCEPTANCE's reference model: Zone A (5 x 4 m) and Zone B (4 x 4 m), 3 m boxes in one Building
# Segment, each with one Space. F-1 (two kitchen hoods, 250 m3/h for 10,950 minutes a year, 120 W, with user_data)
# serves both Zones; F-2 (a dryer, 100 m3/h for 6,000 minutes, with no Power) and F-3 (a user-defined exhaust, 40 m3/h
# for 30,000 minutes, 15 W, its operation named 2.5 kh against the runtime's 0.5) serve Zone A beside it. The golden
# feeds the Python section and the PHX round trip (tests/python/test_fan_sections.py, test_fans_phx_round_trip.py).
class MechanicalFanExportTest < PhComposerTestCase
  include BoxZoneFixtures
  include ConstructionExportFixtures
  include FixtureFiles
  include SegmentCertificationSupport
  include SpaceFixtures
  include ZoneOptionsSupport

  API = PhComposer::API
  M = PhComposer::Mechanical
  X = M::FanExport
  SERVES = "ph_composer.mechanical.serves"
  FANS = "ph_composer.mechanical.fans"
  SLOT = "fan_ids"
  FIXTURES = File.join(TESTS_ROOT, "fixtures", "mechanical")
  GOLDEN = File.join(FIXTURES, "fan_extraction.json")
  # The result fields the contributor declares, for the Python section's test to hold its rows to.
  RESULT_FIELDS = File.join(FIXTURES, "fan_result_fields.json")
  USER_DATA = { "maker_ref" => "F-1-A" }.freeze

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    @ids = {}
    @assembly_id = seed_export_construction
  end

  def test_the_reference_exports_one_pair_per_fan_and_served_zone_and_owns_the_golden
    reference
    extraction = extract
    one, two, three = @ids.values_at("F-1", "F-2", "F-3")
    pairs = fans(extraction)
    assert_equal [[one, zone_id("A")], [one, zone_id("B")], [two, zone_id("A")], [three, zone_id("A")]].sort,
                 pairs.map { |row| row.values_at("item_id", "zone_id") }.sort
    a = pairs.find { |row| row.values_at("item_id", "zone_id") == [one, zone_id("A")] }
    assert_equal ["#{one}_#{zone_id('A')}", one, "F-1", "kitchen_hood", 2, 250.0, 10_950.0, 120.0, true, 0.1825,
                  USER_DATA],
                 a.values_at("id", "identifier", "display_name", "exhaust_type", "quantity", "exhaust_flow_rate_m3h",
                             "annual_runtime_minutes", "norm_energy_demand_w", "in_conditioned_space",
                             "annual_period_operation_khrs", "user_data"),
                 "the operation follows the runtime: 10,950 minutes is 0.1825 kh"
    b = pairs.find { |row| row.values_at("item_id", "zone_id") == [one, zone_id("B")] }
    assert_equal a.reject { |key, _| %w[id zone_id].include?(key) }, b.reject { |key, _| %w[id zone_id].include?(key) },
                 "every pair of one fan is equal"
    second = pairs.find { |row| row.fetch("item_id") == two }
    assert_equal [two, "dryer", nil, 0.1, false, false],
                 [second.fetch("identifier"), second.fetch("exhaust_type"), second.fetch("norm_energy_demand_w"),
                  second.fetch("annual_period_operation_khrs"), second.fetch("in_conditioned_space"),
                  second.key?("user_data")],
                 "F-2 has no Power, so no supportive device"
    assert second.key?("norm_energy_demand_w"), "Power is null, not absent"
    third = pairs.find { |row| row.fetch("item_id") == three }
    assert_equal ["user_defined", 15.0, 2.5],
                 third.values_at("exhaust_type", "norm_energy_demand_w", "annual_period_operation_khrs"),
                 "the operation F-3 names, not its runtime's 0.5 kh"
    assert_empty notes(extraction)
    assert_empty preflight_rows
    write_or_compare(GOLDEN, stable(extraction.document))
    write_or_compare(RESULT_FIELDS, X::RESULT_FIELDS)
  end

  # PHX writes METr and WUFI-Passive one exhaust device per Fan, with one Fan's flow and no quantity for a kitchen
  # hood or a dryer, so an exported one of quantity above 1 is a warning about those files; Power keeps the quantity on
  # the supportive device. A user-defined Fan's flow is written times its quantity, so it is not, and neither is a Fan
  # serving nothing.
  def test_an_exported_hood_or_dryer_of_quantity_above_one_is_a_warning_about_the_exporters_files_only
    reference
    hoods = create("name" => "F-4", "exhaust_type" => "kitchen_hood", "quantity" => 3, "exhaust_flow_rate_m3h" => 90.0)
    completed(assign(%w[B], hoods))
    create("name" => "F-5", "exhaust_type" => "dryer", "quantity" => 4)
    completed(assign(%w[B], create("name" => "F-6", "exhaust_type" => "user_defined", "quantity" => 2)))
    rows = preflight_rows(:exporters => true)
    assert_equal [[@ids.fetch("F-1"), false, %w[metr wufi]], [hoods, false, %w[metr wufi]]].sort_by(&:first),
                 rows.map { |row| row.values_at("object_id", "blocks_export", "exporters") }.sort_by(&:first)
    by_id = rows.to_h { |row| [row.fetch("object_id"), row] }
    assert_equal "Fan “F-1” has quantity 2. METr and WUFI-Passive receive one range hood and one dryer per " \
                 "Building Segment, each at the average flow of one Fan. Its Power keeps quantity 2.",
                 by_id.fetch(@ids.fetch("F-1")).fetch("message")
    assert_equal "Fan “F-4” has quantity 3. METr and WUFI-Passive receive one range hood and one dryer per " \
                 "Building Segment, each at the average flow of one Fan.",
                 by_id.fetch(hoods).fetch("message")
    assert_equal({ "name" => M::Locate::NAME, "params" => { "fan_ids" => [hoods] } },
                 by_id.fetch(hoods).fetch("locate"))
    refute(rows.any? { |row| row.key?("blocks") })
    assert_empty notes(extract).select { |code, _id| code == M::Codes::FAN_QUANTITY_NOT_IN_METR }
  end

  # PHX converts a Room's fans whether or not it has Spaces, so the quantity warning names one serving only a
  # Zone with none. PH-Composer's own exporters are still blocked there by space.zone_without_spaces.
  def test_a_fan_serving_only_a_zone_with_no_spaces_has_its_quantity_warning
    reference(:zone_c => true)
    hoods = create("name" => "F-4", "exhaust_type" => "kitchen_hood", "quantity" => 3)
    completed(assign(%w[C], hoods))
    assert_includes preflight_rows(:exporters => true).map { |row| row.values_at("code", "object_id") },
                    [M::Codes::FAN_QUANTITY_NOT_IN_METR, hoods]
  end

  # METr gets no case for a Building Segment that is not certified, so a hood serving only that one reaches no file
  # the warning could be about; the same hood warns once it serves a certified Segment too.
  def test_a_fan_serving_only_an_uncertified_segment_has_no_metr_quantity_warning
    reference(:segment_b => "Annex")
    hoods = create("name" => "F-4", "exhaust_type" => "kitchen_hood", "quantity" => 3)
    completed(assign(%w[B], hoods))
    uncertify("Annex")
    warned = -> { preflight_rows(:exporters => true).map { |row| row.values_at("code", "object_id") } }
    refute_includes warned.call, [M::Codes::FAN_QUANTITY_NOT_IN_METR, hoods]
    completed(assign(%w[A], hoods))
    assert_includes warned.call, [M::Codes::FAN_QUANTITY_NOT_IN_METR, hoods]
  end

  def test_a_fan_on_a_zone_with_no_spaces_is_written_with_no_finding
    reference(:zone_c => true)
    completed(assign(%w[C], @ids.fetch("F-2")))
    extraction = extract
    assert_includes fans(extraction).map { |row| row.values_at("item_id", "zone_id") },
                    [@ids.fetch("F-2"), zone_id("C")]
    assert_empty notes(extraction)
    assert_empty preflight_rows
  end

  def test_an_unserved_fan_a_left_out_zone_and_two_segments_are_noted_and_never_block
    reference(:segment_b => "Annex")
    spare = create("name" => "F-9")
    extraction = extract
    assert_equal [zone_id("A"), zone_id("B")],
                 fans(extraction).select { |row| row.fetch("item_id") == @ids.fetch("F-1") }
                                 .map { |row| row.fetch("zone_id") }.sort, "F-1 is written to both Segments' Rooms"
    found = notes(extraction)
    assert_includes found, ["mechanical.item_unserved", spare]
    assert_includes found, ["mechanical.item_across_segments", @ids.fetch("F-1")]
    assert_match(/in 2 Building Segments \(Annex, Main\); each Segment's model carries the whole Fan/,
                 extraction.findings.find { |row| row["code"] == "mechanical.item_across_segments" }.fetch("message"))
    assert_equal found.sort, preflight_rows.map { |row| row.values_at("code", "object_id") }.sort
    assert(preflight_rows.none? { |row| row.fetch("blocks_export") })
    locate = preflight_rows.find { |row| row.fetch("object_id") == spare }.fetch("locate")
    assert_equal({ "name" => M::Locate::NAME, "params" => { "fan_ids" => [spare] } }, locate)

    completed(invoke("ph_composer.zones.update_field", "field" => "building_segment", "value" => nil,
                                                       "targets" => [zone_target("Zone B")]))
    extraction = extract
    assert_equal [zone_id("A")], fans(extraction).map { |row| row.fetch("zone_id") }.uniq
    assert_includes notes(extraction), ["mechanical.zone_left_out", @ids.fetch("F-1")]
    refute_includes notes(extraction).map(&:first), "mechanical.item_across_segments"
    assert_equal notes(extraction).sort, preflight_rows.map { |row| row.values_at("code", "object_id") }.sort,
                 "the preflight lists what the export notes"
    assert_includes preflight_rows.map { |row| row.values_at("code", "section", "object_id", "blocks_export") },
                    ["mechanical.zone_left_out", X::SECTION, @ids.fetch("F-1"), false]
  end

  def test_a_zone_naming_a_missing_fan_blocks_the_export_and_the_preflight
    reference
    group = box_group("Zone B")
    record = PhComposer::Zones::ZONE_STORE.read(group)
    envelope = M::Serves::Payload::EXTENSION.envelope(M::Serves::EMPTY.merge(SLOT => ["fan_ZZZZZZZZZZZZ"]))
    PhComposer::Zones::ZONE_STORE.write(group, record.merge("extension_data" => { M::Serves::NAMESPACE => envelope }))
    error = assert_raises(PhComposer::Export::Blocked) { extract }
    assert_equal "mechanical.item_missing", error.code
    assert_match(/fan_ids on Zone “Zone B” names fan_ZZZZZZZZZZZZ, which is not in the Model/, error.message)
    assert_includes preflight_rows.map { |row| row.values_at("code", "object_id", "blocks_export") },
                    ["mechanical.item_missing", zone_id("B"), true]
  end

  def test_an_unreadable_fan_blocks_as_unreadable_and_its_zones_are_not_missing_one
    reference
    engine = PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
    two = @ids.fetch("F-2")
    engine.kind(M::FAN_KIND).store.write(@model, engine.find(M::FAN_KIND, two).merge("exhaust_type" => "fume"))
    assert_equal "record.unreadable", assert_raises(PhComposer::CodedError) { extract }.code
    rows = preflight_rows.map { |row| row.values_at("code", "object_id", "blocks_export") }
    assert_includes rows, ["record.unreadable", two, true]
    refute(rows.any? { |code, _id, _blocks| code == "mechanical.item_missing" }, rows.inspect)
  end

  def test_the_locate_command_opens_the_fans_table_narrowed_to_the_named_fan
    reference
    opened = []
    @session.define_singleton_method(:open_in_panel) { |owner, intent| opened << [owner, intent] }
    one = @ids.fetch("F-1")
    completed(API.view(:context => @context, :name => M::Locate::NAME, :params => { "fan_ids" => [one] }))
    assert_equal [["ph_composer.mechanical", { "fan_ids" => [one] }]], opened
  end

  def test_a_reserved_user_data_key_blocks_the_export_and_the_preflight
    reference
    one = @ids.fetch("F-1")
    completed(metadata(one, "ph_composer" => { "x" => 1 }))
    assert_equal "export.blocked", assert_raises(PhComposer::Export::Blocked) { extract }.code
    assert_includes preflight_rows.map { |row| row.values_at("code", "object_id", "blocks_export") },
                    ["export.blocked", one, true], "the preflight refuses what extraction refuses"
  end

  def test_the_privacy_allowlist_admits_only_the_declared_rows
    row = X::RESULT_FIELDS.fetch("fans").to_h { |key| [key, "x"] }
    result = { "schema_version" => 1, "run_id" => "r", "state" => "complete",
               "summary" => { "objects" => 1, "unavailable" => 0, "findings" => 0, "publishable" => true },
               "sections" => [], "findings" => [], X::SECTION => { "fans" => [row] } }
    assert PhComposer::Export::Privacy.validate!(result)
    error = assert_raises(PhComposer::CodedError) do
      PhComposer::Export::Privacy.validate!(result.merge(X::SECTION => { "fans" => [row.merge("model" => "x")] }))
    end
    assert_equal "export.privacy_undeclared", error.code
  end

  private

  # With `zone_c`, Zone C beside them in the Main Segment with no Space.
  def reference(segment_b: "Main", zone_c: false)
    @model.entities << box(1000, "A", "Zone A", "Main", [0, 5, 0, 4]) <<
      box(2000, "B", "Zone B", segment_b, [6, 10, 0, 4])
    @model.entities << box(3000, "C", "Zone C", "Main", [11, 15, 0, 4], :space => false) if zone_c
    adopt_zone_options
    create({ "name" => "F-1", "exhaust_type" => "kitchen_hood", "quantity" => 2, "exhaust_flow_rate_m3h" => 250.0,
             "annual_runtime_minutes" => 10_950.0, "norm_energy_demand_w" => 120.0 }, USER_DATA)
    create("name" => "F-2", "exhaust_type" => "dryer", "exhaust_flow_rate_m3h" => 100.0,
           "annual_runtime_minutes" => 6_000.0, "in_conditioned_space" => false)
    create("name" => "F-3", "exhaust_flow_rate_m3h" => 40.0, "annual_runtime_minutes" => 30_000.0,
           "norm_energy_demand_w" => 15.0, "annual_period_operation_khrs" => 2.5)
    completed(assign(%w[A B], @ids.fetch("F-1")))
    completed(assign(%w[A], @ids.fetch("F-2")))
    completed(assign(%w[A], @ids.fetch("F-3")))
  end

  def create(values, user_data = nil)
    params = { "values" => values }
    params["user_data"] = user_data if user_data
    @ids[values.fetch("name")] = completed(invoke("#{FANS}.create", params)).fetch("id")
  end

  def zone_id(letter)
    "zon_#{letter * 12}"
  end

  def assign(letters, item_id)
    invoke("#{SERVES}.assign", "zones" => letters.map { |letter| target(letter) }, "slot" => SLOT,
                               "item_id" => item_id)
  end

  def target(letter)
    row = query("#{SERVES}.all").fetch("zones").find { |zone| zone.fetch("zone_id") == zone_id(letter) }
    { "reference" => row.fetch("reference"), "expected_values" => row.fetch("slots") }
  end

  def zone_target(name)
    row = query("ph_composer.zones.all").fetch("zones").find { |zone| zone.dig("values", "name") == name }
    { "reference" => row.fetch("reference"), "expected_values" => row.fetch("values") }
  end

  def metadata(id, user_data)
    record = query("#{FANS}.all").fetch("records").find { |row| row.fetch("id") == id }
    invoke("ph_composer.records.update_metadata",
           "updates" => [{ "reference" => { "kind" => M::FAN_KIND, "id" => id }, "user_data" => user_data,
                           "expected_metadata" => record.slice("user_data", "extension_data") }])
  end

  def extract
    PhComposer::Export::Collection.build(@model, :run_id => "mechanical-fan-export")
  end

  def fans(extraction)
    extraction.document.dig("sections", X::SECTION, "records")
  end

  # This section's notes, as `[code, object_id]`.
  def notes(extraction)
    extraction.findings.select do |row|
      row.fetch("section") == X::SECTION && row.fetch("code").start_with?("mechanical.")
    end.map { |row| row.values_at("code", "object_id") }
  end

  # The Fan export's rows of the mechanical preflight.
  # The Fan section's preflight rows about the HBJSON, which the export notes match; `exporters` gives instead
  # those about the exporters' files alone, which the export never notes.
  def preflight_rows(exporters: false)
    rows = completed(API.query(:context => @context, :name => M::Preflight::NAME, :params => {})).fetch("findings")
    rows.select { |row| row.fetch("section") == X::SECTION && row.key?("exporters") == exporters }
  end

  # The document with the ids each run mints renumbered by name: Building Segments and every fan, so the golden
  # compares.
  def stable(document)
    fixed = {}
    segments = query("ph_composer.zones.options.all").fetch("building_segments").map do |row|
      [row.dig("values", "name"), row.fetch("id")]
    end
    (segments + @ids.to_a).sort.each_with_index do |(_name, id), index|
      fixed[id] = format("#{id[0, 3]}_FIXED%<number>07d", :number => index + 1)
    end
    pattern = /(?<![A-Za-z0-9])(?:bsg|fan)_[A-Za-z0-9]{12}(?![A-Za-z0-9])/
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
