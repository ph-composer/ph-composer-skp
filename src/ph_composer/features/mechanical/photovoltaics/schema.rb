# frozen_string_literal: true

module PhComposer
  module Mechanical
    PHOTOVOLTAIC_KIND = "#{FEATURE_ID}.photovoltaic"

    # The photovoltaic Array: a Model-owned definition of one array, the values honeybee-ph's PhPhotovoltaicDevice
    # carries. Its capacity is the nameplate rating in kW, its annual production the yearly total from PVWatts before
    # any utilization factor, and its utilization factor the share of that production credited. Each is blank until
    # typed: nothing comes from the Model, and a blank factor never stands for 100%. It is a definition only: which
    # Building Segment has it is stored on the Segment.
    module Photovoltaics
      KIND_ID = PHOTOVOLTAIC_KIND
      FIELDS = Fields.with_source_snapshot(Fields.common + [
        Fields.field("manufacturer", { "type" => %w[string null], "description" => "The maker; absent when unknown." }),
        Fields.field("model",
                     { "type" => %w[string null], "description" => "The maker's model; absent when unknown." }),
        Fields.field("capacity_kw", { "type" => %w[number null], "exclusiveMinimum" => 0, "x-unit" => "kW",
                                      "description" => "The array's nameplate capacity in kW; absent when not " \
                                                       "entered." }),
        Fields.field("annual_production_kwh", { "type" => %w[number null], "minimum" => 0, "x-unit" => "kWh/yr",
                                                "description" => "The yearly total it produces, before any " \
                                                                 "utilization factor; absent when not entered." }),
        Fields.field("utilization_factor", { "type" => %w[number null], "minimum" => 0, "maximum" => 1,
                                             "x-unit" => "fraction",
                                             "description" => "The share of its production credited, 0 to 1; " \
                                                              "absent when not entered." })
      ])
      SNAPSHOT_SCHEMA = Fields.source_snapshot_schema(FIELDS)

      KIND = Records::RecordKind.new(
        :id => KIND_ID, :label => "Array", :schema_version => 1, :id_prefix => "pva", :fields => FIELDS,
        :home => :version,
        :validate => ->(values) { Fields.problems(values) + Fields.source_problems(values["source"], SNAPSHOT_SCHEMA) }
      )

      module_function

      # A new Array has no values but its name: each is typed.
      def defaults(values)
        Fields.defaults(values)
      end

      # The values an Array still needs before it exports: a production above 0 and a factor. A production of 0
      # reaches METr as no number.
      def missing(values)
        production = values["annual_production_kwh"]
        found = production.nil? || production.zero? ? ["annual_production_kwh"] : []
        values["utilization_factor"].nil? ? found + ["utilization_factor"] : found
      end

      # The production credited, production times factor; nil while either is blank.
      def credited_kwh(values)
        production, factor = values.values_at("annual_production_kwh", "utilization_factor")
        production && factor && production * factor
      end

      # The name the Array exports under: its name with its capacity and maker, as Phius asks for the device's name
      # (2024 Certification Guidebook, 1.4.4.14): "Roof south (50 kW, Maker)". A name that already holds "kW" (or
      # "kWp") as a word or after a number is left as typed, and a blank capacity or maker adds nothing.
      def export_name(values)
        name = values.fetch("name")
        return name if name.match?(/(?<![a-z])kwp?(?![a-z])/i)

        capacity = values["capacity_kw"]
        parts = [capacity && "#{number(capacity)} kW", values["manufacturer"]&.strip].reject { |part| part.to_s.empty? }
        parts.empty? ? name : "#{name} (#{parts.join(', ')})"
      end

      # A number as a person types it: up to three decimal places, no trailing zeros.
      def number(value)
        format("%.3f", value).sub(/\.?0+\z/, "")
      end
    end
  end
end
