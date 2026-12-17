# frozen_string_literal: true

module PhComposer
  module Programs
    module Multifamily
      # Pure: one Building Segment's multifamily lighting and plug loads, kWh a year, from plain values in
      # (context/CONTRACTS.md, "Multifamily loads"). The read and the export both call it, so the two never differ.
      #
      #   Interior lighting  = Dwellings + Spaces with a common-area type + elevator cabs
      #   Exterior lighting  = Dwellings + outdoor areas
      #   Garage lighting    = by dwelling unit, when included
      #   Plug loads         = Dwellings + common-area plug loads + elevators + other loads in conditioned space
      #   Plug loads outside = other loads outside it
      #
      # A part that cannot be worked out makes its total unknown, with every reason. A typed result replaces the
      # calculated one. Each result is rounded to a whole kWh, as 2024 Guidebook 1.4.4.8 asks; its parts are not.
      module Loads
        # A Dwelling in the Segment: its units, its total bedrooms (nil when it has none) and total iCFA over those
        # units, and its share of high-efficacy interior fixtures, nil with `share_reasons` when it is unknown.
        # `reasons` keep it out of every result, as a Dwelling across two Segments is.
        Dwelling = Struct.new(:name, :units, :bedrooms, :icfa_m2, :high_efficacy, :share_reasons, :reasons,
                              keyword_init: true)
        # A Space with a common-area type, in a Zone in no Dwelling: its number and name, its iCFA and its payload's
        # values.
        Space = Struct.new(:id, :number, :name, :icfa_m2, :values, keyword_init: true) do
          def label
            text = [number, name].map(&:to_s).reject(&:empty?).join(" ")
            text.empty? ? "A Space" : "Space #{text}"
          end
        end
        # `floors` is the Segment's number of floors as entered, nil when blank.
        Input = Struct.new(:settings, :dwellings, :spaces, :floors, keyword_init: true)

        PARTS = {
          "interior_lighting" => %w[dwellings common_areas elevator_cabs],
          "exterior_lighting" => %w[dwellings outdoor_areas],
          "garage_lighting" => %w[garage],
          "plug_loads" => %w[dwellings common_areas elevators other_loads],
          "plug_loads_outside" => %w[other_loads]
        }.freeze
        FT2_PER_M2 = Derive::FT2_PER_M2

        module_function

        def call(input)
          settings = input.settings
          units = input.dwellings.sum(&:units)
          spaces = input.spaces.map { |space| space_loads(space) }
          areas = settings.fetch("areas").map { |area| area_lighting(area) }
          elevator = elevator_energy(settings["elevators"], units, input.floors)
          parts = {
            "interior_lighting" => {
              "dwellings" => dwelling_part(input.dwellings) { |dwelling| interior(dwelling, settings) },
              "common_areas" => sum_part(spaces, "lighting_kwh"),
              "elevator_cabs" => sum_part(areas.select { |area| area.fetch("interior") }, "lighting_kwh")
            },
            "exterior_lighting" => {
              "dwellings" => dwelling_part(input.dwellings) { |dwelling| exterior(dwelling, settings) },
              "outdoor_areas" => sum_part(areas.reject { |area| area.fetch("interior") }, "lighting_kwh")
            },
            "garage_lighting" => { "garage" => garage(settings, units) },
            "plug_loads" => {
              "dwellings" => dwelling_part(input.dwellings) { |dwelling| plug_loads(dwelling) },
              "common_areas" => sum_part(spaces, "plug_loads_kwh", :missing => false),
              "elevators" => elevator,
              "other_loads" => other_loads(settings, true)
            },
            "plug_loads_outside" => { "other_loads" => other_loads(settings, false) }
          }
          { "units" => units, "interior_high_efficacy" => workbook_interior(input.dwellings, settings),
            "elevator_kwh" => elevator.fetch("kwh"),
            "results" => parts.to_h { |key, found| [key, result(found, settings.dig("typed_kwh", key))] },
            "spaces" => spaces }
        end

        # One result: its parts, its total worked out, the typed number when there is one, and what it exports.
        def result(found, typed)
          missing = found.values.flat_map { |part| part.fetch("missing") }.uniq
          calculated = missing.empty? ? found.values.sum { |part| part.fetch("kwh") } : nil
          kwh = typed || calculated
          { "kwh" => kwh&.round, "calculated_kwh" => calculated, "typed_kwh" => typed,
            "source" => if typed then "typed"
                        elsif calculated then "calculated"
                        end,
            "parts" => found.map { |part, value| { "part" => part, "kwh" => value.fetch("kwh") } },
            "missing" => missing }
        end

        def part(kwh, missing = [])
          { "kwh" => missing.empty? ? kwh : nil, "missing" => missing }
        end

        # The sum of `block`'s kWh over every Dwelling; unknown with each Dwelling's reasons when any is.
        def dwelling_part(dwellings)
          found = dwellings.map { |dwelling| yield dwelling }
          part(found.sum { |row| row.fetch("kwh") || 0.0 }, found.flat_map { |row| row.fetch("missing") })
        end

        # The sum of `key` over `rows`; unknown with their reasons when it counts what they lack.
        def sum_part(rows, key, missing: true)
          part(rows.sum { |row| row.fetch(key) || 0.0 }, missing ? rows.flat_map { |row| row.fetch("missing") } : [])
        end

        def ft2(area_m2)
          area_m2 * FT2_PER_M2
        end

        # ---------------------------------------------------------------- Dwellings

        def interior(dwelling, settings)
          return part(nil, dwelling.reasons) unless dwelling.reasons.empty?

          fraction = settings["interior_high_efficacy"] || dwelling.high_efficacy
          return part(nil, dwelling.share_reasons) if fraction.nil?

          part(Derive.lighting_interior_kwh(ft2(dwelling.icfa_m2), fraction, dwelling.units))
        end

        def exterior(dwelling, settings)
          return part(nil, dwelling.reasons) unless dwelling.reasons.empty?

          part(Derive.lighting_exterior_kwh(ft2(dwelling.icfa_m2), settings.fetch("exterior_high_efficacy"),
                                            dwelling.units))
        end

        def plug_loads(dwelling)
          return part(nil, dwelling.reasons) unless dwelling.reasons.empty?
          return part(nil, ["#{dwelling.name} has no bedrooms."]) if dwelling.bedrooms.nil?

          part(Derive.misc_electrical_kwh(dwelling.bedrooms, ft2(dwelling.icfa_m2), dwelling.units))
        end

        def garage(settings, units)
          return part(0.0) unless settings.fetch("garage_lighting")

          part(Derive.lighting_garage_kwh(settings.fetch("garage_high_efficacy"), units))
        end

        # The one interior share the workbook takes for every unit: the typed one, else the Dwellings' shares
        # weighted by the part of the interior formula that does not depend on them, 455 × units + 0.8 × iCFA, which
        # gives the same total. Nil when a Dwelling's share is unknown or there is no Dwelling.
        def workbook_interior(dwellings, settings)
          return settings["interior_high_efficacy"] if settings["interior_high_efficacy"]
          return nil if dwellings.empty? || dwellings.any? { |dwelling| dwelling.high_efficacy.nil? }

          weights = dwellings.map { |dwelling| (455 * dwelling.units) + (0.8 * ft2(dwelling.icfa_m2)) }
          dwellings.zip(weights).sum { |dwelling, weight| dwelling.high_efficacy * weight } / weights.sum
        end

        # ---------------------------------------------------------------- common areas

        # A Space's lighting and plug loads, kWh a year, with what its lighting lacks. Blank values follow N-7 and 365
        # days; Other follows nothing, so its hours and lighting power must be typed.
        def space_loads(space)
          values = space.values
          row = CommonAreaTypes::INTERIOR.fetch(values.fetch("type"))
          hours = values["hours_per_day"] || row.hours_per_day
          lighting = values["lighting_w_m2"] ? values["lighting_w_m2"] / FT2_PER_M2 : row.lighting_w_ft2
          days = values["days_per_year"] || CommonAreaTypes::DAYS_PER_YEAR
          missing = []
          missing << "#{space.label} is Other and has no hours a day." if hours.nil?
          missing << "#{space.label} is Other and has no lighting power." if lighting.nil?
          area = ft2(space.icfa_m2)
          plug = if values["plug_loads_kwh_m2"] then values["plug_loads_kwh_m2"] * space.icfa_m2
                 else (row.plug_loads_kwh_ft2 || 0.0) * area
                 end
          lighting_kwh = if missing.empty?
                           CommonAreaTypes.lighting_kwh(hours, days, lighting, area,
                                                        :sensor => values.fetch("occupancy_sensor"))
                         end
          { "id" => space.id, "lighting_kwh" => lighting_kwh, "plug_loads_kwh" => plug, "missing" => missing }
        end

        def area_lighting(area)
          row = CommonAreaTypes::AREAS.fetch(area.fetch("type"))
          { "interior" => area.fetch("type") == CommonAreaTypes::INTERIOR_AREA,
            "lighting_kwh" => CommonAreaTypes.lighting_kwh(row.hours_per_day, CommonAreaTypes::DAYS_PER_YEAR,
                                                           row.lighting_w_ft2, ft2(area.fetch("area_m2"))),
            "missing" => [] }
        end

        # ---------------------------------------------------------------- elevators and other loads

        def elevator_energy(elevators, units, floors)
          return part(0.0) if elevators.nil?
          return part(elevators["annual_kwh"]) if elevators["annual_kwh"]

          stories = elevators["stories_served"] || floors
          if stories.nil?
            return part(nil, ["Enter the stories the elevators serve, or the Building Segment's number of floors."])
          end

          kwh = Elevators.annual_kwh(units, stories)
          return part(kwh) if kwh

          part(nil, ["ENERGY STAR gives no elevator energy for #{units} units on #{stories} stories; enter it."])
        end

        def other_loads(settings, inside)
          part(settings.fetch("other_loads").select { |load| load.fetch("in_conditioned_space") == inside }
                       .sum { |load| load.fetch("annual_kwh") }.to_f)
        end
      end
    end
  end
end
