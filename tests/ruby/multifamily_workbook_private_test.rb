# frozen_string_literal: true

require "json"
require_relative "../test_helper"

# The multifamily loads against the Phius Multifamily Lighting & Misc Load Calculator itself: each case is one
# filled-in workbook's inputs and saved results, extracted into the gitignored _private/phius_multifamily/ folder,
# which its MANIFEST.md describes. The workbook is licensed and stays out of the repository, so this test skips when
# the extraction is absent. A common-area row's multiplier counts as that many Spaces of its area. A case marks what
# it cannot compare: a Custom Common Areas tab, an elevator the ENERGY STAR table gives no value for, and yard loads.
class MultifamilyWorkbookPrivateTest < PhComposerTestCase
  M = PhComposer::Programs::Multifamily
  CASES = File.expand_path("../../_private/phius_multifamily/cases.json", __dir__)
  FT2 = 1 / (0.3048**2)
  TOLERANCE = 0.001

  def test_loads_match_the_workbooks
    skip "No workbook cases: see _private/phius_multifamily/MANIFEST.md (licensed, never committed)." unless
      File.exist?(CASES)

    cases = JSON.parse(File.read(CASES))
    skip "The workbook cases are empty." if cases.empty?

    cases.each { |entry| assert_case(entry) }
  end

  private

  def assert_case(entry)
    label = entry.fetch("digest")
    skips = entry.fetch("skip")
    expected = entry.fetch("expected")
    loads = M::Loads.call(input(entry))
    parts = loads.fetch("results").transform_values do |row|
      row.fetch("parts").to_h { |part| [part.fetch("part"), part.fetch("kwh")] }
    end
    assert_in_delta expected.fetch("mel_dwell"), parts.dig("plug_loads", "dwellings"), TOLERANCE, "#{label} MEL"
    assert_in_delta expected.fetch("lights_int_dwell"), parts.dig("interior_lighting", "dwellings"), TOLERANCE,
                    "#{label} interior lighting"
    assert_in_delta expected.fetch("lights_ext_dwell"), parts.dig("exterior_lighting", "dwellings"), TOLERANCE,
                    "#{label} exterior lighting"
    assert_in_delta expected.fetch("lights_garage") || 0.0, parts.dig("garage_lighting", "garage"), TOLERANCE,
                    "#{label} garage"
    unless skips.include?("common_custom")
      assert_in_delta expected.fetch("lights_int_comm") || 0.0, parts.dig("interior_lighting", "common_areas"),
                      TOLERANCE, "#{label} common lighting"
    end
    return if skips.include?("common_custom") || skips.include?("elevator_na")

    assert_in_delta expected.fetch("mel_comm") || 0.0,
                    parts.dig("plug_loads", "common_areas") + parts.dig("plug_loads", "elevators"), TOLERANCE,
                    "#{label} common plug loads"
  end

  # The case's unit types as Dwellings, its rooms as Spaces, and its fixtures, garage and elevators as settings. The
  # unit method gives each type's values per unit; the floor method gives each floor's totals.
  def input(entry)
    per_unit = entry.fetch("method") == "unit"
    dwellings = entry.fetch("unit_types").each_with_index.map do |row, at|
      units = row.fetch("units").to_i
      scale = per_unit ? units : 1
      M::Loads::Dwelling.new(:name => "Type #{at + 1}", :units => units, :bedrooms => row.fetch("bedrooms") * scale,
                             :icfa_m2 => row.fetch("icfa_ft2") * scale / FT2,
                             :high_efficacy => entry.fetch("interior_high_efficacy"), :share_reasons => [],
                             :reasons => [])
    end
    spaces = entry.fetch("rooms").each_with_index.flat_map do |room, at|
      Array.new(room.fetch("multiplier").to_i) do |copy|
        values = M::CommonAreas::DEFAULTS.merge("type" => room.fetch("type"),
                                                "occupancy_sensor" => room.fetch("sensor"))
        M::Loads::Space.new(:id => "room_#{at}_#{copy}", :number => nil, :name => nil,
                            :icfa_m2 => room.fetch("icfa_ft2") / FT2, :values => values)
      end
    end
    elevator = entry.fetch("rooms").any? { |room| room.fetch("type") == "elevator" }
    settings = PhComposer::DeepCopy.call(M::Settings::DEFAULTS).merge(
      "exterior_high_efficacy" => entry.fetch("exterior_high_efficacy"), "garage_lighting" => true,
      "garage_high_efficacy" => entry.fetch("exterior_high_efficacy"),
      "elevators" => elevator ? { "stories_served" => entry.fetch("stories_served")&.to_i, "annual_kwh" => nil } : nil
    )
    M::Loads::Input.new(:settings => settings, :dwellings => dwellings, :spaces => spaces,
                        :floors => entry.fetch("stories_above_grade")&.to_i)
  end
end
