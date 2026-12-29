# frozen_string_literal: true

module PhComposer
  module Underlays
    # The point tool's public face: its state, read by the panel's Place and Split steps through a snapshot section,
    # and the two view commands that start and stop it. Neither changes the Model; the points it takes are numbers
    # the caller passes to `fit`, `place` and `split`.
    module PointToolRegistration
      extend SchemaShapes

      PREFIX = "#{FEATURE_ID}.point_tool".freeze
      PURPOSE = { "type" => "string", "enum" => PointTool::PURPOSES,
                  "description" => "drawing picks ends of lines on the underlay `id`, in its own coordinates; " \
                                   "corners picks two opposite corners of a box on it, as split takes box_m; model " \
                                   "picks points anywhere in the Model." }.freeze
      POINT = { "type" => "array", "items" => { "type" => "number" }, "minItems" => 2, "maxItems" => 3 }.freeze
      STATE = object({
        "active" => { "type" => "boolean", "description" => "Whether the point tool has the viewport." },
        "run" => { "type" => "integer", "minimum" => 0,
                   "description" => "Counts the tool's runs in this session; the points belong to this run." },
        "purpose" => PURPOSE.merge("type" => %w[string null], "enum" => PointTool::PURPOSES + [nil]),
        "id" => { "type" => %w[string null], "description" => "The underlay a drawing or corners run picks on." },
        "points_m" => list(POINT).merge("maxItems" => PointTool::COUNT, "x-unit" => "m",
                                        "description" => "The points taken so far: [x, y] in the underlay's own " \
                                                         "coordinates, or [x, y, height] in the Model.")
      }).freeze
      START = object({
        "purpose" => PURPOSE,
        "id" => SchemaShapes.id(Schema::ID_PREFIX, "The underlay a drawing or corners run picks on; needed " \
                                                   "for both.")
      }, :optional => ["id"]).freeze
      STOP = object({
        "run" => { "type" => "integer", "minimum" => 1,
                   "description" => "The run to end, as start answered it; omitted, whichever run has the viewport." }
      }, :optional => ["run"]).freeze

      module_function

      def install(feature)
        feature.query("#{PREFIX}.state",
                      :description => "The point tool: whether it has the viewport, its run, what it picks and " \
                                      "the points taken so far.",
                      :refuses => [], :params => object({}), :result => STATE, :examples => [{}]) do |request|
          Underlays.point_tool(request.session).state
        end
        feature.snapshot_section(PREFIX, :query => "#{PREFIX}.state", :dependencies => :always)
        feature.view_command("#{PREFIX}.start",
                             :description => "Give the viewport to the point tool for a new run of two points: ends " \
                                             "of lines or corners of a box on one underlay, or points in the Model. " \
                                             "It writes nothing; Escape takes point 1 back, then ends it, and it " \
                                             "ends by itself at point 2.",
                             :refuses => %w[target.not_found target.ambiguous underlay.group_open validation.failed],
                             :params => START, :result => STATE,
                             :side_effects => "Gives the viewport to the point tool until it ends.",
                             :examples => [{ "purpose" => "drawing", "id" => Registration::EXAMPLE_ID },
                                           { "purpose" => "corners", "id" => Registration::EXAMPLE_ID },
                                           { "purpose" => "model" }]) do |request|
          purpose = request.params.fetch("purpose")
          id = request.params["id"]
          if PointTool::ON_UNDERLAY.include?(purpose) && id.nil?
            raise CodedError.new("validation.failed", "Picking on a drawing needs its id.")
          end

          Underlays.point_tool(request.session).start(purpose, id)
        end
        feature.view_command("#{PREFIX}.stop",
                             :description => "Give the viewport back; the points taken stay in the state. With " \
                                             "run, only that run ends: a stop meant for an earlier run leaves a " \
                                             "later one picking.",
                             :refuses => [], :params => STOP, :result => STATE,
                             :side_effects => "Ends the point tool.",
                             :examples => [{}, { "run" => 3 }]) do |request|
          Underlays.point_tool(request.session).stop(request.params["run"]).state
        end
      end
    end

    # The Extensions menu's way to the CAD Underlays dialog, which the panel opens on the Zones page.
    module MenuRegistration
      LABEL = "CAD Underlays…"

      module_function

      def install(feature)
        feature.menu_item("#{FEATURE_ID}.open", :label => LABEL, :menu => EXTENSION_NAME, :extensions_menu => true,
                                                :available => ->(_read) { false }) do |session|
          session.open_in_panel(FEATURE_ID, "open" => "underlays")
        end
      end
    end
  end
end
