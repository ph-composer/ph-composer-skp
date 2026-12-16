# frozen_string_literal: true

module PhComposer
  module Zones
    # Pure: the lines that cut a Face along several outlines, each drawn once. Points are [x, y, z] metres.
    #
    # Regions that touch share a side, or part of one, and SketchUp does not merge a side drawn over one
    # that is there (context/SKETCHUP_HOST_BEHAVIOR.md, "Cutting one Face into regions that touch"). So
    # every outline is broken at every corner that lies on it, of any outline or of the Face, and a
    # stretch that two outlines share, or that runs along the Face's own boundary, is drawn once or not
    # at all.
    module CutLines
      module_function

      # [from, to] pairs, in the order of the outlines. `boundary_loops_m` is every loop of the Face.
      # Points closer than `tolerance_m` are one point; the Face's own corner is the one that stays.
      def call(outlines_m, boundary_loops_m, tolerance_m)
        points = distinct_points((boundary_loops_m + outlines_m).flatten(1), tolerance_m)
        boundary = stretches(boundary_loops_m, points, tolerance_m)
        (stretches(outlines_m, points, tolerance_m) - boundary).map { |pair| pair.map { |index| points[index] } }
      end

      def distinct_points(points, tolerance_m)
        points.each_with_object([]) do |point, distinct|
          distinct << point unless distinct.any? { |known| distance(known, point) <= tolerance_m }
        end
      end

      # Every side of every loop, broken at each point on it, as pairs of indices into `points`. A pair
      # is in index order whichever way its side ran, so a shared stretch is the same pair.
      def stretches(loops, points, tolerance_m)
        sides = loops.flat_map { |loop| loop.zip(loop.rotate) }
        sides.flat_map do |from, to|
          on_side = points.each_index.select { |index| distance_to_side(points[index], from, to) <= tolerance_m }
          on_side.sort_by { |index| distance(from, points[index]) }.each_cons(2).map(&:sort)
        end.uniq
      end

      def distance_to_side(point, from, to)
        run = Vector3.subtract(to, from)
        length_squared = Vector3.dot(run, run)
        return distance(point, from) if length_squared.zero?

        along = (Vector3.dot(Vector3.subtract(point, from), run) / length_squared).clamp(0.0, 1.0)
        distance(point, from.zip(run).map { |start, step| start + (step * along) })
      end

      def distance(from, to)
        Vector3.length(Vector3.subtract(to, from))
      end

      private_class_method :distinct_points, :stretches, :distance_to_side, :distance
    end
  end
end
