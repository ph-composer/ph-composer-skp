# frozen_string_literal: true

module PhComposer
  module Zones
    module HeightCut
      # The public parameter and result schemas for `ph_composer.zones.faces.split_at_height`.
      module Schema
        RESULTS = %w[cut joined unchanged left].freeze
        WALLS_LISTED = 50
        LEFT_LISTED = 50
        COUNT = Shapes::COUNT
        FACES = {
          "type" => "array", "items" => Faces::FACE_REFERENCE,
          "minItems" => 1, "maxItems" => Pages::MAXIMUM_LIMIT,
          "description" => "Chosen Wall Faces to cut, move or rejoin. Naming any piece of an earlier height " \
                           "cut addresses all joinable pieces of that cut."
        }.freeze
        MAX_HEIGHTS = 100
        PARAMS = Shapes.object({
          "faces" => FACES,
          "height_m" => {
            "type" => %w[number null], "x-unit" => "m",
            "description" => "One cut height on the SketchUp blue axis, or null to remove an earlier height cut. " \
                             "Give either height_m or heights_m."
          },
          "heights_m" => {
            "type" => "array", "items" => { "type" => "number", "x-unit" => "m" }, "maxItems" => MAX_HEIGHTS,
            "description" => "Up to #{MAX_HEIGHTS} cut heights on the SketchUp blue axis (at least 10 mm apart), " \
                             "or an empty array to remove an earlier height cut. Give either height_m or heights_m."
          }
        }, :optional => %w[height_m heights_m]).freeze
        REASON = {
          "type" => %w[object null], "additionalProperties" => false, "required" => %w[code message],
          "properties" => { "code" => { "type" => "string" }, "message" => { "type" => "string" } },
          "description" => "Why the wall was left whole or in its pieces; null otherwise."
        }.freeze
        ROW = Shapes.object({
          "reference" => Faces::FACE_REFERENCE,
          "zone_name" => { "type" => "string" },
          "result" => {
            "type" => "string", "enum" => RESULTS,
            "description" => "cut: split into pieces keeping boundary condition and data. joined: earlier cut " \
                             "pieces joined back into one Face. unchanged: already matches. left: left as it " \
                             "stands, with the reason."
          },
          "changes" => { "type" => "boolean", "description" => "Whether this wall changed." },
          "reason" => REASON,
          "piece_count" => COUNT.merge("description" => "Pieces after this run (1 when whole or joined)."),
          "line_m" => { "type" => %w[number null], "x-unit" => "m",
                        "description" => "Total length of the cut lines; null when no cut was planned." },
          "joins" => {
            "type" => %w[array null], "items" => Faces::FACE_REFERENCE,
            "description" => "The pieces of an earlier height cut this wall is joined from, the first being " \
                             "`reference`; null for a wall that is one Face."
          }
        }).freeze
        SUMMARY = Shapes.object({
          "cut" => COUNT, "joined" => COUNT, "unchanged" => COUNT, "left" => COUNT,
          "changes" => COUNT.merge("description" => "Walls written; zero means nothing changed and no Undo step " \
                                                    "was added.")
        }).freeze
        RESULT = Shapes.object({
          "summary" => SUMMARY.merge("description" => "Counts over every chosen wall (joined cuts counted once)."),
          "walls" => Shapes.list(ROW, :description => "Chosen walls in path order; the first #{WALLS_LISTED}."),
          "walls_total" => COUNT,
          "left" => Shapes.list(ROW, :description => "Walls left whole or in their pieces, with the reason; the " \
                                                     "first #{LEFT_LISTED}."),
          "left_total" => COUNT
        }).freeze
      end
    end
  end
end
