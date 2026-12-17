# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # The grade line in the viewport while Split walls at grade is open: on each wall the plan reads, solid where
      # it will cut and dashed where the wall is left whole. Drawn by its own LocateHighlight, so a Locate, a
      # selection change or a click in the panel leaves it; the dialog hides it when it closes, and any change to
      # the Model clears it until the dialog draws it again for the new revision. It changes nothing in the Model.
      module Lines
        OVERLAY_ID = "#{EXTENSION_ID}.zones.grade_lines"
        INCH_TO_M = FaceGeometry::INCH_TO_M
        # A stretch of one piece's edge closer than this to the other's is one edge.
        ON_EDGE_M = 1.0e-6

        module_function

        def highlight(session)
          session.feature_state(:grade_lines) do
            Faces::LocateHighlight.new(session, :overlay_id => OVERLAY_ID, :name => "PH-Composer grade line",
                                                :description => "The grade line Split walls at grade would cut.")
          end
        end

        # Draws the line of every wall the plan for `params` cuts or leaves whole, and answers how many lines.
        def show(request, params)
          solid = []
          dashed = []
          Plan.read(request, params).outcomes.each do |outcome|
            pieces = outcome.pieces
            next unless %w[cut left].include?(outcome.result) && pieces && !pieces.below.empty? && !pieces.above.empty?

            basis = outcome.line.basis
            points = shared_edges(pieces.below, pieces.above).flatten(1).map { |point| world(basis.unproject(point)) }
            (outcome.result == "cut" ? solid : dashed).concat(points)
          end
          highlight(request.session).show_lines(solid, dashed)
          { "cut" => solid.length / 2, "left" => dashed.length / 2 }
        end

        def hide(session)
          highlight(session).clear
          {}
        end

        # Pure: the line between the shapes below and above, as [from, to] pairs in [u, w]: every stretch where an
        # edge of one runs along an edge of the other. Drawn from the pieces rather than the grade line, it stops at
        # the wall's outline and its holes, and leaves out the small pieces that changed side.
        def shared_edges(below, above)
          others = above.flat_map { |loops| sides(loops) }
          below.flat_map { |loops| sides(loops) }.flat_map do |from, to|
            others.filter_map { |other| overlap(from, to, other) }
          end
        end

        def sides(loops)
          loops.flat_map { |loop| loop.zip(loop.rotate) }
        end

        # The stretch of [from, to] that `other` runs along, or nil.
        def overlap(from, to, (start, finish))
          run = [to[0] - from[0], to[1] - from[1]]
          length_squared = (run[0]**2) + (run[1]**2)
          return nil if length_squared.zero?
          return nil unless [start, finish].all? { |point| off_line(from, run, point) <= ON_EDGE_M }

          along = [start, finish].map do |point|
            (((point[0] - from[0]) * run[0]) + ((point[1] - from[1]) * run[1])) / length_squared
          end
          low, high = along.minmax.map { |value| value.clamp(0.0, 1.0) }
          return nil if (high - low) * Math.sqrt(length_squared) <= ON_EDGE_M

          [low, high].map { |value| [from[0] + (run[0] * value), from[1] + (run[1] * value)] }
        end

        def off_line(from, run, point)
          (((point[0] - from[0]) * run[1]) - ((point[1] - from[1]) * run[0])).abs / Math.hypot(*run)
        end

        def world(point_m)
          Geom::Point3d.new(*point_m.map { |value| value / INCH_TO_M })
        end
      end
    end
  end
end
