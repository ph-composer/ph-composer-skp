# frozen_string_literal: true

module PhComposer
  module Zones
    # Pure: two flat shapes laid over each other, as the parts they share and the parts each keeps. A
    # shape is its loops of [x, y] metres, the outer loop first and then its holes; either may be
    # concave, and either winding is accepted.
    #
    # The result comes from the outlines, not from pieces of the inside: both outlines are cut where
    # they meet, each stretch is kept or dropped by which side of the other shape it lies on, and the
    # kept stretches are joined end to end. No internal line is ever made, so nothing downstream can
    # mistake one for a narrow place.
    module PolygonOverlay
      # Each part is a shape of its own: one counter-clockwise outer loop, then its clockwise holes.
      Parts = Struct.new(:shared, :left_rest, :right_rest, keyword_init: true)

      module_function

      # nil when the outlines cannot be joined into closed parts that add up to the originals.
      # Points closer than `tolerance_m` are one point, so it has to be roundoff, not a drawing tolerance.
      def call(left, right, tolerance_m)
        return apart(left, right) unless boxes_meet?(left.first, right.first)

        left_edges = directed_edges(left)
        right_edges = directed_edges(right)
        points = meeting_points(left_edges, right_edges, tolerance_m)
        sides = sort_stretches(stretches(left_edges, points, tolerance_m), right_edges,
                               stretches(right_edges, points, tolerance_m), left_edges, points)
        parts = sides.transform_values { |kept| join(kept, points) }
        return nil if parts.value?(nil)

        result = Parts.new(**parts)
        result if conserves_area?(result, left, right, tolerance_m)
      end

      def area(shape)
        shape.first.empty? ? 0.0 : signed_area(shape.first).abs - shape.drop(1).sum { |loop| signed_area(loop).abs }
      end

      # Whether two loops of one part touch, which pinches its inside to nothing at that point.
      def pinched?(shape, tolerance_m)
        shape.permutation(2).any? do |loop, other|
          loop.any? do |point|
            other.zip(other.rotate).any? { |from, to| distance(point, nearest_on(point, from, to)) <= tolerance_m }
          end
        end
      end

      # Whether the shape has an edge shorter than `width_m`, or comes closer than that to itself
      # across its own inside. A gap outside the shape, such as a narrow notch, is not a narrow place.
      def narrower_than?(shape, width_m)
        edges = shape.flat_map { |loop| loop.zip(loop.rotate) }
        return true if edges.any? { |from, to| distance(from, to) < width_m }

        shape.flatten(1).any? do |point|
          edges.any? do |from, to|
            next false if point == from || point == to

            near = nearest_on(point, from, to)
            distance(point, near) < width_m && inside?(midpoint(point, near), edges)
          end
        end
      end

      def apart(left, right)
        Parts.new(:shared => [], :left_rest => [left], :right_rest => [right])
      end

      def boxes_meet?(left, right)
        [0, 1].all? do |axis|
          low, high = left.map { |point| point[axis] }.minmax
          other_low, other_high = right.map { |point| point[axis] }.minmax
          low < other_high && other_low < high
        end
      end

      # Every edge, directed so that the inside of the shape is on its left.
      def directed_edges(shape)
        shape.each_with_index.flat_map do |loop, index|
          turned = signed_area(loop).positive? == index.zero? ? loop : loop.reverse
          turned.zip(turned.rotate)
        end
      end

      # Every corner of either shape and every crossing, with one entry for points that coincide.
      def meeting_points(left_edges, right_edges, tolerance_m)
        crossings = left_edges.flat_map { |edge| right_edges.filter_map { |other| crossing(edge, other) } }
        (left_edges.map(&:first) + right_edges.map(&:first) + crossings).each_with_object([]) do |point, points|
          points << point unless points.any? { |known| distance(known, point) <= tolerance_m }
        end
      end

      def crossing((from, to), (other_from, other_to))
        start = turn(other_from, other_to, from)
        finish = turn(other_from, other_to, to)
        return nil unless start * finish < 0.0 && turn(from, to, other_from) * turn(from, to, other_to) < 0.0

        along = start / (start - finish)
        [from[0] + ((to[0] - from[0]) * along), from[1] + ((to[1] - from[1]) * along)]
      end

      # Each edge cut at every point on it, as directed pairs of indices into `points`. Two edges that
      # run together come out as the same pairs, so coincidence is equality from here on.
      def stretches(edges, points, tolerance_m)
        edges.flat_map do |from, to|
          on_edge = points.each_index.select do |index|
            distance(points[index], nearest_on(points[index], from, to)) <= tolerance_m
          end
          on_edge.sort_by { |index| distance(from, points[index]) }.each_cons(2).to_a
        end
      end

      # Which stretches bound which part. Each shape's own boundary keeps its direction; the other
      # shape's boundary turns round where it bounds what was cut away.
      def sort_stretches(left, right_edges, right, left_edges, points)
        left_inside, left_outside = apart_by_side(left - right - reversed(right), right_edges, points)
        right_inside, right_outside = apart_by_side(right - left - reversed(left), left_edges, points)
        back_to_back = left & reversed(right)
        { :shared => left_inside + right_inside + (left & right),
          :left_rest => left_outside + reversed(right_inside) + back_to_back,
          :right_rest => right_outside + reversed(left_inside) + reversed(back_to_back) }
      end

      def apart_by_side(pairs, edges, points)
        pairs.partition { |from, to| inside?(midpoint(points[from], points[to]), edges) }
      end

      def reversed(pairs)
        pairs.map(&:reverse)
      end

      # The kept stretches as closed parts, or nil when one has no continuation.
      def join(pairs, points)
        onward = pairs.group_by(&:first).transform_values { |found| found.map(&:last) }
        loops = []
        until onward.empty?
          loop = trace(onward, points)
          return nil unless loop

          loops.concat(simple_loops(loop))
        end
        loops = loops.map { |ring| corners(ring.map { |index| points[index] }) }
        nest(loops.reject { |ring| ring.length < 3 })
      end

      # One closed walk, taken off `onward`. Where several stretches leave one point, the walk turns as
      # far left as it can, which keeps two parts that only touch at that point separate.
      def trace(onward, points)
        start, = onward.first
        walk = [start]
        previous = nil
        loop do
          here = walk.last
          choices = onward[here]
          return nil unless choices

          following = previous ? choices.min_by { |index| clockwise(points, previous, here, index) } : choices.first
          choices.delete_at(choices.index(following))
          onward.delete(here) if choices.empty?
          return walk if following == start

          previous = here
          walk << following
        end
      end

      # The clockwise angle at `here` from the way back to the way on, above zero and up to a full turn.
      def clockwise(points, previous, here, following)
        origin = points[here]
        back, onward = [previous, following].map do |index|
          Math.atan2(points[index][1] - origin[1], points[index][0] - origin[0])
        end
        angle = (back - onward) % (2 * Math::PI)
        angle.zero? ? 2 * Math::PI : angle
      end

      # A walk that passes a point twice is an outline and a hole touching it there.
      def simple_loops(walk)
        found = []
        path = []
        walk.each do |index|
          if (at = path.index(index))
            found << path.slice!(at..)
          end
          path << index
        end
        found << path
      end

      # The corner rule every full-outline comparison uses, on flat points.
      def corners(loop, &precision)
        FaceGeometry.outline_corners(loop.map { |x, y| [x, y, 0.0] }, &precision).map { |x, y, _z| [x, y] }
      end

      # Each hole goes to the smallest outline round it. A hole may touch that outline at a corner but
      # never along an edge, so the middle of any of its edges is strictly inside.
      def nest(loops)
        outers, holes = loops.partition { |loop| signed_area(loop).positive? }
        parts = outers.sort_by { |loop| signed_area(loop) }.map { |loop| [loop] }
        holes.each do |hole|
          middle = midpoint(hole[0], hole[1])
          owner = parts.find { |part| inside?(middle, part.first.zip(part.first.rotate)) }
          return nil unless owner

          owner << hole
        end
        parts
      end

      def conserves_area?(parts, left, right, tolerance_m)
        shared = parts.shared.sum { |part| area(part) }
        [[left, parts.left_rest], [right, parts.right_rest]].all? do |original, rest|
          perimeter = original.sum { |loop| loop.zip(loop.rotate).sum { |from, to| distance(from, to) } }
          (shared + rest.sum { |part| area(part) } - area(original)).abs <= 4 * tolerance_m * (perimeter + 1.0)
        end
      end

      # Even-odd count along +x, so holes need no case of their own.
      def inside?(point, edges)
        edges.count do |from, to|
          next false unless (from[1] > point[1]) != (to[1] > point[1])

          point[0] < from[0] + ((to[0] - from[0]) * (point[1] - from[1]) / (to[1] - from[1]))
        end.odd?
      end

      def nearest_on(point, from, to)
        run = [to[0] - from[0], to[1] - from[1]]
        length_squared = (run[0]**2) + (run[1]**2)
        return from if length_squared.zero?

        along = (((point[0] - from[0]) * run[0]) + ((point[1] - from[1]) * run[1])) / length_squared
        # Preserve an endpoint exactly when both incident edges name the same corner.
        return from if along <= 0.0
        return to if along >= 1.0

        [from[0] + (run[0] * along), from[1] + (run[1] * along)]
      end

      def turn(from, to, point)
        ((to[0] - from[0]) * (point[1] - from[1])) - ((to[1] - from[1]) * (point[0] - from[0]))
      end

      def signed_area(loop)
        origin = loop.first
        loop.zip(loop.rotate).sum { |from, to| turn(origin, from, to) } / 2.0
      end

      def midpoint(from, to)
        [(from[0] + to[0]) / 2.0, (from[1] + to[1]) / 2.0]
      end

      def distance(from, to)
        Math.hypot(to[0] - from[0], to[1] - from[1])
      end

      private_class_method :apart, :boxes_meet?, :meeting_points, :stretches,
                           :sort_stretches, :apart_by_side, :reversed, :join, :trace, :clockwise, :simple_loops,
                           :nest, :conserves_area?, :inside?, :turn, :signed_area,
                           :midpoint, :distance
    end
  end
end
