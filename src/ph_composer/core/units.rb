# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  INCH_TO_M = 0.0254 #: Float
  SQUARE_INCH_TO_M2 = 0.00064516 #: Float
  COORDINATE_DECIMALS = 6 #: Integer

  # Display conversions for human-readable reports. html/units.js is the panel's counterpart;
  # tests/support/units_vectors.json keeps the two in step.
  module Units
    # The value from which a formatted number is grouped, unless a caller names another.
    GROUP_FROM = 10_000 #: Integer
    METRES_PER_FOOT = 0.3048 #: Float
    JOULES_PER_BTU = 1055.05585262 #: Float
    F_PER_K = 1.8 #: Float
    FT2_PER_M2 = 1.0 / (METRES_PER_FOOT**2) #: Float
    FT3_PER_M3 = FT2_PER_M2 / METRES_PER_FOOT #: Float
    BTU_H_PER_W = 3600.0 / JOULES_PER_BTU #: Float
    U_FACTOR = BTU_H_PER_W / FT2_PER_M2 / F_PER_K #: Float
    METRES_PER_MILE = 1609.344 #: Float
    LITRES_PER_GALLON = 3.785411784 #: Float
    LENGTH_METRES = {
      "mm" => 0.001, "m" => 1.0, "in" => INCH_TO_M, "ft" => METRES_PER_FOOT
    }.freeze #: Hash[String, Float]
    CONDUCTIVITY = {
      :si_label => "W/(m K)", :ip_label => "Btu/(h ft °F)", :si_precision => 3, :ip_precision => 3,
      :factor => BTU_H_PER_W * METRES_PER_FOOT / F_PER_K
    }.freeze #: Hash[Symbol, untyped]

    # Lengths convert through LENGTH_METRES, their labels naming the unit; other quantities scale by factor,
    # and a temperature adds its offset after scaling.
    DEFINITIONS = {
      "length" => {
        :length => true, :canonical => "m", :si_label => "m", :ip_label => "ft", :si_precision => 2,
        :ip_precision => 2
      },
      "length_mm" => {
        :length => true, :canonical => "mm", :si_label => "mm", :ip_label => "in", :si_precision => 1,
        :ip_precision => 2
      },
      "area" => {
        :si_label => "m²", :ip_label => "ft²", :si_precision => 2, :ip_precision => 2, :factor => FT2_PER_M2
      },
      "volume" => {
        :si_label => "m³", :ip_label => "ft³", :si_precision => 2, :ip_precision => 2, :factor => FT3_PER_M3
      },
      "u_value" => {
        :si_label => "W/(m² K)", :ip_label => "Btu/(h ft² °F)", :si_precision => 3, :ip_precision => 4,
        :factor => U_FACTOR
      },
      "thermal_resistance" => {
        :si_label => "m² K/W", :ip_label => "h ft² °F/Btu", :si_precision => 2, :ip_precision => 2,
        :factor => 1.0 / U_FACTOR
      },
      "conductivity" => CONDUCTIVITY,
      "linear_psi" => CONDUCTIVITY,
      "heat_loss_rate" => {
        :si_label => "W/K", :ip_label => "Btu/(h °F)", :si_precision => 3, :ip_precision => 3,
        :factor => BTU_H_PER_W / F_PER_K
      },
      "airflow" => {
        :si_label => "m³/h", :ip_label => "cfm", :si_precision => 1, :ip_precision => 1,
        :factor => FT3_PER_M3 / 60
      },
      "temperature" => {
        :si_label => "°C", :ip_label => "°F", :si_precision => 1, :ip_precision => 1, :factor => F_PER_K,
        :offset => 32.0
      },
      "temperature_difference" => {
        :si_label => "K", :ip_label => "°F", :si_precision => 1, :ip_precision => 1, :factor => F_PER_K
      },
      "irradiation" => {
        :si_label => "kWh/m²", :ip_label => "kBtu/ft²", :si_precision => 1, :ip_precision => 2,
        :factor => BTU_H_PER_W / FT2_PER_M2 # kWh to kBtu is Wh to Btu
      },
      "irradiance" => {
        :si_label => "W/m²", :ip_label => "Btu/(h ft²)", :si_precision => 1, :ip_precision => 1,
        :factor => BTU_H_PER_W / FT2_PER_M2
      },
      "wind_speed" => {
        :si_label => "m/s", :ip_label => "mph", :si_precision => 1, :ip_precision => 1,
        :factor => 3600 / METRES_PER_MILE
      },
      "distance" => {
        :si_label => "km", :ip_label => "mi", :si_precision => 1, :ip_precision => 1,
        :factor => 1000 / METRES_PER_MILE
      },
      # Program loads. The airflows' canonical unit is m³/h, as `airflow`'s; a Program stores honeybee's
      # m³/s, which the panel scales by 3600 before display.
      "power" => {
        :si_label => "W", :ip_label => "Btu/h", :si_precision => 0, :ip_precision => 0, :factor => BTU_H_PER_W
      },
      "power_per_area" => {
        :si_label => "W/m²", :ip_label => "W/ft²", :si_precision => 2, :ip_precision => 2, :factor => 1.0 / FT2_PER_M2
      },
      "people_per_area" => {
        :si_label => "people/m²", :ip_label => "people/ft²", :si_precision => 3, :ip_precision => 4,
        :factor => 1.0 / FT2_PER_M2
      },
      "airflow_per_person" => {
        :si_label => "m³/h per person", :ip_label => "cfm per person", :si_precision => 1, :ip_precision => 1,
        :factor => FT3_PER_M3 / 60
      },
      "airflow_per_area" => {
        :si_label => "m³/h per m²", :ip_label => "cfm/ft²", :si_precision => 2, :ip_precision => 3,
        :factor => FT3_PER_M3 / 60 / FT2_PER_M2
      },
      # A Ventilator's electric efficiency: watt-hours per cubic metre moved, or watts per cfm, which is the same
      # power over a flow in cfm, so the factor is airflow's inverse.
      "electric_efficiency" => {
        :si_label => "Wh/m³", :ip_label => "W/cfm", :si_precision => 2, :ip_precision => 2,
        :factor => 60 / FT3_PER_M3
      },
      # A Hot Water Tank's capacity: litres, or US gallons of 231 in³ each.
      "volume_l" => {
        :si_label => "L", :ip_label => "gal", :si_precision => 1, :ip_precision => 1, :factor => 1 / LITRES_PER_GALLON
      },
      # A fuel's CO2e per unit of site energy: grams per kilowatt-hour, or per thousand Btu, as WUFI-Passive shows it.
      "co2e_factor" => {
        :si_label => "g/kWh", :ip_label => "g/kBtu", :si_precision => 1, :ip_precision => 1, :factor => 1 / BTU_H_PER_W
      },
      # A pump's electrical input and the thousands of hours it runs a year, the same in both systems.
      "electric_power" => { :si_label => "W", :ip_label => "W", :si_precision => 1, :ip_precision => 1,
                            :factor => 1.0 },
      "kilohours" => { :si_label => "kh/yr", :ip_label => "kh/yr", :si_precision => 2, :ip_precision => 2,
                       :factor => 1.0 },
      # A fan's runtime in minutes a year, the same in both systems, as honeybee-ph and WUFI-Passive take it.
      "annual_minutes" => { :si_label => "min/yr", :ip_label => "min/yr", :si_precision => 1, :ip_precision => 1,
                            :factor => 1.0 },
      # A recirculation pipe's hours a day, the same in both systems, as honeybee-ph's daily_period takes it.
      "hours_per_day" => { :si_label => "h/day", :ip_label => "h/day", :si_precision => 1, :ip_precision => 1,
                           :factor => 1.0 },
      # A Phius performance limit: an annual demand per floor area, a peak load per floor area, and a residential
      # source energy limit per person, which Phius gives in kWh in both systems. kWh to kBtu is Wh to Btu.
      "energy_per_area" => {
        :si_label => "kWh/(m² yr)", :ip_label => "kBtu/(ft² yr)", :si_precision => 1, :ip_precision => 2,
        :factor => BTU_H_PER_W / FT2_PER_M2
      },
      "load_per_area" => {
        :si_label => "W/m²", :ip_label => "Btu/(h ft²)", :si_precision => 1, :ip_precision => 2,
        :factor => BTU_H_PER_W / FT2_PER_M2
      },
      "energy_per_person" => { :si_label => "kWh/(person yr)", :ip_label => "kWh/(person yr)", :si_precision => 0,
                               :ip_precision => 0, :factor => 1.0 },
      # A common area's plug loads a year per floor area, as Phius's N-7 table gives them in kWh/ft².
      "electricity_per_area" => {
        :si_label => "kWh/m²", :ip_label => "kWh/ft²", :si_precision => 1, :ip_precision => 2,
        :factor => 1.0 / FT2_PER_M2
      },
      # A multifamily load in kWh a year, the same in both systems, as Phius asks for it.
      "annual_energy" => { :si_label => "kWh/yr", :ip_label => "kWh/yr", :si_precision => 0, :ip_precision => 0,
                           :factor => 1.0 }
    }.freeze #: Hash[String, Hash[Symbol, untyped]]

    module_function

    # `unit` names a length field's canonical unit when it differs from the quantity's (a width stored in metres).
    #
    # @rbs (Numeric | String value, quantity: String | Symbol, system: String | Symbol, ?unit: String?) -> Float
    def to_display(value, quantity:, system:, unit: nil)
      definition = fetch_definition(quantity)
      number = Float(value) || 0.0
      return scaled(number, definition, system) unless definition[:length]

      canonical = definition.fetch(:canonical) #: String
      metres = number * LENGTH_METRES.fetch(unit || canonical)
      metres / LENGTH_METRES.fetch(label(:quantity => quantity, :system => system))
    end

    # The inverse of to_display: a number read in the display unit, back in the canonical one. Refuses what
    # Float refuses, so a caller reading typed text handles ArgumentError and TypeError.
    #
    # @rbs (Numeric | String value, quantity: String | Symbol, system: String | Symbol, ?unit: String?) -> Float
    def from_display(value, quantity:, system:, unit: nil)
      definition = fetch_definition(quantity)
      number = Float(value) || 0.0
      return unscaled(number, definition, system) unless definition[:length]

      canonical = definition.fetch(:canonical) #: String
      metres = number * LENGTH_METRES.fetch(label(:quantity => quantity, :system => system))
      metres / LENGTH_METRES.fetch(unit || canonical)
    end

    # @rbs (quantity: String | Symbol, system: String | Symbol) -> String
    def label(quantity:, system:)
      fetch_definition(quantity).fetch(ip?(system) ? :ip_label : :si_label) #: String
    end

    # @rbs (quantity: String | Symbol, system: String | Symbol) -> Integer
    def precision(quantity:, system:)
      fetch_definition(quantity).fetch(ip?(system) ? :ip_precision : :si_precision) #: Integer
    end

    # @rbs (Numeric | String value, quantity: String | Symbol, system: String | Symbol,
    #       ?unit: String?, ?precision: Integer?, ?show_unit: bool, ?group_from: Integer?) -> String
    def format(value, quantity:, system:, unit: nil, precision: nil, show_unit: true, group_from: GROUP_FROM)
      number = to_display(value, :quantity => quantity, :system => system, :unit => unit)
      digits = precision.nil? ? self.precision(:quantity => quantity, :system => system) : Integer(precision)
      text = format_number(number, digits, :group_from => group_from)
      show_unit ? "#{text} #{label(:quantity => quantity, :system => system)}" : text
    end

    # Fixed places with trailing zeros dropped; values of `group_from` or more are grouped, and nil never groups.
    #
    # @rbs (Numeric value, Integer precision, ?group_from: Integer?) -> String
    def format_number(value, precision, group_from: GROUP_FROM)
      rounded = Kernel.format("%.#{precision}f", value).sub(/\.0+\z/, "").sub(/(\.\d*?)0+\z/, "\\1")
      integer, fraction = rounded.split(".", 2)
      integer ||= "0"
      sign = integer.start_with?("-") ? "-" : ""
      digits = integer.delete_prefix("-")
      digits = digits.reverse.scan(/.{1,3}/).join(",").reverse if group_from && digits.to_i >= group_from
      sign + digits + (fraction ? ".#{fraction}" : "")
    end

    # @rbs (String | Symbol system) -> bool
    def ip?(system)
      system.to_s.upcase == "IP"
    end
    private_class_method :ip?

    # @rbs (Float number, Hash[Symbol, untyped] definition, String | Symbol system) -> Float
    def scaled(number, definition, system)
      return number unless ip?(system)

      factor = definition.fetch(:factor) #: Float
      offset = definition.fetch(:offset, 0.0) #: Float
      (number * factor) + offset
    end
    private_class_method :scaled

    # @rbs (Float number, Hash[Symbol, untyped] definition, String | Symbol system) -> Float
    def unscaled(number, definition, system)
      return number unless ip?(system)

      factor = definition.fetch(:factor) #: Float
      offset = definition.fetch(:offset, 0.0) #: Float
      (number - offset) / factor
    end
    private_class_method :unscaled

    # @rbs (String | Symbol quantity) -> Hash[Symbol, untyped]
    def fetch_definition(quantity)
      DEFINITIONS.fetch(quantity.to_s) { raise ArgumentError, "Unknown quantity: #{quantity}" }
    end
    private_class_method :fetch_definition
  end
end
