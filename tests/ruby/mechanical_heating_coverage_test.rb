# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/box_zone_fixtures"
require_relative "../support/climate_fixtures"
require_relative "../support/construction_export_fixtures"
require_relative "../support/space_fixtures"
require_relative "../support/zone_options"

# Each Building Segment's heating coverage. First the pure split: what the Electric Heaters leave the blended heat
# pump, as the decimals entered, and the findings. Then the whole path over Zones A and B in Main and Zone C in
# Annex, each Segment with the same heat pump model: EH-1 (10%) serves all three Zones and EH-2 (20%) Zone B, so
# Main's heat pump takes 70% and Annex's the 90% entered. The settings that hold the entered share also hold the heat
# pump's dehumidification: Main's is Phius's default and Annex's COP 1.5 is entered. The golden feeds the PHX round
# trip, which reads the numbers METr and WUFI-Passive get (tests/python/test_heating_coverage_phx_round_trip.py).
class MechanicalHeatingCoverageTest < PhComposerTestCase
  include BoxZoneFixtures
  include ConstructionExportFixtures
  include FixtureFiles
  include SpaceFixtures
  include ZoneOptionsSupport

  API = PhComposer::API
  M = PhComposer::Mechanical
  C = M::HeatingCoverage
  O = PhComposer::Zones::Options
  S = M::SegmentHeatPump
  READ = M::SegmentRegistration::HEAT_PUMP_READ
  CODE = M::Codes::SEGMENT_HEATING_COVERAGE
  PREFIX = "ph_composer.mechanical"
  DEHUMIDIFICATION = %w[used annual_cop cop_entered].freeze
  GOLDEN = File.join(TESTS_ROOT, "fixtures", "mechanical", "heating_coverage_extraction.json")
  ODU = { "name" => "ODU-A", "heating_cap_17f_kw" => 6.4, "heating_cap_47f_kw" => 7.3, "cop_17f" => 2.4,
          "cop_47f" => 3.9, "cooling_rating_mode" => "ieer", "cooling_cap_95f_kw" => 6.4, "ieer" => 20.0 }.freeze

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    @ids = {}
    @assembly_id = seed_export_construction
  end

  # ---------------------------------------------------------------- the split

  def test_the_heat_pump_takes_what_the_heaters_leave_as_decimals
    { [] => 1.0, [0.1] => 0.9, [0.1, 0.2] => 0.7, [0.1, 0.1, 0.1] => 0.7, [33.3 / 100] => 0.667, [0.07, 0.22] => 0.71,
      [0.3333333333] => 0.6666666667, [1.0] => 0.0, [1.0, 0.6] => 0.0 }.each do |heaters, left|
      assert_equal left, split(heaters).heat_pump, heaters.inspect
      assert_equal 1.0, split(heaters).total, heaters.inspect unless heaters.sum > 1.0
    end
  end

  def test_a_small_residue_is_reported_and_the_percentage_named_clears_it
    heater = 0.3333333333
    found = C.findings([split([heater], :entered => 0.666666667)])
    assert_match(/has 100\.00000003% of its space heating covered/, found.first.message)
    named = found.first.message[/Enter (\S+)% as/, 1]
    assert_equal "66.66666667", named
    assert_empty C.findings([split([heater], :entered => named.to_f / 100)])
    assert_empty C.findings([split([33.3 / 100, 33.3 / 100, 33.3 / 100], :entered => 0.1 / 100)])
  end

  def test_the_findings_say_what_covers_the_segment_and_what_to_change
    assert_empty C.findings([split([]), split([0.25]), split([0.25], :entered => 0.75), split([1.0], :pump => false),
                             split([1.0], :entered => 0.0)])
    rows = [split([0.25], :entered => 0.5), split([1.0, 0.6]), split([0.1], :pump => false), split([1.0])]
    found = C.findings(rows)
    assert_equal [[CODE, "bsg_main", false]], found.map { |row| [row.code, row.record_id, row.blocks] }.uniq
    assert_equal [
      "Building Segment Main has 75% of its space heating covered: its heat pump 50% as entered and its electric " \
      "heaters 25%. METr calculates only at 100%. Enter 75% as its heat pump's heating coverage, or leave that blank.",
      "Building Segment Main has 160% of its space heating covered: its heat pump 0% and its electric heaters 160%. " \
      "METr calculates only at 100%. Lower its Electric Heaters' Coverage.",
      "Building Segment Main has 10% of its space heating covered: its electric heaters 10%. METr calculates only at " \
      "100%. Change its Electric Heaters' Coverage so they add up to 100%, or serve its Zones with a heat pump.",
      "Building Segment Main's electric heaters cover 100% of its space heating, so its heat pump exports with none. " \
      "Lower its Electric Heaters' Coverage if the heat pump heats it."
    ], found.map(&:message)
  end

  # ---------------------------------------------------------------- the whole path

  def test_each_segment_exports_its_own_split_and_owns_the_golden
    reference
    completed(save("Annex", 0.9, "dehumidification_cop" => 1.5))
    extraction = extract
    assert_equal({ "Main" => 0.7, "Annex" => 0.9 }, heat_pump_shares(extraction))
    assert_equal({ "Main" => [true, 1.2, false], "Annex" => [true, 1.5, true] }, dehumidification(extraction))
    cooling = extraction.document.dig("sections", M::HeatPumpExport::SECTION, "records").map { |row| row["cooling"] }
    assert_equal [1.0], cooling.map { |row| row.fetch("percent_coverage") }.uniq, "heaters take nothing from cooling"
    assert_empty coverage_rows
    assert_empty notes(extraction)
    blended = query("#{PREFIX}.heat_pumps.blended").fetch("segments").to_h do |row|
      [row.fetch("segment"), [row.fetch("building_segment_id"), row.fetch("heating_coverage"),
                              row.dig("result", "energy_model", "heating_coverage")]]
    end
    main = { "electric_heaters" => 0.3, "automatic" => 0.7, "entered" => nil, "heat_pump" => 0.7, "total" => 1.0 }
    annex = { "electric_heaters" => 0.1, "automatic" => 0.9, "entered" => 0.9, "heat_pump" => 0.9, "total" => 1.0 }
    assert_equal({ "Main" => [segment_id("Main"), main, 0.7], "Annex" => [segment_id("Annex"), annex, 0.9] }, blended)
    write_or_compare(GOLDEN, stable(extraction.document))
  end

  def test_an_entered_share_is_saved_read_undone_and_refused_out_of_range
    reference
    main = segment_id("Main")
    assert_equal({ "id" => main, "values" => S::DEFAULTS, "stored" => false, "extension_status" => nil },
                 query(READ, "id" => main))
    [1.2, -0.1, "0.5"].each do |value|
      assert_equal %w[refused validation.failed], save("Main", value).values_at("status", "code"), value.inspect
    end
    operations = @model.operations.length
    completed(save("Main", 0.5))
    assert_equal operations + 1, @model.operations.length
    assert_equal({ "id" => main, "values" => S::DEFAULTS.merge("heating_coverage" => 0.5), "stored" => true,
                   "extension_status" => "understood" }, query(READ, "id" => main))
    assert_equal [[CODE, main, false]], coverage_rows.map { |row| row.values_at("code", "object_id", "blocks_export") }
    extraction = extract
    assert_equal 0.5, heat_pump_shares(extraction).fetch("Main"), "exported as entered"
    assert_equal coverage_rows.map { |row| row.fetch("message") }, notes(extraction)
    found = query("#{PREFIX}.heat_pumps.blended").fetch("findings")
    assert_equal [[CODE, "warning", main]], found.map { |row| row.values_at("code", "severity", "object_id") }
    @model.undo
    assert_empty coverage_rows
  end

  def test_dehumidification_is_turned_off_undone_and_refused_out_of_range
    reference
    main = segment_id("Main")
    [{ "dehumidification" => "on" }, { "dehumidification" => nil }, { "dehumidification_cop" => 0 },
     { "dehumidification_cop" => 20.1 }, { "dehumidification_cop" => "1.2" }, { "useful_heat_loss" => true }]
      .each do |fields|
      assert_equal %w[refused validation.failed], save("Main", nil, fields).values_at("status", "code"), fields.inspect
    end
    assert_equal false, query(READ, "id" => main).fetch("stored")

    completed(save("Main", nil, "dehumidification" => false, "dehumidification_cop" => 20))
    assert_equal({ "Main" => [false, 20.0, true], "Annex" => [true, 1.2, false] }, dehumidification(extract))
    blended = query("#{PREFIX}.heat_pumps.blended").fetch("segments").to_h do |row|
      [row.fetch("segment"), row.dig("result", "export", "dehumidification").values_at(*DEHUMIDIFICATION)]
    end
    assert_equal dehumidification(extract), blended, "the Blended result gives what the export writes"
    @model.undo
    assert_equal [true, 1.2, false], dehumidification(extract).fetch("Main")
  end

  def test_settings_stored_before_dehumidification_stay_understood_and_export_the_default
    reference
    main = segment_id("Main")
    stored = O::SEGMENTS.store.read(@model, main)
    envelope = { "schema_version" => 1, "payload" => { "heating_coverage" => 0.7 } }
    O::SEGMENTS.store.write(@model, stored.merge("extension_data" => { S::NAMESPACE => envelope }))
    assert_equal [S::DEFAULTS.merge("heating_coverage" => 0.7), true, "understood"],
                 query(READ, "id" => main).values_at("values", "stored", "extension_status")
    extraction = extract
    assert_equal 0.7, heat_pump_shares(extraction).fetch("Main")
    assert_equal [true, 1.2, false], dehumidification(extraction).fetch("Main")
  end

  def test_a_payload_this_version_cannot_read_blocks_the_export_and_reads_as_automatic
    reference
    main = segment_id("Main")
    stored = O::SEGMENTS.store.read(@model, main)
    envelope = S::EXTENSION.envelope("heating_coverage" => 2)
    O::SEGMENTS.store.write(@model, stored.merge("extension_data" => { S::NAMESPACE => envelope }))
    assert_equal [S::DEFAULTS, false, "invalid"],
                 query(READ, "id" => main).values_at("values", "stored", "extension_status")
    blocking = completed(API.export_preflight(:context => @context)).fetch("findings")
                                                                    .select { |row| row.fetch("blocks_export") }
    assert_equal [[main, "extension.invalid"]], blocking.map { |row| row.values_at("object_id", "code") }
    assert_equal "extension.invalid", assert_raises(PhComposer::Export::Blocked) { extract }.code
  end

  def test_an_unreadable_segment_record_blocks_the_export_and_leaves_the_blended_result_readable
    reference
    stored = O::SEGMENTS.store.read(@model, segment_id("Main"))
    O::SEGMENTS.store.write(@model, stored.merge("schema_version" => "x"))
    assert_equal 2, query("#{PREFIX}.heat_pumps.blended").fetch("segments").length
    blocking = completed(API.export_preflight(:context => @context)).fetch("findings")
                                                                    .select { |row| row.fetch("blocks_export") }
    assert_includes blocking.map { |row| row.fetch("code") }, "record.unreadable"
    refute_includes blocking.map { |row| row.fetch("section") }, M::HeatPumpExport::SECTION
  end

  def test_a_segment_with_no_exported_heat_pump_is_checked_over_its_heaters_alone
    reference(:climate => false)
    assert_equal [[segment_id("Annex"), "10%"], [segment_id("Main"), "30%"]].sort,
                 coverage_rows.map { |row| [row.fetch("object_id"), row.fetch("message")[/has (\S+)/, 1]] }.sort
    assert_empty query("#{PREFIX}.heat_pumps.blended").fetch("findings").select { |row| row.fetch("code") == CODE }
  end

  def test_the_report_gives_each_segments_shares_with_each_device_once
    pump = { "segment" => "Main", "system_identifier" => "hp", "percent_coverage" => 0.7 }
    heater = { "segment" => "Main", "identifier" => "eh-1", "percent_coverage" => 0.1 }
    rows = [heater, heater, heater.merge("identifier" => "eh-2", "percent_coverage" => 0.2),
            heater.merge("segment" => "Annex")]
    html = M::HeatingReport.report(result([pump, pump], rows), "ip").first
    assert_includes html, "<tr><td>Annex</td><td>None</td><td>10%</td><td>10%</td></tr>"
    assert_includes html, "<tr><td>Main</td><td>70%</td><td>30%</td><td>100%</td></tr>"
    assert_empty M::HeatPumpExport.report(result([], []), "ip")
  end

  def test_the_report_says_what_each_heat_pump_dehumidifies_at
    pump = { "system_identifier" => "a", "segment" => "Annex", "cooling_used" => true, "dehumidification_used" => true,
             "dehumidification_cop" => 1.2, "dehumidification_cop_entered" => false, "percent_coverage" => 1.0 }
    pumps = [pump.merge("system_identifier" => "m", "segment" => "Main", "dehumidification_cop_entered" => true,
                        "dehumidification_cop" => 1.5), pump, pump,
             pump.merge("system_identifier" => "o", "segment" => "Offices", "dehumidification_used" => false),
             pump.merge("system_identifier" => "p", "segment" => "Plant", "dehumidification_used" => false,
                        "cooling_used" => false)]
    html = M::HeatPumpExport.report(result(pumps, []), "ip").last
    assert_includes html, "<tr><td>Annex</td><td>On</td><td>1.2 (Phius default)</td></tr>" \
                          "<tr><td>Main</td><td>On</td><td>1.5</td></tr>" \
                          "<tr><td>Offices</td><td>Off</td><td></td></tr>" \
                          "<tr><td>Plant</td><td>None, its heat pump does not cool</td><td></td></tr>"
  end

  private

  def split(heaters, entered: nil, pump: true)
    C.row(:segment => "Main", :segment_id => "bsg_main", :electric_heaters => C.sum(heaters), :entered => entered,
          :heat_pump => pump)
  end

  # The result view the heat pump export's report reads.
  def result(pumps, heaters)
    contributor = PhComposer::Registry.current.export_contributors.fetch(M::HeatPumpExport::SECTION)
    sections = { M::HeatPumpExport::SECTION => { "heat_pumps" => pumps },
                 M::ElectricHeaterExport::SECTION => { "electric_heaters" => heaters } }
    PhComposer::Export::ResultView.new(sections, contributor)
  end

  def reference(climate: true)
    @model.entities << box(1000, "A", "Zone A", "Main", [0, 5, 0, 4]) <<
      box(2000, "B", "Zone B", "Main", [6, 10, 0, 4]) << box(3000, "C", "Zone C", "Annex", [11, 15, 0, 4])
    adopt_zone_options
    enter_climate if climate
    create("heat_pumps.outdoor_equipment", ODU)
    create("heat_pumps.indoor_equipment", "name" => "IDU-1")
    %w[1 2].each do |unit|
      create("heat_pumps.outdoor_units", "name" => "HP-#{unit}", "outdoor_equipment_id" => @ids.fetch("ODU-A"))
      create("heat_pumps.indoor_units", "name" => "HP-#{unit}.1", "indoor_equipment_id" => @ids.fetch("IDU-1"),
                                        "outdoor_unit_id" => @ids.fetch("HP-#{unit}"))
    end
    create("electric_heaters", "name" => "EH-1", "percent_coverage" => 0.1)
    create("electric_heaters", "name" => "EH-2", "percent_coverage" => 0.2)
    assign(%w[A B], "hp_indoor_unit_ids", "HP-1.1")
    assign(%w[C], "hp_indoor_unit_ids", "HP-2.1")
    assign(%w[A B C], "heater_ids", "EH-1")
    assign(%w[B], "heater_ids", "EH-2")
  end

  def enter_climate
    values = ClimateFixtures.sparse_values
    values["monthly"]["air_c"] = [-2.0, -1.0, 3.0, 9.0, 15.0, 20.0, 23.0, 22.0, 18.0, 12.0, 6.0, 0.0]
    completed(invoke("ph_composer.climate.climate.enter_values", "values" => values))
    completed(invoke("ph_composer.climate.design_temperatures.update",
                     "values" => { "heating_99_c" => -10.0, "cooling_1_c" => 35.0 },
                     "expected_values" => { "heating_99_c" => nil, "cooling_1_c" => nil }))
  end

  def create(prefix, values)
    @ids[values.fetch("name")] = completed(invoke("#{PREFIX}.#{prefix}.create", "values" => values)).fetch("id")
  end

  def assign(letters, slot, item)
    rows = query("#{PREFIX}.serves.all").fetch("zones")
    targets = letters.map do |letter|
      row = rows.find { |zone| zone.fetch("zone_id") == "zon_#{letter * 12}" }
      { "reference" => row.fetch("reference"), "expected_values" => row.fetch("slots") }
    end
    completed(invoke("#{PREFIX}.serves.assign", "zones" => targets, "slot" => slot, "item_id" => @ids.fetch(item)))
  end

  def save(name, share, dehumidification = {})
    all = query("#{O::PREFIX}.all")
    row = all.fetch("building_segments").find { |candidate| candidate.dig("values", "name") == name }
    default_id = all.fetch("default_segment_id")
    values = row.fetch("values").slice("name", "colour")
    invoke(O::SegmentSettings::SAVE, "id" => row.fetch("id"), "values" => values, "expected_values" => values,
                                     "default" => default_id == row.fetch("id"),
                                     "expected_default_segment_id" => default_id,
                                     "extension_payloads" => {
                                       S::NAMESPACE => { "heating_coverage" => share }.merge(dehumidification)
                                     },
                                     "expected_extension_data" => row.fetch("extension_data", {}))
  end

  def segment_id(name)
    query("#{O::PREFIX}.all").fetch("building_segments").find { |row| row.dig("values", "name") == name }.fetch("id")
  end

  def extract
    PhComposer::Export::Collection.build(@model, :run_id => "mechanical-heating-coverage")
  end

  def heat_pump_shares(extraction)
    extraction.document.dig("sections", M::HeatPumpExport::SECTION, "records")
              .to_h { |row| row.values_at("segment", "percent_coverage") }
  end

  # Each Segment's exported dehumidification, as DEHUMIDIFICATION lists it.
  def dehumidification(extraction)
    extraction.document.dig("sections", M::HeatPumpExport::SECTION, "records").to_h do |row|
      [row.fetch("segment"), row.fetch("dehumidification").values_at(*DEHUMIDIFICATION)]
    end
  end

  def notes(extraction)
    extraction.findings.select { |row| row.fetch("code") == CODE }.map { |row| row.fetch("message") }
  end

  def coverage_rows
    completed(API.query(:context => @context, :name => M::Preflight::NAME, :params => {})).fetch("findings")
                                                                                          .select do |row|
      row.fetch("code") == CODE
    end
  end

  # The document with the ids each run mints renumbered by name, so the golden compares.
  def stable(document)
    segments = query("#{O::PREFIX}.all").fetch("building_segments").map do |row|
      [row.dig("values", "name"), row.fetch("id")]
    end
    fixed = (segments + @ids.to_a).sort.each_with_index.to_h do |(_name, id), index|
      [id, format("#{id[0, 3]}_FIXED%<number>07d", :number => index + 1)]
    end
    pattern = /(?<![A-Za-z0-9])(?:bsg|hpo|hpi|hou|hiu|ehr)_[A-Za-z0-9]{12}(?![A-Za-z0-9])/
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
