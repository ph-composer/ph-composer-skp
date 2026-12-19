# frozen_string_literal: true

module PhComposer
  module Zones
    # A contact is shallow only if every point of the shared area lies within the given
    # distance of BOTH original boundaries. Work on the projected loops, even when the
    # overlay could not join them. No tolerance-adjusted geometry goes into a cut.
    module ContactDepth
      module_function

      def shallow?(left, right, depth_m)
        a, b = [left, right].map { |shape| PolygonOverlay.directed_edges(shape) }
        !penetrates?(a, b, depth_m) && !penetrates?(b, a, depth_m)
      end

      # The boundary at a fixed distance inside a Face consists of parallel segments
      # and arcs about corners. Keep the complete segments and circles. Extra cuts only
      # subdivide a cell, and the distance test below decides which side is deep.
      def penetrates?(face, other, radius)
        offsets = face.filter_map { |edge| inward(edge, radius) }
        centres = face.map(&:first)
        cuts = divisions(face + other + offsets, centres, radius)
        cuts.each_cons(2).any? do |west, east|
          x = (west + east) / 2.0
          next false unless west < x && x < east

          shared = shared_spans(face, other, x)
          next false if shared.empty?

          heights = crossings_y(offsets, x) + centres.flat_map { |cx, cy| chord(cy, x - cx, radius) }
          shared.any? { |low, high| deep_span?(face, radius, x, low, high, heights) }
        end
      end

      def deep_span?(face, radius, x, low, high, heights)
        inside = heights.select { |y| low < y && y < high }
        [low, *inside.sort, high].each_cons(2).any? do |bottom, top|
          point = [x, (bottom + top) / 2.0]
          face.all? do |from, to|
            near = PolygonOverlay.nearest_on(point, from, to)
            Math.hypot(point[0] - near[0], point[1] - near[1]) > radius
          end
        end
      end

      # Inside is on the left, including at hole edges.
      def inward((from, to), radius)
        dx = to[0] - from[0]
        dy = to[1] - from[1]
        length = Math.hypot(dx, dy)
        return if length.zero?

        [from, to].map { |x, y| [x - (radius * dy / length), y + (radius * dx / length)] }
      end

      # Cut at every start, end and crossing. Between consecutive x values the curves
      # keep their vertical order, so one interior point per cell decides the whole cell.
      def divisions(segments, centres, radius)
        cuts = segments.flatten(1).map(&:first)
        segments.combination(2) do |a, b|
          point = PolygonOverlay.crossing(a, b)
          cuts << point.first if point
        end
        centres.each do |x, y|
          cuts.push(x - radius, x + radius)
          segments.each { |edge| cuts.concat(line_circle_x(edge, x, y, radius)) }
        end
        centres.combination(2) { |a, b| cuts.concat(circle_crossings_x(a, b, radius)) }
        cuts.uniq.sort
      end

      # Equal circles meet on the perpendicular bisector of their centres.
      def circle_crossings_x((x, y), (other_x, other_y), radius)
        dx = (other_x - x) / 2.0
        dy = (other_y - y) / 2.0
        half = Math.hypot(dx, dy)
        return [] if half.zero? || half > radius

        reach = dy / half * Math.sqrt((radius**2) - (half**2))
        [x + dx - reach, x + dx + reach]
      end

      # Resolve the centre in the edge's frame. The chord lies along the edge.
      def line_circle_x(((x0, y0), (x1, y1)), cx, cy, radius)
        length = Math.hypot(x1 - x0, y1 - y0)
        return [] if length.zero?

        u = (x1 - x0) / length
        v = (y1 - y0) / length
        across = ((cy - y0) * u) - ((cx - x0) * v)
        chord(0.0, across, radius).map { |along| cx + (v * across) + (u * along) }
      end

      def chord(centre, offset, radius)
        return [] if offset.abs > radius

        half = Math.sqrt((radius**2) - (offset**2))
        [centre - half, centre + half]
      end

      def shared_spans(face, other, x)
        a, b = [face, other].map { |edges| crossings_y(edges, x).sort.each_slice(2).to_a }
        a.product(b).filter_map do |(low, high), (bottom, top)|
          start = [low, bottom].max
          finish = [high, top].min
          [start, finish] if start < finish
        end
      end

      def crossings_y(edges, x)
        edges.filter_map do |(x0, y0), (x1, y1)|
          next if (x0 > x) == (x1 > x)

          y0 + ((y1 - y0) * ((x - x0) / (x1 - x0)))
        end
      end

      private_class_method :penetrates?, :deep_span?, :inward, :divisions, :circle_crossings_x,
                           :line_circle_x, :chord, :shared_spans, :crossings_y
    end
  end
end
