# frozen_string_literal: true

module PhComposer
  module Mechanical
    module HotWater
      # The efficiency an electric Hot Water Heater is rated at, absent until it is entered: an EF, or a UEF on a tank
      # or a tankless heater, with its number. Phius enters a heater with one by its performance ratio, 1 over its EF
      # (Phius Certification Guidebook v25.1.0, section 1.4.4.14): a tankless heater's UEF stands for its EF, and an
      # electric tank's is converted to one first. Pure.
      module EfficiencyRating
        KIND = "efficiency_rating"
        VALUE = "efficiency_rating_value"
        FIELDS = [KIND, VALUE].freeze
        UEF_TANK = "uef_tank"
        # Each kind with how the export report names a number of it.
        KINDS = { "ef" => "EF %s", UEF_TANK => "UEF %s, tank", "uef_tankless" => "UEF %s, tankless" }.freeze
        # The most the Guidebook lets a tank's converted EF be (its footnote 37: the lesser of the two).
        TANK_EF_LIMIT = 0.96

        # What a rated heater exports.
        Result = Struct.new(:energy_factor, :performance_ratio, keyword_init: true)

        module_function

        # A kind and its number go together, and the EF they give has to be above 0 and have a finite inverse.
        def problems(values)
          kind, value = values.values_at(*FIELDS)
          return [] if kind.nil? && value.nil?
          return ["An #{KIND} and its #{VALUE} go together."] if kind.nil? || value.nil?

          factor = energy_factor(values)
          if factor <= 0
            return ["A tank with a UEF of #{value} converts to an EF of 0 or less. Check the UEF, or enter the EF."]
          end

          (1.0 / factor).finite? ? [] : ["An EF or UEF of #{value} is too small to export."]
        end

        def energy_factor(values)
          value = values.fetch(VALUE).to_f
          values.fetch(KIND) == UEF_TANK ? [(2.4029 * value) - 1.2844, TANK_EF_LIMIT].min : value
        end

        # The EF and the performance ratio a heater exports, or nil for one with no rating.
        def result(values)
          return if values[KIND].nil?

          factor = energy_factor(values)
          Result.new(:energy_factor => factor, :performance_ratio => 1.0 / factor)
        end
      end
    end
  end
end
