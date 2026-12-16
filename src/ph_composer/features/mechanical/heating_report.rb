# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The export report's Mechanical: Space heating section: each Building Segment's heating coverage as the Python
    # result reports it, its blended heat pump's beside its Electric Heaters', each device counted once. The heat pump
    # export contributes it (HeatPumpExport).
    module HeatingReport
      COLUMNS = ["Building Segment", "Heat pump", "Electric heaters", "Total"].freeze

      module_function

      def report(result, _display_units)
        pumps = by_segment(result.fetch("heat_pumps", []), "system_identifier")
        heaters = by_segment(result.section(ElectricHeaterExport::SECTION).fetch("electric_heaters", []), "identifier")
        return [] if pumps.empty? && heaters.empty?

        body = (pumps.keys | heaters.keys).sort.map { |segment| row(segment, pumps[segment], heaters[segment]) }
        [Export::ReportHtml.section("Mechanical: Space heating", Export::ReportHtml.table(COLUMNS, body))]
      end

      def row(segment, heat_pump, heaters)
        shares = [heat_pump, heaters, HeatingCoverage.sum([heat_pump, heaters].compact)]
        [segment] + shares.map { |share| share ? HeatingCoverage.percent(share) : "None" }
      end

      # Each Segment's summed coverage over `rows`, one per device and Zone, each `identifier` once.
      def by_segment(rows, identifier)
        rows.group_by { |row| row.fetch("segment") }.transform_values do |members|
          HeatingCoverage.sum(members.uniq { |row| row.fetch(identifier) }.map { |row| row.fetch("percent_coverage") })
        end
      end
    end
  end
end
