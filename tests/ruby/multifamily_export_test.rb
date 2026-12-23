# frozen_string_literal: true

require "cgi"
require_relative "../test_helper"
require_relative "../support/box_zone_fixtures"
require_relative "../support/construction_export_fixtures"
require_relative "../support/multifamily_fixtures"

# The multifamily lighting and plug loads in the Program export (context/CONTRACTS.md, "Multifamily loads"), over the
# synthetic apartment block (support/multifamily_fixtures.rb), each Zone an exportable box of classified Faces:
# Apartments' two units put it on the Multifamily method under Automatic. Its loads ride on Apt 1, its first Zone by
# id; the four Phius single-family devices give way and the appliances stay; the checks are warnings that never block.
class MultifamilyExportTest < PhComposerTestCase
  include MultifamilyFixtures
  include BoxZoneFixtures
  include ConstructionExportFixtures

  E = P::ProgramExport
  CERTIFICATION = PhComposer::Certification::Segment::NAMESPACE
  FT2 = 1 / (0.3048**2)
  SINGLE_FAMILY = %w[PhPhiusMEL PhPhiusLightingInterior PhPhiusLightingExterior PhPhiusLightingGarage].freeze
  APPLIANCES = %w[PhFridgeFreezer PhDishwasher PhClothesWasher PhClothesDryer PhCooktop].freeze

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = PhComposer::API.connect(:session_id => @session.id)
    @sequence = 0
    @assembly_id = seed_export_construction
  end

  # The block's Zones as boxes the export takes, each with its one Space on its floor.
  def zone(base, letter, name, (x0, y0, width, depth), segment: "Apartments")
    box(base, letter, name, segment, [x0, x0 + width, y0, y0 + depth])
  end

  # Every load the read works out exports once, on Apt 1, as a user-defined device of 0 W with the read's whole kWh;
  # Laundry, an office here, takes its own plug loads as a plain load. A non-residential Segment beside it is as it
  # was, and no Equipment Set changes.
  def test_the_loads_export_once_on_the_first_zone_as_the_read_works_them_out
    apartment_block
    @model.entities << zone(5000, "S", "Shop", [20, 0, 4, 4], :segment => "Shop")
    adopt_zone_options
    completed(save({ CERTIFICATION => PhComposer::Certification::Segment::DEFAULTS.merge("category" =>
                                                                                          "non_residential") },
                   "Shop"))
    every_load
    sets = query("#{P::FEATURE_ID}.equipment_sets.all")

    rooms = exported_rooms
    results = get.fetch("results")
    loads = rooms.fetch("Apt 1").fetch("devices").select { |device| device.key?("load") }
    assert_equal(M::Settings::RESULTS.to_h { |load| [load, results.dig(load, "kwh").to_f] },
                 loads.to_h { |device| [device.fetch("load"), device.dig("attributes", "energy_demand")] })
    assert_equal [1] * 5, loads.map { |device| device.dig("attributes", "quantity") }
    assert_equal [0.0] * 5, loads.map { |device| device.fetch("watts") }
    assert_equal [true, false, false, true, false], loads.map { |device|
      device.dig("attributes", "in_conditioned_space")
    }
    assert_equal %w[PhCustomAnnualLighting] * 3 + %w[PhCustomAnnualMEL] * 2, loads.map { |device|
      device.fetch("class")
    }
    identifier = extract.document.dig("sections", E::SET_POINTS, "records")
                        .find { |row| row.fetch("name") == "Apartments" }.fetch("export_identifier")
    assert_equal(M::Settings::RESULTS.map { |load| "#{identifier}-multifamily-#{load}" },
                 loads.map { |device| device.fetch("identifier") })

    %w[Apt\ 2 Corridor Laundry].each do |name|
      refute(rooms.fetch(name).fetch("devices").any? { |device| device.key?("load") }, name)
    end
    assert_equal APPLIANCES, rooms.fetch("Apt 2").fetch("devices").map { |device| device.fetch("class") }
    assert(rooms.values.flat_map { |room|
      room.fetch("devices")
    }.none? { |device| SINGLE_FAMILY.include?(device["class"]) })
    assert_in_delta 3.2 * 12 * FT2 * 1000 / 8760, rooms.fetch("Laundry").fetch("plug_load_w"), 1e-9
    refute rooms.fetch("Corridor").key?("plug_load_w"), "a corridor has no plug loads"
    refute rooms.fetch("Shop").key?("multifamily")
    assert_equal sets, query("#{P::FEATURE_ID}.equipment_sets.all"), "the export changes no Equipment Set"
    codes = preflight.map { |row| row.fetch("code") }
    assert_empty codes.grep(/multifamily/), codes.inspect
  end

  # A Zone moved out of every Building Segment is left out of the export, and its common area out of the loads.
  def test_a_zone_in_no_segment_counts_in_no_load
    apartment_block
    every_load
    with = get.dig("results", "interior_lighting", "kwh")
    row = query("ph_composer.zones.all").fetch("zones").find { |zone| zone.dig("values", "name") == "Laundry" }
    target = { "reference" => row.fetch("reference"), "expected_values" => row.fetch("values") }
    completed(invoke("ph_composer.zones.update_field", "field" => "building_segment", "value" => nil,
                                                       "targets" => [target]))
    without = get.dig("results", "interior_lighting", "kwh")
    assert_operator without, :<, with, "the office's lighting no longer counts"
    rooms = exported_rooms
    refute rooms.key?("Laundry")
    interior = rooms.fetch("Apt 1").fetch("devices").find { |device| device["load"] == "interior_lighting" }
    assert_equal without.to_f, interior.dig("attributes", "energy_demand")
  end

  # A Dwelling across the Apartments, on Multifamily, and an Annex on Single-family takes one ProgramType on each
  # side: the interior lighting device on the Annex's only.
  def test_a_dwelling_across_segments_on_different_methods_takes_a_program_type_on_each_side
    apartment_block
    @model.entities << zone(5000, "D", "Loft", [30, 0, 4, 4])
    @model.entities << zone(6000, "S", "Shed", [40, 0, 3, 3], :segment => "Annex")
    adopt_zone_options
    completed(save({ SEGMENT_NAMESPACE => P::Occupancy::SEGMENT_DEFAULTS.merge("single_dwelling" => false),
                     LOADS => settings("method" => "single_family") }, "Annex"))
    completed(invoke("#{P::FEATURE_ID}.assign_dwelling", "zones" => [reference("Apt 1"), reference("Loft")],
                                                         "choice" => "shared"))
    row = query("ph_composer.zones.all").fetch("zones").find { |zone| zone.dig("values", "name") == "Loft" }
    target = { "reference" => row.fetch("reference"), "expected_values" => row.fetch("values") }
    completed(invoke("ph_composer.zones.update_field", "field" => "building_segment", "value" => "Annex",
                                                       "targets" => [target]))
    sections = extract.document.fetch("sections")
    rooms = by_zone(sections.dig(E::ROOMS, "records"))
    types = sections.dig(E::PROGRAM_TYPES, "records").to_h { |type| [type.fetch("id"), type] }
    apartment, loft = %w[Apt\ 1 Loft].map { |name| rooms.fetch(name).fetch("program_type_id") }
    assert_equal "#{loft}-multifamily", apartment
    assert_nil types.fetch(apartment).dig("lighting", "device")
    assert_equal "PhPhiusLightingInterior", types.fetch(loft).dig("lighting", "device", "class")
    refute rooms.fetch("Apt 2").fetch("program_type_id").end_with?("-multifamily"),
           "a Dwelling in one Segment keeps its id"
  end

  # Blank text is written as null, and a source that reads as a local file path stays in the Model with a note.
  def test_a_blank_or_path_source_is_left_out_of_the_record
    apartment_block
    completed(save(LOADS => settings("typed_kwh" => typed("plug_loads" => 5000), "typed_source" => "  ",
                                     "workbook_version" => "")))
    assert_equal 1, codes("programs.multifamily_no_source").length
    record = extract.document.dig("sections", E::SET_POINTS, "records").first.fetch("multifamily")
    assert_equal [nil, nil], record.values_at("typed_source", "workbook_version")
    completed(save(LOADS => settings("typed_kwh" => typed("plug_loads" => 5000),
                                     "typed_source" => "/Users/someone/workbook.xlsx")))
    assert_equal 1, codes("programs.text_left_out").length
    extraction = extract
    assert_nil extraction.document.dig("sections", E::SET_POINTS, "records").first.dig("multifamily", "typed_source")
    assert_includes extraction.findings.map { |finding| finding.fetch("code") }, "programs.text_left_out"
  end

  def test_a_space_with_no_type_or_a_type_in_a_dwelling_warns
    apartment_block
    row = only(preflight, "programs.multifamily_common_area_missing")
    assert_match(/\ASpace 1 Corridor, Space 1 Laundry in Apartments have no common-area type, so they export no /,
                 row.fetch("message"))
    assert_equal %w[Corridor Laundry].map { |name| reference(name).slice("zone_id", "zone_path") },
                 row.dig("locate", "params", "zones")
    refute row.fetch("blocks_export")

    assign(%w[Corridor Laundry], "type" => "indoor_corridor")
    assign(%w[Apt\ 1], "type" => "common_laundry")
    assert_empty codes("programs.multifamily_common_area_missing")
    row = only(preflight, "programs.multifamily_common_area_in_dwelling")
    assert_match(/\ASpace 1 Apt 1 in Apartments has a common-area type but is in a Dwelling's Zone/,
                 row.fetch("message"))
    assert_in_delta get.dig("results", "interior_lighting", "kwh"),
                    exported_rooms.fetch("Apt 1").fetch("devices").find { |device|
                      device["load"] == "interior_lighting"
                    }
                                  .dig("attributes", "energy_demand"), 1e-9, "it counts as part of the Dwelling"
  end

  # A Dwelling with no bedrooms leaves the plug loads unknown: the export leaves that load out and notes why.
  def test_a_load_that_cannot_be_worked_out_is_left_out_with_a_warning
    apartment_block
    completed(invoke("#{P::FEATURE_ID}.set_counts", "zone" => reference("Apt 1"), "bedrooms" => nil,
                                                    "occupants" => nil))
    row = only(preflight, "programs.multifamily_value_missing")
    assert_equal "Apartments' plug loads cannot be worked out: Apt 1 has no bedrooms. It is left out of the export " \
                 "until the value is entered or the result typed.", row.fetch("message")
    assert_equal({ "building_segment_id" => segment_id }, row.dig("locate", "params"))
    extraction = extract
    loads = by_zone(extraction.document.dig("sections", E::ROOMS, "records")).fetch("Apt 1").fetch("devices")
                                                                             .filter_map { |device| device["load"] }
    assert_equal %w[interior_lighting exterior_lighting], loads
    assert_includes extraction.findings.map { |finding| finding.fetch("code") }, "programs.multifamily_value_missing"
  end

  def test_a_typed_result_exports_and_asks_for_its_source
    apartment_block
    completed(save(LOADS => settings("typed_kwh" => typed("plug_loads" => 5000))))
    assert_match(/\AApartments has typed lighting or plug loads with no source/,
                 only(preflight, "programs.multifamily_no_source").fetch("message"))
    plug = exported_rooms.fetch("Apt 1").fetch("devices").find { |device| device["load"] == "plug_loads" }
    assert_equal 5000.0, plug.dig("attributes", "energy_demand")
    completed(save(LOADS => settings("typed_kwh" => typed("plug_loads" => 5000), "typed_source" => "Workbook")))
    assert_empty codes("programs.multifamily_no_source")
  end

  def test_a_custom_lighting_or_plug_load_device_in_a_set_warns_that_it_may_count_twice
    apartment_block
    set = completed(invoke("#{P::FEATURE_ID}.equipment_sets.create", "values" => { "name" => "Lobby" })).fetch("id")
    completed(invoke("#{P::FEATURE_ID}.equipment_sets.add_device", "id" => set, "type" => "custom_annual_mel"))
    completed(invoke("#{P::FEATURE_ID}.assign_equipment_set", "equipment_set_id" => set,
                                                              "zones" => [reference("Corridor")]))
    row = only(preflight, "programs.multifamily_custom_device")
    assert_equal "Lobby has a custom lighting or plug load device, which exports beside Apartments' multifamily " \
                 "loads and may count them twice.", row.fetch("message")
    assert_equal ["PhCustomAnnualMEL"], exported_rooms.fetch("Corridor").fetch("devices").map { |device|
      device["class"]
    }
  end

  # Two houses of one unit each, a Segment apiece on Automatic, export the single-family devices; the warning goes
  # once each is on Multifamily, which a single dwelling's house can be.
  def test_one_unit_segments_on_automatic_warn_until_multifamily_is_chosen
    @model.entities << zone(1000, "A", "House A", [0, 0, 5, 8], :segment => "Row A") <<
      zone(2000, "B", "House B", [5, 0, 5, 8], :segment => "Row B")
    adopt_zone_options
    row = only(preflight, "programs.multifamily_one_unit_segments")
    assert_match(/\ARow A, Row B each hold one dwelling unit/, row.fetch("message"))
    assert_equal({ "building_segment_id" => segment_id("Row A") }, row.dig("locate", "params"))
    assert(exported_rooms.fetch("House A").fetch("devices").any? { |device| device["class"] == "PhPhiusMEL" })

    %w[Row\ A Row\ B].each { |name| completed(save({ LOADS => settings("method" => "multifamily") }, name)) }
    assert_empty codes("programs.multifamily_one_unit_segments")
    rooms = exported_rooms
    assert(%w[House\ A House\ B].all? { |name| rooms.fetch(name).fetch("multifamily") })
    assert_equal %w[interior_lighting exterior_lighting],
                 rooms.fetch("House A").fetch("devices").filter_map { |device| device["load"] },
                 "a house with no bedrooms entered leaves its plug loads out until they are"
  end

  def test_the_report_lists_each_multifamily_segments_loads_and_the_building_total
    loads = { "interior_lighting" => [3045, "calculated"], "exterior_lighting" => [49, "calculated"],
              "garage_lighting" => [0, "calculated"], "plug_loads" => [5000, "typed"],
              "plug_loads_outside" => [nil, nil] }
    rows = %w[bseg_a bseg_b].flat_map do |identifier|
      loads.map do |load, (kwh, source)|
        { "export_identifier" => identifier, "load" => load, "kwh" => kwh&.to_f, "source" => source,
          "typed_source" => identifier == "bseg_a" ? "Workbook" : nil, "workbook_version" => "v24.0.2" }
      end
    end
    points = %w[bseg_a bseg_b].zip(%w[North South]).map do |identifier, name|
      { "export_identifier" => identifier, "name" => name, "winter_c" => 20.0, "summer_c" => 25.0 }
    end
    contributor = PhComposer::Registry.current.export_contributors.fetch(E::SET_POINTS)
    result = PhComposer::Export::ResultView.new({ E::SET_POINTS => { "set_points" => points, "dwellings" => [],
                                                                     "multifamily_loads" => rows } }, contributor)
    report = CGI.unescapeHTML(P::ProgramReport.call(result, "SI").join)
    assert_match(%r{<h3>Lighting and plug loads</h3>}, report)
    assert_match(%r{<td>North</td><td>3045</td><td>49</td><td>0</td><td>5000 \(typed\)</td><td>Not worked out</td>},
                 report)
    assert_match(%r{<td>Building total</td><td>6090</td><td>98</td><td>0</td><td>10000</td><td>Not worked out</td>},
                 report)
    assert_match(/North: typed results from Workbook; workbook v24\.0\.2 submitted\./, report)
    assert_match(/South: workbook v24\.0\.2 submitted\./, report)
    points = [{ "export_identifier" => "bseg_a", "name" => "House", "winter_c" => 20.0, "summer_c" => 25.0 }]
    plain = PhComposer::Export::ResultView.new({ E::SET_POINTS => { "set_points" => points, "dwellings" => [] } },
                                               contributor)
    refute_match(/Lighting and plug loads/, P::ProgramReport.call(plain, "SI").join)
  end

  # ---------------------------------------------------------------- helpers

  # A sensor-lit corridor, an office in the Laundry, garage lighting and a pool pump outside: all five loads.
  def every_load
    assign(%w[Corridor], "type" => "indoor_corridor", "occupancy_sensor" => true)
    assign(%w[Laundry], "type" => "common_office")
    pump = { "name" => "Pool pump", "annual_kwh" => 2400, "in_conditioned_space" => false, "source" => "Datasheet" }
    completed(save(LOADS => settings("garage_lighting" => true, "other_loads" => [pump])))
  end

  def preflight
    completed(PhComposer::API.export_preflight(:context => @context)).fetch("findings")
  end

  def codes(code)
    preflight.select { |row| row.fetch("code") == code }
  end

  def only(rows, code)
    found = rows.select { |row| row.fetch("code") == code }
    assert_equal 1, found.length, rows.map { |row| row.fetch("code") }.inspect
    found.first
  end

  def extract
    PhComposer::Export::Collection.build(@model, :run_id => "multifamily-export")
  end

  def exported_rooms
    by_zone(extract.document.dig("sections", E::ROOMS, "records"))
  end

  def by_zone(records)
    names = query("ph_composer.zones.all").fetch("zones").to_h do |row|
      [row.dig("reference", "zone_id"), row.dig("values", "name")]
    end
    records.to_h { |row| [names.fetch(row.fetch("id")), row] }
  end
end
