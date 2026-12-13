# frozen_string_literal: true

# Manages Building Versions in one SketchUp Model: listing, duplicating, switching, deleting, renaming,
# reordering, Existing/Locked marks, and emitting path-change transitions for downstream features.
require_relative "codes"
require_relative "scene_watch"
require_relative "loss_watch"
require_relative "copy_watch"
require_relative "steps"
require_relative "operations"
require_relative "declarations"

module PhComposer
  module BuildingVersions
    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => Declarations::CONTRACT_VERSION,
                                             :requires => [])
      Codes.install(feature)
      Declarations.install(feature)
      SceneWatch.install(feature)
      LossWatch.install(feature)
      CopyWatch.install(feature)
    end
  end
end
