# frozen_string_literal: true

module PhComposer
  module Underlays
    # The codes Underlays reports under its own noun, published in docs/API_REFERENCE.md.
    module Codes
      ALL = {
        "underlay.file_unsupported" => "The file is not a DXF or DWG drawing.",
        "underlay.file_changed" => "The file changed after it was chosen; choose it again.",
        "underlay.import_failed" => "SketchUp could not read the drawing.",
        "underlay.empty" => "The drawing holds no Edges once Faces, text and the file's layers are removed, or a " \
                            "view to split off it holds none.",
        "underlay.points_coincide" => "The two points are under 10 mm apart in the drawing or in the Model, so " \
                                      "they fix no scale or direction.",
        "underlay.points_not_level" => "An elevation or section's two drawing points rise more than 5% of the " \
                                       "distance between them; pick two points at one height.",
        "underlay.holds_other" => "The Group, or a component the drawing uses that was already in the Model, " \
                                  "holds more than Edges, Groups and components, or a PH-Composer record.",
        "underlay.group_open" => "A Group is open for editing. Close the open Group first."
      }.freeze

      module_function

      def install(feature)
        ALL.each { |code, description| feature.code(code, :description => description) }
      end
    end
  end
end
