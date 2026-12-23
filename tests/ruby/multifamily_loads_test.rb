# frozen_string_literal: true

require_relative "../test_helper"

# The multifamily loads worked out from plain values, and the workbook list, against hand calculations from the 2024
# Certification Guidebook, N-7, and the ENERGY STAR elevator table. Every input is invented.
class MultifamilyLoadsTest < PhComposerTestCase
  M = PhComposer::Programs::Multifamily
  LOADS = M::Loads
  FT2 = 1 / (0.3048**2)
  # N-7's common-area table as published: hours a day, W/ft², and plug loads in kWh/ft² a year.
  N7 = { "central_restroom" => [1.6, 0.9, 0], "common_laundry" => [24, 0.7, 0], "common_mail" => [12, 2.8, 0],
         "common_office" => [9, 1.0, 3.2], "elevator" => [24, 1.25, 0], "equipment_room" => [0, 1.5, 0],
         "indoor_corridor" => [24, 0.5, 0], "multi_purpose" => [12, 1.1, 0], "workout_room" => [16, 0.9, 9.8] }.freeze
  # ENERGY STAR MFNC Simulation Guidelines v1 Rev. 01, 3.11.3: kWh a year by units and stories served; nil is NA.
  ELEVATORS = { [6, 6] => 1910.0, [6, 7] => nil, [6, 21] => nil, [20, 1] => 2150.0, [20, 20] => nil,
                [20, 30] => nil, [21, 6] => 2940.0, [50, 7] => 3150.0, [50, 21] => nil, [51, 1] => 4120.0,
                [51, 20] => 4550.0, [51, 21] => 7570.0 }.freeze

  # ---------------------------------------------------------------- Dwellings

  def test_one_dwelling_of_one_unit
    result = call([dwelling("Unit 1", 1, 2, 80.0, 0.5)])
    assert_in_delta 677.6776931187496, kwh(result, "interior_lighting"), 1e-9
    assert_in_delta 28.611128333367777, kwh(result, "exterior_lighting"), 1e-9
    assert_in_delta 1067.6901426691743, kwh(result, "plug_loads"), 1e-9
    assert_equal([678, 29, 1068], %w[interior_lighting exterior_lighting plug_loads].map do |key|
      result.dig("results", key, "kwh")
    end)
    assert_equal "calculated", result.dig("results", "plug_loads", "source")
  end

  def test_eight_units_with_their_bedrooms_summed_equal_eight_single_units
    singles = [1, 1, 2, 2, 2, 3, 0, 1].each_with_index.map { |beds, at| dwelling("Unit #{at}", 1, beds, 60.0, 0.8) }
    eight = dwelling("Units", 8, 12, 480.0, 0.8)
    one = call([eight])
    many = call(singles)
    M::Settings::RESULTS.each do |key|
      assert_in_delta kwh(many, key), kwh(one, key), 1e-9, key
    end
  end

  def test_a_studio_has_no_bedroom_term
    assert_in_delta 565.4838035009403, kwh(call([dwelling("Studio", 1, 0, 30.0, 1.0)]), "plug_loads"), 1e-9
  end

  def test_a_dwelling_with_no_bedrooms_or_program_leaves_its_results_unknown_with_the_reason
    result = call([dwelling("Unit 3B", 1, nil, 50.0, 1.0),
                   dwelling("Unit 4", 1, 1, 50.0, nil, :share_reasons => ["Kitchen has no Program in the Model."]),
                   dwelling("Unit 5", 1, 1, 50.0, 1.0, :reasons => ["Unit 5 holds Zones in more than one Building " \
                                                                    "Segment."])])
    plug = result.dig("results", "plug_loads")
    assert_nil plug.fetch("kwh")
    assert_nil plug.fetch("calculated_kwh")
    across = "Unit 5 holds Zones in more than one Building Segment."
    assert_equal ["Unit 3B has no bedrooms.", across], plug.fetch("missing")
    assert_nil result.dig("results", "plug_loads", "parts").first.fetch("kwh")
    assert_equal ["Kitchen has no Program in the Model.", across],
                 result.dig("results", "interior_lighting", "missing")
    assert_equal [across], result.dig("results", "exterior_lighting", "missing")
    assert_nil result.fetch("interior_high_efficacy")
  end

  def test_the_workbook_interior_share_reproduces_the_total
    dwellings = [dwelling("A", 1, 1, 50.0, 1.0), dwelling("B", 3, 6, 240.0, 0.25)]
    result = call(dwellings)
    share = result.fetch("interior_high_efficacy")
    one = call(dwellings.map { |row| row.dup.tap { |copy| copy.high_efficacy = share } })
    assert_in_delta kwh(result, "interior_lighting"), kwh(one, "interior_lighting"), 1e-9
    typed = call(dwellings, { "interior_high_efficacy" => 0.6 })
    assert_equal 0.6, typed.fetch("interior_high_efficacy")
  end

  def test_garage_lighting_by_unit_when_included
    dwellings = [dwelling("A", 4, 4, 200.0, 1.0)]
    assert_equal 0, call(dwellings).dig("results", "garage_lighting", "kwh")
    assert_in_delta 200.0, kwh(call(dwellings, { "garage_lighting" => true, "garage_high_efficacy" => 0.5 }),
                               "garage_lighting"), 1e-9
  end

  # ---------------------------------------------------------------- common areas

  def test_every_common_area_type_follows_n7
    N7.each do |type, (hours, lpd, plug)|
      result = call([], :spaces => [space(type, 100.0 / FT2)])
      assert_in_delta hours * 365 * lpd * 100 / 1000.0, kwh(result, "interior_lighting"), 1e-9, type
      assert_in_delta plug * 100, kwh(result, "plug_loads"), 1e-9, type
    end
  end

  def test_a_sensor_takes_a_tenth_off_and_typed_values_replace_n7
    area = 200.0 / FT2
    sensor = call([], :spaces => [space("indoor_corridor", area, "occupancy_sensor" => true)])
    assert_in_delta 24 * 365 * 0.5 * 200 / 1000.0 * 0.9, kwh(sensor, "interior_lighting"), 1e-9
    typed = call([], :spaces => [space("indoor_corridor", area, "hours_per_day" => 12, "days_per_year" => 300,
                                                                "lighting_w_m2" => 0.4 * FT2,
                                                                "plug_loads_kwh_m2" => 2.0)])
    assert_in_delta 12 * 300 * 0.4 * 200 / 1000.0, kwh(typed, "interior_lighting"), 1e-9
    assert_in_delta 2.0 * area, kwh(typed, "plug_loads"), 1e-9
  end

  def test_other_needs_hours_and_lighting_power
    incomplete = call([], :spaces => [space("other", 10.0, "hours_per_day" => 8)])
    assert_equal ["Space 101 Stair is Other and has no lighting power."],
                 incomplete.dig("results", "interior_lighting", "missing")
    assert_equal 0, incomplete.dig("results", "plug_loads", "kwh"), "Other's plug loads read 0"
    complete = call([], :spaces => [space("other", 10.0, "hours_per_day" => 8, "lighting_w_m2" => 6.0)])
    assert_in_delta 8 * 365 * 6.0 * 10 / 1000.0, kwh(complete, "interior_lighting"), 1e-9
  end

  def test_areas_with_no_space_light_interior_for_a_cab_and_exterior_otherwise
    areas = [{ "type" => "elevator_cab", "name" => "Cab", "area_m2" => 40.0 / FT2 },
             { "type" => "outdoor_walkway", "name" => "Walk", "area_m2" => 100.0 / FT2 },
             { "type" => "open_parking", "name" => "Lot", "area_m2" => 1000.0 / FT2 },
             { "type" => "outdoor_stairs", "name" => "Stair", "area_m2" => 50.0 / FT2 }]
    result = call([], { "areas" => areas })
    assert_in_delta 24 * 365 * 1.25 * 40 / 1000.0, kwh(result, "interior_lighting"), 1e-9
    assert_in_delta 12 * 365 * ((0.3 * 100) + (0.15 * 1000) + (0.3 * 50)) / 1000.0, kwh(result, "exterior_lighting"),
                    1e-9
  end

  # ---------------------------------------------------------------- elevators, other loads, typed and rounding

  def test_every_elevator_cell_and_each_na
    ELEVATORS.each do |(units, stories), expected|
      result = call([dwelling("All", units, units, 50.0 * units, 1.0)],
                    { "elevators" => { "stories_served" => stories, "annual_kwh" => nil } })
      if expected
        assert_in_delta expected, result.fetch("elevator_kwh"), 1e-9, [units, stories].inspect
      else
        assert_nil result.dig("results", "plug_loads", "kwh"), [units, stories].inspect
        assert_equal ["ENERGY STAR gives no elevator energy for #{units} units on #{stories} stories; enter it."],
                     result.dig("results", "plug_loads", "missing")
      end
    end
  end

  def test_stories_come_from_the_segment_and_typed_energy_replaces_the_table
    dwellings = [dwelling("All", 30, 30, 1500.0, 1.0)]
    blank = { "stories_served" => nil, "annual_kwh" => nil }
    assert_equal 3150.0, call(dwellings, { "elevators" => blank }, :floors => 8).fetch("elevator_kwh")
    assert_equal ["Enter the stories the elevators serve, or the Building Segment's number of floors."],
                 call(dwellings, { "elevators" => blank }).dig("results", "plug_loads", "missing")
    assert_equal 5000.0, call(dwellings, { "elevators" => blank.merge("annual_kwh" => 5000.0) }, :floors => 30)
      .fetch("elevator_kwh")
  end

  def test_other_loads_split_by_conditioned_space
    loads = [{ "name" => "Pool pump", "annual_kwh" => 2400, "in_conditioned_space" => false, "source" => nil },
             { "name" => "Spa", "annual_kwh" => 600.5, "in_conditioned_space" => true, "source" => "Datasheet" }]
    result = call([], { "other_loads" => loads })
    assert_equal 2400, result.dig("results", "plug_loads_outside", "kwh")
    assert_equal 601, result.dig("results", "plug_loads", "kwh")
  end

  def test_a_typed_result_replaces_a_missing_or_calculated_one
    result = call([dwelling("Unit 3B", 1, nil, 50.0, 1.0)],
                  { "typed_kwh" => typed("plug_loads" => 1234.4, "interior_lighting" => 0) })
    plug = result.dig("results", "plug_loads")
    assert_equal [1234, "typed"], plug.values_at("kwh", "source")
    assert_equal ["Unit 3B has no bedrooms."], plug.fetch("missing"), "the calculation still says what it lacks"
    assert_equal [0, "typed"], result.dig("results", "interior_lighting").values_at("kwh", "source")
  end

  def test_no_dwellings_give_zero_and_results_round_half_up
    result = call([])
    assert_equal [0] * 5, M::Settings::RESULTS.map { |key| result.dig("results", key, "kwh") }
    other = [{ "name" => "Half", "annual_kwh" => 2.5, "in_conditioned_space" => true, "source" => nil }]
    assert_equal 3, call([], { "other_loads" => other }).dig("results", "plug_loads", "kwh")
  end

  # ---------------------------------------------------------------- the workbook list

  def test_unit_types_merge_within_one_square_foot
    dwellings = [dwelling("Apt 1", 1, 1, 600.2 / FT2, 1.0), dwelling("Apt 2", 1, 1, 599.9 / FT2, 1.0),
                 dwelling("Apt 3", 2, 4, 1600.0 / FT2, 1.0), dwelling("Apt 4", 1, 2, 800.0 / FT2, 1.0)]
    lines = list(dwellings).dig("tabs", 0, "lines")
    assert_equal ["Unit type", "Apt 1 and 1 more", 600, 2, 1], lines[1]
    assert_equal ["Unit type", "Apt 3 and 1 more", 800, 3, 2], lines[2]
    assert_equal 3, lines.length - 2, "the method line, two types, then the two shares"
  end

  def test_each_space_is_its_own_room_and_typed_numbers_use_the_custom_tab
    spaces = [space("indoor_corridor", 50.0), space("indoor_corridor", 50.0)]
    default = list([], :spaces => spaces).fetch("tabs").find { |tab| tab.fetch("tab") == "Default Common Areas" }
    assert_equal 2, default.fetch("lines").count { |line| line.first == "Room" }
    custom = list([], :spaces => [space("indoor_corridor", 50.0, "hours_per_day" => 10)]).fetch("tabs").map do |tab|
      tab.fetch("tab")
    end
    assert_includes custom, "Custom Common Areas"
    refute_includes custom, "Default Common Areas"
  end

  def test_two_spaces_of_one_type_with_different_values_are_two_numbered_space_types
    spaces = [space("indoor_corridor", 50.0, "hours_per_day" => 10),
              space("indoor_corridor", 50.0, "hours_per_day" => 20)]
    spaces.last.number = "102"
    lines = list([], :spaces => spaces).fetch("tabs").find { |tab| tab.fetch("tab") == "Custom Common Areas" }
                                       .fetch("lines")
    types = lines.select { |line| line.first == "Space type" }
    assert_equal [["Indoor corridor 1", 10], ["Indoor corridor 2", 20]], types.map { |line| line.values_at(1, 3) }
    assert_equal ["Indoor corridor 1", "Indoor corridor 2"],
                 lines.select { |line| line.first == "Room" }.map { |line| line[1] }
  end

  def test_a_cab_area_is_listed_with_no_elevators
    cab = { "type" => "elevator_cab", "name" => "Cab\tA", "area_m2" => 4.0 }
    workbook = list([], { "areas" => [cab] })
    tab = workbook.fetch("tabs").find { |row| row.fetch("tab") == "Default Common Areas" }
    assert_equal ["Room", "Elevator", nil, "Cab\tA", "N", 1, (4.0 * FT2).round(1)], tab.fetch("lines").last
    assert_includes workbook.fetch("text"), "Room\tElevator\t\tCab A\tN", "a tab in a name never moves a column"
  end

  def test_elevators_add_an_elevator_room_with_no_cab_area
    tab = list([dwelling("All", 10, 10, 500.0, 1.0)], { "elevators" => { "stories_served" => 4, "annual_kwh" => nil } },
               :floors => 4).fetch("tabs").find { |row| row.fetch("tab") == "Default Common Areas" }
    assert_equal ["Stories served by elevator", 4], tab.fetch("lines")[1]
    assert_equal ["Room", "Elevator", nil, "Elevator", "N", 1, 0.0], tab.fetch("lines").last
  end

  def test_the_list_marks_typed_results_and_what_to_expect
    workbook = list([dwelling("A", 1, 1, 50.0, 1.0)], { "typed_kwh" => typed("exterior_lighting" => 40) })
    row = workbook.fetch("results").find { |result| result.fetch("result") == "exterior_lighting" }
    assert_equal [40, "typed"], row.values_at("kwh", "source")
    assert_includes workbook.fetch("differences"), "Exterior lighting is typed, so the workbook's result may differ."
    assert_includes workbook.fetch("text"), "Dwelling Units\nUnit method\tMultifamily"
    assert_includes workbook.fetch("tabs").map { |tab| tab.fetch("tab") }, "Exterior Lights & Yard",
                    "garage lighting left out needs the custom exterior method"
  end

  # ---------------------------------------------------------------- helpers

  def dwelling(name, units, bedrooms, icfa_m2, high_efficacy, share_reasons: [], reasons: [])
    LOADS::Dwelling.new(:name => name, :units => units, :bedrooms => bedrooms, :icfa_m2 => icfa_m2,
                        :high_efficacy => high_efficacy, :share_reasons => share_reasons, :reasons => reasons)
  end

  def space(type, icfa_m2, values = {})
    LOADS::Space.new(:id => "spc_#{type}", :number => "101", :name => "Stair", :icfa_m2 => icfa_m2,
                     :values => M::CommonAreas::DEFAULTS.merge("type" => type).merge(values))
  end

  def typed(values)
    M::Settings::RESULTS.to_h { |key| [key, nil] }.merge(values)
  end

  def input(dwellings, settings = {}, spaces: [], floors: nil)
    LOADS::Input.new(:settings => PhComposer::DeepCopy.call(M::Settings::DEFAULTS).merge(settings),
                     :dwellings => dwellings, :spaces => spaces, :floors => floors)
  end

  def call(dwellings, settings = {}, spaces: [], floors: nil)
    LOADS.call(input(dwellings, settings, :spaces => spaces, :floors => floors))
  end

  def list(dwellings, settings = {}, spaces: [], floors: nil)
    input = input(dwellings, settings, :spaces => spaces, :floors => floors)
    M::WorkbookList.call(input, LOADS.call(input), :floors => floors)
  end

  def kwh(result, key)
    result.dig("results", key, "calculated_kwh")
  end
end
