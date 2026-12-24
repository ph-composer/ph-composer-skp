# frozen_string_literal: true

require "json"
require_relative "../test_helper"

# The comfort limits against Phius's own window comfort tool. The tool is licensed: no case value, and nothing about how
# the tool works, belongs in the repository, a pull request or a failure message, so a message names a case by its
# number alone. The cases are read from the gitignored _private/window_comfort/cases.json, and this test skips when
# that file is absent.
#
# To make the cases, a person fills in their own saved copy of the tool by hand. Cover at least three locations with
# five head heights each, among them some up to 10 ft, some between 10 and 16 ft and some at 16 ft or more, all of it
# in both unit systems. Write each as one object in a JSON array:
#
#   version       the tool's version, as text
#   units         "ip" (°F, ft, Btu/h·ft²·°F) or "si" (°C, m, W/m²K), the system the tool was set to
#   heating_99    the 99% heating temperature
#   head_height   the head height
#   u_allowed     the U-value the tool allows, as text with every digit it displays
#   u_value       a U-value entered in the tool
#   accepted      true or false, whether the tool accepted `u_value`
#
# The Guidebook prints its rule in imperial units, so imperial cases agree to the digits displayed and SI ones within
# 1%. Between 10 and 16 ft the tool's limit lies between the two published ones. A case that disagrees is reported to
# the maintainer: the code follows the Guidebook and is never changed to match the tool.
class WindowComfortPrivateTest < PhComposerTestCase
  CRITERIA = PhComposer::WindowComfort::Criteria
  UNITS = PhComposer::Units
  CASES = File.expand_path("../../_private/window_comfort/cases.json", __dir__)
  SI_TOLERANCE = 0.01

  def test_the_limits_match_the_phius_tool
    skip "No cases: this file says how to make them (licensed, never committed)." unless File.exist?(CASES)

    cases = JSON.parse(File.read(CASES))
    refute_empty cases, "The case file is empty."
    wrong = cases.each.with_index(1).flat_map do |entry, number|
      problems(entry).map { |what| "case #{number}: #{what}" }
    end
    worst = cases.select { |entry| si?(entry) }.filter_map { |entry| difference(entry) }.max
    puts "Window comfort: the worst SI case is #{format('%.2f', worst * 100)}% off." if worst
    assert_empty wrong
  end

  private

  def problems(entry)
    low, high = limits(entry)
    return ["no limit applies at its temperature"] unless low

    allowed = Float(entry.fetch("u_allowed"))
    slack = si?(entry) ? SI_TOLERANCE : 0.0
    found = []
    found << "the allowed U-value differs" unless allowed_agrees?(entry, low, high, allowed)
    u_value = entry.fetch("u_value")
    found << "the tool refuses what passes here" if u_value <= low * (1 - slack) && !entry.fetch("accepted")
    found << "the tool accepts what fails here" if u_value > high * (1 + slack) && entry.fetch("accepted")
    found
  end

  # Between the two limits, or equal to the one there is: to 1% in SI, and to the digits displayed in imperial units.
  def allowed_agrees?(entry, low, high, allowed)
    return allowed.between?(low * (1 - SI_TOLERANCE), high * (1 + SI_TOLERANCE)) if si?(entry)

    digits = entry.fetch("u_allowed")[/\.(\d*)\z/, 1].to_s.length
    allowed.between?(low.round(digits), high.round(digits))
  end

  # How far an SI case's limit is from the published one, or nil between the heights, where there are two.
  def difference(entry)
    low, high = limits(entry)
    ((Float(entry.fetch("u_allowed")) - low) / low).abs if low && low == high
  end

  # The strict and the loose limit in the case's own units, or nil where nothing limits the U-value.
  def limits(entry)
    system = entry.fetch("units").upcase
    height_m = UNITS.from_display(entry.fetch("head_height"), :quantity => "length", :system => system)
    heating_99_c = UNITS.from_display(entry.fetch("heating_99"), :quantity => "temperature", :system => system)
    CRITERIA.comfort_limits(height_m.round(6), heating_99_c)&.then do |found|
      [found.pass_w_m2k, found.fail_w_m2k].map do |u|
        UNITS.to_display(u, :quantity => "u_value", :system => system)
      end
    end
  end

  def si?(entry)
    entry.fetch("units") == "si"
  end
end
