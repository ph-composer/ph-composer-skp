# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The export report's Mechanical: Hot water fixtures section: the one fixture setting WUFI-Passive and METr get for
    # each Building Segment, worked out from the systems the Python result reports, and whether it was chosen or is the
    # default; and its Mechanical: Rated electric water heaters section, what each electric heater's EF or UEF exports.
    # The hot water export contributes both (HotWaterExport).
    module HotWaterReport
      COLUMNS = ["Building Segment", "Hot Water Systems", "Fixtures"].freeze
      RATED_COLUMNS = ["Building Segment", "Hot Water Heater", "Rating", "EF", "Performance ratio",
                       "Source energy factor"].freeze
      CO2E = "co2e_factor"
      TANK_NOTE = "Phius works out the EF of an electric tank from its UEF, and takes no more than " \
                  "#{HotWater::EfficiencyRating::TANK_EF_LIMIT}. Source: Phius Certification Guidebook v25.1.0, " \
                  "section 1.4.4.14.".freeze

      module_function

      def report(result, display_units)
        rows = result.fetch("hot_water", [])
        return [] if rows.empty?

        body = rows.group_by { |row| row.fetch("segment") }.sort_by { |segment, _rows| segment.to_s }
                   .map { |segment, members| row(segment, members.uniq { |member| member.fetch("item_id") }) }
        lost = result.findings.select { |found| found.fetch("code") == Codes::HOT_WATER_FIXTURES_NOT_EXPORTED }
        html = Export::ReportHtml.table(COLUMNS, body)
        html += Export::ReportHtml.paragraph(lost.map { |found| found.fetch("message") }.join(" ")) unless lost.empty?
        [Export::ReportHtml.section("Mechanical: Hot water fixtures", html)] + rated(rows, display_units)
      end

      # Each heater with an EF or UEF once per Building Segment, with the numbers WUFI-Passive and METr get.
      def rated(rows, display_units)
        listed = rows.flat_map do |row|
          row.fetch("rated_heaters").map { |heater| [row.fetch("segment"), heater] }
        end.uniq
        return [] if listed.empty?

        body = listed.map { |segment, heater| [segment] + rated_row(heater, display_units) }.sort
        co2e = "CO2e factor (#{Units.label(:quantity => CO2E, :system => display_units)})"
        html = Export::ReportHtml.table(RATED_COLUMNS + [co2e], body)
        tanks = listed.any? { |_segment, heater| heater.fetch("kind") == HotWater::EfficiencyRating::UEF_TANK }
        html += Export::ReportHtml.paragraph(TANK_NOTE) if tanks
        [Export::ReportHtml.section("Mechanical: Rated electric water heaters", html)]
      end

      def rated_row(heater, display_units)
        rating = format(HotWater::EfficiencyRating::KINDS.fetch(heater.fetch("kind")),
                        Units.format_number(heater.fetch("value"), 4))
        numbers = %w[energy_factor performance_ratio source_energy_factor].map do |key|
          Units.format_number(heater.fetch(key), 4)
        end
        [heater.fetch("display_name"), rating] + numbers +
          [Units.format(heater.fetch(CO2E), :quantity => CO2E, :system => display_units, :show_unit => false)]
      end

      # `systems` are the Segment's rows, one per System.
      def row(segment, systems)
        used = HotWater::Fixtures.used(systems)
        chosen = systems.any? { |system| system.fetch("fixture_choice") == used.choice }
        fixtures = used.to_s.sub(/\A./, &:upcase)
        [segment, systems.map { |system| system.fetch("display_name") }.sort.join(", "),
         chosen ? fixtures : "#{fixtures}, the default, not a choice"]
      end
    end
  end
end
