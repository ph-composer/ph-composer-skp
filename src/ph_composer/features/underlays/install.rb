# frozen_string_literal: true

# One feature owns CAD underlays: DXF and DWG drawings placed as locked, tagged Groups at the Model root, which
# no other scan or export reads inside (context/CONTRACTS.md, "Underlays").
#
#   schema.rb       the underlay mark's store and record, and the grid's shape
#   fit.rb          pure: the two-point fit, its scale and the matrix that places a drawing
#   grid_check.rb   pure: each placed drawing against the grid lines and height lines
#   grid.rb         the grid as a Model setting, read and written whole
#   codes.rb        the codes under the underlay noun
#   files.rb        the drawing files chosen in this session, and the private copy an import reads
#   reads.rb        pure: the fit a request asks for, and where a stored fit stands
#   host/           SketchUp host adapters: the drawing, the import, mark, place, rename, remove and split
#                   steps, their rollback scope, the reads, the view commands, the grid check's run and its Locate
#   point_tool.rb   the viewport tool that picks the Place step's two points; it writes nothing
#   declarations/   what Underlays registers: the operations, the grid's, the point tool's commands and the menu item
require_relative "schema"
require_relative "fit"
require_relative "grid_check"
require_relative "grid"
require_relative "codes"
require_relative "files"
require_relative "reads"
require_relative "host/drawing"
require_relative "host/import_step"
require_relative "host/place_step"
require_relative "host/mark_step"
require_relative "host/remove_step"
require_relative "host/split_step"
require_relative "host/inventory"
require_relative "host/view"
require_relative "host/mutation_scope"
require_relative "host/grid_run"
require_relative "host/grid_locate"
require_relative "point_tool"
require_relative "declarations/operations"
require_relative "declarations/point_tool"
require_relative "declarations/grid"

module PhComposer
  module Underlays
    module_function

    def install(registry)
      # Zones for its shared Locate highlight, which the grid check's Locate draws with (GridLocate).
      feature = registry.feature(FEATURE_ID, :contract_version => 1, :requires => ["ph_composer.zones"])
      Codes.install(feature)
      Registration.install(feature)
      GridRegistration.install(feature)
      PointToolRegistration.install(feature)
      MenuRegistration.install(feature)
    end
  end
end
