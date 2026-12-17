# frozen_string_literal: true

module PhComposer
  module Programs
    module Multifamily
      # The annual energy of a multifamily building's elevators, all of them together, by its dwelling units and the
      # stories they serve (context/CONTRACTS.md, "Multifamily loads"). N-7 points to the ENERGY STAR Multifamily New
      # Construction Simulation Guidelines, Version 1 Rev. 01, section 3.11.3, which publishes the table. Its columns
      # are hydraulic (1 to 6 stories), geared traction (7 to 20) and gearless traction (21 or more); honeybee-ph's
      # PhElevatorHydraulic, PhElevatorGearedTraction and PhElevatorGearlessTraction carry the same numbers where the
      # guideline gives one, and a neighbour's where it gives none (NA). There this answers nil and the user types the
      # energy.
      module Elevators
        UNIT_BANDS = [6, 20, 50].freeze
        STORY_BANDS = [6, 20].freeze
        # kWh a year: rows by units (up to 6, 7 to 20, 21 to 50, over 50), columns by stories served.
        TABLE = [
          [1910.0, nil, nil],
          [2150.0, nil, nil],
          [2940.0, 3150.0, nil],
          [4120.0, 4550.0, 7570.0]
        ].freeze

        module_function

        # kWh a year, or nil where the guideline gives no value.
        def annual_kwh(units, stories)
          TABLE.fetch(band(UNIT_BANDS, units)).fetch(band(STORY_BANDS, stories))
        end

        def band(limits, value)
          limits.index { |limit| value <= limit } || limits.length
        end
      end
    end
  end
end
