# frozen_string_literal: true

module PhComposer
  module Programs
    module Multifamily
      # A Space's common-area type and its values, the structured extension `ph_composer.programs.common_area` on
      # Space records (context/CONTRACTS.md, "Multifamily loads"), and `common_areas.assign`, which writes it on many
      # Spaces in one Undo step through Spaces' participant. A blank value follows N-7 and 365 days a year; Other
      # follows nothing. No payload, and a payload whose type is null, read as no type.
      module CommonAreas
        NAMESPACE = "#{FEATURE_ID}.common_area"
        STAGE = Spaces::ExtensionStaging::NAME
        NULLABLE = lambda do |schema, description|
          schema.merge("type" => [schema.fetch("type"), "null"], "description" => description)
        end
        FIELDS = {
          "type" => { "type" => %w[string null], "enum" => CommonAreaTypes::SPACE_TYPES + [nil],
                      "description" => "The N-7 room type, other, or null for none." },
          "occupancy_sensor" => { "type" => "boolean",
                                  "description" => "Occupancy sensors are documented: 10% less lighting power." },
          "hours_per_day" => NULLABLE.call({ "type" => "number", "minimum" => 0, "maximum" => 24 },
                                           "Lighting hours a day; null follows N-7."),
          "days_per_year" => NULLABLE.call({ "type" => "number", "minimum" => 0, "maximum" => 366 },
                                           "Days a year; null is 365."),
          "lighting_w_m2" => NULLABLE.call({ "type" => "number", "minimum" => 0, "x-unit" => "W/m2" },
                                           "Lighting power density; null follows N-7."),
          "plug_loads_kwh_m2" => NULLABLE.call({ "type" => "number", "minimum" => 0, "x-unit" => "kWh/m2" },
                                               "Plug loads a year per m²; null follows N-7, 0 where it has none.")
        }.freeze
        SCHEMA = SchemaShapes.object(FIELDS).freeze
        DEFAULTS = { "type" => nil, "occupancy_sensor" => false, "hours_per_day" => nil, "days_per_year" => nil,
                     "lighting_w_m2" => nil, "plug_loads_kwh_m2" => nil }.freeze
        EXTENSION = Records::Extension.new(:namespace => NAMESPACE, :schema_version => 1,
                                           :export_relevance => "required",
                                           :validate => ->(payload) { JsonSchema.validate(payload, SCHEMA) })

        module_function

        # A Space's values: its understood payload, else the defaults.
        def values_of(extension_data, catalog)
          Occupancy.payload(extension_data, NAMESPACE, catalog) || DeepCopy.call(DEFAULTS)
        end

        # Writes `values` on each Space, over what it holds: a type of null clears every value to its default.
        def assign(request, spaces:, values:)
          problems = JsonSchema.validate(values, SchemaShapes.object(FIELDS, :optional => FIELDS.keys))
          unless problems.empty?
            raise CodedError.new("params.invalid", "The common-area values are not valid: #{problems.first}.",
                                 "findings" => problems)
          end

          catalog = request.registry.catalog
          stored = request.query(Reads::SPACES).fetch("spaces").to_h do |row|
            [row.fetch("id"), values_of(row.fetch("extension_data", {}), catalog)]
          end
          targets = spaces.map do |reference|
            current = stored.fetch(reference.fetch("space_id"), DeepCopy.call(DEFAULTS))
            payload = values.key?("type") && values["type"].nil? ? DeepCopy.call(DEFAULTS) : current.merge(values)
            { "reference" => reference, "payload" => payload }
          end
          changed = request.participate(STAGE, "namespace" => NAMESPACE, "spaces" => targets).fetch("space_ids")
          { "space_ids" => spaces.map { |reference| reference.fetch("space_id") }, "changed_space_ids" => changed }
        end
      end
    end
  end
end
