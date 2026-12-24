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

    wrong, worst = compare(File.read(CASES))
    puts "Window comfort: the worst SI case is #{format('%.2f', worst * 100)}% off." if worst
    assert_empty wrong
  end

  # Made up, and worked out from the printed rule: 10 F and 8 ft allow 0.2042 Btu/h·ft²·°F.
  CASE = { "version" => "made up", "units" => "ip", "heating_99" => 10, "head_height" => 8, "u_allowed" => "0.204",
           "u_value" => 0.2, "accepted" => true }.freeze

  def test_a_disagreement_is_named_by_its_case_number_alone
    metric = CASE.merge("units" => "si", "heating_99" => -12.2, "head_height" => 2.44, "u_allowed" => "1.16",
                        "u_value" => 1.1)
    between = CASE.merge("head_height" => 13, "u_allowed" => "0.150", "u_value" => 0.15, "accepted" => false)
    assert_empty compare(JSON.generate([CASE, metric, between])).first
    changes = [{ "u_allowed" => "0.205" }, { "accepted" => false }, { "u_value" => 0.3 }]
    assert_equal ["case 1: the allowed U-value differs", "case 2: the tool refuses what passes here",
                  "case 3: the tool accepts what fails here"],
                 compare(JSON.generate(changes.map { |change| CASE.merge(change) })).first
  end

  def test_a_case_typed_wrong_shows_none_of_what_was_typed
    unreadable = [{ "u_allowed" => "0.204 secret" }, { "heating_99" => "secret" }, { "u_value" => nil },
                  { "units" => "secret" }, { "u_allowed" => 0.2 }, { "accepted" => "secret" }]
    wrong, = compare(JSON.generate(unreadable.map { |change| CASE.merge(change) } + ["secret"]))
    assert_equal (1..7).map { |number| "case #{number}: it cannot be read; see this file's header" }, wrong
    ["[{\"u_allowed\": secret}]", "{}", "[]"].each do |text|
      assert_equal [["the case file is not a JSON array of cases"], nil], compare(text)
    end
  end

  private

  # What disagrees, by case number and never with a value, and how far off the worst SI case is.
  def compare(text)
    cases = parse(text)
    return [["the case file is not a JSON array of cases"], nil] unless cases

    readable = cases.map { |entry| readable?(entry) }
    wrong = cases.each_with_index.flat_map do |entry, index|
      found = readable[index] ? problems(entry) : ["it cannot be read; see this file's header"]
      found.map { |what| "case #{index + 1}: #{what}" }
    end
    [wrong, cases.zip(readable).filter_map { |entry, sound| difference(entry) if sound && si?(entry) }.max]
  end

  # The parser quotes what it cannot read, so its own message never leaves here.
  def parse(text)
    cases = JSON.parse(text)
    cases if cases.is_a?(Array) && !cases.empty?
  rescue JSON::ParserError
    nil
  end

  def readable?(entry)
    entry.is_a?(Hash) && %w[ip si].include?(entry["units"]) && [true, false].include?(entry["accepted"]) &&
      %w[heating_99 head_height u_value].all? { |key| entry[key].is_a?(Numeric) } &&
      entry["u_allowed"].is_a?(String) && entry["u_allowed"].match?(/\A\d+(\.\d+)?\z/)
  end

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
