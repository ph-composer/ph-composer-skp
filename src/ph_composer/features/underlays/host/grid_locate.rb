# frozen_string_literal: true

module PhComposer
  module Underlays
    # Locate for one line of the grid check: the grid line or height line drawn solid and the run found on the
    # drawing dashed, by a LocateHighlight of its own (Zones' shared highlight, under this feature's overlay id),
    # and the view framed on both. It changes no selection and no Model. A selection change, a committed change, an
    # Undo, a Redo, another Model shown, the next Locate and `clear` take it away, and it goes with the session.
    module GridLocate
      OVERLAY_ID = "#{EXTENSION_ID}.underlays.grid_locate"
      CLEARS = %i[selection_changed transaction_committed transaction_undone transaction_redone
                  model_activated].freeze

      module_function

      def highlight(session)
        session.feature_state(:underlay_grid_locate) do
          Zones::Faces::LocateHighlight.new(session, :overlay_id => OVERLAY_ID, :name => "PH-Composer grid check",
                                                     :description => "A grid line and the line drawn nearest it.")
        end
      end

      # `line_m` is the reference line and `run_m` the run found, or nil, each two Model points [x, y, z] in metres
      # as `grid.check` answers them.
      def show(request, line_m, run_m)
        line = world(line_m)
        run = run_m ? world(run_m) : []
        highlight(request.session).show_lines(line, run)
        model = request.model
        ViewFraming.call(model.respond_to?(:active_view) ? model.active_view : nil, line + run, [])
        { "lines" => run.empty? ? 1 : 2 }
      end

      def clear(session)
        highlight(session).clear
        {}
      end

      def world(points_m)
        points_m.map { |point| Geom::Point3d.new(*point.map { |value| value.to_f * Drawing::INCHES_PER_M }) }
      end
    end
  end
end
