# frozen_string_literal: true

require_relative "../../../core/model_settings"

module PhComposer
  module Zones
    module Grade
      # The grade last used, saved in the Model so the next run starts from it: a height, or the root-to-entity
      # persistent-id paths of the surface the user selected. One setting serves every Building Version.
      module Settings
        DEFAULTS = { "kind" => nil, "height_m" => nil, "surface_paths" => [] }.freeze
        PATH = { "type" => "array", "items" => { "type" => "integer" }, "minItems" => 1 }.freeze
        VALUES = {
          "type" => "object", "additionalProperties" => false, "required" => DEFAULTS.keys,
          "properties" => {
            "kind" => { "type" => %w[string null], "enum" => [nil, "height", "surface"],
                        "description" => "Which grade was last used; null before the first split." },
            "height_m" => { "type" => %w[number null], "x-unit" => "m",
                            "description" => "The height on the SketchUp blue axis; only with height." },
            "surface_paths" => { "type" => "array", "items" => PATH,
                                 "description" => "The selected surface's root-to-entity persistent-id paths; " \
                                                  "only with surface." }
          }
        }.freeze

        module_function

        def read(model)
          DEFINITION.read(model)
        end

        # The setting a split saves for the grade it was given ({ height_m } or { surface }).
        def for_grade(grade)
          if grade.key?("height_m")
            { "kind" => "height", "height_m" => grade.fetch("height_m").to_f, "surface_paths" => [] }
          else
            { "kind" => "surface", "height_m" => nil, "surface_paths" => grade.fetch("surface") }
          end
        end

        def problems(values)
          case values.fetch("kind")
          when "height"
            return ["A height grade needs height_m and no surface."] unless values.fetch("height_m").is_a?(Numeric) &&
                                                                            values.fetch("surface_paths").empty?
          when "surface"
            return ["A surface grade needs surface paths and no height."] unless values.fetch("height_m").nil? &&
                                                                                 values.fetch("surface_paths").any?
          else
            return ["No grade has no height and no surface."] unless values == DEFAULTS
          end
          []
        end

        DEFINITION = ModelSettings.new(:dictionary => "ph_composer.zones_grade", :defaults => DEFAULTS,
                                       :schema => VALUES, :label => "Grade", :step_name => "update_zone_grade",
                                       :affected => [{ "kind" => "zone_grade", "id" => FEATURE_ID,
                                                       "change" => "updated" }]) do |values|
          problems(values)
        end
      end
    end
  end
end
