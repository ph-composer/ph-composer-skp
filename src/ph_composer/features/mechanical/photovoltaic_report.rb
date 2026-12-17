# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The export report's Photovoltaics section: each Array the Python result reports, by Building Segment, with its
    # capacity, production, location, utilization, factor and production credited, and each Segment's totals. Where
    # METr works out the share credited (its PV utilization calculator, or an off-site Array), the factor and the
    # credited production say so, and the Segment's credited total is left blank. The photovoltaic export contributes
    # it (PhotovoltaicExport).
    module PhotovoltaicReport
      COLUMNS = ["Building Segment", "Array", "Capacity", "Annual production", "Location", "Utilization",
                 "Utilization factor", "Credited production"].freeze
      LOCATIONS = { "on_site" => "On-site", "off_site" => "Off-site" }.freeze
      UTILIZATION = { "entered" => "Entered factor", "calculator" => "PV utilization calculator",
                      "owned" => "Owned by the project", "community" => "Community",
                      "virtual_ppa" => "Virtual power purchase agreement",
                      "recs" => "Renewable energy certificates" }.freeze
      IN_METR = "Worked out in METr"

      module_function

      def report(result, _display_units)
        rows = result.fetch("photovoltaics", [])
        return [] if rows.empty?

        groups = rows.group_by { |row| row.fetch("building_segment_id") }.values
        body = groups.sort_by { |members| members.first.values_at("segment", "building_segment_id") }
                     .flat_map do |members|
          segment = members.first.fetch("segment")
          members.sort_by { |row| row.values_at("display_name", "id") }.map { |row| report_row(segment, row) } +
            [total_row(segment, members)]
        end
        [Export::ReportHtml.section("Photovoltaics", Export::ReportHtml.table(COLUMNS, body))]
      end

      def report_row(segment, row)
        capacity = row.fetch("capacity_kw")
        factor = entered?(row) ? "#{Units.format_number(row.fetch('utilization_factor') * 100, 1)}%" : IN_METR
        [segment, row.fetch("display_name"), capacity.positive? ? "#{Units.format_number(capacity, 2)} kW" : "None",
         energy(row.fetch("annual_production_kwh")), LOCATIONS.fetch(row.fetch("location")),
         UTILIZATION.fetch(row["onsite_method"] || row.fetch("offsite_kind")), factor,
         entered?(row) ? energy(credited(row)) : IN_METR]
      end

      # A Segment's production, and its credited production where every Array's factor is entered.
      def total_row(segment, members)
        credited = members.all? { |row| entered?(row) } ? energy(members.sum { |row| credited(row) }) : ""
        [segment, "Total", "", energy(members.sum { |row| row.fetch("annual_production_kwh") }), "", "", "", credited]
      end

      # Whether the row's factor is the entered one: on site, entered.
      def entered?(row)
        row.fetch("location") == "on_site" && row.fetch("onsite_method") == "entered"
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
