# frozen_string_literal: true

module PhComposer
  module Mechanical
    module HotWater
      # A Hot Water System's fixture effectiveness: a choice of standard flow, low flow or a number the user enters,
      # absent until one is made. honeybee-ph carries it on the piping methods that read the drawn pipes, per unit (3)
      # and per floor (4), and on no other. PHX writes one setting per Building Segment, low flow where no method
      # carries one, so `used` works out which setting WUFI-Passive and METr get.
      module Fixtures
        USER_DEFINED = "user_defined"
        # The number PHX writes for each fixed choice, the ones WUFI-Passive saves for them.
        EFFECTIVENESS = { "standard_flow" => 1.0, "low_flow" => 0.95 }.freeze
        CHOICES = (EFFECTIVENESS.keys + [USER_DEFINED]).freeze
        # The piping calculation methods whose honeybee-ph object carries the setting.
        METHODS = [3, 4].freeze

        # What is written: a choice and, under user_defined, its number.
        Setting = Struct.new(:choice, :value) do
          def to_s
            return "user defined (#{value})" if choice == USER_DEFINED

            "#{choice.tr('_', ' ')} (#{EFFECTIVENESS.fetch(choice)})"
          end
        end
        # honeybee-ph's and PHX's default, which a System with no choice exports.
        DEFAULT = Setting.new("low_flow", nil).freeze

        module_function

        # A user-defined choice needs its number and no other takes one.
        def problems(values)
          own = values["fixture_effectiveness"] == USER_DEFINED
          held = !values["fixture_effectiveness_value"].nil?
          return ["User-defined fixtures need fixture_effectiveness_value."] if own && !held
          return ["Only user_defined fixtures take a fixture_effectiveness_value."] if held && !own

          []
        end

        # The setting a System (or an export result row) stores, or nil for none.
        def chosen(row)
          choice = row["fixture_effectiveness"]
          choice && Setting.new(choice, row["fixture_effectiveness_value"]&.to_f)
        end

        # A System's piping method as PHX compares it: its number and the setting it carries, nil where the method
        # takes none. Nil for a System with no method, which PHX ignores.
        def method_of(row)
          method = row["piping_calc_method"]
          method && [method, METHODS.include?(method) ? chosen(row) || DEFAULT : nil]
        end

        # The one setting WUFI-Passive and METr get for a Building Segment served by `rows`: what its Systems' method
        # carries, or PHX's default where none carries one or they differ.
        def used(rows)
          methods = rows.filter_map { |row| method_of(row) }.uniq
          (methods.one? && methods.first.last) || DEFAULT
        end
      end
    end
  end
end
