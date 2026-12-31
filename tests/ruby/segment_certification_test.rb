# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/construction_export_fixtures"
require_relative "../support/zone_options"

# Phius certification on Building Segments, over a synthetic model of three separate box Zones, Living and
# Kitchen in House and Annex in ADU, and a third Segment, Spare, that no Zone names. The settings are the
# certification feature's extension on each Segment record, saved through Zones' settings Save; a Segment's
# settings go with it on delete and a merge keeps the survivor's only. At export the feature claims them on the
# Segment kind: Zones' section hands over those of the Segments an exported Zone names, so a required extension
# exports instead of blocking, and each exported Segment gets one record with the defaults applied. The golden
# feeds the PHX round trip (tests/python/test_certification_phx_round_trip.py): House leaves its performance limits to
# METr to calculate from climate data and the ADU enters four distinct ones.
class SegmentCertificationTest < PhComposerTestCase
  include ConstructionExportFixtures
  include FixtureFiles
  include ZoneOptionsSupport

  API = PhComposer::API
  Z = PhComposer::Zones
  O = Z::Options
  C = PhComposer::Certification
  NAMESPACE = C::Segment::NAMESPACE
  SECTION = C::SegmentExport::SECTION
  ZONES = Z::ExportProjection::SECTION
  FIXTURE = File.join(TESTS_ROOT, "fixtures", "segments", "certification_extraction.json")
  CHOICES = File.join(TESTS_ROOT, "fixtures", "segments", "certification_choices.json")
  F = C::EnergyFactors
  # The factor fields of a Segment that uses its program's.
  PROGRAM_FACTORS = F::FIELDS.to_h { |field| [field, nil] }.freeze
  L = C::Limits
  # The limits of a Segment that enters none.
  NO_LIMITS = L::DEFAULTS
  # Four distinct space conditioning limits, so a swapped key shows, each with its note, and a source energy limit for
  # each category: the ADU, non-residential, exports the one per floor area.
  ENTERED_LIMITS = NO_LIMITS.merge(
    "heating_demand_kwh_m2" => 20.8, "cooling_demand_kwh_m2" => 12.3, "heating_load_w_m2" => 17.0,
    "cooling_load_w_m2" => 9.1, "source_energy_kwh_person" => 4100.0, "source_energy_kwh_m2" => 120.0,
    "heating_demand_note" => "Synthetic calculator run", "cooling_demand_note" => "Synthetic calculator run",
    "heating_load_note" => "Synthetic calculator run", "cooling_load_note" => "Synthetic calculator run",
    "source_energy_per_person_note" => "Synthetic source energy letter",
    "source_energy_per_floor_area_note" => "Synthetic source energy letter"
  ).freeze
  HOUSE = { "certified" => true, "category" => "residential", "program" => "phius_2018_zero", "use" => "other",
            "status" => "complete", "type" => "mixed", "number_of_floors" => 4 }
          .merge(PROGRAM_FACTORS, NO_LIMITS).freeze
  ADU = { "certified" => true, "category" => "non_residential", "program" => "phius_2021_zero", "use" => "school",
          "status" => "under_construction", "type" => "retrofit", "number_of_floors" => 2 }
        .merge(PROGRAM_FACTORS, ENTERED_LIMITS, "electricity_source_energy" => 1.9, "lpg_co2e_g_kwh" => 260.5,
                                                "energy_factor_source" => "Synthetic utility letter").freeze
  SPARE = { "certified" => true, "category" => "non_residential", "program" => "phius_2015",
            "use" => "office_administrative", "status" => "complete", "type" => "retrofit", "number_of_floors" => 3 }
          .merge(PROGRAM_FACTORS, NO_LIMITS).freeze
  # House in the golden: limits typed and then left to METr, so the typed ones stay in the Model.
  HOUSE_CALCULATED = HOUSE.merge(ENTERED_LIMITS, L::FROM => L::CLIMATE_DATA).freeze

  EXPORTED = (C::SegmentExport::VALUES + [C::SegmentExport::FACTORS, F::NOTE, L::FROM,
                                          C::SegmentExport::LIMITS]).freeze
  READ_FIELDS = %w[id values stored extension_status].freeze

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    @assembly_id = seed_export_construction
  end

  # ---------------------------------------------------------------- the extension

  def test_the_choices_the_translation_and_the_section_map_are_these
    write_or_compare(CHOICES, { "choices" => C::Segment::CHOICES, "defaults" => C::Segment::DEFAULTS,
                                "programs" => C::Program::ALL.transform_values(&:to_h),
                                "factors" => { "common" => F::COMMON, "not_published" => F::NOT_PUBLISHED },
                                "limits" => { "from" => L::FROM_CHOICES,
                                              "space_conditioning" => L::SPACE_CONDITIONING.map(&:to_h),
                                              "source_energy" => L::SOURCE_ENERGY.transform_values(&:to_h) } })
    assert_equal C::Program::ALL.keys, C::Segment::CHOICES.fetch("program")
    assert_equal C::Segment::FIELDS, C::Segment::DEFAULTS.keys
    assert(C::Segment::CHOICES.all? { |field, values| values.include?(C::Segment::DEFAULTS.fetch(field)) })
  end

  def test_a_segment_reads_the_defaults_until_saved_then_its_values_in_one_undo_step
    reference
    house = segment_id("House")
    assert_equal({ "id" => house, "values" => C::Segment::DEFAULTS, "stored" => false, "extension_status" => nil,
                   "energy_factors" => F.rows(C::Segment::DEFAULTS), "limits" => L.rows(C::Segment::DEFAULTS) },
                 query(C::READ, "id" => house))
    operations = @model.operations.length

    assert_equal [NAMESPACE], completed(save(house, HOUSE)).fetch("namespaces")

    assert_equal operations + 1, @model.operations.length
    assert_equal({ "id" => house, "values" => HOUSE, "stored" => true, "extension_status" => "understood",
                   "energy_factors" => F.rows(HOUSE), "limits" => L.rows(HOUSE) }, query(C::READ, "id" => house))
    rename(house, "Main")
    assert_equal HOUSE, query(C::READ, "id" => house).fetch("values"), "a rename keeps the settings"
    @model.undo
    @model.undo
    assert_equal false, query(C::READ, "id" => house).fetch("stored")
  end

  def test_a_partial_or_unknown_payload_refuses_and_writes_nothing
    reference
    house = segment_id("House")
    revision = @session.revision
    [HOUSE.merge("certified" => "yes"), HOUSE.merge("certified" => nil),
     HOUSE.merge("program" => "phius_2099_core"), HOUSE.reject { |field, _| field == "type" },
     HOUSE.merge("note" => "x"), HOUSE.merge("number_of_floors" => 0), HOUSE.merge("number_of_floors" => 2.5),
     HOUSE.merge("number_of_floors" => "3"), HOUSE.merge("electricity_source_energy" => 0),
     HOUSE.merge("natural_gas_co2e_g_kwh" => -1), HOUSE.merge("lpg_source_energy" => "1.1"),
     HOUSE.merge("energy_factor_source" => 3), HOUSE.merge("limits_from" => "calculator"),
     HOUSE.merge("limits_from" => nil), HOUSE.merge("heating_load_w_m2" => -1),
     HOUSE.merge("cooling_demand_kwh_m2" => "15"),
     HOUSE.merge("source_energy_per_person_note" => 4)].each do |payload|
      outcome = save(house, payload)
      assert_equal %w[refused validation.failed], outcome.values_at("status", "code"), outcome.inspect
    end
    assert_equal revision, @session.revision
    assert_equal false, query(C::READ, "id" => house).fetch("stored")
    assert_equal "target.not_found", API.query(:context => @context, :name => C::READ,
                                               :params => { "id" => "bsg_Ab12Cd34Ef56" }).fetch("code")
  end

  # Settings stored before the number of floors, the factors and the limits existed hold the five choices alone.
  def test_a_payload_with_the_five_choices_alone_is_understood_and_reads_null_for_the_rest
    reference
    house = segment_id("House")
    completed(save(house, HOUSE.slice(*C::Segment::CHOICES.keys)))

    read = query(C::READ, "id" => house)
    assert_equal "understood", read.fetch("extension_status")
    assert_equal HOUSE.merge("number_of_floors" => nil), read.fetch("values"), "the limits read as entered, none"
    assert_empty preflight.select { |row| row.fetch("blocks_export") }
    row = extract.document.dig("sections", SECTION, "records").find { |record| record.fetch("id") == house }
    assert_nil row.fetch("number_of_floors")
  end

  def test_the_settings_go_with_a_deleted_segment_and_a_merge_keeps_the_survivors_only
    reference
    house, adu, spare = %w[House ADU Spare].map { |name| segment_id(name) }
    completed(save(house, HOUSE))
    completed(save(adu, ADU))
    completed(save(spare, SPARE))

    removed = completed(invoke("#{O::PREFIX}.remove", "collection" => "building_segment", "id" => spare))
    assert_equal [{ "id" => spare, "namespaces" => [NAMESPACE] }], removed.fetch("removed_extensions")
    @model.undo
    assert_equal SPARE, query(C::READ, "id" => spare).fetch("values"), "Undo restores them"

    merged = completed(invoke("#{O::PREFIX}.merge", "collection" => "building_segment", "id" => adu,
                                                    "target_id" => house))
    assert_equal [{ "id" => adu, "namespaces" => [NAMESPACE] }], merged.fetch("removed_extensions")
    assert_equal HOUSE, query(C::READ, "id" => house).fetch("values")
    refute_includes O::SEGMENTS.store.ids(@model), adu
  end

  # ---------------------------------------------------------------- export

  def test_export_writes_each_exported_segment_and_leaves_an_empty_segments_settings_home
    reference
    completed(save(segment_id("House"), HOUSE))
    completed(save(segment_id("Spare"), SPARE))

    findings = preflight
    assert_empty findings.select { |row| row.fetch("blocks_export") }, findings.inspect

    extraction = extract
    records = extraction.document.dig("sections", SECTION, "records")
    by_name = records.to_h { |row| [segment_name(row.fetch("id")), row] }
    assert_equal %w[ADU House], by_name.keys.sort, "one record per Segment, two Zones in House"
    assert_equal 2, records.length
    assert_equal C::SegmentExport.exported_values(HOUSE), by_name.fetch("House").slice(*EXPORTED)
    assert_equal C::SegmentExport.exported_values(C::Segment::DEFAULTS), by_name.fetch("ADU").slice(*EXPORTED),
                 "no settings, the defaults"
    zones = extraction.document.dig("sections", ZONES, "records")
    assert_equal zones.map { |row| row.fetch("building_segment_export_identifier") }.uniq.sort,
                 records.map { |row| row.fetch("export_identifier") }.sort
    refute_includes JSON.generate(extraction.document), "phius_2015", "Spare's settings stay in the Model"
    completed(save(segment_id("ADU"), ADU))
    completed(save(segment_id("House"), HOUSE_CALCULATED))
    write_or_compare(FIXTURE, stable(extract.document))
  end

  # House's Living and Kitchen are on two Levels; the ADU's one Zone is on one.
  def test_the_preflight_warns_where_zones_are_on_several_levels_and_no_number_of_floors_is_entered
    reference(:kitchen_level => "L2")
    house = segment_id("House")
    levels = query("#{O::PREFIX}.all").fetch("building_segments").to_h do |row|
      [row.dig("values", "name"), row.dig("usage", "levels")]
    end
    assert_equal({ "ADU" => 1, "House" => 2, "Spare" => 0 }, levels)

    rows = floors_rows
    assert_equal [[house, SECTION, false]], rows.map { |row| row.values_at("object_id", "section", "blocks_export") }
    assert_match(/House has no number of floors, so it exports as 1, and its Zones are on 2 Levels/,
                 rows.first.fetch("message"))

    completed(save(house, HOUSE.merge("number_of_floors" => 1)))
    assert_empty floors_rows, "an entered number is the user's, whatever the Levels"
  end

  def test_the_preflight_leaves_out_zones_with_no_level
    reference(:kitchen_level => nil)
    assert_empty floors_rows
  end

  def test_an_uncertified_segment_saves_and_suppresses_certification_preflight_warnings
    reference(:kitchen_level => "L2")
    house = segment_id("House")
    completed(save(house, SPARE.merge("certified" => false, "number_of_floors" => nil)))

    assert_equal false, query(C::READ, "id" => house).dig("values", "certified")
    assert_empty floors_rows.select { |row| row.fetch("object_id") == house }
    assert_empty factor_rows.select { |row| row.fetch("object_id") == house }
    assert_empty limit_rows.select { |row| row.fetch("object_id") == house }
    row = export_record(house)
    assert_equal false, row.fetch("certified")
  end

  # PHX writes a case per certified Segment and refuses a model with none, so both exporters are blocked and the
  # HBJSON is not.
  # Spare is certified, but no exported Zone names it.
  def test_a_model_with_no_exported_certified_segment_blocks_both_exporters_and_not_the_hbjson
    reference
    completed(save(segment_id("House"), HOUSE.merge("certified" => false)))
    assert_empty none_certified_rows, "the ADU is still certified"

    completed(save(segment_id("ADU"), ADU.merge("certified" => false)))
    row, *rest = none_certified_rows
    assert_empty rest
    assert_equal [SECTION, nil, false, %w[metr wufi]], row.values_at("section", "object_id", "blocks_export", "blocks")
    assert_match(/Check Included in Passive House certification/, row.fetch("message"))
    refute row.key?("exporters"), "the HBJSON export warns of it too"
    assert_equal false, export_record(segment_id("ADU")).fetch("certified")
  end

  # WUFI-Passive has no Phius 2024 program, so its file alone names the 2021 one of the same level. A Segment that is
  # not certified has no case in it.
  def test_a_phius_2024_program_warns_about_the_wufi_passive_file_alone
    reference
    house = segment_id("House")
    adu = segment_id("ADU")
    completed(save(house, HOUSE.merge("program" => "phius_2024_core")))
    completed(save(adu, ADU.merge("program" => "phius_2024_zero")))
    rows = program_rows.to_h { |row| [row.fetch("object_id"), row] }
    assert_equal [house, adu].sort, rows.keys.sort
    rows.each_value do |row|
      assert_equal [SECTION, false, nil, ["wufi"]], row.values_at("section", "blocks_export", "blocks", "exporters")
    end
    assert_equal "Building Segment House is on Phius 2024 CORE, which WUFI-Passive does not have. The WUFI-Passive " \
                 "file says Phius 2021 CORE, so WUFI-Passive checks source energy against the Phius 2021 target, " \
                 "not the Phius 2024 one.", rows.fetch(house).fetch("message")
    assert_includes rows.fetch(adu).fetch("message"), "The WUFI-Passive file says Phius 2021 ZERO"

    completed(save(house, HOUSE.merge("program" => "phius_2021_core")))
    completed(save(adu, ADU.merge("program" => "phius_2024_zero", "certified" => false)))
    assert_empty program_rows
  end

  # ---------------------------------------------------------------- the source energy and CO2e factors

  # What a Segment with nothing entered exports for grid electricity under each program.
  def test_grid_electricity_follows_the_program
    factors = C::Program::ALL.keys.to_h do |program|
      [program, F.rows(C::Segment::DEFAULTS.merge("program" => program)).first.fetch("source_energy")]
    end
    assert_equal({ "phius_2024_core" => 2.014, "phius_2024_zero" => 2.014, "phius_2021_core" => 1.832,
                   "phius_2021_zero" => 1.832, "phius_2018_core" => 2.8, "phius_2018_zero" => 2.8,
                   "phius_2018" => 2.8, "phius_2015" => 1.8 }, factors)
    others = F.rows(C::Segment::DEFAULTS).map { |row| row.values_at("fuel", "source_energy", "co2e_g_kwh") }
    assert_equal [["electricity", 1.832, 680.0], ["natural_gas", 1.1, 250.0], ["lpg", 1.1, 270.0]], others
  end

  def test_the_preflight_names_entered_factors_that_are_not_the_programs_and_follows_a_new_program
    reference
    house = segment_id("House")
    imperial = PhComposer::Units.from_display(73.28, :quantity => "co2e_factor", :system => "IP")
    entered = HOUSE.merge("program" => "phius_2021_core", "electricity_source_energy" => 1.832,
                          "natural_gas_co2e_g_kwh" => imperial)
    completed(save(house, entered))
    assert_empty factor_rows, "the program's own numbers, one entered in g/kBtu"

    completed(save(house, entered.merge("program" => "phius_2024_core", "natural_gas_co2e_g_kwh" => 73.28)))
    rows = factor_rows
    assert_equal [[C::FACTOR_MISMATCH, house, SECTION, false]],
                 rows.map { |row| row.values_at("code", "object_id", "section", "blocks_export") }
    assert_includes rows.first.fetch("message"), "grid electricity source energy factor 1.832 " \
                                                 "(Phius 2024 CORE: United States 2.014, Canada 1.96, Japan 2.77)"
    assert_includes rows.first.fetch("message"), "natural gas CO2e factor 73.28 g/kWh (Phius 2024 CORE: 250 g/kWh)"
    factor = extract.document.dig("sections", SECTION, "records").find { |row| row.fetch("id") == house }
                    .fetch("energy_factors").first
    assert_equal [1.832, true], factor.values_at("source_energy", "source_energy_entered"), "it exports as entered"
  end

  def test_a_factor_the_program_publishes_for_another_country_gets_no_warning
    reference
    completed(save(segment_id("House"), HOUSE.merge("electricity_source_energy" => 1.96)))
    assert_empty factor_rows
  end

  def test_a_program_with_no_published_factor_warns_until_one_is_entered
    reference
    house = segment_id("House")
    completed(save(house, SPARE))
    assert_equal([[C::FACTOR_NOT_PUBLISHED, house]], factor_rows.map { |row| row.values_at("code", "object_id") })
    completed(save(house, SPARE.merge("electricity_source_energy" => 3.1)))
    assert_empty factor_rows
  end

  def test_a_source_note_that_names_a_file_location_stays_in_the_model
    reference
    house = segment_id("House")
    completed(save(house, ADU.merge("energy_factor_source" => "/Volumes/jobs/letter.pdf")))
    record = extract.document.dig("sections", SECTION, "records").find { |row| row.fetch("id") == house }
    assert_equal F::NOTE_LEFT_OUT, record.fetch("energy_factor_source")
  end

  # ---------------------------------------------------------------- the performance limits

  def test_entered_limits_export_as_entered_and_blank_ones_as_honeybee_phs_defaults
    reference
    house = segment_id("House")
    completed(save(house, HOUSE.merge("heating_demand_kwh_m2" => 20.8, "heating_demand_note" => "Calculator",
                                      "cooling_load_note" => "a note on a blank limit")))

    rows = query(C::READ, "id" => house).fetch("limits")
    assert_equal [["heating_demand", 20.8, true, "Calculator"], ["cooling_demand", 15.0, false, nil],
                  ["heating_load", 10.0, false, nil], ["cooling_load", 10.0, false, nil],
                  ["source_energy_per_person", nil, false, nil]],
                 rows.map { |row| row.values_at("limit", "value", "entered", "note") }
    record = export_record(house)
    assert_equal ["entered", rows], record.values_at(L::FROM, C::SegmentExport::LIMITS)
  end

  def test_limits_left_to_metr_export_no_value_and_keep_the_typed_ones_in_the_model
    reference
    house = segment_id("House")
    completed(save(house, HOUSE_CALCULATED))

    assert_equal HOUSE_CALCULATED, query(C::READ, "id" => house).fetch("values")
    limits = export_record(house).fetch(C::SegmentExport::LIMITS)
    assert_equal [[nil, false]] * 4, limits.first(4).map { |row| row.values_at("value", "entered") }
    assert_equal ["source_energy_per_person", 4100.0, true], limits.last.values_at("limit", "value", "entered"),
                 "METr has no source energy limit to calculate, so it stays as entered"
  end

  def test_the_source_energy_limit_follows_the_category_and_a_note_naming_a_file_stays_in_the_model
    reference
    house = segment_id("House")
    completed(save(house, ADU.merge("source_energy_per_floor_area_note" => "/Volumes/jobs/calculator.pdf",
                                    "source_energy_per_person_note" => "Letter")))
    source = export_record(house).fetch(C::SegmentExport::LIMITS).last
    assert_equal ["source_energy_per_floor_area", 120.0, L::NOTE_LEFT_OUT],
                 source.values_at("limit", "value", "note")
  end

  def test_the_preflight_warns_on_blank_limits_and_on_limits_left_to_metr
    reference
    house = segment_id("House")
    adu = segment_id("ADU")
    completed(save(house, HOUSE.merge("heating_load_w_m2" => 17.0)))
    rows = limit_rows
    assert_equal [[C::LIMITS_NOT_ENTERED, adu, false], [C::LIMITS_NOT_ENTERED, house, false]].sort,
                 rows.map { |row| row.values_at("code", "object_id", "blocks_export") }.sort
    message = rows.find { |row| row.fetch("object_id") == house }.fetch("message")
    assert_includes message, "House has no annual heating demand, annual cooling demand, peak cooling load limit " \
                             "entered, so it exports honeybee-ph's default (annual heating demand 15 kWh/(m² yr); " \
                             "annual cooling demand 15 kWh/(m² yr); peak cooling load 10 W/m²)"

    completed(save(house, HOUSE.merge(ENTERED_LIMITS)))
    assert_equal [adu], limit_rows.map { |row| row.fetch("object_id") }, "the ADU enters none"
    completed(save(adu, ADU))
    assert_empty limit_rows

    completed(save(house, HOUSE_CALCULATED))
    rows = limit_rows
    assert_equal [[C::LIMITS_CALCULATED, house, false]],
                 rows.map { |row| row.values_at("code", "object_id", "blocks_export") }
    assert_includes rows.first.fetch("message"), "Building Segment House"
    assert_metr_recovery(rows.first.fetch("message"))
  end

  def test_only_metr_warns_about_climate_inputs_for_a_certified_segment
    reference
    house = segment_id("House")
    completed(save(house, HOUSE_CALCULATED))
    rows = limit_rows.select { |row| row.fetch("code") == C::LIMITS_CALCULATED }
    assert_equal [["metr"]], rows.map { |row| row["exporters"] }
    assert_empty PhComposer::Export.preflight_warnings(@session, rows), "HBJSON needs no METr inputs"
    assert_empty PhComposer::Export.exporter_warnings(rows, "wufi")
    assert_equal rows, PhComposer::Export.exporter_warnings(rows, "metr")

    completed(save(house, HOUSE_CALCULATED.merge("certified" => false)))
    refute limit_rows.any? { |row| row.fetch("object_id") == house }
  end

  LIMIT_ROWS = [{ "limit" => "heating_demand", "value" => 20.8, "entered" => true, "note" => "Run <1>" },
                { "limit" => "cooling_demand", "value" => 15.0, "entered" => false, "note" => nil },
                { "limit" => "heating_load", "value" => 17.0, "entered" => true, "note" => nil },
                { "limit" => "cooling_load", "value" => 10.0, "entered" => false, "note" => nil },
                { "limit" => "source_energy_per_person", "value" => 4100.0, "entered" => true,
                  "note" => "Letter" }].freeze

  def test_the_report_marks_defaults_and_explains_how_to_complete_pending_metr_limits
    calculated = LIMIT_ROWS.first(4).map { |row| row.merge("value" => nil, "entered" => false, "note" => nil) } +
                 [{ "limit" => "source_energy_per_floor_area", "value" => nil, "entered" => false, "note" => nil }]
    html = report(REPORT_ROW.merge("limits" => LIMIT_ROWS),
                  REPORT_ROW.merge("name" => "ADU", "limits_from" => "climate_data", "limits" => calculated))
    assert_includes html, "<th>Annual heating demand (kWh/(m² yr))</th>"
    assert_includes html, "<td>House &lt;1&gt;</td><td>20.8</td><td>15 (default)</td><td>17</td>" \
                          "<td>10 (default)</td><td>4100 kWh/(person yr)</td>"
    assert_includes html, "<td>ADU</td>#{'<td>Pending in METr</td>' * 4}<td>not entered</td>"
    assert_includes html, "Sources of the limits entered for House &lt;1&gt;: annual heating demand, Run &lt;1&gt;; " \
                          "source energy, Letter"
    assert_match(/House &lt;1&gt;: a limit marked default was not entered/, html)
    assert_includes html, "If you export to METr, space conditioning limits are pending for ADU"
    assert_metr_recovery(html)
    assert_includes html, "METr and WUFI-Passive have no field for the source energy limit"
    imperial = C::SegmentExport.report({ "building_segments" => [REPORT_ROW.merge("limits" => LIMIT_ROWS)] }, "ip").join
    assert_includes imperial, "<th>Peak heating load (Btu/(h ft²))</th>"
    assert_includes imperial, "<td>House &lt;1&gt;</td><td>6.59</td>"
  end

  REPORT_ROW = { "export_identifier" => "bseg_1", "name" => "House <1>", "certified" => true,
                 "program" => "7-PHIUS 2021 CORE",
                 "number_of_floors" => 4, "number_of_floors_entered" => true,
                 "energy_factors" => F.rows(C::Segment::DEFAULTS), "energy_factor_source" => nil,
                 "limits_from" => "entered", "limits" => L.rows(C::Segment::DEFAULTS) }.freeze

  def test_the_report_gives_each_program_and_number_of_floors_and_marks_one_not_entered
    html = report(REPORT_ROW, REPORT_ROW.merge("name" => "ADU", "certified" => false, "number_of_floors" => 1,
                                               "number_of_floors_entered" => false))
    assert_includes html, "<th>Certified</th>"
    assert_includes html, "<td>ADU</td><td>No</td><td>Phius 2021 CORE</td><td>1 (not entered)</td>"
    assert_includes html, "<td>House &lt;1&gt;</td><td>Yes</td><td>Phius 2021 CORE</td><td>4</td>"
    refute_includes html, "WUFI-Passive has no"
    refute_includes html, "Shared faces between Building Segments"
    assert_empty C::SegmentExport.report({}, "si")
  end

  def test_the_report_lists_shared_faces_between_building_segments
    adu_row = REPORT_ROW.merge("export_identifier" => "bseg_2", "name" => "ADU")
    shared = [{ "segment_a_export_identifier" => "bseg_1", "segment_b_export_identifier" => "bseg_2",
                "face_count" => 2, "gross_area_m2" => 24.0 }]
    both = C::SegmentExport.report({ "building_segments" => [REPORT_ROW, adu_row],
                                     "shared_segment_boundaries" => shared }, "si").join
    assert_includes both, "<h3>Shared faces between Building Segments</h3>"
    assert_includes both, "<th>Face pairs</th>"
    assert_includes both, "<th>Shared area (m²)</th>"
    assert_includes both, "<td>ADU / House &lt;1&gt;</td><td>2</td><td>24.00</td><td>Zone 1 (code 1)</td>" \
                          "<td>Excluded</td>"

    mixed = C::SegmentExport.report({ "building_segments" => [REPORT_ROW, adu_row.merge("certified" => false)],
                                      "shared_segment_boundaries" => shared }, "ip").join
    assert_includes mixed, "<th>Shared area (ft²)</th>"
    assert_includes mixed, "<td>ADU (not certified) / House &lt;1&gt;</td><td>2</td><td>258.33</td>" \
                           "<td>Space with the same inner conditions (code -3)</td><td>Included</td>"

    neither = [REPORT_ROW, adu_row].map { |row| row.merge("certified" => false) }
    html = C::SegmentExport.report({ "building_segments" => neither, "shared_segment_boundaries" => shared }, "si").join
    assert_includes html, "<td>None (neither has a case)</td><td>Not in a case</td>"
  end

  # Factors and limits reach METr and WUFI-Passive in a case, so a Segment with none is left out of both tables.
  def test_the_report_gives_factors_and_limits_for_certified_segments_only
    adu = REPORT_ROW.merge("name" => "ADU", "certified" => false, "limits_from" => "climate_data")
    html = report(REPORT_ROW, adu)
    assert_includes html, "<td>ADU</td><td>No</td>"
    refute_includes html, "Pending in METr"
    refute_includes html, "Check data"
    refute_includes html, "<td>ADU</td><td>Electricity"
    refute_includes report(adu), "Performance limits"
  end

  def test_the_report_gives_each_factor_and_where_it_comes_from
    adu = REPORT_ROW.merge("name" => "ADU", "program" => "9-PHIUS 2024 CORE", "energy_factor_source" => "Letter <2>",
                           "energy_factors" => F.rows(ADU.merge("program" => "phius_2024_core")))
    html = report(REPORT_ROW, adu)
    assert_includes html, "<td>ADU</td><td>Grid electricity</td><td>1.9 (entered)</td><td>680</td>"
    assert_includes html, "<td>ADU</td><td>LPG</td><td>1.1</td><td>260.5 (entered)</td>"
    assert_includes html, "<td>House &lt;1&gt;</td><td>Grid electricity</td><td>1.832</td><td>680</td>"
    assert_match(/Phius 2021 CORE grid electricity, where none is entered: 1\.832, .*v3\.2, section 6\.2\.3/, html)
    assert_match(/Phius 2024 CORE grid electricity, where none is entered: 2\.014, .*v25\.1\.0, section 1\.4\.4\.2/,
                 html)
    assert_includes html, "Source of the factors entered for ADU: Letter &lt;2&gt;"
    refute_includes html, "entered for House"
    imperial = C::SegmentExport.report({ "building_segments" => [REPORT_ROW] }, "ip").join
    assert_includes imperial, "CO2e factor (g/kBtu)"
    assert_includes imperial, "<td>1.832</td><td>199.3</td>"
  end

  def test_the_report_says_where_no_published_factor_is_known
    assert_match(/no published grid electricity factor for Phius 2015.*it exports 1\.8/,
                 report(REPORT_ROW.merge("program" => "2-PHIUS 2015")))
  end

  def test_the_report_says_which_program_wufi_passive_gets_for_phius_2024
    html = report(REPORT_ROW.merge("program" => "10-PHIUS 2024 ZERO"))
    assert_includes html, "<td>Phius 2024 ZERO</td>"
    assert_match(/WUFI-Passive has no Phius 2024 ZERO\..* says Phius 2021 ZERO/, html)
  end

  def test_an_invalid_stored_payload_blocks_the_preflight_and_the_export_on_any_segment
    reference
    %w[House Spare].each do |name|
      id = segment_id(name)
      stored = O::SEGMENTS.store.read(@model, id)
      envelope = C::Segment::EXTENSION.envelope(HOUSE.merge("use" => "hotel"))
      O::SEGMENTS.store.write(@model, stored.merge("extension_data" => { NAMESPACE => envelope }))
      assert_equal({ "id" => id, "values" => C::Segment::DEFAULTS, "stored" => false,
                     "extension_status" => "invalid" }, query(C::READ, "id" => id).slice(*READ_FIELDS))

      blocking = preflight.select { |row| row.fetch("blocks_export") }
      assert_equal [[id, "extension.invalid"]], blocking.map { |row| row.values_at("object_id", "code") }, name
      assert_equal "extension.invalid", assert_raises(PhComposer::Export::Blocked) { extract }.code
      O::SEGMENTS.store.write(@model, stored)
    end
  end

  def test_a_stored_null_or_false_envelope_reads_unsupported_with_the_defaults
    reference
    house = segment_id("House")
    stored = O::SEGMENTS.store.read(@model, house)
    [nil, false].each do |envelope|
      O::SEGMENTS.store.write(@model, stored.merge("extension_data" => { NAMESPACE => envelope }))
      assert_equal({ "id" => house, "values" => C::Segment::DEFAULTS, "stored" => false,
                     "extension_status" => "unsupported" }, query(C::READ, "id" => house).slice(*READ_FIELDS),
                   envelope.inspect)
    end
  end

  # ---------------------------------------------------------------- the claim on a catalog record kind

  def test_a_required_segment_extension_with_no_claim_blocks_the_preflight_and_the_export
    install_development_namespace(:claims => [])
    reference
    write_development_note("House")

    assert_includes preflight.select { |row| row.fetch("blocks_export") }.map { |row| row.fetch("code") },
                    "extension.unavailable"
    assert_equal "extension.unavailable", assert_raises(PhComposer::Export::Blocked) { extract }.code
  end

  def test_a_claimed_required_segment_extension_exports_with_a_null_path_for_named_segments_only
    install_development_namespace
    reference
    write_development_note("House")
    write_development_note("Spare")

    assert_empty preflight.select { |row| row.fetch("blocks_export") }
    rows = extract.document.dig("sections", "test.note.export", "records")
    assert_equal [{ "id" => segment_id("House"), "path" => nil, "payload" => { "text" => "north" } }], rows
  end

  def test_a_claim_on_a_record_kind_its_feature_does_not_require_refuses
    error = assert_raises(PhComposer::RegistrationError) do
      install_development_namespace(:requires => [])
    end
    assert_match(/entity target or record kind its feature must own or require/,
                 error.diagnostics.map(&:message).join("\n"))
  end

  private

  def assert_metr_recovery(text)
    assert_includes text, "Check data will stop"
    assert_includes text, "heating degree days (base 65°F)"
    assert_includes text, "cooling degree days (base 50°F)"
    assert_includes text, "marginal state electricity price"
    assert_includes text, "approved station for this project"
    assert_match(%r{custom climate data.*PH Case.*Target Data.*User defined.*verified.*calculator}i, text)
  end

  DEVELOPMENT = "test.note.segment"

  def install_development_namespace(claims: nil, requires: [Z::FEATURE_ID])
    extension = PhComposer::Records::Extension.new(
      :namespace => DEVELOPMENT, :schema_version => 1, :export_relevance => "required",
      :validate => ->(payload) { payload["text"].is_a?(String) ? [] : ["text must be a string"] }
    )
    claims ||= [{ "namespace" => DEVELOPMENT, "target_kind" => O::SEGMENT_KIND, "source_section" => ZONES,
                  "fields" => ["text"] }]
    fixture = Module.new do
      define_singleton_method(:install) do |registry|
        feature = registry.feature("test.note", :contract_version => 1, :requires => requires)
        feature.extension(extension)
        feature.export_contributor("test.note.export", :section_version => 1, :requires => [ZONES],
                                                       :entity_projections => claims) do |reader|
          claims.empty? ? [] : reader.entity_projection(DEVELOPMENT, O::SEGMENT_KIND)
        end
      end
    end
    PhComposer::Registry.install([fixture])
  end

  def write_development_note(name)
    id = segment_id(name)
    stored = query("ph_composer.records.list", "kind" => O::SEGMENT_KIND, "ids" => [id]).fetch("records").first
    completed(invoke("ph_composer.records.update_metadata", "updates" => [{
      "reference" => { "kind" => O::SEGMENT_KIND, "id" => id },
      "extension_payloads" => { DEVELOPMENT => { "text" => "north" } },
      "expected_metadata" => stored.slice("user_data", "extension_data")
    }]))
  end

  # Living (x 0 to 5 m, y 0 to 4 m) and Kitchen (y 10 to 14 m) in House and Annex (x 10 to 14 m) in ADU, each
  # 3 m high with every Face classified and sharing none, then Spare, a third Segment no Zone names. Segment
  # names hold no space, which PHX's merge of a Segment's Rooms refuses.
  def reference(kitchen_level: "L1")
    @model.entities << box(1000, "L", "Living", "House", [0, 5, 0, 4]) <<
      box(3000, "K", "Kitchen", "House", [0, 5, 10, 14], :level => kitchen_level) <<
      box(2000, "A", "Annex", "ADU", [10, 14, 0, 4])
    adopt_zone_options
    create_zone_option("building_segment", "Spare")
  end

  def box(base, letter, name, segment, (x0, x1, y0, y1), level: "L1")
    faces = box_faces(base, letter, [x0, x1, y0, y1])
    group = Sketchup::Group.new(base, Sketchup::Entities.new(faces), :name => name)
    write_managed_zone(group, :faces => faces, :id => "zon_#{letter * 12}", :name => name,
                              :building_segment => segment, :level => level)
    group
  end

  def box_faces(base, letter, (x0, x1, y0, y1))
    loops = [["Floor", [0, 0, -1], [[x0, y0, 0], [x0, y1, 0], [x1, y1, 0], [x1, y0, 0]]],
             ["RoofCeiling", [0, 0, 1], [[x0, y0, 3], [x1, y0, 3], [x1, y1, 3], [x0, y1, 3]]],
             ["Wall", [-1, 0, 0], [[x0, y0, 0], [x0, y0, 3], [x0, y1, 3], [x0, y1, 0]]],
             ["Wall", [1, 0, 0], [[x1, y0, 0], [x1, y1, 0], [x1, y1, 3], [x1, y0, 3]]],
             ["Wall", [0, -1, 0], [[x0, y0, 0], [x1, y0, 0], [x1, y0, 3], [x0, y0, 3]]],
             ["Wall", [0, 1, 0], [[x0, y1, 0], [x0, y1, 3], [x1, y1, 3], [x1, y1, 0]]]]
    loops.each_with_index.map do |(type, normal, loop), index|
      face = Sketchup::Face.new(base + index + 1, {}, :points => loop.map { |xyz| metres(xyz) },
                                                      :normal => Geom::Vector3d.new(*normal))
      Z::Faces::FACE_STORE.write(face, "id" => format("fac_%<letter>s%<number>011d", :letter => letter,
                                                                                     :number => index + 1),
                                       "schema_version" => 1, "face_type" => type,
                                       "boundary_condition" => type == "Floor" ? "Ground" : "Outdoors",
                                       "assembly_id" => @assembly_id, "user_data" => {}, "extension_data" => {})
      face
    end
  end

  def metres(xyz)
    Geom::Point3d.new(*xyz.map { |value| value / 0.0254 })
  end

  # The document with the Building Segment ids adoption and create mint, which differ each run, renumbered by
  # Segment name, and the section's records, which follow those ids, in the renumbered order, so the golden
  # compares.
  def stable(document)
    names = query("#{O::PREFIX}.all").fetch("building_segments").map do |row|
      [row.dig("values", "name"), row.fetch("id")]
    end
    fixed = names.sort.each_with_index.to_h do |(_name, id), index|
      [id, format("bsg_FIXED%<number>07d", :number => index + 1)]
    end
    stable = JSON.parse(JSON.generate(document).gsub(/\bbsg_[A-Za-z0-9]{12}\b/) { |id| fixed.fetch(id) })
    stable.dig("sections", SECTION, "records").sort_by! { |row| row.fetch("id") }
    stable
  end

  def save(id, payload)
    segment = query("#{O::PREFIX}.all").then do |all|
      [all.fetch("building_segments").find { |row| row.fetch("id") == id }, all.fetch("default_segment_id")]
    end
    row, default_id = segment
    values = row.fetch("values").slice("name", "colour")
    invoke(O::SegmentSettings::SAVE, "id" => id, "values" => values, "expected_values" => values,
                                     "default" => default_id == id, "expected_default_segment_id" => default_id,
                                     "extension_payloads" => { NAMESPACE => payload },
                                     "expected_extension_data" => row.fetch("extension_data", {}))
  end

  def rename(id, name)
    all = query("#{O::PREFIX}.all")
    row = all.fetch("building_segments").find { |candidate| candidate.fetch("id") == id }
    values = row.fetch("values").slice("name", "colour")
    completed(invoke(O::SegmentSettings::SAVE, "id" => id, "values" => values.merge("name" => name),
                                               "expected_values" => values,
                                               "default" => all.fetch("default_segment_id") == id,
                                               "expected_default_segment_id" => all.fetch("default_segment_id"),
                                               "extension_payloads" => {},
                                               "expected_extension_data" => row.fetch("extension_data", {})))
  end

  def segment_id(name)
    query("#{O::PREFIX}.all").fetch("building_segments").find { |row| row.dig("values", "name") == name }.fetch("id")
  end

  def segment_name(id)
    query("#{O::PREFIX}.all").fetch("building_segments").find { |row| row.fetch("id") == id }.dig("values", "name")
  end

  def report(*rows)
    C::SegmentExport.report({ "building_segments" => rows }, "si").join
  end

  def preflight
    completed(API.export_preflight(:context => @context)).fetch("findings")
  end

  def none_certified_rows
    preflight.select { |row| row.fetch("code") == C::NONE_CERTIFIED }
  end

  def program_rows
    preflight.select { |row| row.fetch("code") == C::PROGRAM_NOT_IN_WUFI }
  end

  def floors_rows
    preflight.select { |row| row.fetch("code") == C::FLOORS_NOT_SET }
  end

  def limit_rows
    preflight.select { |row| [C::LIMITS_NOT_ENTERED, C::LIMITS_CALCULATED].include?(row.fetch("code")) }
  end

  def export_record(id)
    extract.document.dig("sections", SECTION, "records").find { |row| row.fetch("id") == id }
  end

  def factor_rows
    preflight.select { |row| [C::FACTOR_MISMATCH, C::FACTOR_NOT_PUBLISHED].include?(row.fetch("code")) }
  end

  def extract
    PhComposer::Export::Collection.build(@model, :run_id => "segment-certification")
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
