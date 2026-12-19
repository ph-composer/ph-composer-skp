# frozen_string_literal: true

module PhComposer
  module Underlays
    # What Underlays registers for the grid: read and write the project's grid lines and height lines, check every
    # placed drawing against them, and Locate one line of the result in the viewport (context/CONTRACTS.md,
    # "Underlays"). The check and Locate change nothing; the write is one native Undo step.
    module GridRegistration
      extend SchemaShapes

      PREFIX = "#{FEATURE_ID}.grid".freeze
      NUMBER_OR_NULL = { "type" => %w[number null] }.freeze
      PAIR_OR_NULL = Schema::PAIR_3D.merge("type" => %w[array null], "x-unit" => "m").freeze
      RESULT = { "type" => "string", "enum" => GridCheck::RESULTS }.freeze
      ROW = object({
        "kind" => { "type" => "string", "enum" => %w[grid height] }, "label" => { "type" => "string" },
        "result" => RESULT,
        "offset_m" => NUMBER_OR_NULL.merge("x-unit" => "m",
                                           "description" => "From the line to the run found, positive to the " \
                                                            "left of the line's direction; null when none was found."),
        "run_m" => described(PAIR_OR_NULL, "The run found on the drawing, as two Model points."),
        "line_m" => described(PAIR_OR_NULL, "The grid line or height line along the same stretch.")
      })
      DRAWING_STATE = { "type" => "string",
                        "description" => "Changes whenever the drawing may have moved or changed: its Group's " \
                                         "transformation, or a commit, Undo or Redo made outside PH-Composer. " \
                                         "Equal to the list row's for a drawing unchanged since." }.freeze
      UNDERLAY = object({
        "id" => Registration::ID, "name" => { "type" => "string" },
        "kind" => { "type" => "string", "enum" => Schema::KINDS },
        "fit" => Schema::FIT.merge("type" => %w[object null],
                                   "description" => "The stored fit the drawing was checked at; null when not placed."),
        "result" => { "type" => "string", "enum" => GridCheck::RESULTS + %w[no_lines not_placed],
                      "description" => "The worst of its lines: off, then none, then agrees; no_lines when no line " \
                                       "applies, not_placed when it was not read." },
        "worst" => { "type" => %w[object null], "additionalProperties" => false,
                     "properties" => { "kind" => { "type" => "string" }, "label" => { "type" => "string" },
                                       "offset_m" => NUMBER_OR_NULL },
                     "description" => "The line that decides result: the one furthest off, or the first not found." },
        "drawing_state" => DRAWING_STATE,
        "lines" => list(ROW)
      })
      CHECK_RESULT = object({ "grid" => described(Schema::GRID, "The grid the drawings were checked against."),
                              "underlays" => list(UNDERLAY) })
      EXAMPLE_GRID = { "lines" => [{ "label" => "A", "points_m" => [[0, 0], [0, 12.2]] }],
                       "heights" => [{ "label" => "First floor", "height_m" => 3.2 }] }.freeze
      UPDATE_EXAMPLE = { "grid" => EXAMPLE_GRID, "expected_grid" => Schema::EMPTY_GRID }.freeze

      module_function

      def install(feature)
        install_grid(feature)
        install_check(feature)
        install_locate(feature)
      end

      def install_grid(feature)
        feature.query("#{PREFIX}.get",
                      :description => "The project's grid lines, each a label and two points in plan, and height " \
                                      "lines, each a label and a height, kept in the Model.",
                      :refuses => %w[record.unreadable], :params => object({}), :result => Schema::GRID,
                      :examples => [{}]) { |request| Grid.read(request.model) }
        feature.action("#{PREFIX}.update",
                       :description => "Replace the grid. A label is used once among grid lines and once among " \
                                       "height lines, and a grid line's points are at least 10 mm apart. Labels are " \
                                       "trimmed. One Undo step; refuses target.changed when the grid is not " \
                                       "expected_grid.",
                       :refuses => %w[record.unreadable target.changed validation.failed],
                       :params => object({
                         "grid" => described(Schema::GRID, "The whole new grid."),
                         "expected_grid" => described(Schema::GRID, "The grid as last read.")
                       }),
                       :result => Schema::GRID, :undo_name => "Change Grid",
                       :side_effects => "Stores the grid in this SKP.",
                       :examples => [UPDATE_EXAMPLE]) do |request, proposal|
          params = request.params
          expected = params.fetch("expected_grid")
          Grid.propose(request.model, proposal, :grid => params.fetch("grid"), :expected => expected)
        end
      end

      def install_check(feature)
        GridRun::OUTSIDE_EDITS.each do |kind|
          feature.on_host_event(kind) { |session| GridRun.outside_edit(session) }
        end
        feature.query("#{PREFIX}.check",
                      :description => "Check placed underlays against the grid: for each line, the longest run of " \
                                      "drawn Edges within 0.5° of it and 300 mm, and how far it is. A plan takes " \
                                      "the grid lines; an elevation or section the grid lines crossing its plane " \
                                      "and every height line. Without ids, every placed underlay; one not placed " \
                                      "is listed and never read. Two Groups carrying one id refuse " \
                                      "target.ambiguous. Moves nothing.",
                      :refuses => %w[target.not_found target.ambiguous record.unreadable],
                      :params => object({ "ids" => described(list(Registration::ID).merge("minItems" => 1),
                                                             "The underlays to check; every placed one when absent.") },
                                        :optional => ["ids"]),
                      :result => CHECK_RESULT,
                      :examples => [{}, { "ids" => [Registration::EXAMPLE_ID] }]) do |request|
          GridRun.check(request.session, request.params["ids"])
        end
      end

      def install_locate(feature)
        GridLocate::CLEARS.each { |kind| feature.on_host_event(kind) { |session| GridLocate.clear(session) } }
        feature.view_command("#{PREFIX}.locate",
                             :description => "Draw one line of a grid check in the viewport, the grid line solid " \
                                             "and the run found dashed, and frame them. It lasts until the " \
                                             "selection or the Model changes, the next Locate or " \
                                             "#{PREFIX}.clear_locate.",
                             :refuses => [],
                             :params => object({ "line_m" => described(Schema::PAIR_3D.merge("x-unit" => "m"),
                                                                       "The row's line_m."),
                                                 "run_m" => described(PAIR_OR_NULL, "The row's run_m.") },
                                               :optional => ["run_m"]),
                             :result => object({ "lines" => { "type" => "integer", "minimum" => 1 } }),
                             :side_effects => "Draws two lines in the viewport and moves the camera to them.",
                             :examples => [{ "line_m" => [[0, 0, 3.2], [0, 9, 3.2]],
                                             "run_m" => [[0.024, 0, 3.2], [0.024, 9, 3.2]] }]) do |request|
          GridLocate.show(request, request.params.fetch("line_m"), request.params["run_m"])
        end
        feature.view_command("#{PREFIX}.clear_locate",
                             :description => "Remove the lines the last grid Locate drew.",
                             :refuses => [], :params => object({}), :result => object({}),
                             :examples => [{}]) { |request| GridLocate.clear(request.session) }
      end
    end
  end
end
