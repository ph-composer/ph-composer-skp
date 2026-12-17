# frozen_string_literal: true

module PhComposer
  module Programs
    module Multifamily
      # A residential Building Segment's multifamily lighting and plug load settings, the structured extension
      # `ph_composer.programs.multifamily_loads` (context/CONTRACTS.md, "Multifamily loads"). Zones' Save writes it
      # like every settings section. A payload is whole; none reads as the defaults: Method Automatic, interior
      # fixtures from each Dwelling's Program, every exterior fixture high-efficacy, no garage lighting, no
      # elevators, no areas or other loads and nothing typed.
      module Settings
        NAMESPACE = "#{FEATURE_ID}.multifamily_loads"
        METHODS = %w[multifamily single_family].freeze
        RESULTS = %w[interior_lighting exterior_lighting garage_lighting plug_loads plug_loads_outside].freeze
        FRACTION = { "type" => "number", "minimum" => 0, "maximum" => 1, "x-unit" => "fraction" }.freeze
        NULLABLE_FRACTION = FRACTION.merge("type" => %w[number null]).freeze
        ENERGY = { "type" => "number", "minimum" => 0, "x-unit" => "kWh" }.freeze
        NULLABLE_ENERGY = ENERGY.merge("type" => %w[number null]).freeze
        TEXT = { "type" => %w[string null] }.freeze
        ELEVATORS = SchemaShapes.object({
          "stories_served" => { "type" => %w[integer null], "minimum" => 1,
                                "description" => "Stories the elevators serve; null reads the Segment's number of " \
                                                 "floors." },
          "annual_kwh" => NULLABLE_ENERGY.merge("description" => "kWh a year for all of them together; null for " \
                                                                 "the ENERGY STAR value.")
        }).freeze
        AREA = SchemaShapes.object({
          "type" => { "type" => "string", "enum" => CommonAreaTypes::AREA_TYPES },
          "name" => { "type" => "string" },
          "area_m2" => { "type" => "number", "exclusiveMinimum" => 0, "x-unit" => "m2" }
        }).freeze
        OTHER_LOAD = SchemaShapes.object({
          "name" => { "type" => "string" },
          "annual_kwh" => ENERGY,
          "in_conditioned_space" => { "type" => "boolean" },
          "source" => TEXT.merge("description" => "Where the number comes from.")
        }).freeze
        SCHEMA = SchemaShapes.object({
          "method" => { "type" => %w[string null], "enum" => METHODS + [nil],
                        "description" => "null for Automatic: Multifamily when the Segment's Dwellings hold more " \
                                         "than one unit." },
          "interior_high_efficacy" => NULLABLE_FRACTION.merge("description" => "The share of high-efficacy " \
                                                                               "interior fixtures for every " \
                                                                               "Dwelling; null follows each " \
                                                                               "Dwelling's Programs."),
          "exterior_high_efficacy" => FRACTION,
          "garage_lighting" => { "type" => "boolean", "description" => "Whether garage lighting by dwelling unit " \
                                                                       "is included." },
          "garage_high_efficacy" => FRACTION,
          "elevators" => SchemaShapes.described(ELEVATORS.merge("type" => %w[object null]), "null for none."),
          "areas" => SchemaShapes.list(AREA, :description => "Elevator cabs and outdoor areas with no Space."),
          "other_loads" => SchemaShapes.list(OTHER_LOAD, :description => "Loads typed as kWh a year, such as a " \
                                                                         "pool pump."),
          "typed_kwh" => SchemaShapes.object(RESULTS.to_h do |key|
            [key, NULLABLE_ENERGY.merge("description" => "Typed over the calculation; null follows it.")]
          end),
          "typed_source" => TEXT.merge("description" => "Where the typed results come from."),
          "workbook_version" => TEXT.merge("description" => "The Phius workbook version submitted.")
        }).freeze
        DEFAULTS = {
          "method" => nil, "interior_high_efficacy" => nil, "exterior_high_efficacy" => 1.0,
          "garage_lighting" => false, "garage_high_efficacy" => 1.0, "elevators" => nil, "areas" => [],
          "other_loads" => [], "typed_kwh" => RESULTS.to_h { |key| [key, nil] }, "typed_source" => nil,
          "workbook_version" => nil
        }.freeze
        EXTENSION = Records::Extension.new(:namespace => NAMESPACE, :schema_version => 1,
                                           :export_relevance => "required",
                                           :validate => ->(payload) { JsonSchema.validate(payload, SCHEMA) })

        module_function

        # A Segment's settings: its understood payload, else the defaults.
        def values(extension_data, catalog)
          Occupancy.payload(extension_data, NAMESPACE, catalog) || DeepCopy.call(DEFAULTS)
        end
      end
    end
  end
end
