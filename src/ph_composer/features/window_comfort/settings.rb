# frozen_string_literal: true

require_relative "../../core/model_settings"

module PhComposer
  module WindowComfort
    # The required temperature factor for the project's location, one for the Model, and a note of where it came from.
    # The Guidebook sends its reader to Phius's own tool for it (1.4.2.6), so it is typed and never worked out.
    module Settings
      DEFAULTS = { "required_frsi" => nil, "required_frsi_note" => "" }.freeze
      REQUIRED_FRSI = { "type" => %w[number null], "exclusiveMinimum" => 0, "exclusiveMaximum" => 1,
                        "x-unit" => "fraction",
                        "description" => "The temperature factor the glass and the frame must reach at the " \
                                         "project's location, looked up in Phius's tool; null until entered." }.freeze
      # Escaped to its longest, a note of this many characters still leaves an agent's reply room for the rest.
      NOTE_LENGTH = 1000
      VALUES = SchemaShapes.object({
        "required_frsi" => REQUIRED_FRSI,
        "required_frsi_note" => { "type" => "string", "maxLength" => NOTE_LENGTH,
                                  "description" => "Where the value came from, as free text; may be empty." }
      }).freeze
      SERVICE = ModelSettings.new(:dictionary => "ph_composer.window_comfort_settings", :defaults => DEFAULTS,
                                  :panel_scoped => true,
                                  :schema => VALUES, :label => "Window comfort",
                                  :step_name => "update_window_comfort_settings",
                                  :affected => [{ "kind" => "window_comfort_settings", "id" => FEATURE_ID,
                                                  "change" => "updated" }])
    end
  end
end
