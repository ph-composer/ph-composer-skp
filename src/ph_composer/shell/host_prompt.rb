# frozen_string_literal: true

module PhComposer
  # Prompts for SketchUp's `UI.inputbox`, shared by every native route that asks for a value.
  module HostPrompt
    # Widens a prompt whose last word must show, where SketchUp would cut it (HostVersions.cuts_prompts?).
    PADDING = " " * 16 # 2026 only

    module_function

    # A measured value's prompt: its label and the display unit it is entered in, as "Supply (cfm)".
    def measured(label, quantity:, system:)
      prompt = "#{label} (#{Units.label(:quantity => quantity, :system => system)})"
      prompt += PADDING if HostVersions.cuts_prompts? # 2026 only
      prompt
    end

    # Whether a field's text, stripped, is what the dialog showed, or the same number written another way ("35.30"
    # for "35.3"). A shown number is rounded, so a field left as shown must write nothing back.
    def unchanged?(text, shown)
      entered = text.to_s.strip
      return true if entered == shown

      number = Float(entered, :exception => false)
      !number.nil? && number == Float(shown, :exception => false)
    end
  end
end
