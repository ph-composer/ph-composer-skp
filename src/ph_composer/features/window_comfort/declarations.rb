# frozen_string_literal: true

module PhComposer
  module WindowComfort
    # What the feature registers: the check's two reads, and the setting's read and update.
    module Registration
      Shapes = SchemaShapes
      SETTINGS = "#{FEATURE_ID}.settings"
      NONE = Shapes.object({}).freeze
      TEXT = { "type" => "string" }.freeze
      NAME = { "type" => %w[string null] }.freeze
      COUNT = { "type" => "integer", "minimum" => 0 }.freeze
      # What the Windows, Zones, Spaces and Climate reads refuse.
      READ = %w[geometry.invalid record.unreadable target.wrong_kind validation.failed].freeze
      PAGE = %w[query.cursor_expired query.limit_invalid].freeze
      UNIT = Shapes.object({ "unit_id" => TEXT,
                             "entity_path" => { "type" => "array", "items" => { "type" => "integer" } } }).freeze
      REASON = Shapes.object({ "code" => TEXT, "message" => TEXT }, :description => "Why; null when the result " \
                                                                                    "needs no reason.")
                     .merge("type" => %w[object null]).freeze

      module_function

      def install(feature)
        lites(feature)
        settings(feature)
      end

      def lites(feature)
        row = lite_row
        listed = row.merge("properties" => row.fetch("properties").merge("truncated" => ContextChildren::TRUNCATED))
        totals = { "counts" => counts, "inputs" => inputs }
        feature.query(Reads::LIST,
                      :description => "One bounded page of the lites of placed Windows checked against Phius's " \
                                      "window comfort and condensation criteria, each with its result and reason. " \
                                      "The counts and inputs are the whole Model's on every page. A Window in a Zone " \
                                      "with no Building Segment is left out, as export leaves it out.",
                      :refuses => READ + PAGE,
                      :params => Shapes.object({ "limit" => Pages::LIMIT, "cursor" => Pages::CURSOR },
                                               :optional => Pages::PAGE_KEYS),
                      :result => Shapes.object({ "lites" => Shapes.list(listed, :description => "In Window path " \
                                                                                                "order, then the " \
                                                                                                "Type's element " \
                                                                                                "order.") }
                                                 .merge(totals, "next_cursor" => Pages::NEXT_CURSOR,
                                                                "total" => Pages::TOTAL)),
                      :examples => [{}, { "limit" => 20 }]) { |request| Reads.list(request) }
        feature.query(Reads::ALL,
                      :response => { "bounded" => false, "prefer" => Reads::LIST },
                      :description => "Every lite's results in one read, for a page or a view of the whole Model. " \
                                      "Scripts page #{Reads::LIST} instead.",
                      :refuses => READ, :params => NONE,
                      :result => Shapes.object({ "lites" => Shapes.list(row) }.merge(totals)),
                      :examples => [{}]) { |request| Reads.all(request) }
      end

      def lite_row
        identity.merge("properties" => identity.fetch("properties").merge(measures, results),
                       "required" => identity.fetch("required") + measures.keys + results.keys)
      end

      def identity
        Shapes.object({
          "unit" => Shapes.described(UNIT, "The placed Window, as ph_composer.windows.units.list gives it."),
          "element_id" => Shapes.described(TEXT, "The glazed element of its Window Type."),
          "name" => Shapes.described(TEXT, "The Window's own native name; may be empty."), "type_name" => TEXT,
          "zone_name" => Shapes.described(NAME, "Null when the Window is on no Zone Face."),
          "space_name" => Shapes.described(NAME, "The Space whose floor is under the lite; null when none is.")
        })
      end

      def measures
        u_value = { "type" => %w[number null], "x-unit" => "W/m2K" }
        {
          "head_height_m" => { "type" => %w[number null], "x-unit" => "m",
                               "description" => "From the finished floor to the lite's head; null when no floor " \
                                                "was found and none was typed." },
          "head_source" => { "type" => %w[string null], "enum" => ["typed", "space_floor", "zone_floor", nil],
                             "description" => "Where the height comes from. A zone_floor height may read taller " \
                                              "than the lite stands." },
          "crosses_floor" => { "type" => "boolean",
                               "description" => "Another floor lies between the lite's sill and its head." },
          "u_w_m2k" => u_value.merge("description" => "The U-value compared."),
          "u_source" => { "type" => %w[string null], "enum" => ["calculated", "rated", nil],
                          "description" => "calculated: the lite's own Uw without installation losses. rated: typed " \
                                           "for the lite." },
          "u_allowed_w_m2k" => u_value.merge("description" => "The highest U-value that passes at this head height; " \
                                                              "null when it cannot be worked out or nothing " \
                                                              "limits it.")
        }
      end

      def results
        frsi = { "type" => %w[number null], "x-unit" => "fraction" }
        {
          "comfort" => { "type" => "string", "enum" => Check::COMFORT_RESULTS,
                         "description" => "check: the published rule does not settle it, so use Phius's tool or " \
                                          "do what the reason says. not_checked: an input is missing." },
          "comfort_reason" => REASON,
          "frame_frsi" => frsi.merge("description" => "The lowest temperature factor of the lite's Frames; null " \
                                                      "while any has none."),
          "frame_source" => { "type" => %w[string null], "enum" => ["entered", "estimated", nil],
                              "description" => "entered on the Frame, or estimated from its U-value." },
          "glass_frsi" => frsi.merge("description" => "Estimated from the Glazing's Ug, or from the whole door's " \
                                                      "U-value."),
          "condensation" => { "type" => "string", "enum" => Check::CONDENSATION_RESULTS },
          "condensation_reason" => REASON
        }
      end

      def counts
        tally = ->(results) { Shapes.object(results.to_h { |result| [result, COUNT] }) }
        Shapes.object({
          "lites" => COUNT, "comfort" => tally.call(Check::COMFORT_RESULTS),
          "condensation" => tally.call(Check::CONDENSATION_RESULTS),
          "windows_without_type" => Shapes.described(COUNT, "Windows whose Window Type is missing: they have no " \
                                                            "lites, so nothing here judges them."),
          "windows_left_out" => Shapes.described(COUNT, "Windows in a Zone with no Building Segment.")
        })
      end

      def inputs
        Shapes.object({
          "heating_99_c" => { "type" => %w[number null], "x-unit" => "degC",
                              "description" => "The 99% heating temperature typed under Climate." },
          "required_frsi" => Settings::REQUIRED_FRSI
        })
      end

      def settings(feature)
        feature.query("#{SETTINGS}.get",
                      :description => "The required temperature factor for the project's location and a note of " \
                                      "where it came from.",
                      :refuses => %w[record.unreadable], :params => NONE, :result => Settings::VALUES,
                      :examples => [{}]) { |request| Settings::SERVICE.read_for(request) }
        feature.action("#{SETTINGS}.update",
                       :description => "Set the required temperature factor and its note, guarded by the values last " \
                                       "read. Null unsets the factor.",
                       :refuses => %w[record.unreadable target.changed validation.failed],
                       :params => Shapes.object({
                         "values" => Shapes.described(Settings::VALUES, "The complete new values."),
                         "expected_values" => Shapes.described(Settings::VALUES, "The values last read; a change " \
                                                                                 "refuses.")
                       }),
                       :result => Settings::VALUES, :undo_name => "Change Required fRsi",
                       :side_effects => "Stores the two values in this SKP. Export does not carry them.",
                       :examples => [{ "values" => { "required_frsi" => 0.7, "required_frsi_note" => "Example" },
                                       "expected_values" => Settings::DEFAULTS }]) do |request, proposal|
          values, expected_values = request.params.fetch_values("values", "expected_values")
          Settings::SERVICE.propose(request.model, proposal, :values => values, :expected_values => expected_values)
        end
      end
      private_class_method :lites, :lite_row, :identity, :measures, :results, :counts, :inputs, :settings
    end
  end
end
