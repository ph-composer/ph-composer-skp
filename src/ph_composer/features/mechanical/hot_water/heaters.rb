# frozen_string_literal: true

module PhComposer
  module Mechanical
    HOT_WATER_HEATER_KIND = "#{FEATURE_ID}.hot_water_heater".freeze

    module HotWater
      # A Hot Water Heater: one of honeybee-ph's heater classes, chosen by `variant`, on the System it names. Its
      # variant picks which efficiency values it stores: an annual heat pump its total system performance ratio, a
      # monthly one its two COPs at two ambient temperatures, one inside the envelope its annual energy factor, and
      # an electric heater the EF or UEF it is rated at, if it has one (EfficiencyRating). An annual heater can hold a
      # draft with its ratio absent; the export checks this separately. The heat pumps' other values are required, and
      # a change of variant nulls the previous values.
      module Heaters
        KIND_ID = HOT_WATER_HEATER_KIND
        POSITIVE = { "type" => %w[number null], "exclusiveMinimum" => 0 }.freeze
        TEMPERATURE = { "type" => %w[number null], "x-unit" => "C" }.freeze
        # Each variant's efficiency values, in the order honeybee-ph's class declares them.
        VARIANT_FIELDS = {
          "electric" => EfficiencyRating::FIELDS,
          "heat_pump_annual" => %w[total_system_perf_ratio],
          "heat_pump_monthly" => %w[cop_1 ambient_temp_1_c cop_2 ambient_temp_2_c],
          "heat_pump_inside" => %w[annual_energy_factor]
        }.freeze
        VARIANTS = VARIANT_FIELDS.keys.freeze
        EFFICIENCY_FIELDS = VARIANT_FIELDS.values.flatten.freeze
        OPTIONAL_FIELDS = (EfficiencyRating::FIELDS + %w[total_system_perf_ratio]).freeze
        # honeybee-ph's own defaults for a monthly heat pump: COP 2.5 at 17 F and at 47 F.
        MONTHLY_DEFAULTS = { "cop_1" => 2.5, "ambient_temp_1_c" => -8.333, "cop_2" => 2.5,
                             "ambient_temp_2_c" => 8.333 }.freeze
        SYSTEM_REFERENCE = Records::Reference.new(:key => "hot_water_system_id", :target_kind => HOT_WATER_SYSTEM_KIND,
                                                  :cardinality => "one", :required => true)
        FIELDS = Fields.with_source_snapshot(Fields.common + [
          Fields.field("manufacturer", { "type" => %w[string null], "description" => "The maker; absent when " \
                                                                                     "unknown." }),
          Fields.field("model", { "type" => %w[string null], "description" => "The maker's model; absent when " \
                                                                              "unknown." }),
          SYSTEM_REFERENCE,
          Fields.field("variant", { "type" => "string", "enum" => VARIANTS,
                                    "description" => "The kind of heater, which picks its efficiency values: " \
                                                     "#{VARIANTS.join(', ')}." }, :required => true),
          Fields.field("percent_coverage", { "type" => "number", "minimum" => 0, "maximum" => 1, "x-unit" => "fraction",
                                             "description" => "The share of the System's hot water this heater " \
                                                              "makes, 0 to 1." }, :required => true),
          Fields.field("in_conditioned_space", { "type" => "boolean", "description" => "Whether the heater sits " \
                                                                                       "inside the thermal " \
                                                                                       "envelope." },
                       :required => true),
          Fields.field(EfficiencyRating::KIND, {
            "type" => %w[string null], "enum" => EfficiencyRating::KINDS.keys + [nil],
            "description" => "What an electric heater is rated by, with its number in efficiency_rating_value: ef, " \
                             "uef_tank (the UEF of a heater with a tank) or uef_tankless. Absent for none, which " \
                             "exports as electric resistance."
          }),
          Fields.field(EfficiencyRating::VALUE, {
            "type" => %w[number null], "exclusiveMinimum" => 0, "maximum" => 1,
            "description" => "An electric heater's EF or UEF as rated, above 0 and up to 1; a tank's UEF is " \
                             "converted to its EF at export. A heat pump has its own variants."
          }),
          Fields.field("total_system_perf_ratio", POSITIVE.merge("description" => "An annual heat pump's total " \
                                                                                  "system performance ratio, " \
                                                                                  "absent while unknown.")),
          Fields.field("cop_1", POSITIVE.merge("description" => "A monthly heat pump's COP at ambient_temp_1_c.")),
          Fields.field("ambient_temp_1_c", TEMPERATURE.merge("description" => "A monthly heat pump's first rating " \
                                                                              "temperature.")),
          Fields.field("cop_2", POSITIVE.merge("description" => "A monthly heat pump's COP at ambient_temp_2_c.")),
          Fields.field("ambient_temp_2_c", TEMPERATURE.merge("description" => "A monthly heat pump's second rating " \
                                                                              "temperature.")),
          Fields.field("annual_energy_factor", POSITIVE.merge("description" => "An inside heat pump's annual energy " \
                                                                               "factor."))
        ])
        SNAPSHOT_SCHEMA = Fields.source_snapshot_schema(FIELDS)
        DEFAULTS = { "variant" => "electric", "percent_coverage" => 1.0, "in_conditioned_space" => true }.freeze

        KIND = Records::RecordKind.new(
          :id => KIND_ID, :label => "Hot Water Heater", :schema_version => 1, :id_prefix => "hwh", :fields => FIELDS,
          :home => :version,
          :validate => lambda { |values|
            Fields.problems(values) + Fields.source_problems(values["source"], SNAPSHOT_SCHEMA) +
              Heaters.variant_problems(values)
          }
        )

        module_function

        # A new Heater's values over the defaults; a monthly heat pump takes honeybee-ph's COPs where none is given.
        def defaults(values)
          merged = DEFAULTS.merge(Fields.defaults(values))
          merged["variant"] == "heat_pump_monthly" ? MONTHLY_DEFAULTS.merge(merged) : merged
        end

        # The required values the heater lacks and the other variants' values it holds.
        def variant_problems(values)
          variant = values["variant"]
          return [] unless VARIANT_FIELDS.key?(variant)

          own = VARIANT_FIELDS.fetch(variant)
          missing = (own - OPTIONAL_FIELDS).reject { |key| values[key].is_a?(Numeric) }
          foreign = (EFFICIENCY_FIELDS - own).select { |key| values.key?(key) }
          found = missing.empty? ? [] : ["A #{variant} heater needs #{missing.join(', ')}."]
          found << "A #{variant} heater takes no #{foreign.join(', ')}." unless foreign.empty?
          variant == "electric" ? found + EfficiencyRating.problems(values) : found
        end

        def performance_problem(record)
          return unless record.fetch("variant") == "heat_pump_annual" && record["total_system_perf_ratio"].nil?

          "Enter the performance ratio for annual Hot Water Heater #{Records::Names.quoted(record.fetch('name'))}."
        end
      end
    end
  end
end
