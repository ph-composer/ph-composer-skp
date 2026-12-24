# frozen_string_literal: true

module PhComposer
  module WindowComfort
    # What a user entered for the lites of one placed Window: an extension on the Window Unit, by the id of the Type's
    # element. It is written with `ph_composer.windows.units.update_metadata`, which replaces the whole payload, so a
    # writer leaves out an element the Type no longer has; until then such a key is ignored here. No file format
    # carries these values, so they are declared local and export lists them as left out.
    module UnitValues
      NAMESPACE = "#{FEATURE_ID}.unit"
      COMFORT_EXEMPTIONS = %w[not_regularly_occupied ada_door perimeter_heat].freeze
      CONDENSATION_BY = %w[whole_door test].freeze
      LITE = SchemaShapes.object({
        "comfort_exemption" => { "type" => "string", "enum" => COMFORT_EXEMPTIONS },
        "condensation_by" => { "type" => "string", "enum" => CONDENSATION_BY },
        "head_height_m" => { "type" => "number", "exclusiveMinimum" => 0 },
        "rated_u_w_m2k" => { "type" => "number", "exclusiveMinimum" => 0 }
      }, :optional => %w[comfort_exemption condensation_by head_height_m rated_u_w_m2k]).freeze
      PAYLOAD = SchemaShapes.object({ "lites" => { "type" => "object", "additionalProperties" => LITE } }).freeze

      module_function

      def problems(payload)
        JsonSchema.validate(payload, PAYLOAD)
      end

      EXTENSION = Records::Extension.new(:namespace => NAMESPACE, :schema_version => 1,
                                         :export_relevance => "local_only", :validate => method(:problems))

      # A Window Unit row's values by element id, {} where none were entered, or nil where they are stored in a form
      # this version cannot read: judged without them, a lite could pass that its rated U-value fails.
      def of(unit_row)
        stored = unit_row.fetch("extension_data")
        return {} unless stored.key?(NAMESPACE)
        return nil unless unit_row.fetch("extension_status")[NAMESPACE] == "understood"

        stored.fetch(NAMESPACE).fetch("payload").fetch("lites")
      end
    end
  end
end
