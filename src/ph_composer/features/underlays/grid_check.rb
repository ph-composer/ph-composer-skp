# frozen_string_literal: true

module PhComposer
  module Underlays
    # The grid check for one placed underlay, in metres, as plain numbers in and out (context/CONTRACTS.md,
    # "Underlays"). It reports and never moves a drawing.
    #
    # Each edge of the drawing goes through the fit's matrix (Fit::Result#matrix) into one plane of reference: plan
    # X and Y for a plan; for an upright drawing, the distance along its plane from the fit's origin and the
    # height. Each reference line is a line in that plane:
    #
    # - plan: every grid line, as drawn in plan; no height line.
    # - upright: each grid line that crosses the drawing's plane, as the upright line where it meets it, and every
    #   height line as a level line. A grid line within 5° of the plane is left out.
    #
    # Edges within 0.5° of a line with both ends within 300 mm of it are grouped by their offset from it, to 1 mm,
    # their lengths added up, and the group with the most is the run found, however near another one lies.
    module GridCheck
      ANGLE_TOLERANCE_DEG = 0.5
      REACH_M = 0.300
      BUCKET_M = 0.001
      AGREES_M = Fit::POINT_2_TOLERANCE_M
      ALONG_PLANE_DEG = 5.0
      RESULTS = %w[agrees off none].freeze

      # One reference line in the check's plane: a point on it, its unit direction, and what it came from.
      Line = Data.define(:kind, :label, :origin, :direction)

      # Keep the actual length-weighted offset and extent. Rounding is for grouping only, since
      # a 1.6 mm offset would round to 2 mm and change the verdict. Each edge is read just once.
      Run = Struct.new(:length, :moment, :first, :last, keyword_init: true) do
        def add(span, distance, from, to)
          self.length += span
          self.moment += span * distance
          self.first = [first, from, to].min
          self.last = [last, from, to].max
        end

        def offset_m
          moment / length
        end
      end
      ANGLE_SINE = Math.sin(ANGLE_TOLERANCE_DEG * Math::PI / 180.0)

      module_function

      # One row per reference line: `kind` ("grid" or "height"), `label`, `result` (RESULTS), `offset_m` (signed,
      # positive to the left of the line's direction; null when no line was found), `run_m`, the run found as
      # two Model points, and `line_m`, the reference line over the same stretch, or both null. `edges_m` is
      # anything that yields [[x, y], [x, y]] in the drawing Group's own coordinates to `each`, read once, so a
      # caller can stream a drawing's Edges without holding them; `grid` is the stored grid (Schema::GRID).
      def check(kind:, matrix:, edges_m:, grid:)
        frame = Frame.new(kind, matrix)
        lines = frame.lines(grid)
        return [] if lines.empty?

        candidates = lines.map { |line| [line, {}] }
        edges_m.each do |edge|
          start = frame.project(edge.fetch(0))
          finish = frame.project(edge.fetch(1))
          candidates.each { |line, groups| collect(line, start, finish, groups) }
        end
        candidates.map { |line, groups| row(line, groups, frame) }
      end

      # Adds the edge's length to its offset group when it runs along `line` within reach.
      def collect(line, start, finish, groups)
        dx = finish[0] - start[0]
        dy = finish[1] - start[1]
        length = Math.hypot(dx, dy)
        return if length.zero?

        cross = (line.direction[0] * dy) - (line.direction[1] * dx)
        return if cross.abs > ANGLE_SINE * length

        near = offset(line, start)
        far = offset(line, finish)
        return if near.abs > REACH_M + Fit::EPSILON || far.abs > REACH_M + Fit::EPSILON

        distance = (near + far) / 2.0
        key = (distance / BUCKET_M).round
        from = position(line, start)
        run = groups[key] ||= Run.new(:length => 0.0, :moment => 0.0, :first => from, :last => from)
        run.add(length, distance, from, position(line, finish))
      end

      # Whether `grid` holds any line a drawing of `kind` is checked against: a plan is checked against grid lines
      # only. Answered before any Edge is read.
      def lines?(kind, grid)
        !grid.fetch("lines").empty? || (kind != "plan" && !grid.fetch("heights").empty?)
      end

      # One drawing's result from its rows, worst first: `off` when any line is off, then `none` when any line was
      # not found, then `agrees`; `no_lines` when nothing was checked. `worst` is the row that decides it: the line
      # furthest off, or the first not found.
      def summary(rows)
        return { "result" => "no_lines", "worst" => nil } if rows.empty?

        off = rows.select { |row| row.fetch("result") == "off" }
        worst = off.max_by { |row| row.fetch("offset_m").abs } || rows.find { |row| row.fetch("result") == "none" }
        return { "result" => "agrees", "worst" => nil } unless worst

        { "result" => worst.fetch("result"), "worst" => worst.slice("kind", "label", "offset_m") }
      end

      def row(line, groups, frame)
        base = { "kind" => line.kind, "label" => line.label }
        return base.merge("result" => "none", "offset_m" => nil, "run_m" => nil, "line_m" => nil) if groups.empty?

        run = groups.values.max_by { |candidate| [candidate.length, -candidate.offset_m.abs] }
        distance = run.offset_m
        extent = [run.first, run.last].map { |along| frame.unproject(point_on(line, along, distance)) }
        reference = [run.first, run.last].map { |along| frame.unproject(point_on(line, along, 0.0)) }
        result = distance.abs <= AGREES_M + 1e-12 ? "agrees" : "off"
        base.merge("result" => result, "offset_m" => distance, "run_m" => extent, "line_m" => reference)
      end

      # Signed distance of `point` from `line`, positive to its left.
      def offset(line, point)
        ((line.direction[0] * (point[1] - line.origin[1])) - (line.direction[1] * (point[0] - line.origin[0])))
      end

      def position(line, point)
        (line.direction[0] * (point[0] - line.origin[0])) + (line.direction[1] * (point[1] - line.origin[1]))
      end

      def point_on(line, distance, offset_m)
        [line.origin[0] + (line.direction[0] * distance) - (line.direction[1] * offset_m),
         line.origin[1] + (line.direction[1] * distance) + (line.direction[0] * offset_m)]
      end

      # The plane the check works in, from the fit's matrix: plan X and Y, or for an upright drawing the distance
      # along `u` from the fit's origin and the height.
      class Frame
        def initialize(kind, matrix)
          @kind = kind
          @matrix = matrix.map(&:to_f)
          @origin = @matrix[12, 3]
          x_axis = @matrix[0, 3]
          length = Math.sqrt(x_axis.sum { |value| value * value })
          @u = x_axis.map { |value| value / length }
        end

        # A drawing point [x, y] in the check's plane.
        def project(point)
          x = point.fetch(0).to_f
          y = point.fetch(1).to_f
          model = [0, 1, 2].map { |row| (@matrix[row] * x) + (@matrix[4 + row] * y) + @matrix[12 + row] }
          return [model[0], model[1]] if @kind == "plan"

          [(@u[0] * (model[0] - @origin[0])) + (@u[1] * (model[1] - @origin[1])), model[2]]
        end

        # A point in the check's plane back in the Model.
        def unproject(point)
          return [point[0], point[1], @origin[2]] if @kind == "plan"

          [@origin[0] + (@u[0] * point[0]), @origin[1] + (@u[1] * point[0]), point[1]]
        end

        def lines(grid)
          grid_lines = grid.fetch("lines").filter_map { |line| grid_line(line) }
          return grid_lines if @kind == "plan"

          grid_lines + grid.fetch("heights").map do |height|
            Line.new("height", height.fetch("label"), [0.0, height.fetch("height_m").to_f], [1.0, 0.0])
          end
        end

        private

        def grid_line(line)
          start, finish = line.fetch("points_m").map { |point| point.map(&:to_f) }
          dx = finish[0] - start[0]
          dy = finish[1] - start[1]
          length = Math.hypot(dx, dy)
          direction = [dx / length, dy / length]
          return Line.new("grid", line.fetch("label"), start, direction) if @kind == "plan"

          crossing(line.fetch("label"), start, direction)
        end

        # Where a grid line meets the drawing's plane, as an upright line; nil within ALONG_PLANE_DEG of the plane.
        def crossing(label, start, direction)
          sine = (@u[0] * direction[1]) - (@u[1] * direction[0])
          return nil if sine.abs <= Math.sin(ALONG_PLANE_DEG * Math::PI / 180.0) + Fit::EPSILON

          # The plane's trace is origin + t·u; the grid line is start + s·direction.
          t = (((start[0] - @origin[0]) * direction[1]) - ((start[1] - @origin[1]) * direction[0])) / sine
          Line.new("grid", label, [t, 0.0], [0.0, 1.0])
        end
      end
    end
  end
end
