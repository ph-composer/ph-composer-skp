# frozen_string_literal: true

module PhComposer
  module WindowComfort
    # Pure: whether one lite meets the comfort criterion and the condensation criterion, each with its reason. The
    # order of the rules is part of the contract, since it decides the reason a reader sees: an exemption, then a
    # missing input, then the limits. A result the published rule does not settle is `check`, never `pass`.
    module Check
      COMFORT_RESULTS = %w[pass fail check not_checked exempt].freeze
      CONDENSATION_RESULTS = %w[pass fail check not_checked shown_by_test].freeze
      # An estimated temperature factor this near the required one, on either side, is not judged. The band is
      # PH-Composer's own: Phius's tool adds a margin the Guidebook does not publish.
      ESTIMATE_BAND = 0.02
      BAND_NOISE = 1.0e-9

      # `reason` is nil where the result needs none.
      Result = Data.define(:value, :reason)
      # A surface's temperature factor; `estimated` when it comes from a U-value.
      Surface = Data.define(:frsi, :estimated)
      # `value_w_m2k` is the U-value compared, nil when the lite has none; `source` is calculated or rated;
      # `other_size` when it was calculated for another size than the lite's.
      UValue = Data.define(:value_w_m2k, :source, :other_size)
      # One lite's facts. `entered` is its UnitValues entry, nil when that cannot be read; `frames` is each side's
      # `uf_w_m2k` and `frsi`; `measured` a HeadHeight::Measured whose height may be typed.
      Lite = Data.define(:entered, :placed, :sloped, :measured, :u_value, :ug_w_m2k, :frames) do
        def exemption
          entered["comfort_exemption"]
        end

        def whole_door?
          !entered.nil? && entered["condensation_by"] == "whole_door"
        end
      end

      module_function

      def comfort(lite, heating_99_c)
        return result("not_checked", "values_unreadable") unless lite.entered
        return result("exempt", lite.exemption) if %w[not_regularly_occupied ada_door].include?(lite.exemption)
        return result("exempt", "perimeter_heat") if perimeter_heat?(lite)

        missing = missing_for_comfort(lite, heating_99_c)
        return result("not_checked", missing) if missing
        return result("check", "u_value_not_positive") unless lite.u_value.value_w_m2k.positive?
        return result("pass") unless Criteria.limited?(heating_99_c)
        return result("check", "sloped") if lite.sloped

        against_limits(lite, limits(lite, heating_99_c))
      end

      # The U-values the lite is compared with, or nil where an input is missing or no limit applies.
      def limits(lite, heating_99_c)
        return nil if heating_99_c.nil? || lite.measured.height_m.nil? || lite.sloped

        Criteria.comfort_limits(lite.measured.height_m, heating_99_c)
      end

      # Whether perimeter heat stands in for the U-value. A height from the Zone's floor may read taller than the lite
      # stands, so it cannot show that the lite is high enough.
      def perimeter_heat?(lite)
        measured = lite.measured
        lite.exemption == "perimeter_heat" && !measured.height_m.nil? && measured.source != "zone_floor" &&
          Criteria.perimeter_heat?(measured.height_m)
      end

      # What the Model lacks first, since one entry settles every lite.
      def missing_for_comfort(lite, heating_99_c)
        return "heating_temperature_missing" if heating_99_c.nil?
        return "geometry_unknown" unless lite.placed
        return "no_floor" if lite.measured.height_m.nil?

        missing_u_value(lite.u_value)
      end

      def missing_u_value(u_value)
        return "u_value_missing" if u_value.value_w_m2k.nil?

        "u_value_other_size" if u_value.other_size
      end

      def against_limits(lite, limits)
        u_w_m2k = lite.u_value.value_w_m2k
        low_head = lite.exemption == "perimeter_heat" && !Criteria.perimeter_heat?(lite.measured.height_m)
        note = low_head ? "perimeter_heat_low" : nil
        return result("pass", note) if u_w_m2k <= limits.pass_w_m2k
        return result("check", "zone_floor") if lite.measured.source == "zone_floor"
        return result("fail", note || "u_value_above_limit") if u_w_m2k > limits.fail_w_m2k

        result("check", "between_heights")
      end

      def condensation(lite, required_frsi)
        return result("not_checked", "values_unreadable") unless lite.entered
        return result("shown_by_test", "shown_by_test") if lite.entered["condensation_by"] == "test"
        return result("not_checked", "required_frsi_missing") if required_frsi.nil?

        missing, detail = missing_for_condensation(lite)
        return result("not_checked", missing, detail) if missing
        return result("check", "u_value_not_positive") if lite.whole_door? && !lite.u_value.value_w_m2k.positive?

        against_required([glass(lite), *frame_sides(lite).values], required_frsi)
      end

      def missing_for_condensation(lite)
        return missing_u_value(lite.u_value) if lite.whole_door?
        return "glass_value_missing" unless glass(lite)

        blank = frame_sides(lite).select { |_side, surface| surface.nil? }.keys
        ["frame_value_missing", "Sides: #{blank.join(', ')}."] unless blank.empty?
      end

      # Every surface must reach the required factor, so one that fails decides, then one too close to call.
      def against_required(surfaces, required_frsi)
        verdicts = surfaces.map { |surface| verdict(surface, required_frsi) }
        return result("fail", "frsi_below_required") if verdicts.include?("fail")
        return result("check", "frsi_too_close") if verdicts.include?("check")

        result("pass")
      end

      def verdict(surface, required_frsi)
        close = (surface.frsi - required_frsi).abs <= ESTIMATE_BAND + BAND_NOISE
        return "check" if surface.estimated && close

        surface.frsi >= required_frsi ? "pass" : "fail"
      end

      # The glass as a Surface, or nil when its value is missing. Under a whole-door U-value the door's own U-value
      # stands for the glass and for the frame.
      def glass(lite)
        lite.whole_door? ? whole_door(lite) : estimate(lite.ug_w_m2k)
      end

      # The lowest of the lite's Frames, or nil while any of them has no value.
      def frame(lite)
        surfaces = frame_sides(lite).values
        surfaces.min_by(&:frsi) if surfaces.all?
      end

      # Each Frame by side, nil where it has neither its own factor nor a Uf. Its own factor wins over the estimate.
      def frame_sides(lite)
        return { "door" => whole_door(lite) } if lite.whole_door?

        lite.frames.transform_values do |values|
          entered = values.fetch("frsi")
          entered ? Surface.new(:frsi => entered, :estimated => false) : estimate(values.fetch("uf_w_m2k"))
        end
      end

      def whole_door(lite)
        estimate(lite.u_value.value_w_m2k) unless missing_u_value(lite.u_value)
      end

      def estimate(u_w_m2k)
        u_w_m2k && Surface.new(:frsi => Criteria.frsi(u_w_m2k), :estimated => true)
      end

      def result(value, condition = nil, detail = nil)
        Result.new(:value => value, :reason => condition && Codes.reason(condition, detail))
      end
      private_class_method :perimeter_heat?, :missing_for_comfort, :missing_u_value, :against_limits,
                           :missing_for_condensation, :against_required, :verdict, :frame_sides, :whole_door,
                           :estimate, :result
    end
  end
end
