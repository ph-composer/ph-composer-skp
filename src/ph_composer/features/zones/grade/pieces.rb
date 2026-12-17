# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # One wall's outline split by its grade line. Pure, in the wall's [u, w] metres (WallLine::Basis).
      #
      # The outline is cut into upright strips at every corner of the outline, every point of the line and
      # every place the line crosses an edge. Inside one strip each edge and the line are straight, so the
      # strip is a stack of trapezoids, each wholly below the line or wholly above it. Trapezoids on one side
      # that share an upright edge are one piece. This takes outlines that are not convex, lines with steps
      # and holes: a hole is a gap in the stack like any outside notch.
      #
      # A piece under Overlap::MINIMUM_AREA_M2, or thinner than Overlap::MINIMUM_WIDTH_M, is not cut off: it
      # changes side and joins its neighbour, the smallest first, until none is left. That is the part of the
      # line that bounded it dropped.
      module Pieces
        # `kind` is :below (wholly Ground), :above (wholly Outdoors), :cut, or :hole_crossed when the line runs
        # through a hole in the wall. `below` and `above` are shapes, each its loops of [u, w] points with the
        # outer loop first and counter-clockwise. `line_m` is the length of the cut between them.
        Result = Struct.new(:kind, :below, :above, :below_area_m2, :above_area_m2, :line_m, keyword_init: true)
        # One trapezoid of one strip: its upright sides at `a` and `b`, its lower and upper edge at each.
        Cell = Struct.new(:a, :b, :low_a, :low_b, :high_a, :high_b, :side, :slab, :pair, keyword_init: true) do
          def area_m2
            (b - a) * ((high_a - low_a) + (high_b - low_b)) / 2.0
          end

          def thickness_m
            [high_a - low_a, high_b - low_b].max
          end
        end
        # One edge of the outline, its ends ordered by u.
        Edge = Struct.new(:start, :finish, :hole, keyword_init: true) do
          def w_at(u_m)
            return start[1] if finish[0] == start[0]

            start[1] + ((finish[1] - start[1]) * (u_m - start[0]) / (finish[0] - start[0]))
          end
        end

        EPSILON_M = 1.0e-7
        # How far beside a step its riser is read against a hole.
        BESIDE_M = 1.0e-6

        module_function

        # `loops` is the wall outline, outer loop first; `line` the grade line, left to right.
        def call(loops, line)
          edges = outline_edges(loops)
          cells, crossed = cells(edges, line, stops(loops, edges, line))
          crossed ||= riser_through_hole?(edges, line)
          settle_small_pieces(cells)
          below_area = cells.select { |cell| cell.side == :below }.sum(&:area_m2)
          above_area = cells.select { |cell| cell.side == :above }.sum(&:area_m2)
          whole = [loops.map(&:dup)]
          if below_area <= 0.0
            return Result.new(:kind => :above, :below => [], :above => whole, :below_area_m2 => 0.0,
                              :above_area_m2 => above_area, :line_m => 0.0)
          end
          if above_area <= 0.0
            return Result.new(:kind => :below, :below => whole, :above => [], :below_area_m2 => below_area,
                              :above_area_m2 => 0.0, :line_m => 0.0)
          end

          below, below_perimeter = shapes(cells, :below)
          above, above_perimeter = shapes(cells, :above)
          line_m = (below_perimeter + above_perimeter - loops.sum { |loop| perimeter(loop) }) / 2.0
          Result.new(:kind => crossed ? :hole_crossed : :cut, :below => below, :above => above,
                     :below_area_m2 => below_area, :above_area_m2 => above_area, :line_m => [line_m, 0.0].max)
        end

        # Every edge that is not upright, tagged with whether it bounds a hole.
        def outline_edges(loops)
          loops.each_with_index.flat_map do |loop, index|
            loop.zip(loop.rotate).filter_map do |from, to|
              next if (to[0] - from[0]).abs <= ROUNDOFF_M

              start, finish = [from, to].sort_by(&:first)
              Edge.new(:start => start, :finish => finish, :hole => index.positive?)
            end
          end
        end

        # The u of every strip boundary inside the outline's extent.
        def stops(loops, edges, line)
          low, high = loops.first.map(&:first).minmax
          found = loops.flatten(1).map(&:first) + line.map(&:first)
          line.each_cons(2) do |from, to|
            next if to[0] - from[0] <= ROUNDOFF_M

            edges.each do |edge|
              u_m = crossing_u(from, to, edge)
              found << u_m if u_m
            end
          end
          found.select { |u_m| u_m.between?(low, high) }.sort.each_with_object([]) do |u_m, kept|
            kept << u_m if kept.empty? || u_m - kept.last > ROUNDOFF_M
          end
        end

        def crossing_u(from, to, edge)
          low = [from[0], edge.start[0]].max
          high = [to[0], edge.finish[0]].min
          return nil if high - low <= ROUNDOFF_M

          line_low = from[1] + ((to[1] - from[1]) * (low - from[0]) / (to[0] - from[0]))
          line_high = from[1] + ((to[1] - from[1]) * (high - from[0]) / (to[0] - from[0]))
          gap_low = line_low - edge.w_at(low)
          gap_high = line_high - edge.w_at(high)
          return nil unless (gap_low.negative? && gap_high.positive?) || (gap_low.positive? && gap_high.negative?)

          low + ((high - low) * gap_low / (gap_low - gap_high))
        end

        # The trapezoids of every strip, each on its side of the line, and whether the line runs through a hole.
        def cells(edges, line, stops)
          crossed = false
          cells = []
          stops.each_cons(2).with_index do |(a, b), slab|
            middle = (a + b) / 2.0
            spanning = edges.select { |edge| edge.start[0] <= a + ROUNDOFF_M && edge.finish[0] >= b - ROUNDOFF_M }
                            .sort_by { |edge| edge.w_at(middle) }
            line_a, line_b, line_middle = line_heights(line, a, b)
            spanning.each_slice(2).each_with_index do |(low, high), index|
              next unless high

              crossed ||= hole_crossed?(high, spanning[(2 * index) + 2], line_middle, middle)
              cells.concat(stack(a, b, slab, low, high, line_a, line_b, line_middle, middle))
            end
          end
          [cells, crossed]
        end

        # Whether the line runs through the gap above `high`, which is a hole when `high` bounds one.
        def hole_crossed?(high, next_low, line_middle, middle)
          return false unless high.hole && next_low

          line_middle > high.w_at(middle) + EPSILON_M && line_middle < next_low.w_at(middle) - EPSILON_M
        end

        # Whether a step in the line rises through a hole: just left of the step and just right of it, the riser
        # overlaps a stretch of the hole's inside. Reading beside the step, never at it, counts a riser through
        # a hole's corners, and leaves out one that only runs along a hole's upright side.
        def riser_through_hole?(edges, line)
          holes = edges.select(&:hole)
          line.each_cons(2).any? do |from, to|
            next false unless (to[0] - from[0]).abs <= ROUNDOFF_M

            low, high = [from[1], to[1]].minmax
            [from[0] - BESIDE_M, from[0] + BESIDE_M].all? { |u_m| hole_overlaps?(holes, u_m, low, high) }
          end
        end

        # Whether the holes' inside at `u` overlaps low..high by more than EPSILON_M.
        def hole_overlaps?(holes, u_m, low, high)
          crossing = holes.select { |edge| edge.start[0] < u_m && edge.finish[0] > u_m }.map { |edge| edge.w_at(u_m) }
          crossing.sort.each_slice(2).any? do |hole_low, hole_high|
            hole_high && [high, hole_high].min - [low, hole_low].max > EPSILON_M
          end
        end

        # The line's height just right of `a`, just left of `b` and at their middle. At a step the line has two
        # heights at one u, and the strip on each side takes its own.
        def line_heights(line, a, b)
          segment = line.each_cons(2).find do |from, to|
            to[0] - from[0] > ROUNDOFF_M && from[0] <= a + ROUNDOFF_M && to[0] >= b - ROUNDOFF_M
          end
          unless segment
            level = (a + b) / 2.0 <= line.first[0] ? line.first[1] : line.last[1]
            return [level, level, level]
          end

          from, to = segment
          at = ->(u_m) { from[1] + ((to[1] - from[1]) * (u_m - from[0]) / (to[0] - from[0])) }
          [at.call(a), at.call(b), at.call((a + b) / 2.0)]
        end

        # One trapezoid of a strip, split by the line where it runs through it.
        def stack(a, b, slab, low, high, line_a, line_b, line_middle, middle)
          low_a = low.w_at(a)
          low_b = low.w_at(b)
          high_a = high.w_at(a)
          high_b = high.w_at(b)
          whole = { :a => a, :b => b, :low_a => low_a, :low_b => low_b, :high_a => high_a, :high_b => high_b,
                    :slab => slab }
          return [Cell.new(**whole, :side => :below)] if line_middle >= high.w_at(middle) - EPSILON_M
          return [Cell.new(**whole, :side => :above)] if line_middle <= low.w_at(middle) + EPSILON_M

          cut_a = line_a.clamp(low_a, high_a)
          cut_b = line_b.clamp(low_b, high_b)
          below = Cell.new(**whole, :high_a => cut_a, :high_b => cut_b, :side => :below)
          above = Cell.new(**whole, :low_a => cut_a, :low_b => cut_b, :side => :above)
          below.pair = above
          above.pair = below
          [below, above]
        end

        # Small pieces change side, the smallest first, one at a time, until none is left. A piece with no
        # neighbour on the other side is the whole wall on its side and stays.
        def settle_small_pieces(cells)
          cells.length.times do
            small = pieces(cells).select { |piece| too_small?(piece) && bordered?(cells, piece) }
            break if small.empty?

            piece = small.min_by { |members| members.sum(&:area_m2) }
            side = piece.first.side == :below ? :above : :below
            piece.each { |cell| cell.side = side }
          end
        end

        def too_small?(piece)
          # A piece exactly at a limit passes: the subtraction that measures it is only good to roundoff.
          return true if piece.sum(&:area_m2) < Overlap::MINIMUM_AREA_M2 - ROUNDOFF_M

          width_u = piece.map(&:b).max - piece.map(&:a).min
          thinnest = Overlap::MINIMUM_WIDTH_M - ROUNDOFF_M
          width_u < thinnest || piece.map(&:thickness_m).max < thinnest
        end

        def bordered?(cells, piece)
          piece.any? { |cell| cell.pair && cell.pair.side != cell.side } ||
            cells.any? { |other| other.side != piece.first.side && piece.any? { |cell| beside?(cell, other) } }
        end

        # The cells of each piece: cells on one side joined where they share an upright edge, or where they are
        # the two halves of one trapezoid.
        def pieces(cells)
          parent = cells.to_h { |cell| [cell, cell] }.compare_by_identity
          find = lambda do |cell|
            parent[cell] = find.call(parent[cell]) unless parent[cell].equal?(cell)
            parent[cell]
          end
          by_slab = cells.group_by(&:slab)
          cells.each do |cell|
            join = by_slab.fetch(cell.slab + 1, []).select { |other| other.side == cell.side && beside?(cell, other) }
            join << cell.pair if cell.pair && cell.pair.side == cell.side
            join.each { |other| parent[find.call(other)] = find.call(cell) }
          end
          cells.group_by { |cell| find.call(cell) }.values
        end

        # Whether two cells in neighbouring strips share an upright edge of some length.
        def beside?(left, right)
          left, right = right, left if right.slab < left.slab
          return false unless right.slab == left.slab + 1

          [left.high_b, right.high_a].min - [left.low_b, right.low_a].max > EPSILON_M
        end

        # Each piece on `side` as its loops, with the total length of their edges.
        def shapes(cells, side)
          total = 0.0
          shapes = pieces(cells).select { |piece| piece.first.side == side }.map do |piece|
            edges = boundary(piece)
            total += edges.sum { |from, to| Math.hypot(to[0] - from[0], to[1] - from[1]) }
            loops = chain(edges).map { |loop| without_straight_points(loop) }
            loops.sort_by { |loop| -signed_area(loop) }
          end
          [shapes, total]
        end

        # The piece's outline edges, counter-clockwise: every cell's sides, less what two cells of the piece share.
        def boundary(piece)
          sloped = Hash.new(0)
          upright = Hash.new { |hash, key| hash[key] = [] }
          piece.each do |cell|
            sloped[[[cell.a, cell.low_a], [cell.b, cell.low_b]]] += 1 if cell.b > cell.a
            sloped[[[cell.b, cell.high_b], [cell.a, cell.high_a]]] += 1 if cell.b > cell.a
            upright[cell.b] << [cell.low_b, cell.high_b, 1]
            upright[cell.a] << [cell.low_a, cell.high_a, -1]
          end
          kept = sloped.each_with_object([]) do |((from, to), count), found|
            reverse = sloped.fetch([to, from], 0)
            (count - reverse).times { found << [from, to] } if count > reverse && from != to
          end
          kept + upright.flat_map { |u_m, spans| upright_edges(u_m, spans) }
        end

        # What is left of the upright sides at one u once each span going up cancels one going down.
        def upright_edges(u_m, spans)
          levels = spans.flat_map { |low, high, _direction| [low, high] }.sort.uniq
          levels.each_cons(2).filter_map do |low, high|
            next if high - low <= EPSILON_M

            net = spans.sum { |from, to, direction| from <= low + EPSILON_M && to >= high - EPSILON_M ? direction : 0 }
            if net.positive?
              [[u_m, low], [u_m, high]]
            elsif net.negative?
              [[u_m, high], [u_m, low]]
            end
          end
        end

        # Directed edges joined end to end into closed loops.
        def chain(edges)
          key = ->(point) { point.map { |value| (value / EPSILON_M).round } }
          outgoing = edges.group_by { |from, _to| key.call(from) }
          loops = []
          until outgoing.empty?
            start_key, list = outgoing.first
            edge = list.shift
            outgoing.delete(start_key) if list.empty?
            loop = [edge[0]]
            current = edge[1]
            until key.call(current) == start_key
              loop << current
              list = outgoing[key.call(current)]
              break unless list

              edge = list.shift
              outgoing.delete(key.call(current)) if list.empty?
              current = edge[1]
            end
            loops << loop if loop.length >= 3
          end
          loops
        end

        def without_straight_points(loop)
          loop.each_with_index.reject do |point, index|
            before = loop[index - 1]
            after = loop[(index + 1) % loop.length]
            cross = ((point[0] - before[0]) * (after[1] - point[1])) - ((point[1] - before[1]) * (after[0] - point[0]))
            cross.abs <= EPSILON_M * EPSILON_M * 100
          end.map(&:first)
        end

        def signed_area(loop)
          loop.zip(loop.rotate).sum { |from, to| (from[0] * to[1]) - (to[0] * from[1]) } / 2.0
        end

        def perimeter(loop)
          loop.zip(loop.rotate).sum { |from, to| Math.hypot(to[0] - from[0], to[1] - from[1]) }
        end
      end
    end
  end
end
