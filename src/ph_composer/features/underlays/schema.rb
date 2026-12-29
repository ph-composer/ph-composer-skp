# frozen_string_literal: true

module PhComposer
  module Underlays
    FEATURE_ID = "ph_composer.underlays"

    # The underlay mark and the grid, as stored (context/CONTRACTS.md, "Underlays").
    #
    # The mark is one record on a Group at the Model root. It claims the Group, so Make Zone, Set as Shading and
    # the other features' tools refuse it; it does not end the Building Versions walk as other claims do, so the
    # drawing is never listed as building geometry left outside a version; and every walk passes the Group by
    # without reading inside it (Records::EntityStore.skips_walk?). All three go by presence, so a damaged mark
    # still does them.
    #
    # The grid is the project's own reference lines, kept on the Model. Neither is exported.
    module Schema
      STORE = Records::EntityStore.new("ph_composer.underlay", :claims_entity => true, :stops_version_walk => false,
                                                               :skips_walks => true)
      ID_PREFIX = "und"
      SCHEMA_VERSION = 1
      KINDS = %w[plan upright].freeze
      GRID_DICTIONARY = "ph_composer.underlay_grid"

      POINT_2D = { "type" => "array", "items" => { "type" => "number" }, "minItems" => 2, "maxItems" => 2 }.freeze
      POINT_3D = { "type" => "array", "items" => { "type" => "number" }, "minItems" => 3, "maxItems" => 3 }.freeze
      PAIR_2D = { "type" => "array", "items" => POINT_2D, "minItems" => 2, "maxItems" => 2 }.freeze
      PAIR_3D = { "type" => "array", "items" => POINT_3D, "minItems" => 2, "maxItems" => 2 }.freeze
      LABEL = { "type" => "string", "pattern" => "^\\s*\\S[\\s\\S]*$" }.freeze
      # A file's name: not blank, and never with a folder.
      FILE_NAME = { "type" => "string", "pattern" => "^[^/\\\\]*[^/\\\\\\s][^/\\\\]*$" }.freeze
      SHA256 = { "type" => "string", "pattern" => "^[0-9a-f]{64}$" }.freeze

      FIT = SchemaShapes.object({
        "drawing_m" => PAIR_2D.merge("x-unit" => "m",
                                     "description" => "The two picked points in the Group's own coordinates."),
        "model_m" => PAIR_3D.merge("x-unit" => "m", "description" => "Where they go in the Model."),
        "scale" => { "type" => "number", "exclusiveMinimum" => 0, "description" => "The scale used." }
      }).freeze
      RECORD = SchemaShapes.object({
        "schema_version" => { "type" => "integer", "enum" => [SCHEMA_VERSION] },
        "id" => SchemaShapes.id(ID_PREFIX, "The underlay's durable id."),
        "kind" => { "type" => "string", "enum" => KINDS },
        "file_name" => FILE_NAME.merge("type" => %w[string null],
                                       "description" => "The file's name, never its folder; null for a Group " \
                                                        "marked without its source."),
        "source_sha256" => SHA256.merge("type" => %w[string null],
                                        "description" => "The file's SHA-256; null for a Group marked without its " \
                                                         "source."),
        "fit" => FIT.merge("type" => %w[object null], "description" => "Null until the drawing is placed."),
        "tag_persistent_id" => { "type" => %w[integer null] },
        "user_data" => { "type" => "object" }, "extension_data" => { "type" => "object" }
      }, :optional => %w[user_data extension_data]).freeze
      GRID_LINE = SchemaShapes.object({
        "label" => LABEL, "points_m" => PAIR_2D.merge("x-unit" => "m", "description" => "Two points in plan.")
      }).freeze
      HEIGHT_LINE = SchemaShapes.object({
        "label" => LABEL, "height_m" => { "type" => "number", "x-unit" => "m" }
      }).freeze
      GRID = SchemaShapes.object({
        "lines" => SchemaShapes.list(GRID_LINE), "heights" => SchemaShapes.list(HEIGHT_LINE)
      }).freeze
      EMPTY_GRID = { "lines" => [], "heights" => [] }.freeze

      module_function

      # What is wrong with a stored underlay record, one finding each; empty when it reads.
      def record_problems(record)
        JsonSchema.validate(record, RECORD)
      end

      # What is wrong with a grid: its shape, a label used twice among grid lines or among height lines, and a grid
      # line whose two points are under Fit::MINIMUM_SPAN_M apart.
      def grid_problems(grid)
        found = JsonSchema.validate(grid, GRID)
        return found unless found.empty?

        found.concat(repeated_labels(grid.fetch("lines"), "lines"))
        found.concat(repeated_labels(grid.fetch("heights"), "heights"))
        grid.fetch("lines").each_with_index do |line, index|
          start, finish = line.fetch("points_m")
          next if Math.hypot(finish[0] - start[0], finish[1] - start[1]) >= Fit::MINIMUM_SPAN_M - Fit::EPSILON

          found << "$.lines[#{index}].points_m are under 10 mm apart"
        end
        found
      end

      def repeated_labels(rows, name)
        labels = rows.map { |row| row.fetch("label").strip }
        labels.tally.select { |_label, count| count > 1 }.keys.map { |label| "$.#{name} repeats the label #{label}" }
      end
    end
  end
end
