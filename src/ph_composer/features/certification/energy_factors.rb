# frozen_string_literal: true

module PhComposer
  module Certification
    # The source energy and CO2e factors one Building Segment exports: the certification program's, or the number
    # entered in its place. honeybee-ph holds them on the BldgSegment, so each Segment's Variant gets its own. Only the
    # fuels an Equipment Set's devices can use are here; PHX writes its own defaults for the rest. Pure: no SketchUp
    # constant.
    module EnergyFactors
      FUELS = { "electricity" => "grid electricity", "natural_gas" => "natural gas", "lpg" => "LPG" }.freeze
      # Site energy to source energy, in kWh/kWh, and site energy to CO2e, in g/kWh.
      SOURCE_ENERGY = "source_energy"
      CO2E = "co2e_g_kwh"
      KINDS = { SOURCE_ENERGY => "source energy factor", CO2E => "CO2e factor" }.freeze
      # The fields of the certification payload that hold an entered number, null while the program's applies, and
      # where the entered numbers come from, as free text or null.
      ENTERED = FUELS.keys.product(KINDS.keys).to_h { |fuel, kind| ["#{fuel}_#{kind}", [fuel, kind].freeze] }.freeze
      NOTE = "energy_factor_source"
      FIELDS = (ENTERED.keys + [NOTE]).freeze
      NOTE_LEFT_OUT = "The source note names a file location, so it stays in the Model."

      # What does not change between programs: every factor but the source energy of grid electricity, which is the
      # program's own (`Program::Facts#grid_electricity`). Phius publishes the CO2e factors in g/kBtu: 199.31, 73.28
      # and 79.14.
      COMMON = {
        "electricity" => { CO2E => 680.0 },
        "natural_gas" => { SOURCE_ENERGY => 1.1, CO2E => 250.0 },
        "lpg" => { SOURCE_ENERGY => 1.1, CO2E => 270.0 }
      }.each_value(&:freeze).freeze
      COMMON_SOURCE = "Phius CORE and Phius ZERO Final Modeling Protocol v1.1"
      COUNTRY = "United States"
      # The grid electricity factor of a program with none published that PH-Composer knows: the 1.8 PHX
      # defaulted to when this was chosen. PH-Composer writes it itself, so PHX's later 1.832 does not change exports.
      NOT_PUBLISHED = 1.8
      # How far an entered number may be from the published one and still be it: the published digits, and for CO2e
      # the rounding between g/kBtu and g/kWh.
      TOLERANCE = { SOURCE_ENERGY => 0.0005, CO2E => 0.5 }.freeze

      module_function

      # Every reason the payload's factor fields are not valid. Each may be left out, which reads null.
      def problems(payload)
        found = ENTERED.filter_map do |field, (_fuel, kind)|
          value = payload[field]
          next if value.nil? || (finite?(value) && (kind == CO2E ? value >= 0 : value.positive?))

          "#{field} must be a number #{kind == CO2E ? 'of 0 or more' : 'greater than 0'}, or null"
        end
        note = payload[NOTE]
        note.nil? || note.is_a?(String) ? found : found + ["#{NOTE} must be text, or null"]
      end

      def finite?(value)
        value.is_a?(Numeric) && value.real? && value.to_f.finite?
      end

      # One row per fuel for a Segment's `values` (Segment.values): the two factors it exports and whether each was
      # entered.
      def rows(values)
        FUELS.keys.map do |fuel|
          KINDS.keys.each_with_object({ "fuel" => fuel }) do |kind, row|
            entered = values.fetch("#{fuel}_#{kind}")
            row[kind] = (entered || published(values.fetch("program"), fuel, kind) || NOT_PUBLISHED).to_f
            row["#{kind}_entered"] = !entered.nil?
          end
        end
      end

      # What the program publishes for one factor: the one number every program shares, or its own for each country,
      # the United States first. Empty where PH-Composer knows none published.
      def offered(program, fuel, kind)
        common = COMMON.fetch(fuel)[kind]
        common ? [common] : Program::ALL.fetch(program).grid_electricity.values
      end

      # The number a Segment exports where none is entered, for a site in the United States, or nil.
      def published(program, fuel, kind)
        offered(program, fuel, kind).first
      end

      # The entered numbers that are not the program's, each as `[fuel, kind, value]`. A grid electricity factor the
      # program publishes for another country is the program's: a Model does not say which country its site is in.
      def mismatches(values)
        ENTERED.filter_map do |field, (fuel, kind)|
          value = values.fetch(field)
          [fuel, kind, value] if value && !program_value?(values.fetch("program"), fuel, kind, value)
        end
      end

      # Whether `value` is the program's, or the program has none published to compare it with.
      def program_value?(program, fuel, kind, value)
        numbers = offered(program, fuel, kind)
        numbers.empty? || numbers.any? { |number| (number - value).abs <= TOLERANCE.fetch(kind) }
      end

      # Whether the Segment exports grid electricity at PHX's default because its program has no published factor.
      def not_published?(values)
        values.fetch("electricity_source_energy").nil? &&
          published(values.fetch("program"), "electricity", SOURCE_ENERGY).nil?
      end

      # The source note as the export result may carry it: the export's artifact guard refuses any local path.
      def exported_note(values)
        note = values.fetch(NOTE)
        Diagnostics.absolute_path?(note.to_s.strip) ? NOTE_LEFT_OUT : note
      end

      # What the program publishes for one factor, in words.
      def published_words(program, fuel, kind)
        return "#{published(program, fuel, kind).round} g/kWh" if kind == CO2E
        return published(program, fuel, kind).to_s if COMMON.fetch(fuel)[kind]

        Program::ALL.fetch(program).grid_electricity.map { |country, value| "#{country} #{value}" }.join(", ")
      end
    end
  end
end
