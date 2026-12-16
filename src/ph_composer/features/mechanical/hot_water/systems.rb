# frozen_string_literal: true

module PhComposer
  module Mechanical
    HOT_WATER_SYSTEM_KIND = "#{FEATURE_ID}.hot_water_system".freeze

    # Hot water is three flat catalogs: Systems, the Heaters and the Tanks that each name their System. A System is
    # the one hot water record a Room is given; its Heaters and Tanks reach the Room through it. Each kind is a
    # definition only and names nothing it is used by.
    module HotWater
      # The Hot Water System: what honeybee-ph's PhHotWaterSystem carries of its own. Its recirculation temperature
      # and hours are not stored: honeybee-ph works them out from the recirculation piping, and gives 60 C and 24 h
      # with none. The piping calculation method is stored and exported as honeybee-ph's piping method object.
      module Systems
        KIND_ID = HOT_WATER_SYSTEM_KIND
        ROUTE_ALLOWANCE_LIMIT = 250
        FIELDS = Fields.with_source_snapshot(Fields.common + [
          Fields.field("manufacturer", { "type" => %w[string null], "description" => "The maker; absent when " \
                                                                                     "unknown." }),
          Fields.field("model", { "type" => %w[string null], "description" => "The maker's model; absent when " \
                                                                              "unknown." }),
          # At least 1: honeybee-ph takes 0 as unset and counts the piping's fixtures instead.
          Fields.field("number_tap_points", { "type" => %w[integer null], "minimum" => 1,
                                              "description" => "How many hot water tap points the System feeds; " \
                                                               "absent to let the piping count them." }),
          Fields.field("fixture_route_allowances_m",
                       { "type" => %w[array null], "minItems" => 1, "maxItems" => ROUTE_ALLOWANCE_LIMIT,
                         "items" => Fields.number("m"),
                         "description" => "One preliminary length per fixture route, in metres. The export " \
                                          "report lists the count and total without creating pipes. Null clears " \
                                          "the allowances." }),
          Fields.field("piping_calc_method", { "type" => %w[integer null], "minimum" => 1, "maximum" => 4,
                                               "description" => "The piping calculation method, 1 to 4; absent " \
                                                                "for none." }),
          Fields.field("fixture_effectiveness",
                       { "type" => %w[string null], "enum" => Fixtures::CHOICES + [nil],
                         "description" => "The hot water fixtures: standard_flow (1.0), low_flow (0.95, EPA " \
                                          "WaterSense fixtures) or user_defined, with its number; absent for no " \
                                          "choice, which exports as low flow. It is exported with piping " \
                                          "calculation methods 3 and 4 only." }),
          Fields.field("fixture_effectiveness_value",
                       { "type" => %w[number null], "exclusiveMinimum" => 0, "maximum" => 1, "x-unit" => "fraction",
                         "description" => "The effectiveness of user_defined fixtures, above 0 and up to 1; " \
                                          "absent for any other choice." })
        ])
        SNAPSHOT_SCHEMA = Fields.source_snapshot_schema(FIELDS)

        KIND = Records::RecordKind.new(
          :id => KIND_ID, :label => "Hot Water System", :schema_version => 1, :id_prefix => "hws", :fields => FIELDS,
          :home => :version,
          :validate => lambda { |values|
            Fields.problems(values) + Fields.source_problems(values["source"], SNAPSHOT_SCHEMA) +
              Fixtures.problems(values)
          }
        )

        module_function

        # A new System's values: the shared defaults. Tap points, allowances, the calculation method and the fixtures
        # stay absent.
        def defaults(values)
          Fields.defaults(values)
        end
      end
    end
  end
end
