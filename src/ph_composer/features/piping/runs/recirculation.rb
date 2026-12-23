# frozen_string_literal: true

module PhComposer
  module Piping
    module Runs
      # The recirculation read per Hot Water System, worked out as honeybee-ph's `PhHotWaterSystem` works out
      # `recirc_temp` and `recirc_hours` (honeybee_phhvac/hot_water_system.py in the pinned wheel): the length-weighted
      # mean of every recirculation pipe's temperature and hours, whichever run it is in, with the hours to the nearest
      # hour, halves up. With no recirculation pipe, 60.0 and 24.
      #
      # The values equal what the export reloads to, to the last bit: a pipe's length is the square root of its three
      # squared differences added in order, as ladybug-geometry's Vector3D magnitude is, and `exact_sum` rounds once, as
      # Python's `math.fsum` does. The order of the runs and their pipes therefore changes nothing.
      module Recirculation
        DEFAULT_TEMPERATURE_C = 60.0
        DEFAULT_HOURS = 24
        # honeybee-ph drops float noise below this many decimals before it rounds the hours.
        NOISE_DECIMALS = 6

        module_function

        # `runs` are one System's recirculation runs, in any order.
        def call(runs)
          facts = runs.flat_map(&:facts)
          lengths = facts.map { |fact| segment_length(*fact.points_m) }
          total = exact_sum(lengths)
          result = { "recirculation_length_m" => total, "recirculation_temperature_c" => DEFAULT_TEMPERATURE_C,
                     "recirculation_hours" => DEFAULT_HOURS, "from_piping" => !runs.empty? }
          return result if total.zero?

          mean = ->(key) { exact_sum(facts.zip(lengths).map { |fact, each| fact.values.fetch(key) * each }) / total }
          result.merge("recirculation_temperature_c" => mean.call("water_temp_c"),
                       "recirculation_hours" => nearest_hour(mean.call("daily_period")))
        end

        # Python rounds the exact value of the Float, with a tie to the even digit; Float#round scales it first and can
        # land on the other side, so the exact Rational is rounded here.
        def nearest_hour(hours)
          (hours.to_r.round(NOISE_DECIMALS, :half => :even).to_f + 0.5).floor
        end

        def segment_length(start, finish)
          x, y, z = finish.zip(start).map { |end_value, start_value| end_value - start_value }
          Math.sqrt((x**2) + (y**2) + (z**2))
        end

        # The Float nearest the exact sum. Array#sum only compensates, so it can differ in the last bit. A Float is an
        # integer over a power of 2, so the exact sum is one too, and only its numerator's `to_f` rounds.
        def exact_sum(values)
          exact = values.sum(0r, &:to_r)
          Math.ldexp(exact.numerator.to_f, 1 - exact.denominator.bit_length)
        end
      end
    end
  end
end
