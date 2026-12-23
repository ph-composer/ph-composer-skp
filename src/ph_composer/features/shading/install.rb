# frozen_string_literal: true

# One feature owns shading: the mark on a Face, Group or ComponentInstance that says its Faces shade the
# building, the actions that write and remove it, and the reads that list it. It requires Zones, whose path
# reads say which Zone holds a target, and Certification, whose settings say which Building Segments the report lists
# as shaded; no Zones file names it (context/CONTRACTS.md, "The shading mark").
#
#   mark/           the pure store and record, and the step every write goes through
#   reads.rb        pure: whether a Face is shading through a container, and the component name it exports under
#   eligibility.rb  pure: what assign and clear do to one target, context/CONTRACTS.md, "The shading mark"
#   host/           SketchUp host adapters (mark.kind, targets, operations, selection, inventory, preflight)
#   colour_modes.rb the Shading Colour-by mode, by component name
#   segment_shading_report.rb the inter-Building-Segment shading table in the Export report
#   export.rb       the Shades export section: one record per Shading Face occurrence, from the snapshot
#   codes.rb        the codes under the shading noun
#   declarations/   what Shading registers: the actions and reads, and Set as Shading and Clear Shading
require_relative "mark/schema"
require_relative "reads"
require_relative "eligibility"
require_relative "host/mark"
require_relative "host/targets"
require_relative "mark/steps"
require_relative "host/operations"
require_relative "host/selection"
require_relative "host/inventory"
require_relative "colour_modes"
require_relative "host/preflight"
require_relative "segment_shading_report"
require_relative "export"
require_relative "declarations/operations"
require_relative "declarations/menu"
require_relative "codes"

module PhComposer
  module Shading
    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => 1,
                                             :requires => %w[ph_composer.zones ph_composer.building_versions
                                                             ph_composer.certification])
      ColourModes.install(feature)
      Registration.install(feature)
      Menu.install(feature)
      Codes.install(feature)
      ExportSection.install(feature)
    end
  end
end
