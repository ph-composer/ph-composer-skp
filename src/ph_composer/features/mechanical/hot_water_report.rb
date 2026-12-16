# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The export report's Mechanical: Hot water fixtures section: the one fixture setting WUFI-Passive and METr get for
    # each Building Segment, worked out from the systems the Python result reports, and whether it was chosen or is the
    # default. The hot water export contributes it (HotWaterExport).
    module HotWaterReport
      COLUMNS = ["Building Segment", "Hot Water Systems", "Fixtures"].freeze

      module_function

      def report(result, _display_units)
        rows = result.fetch("hot_water", [])
        return [] if rows.empty?

        body = rows.group_by { |row| row.fetch("segment") }.sort_by { |segment, _rows| segment.to_s }
                   .map { |segment, members| row(segment, members.uniq { |member| member.fetch("item_id") }) }
        lost = result.findings.select { |found| found.fetch("code") == Codes::HOT_WATER_FIXTURES_NOT_EXPORTED }
        html = Export::ReportHtml.table(COLUMNS, body)
        html += Export::ReportHtml.paragraph(lost.map { |found| found.fetch("message") }.join(" ")) unless lost.empty?
        [Export::ReportHtml.section("Mechanical: Hot water fixtures", html)]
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
