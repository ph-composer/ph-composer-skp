# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # The pieces of an earlier cut put back together, so a later grade cuts the whole wall again. Pure, in metres.
      #
      # `outline` joins the pieces' outlines: every side is broken at every corner on it, a stretch two pieces
      # share is the old line and goes, and the rest is chained into loops. One outer loop, with any holes inside
      # it, is the wall. Anything else (pieces that only meet at a corner, that overlap, or that are not in one
      # plane) is not one wall, and the pieces are taken as they stand.
      #
      # `sources` says whose record each new piece takes: the old piece on its side that it overlaps most. Where
      # two new pieces overlap the same old piece most, the larger overlap keeps the old Face id and the other is
      # a copy with a new one; an old piece no new piece takes loses its id (context/CONTRACTS.md, "Grade").
      module Rejoin
        # One new piece: `side` and `shape` index the plan's shapes, `member` the old piece whose record it takes,
        # and `keeps_id` whether it keeps that piece's Face id.
        Source = Struct.new(:side, :shape, :member, :keeps_id, keyword_init: true)
        # One old piece as `sources` reads it: its side and its loops in the wall's [u, w].
        Member = Struct.new(:side, :loops_uw, keyword_init: true)

        module_function

        # The joined loops, outer first, in world metres, or nil. `pieces` are FaceGeometry snapshots.
        def outline(pieces, tolerance_m)
          normal = pieces.first.normal
          return nil unless pieces.length > 1 && coplanar?(pieces, normal)

          points = distinct_points(pieces.flat_map { |piece| piece.loops_m.flatten(1) }, tolerance_m)
          counts = Hash.new(0)
          pieces.each do |piece|
            piece.loops_m.each_with_index do |loop, index|
              directed_sides(wound(loop, normal, index.zero?), points, tolerance_m).each { |side| counts[side] += 1 }
            end
          end
          sides = kept_sides(counts)
          loops = sides && chain(sides, points)
          loops && wall_loops(loops, pieces, normal, tolerance_m)
        end

        # A Source for each new shape, the shapes below first. `below` and `above` are the new shapes, each its
        # loops in [u, w]; `members` the old pieces.
        def sources(below, above, members)
          found = { "below" => below, "above" => above }.flat_map do |side, shapes|
            shapes.each_with_index.map do |loops_uw, shape|
              overlaps = members.map { |member| shared_area(loops_uw, member.loops_uw) }
              member = source_member(members, overlaps, side)
              [Source.new(:side => side, :shape => shape, :member => member, :keeps_id => false), overlaps[member]]
            end
          end
          found.group_by { |source, _overlap| source.member }.each_value do |claims|
            claims.max_by { |_source, overlap| overlap }.first.keeps_id = true
          end
          found.map(&:first)
        end

        # The old piece on `side` the new shape overlaps most. A shape that overlaps none on its side takes the piece
        # it overlaps most on the other; failing that, the largest piece on its side, or of all.
        def source_member(members, overlaps, side)
          on_side = members.each_index.select { |index| members[index].side == side }
          pool = on_side.select { |index| overlaps[index].positive? }
          pool = members.each_index.select { |index| overlaps[index].positive? } if pool.empty?
          pool = on_side if pool.empty?
          pool = members.each_index.to_a if pool.empty?
          pool.max_by { |index| [overlaps[index], area(members[index].loops_uw)] }
        end

        def coplanar?(pieces, normal)
          offset = pieces.first.plane_offset_m
          on_plane = ->(point) { (Vector3.dot(point, normal) - offset).abs <= Adjacency::PLANE_TOLERANCE_M }
          pieces.all? { |piece| Vector3.dot(piece.normal, normal) > 1.0 - 1.0e-6 && piece.outer_loop.all?(&on_plane) }
        end

        def distinct_points(points, tolerance_m)
          points.each_with_object([]) do |point, distinct|
            distinct << point unless distinct.any? { |known| distance(known, point) <= tolerance_m }
          end
        end

        # An outer loop turning with the normal, or a hole turning against it.
        def wound(loop, normal, outer)
          (signed_area(loop, normal).positive? == outer) ? loop : loop.reverse
        end

        # Each side of the loop broken at every point on it, as directed [from, to] indices into `points`.
        def directed_sides(loop, points, tolerance_m)
          loop.zip(loop.rotate).flat_map do |from, to|
            on_side = points.each_index.select { |index| distance_to_side(points[index], from, to) <= tolerance_m }
            on_side.sort_by { |index| distance(from, points[index]) }.each_cons(2).to_a
          end
        end

        # The sides one piece has and no other: a side two pieces share runs both ways and goes. Two pieces that
        # share a side running one way overlap, and no side shared at all means they never meet along a line.
        def kept_sides(counts)
          shared = false
          kept = counts.each_with_object([]) do |(side, count), found|
            reverse = counts.fetch(side.reverse, 0)
            return nil if count > 1 || reverse > 1

            reverse.positive? ? shared = true : found << side
          end
          shared ? kept : nil
        end

        # Directed sides joined end to end into closed loops of indices, or nil where a corner has two ways on.
        def chain(sides, points)
          onward = {}
          sides.each do |from, to|
            return nil if onward.key?(from)

            onward[from] = to
          end
          loops = []
          until onward.empty?
            start, = onward.first
            loop = []
            here = start
            while (following = onward.delete(here))
              loop << here
              here = following
            end
            return nil unless here == start

            loops << loop.map { |index| points[index] }
          end
          loops
        end

        # One outer loop and its holes, without the corners the old line left on straight sides, whose area is the
        # pieces' area; nil otherwise.
        def wall_loops(loops, pieces, normal, tolerance_m)
          loops = loops.map { |loop| without_straight_points(loop, tolerance_m) }
          outer, *others = loops.partition { |loop| signed_area(loop, normal).positive? }
          return nil unless outer.length == 1

          holes = others.flatten(1)
          area_m2 = signed_area(outer.first, normal) + holes.sum { |hole| signed_area(hole, normal) }
          expected = pieces.sum(&:area_m2)
          return nil unless (area_m2 - expected).abs <= Overlap.area_tolerance(expected)

          [outer.first] + holes
        end

        def without_straight_points(loop, tolerance_m)
          loop.each_with_index.reject do |point, index|
            distance_to_side(point, loop[index - 1], loop[(index + 1) % loop.length]) <= tolerance_m
          end.map(&:first)
        end

        # The loop's area about `normal`: positive when it turns counter-clockwise seen from the normal's side.
        def signed_area(loop, normal)
          twice = loop.zip(loop.rotate).reduce([0.0, 0.0, 0.0]) do |sum, (from, to)|
            cross = Vector3.cross(from, to)
            [sum[0] + cross[0], sum[1] + cross[1], sum[2] + cross[2]]
          end
          Vector3.dot(twice, normal) / 2.0
        end

        # The area two shapes in [u, w] share; 0 where the overlay cannot say.
        def shared_area(shape, other)
          parts = PolygonOverlay.call(shape, other, ROUNDOFF_M)
          parts ? parts.shared.sum { |part| PolygonOverlay.area(part) } : 0.0
        end

        def area(loops_uw)
          PolygonOverlay.area(loops_uw)
        end

        def distance_to_side(point, from, to)
          run = Vector3.subtract(to, from)
          length_squared = Vector3.dot(run, run)
          return distance(point, from) if length_squared.zero?

          along = (Vector3.dot(Vector3.subtract(point, from), run) / length_squared).clamp(0.0, 1.0)
          distance(point, from.each_index.map { |axis| from[axis] + (run[axis] * along) })
        end

        def distance(point, other)
          Vector3.length(Vector3.subtract(point, other))
        end
      end
    end
  end
end
