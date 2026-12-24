# frozen_string_literal: true

# One feature checks each lite of each placed Window against Phius's window comfort and condensation criteria
# (context/CONTRACTS.md, "Window comfort"). It requires Windows for the lites, Spaces and Zones for the floors they are
# measured from and Climate for the 99% heating temperature; none of them names it. It writes no record, and nothing
# it stores is exported.
#
#   criteria.rb     pure: the numbers and formulas the Guidebook prints, in its units
#   head_height.rb  pure: the floor a lite is measured from and how high its head is
#   unit_values.rb  what a user entered for one lite, an extension on the placed Window
#   settings.rb     the required temperature factor, a Model setting
#   check.rb        pure: one lite's two results, each with its reason
#   reads.rb        joins the other features' reads into the check's rows and counts
#   declarations.rb what the feature registers
#   codes.rb        the reasons a result gives, under the window_comfort noun
module PhComposer
  module WindowComfort
    FEATURE_ID = "ph_composer.window_comfort"
  end
end

require_relative "codes"
require_relative "criteria"
require_relative "head_height"
require_relative "unit_values"
require_relative "settings"
require_relative "check"
require_relative "reads"
require_relative "declarations"

module PhComposer
  module WindowComfort
    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1,
                                             :requires => %w[ph_composer.windows ph_composer.zones ph_composer.spaces
                                                             ph_composer.climate])
      feature.extension(UnitValues::EXTENSION)
      Registration.install(feature)
      Codes.install(feature)
    end
  end
end
