# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The export report's Mechanical: Dehumidification section: whether each Building Segment's blended heat pump
    # dehumidifies and at what COP, as the Python result reports it. The heat pump export contributes it
    # (HeatPumpExport).
    module DehumidificationReport
      COLUMNS = ["Building Segment", "Dehumidification", "COP"].freeze

      module_function

      def report(result, _display_units)
        pumps = result.fetch("heat_pumps", []).uniq { |row| row.fetch("system_identifier") }
        return [] if pumps.empty?

        body = pumps.sort_by { |row| row.fetch("segment") }.map { |pump| row(pump) }
        [Export::ReportHtml.section("Mechanical: Dehumidification", Export::ReportHtml.table(COLUMNS, body))]
      end

      def row(pump)
        return [pump.fetch("segment"), "None, its heat pump does not cool", ""] unless pump.fetch("cooling_used")
        return [pump.fetch("segment"), "Off", ""] unless pump.fetch("dehumidification_used")

        cop = pump.fetch("dehumidification_cop").to_s
        [pump.fetch("segment"), "On", pump.fetch("dehumidification_cop_entered") ? cop : "#{cop} (Phius default)"]
      end
    end
  end
end
