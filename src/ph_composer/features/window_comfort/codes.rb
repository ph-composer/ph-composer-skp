# frozen_string_literal: true

module PhComposer
  module WindowComfort
    # Why a lite reads as it does. Each description is also the text a reader sees with the result.
    module Codes
      TOOL = "Check it in the Phius tool."
      ALL = {
        "window_comfort.values_unreadable" => "The values entered for this Window were stored by another version of " \
                                              "PH-Composer and cannot be read.",
        "window_comfort.not_regularly_occupied" => "Exempt: the place is not regularly occupied.",
        "window_comfort.ada_door" => "Exempt: an ADA door.",
        "window_comfort.perimeter_heat" => "Exempt: heat at the perimeter, within 3 ft of a window over 6 ft high.",
        "window_comfort.perimeter_heat_low" => "Perimeter heat counts only for a head height over 6 ft, so the " \
                                               "U-value is judged.",
        "window_comfort.heating_temperature_missing" => "Enter the 99% heating temperature under Climate, Design " \
                                                        "temperatures.",
        "window_comfort.geometry_unknown" => "The lite cannot be placed. Reset the Window to its Type, or complete " \
                                             "the Type's dimensions.",
        "window_comfort.no_floor" => "No floor found for this Window.",
        "window_comfort.u_value_missing" => "The lite has no U-value. Complete its Glazing and Frames, or type a " \
                                            "rated U-value.",
        "window_comfort.u_value_other_size" => "The Window is not its Type's size, so the calculated U-value does " \
                                               "not apply. Reset it to its Type, or type a rated U-value.",
        "window_comfort.u_value_not_positive" => "The U-value is 0 or less. Check the Frames' psi-g.",
        "window_comfort.sloped" => "The lite is more than 30° from upright, and the Guidebook gives heights only. " \
                                   "#{TOOL}",
        "window_comfort.between_heights" => "The head height is between 10 and 16 ft, where the Guidebook gives no " \
                                            "rule, and the U-value is between the limits at each. #{TOOL}",
        "window_comfort.zone_floor" => "Measured from the Zone's floor. Add a Space or type the height.",
        "window_comfort.u_value_above_limit" => "The U-value is above the one allowed at this head height.",
        "window_comfort.shown_by_test" => "Shown by a test rating compared by hand. Not judged here.",
        "window_comfort.required_frsi_missing" => "Enter the required fRsi for the project's location.",
        "window_comfort.glass_value_missing" => "The Glazing has no Ug.",
        "window_comfort.frame_value_missing" => "A Frame has neither a Uf nor a temperature factor.",
        "window_comfort.frsi_too_close" => "An estimated fRsi is within 0.02 of the required one. #{TOOL}",
        "window_comfort.frsi_below_required" => "The fRsi is below the required one."
      }.freeze

      module_function

      # A row's reason for `condition`, a code without its noun; `detail` adds what this lite alone can say.
      def reason(condition, detail = nil)
        code = "window_comfort.#{condition}"
        { "code" => code, "message" => [ALL.fetch(code), detail].compact.join(" ") }
      end

      def install(feature)
        ALL.each { |code, description| feature.code(code, :description => description) }
      end
    end
  end
end
