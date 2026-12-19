# frozen_string_literal: true

# One feature owns CAD underlays: DXF and DWG drawings placed as locked, tagged Groups at the Model root, which
# no other scan or export reads inside (context/CONTRACTS.md, "Underlays").
#
#   schema.rb      the underlay mark's store and record, and the grid's shape
#   fit.rb         pure: the two-point fit, its scale and the matrix that places a drawing
#   grid_check.rb  pure: each placed drawing against the grid lines and height lines
#   codes.rb       the codes under the underlay noun
require_relative "schema"
require_relative "fit"
require_relative "grid_check"
require_relative "codes"

module PhComposer
  module Underlays
    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1)
      Codes.install(feature)
    end
  end
end
