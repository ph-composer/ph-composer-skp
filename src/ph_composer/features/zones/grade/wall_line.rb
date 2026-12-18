# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # The grade line on one wall, in the wall's own plane. Pure, in metres.
      #
      # A wall is measured in a basis of its own: `u` runs level along the wall and `w` up its face, both in its
      # plane, so an upright wall's `w` is height and its `u` is distance along it in plan. The line is a list of
      # [u, w] points left to right. Two points at one `u` are a step: the surface rises or falls straight there.
      module WallLine
        Basis = Struct.new(:origin, :u, :w, :normal, keyword_init: true) do
          def project(point)
            offset = Vector3.subtract(point, origin)
            [Vector3.dot(offset, u), Vector3.dot(offset, w)]
          end

          def unproject(point_uw)
            origin.each_index.map { |axis| origin[axis] + (u[axis] * point_uw[0]) + (w[axis] * point_uw[1]) }
          end
        end

        # `status` is :ok, or why there is no line: :surface_missing, :surface_ambiguous or :wall_leans.
        Result = Struct.new(:status, :basis, :points, keyword_init: true) do
          def ok?
            status == :ok
          end
        end

        UP = [0.0, 0.0, 1.0].freeze

        module_function

        # The line `surface` draws on the wall whose world loops (outer first) and unit normal are given.
        def call(loops_m:, normal:, surface:)
          basis = basis(normal, loops_m.fetch(0).fetch(0))
          return Result.new(:status => :wall_leans, :basis => basis, :points => []) unless basis

          u_min, u_max = loops_m.fetch(0).map { |point| basis.project(point)[0] }.minmax
          if surface.flat?
            w_m = (surface.height_m - basis.origin[2]) / basis.w[2]
            return Result.new(:status => :ok, :basis => basis, :points => [[u_min, w_m], [u_max, w_m]])
          end
          return Result.new(:status => :wall_leans, :basis => basis, :points => []) unless upright?(normal)

          status, points = surface_line(basis, surface, u_min, u_max)
          Result.new(:status => status, :basis => basis, :points => points ? simplify(points) : [])
        end

        # The wall's basis, or nil for a wall too near level to say which way is up its face.
        def basis(normal, origin)
          across = Vector3.cross(UP, normal)
          length = Vector3.length(across)
          return nil if length < 1.0e-6

          u = across.map { |value| value / length }
          Basis.new(:origin => origin, :u => u, :w => Vector3.cross(normal, u), :normal => normal)
        end

        def upright?(normal)
          normal[2].abs <= Math.sin(WALL_UPRIGHT_DEGREES * Math::PI / 180.0)
        end

        # The grade's height on the line at `u`: the higher side at a step, so a point at a step counts as
        # below it. The line is held level beyond its ends.
        def height_at(points, u_m)
          return points.first[1] if u_m <= points.first[0]
          return points.last[1] if u_m >= points.last[0]

          values = points.each_cons(2).filter_map do |(u0, w0), (u1, w1)|
            next unless u_m.between?(u0, u1)

            u1 == u0 ? [w0, w1].max : w0 + ((w1 - w0) * (u_m - u0) / (u1 - u0))
          end
          values.max
        end

        # The line's highest point from `u_min` to `u_max`: at either end or at a point of the line between them.
        def highest_between(points, u_min, u_max)
          inside = points.select { |u_m, _w_m| u_m > u_min && u_m < u_max }.map(&:last)
          (inside + [height_at(points, u_min), height_at(points, u_max)]).max
        end

        # The surface's heights along the foot of an upright wall. The wall's plan line is cut at every triangle
        # edge it crosses; each length between takes its heights from the one triangle under its middle.
        def surface_line(basis, surface, u_min, u_max)
          start = basis.unproject([u_min, 0.0])
          finish = basis.unproject([u_max, 0.0])
          near = surface.triangles_near(PlanGrid.box([start, finish], HEIGHT_TOLERANCE_M))
          stops = breaks(start, finish, near).map { |t| u_min + (t * (u_max - u_min)) }
          points = []
          stops.each_cons(2) do |u0, u1|
            heights = lengths_heights(basis, surface, near, u0, u1)
            return [heights, nil] if heights.is_a?(Symbol)

            add_length(points, u0, u1, *heights)
          end
          [:ok, points.map { |u_m, z_m| [u_m, z_m - basis.origin[2]] }]
        end

        # The fractions along start..finish where a triangle edge crosses it, with both ends.
        def breaks(start, finish, triangles)
          crossings = triangles.flat_map do |triangle|
            corners = triangle.points
            corners.zip(corners.rotate).filter_map { |from, to| crossing(start, finish, from, to) }
          end
          stops = ([0.0, 1.0] + crossings).sort
          stops.each_with_object([]) do |t, kept|
            kept << t if kept.empty? || (t - kept.last) * span(start, finish) > ROUNDOFF_M * 1000
          end.tap { |kept| kept[-1] = 1.0 }
        end

        def span(start, finish)
          [Math.hypot(finish[0] - start[0], finish[1] - start[1]), ROUNDOFF_M].max
        end

        # Where the plan segment from..to crosses start..finish, as a fraction of start..finish, or nil.
        def crossing(start, finish, from, to)
          dx = finish[0] - start[0]
          dy = finish[1] - start[1]
          ex = to[0] - from[0]
          ey = to[1] - from[1]
          denominator = (dx * ey) - (dy * ex)
          return nil if denominator.abs < 1.0e-12

          t = (((from[0] - start[0]) * ey) - ((from[1] - start[1]) * ex)) / denominator
          s = (((from[0] - start[0]) * dy) - ((from[1] - start[1]) * dx)) / denominator
          t if t.between?(0.0, 1.0) && s.between?(0.0, 1.0)
        end

        # The surface's height at both ends of one length, read from the triangle under its middle, or the
        # reason there is none. Triangles over one length are one surface only if they agree at both ends and the
        # middle: two planes that cross under the middle are two heights.
        def lengths_heights(basis, _surface, near, u0, u1)
          middle = basis.unproject([(u0 + u1) / 2.0, 0.0])
          under = covering(near, middle)
          return :surface_missing if under.empty?

          points = [u0, (u0 + u1) / 2.0, u1].map { |u_m| basis.unproject([u_m, 0.0]) }
          heights = under.map { |triangle| points.map { |point| triangle.z_at(point[0], point[1]) } }
          spread = heights.transpose.map { |values| values.max - values.min }.max
          return :surface_ambiguous if spread > HEIGHT_TOLERANCE_M

          [heights.first.first, heights.first.last]
        end

        # The triangles a point reads, by the rule `Surface#heights_at` states.
        def covering(triangles, point)
          distances = triangles.map { |triangle| [triangle, triangle.plan_distance(point[0], point[1])] }
          on = distances.select { |_triangle, distance| distance <= ROUNDOFF_M }
          on = distances.select { |_triangle, distance| distance <= HEIGHT_TOLERANCE_M } if on.empty?
          on.sort_by { |_triangle, distance| distance }.map(&:first)
        end

        # Joins one length to the line: where its start meets the last height, the line runs on; where it does
        # not, the line steps straight up or down.
        def add_length(points, u0, u1, z0, z1)
          points << [u0, z0] if points.empty? || (points.last[1] - z0).abs > HEIGHT_TOLERANCE_M
          points << [u1, z1]
        end

        # The line with each run between steps simplified to SIMPLIFY_TOLERANCE_M, keeping both ends and every
        # step, so neighbouring walls still meet at their shared corner.
        def simplify(points)
          runs = points.slice_when { |left, right| (right[0] - left[0]).abs <= ROUNDOFF_M }.to_a
          runs.flat_map { |run| reduce(run) }
        end

        # Douglas-Peucker on the height: a point stays when it lies further than the tolerance above or below
        # the straight line between the points kept on either side of it.
        def reduce(run)
          return run if run.length <= 2

          first = run.first
          last = run.last
          far_index = nil
          far = SIMPLIFY_TOLERANCE_M
          run.each_with_index.to_a[1...-1].each do |point, index|
            straight = first[1] + ((last[1] - first[1]) * (point[0] - first[0]) / (last[0] - first[0]))
            gap = (point[1] - straight).abs
            if gap > far
              far = gap
              far_index = index
            end
          end
          return [first, last] unless far_index

          reduce(run[0..far_index])[0...-1] + reduce(run[far_index..])
        end
      end
    end
  end
end
