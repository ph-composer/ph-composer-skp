# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The export report's Photovoltaics section: each Array the Python result reports, by Building Segment, with its
    # capacity, production, factor and production credited, and each Segment's totals. The photovoltaic export
    # contributes it (PhotovoltaicExport).
    module PhotovoltaicReport
      COLUMNS = ["Building Segment", "Array", "Capacity", "Annual production", "Utilization factor",
                 "Credited production"].freeze

      module_function

      def report(result, _display_units)
        rows = result.fetch("photovoltaics", [])
        return [] if rows.empty?

        groups = rows.group_by { |row| row.fetch("building_segment_id") }.values
        body = groups.sort_by { |members| members.first.values_at("segment", "building_segment_id") }
                     .flat_map do |members|
          segment = members.first.fetch("segment")
          members.sort_by { |row| row.values_at("display_name", "id") }.map { |row| report_row(segment, row) } +
            [[segment, "Total", "", energy(members.sum { |row| row.fetch("annual_production_kwh") }), "",
              energy(members.sum { |row| credited(row) })]]
        end
        [Export::ReportHtml.section("Photovoltaics", Export::ReportHtml.table(COLUMNS, body))]
      end

      def report_row(segment, row)
        capacity = row.fetch("capacity_kw")
        factor = row.fetch("utilization_factor")
        [segment, row.fetch("display_name"), capacity.positive? ? "#{Units.format_number(capacity, 2)} kW" : "None",
         energy(row.fetch("annual_production_kwh")), "#{Units.format_number(factor * 100, 1)}%", energy(credited(row))]
      end

      def credited(row)
        row.fetch("annual_production_kwh") * row.fetch("utilization_factor")
      end

      def energy(value)
        "#{Units.format_number(value, 0)} kWh/yr"
      end
    end
  end
end
