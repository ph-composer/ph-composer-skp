# frozen_string_literal: true

module PhComposer
  module Programs
    module Multifamily
      # What multifamily lighting and plug loads register: the Segment and Space extensions, the read of one Segment's
      # loads, the list of every Space's common-area type and the action that sets it on many Spaces in one step
      # (context/CONTRACTS.md, "Multifamily loads"). Segment settings are written by Zones' save_segment_settings.
      module Declarations
        PREFIX = "#{FEATURE_ID}.multifamily_loads"
        COMMON = "#{FEATURE_ID}.common_areas"
        REFUSES = (OccupancyState::REFUSES + %w[target.not_found]).freeze
        ASSIGN_REFUSES = (Spaces::ExtensionStaging::REFUSES + OccupancyState::REFUSES).uniq.freeze
        TEXT = { "type" => "string" }.freeze
        NULLABLE_TEXT = { "type" => %w[string null] }.freeze
        KWH = { "type" => %w[number null], "x-unit" => "kWh" }.freeze
        SPACE_REFERENCE = PhComposer::Spaces::SPACE_REFERENCE
        PART = SchemaShapes.object({
          "part" => { "type" => "string", "enum" => Loads::PARTS.values.flatten.uniq },
          "kwh" => KWH.merge("description" => "Unrounded; null while it cannot be worked out.")
        })
        RESULT = SchemaShapes.object({
          "kwh" => { "type" => %w[integer null], "x-unit" => "kWh",
                     "description" => "What exports, whole kWh a year: the typed number, else the calculation; " \
                                      "null while neither is known." },
          "calculated_kwh" => KWH.merge("description" => "The calculation, unrounded; null with missing."),
          "typed_kwh" => KWH,
          "source" => { "type" => %w[string null], "enum" => ["typed", "calculated", nil] },
          "parts" => SchemaShapes.list(PART),
          "missing" => SchemaShapes.list(TEXT, :description => "Why the calculation cannot be worked out.")
        })
        DWELLING = SchemaShapes.object({
          "name" => TEXT, "units" => { "type" => "integer" },
          "bedrooms" => { "type" => %w[number null], "description" => "Over all its units; null for none." },
          "icfa_m2" => { "type" => "number", "x-unit" => "m2", "description" => "Over all its units." },
          "high_efficacy" => { "type" => %w[number null], "x-unit" => "fraction",
                               "description" => "Its Programs' share of high-efficacy interior fixtures, " \
                                                "weighted by iCFA." }
        })
        CELL = { "type" => %w[string number null] }.freeze
        WORKBOOK = SchemaShapes.object({
          "tabs" => SchemaShapes.list(SchemaShapes.object({ "tab" => TEXT,
                                                            "lines" => SchemaShapes.list(SchemaShapes.list(CELL)) })),
          "results" => SchemaShapes.list(SchemaShapes.object({
            "result" => TEXT, "label" => TEXT, "kwh" => { "type" => %w[integer null] },
            "source" => { "type" => %w[string null] }
          })),
          "differences" => SchemaShapes.list(TEXT),
          "text" => SchemaShapes.described(TEXT, "Every line, tab-separated, ready to paste.")
        }, :description => "The values to type into the Phius workbook, in its tabs and order, areas in ft².")
        GET_RESULT = SchemaShapes.object({
          "id" => TEXT, "name" => TEXT, "category" => TEXT,
          "settings" => SchemaShapes.described(Settings::SCHEMA, "The stored settings when understood, else the " \
                                                                 "defaults."),
          "stored" => { "type" => "boolean" }, "extension_status" => NULLABLE_TEXT,
          "applies" => { "type" => "boolean", "description" => "Whether the Segment is residential." },
          "method" => { "type" => %w[string null], "enum" => Settings::METHODS + [nil],
                        "description" => "The method that applies." },
          "method_reason" => TEXT,
          "automatic_method" => { "type" => %w[string null], "enum" => Settings::METHODS + [nil],
                                  "description" => "The method Automatic gives its units; null if not residential." },
          "units" => { "type" => "integer", "description" => "Its Dwellings' units." },
          "dwellings" => SchemaShapes.list(DWELLING),
          "results" => SchemaShapes.described(
            SchemaShapes.object(Settings::RESULTS.to_h { |key| [key, RESULT] }).merge("type" => %w[object null]),
            "The five loads on the Multifamily method; null on any other."
          ),
          "interior_high_efficacy" => { "type" => %w[number null], "x-unit" => "fraction",
                                        "description" => "The one share the workbook takes for every unit." },
          "elevator_kwh" => KWH.merge("description" => "The elevators' energy, typed or ENERGY STAR's."),
          "workbook" => SchemaShapes.described(WORKBOOK.merge("type" => %w[object null]), "Null off Multifamily.")
        }, :optional => %w[interior_high_efficacy elevator_kwh])
        ZONE_PATH = SchemaShapes.list({ "type" => "integer" }, :description => "The Zone occurrence.")
        DEFAULT_FIELDS = %w[hours_per_day days_per_year lighting_w_m2 plug_loads_kwh_m2].to_h do |key|
          [key, { "type" => %w[number null] }]
        end.freeze
        SPACE_ROW = SchemaShapes.object({
          "space_id" => TEXT, "reference" => SPACE_REFERENCE, "number" => NULLABLE_TEXT, "name" => NULLABLE_TEXT,
          "zone_id" => TEXT, "zone_path" => ZONE_PATH,
          "zone_name" => NULLABLE_TEXT, "building_segment_id" => TEXT,
          "method" => { "type" => %w[string null], "description" => "Its Segment's method; null if not residential." },
          "in_dwelling" => { "type" => "boolean", "description" => "Its Zone is in a Dwelling, which a common " \
                                                                   "area never counts in." },
          "icfa_m2" => { "type" => %w[number null], "x-unit" => "m2" },
          "values" => CommonAreas::SCHEMA,
          "defaults" => SchemaShapes.object(DEFAULT_FIELDS,
                                            :description => "What each blank value follows: N-7's row and 365 days; " \
                                                            "null where nothing."),
          "stored" => { "type" => "boolean" }, "extension_status" => NULLABLE_TEXT,
          "counted" => { "type" => "boolean", "description" => "It has a type, its Zone is in no Dwelling and its " \
                                                               "Segment is on Multifamily." },
          "lighting_kwh" => KWH, "plug_loads_kwh" => KWH, "missing" => SchemaShapes.list(TEXT)
        })
        SUMS = {
          "icfa_m2" => { "type" => "number", "x-unit" => "m2" },
          "lighting_kwh" => KWH.merge("description" => "Its counted Spaces' lighting; null while one lacks a value."),
          "plug_loads_kwh" => { "type" => "number", "x-unit" => "kWh" }, "missing" => SchemaShapes.list(TEXT)
        }.freeze
        STATUS = { "type" => "string", "enum" => Reads::STATUSES,
                   "description" => "Whether its Spaces count, and why not." }.freeze
        ZONE_SUMS = SchemaShapes.object(
          SUMS.merge("zone_id" => TEXT, "zone_path" => ZONE_PATH, "building_segment_id" => TEXT, "status" => STATUS),
          :description => "A Zone occurrence: its Spaces' iCFA and counted loads."
        )
        SEGMENT_SUMS = SchemaShapes.object(
          SUMS.merge("id" => TEXT, "method" => { "type" => %w[string null], "enum" => Settings::METHODS + [nil] }),
          :description => "A Segment on Multifamily: the Spaces of its Zones in no Dwelling; zeros on any other method."
        )
        ASSIGN_PARAMS = SchemaShapes.object({
          "spaces" => SchemaShapes.list(SPACE_REFERENCE, :description => "Each Space, as a list returns its " \
                                                                         "reference.")
                                  .merge("minItems" => 1),
          "values" => SchemaShapes.object(CommonAreas::FIELDS,
                                          :optional => CommonAreas::FIELDS.keys,
                                          :description => "The values to write over each Space's; a type of " \
                                                          "null clears them all.")
        })
        EXAMPLE_SPACE = { "space_id" => "spc_Ab12Cd34Ef56", "entity_path" => [1201, 1300] }.freeze

        module_function

        def install(feature)
          feature.extension(Settings::EXTENSION)
          feature.extension(CommonAreas::EXTENSION)
          feature.query("#{PREFIX}.get",
                        :description => "One Building Segment's multifamily lighting and plug load settings, the " \
                                        "method that applies, and on Multifamily its five loads with their parts and " \
                                        "what is missing, and the values to type into the Phius workbook.",
                        :refuses => REFUSES, :params => SchemaShapes.object({ "id" => SEGMENT_ID }),
                        :result => GET_RESULT, :examples => [{ "id" => "bsg_Ab12Cd34Ef56" }]) do |request|
            Reads.get(request, request.params.fetch("id"))
          end
          feature.query("#{COMMON}.list", :response => { "bounded" => false, "prefer" => "ph_composer.spaces.list" },
                                          :description => "Every Space in a Zone of a Building Segment, with its " \
                                                          "common-area type and values, whether it counts, and its " \
                                                          "lighting and plug loads.",
                                          :refuses => OccupancyState::REFUSES, :params => SchemaShapes.object({}),
                                          :result => SchemaShapes.object({
                                            "spaces" => SchemaShapes.list(SPACE_ROW),
                                            "zones" => SchemaShapes.list(ZONE_SUMS),
                                            "building_segments" => SchemaShapes.list(SEGMENT_SUMS)
                                          }),
                                          :examples => [{}]) do |request|
            Reads.list(request)
          end
          # The Common areas view of the Zones table reads it; Spaces' own section reads ph_composer.spaces.all in the
          # same refresh, so the two share that read.
          feature.snapshot_section(COMMON, :query => "#{COMMON}.list", :dependencies => [:model])
          feature.action("#{COMMON}.assign",
                         :description => "Set the common-area type and values of Spaces, in one Undo step. A type " \
                                         "of null clears every value.",
                         :refuses => ASSIGN_REFUSES, :params => ASSIGN_PARAMS,
                         :result => SchemaShapes.object({ "space_ids" => SchemaShapes.list(TEXT),
                                                          "changed_space_ids" => SchemaShapes.list(TEXT) }),
                         :undo_name => "Assign Common Area", :participants => [CommonAreas::STAGE],
                         :side_effects => "Writes each Space's common-area payload.",
                         :examples => [{ "spaces" => [EXAMPLE_SPACE],
                                         "values" => { "type" => "indoor_corridor",
                                                       "occupancy_sensor" => true } }]) do |request, _proposal|
            params = request.params
            CommonAreas.assign(request, :spaces => params.fetch("spaces"), :values => params.fetch("values"))
          end
        end
      end
    end
  end
end
