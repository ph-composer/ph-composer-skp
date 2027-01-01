# frozen_string_literal: true

require_relative "vector3"

module PhComposer
  # The volume a set of Faces encloses, m³, when they form one solid that closes within a centimetre, whichever way each
  # is drawn; nil for anything else: a gap, several solids, or one inside or through another. Pure over world loops in
  # metres, outer loop first.
  #
  # Each Edge is cut at the corners that stand on it, as a wall's foot is where the wall beside it is split. The Faces
  # are one solid when every stretch then has exactly two Faces and all the Faces connect. The centimetre is the
  # tolerance honeybee's `Model.from_dict` closes a Room at when PHX reads the HBJSON.
  module EnclosedVolume
    TOLERANCE_M = 0.01
    # The side of the cells corners are looked up by, wide enough that most stand in one.
    CELL_M = TOLERANCE_M * 10
    # What makes a Zone's Faces close as one solid, for the Programs "?" and for the export check.
    ONE_SOLID = "Give every Face a Face Type and a Face Boundary, close any gap, remove any step under 1 cm, and " \
                "make each separate solid its own Zone"

    # One stretch of a Face's outline, from corner `from` to corner `to`, each an index into the corners.
    Edge = Struct.new(:face, :from, :to)

    module_function

    def m3(faces)
      corners = []
      faces = name_corners(faces.map { |loops| holes_against_outline(loops) }, corners)
      pairs = stretches(cut(edges(faces), corners))
      return nil unless pairs.any? && pairs.all? { |uses| uses.length == 2 && uses[0].face != uses[1].face }

      outward = signs(pairs)
      return nil unless outward && outward.length == faces.length

      # Between the shared corners, so a gap within the tolerance adds nothing, and from one of them, so that where the
      # Zone stands does not matter.
      volume = outward.sum(0.0) do |face, sign|
        sign * cone_m3(faces[face].map { |loop| corners.values_at(*loop) }, corners[0])
      end.abs
      # A solid thinner than the tolerance, such as two Faces laid on each other, closes around nothing.
      widest = faces.map { |loops| Vector3.length(area(loops.map { |loop| corners.values_at(*loop) })) }.max
      volume if volume > widest * TOLERANCE_M
    end

    # A Face's loops with each hole run against the outline, however the host gave it.
    def holes_against_outline(loops)
      outline = vector_area(loops[0])
      loops.each_with_index.map do |loop, at|
        at.positive? && Vector3.dot(vector_area(loop), outline).positive? ? loop.reverse : loop
      end
    end

    # The Edges grouped by the two corners they run between, either way.
    def stretches(edges)
      edges.group_by { |edge| [edge.from, edge.to].sort }.values
    end

    # The Faces' loops as indexes into `corners`, which it fills: points within the tolerance share one.
    def name_corners(faces, corners)
      named = {}
      cells = Hash.new { |hash, cell| hash[cell] = [] }
      faces.map do |loops|
        loops.map { |loop| loop.map { |point| named[point] ||= corner(point, corners, cells) } }
      end
    end

    # Every Face's Edges. One whose ends are the same corner has no length and is left out.
    def edges(faces)
      faces.each_with_index.flat_map do |loops, face|
        loops.flat_map do |loop|
          loop.each_index.filter_map { |at| Edge.new(face, loop[at - 1], loop[at]) if loop[at - 1] != loop[at] }
        end
      end
    end

    # The corner already within the tolerance of `point` along each axis, as honeybee compares them, or a new one.
    # `cells` holds the corners within the tolerance of each cell, so a point looks only in its own.
    def corner(point, corners, cells)
      near = cells[point.map { |value| (value / CELL_M).floor }]
      found = near.find { |other| corners[other].zip(point).all? { |a, b| (a - b).abs <= TOLERANCE_M } }
      return found if found

      corners << point
      sides = point.map { |value| [value - TOLERANCE_M, value + TOLERANCE_M].map { |side| (side / CELL_M).floor }.uniq }
      sides[0].product(*sides.drop(1)) { |cell| cells[cell] << (corners.length - 1) }
      corners.length - 1
    end

    # The Edges with each one that has no match cut at the corners of the others standing on it.
    def cut(edges, corners)
      matched, left = stretches(edges).partition { |uses| uses.length == 2 }
      left = left.flatten(1)
      ends = left.flat_map { |edge| [edge.from, edge.to] }.uniq
      pieces = left.flat_map do |edge|
        stops = [edge.from, *between(edge, ends, corners), edge.to]
        stops.each_cons(2).map { |from, to| Edge.new(edge.face, from, to) }
      end
      matched.flatten(1) + pieces
    end

    # The corners among `ends` that stand on an Edge, in order along it.
    def between(edge, ends, corners)
      start = corners[edge.from]
      run = Vector3.subtract(corners[edge.to], start)
      length = Vector3.length(run)
      axis = run.each_index.max_by { |index| run[index].abs }
      low, high = [start[axis], start[axis] + run[axis]].minmax
      beside = ends.select { |corner| corners[corner][axis].between?(low - TOLERANCE_M, high + TOLERANCE_M) }
      found = (beside - [edge.from, edge.to]).filter_map do |corner|
        offset = Vector3.subtract(corners[corner], start)
        along = Vector3.dot(offset, run) / length
        next unless along.positive? && along < length

        [along, corner] if Vector3.length(Vector3.cross(offset, run)) / length <= TOLERANCE_M
      end
      found.sort.map(&:last)
    end

    # 1 or -1 for each Face so that the two on every stretch run it in opposite directions, which turns all of them
    # outward or all inward; nil when they do not all connect, or no choice of signs does.
    def signs(pairs)
      neighbours = Hash.new { |hash, face| hash[face] = [] }
      pairs.each do |one, other|
        turn = one.from == other.from ? -1 : 1
        neighbours[one.face] << [other.face, turn]
        neighbours[other.face] << [one.face, turn]
      end
      signs = { pairs[0][0].face => 1 }
      queue = signs.keys
      while (face = queue.shift)
        neighbours[face].each do |other, turn|
          sign = signs[face] * turn
          queue << other unless signs.key?(other)
          return nil if signs.fetch(other, sign) != sign

          signs[other] = sign
        end
      end
      signs if signs.length == neighbours.length
    end

    # The signed volume between a Face and `apex`, positive where the Face is drawn away from it.
    def cone_m3(loops, apex)
      Vector3.dot(Vector3.subtract(loops[0][0], apex), area(loops)) / 3.0
    end

    # A Face's area along its normal, its holes taken out.
    def area(loops)
      loops.map { |loop| vector_area(loop) }.transpose.map(&:sum)
    end

    # A loop's area along its normal: half the cross products of its corners about the first.
    def vector_area(loop)
      spokes = loop.drop(1).map { |point| Vector3.subtract(point, loop[0]) }
      spokes.each_cons(2).map { |left, right| Vector3.cross(left, right) }
            .reduce([0.0, 0.0, 0.0]) { |sum, row| sum.zip(row).map { |a, b| a + (b / 2.0) } }
    end
    private_class_method :holes_against_outline, :stretches, :name_corners, :edges, :corner, :cut, :between, :signs,
                         :cone_m3, :area, :vector_area
  end
end
