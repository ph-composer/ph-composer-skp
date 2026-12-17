# frozen_string_literal: true

module PhComposer
  module Programs
    # The Program export's part of the export report (ProgramExport): each Building Segment's set points, its
    # Dwellings' counts and the floor area and volume each Zone's Program values multiply, read from the Python result,
    # never the Ruby records.
    module ProgramReport
      # How far, relatively, the exported Room's volume may sit from the Programs view's before the report says so. A
      # gap under the 1 cm a Room closes at moves it less than this near the origin, and by more further off.
      VOLUME_DIFFERENCE = 0.005

      module_function

      # Each Building Segment's set points and Dwellings, and each Zone's floor area and volume, as the Python result
      # reports them.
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
        [Export::ReportHtml.section("Programs", html + zone_measures(rooms, display_units))]
      end

      # The one area a Program's people, ventilation and equipment per floor area multiply and the one volume its air
      # changes do, in the Programs view and downstream, by Zone name, and the area its lighting density multiplies.
      # The volume is the Room's as PHX reads it back.
      def zone_measures(rooms, display_units)
        return "" if rooms.empty?

        columns = { "floor_area_m2" => "area", "volume_m3" => "volume" }
        rooms = rooms.sort_by { |row| [row.fetch("name"), row.fetch("zone_id")] }
        rows = rooms.map do |row|
          [row.fetch("name")] + columns.map do |field, quantity|
            format("%.1f", PhComposer::Units.to_display(row.fetch(field), :quantity => quantity,
                                                                          :system => display_units))
          end
        end
        area, volume = columns.values.map do |quantity|
          PhComposer::Units.label(:quantity => quantity, :system => display_units)
        end
        Export::ReportHtml.heading(3, "Floor area and volume for Program values") +
          Export::ReportHtml.paragraph("People, ventilation and equipment per floor area multiply each Zone's gross " \
                                       "floor area, the area of its Floor Faces, not its Spaces' floor area or iCFA. " \
                                       "Air changes multiply its gross volume, the volume its Faces enclose, not its " \
                                       "Spaces' net volume. A lighting density multiplies its iCFA in the Programs " \
                                       "view and in METr, as Phius counts it, and its gross floor area in " \
                                       "EnergyPlus.") +
          Export::ReportHtml.table(["Zone", "Gross floor area (#{area})", "Gross volume (#{volume})"], rows) +
          rooms.select { |row| volume_apart?(row) }
               .map { |row| Export::ReportHtml.paragraph(volume_note(row, display_units)) }.join
      end

      # Whether the exported Room's volume is not the one the Programs view shows, or that view shows none.
      def volume_apart?(row)
        panel = row["panel_volume_m3"]
        panel.nil? || (row.fetch("volume_m3") - panel).abs > panel * VOLUME_DIFFERENCE
      end

      def volume_note(row, display_units)
        exported, panel = row.values_at("volume_m3", "panel_volume_m3").map do |value|
          next unless value

          "#{format('%.1f', PhComposer::Units.to_display(value, :quantity => 'volume', :system => display_units))} " \
            "#{PhComposer::Units.label(:quantity => 'volume', :system => display_units)}"
        end
        shown = panel ? "shows #{panel}" : "shows no volume, since its Faces do not close as one solid"
        "Check #{row.fetch('name')}: the Programs view #{shown}, and the exported file gives #{exported}, which its " \
          "air changes multiply downstream. #{MissingValues::ONE_SOLID}, or enter the airflows in Zones / Spaces."
      end

      def count(value)
        value.nil? ? "—" : format("%g", value)
      end
    end
  end
end
