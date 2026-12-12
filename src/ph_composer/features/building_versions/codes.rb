# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    FEATURE_ID = "ph_composer.building_versions"
    REFERENCE_KIND = "#{FEATURE_ID}.building_version"
    TRANSITION_PATHS_CHANGED = "#{FEATURE_ID}.paths_changed"

    # The codes Building Versions raises under its own noun, published in docs/API_REFERENCE.md.
    module Codes
      LAST_VERSION = "building_version.last_version"
      DUPLICATE_NAME = "building_version.duplicate_name"
      NOT_REBUILDABLE = "building_version.not_rebuildable"

      ALL = {
        LAST_VERSION => "Cannot delete the last Building Version.",
        DUPLICATE_NAME => "Another Building Version already has that name.",
        NOT_REBUILDABLE => "The lost Building Version cannot be rebuilt."
      }.freeze

      module_function

      def install(feature)
        ALL.each { |code, description| feature.code(code, :description => description) }
      end
    end
  end
end
