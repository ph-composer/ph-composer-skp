# frozen_string_literal: true

module PhComposer
  module Programs
    module Multifamily
      # The common-area values Phius publishes for a multifamily building, 2024 Certification Guidebook v25.1.0,
      # N-7 (pp. 214-219): each interior room type's operating hours a day and lighting power density in W/ft², and
      # the plug loads of an office and a workout room in kWh/ft² a year; and the three outdoor area types, which
      # light exterior lighting. Days a year are 365 unless typed. An elevator cab lights interior lighting at the
      # Elevator row's values.
      module CommonAreaTypes
        Row = Struct.new(:label, :hours_per_day, :lighting_w_ft2, :plug_loads_kwh_ft2, keyword_init: true)

        DAYS_PER_YEAR = 365
        # N-7: "A 10% reduction in LPD is allowed for common spaces where occupancy sensors are documented."
        SENSOR_FACTOR = 0.9
        OTHER = "other"
        # N-7, Multifamily Common Space Lighting and Multifamily Common Space MELs. Other follows nothing: its hours
        # and lighting power are typed, and its plug loads read 0 unless typed.
        INTERIOR = {
          "central_restroom" => Row.new(:label => "Central restroom", :hours_per_day => 1.6, :lighting_w_ft2 => 0.9),
          "common_laundry" => Row.new(:label => "Common laundry", :hours_per_day => 24, :lighting_w_ft2 => 0.7),
          "common_mail" => Row.new(:label => "Common mail", :hours_per_day => 12, :lighting_w_ft2 => 2.8),
          "common_office" => Row.new(:label => "Common office", :hours_per_day => 9, :lighting_w_ft2 => 1.0,
                                     :plug_loads_kwh_ft2 => 3.2),
          "elevator" => Row.new(:label => "Elevator", :hours_per_day => 24, :lighting_w_ft2 => 1.25),
          "equipment_room" => Row.new(:label => "Equipment room", :hours_per_day => 0, :lighting_w_ft2 => 1.5),
          "indoor_corridor" => Row.new(:label => "Indoor corridor", :hours_per_day => 24, :lighting_w_ft2 => 0.5),
          "multi_purpose" => Row.new(:label => "Multi-purpose", :hours_per_day => 12, :lighting_w_ft2 => 1.1),
          "workout_room" => Row.new(:label => "Workout room", :hours_per_day => 16, :lighting_w_ft2 => 0.9,
                                    :plug_loads_kwh_ft2 => 9.8),
          OTHER => Row.new(:label => "Other")
        }.freeze
        SPACE_TYPES = INTERIOR.keys.freeze
        # N-7, Exterior Lighting, and the Elevator row for a cab with no Space.
        AREAS = {
          "elevator_cab" => Row.new(:label => "Elevator cab", :hours_per_day => 24, :lighting_w_ft2 => 1.25),
          "outdoor_stairs" => Row.new(:label => "Outdoor stairs", :hours_per_day => 12, :lighting_w_ft2 => 0.3),
          "outdoor_walkway" => Row.new(:label => "Outdoor walkway", :hours_per_day => 12, :lighting_w_ft2 => 0.3),
          "open_parking" => Row.new(:label => "Open parking", :hours_per_day => 12, :lighting_w_ft2 => 0.15)
        }.freeze
        AREA_TYPES = AREAS.keys.freeze
        INTERIOR_AREA = "elevator_cab"

        module_function

        # kWh a year of a lighting power density, W/ft², over `area_ft2` for `hours` a day on `days` a year.
        def lighting_kwh(hours, days, lighting_w_ft2, area_ft2, sensor: false)
          hours * days * lighting_w_ft2 * area_ft2 / 1000.0 * (sensor ? SENSOR_FACTOR : 1.0)
        end
      end
    end
  end
end
