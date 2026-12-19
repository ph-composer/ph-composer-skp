# frozen_string_literal: true

module PhComposer
  module Windows
    module Placement
      # Pure plane polygons in metres. Boundary contact is containment, while an overlap requires
      # positive area. Splitting candidate edges at host crossings handles concave hosts as well
      # as the rectangular case; corner-only tests would admit an opening across a recess.
      module Polygons
        TOLERANCE_M = FaceGeometry::QUANTUM_M

        module_function

        def contained?(candidate, boundary)
          c_len = candidate.length
          i = 0
          while i < c_len
            return false unless inside?(candidate[i], boundary)

            i += 1
          end

          b_len = boundary.length
          i = 0
          while i < c_len
            a = candidate[i]
            b = candidate[(i + 1) % c_len]
            cuts = nil
            j = 0
            while j < b_len
              c = boundary[j]
              d = boundary[(j + 1) % b_len]
              cuts = append_intersections(cuts, a, b, c, d)
              j += 1
            end
            if cuts
              cuts << 0.0
              cuts << 1.0
              cuts.sort!
              cuts.uniq!
              k = 0
              while k < cuts.length - 1
                fraction = (cuts[k] + cuts[k + 1]) / 2.0
                mid = [a[0] + (b[0] - a[0]) * fraction, a[1] + (b[1] - a[1]) * fraction]
                return false unless inside?(mid, boundary)

                k += 1
              end
            else
              mid = [a[0] + (b[0] - a[0]) * 0.5, a[1] + (b[1] - a[1]) * 0.5]
              return false unless inside?(mid, boundary)
            end
            i += 1
          end
          true
        end

        def overlap?(left, right)
          return true if any_sample_strictly_inside?(left, right)
          return true if any_sample_strictly_inside?(right, left)

          l_len = left.length
          r_len = right.length
          i = 0
          while i < l_len
            a = left[i]
            b = left[(i + 1) % l_len]
            j = 0
            while j < r_len
              c = right[j]
              d = right[(j + 1) % r_len]
              return true if divides?(a, b, c, d) && divides?(c, d, a, b)

              j += 1
            end
            i += 1
          end
          false
        end

        # Whether a corner of either polygon lies on the other's boundary. Crossings are `contained?`'s question.
        def contact?(left, right)
          any_corner_on_edge?(left, right) || any_corner_on_edge?(right, left)
        end

        def inside?(point, polygon, strict: false)
          px = point[0]
          py = point[1]
          inside = false
          n = polygon.length
          i = 0
          while i < n
            a = polygon[i]
            b = polygon[(i + 1) % n]
            ax = a[0]
            ay = a[1]
            bx = b[0]
            by = b[1]
            return !strict if on_edge_xy?(px, py, ax, ay, bx, by)

            if (ay > py) != (by > py)
              crossing = (bx - ax) * (py - ay) / (by - ay).to_f + ax
              inside = !inside if px < crossing
            end
            i += 1
          end
          inside
        end

        def on_edge_xy?(px, py, ax, ay, bx, by)
          dx = bx - ax
          dy = by - ay
          length = Math.hypot(dx, dy)
          turn = dx * (py - ay) - dy * (px - ax)
          return false unless turn.abs <= TOLERANCE_M * length

          min_x = ax < bx ? ax : bx
          max_x = ax > bx ? ax : bx
          return false unless px >= min_x - TOLERANCE_M && px <= max_x + TOLERANCE_M

          min_y = ay < by ? ay : by
          max_y = ay > by ? ay : by
          py >= min_y - TOLERANCE_M && py <= max_y + TOLERANCE_M
        end

        # Whether `c` and `d` lie on opposite sides of the line through `a` and `b`, each farther from it than
        # the tolerance: a jamb that passes a taller neighbour's by rounding only touches it.
        def divides?(a, b, c, d)
          abx = b[0] - a[0]
          aby = b[1] - a[1]
          margin = TOLERANCE_M * Math.hypot(abx, aby)
          t1 = abx * (c[1] - a[1]) - aby * (c[0] - a[0])
          t2 = abx * (d[1] - a[1]) - aby * (d[0] - a[0])
          right = t1 < t2 ? t1 : t2
          left = t1 < t2 ? t2 : t1
          right < -margin && left > margin
        end

        def append_intersections(cuts, a, b, c, d)
          abx = b[0] - a[0]
          aby = b[1] - a[1]
          cdx = d[0] - c[0]
          cdy = d[1] - c[1]
          determinant = abx * cdy - aby * cdx
          if determinant.zero?
            if on_edge_xy?(c[0], c[1], a[0], a[1], b[0], b[1])
              cuts ||= []
              cuts << parameter_xy(c[0], c[1], a[0], a[1], abx, aby)
            end
            if on_edge_xy?(d[0], d[1], a[0], a[1], b[0], b[1])
              cuts ||= []
              cuts << parameter_xy(d[0], d[1], a[0], a[1], abx, aby)
            end
            return cuts
          end

          acx = c[0] - a[0]
          acy = c[1] - a[1]
          inv_det = determinant.to_f
          along = (acx * cdy - acy * cdx) / inv_det
          across = (acx * aby - acy * abx) / inv_det
          if along >= 0.0 && along <= 1.0 && across >= 0.0 && across <= 1.0
            cuts ||= []
            cuts << along
          end
          cuts
        end

        def any_sample_strictly_inside?(source, target)
          n = source.length
          sum_x = 0.0
          sum_y = 0.0
          i = 0
          while i < n
            point = source[i]
            return true if inside?(point, target, :strict => true)

            sum_x += point[0]
            sum_y += point[1]
            i += 1
          end
          i = 0
          while i < n
            a = source[i]
            b = source[(i + 1) % n]
            mid = [a[0] + (b[0] - a[0]) * 0.5, a[1] + (b[1] - a[1]) * 0.5]
            return true if inside?(mid, target, :strict => true)

            i += 1
          end
          center = [sum_x / n.to_f, sum_y / n.to_f]
          inside?(center, source, :strict => true) && inside?(center, target, :strict => true)
        end

        def any_corner_on_edge?(points, polygon)
          p_len = points.length
          e_len = polygon.length
          i = 0
          while i < p_len
            px = points[i][0]
            py = points[i][1]
            j = 0
            while j < e_len
              a = polygon[j]
              b = polygon[(j + 1) % e_len]
              return true if on_edge_xy?(px, py, a[0], a[1], b[0], b[1])

              j += 1
            end
            i += 1
          end
          false
        end

        def parameter_xy(px, py, ax, ay, dx, dy)
          if dx.abs >= dy.abs
            dx.zero? ? 0.0 : (px - ax) / dx.to_f
          else
            dy.zero? ? 0.0 : (py - ay) / dy.to_f
          end
        end
        private_class_method :on_edge_xy?, :divides?, :append_intersections, :any_sample_strictly_inside?,
                             :any_corner_on_edge?, :parameter_xy
      end
    end
  end
end
