# frozen_string_literal: true

module PhComposer
  module Programs
    # The Program export's part of the export report (ProgramExport): each Building Segment's set points, its
    # Dwellings' counts and the floor area each Zone's values per floor area multiply, read from the Python result,
    # never the Ruby records.
    module ProgramReport
      module_function

      # Each Building Segment's set points and Dwellings, and each Zone's floor area, as the Python result reports them.
      def call(result, display_units)
        points = result.fetch("set_points", [])
        return [] if points.empty?

        unit = PhComposer::Units.label(:quantity => "temperature", :system => display_units)
        temperature = lambda do |value|
          format("%.1f", PhComposer::Units.to_display(value, :quantity => "temperature", :system => display_units))
        end
        html = Export::ReportHtml.table(["Building Segment", "Heating (#{unit})", "Cooling (#{unit})"],
                                        points.map do |row|
                                          [row.fetch("name"), temperature.call(row.fetch("winter_c")),
                                           temperature.call(row.fetch("summer_c"))]
                                        end)
        names = points.to_h { |row| [row.fetch("export_identifier"), row.fetch("name")] }
        dwellings = result.fetch("dwellings", [])
        unless dwellings.empty?
          html += Export::ReportHtml.heading(3, "Dwellings") +
                  Export::ReportHtml.table(%w[Dwelling Building\ Segment Units Bedrooms Occupants],
                                           dwellings.map do |row|
                                             [row.fetch("name"), names.fetch(row.fetch("export_identifier"), ""),
                                              row.fetch("units").to_s, count(row["bedrooms"]),
                                              count(row["occupants"])]
                                           end)
        end
        rooms = result.section(ProgramExport::ROOMS).fetch("rooms", [])
        [Export::ReportHtml.section("Programs", html + floor_areas(rooms, display_units))]
      end

      # The one area a Program's people, ventilation and equipment per floor area multiply, in the Programs view and
      # downstream, by Zone name.
      def floor_areas(rooms, display_units)
        return "" if rooms.empty?

        rows = rooms.sort_by { |row| [row.fetch("name"), row.fetch("zone_id")] }.map do |row|
          area = PhComposer::Units.to_display(row.fetch("floor_area_m2"), :quantity => "area",
                                                                          :system => display_units)
          [row.fetch("name"), format("%.1f", area)]
        end
        unit = PhComposer::Units.label(:quantity => "area", :system => display_units)
        Export::ReportHtml.heading(3, "Floor area for Program values") +
          Export::ReportHtml.paragraph("People, ventilation and equipment per floor area multiply each Zone's gross " \
                                       "floor area, the area of its Floor Faces, not its Spaces' floor area or iCFA.") +
          Export::ReportHtml.table(["Zone", "Gross floor area (#{unit})"], rows)
      end

      def count(value)
        value.nil? ? "—" : format("%g", value)
      end
    end
  end
end
