# frozen_string_literal: true

module PhComposer
  # A length typed in the Measurements box, for every tool that takes one.
  #
  # `Sketchup.parse_length` reads the leading number in the Model's unit when it does not understand the rest, so
  # ".5m edge" is half an inch in a Model set to inches, and it reads 8'-6" as 8 feet less 6 inches
  # (context/SKETCHUP_HOST_BEHAVIOR.md). The text is therefore matched whole before SketchUp reads it.
  module TypedLength
    NUMBER = /\d+[.,]?\d*|[.,]\d+/
    FRACTION = %r{(?:\d+\s+)?\d+/\d+}
    # A number alone is in the Model's unit. These are the units SketchUp reads, in any case.
    ONE_UNIT = /\A(?:#{FRACTION}|#{NUMBER})\s*(?:mm|cm|m|yd|")?\z/i
    # SketchUp misreads a fraction of a foot, so feet take a decimal.
    FEET = /\A#{NUMBER}\s*'\z/
    # A dash that touches both joins them, as in the panel's fields. A spaced one is a minus, and refused.
    FEET_AND_INCHES = /\A(?<feet>\d+)\s*'(?:\s*|-)(?<inches>#{FRACTION}|#{NUMBER})\s*"?\z/

    module_function

    # The length in metres, or nil when the text is anything but one length. Zero is a length; no text is not.
    def metres(text)
      # The box shows "~" before a length it has rounded.
      entry = host_text(text.to_s.strip.sub(/\A~\s*/, ""))
      length = entry && Sketchup.parse_length(entry)
      metres = length && length.to_f * INCH_TO_M
      metres if metres&.finite?
    rescue ArgumentError
      nil
    end

    # The text to hand SketchUp, or nil. Inches after feet always get their mark: without one SketchUp reads them in
    # the Model's unit, and a dash between the two as a minus.
    def host_text(entry)
      if (match = FEET_AND_INCHES.match(entry))
        return "#{match[:feet]}' #{match[:inches]}\""
      end

      entry if ONE_UNIT.match?(entry) || FEET.match?(entry)
    end
    private_class_method :host_text
  end
end
