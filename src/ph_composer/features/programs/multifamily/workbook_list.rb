# frozen_string_literal: true

module PhComposer
  module Programs
    module Multifamily
      # Pure: the values to type into the Phius Multifamily Lighting & Misc Load Calculator for one Building Segment,
      # in the workbook's own tabs and order, areas in ft² (context/CONTRACTS.md, "Multifamily loads"). The workbook
      # is still what is submitted; PH-Composer copies none of it, and names its tabs only so each line can be found.
      #
      # Dwellings with the same bedrooms and the same iCFA per unit, to 1 ft², are one unit type. A Space is never
      # grouped with another through the workbook's multiplier, which v24.0.2 does not apply to every result. Then the
      # five results to compare, each calculated or typed, and the differences to expect.
      module WorkbookList
        DWELLING_UNITS = "Dwelling Units"
        DEFAULT_COMMON = "Default Common Areas"
        CUSTOM_COMMON = "Custom Common Areas"
        EXTERIOR = "Exterior Lights & Yard"
        FT2_PER_M2 = Derive::FT2_PER_M2
        LABELS = { "interior_lighting" => "Interior lighting", "exterior_lighting" => "Exterior lighting",
                   "garage_lighting" => "Garage lighting", "plug_loads" => "Plug loads",
                   "plug_loads_outside" => "Plug loads outside" }.freeze

        module_function

        # `{"tabs" => [{"tab", "lines" => [[cell, ...]]}], "results" => [...], "differences" => [...], "text"}`.
        # `text` is every tab's lines and the results, tab-separated, ready to paste.
        def call(input, loads, floors:)
          settings = input.settings
          custom = input.spaces.any? { |space| custom?(space.values) }
          tabs = [dwelling_units(input, loads), common_areas(input, settings, floors, custom),
                  exterior(settings)].compact
          results = Settings::RESULTS.map do |key|
            row = loads.fetch("results").fetch(key)
            { "result" => key, "label" => LABELS.fetch(key), "kwh" => row.fetch("kwh"),
              "source" => row.fetch("source") }
          end
          list = { "tabs" => tabs, "results" => results, "differences" => differences(settings, loads) }
          list.merge("text" => text(list))
        end

        def ft2(area_m2)
          (area_m2 * FT2_PER_M2).round(1)
        end

        # ---------------------------------------------------------------- Dwelling Units

        def dwelling_units(input, loads)
          types = unit_types(input.dwellings)
          lines = [["Unit method", "Multifamily"]]
          lines.concat(types.map do |type|
            ["Unit type", type.fetch("name"), type.fetch("icfa_ft2"), type.fetch("units"), type.fetch("bedrooms")]
          end)
          interior = loads["interior_high_efficacy"]
          lines << ["High-efficacy interior fixtures, %", interior && percent(interior)]
          lines << ["High-efficacy exterior fixtures, %", percent(input.settings.fetch("exterior_high_efficacy"))]
          { "tab" => DWELLING_UNITS, "lines" => lines }
        end

        # One row per distinct bedrooms and iCFA of one unit, iCFA to 1 ft², named after its Dwellings.
        def unit_types(dwellings)
          rows = dwellings.map do |dwelling|
            units = dwelling.units
            { "names" => [dwelling.name], "units" => units,
              "icfa_ft2" => (dwelling.icfa_m2 * FT2_PER_M2 / units).round,
              "bedrooms" => dwelling.bedrooms && (dwelling.bedrooms.to_f / units) }
          end
          rows.group_by { |row| [row.fetch("bedrooms"), row.fetch("icfa_ft2")] }.map do |(bedrooms, icfa), group|
            names = group.flat_map { |row| row.fetch("names") }.sort
            { "name" => names.length > 1 ? "#{names.first} and #{names.length - 1} more" : names.first,
              "icfa_ft2" => icfa, "units" => group.sum { |row| row.fetch("units") },
              "bedrooms" => bedrooms && whole(bedrooms) }
          end
        end

        # ---------------------------------------------------------------- common areas

        # The Default tab, or the Custom tab when any Space is Other or holds a typed number. On the Custom tab each
        # distinct set of values is its own space type, numbered where two share a room type's name, and each room
        # names its own. Every elevator cab entered is an Elevator room; elevators with none add one of no area.
        def common_areas(input, settings, floors, custom)
          elevators = settings["elevators"]
          lines = [["Stories above grade", floors],
                   ["Stories served by elevator", elevators && (elevators["stories_served"] || floors)]]
          spaces = input.spaces.sort_by { |space| [space.number.to_s, space.name.to_s] }
          types = custom ? space_types(spaces) : {}
          rooms = spaces.map do |space|
            values = space.values
            type = custom ? types.fetch(space_type(space)) : CommonAreaTypes::INTERIOR.fetch(values.fetch("type")).label
            ["Room", type, space.number, space.name, values.fetch("occupancy_sensor") ? "Y" : "N", 1,
             ft2(space.icfa_m2)]
          end
          cabs = settings.fetch("areas").select { |area| area.fetch("type") == CommonAreaTypes::INTERIOR_AREA }
          cabs = [{ "name" => "Elevator", "area_m2" => 0.0 }] if cabs.empty? && elevators
          rooms.concat(cabs.map { |cab|
            ["Room", "Elevator", nil, cab.fetch("name"), "N", 1, ft2(cab.fetch("area_m2"))]
          })
          return nil if rooms.empty? && elevators.nil?
          return { "tab" => DEFAULT_COMMON, "lines" => lines + rooms } unless custom

          definitions = types.map { |row, label| ["Space type", label] + row.drop(2) }
          { "tab" => CUSTOM_COMMON, "lines" => lines + definitions + rooms }
        end

        # Each distinct Custom tab space type row, in the order its first Space comes, with its name: the room type's,
        # numbered when more than one type row takes it.
        def space_types(spaces)
          rows = spaces.map { |space| space_type(space) }.uniq
          counts = rows.map { |row| row[1] }.tally
          seen = Hash.new(0)
          rows.to_h do |row|
            label = row[1]
            [row, counts.fetch(label) > 1 ? "#{label} #{seen[label] += 1}" : label]
          end
        end

        def custom?(values)
          values.fetch("type") == CommonAreaTypes::OTHER ||
            %w[hours_per_day days_per_year lighting_w_m2 plug_loads_kwh_m2].any? { |key| values[key] }
        end

        # A Custom tab space type: its days, hours, lighting power, W/ft², and plug loads, kWh/ft² a year.
        def space_type(space)
          values = space.values
          row = CommonAreaTypes::INTERIOR.fetch(values.fetch("type"))
          lighting = values["lighting_w_m2"] ? values["lighting_w_m2"] / FT2_PER_M2 : row.lighting_w_ft2
          plug = values["plug_loads_kwh_m2"] ? values["plug_loads_kwh_m2"] / FT2_PER_M2 : row.plug_loads_kwh_ft2
          ["Space type", row.label, values["days_per_year"] || CommonAreaTypes::DAYS_PER_YEAR,
           values["hours_per_day"] || row.hours_per_day, lighting && lighting.round(3), (plug || 0.0).round(3)]
        end

        # ---------------------------------------------------------------- Exterior Lights & Yard

        def exterior(settings)
          outdoor = settings.fetch("areas").reject { |area| area.fetch("type") == CommonAreaTypes::INTERIOR_AREA }
          loads = settings.fetch("other_loads")
          return nil if outdoor.empty? && loads.empty? && settings.fetch("garage_lighting")

          lines = [["Method", "Custom"]]
          lines.concat(outdoor.map do |area|
            ["Area", CommonAreaTypes::AREAS.fetch(area.fetch("type")).label, area.fetch("name"), "Outside",
             ft2(area.fetch("area_m2"))]
          end)
          lines.concat(loads.map do |load|
            ["Load", "User defined", load.fetch("name"), load.fetch("in_conditioned_space") ? "Inside" : "Outside",
             load.fetch("annual_kwh")]
          end)
          { "tab" => EXTERIOR, "lines" => lines }
        end

        # ---------------------------------------------------------------- results

        def differences(settings, loads)
          found = loads.fetch("results").select { |_key, row| row.fetch("source") == "typed" }.map do |key, _row|
            "#{LABELS.fetch(key)} is typed, so the workbook's result may differ."
          end
          if settings.dig("elevators", "annual_kwh")
            found << "The elevator energy is typed over the ENERGY STAR value the workbook uses."
          end
          unless settings.fetch("garage_lighting")
            found << "Garage lighting is left out; the workbook adds it unless its garage lighting is 0."
          end
          found
        end

        def percent(fraction)
          whole(fraction * 100.0)
        end

        def whole(number)
          rounded = number.round(2)
          rounded == rounded.round ? rounded.round : rounded
        end

        def text(list)
          blocks = list.fetch("tabs").map do |tab|
            ([tab.fetch("tab")] + tab.fetch("lines").map { |line|
              line.map { |cell| cell.to_s.gsub(/[\t\r\n]+/, " ") }.join("\t")
            })
              .join("\n")
          end
          results = list.fetch("results").map do |row|
            [row.fetch("label"), row.fetch("kwh").to_s, row.fetch("source").to_s].join("\t")
          end
          (blocks + [(["Results"] + results).join("\n")] + list.fetch("differences").map { |line| line }).join("\n\n")
        end
      end
    end
  end
end
