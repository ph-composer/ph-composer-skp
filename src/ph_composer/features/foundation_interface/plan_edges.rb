# frozen_string_literal: true

module PhComposer
  module FoundationInterface
    # The edge arithmetic of the foundation suggestion, pure Ruby over world points in metres ([x, y, z]). "In plan"
    # means seen from above, z set aside. Two edges are the same line when each end of one is within TOLERANCE_M of
    # the other; a part of an edge is kept or dropped only when it is longer than that.
    module PlanEdges
      TOLERANCE_M = 0.001
      # Plan cells an edge is filed under, so an edge is compared only with edges near it rather than every edge.
      CELL_M = 2.0

      # A length of one floor's loop, directed so the floor lies on its left seen from above. `face` is the floor it
      # belongs to.
      Piece = Struct.new(:from, :to, :face, keyword_init: true) do
        def length_m
          PlanEdges.distance(from, to)
        end

        def plan_direction
          PlanEdges.unit([to[0] - from[0], to[1] - from[1]])
        end
      end

      # Edges filed by the plan cells their bounds cover.
      class Grid
        def initialize(pieces)
          @cells = Hash.new { |hash, key| hash[key] = [] }
          pieces.each { |piece| PlanEdges.cells(piece.from, piece.to).each { |cell| @cells[cell] << piece } }
        end

        # The filed edges whose cells `from`..`to` share.
        def near(from, to)
          PlanEdges.cells(from, to).flat_map { |cell| @cells.fetch(cell, []) }.uniq(&:object_id)
        end
      end

      module_function

      # Every edge of a floor's loops, directed so the floor is on the left seen from above: the outer loop runs
      # anticlockwise and each hole clockwise, whichever way the Face's normal points.
      def directed(face)
        face.loops_m.each_with_index.flat_map do |loop, index|
          anticlockwise = plan_area(loop).positive?
          points = (index.zero? ? anticlockwise : !anticlockwise) ? loop : loop.reverse
          points.each_with_index.map do |point, at|
            Piece.new(:from => point, :to => points[(at + 1) % points.length], :face => face)
          end
        end.reject { |piece| piece.length_m <= TOLERANCE_M }
      end

      # The parts of `piece` no edge in `grid` runs along in plan in the opposite direction.
      def unopposed(piece, grid)
        direction = piece.plan_direction
        runs = grid.near(piece.from, piece.to).filter_map do |other|
          next if other.equal?(piece) || dot(direction, other.plan_direction) >= 0

          plan_overlap(piece, other.from, other.to)
        end
        split(piece, runs, nil).filter_map { |part, covered| part unless covered }
      end

      # `piece` cut where the edges `edges` lie along it in 3D, each part with the edge over it or nil:
      # `[[part, edge_or_nil], ...]`. `edges` holds `[from, to, owner]`.
      def covered_by(piece, edges)
        runs = edges.filter_map do |from, to, owner|
          interval = line_overlap(piece, from, to)
          interval && [*interval, owner]
        end
        split(piece, runs.map { |start, finish, _owner| [start, finish] }, runs.map(&:last))
      end

      # Whether `left` and `right` share a length of edge in 3D.
      def shared_length?(left, right)
        !line_overlap(left, right.from, right.to).nil?
      end

      # The parameters along `piece` (0 at `from`, its length at `to`) that the segment `from`..`to` covers in
      # plan, or nil when it is not on the same line or covers no more than the tolerance. The overlap is found on
      # the flattened edge and scaled back to the piece's own length, so a sloped edge is cut where it should be.
      def plan_overlap(piece, from, to)
        flat = ->(point) { [point[0], point[1], 0.0] }
        start = flat.call(piece.from)
        finish = flat.call(piece.to)
        interval = overlap(start, finish, flat.call(from), flat.call(to))
        interval&.map { |at| at * piece.length_m / distance(start, finish) }
      end

      # The same in 3D.
      def line_overlap(piece, from, to)
        overlap(piece.from, piece.to, from, to)
      end

      def overlap(start, finish, from, to)
        length = distance(start, finish)
        return nil if length <= TOLERANCE_M
        return nil unless off_line(start, finish, from) <= TOLERANCE_M && off_line(start, finish, to) <= TOLERANCE_M

        direction = scale(subtract(finish, start), 1.0 / length)
        along = [from, to].map { |point| dot(subtract(point, start), direction) }.minmax
        low = [along[0], 0.0].max
        high = [along[1], length].min
        high - low > TOLERANCE_M ? [low, high] : nil
      end

      # `piece` cut at the ends of `runs` (parameter intervals along it). Each part comes with what covers it: with
      # `owners` nil, whether a run does; else the owner of the first run that covers it, or nil.
      def split(piece, runs, owners)
        length = piece.length_m
        cuts = ([0.0, length] + runs.flatten).map { |at| at.clamp(0.0, length) }.sort
        cuts = cuts.each_with_object([]) { |at, kept| kept << at if kept.empty? || at - kept.last > TOLERANCE_M }
        cuts[-1] = length
        cuts.each_cons(2).map do |start, finish|
          middle = (start + finish) / 2.0
          index = runs.index { |low, high| middle.between?(low, high) }
          cover = owners ? index && owners[index] : !index.nil?
          [Piece.new(:from => at(piece, start / length), :to => at(piece, finish / length), :face => piece.face),
           cover]
        end
      end

      def at(piece, fraction)
        piece.from.zip(piece.to).map { |low, high| low + ((high - low) * fraction) }
      end

      # The turn from `before`'s plan direction to `after`'s, in radians, positive anticlockwise: with the floor on
      # the left, positive at an outside corner.
      def turn(before, after)
        first = before.plan_direction
        second = after.plan_direction
        Math.atan2((first[0] * second[1]) - (first[1] * second[0]), dot(first, second))
      end

      # The signed plan area of a loop, positive when it runs anticlockwise seen from above.
      def plan_area(loop)
        loop.each_with_index.sum do |point, index|
          following = loop[(index + 1) % loop.length]
          (point[0] * following[1]) - (following[0] * point[1])
        end / 2.0
      end

      # The plan cells the bounds of `from`..`to`, widened by the tolerance, cover.
      def cells(from, to)
        xs = [from[0], to[0]].minmax
        ys = [from[1], to[1]].minmax
        columns = cell(xs[0] - TOLERANCE_M)..cell(xs[1] + TOLERANCE_M)
        rows = cell(ys[0] - TOLERANCE_M)..cell(ys[1] + TOLERANCE_M)
        columns.flat_map { |column| rows.map { |row| [column, row] } }
      end

      def cell(value)
        (value / CELL_M).floor
      end

      # How far `point` lies from the line through `start` and `finish`.
      def off_line(start, finish, point)
        direction = subtract(finish, start)
        offset = subtract(point, start)
        length = Math.sqrt(dot(direction, direction))
        cross = [(direction[1] * offset[2]) - (direction[2] * offset[1]),
                 (direction[2] * offset[0]) - (direction[0] * offset[2]),
                 (direction[0] * offset[1]) - (direction[1] * offset[0])]
        Math.sqrt(dot(cross, cross)) / length
      end

      def distance(left, right)
        offset = subtract(right, left)
        Math.sqrt(dot(offset, offset))
      end

      def subtract(left, right)
        left.zip(right).map { |a, b| a - b }
      end

      def scale(vector, factor)
        vector.map { |value| value * factor }
      end

      def dot(left, right)
        left.zip(right).sum { |a, b| a * b }
      end

      def unit(vector)
        length = Math.sqrt(dot(vector, vector))
        length.zero? ? vector : scale(vector, 1.0 / length)
      end
    end
  end
end
