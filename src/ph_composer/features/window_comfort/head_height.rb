# frozen_string_literal: true

module PhComposer
  module WindowComfort
    # Pure: how high a lite's head is above the floor it stands on. Outlines are world metres with z up. Sill and head
    # are read from z and never from corner order, which a mirrored or turned Window changes.
    module HeadHeight
      # A floor counts when it is this near, in plan, the middle of the lite's bottom edge. It reaches across a wall
      # from a Window on its outer face to the floor inside.
      REACH_M = 1.0
      # A door or a low sill may be modelled this far below the finished floor.
      BELOW_FLOOR_M = 0.3
      # The host's noise in a coordinate. Heights are rounded to it, so a head drawn at 10 ft reads as exactly 10 ft.
      NOISE_M = 1.0e-6
      NOISE_DECIMALS = 6
      MAX_TILT_SINE = Math.sin(30.0 * Math::PI / 180.0)

      # One floor to measure from: its level and its outline and holes in plan, each a list of [x, y].
      Floor = Data.define(:level_m, :loops, :space_name)
      # `source` is typed, space_floor or zone_floor; `height_m` and `source` are nil when no floor was found.
      Measured = Data.define(:height_m, :source, :space_name, :crosses_floor) do
        def initialize(height_m: nil, source: nil, space_name: nil, crosses_floor: false)
          super
        end
      end

      module_function

      # A floor from its world loops, the outer one first. A floor is taken as level, at its outer loop's mean height.
      def floor(loops_m, space_name: nil)
        heights = loops_m.first.map { |point| point[2] }
        Floor.new(:level_m => heights.sum / heights.length, :space_name => space_name,
                  :loops => loops_m.map { |loop| loop.map { |x, y, _z| [x, y] } })
      end

      # The height above the Space floor under the lite, else above the Zone's own floor. A Zone's floor lies at or
      # below the finished floor, so that height reads the same or taller.
      def measure(outline_m, space_floors:, zone_floors:)
        return Measured.new unless outline_m

        above(outline_m, space_floors, "space_floor") || above(outline_m, zone_floors, "zone_floor") || Measured.new
      end

      # Whether the lite leans more than 30 degrees from upright.
      def sloped?(outline_m)
        x, y, z = normal(outline_m)
        length = Math.sqrt((x * x) + (y * y) + (z * z))
        length.positive? && z.abs / length > MAX_TILT_SINE + NOISE_M
      end

      def above(outline_m, floors, source)
        sill_m, head_m = outline_m.map { |point| point[2] }.minmax
        middle = bottom_middle(outline_m)
        # A floor at the head or over it is not one the lite stands on, however short the lite.
        near = floors.select do |floor|
          floor.level_m < head_m - NOISE_M && plan_distance_m(middle, floor.loops) <= REACH_M + NOISE_M
        end
        lifted_m = sill_m + BELOW_FLOOR_M + NOISE_M
        chosen = near.select { |floor| floor.level_m <= lifted_m }.max_by(&:level_m) || near.min_by(&:level_m)
        return nil unless chosen

        crosses = near.any? { |floor| floor.level_m > [lifted_m, chosen.level_m + NOISE_M].max }
        Measured.new(:height_m => (head_m - chosen.level_m).round(NOISE_DECIMALS), :source => source,
                     :space_name => chosen.space_name, :crosses_floor => crosses)
      end

      # The middle, in plan, of the edge lowest over its length.
      def bottom_middle(outline_m)
        from, to = edges(outline_m).min_by { |start, finish| start[2] + finish[2] }
        [(from[0] + to[0]) / 2.0, (from[1] + to[1]) / 2.0]
      end

      # 0 on the floor; from inside a hole, the distance to its edge.
      def plan_distance_m(point, loops)
        sides = loops.flat_map { |loop| edges(loop) }
        return 0.0 if sides.count { |from, to| ray_crosses?(point, from, to) }.odd?

        sides.map { |from, to| segment_distance_m(point, from, to) }.min
      end

      # Whether a ray from the point along +x meets the side, for the even-odd rule.
      def ray_crosses?(point, from, to)
        return false if (from[1] > point[1]) == (to[1] > point[1])

        point[0] < from[0] + ((to[0] - from[0]) * (point[1] - from[1]) / (to[1] - from[1]))
      end

      def segment_distance_m(point, from, to)
        dx = to[0] - from[0]
        dy = to[1] - from[1]
        squared = (dx * dx) + (dy * dy)
        along = squared.zero? ? 0.0 : (((point[0] - from[0]) * dx) + ((point[1] - from[1]) * dy)) / squared
        along = along.clamp(0.0, 1.0)
        Math.hypot(point[0] - from[0] - (along * dx), point[1] - from[1] - (along * dy))
      end

      # Newell's normal, which takes any planar outline in either direction.
      def normal(outline_m)
        edges(outline_m).each_with_object([0.0, 0.0, 0.0]) do |(from, to), sum|
          sum[0] += (from[1] - to[1]) * (from[2] + to[2])
          sum[1] += (from[2] - to[2]) * (from[0] + to[0])
          sum[2] += (from[0] - to[0]) * (from[1] + to[1])
        end
      end

      def edges(points)
        points.each_index.map { |index| [points[index], points[(index + 1) % points.length]] }
      end
      private_class_method :above, :bottom_middle, :plan_distance_m, :ray_crosses?, :segment_distance_m, :normal,
                           :edges
    end
  end
end
