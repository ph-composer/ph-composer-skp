# frozen_string_literal: true

module PhComposer
  module WindowComfort
    # Pure: the window comfort and temperature-factor rules as the Phius 2024 Certification Guidebook v25.1.0 prints
    # them. The constants are in the Guidebook's units (ft, °F, Btu/h·ft²·°F). Every argument and answer is SI: a
    # method converts what it is given, calculates in the printed units and converts the answer.
    module Criteria
      # Interior surface film resistance, h·ft²·°F/Btu, and indoor temperature (N-3).
      INTERIOR_FILM = 0.74
      INDOOR_F = 68.0
      # The temperature drop allowed from the room to the glass, °F (N-3): up to LOW_HEAD_FT it falls with the head
      # height from a cap, and from HIGH_HEAD_FT it is one number. Nothing is published between the two.
      DROP_AT_FLOOR_F = 14.7
      DROP_PER_FOOT_F = 0.742
      DROP_CAP_F = 13.3
      HIGH_HEAD_DROP_F = 6.0
      LOW_HEAD_FT = 10.0
      HIGH_HEAD_FT = 16.0
      # Perimeter heat stands in for the U-value of a window higher than this (N-3).
      PERIMETER_HEAT_HEAD_FT = 6.0

      # The U-values a lite is compared with, W/m²K: it passes at or below `pass_w_m2k` and fails above `fail_w_m2k`.
      # The two differ only where the Guidebook gives no rule.
      Limits = Data.define(:pass_w_m2k, :fail_w_m2k)

      module_function

      # Whether the 99% heating temperature is colder than the room. Where it is not, every U-value is allowed.
      def limited?(heating_99_c)
        fahrenheit(heating_99_c) < INDOOR_F
      end

      # The limits at a head height, or nil where nothing limits the U-value.
      def comfort_limits(head_height_m, heating_99_c)
        return nil unless limited?(heating_99_c)

        outdoor_f = fahrenheit(heating_99_c)
        low_f, high_f = allowed_drops_f(feet(head_height_m))
        Limits.new(:pass_w_m2k => u_allowed_w_m2k(low_f, outdoor_f), :fail_w_m2k => u_allowed_w_m2k(high_f, outdoor_f))
      end

      # The temperature factor of a surface with this U-value: N-2's definition with N-3's film.
      def frsi(u_w_m2k)
        1.0 - (INTERIOR_FILM * Units.to_display(u_w_m2k, :quantity => "u_value", :system => "IP"))
      end

      def perimeter_heat?(head_height_m)
        feet(head_height_m) > PERIMETER_HEAT_HEAD_FT
      end

      # The strictest and the loosest drop the Guidebook supports at this height; one value where it prints a rule.
      def allowed_drops_f(head_ft)
        return [HIGH_HEAD_DROP_F, HIGH_HEAD_DROP_F] if head_ft >= HIGH_HEAD_FT

        sloped_f = [DROP_AT_FLOOR_F - (DROP_PER_FOOT_F * [head_ft, LOW_HEAD_FT].min), DROP_CAP_F].min
        [head_ft > LOW_HEAD_FT ? HIGH_HEAD_DROP_F : sloped_f, sloped_f]
      end

      def u_allowed_w_m2k(drop_f, outdoor_f)
        Units.from_display(drop_f / (INTERIOR_FILM * (INDOOR_F - outdoor_f)), :quantity => "u_value", :system => "IP")
      end

      def fahrenheit(celsius)
        Units.to_display(celsius, :quantity => "temperature", :system => "IP")
      end

      def feet(metres)
        Units.to_display(metres, :quantity => "length", :system => "IP")
      end
      private_class_method :allowed_drops_f, :u_allowed_w_m2k, :fahrenheit, :feet
    end
  end
end
