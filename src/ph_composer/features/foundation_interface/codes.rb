# frozen_string_literal: true

module PhComposer
  module FoundationInterface
    # The finding codes this feature owns. None blocks the export.
    module Codes
      MISSING = "foundation_interface.missing"
      VALUE_MISSING = "foundation_interface.value_missing"
      NO_GROUND = "foundation_interface.no_ground"
      DESCRIPTIONS = {
        MISSING => "A Building Segment has Ground Faces and no foundation interface, so METr gets none for it.",
        VALUE_MISSING => "A foundation interface has a value with none entered and no default, so the interface is " \
                         "left out of the export.",
        NO_GROUND => "A Building Segment has a foundation interface and no Ground Face."
      }.freeze

      module_function

      def install(feature)
        DESCRIPTIONS.each { |code, description| feature.code(code, :description => description) }
      end
    end
  end
end
