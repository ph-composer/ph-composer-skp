# frozen_string_literal: true

module PhComposer
  module Programs
    # The Program export's part of the export report (ProgramExport): each Building Segment's set points, its
    # Dwellings' counts, the lighting and plug loads of each one on the Multifamily method, and the floor area and
    # volume each Zone's Program values multiply, read from the Python result, never the Ruby records.
    module ProgramReport
      # How far, relatively, the exported Room's volume may sit from the Programs view's before the report says so. A
      # gap under the 1 cm a Room closes at moves it less than this near the origin, and by more further off.
      VOLUME_DIFFERENCE = 0.005
      LOADS = { "interior_lighting" => "Interior lighting", "exterior_lighting" => "Exterior lighting",
                "garage_lighting" => "Garage lighting", "plug_loads" => "Plug loads",
                "plug_loads_outside" => "Plug loads outside" }.freeze
      BASIS = "Worked out from the 2024 Phius Certification Guidebook v25.1.0, N-7, and the ENERGY STAR Multifamily " \
              "New Construction Simulation Guidelines for elevators."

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
        html += multifamily_loads(result.fetch("multifamily_loads", []), names)
        rooms = result.section(ProgramExport::ROOMS).fetch("rooms", [])
        [Export::ReportHtml.section("Programs", html + zone_measures(rooms, display_units))]
      end

      # Each Building Segment on the Multifamily method: its five loads in kWh a year, whether each was worked out or
      # typed, and the building's total; then the source of the typed ones, the basis and the workbook submitted.
      def multifamily_loads(rows, names)
        return "" if rows.empty?

        segments = rows.group_by { |row| row.fetch("export_identifier") }
        lines = segments.map do |identifier, loads|
          by_load = loads.to_h { |row| [row.fetch("load"), row] }
          [names.fetch(identifier, "")] + LOADS.keys.map { |load| kwh_cell(by_load[load]) }
        end
        totals = LOADS.keys.map do |load|
          values = rows.select { |row| row.fetch("load") == load }.map { |row| row["kwh"] }
          values.any?(&:nil?) ? "Not worked out" : format("%.0f", values.sum)
        end
        notes = segments.filter_map do |identifier, loads|
          source, version = loads.first.values_at("typed_source", "workbook_version")
          parts = []
          parts << "typed results from #{source}" if source && !source.strip.empty?
          parts << "workbook #{version} submitted" if version && !version.strip.empty?
          "#{names.fetch(identifier, '')}: #{parts.join('; ')}." unless parts.empty?
        end
        Export::ReportHtml.heading(3, "Lighting and plug loads") +
          Export::ReportHtml.paragraph("Annual loads, kWh a year, each exported once as a user-defined device in " \
                                       "place of the Phius single-family devices. #{BASIS}") +
          Export::ReportHtml.table(["Building Segment"] + LOADS.values, lines + [["Building total"] + totals]) +
          notes.map { |note| Export::ReportHtml.paragraph(note) }.join
      end

      def kwh_cell(row)
        return "\u2014" unless row
        return "Not worked out" if row["kwh"].nil?

        kwh = format("%.0f", row.fetch("kwh"))
        row.fetch("source") == "typed" ? "#{kwh} (typed)" : kwh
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
