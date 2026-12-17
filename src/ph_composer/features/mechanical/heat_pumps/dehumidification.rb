# frozen_string_literal: true

module PhComposer
  module Mechanical
    module HeatPumps
      # Whether a Building Segment's blended heat pump dehumidifies while it cools, and its COP for that. Two of the
      # Segment's heat pump settings (SegmentHeatPump) over plain values, and what a blend exports under them. Pure.
      #
      # It starts on, at the COP Phius gives latent cooling that comes with sensible cooling (Phius Certification
      # Guidebook v25.1.0, sections 1.4.2.5 and 1.4.4.13, and v3.2, section 6.10.3).
      module Dehumidification
        SWITCH = "dehumidification"
        COP = "dehumidification_cop"
        FIELDS = [SWITCH, COP].freeze
        DEFAULTS = { SWITCH => true, COP => nil }.freeze
        # Phius's default, exported while no COP is entered.
        DEFAULT_COP = 1.2
        # The most METr accepts.
        MAX_COP = 20

        module_function

        # Every reason the two fields of `payload` cannot be used. Either may be left out, which reads as its default.
        def problems(payload)
          switch, cop = DEFAULTS.merge(payload.slice(*FIELDS)).values_at(*FIELDS)
          found = []
          found << "#{SWITCH} must be true or false" unless [true, false].include?(switch)
          unless cop.nil? || (SegmentSettings.finite?(cop) && cop.positive? && cop <= MAX_COP)
            found << "#{COP} must be above 0 and at most #{MAX_COP}, or null"
          end
          found
        end

        # What a blend exports under `settings`. A blend that does not cool never dehumidifies, whatever is set: PHX
        # would read it as a cooling device. The COP is written even when it is off, so no honeybee-ph default stands
        # in for it. Its heat is rejected outdoors with the rest of the cooling's, so none of it is useful indoors.
        def export(settings, cools:)
          switch, cop = settings.values_at(*FIELDS)
          { "used" => cools && switch, "annual_cop" => (cop || DEFAULT_COP).to_f, "cop_entered" => !cop.nil?,
            "useful_heat_loss" => false }
        end
      end
    end
  end
end
