# frozen_string_literal: true

module PhComposer
  module Spaces
    # Pure: whether a Space is drawn off to the side of its Zone, which export allows and the report
    # names in one line. A Space is outside when any point of its Floor Segments' outer loops falls outside the
    # plan rectangle around its Zone's own Faces, by more than the tolerance. Points are world metres.
    #
    # The tolerance is a wall's thickness, because a Zone may be drawn to one side of its walls and a Space to the
    # other: the thickest Assembly on the Zone's Wall Faces, or DEFAULT_WALL_M where none is known.
    module Extents
      DRAWING_TOLERANCE_M = 0.01
      DEFAULT_WALL_M = 0.5

      module_function

      def outside?(space_points, zone_points, wall_m)
        outside_bounds?(space_points, bounds(zone_points), wall_m)
      end

      # The plan rectangle around `zone_points` as [min_x, max_x, min_y, max_y], or nil for no points: computed
      # once, so many Spaces can be measured against one Zone.
      def bounds(zone_points)
        return nil if zone_points.empty?

        xs = zone_points.map { |point| point[0] }
        ys = zone_points.map { |point| point[1] }
        [xs.min, xs.max, ys.min, ys.max]
      end

      # `wall_m` is the Zone's wall thickness, or nil when it is not known.
      def outside_bounds?(space_points, bounds, wall_m)
        return false if space_points.empty? || bounds.nil?

        tolerance = DRAWING_TOLERANCE_M + (wall_m || DEFAULT_WALL_M)
        min_x, max_x, min_y, max_y = bounds
        space_points.any? do |x, y, _z|
          x < min_x - tolerance || x > max_x + tolerance || y < min_y - tolerance || y > max_y + tolerance
        end
      end
    end
  end
end
