# frozen_string_literal: true

require_relative "vector3"

module PhComposer
  # The volume a set of Faces encloses, m³, where honeybee measures the same for a Room of them (`Room.volume`,
  # ladybug_geometry's `Polyface3D.volume`); nil where honeybee's number is not the volume. Pure over world loops in
  # metres, outer loop first.
  #
  # honeybee sums first point · vector area / 3 over the Faces it is given, whether or not they close. When every Edge
  # is shared by exactly two Faces at the very same points it turns each Face outward first; otherwise it takes them as
  # drawn. A wall split beside an unsplit floor, or a floor inside a Space Group, is the second case, and its sum is
  # the volume only while the Faces close and are drawn outward. So both cases are told apart here as honeybee does.
  module EnclosedVolume
    # How far apart two corners may be, or a corner from the Edge it stands on, and still meet.
    TOLERANCE_M = 1.0e-4
    CELL_M = TOLERANCE_M * 10
    # A direction along no Face or Edge a building is likely to have, for the rays that find a void.
    RAY = [0.5377, 0.6181, 0.5734].freeze
    # The sine of the angle below which a line runs along a plane and never reaches it.
    PARALLEL = 1.0e-9

    # One Face: its loops, each hole wound against the outline; its vector area; and its term of honeybee's sum.
    Part = Struct.new(:loops, :area, :volume, keyword_init: true)
    # One Edge of a Face from corner `from` to corner `to`.
    Edge = Struct.new(:face, :from, :to)

    module_function

    def m3(faces)
      parts = faces.map { |loops| part(loops) }
      return nil if parts.empty?

      edges = edges(parts) { |point| point.map { |value| value + 0.0 } } # -0.0 and 0.0 are one corner
      shared = edges.group_by { |edge| [edge.from, edge.to].sort }.values
      if shared.all? { |uses| uses.length == 2 }
        turned_m3(parts, shared)
      else
        drawn_m3(parts)
      end
    end

    # honeybee turns these Faces outward itself, so how they are drawn does not matter.
    def turned_m3(parts, shared)
      turns = shared.map { |left, right| [left.face, right.face, left.from == right.from ? -1 : 1] }
      signs = matched_signs(parts.length, turns)
      return nil unless signs

      shells = shells(parts.length, turns)
      return nil if meeting?(parts, shells)

      volumes = shells.map { |shell| shell.sum(0.0) { |face| signs[face] * parts[face].volume }.abs }
      volumes.zip(depths(parts, shells)).sum(0.0) { |volume, depth| depth.even? ? volume : -volume }
    end

    # honeybee sums these as drawn: the volume while they close, each shell drawn outward and each void into it.
    def drawn_m3(parts)
      links = closed_links(parts)
      return nil unless links

      shells = shells(parts.length, links)
      return nil if meeting?(parts, shells)

      volumes = shells.map { |shell| shell.sum(0.0) { |face| parts[face].volume } }
      outward = volumes.zip(depths(parts, shells)).all? do |volume, depth|
        depth.even? ? volume.positive? : volume.negative?
      end
      outward ? volumes.sum : nil
    end

    # ---------------------------------------------------------------- Faces and Edges

    def part(loops)
      outer, *holes = loops
      area = vector_area(outer)
      holes = holes.map { |hole| Vector3.dot(vector_area(hole), area).positive? ? hole.reverse : hole }
      area = holes.reduce(area) { |sum, hole| sum.zip(vector_area(hole)).map(&:sum) }
      Part.new(:loops => [outer, *holes], :area => area, :volume => Vector3.dot(outer[0], area) / 3.0)
    end

    # A loop's area along its normal: half the cross products of its corners about the first.
    def vector_area(loop)
      spokes = loop.drop(1).map { |point| Vector3.subtract(point, loop[0]) }
      spokes.each_cons(2).map { |left, right| Vector3.cross(left, right) }
            .reduce([0.0, 0.0, 0.0]) { |sum, row| sum.zip(row).map { |a, b| a + (b / 2.0) } }
    end

    # Every Face's Edges in the direction it runs them, each corner named by the block; none of no length.
    def edges(parts)
      parts.each_with_index.flat_map do |row, face|
        row.loops.flat_map do |loop|
          corners = loop.map { |point| yield(point) }
          corners.each_index.filter_map do |at|
            following = corners[(at + 1) % corners.length]
            Edge.new(face, corners[at], following) unless corners[at] == following
          end
        end
      end
    end

    # ---------------------------------------------------------------- Closing, corners and Edges within the tolerance

    # The Faces that meet along an Edge, as pairs, when every stretch of Edge is run as often one way as the other: the
    # Faces then close and neighbours are drawn alike. Nil when any is not.
    def closed_links(parts)
      corners = []
      edges = edges(parts, &corner_finder(corners))
      links, left = cancelled(edges)
      # What is left runs past a corner of its neighbour, as a wall's foot does where the floor has no corner.
      ends = left.flat_map { |edge| [edge.from, edge.to] }.uniq
      ends = [0, 1, 2].map { |axis| ends.sort_by { |corner| corners[corner][axis] } }
      more, open = cancelled(left.flat_map { |edge| split(edge, ends, corners) })
      links + more if open.empty?
    end

    # Pairs each Edge with one running the other way between the same corners: the Faces paired, and the Edges left.
    def cancelled(edges)
      links = []
      left = edges.group_by { |edge| [edge.from, edge.to].sort }.values.flat_map do |uses|
        uses.each_cons(2) { |one, other| links << [one.face, other.face] }
        forward, back = uses.partition { |edge| edge.from < edge.to }
        paired = [forward.length, back.length].min
        forward.drop(paired) + back.drop(paired)
      end
      [links, left]
    end

    # An Edge as the stretches between the corners that stand on it. `ends` holds the corners to look among, in order
    # along each axis, so an Edge looks only at those beside it.
    def split(edge, ends, corners)
      start = corners[edge.from]
      run = Vector3.subtract(corners[edge.to], start)
      length = Vector3.length(run)
      axis = run.each_index.max_by { |index| run[index].abs }
      near, far = [start[axis], start[axis] + run[axis]].minmax
      first = ends[axis].bsearch_index { |corner| corners[corner][axis] >= near } || ends[axis].length
      beside = ends[axis][first..].take_while { |corner| corners[corner][axis] <= far }
      between = beside.filter_map do |corner|
        next if corner == edge.from || corner == edge.to

        offset = Vector3.subtract(corners[corner], start)
        along = Vector3.dot(offset, run) / length
        next unless along.positive? && along < length
        next if Vector3.length(Vector3.cross(offset, run)) / length > TOLERANCE_M

        [along, corner]
      end
      stops = [edge.from, *between.sort.map(&:last), edge.to]
      stops.each_cons(2).map { |from, to| Edge.new(edge.face, from, to) }
    end

    # Names a point by its index in `corners`, the same for points within the tolerance of one another. The grid only
    # finds candidates: a point near the side of a cell is looked up in both.
    def corner_finder(corners)
      cells = {}
      named = {}
      lambda do |point|
        named[point] ||= begin
          near = cells_of(point)
          index = near.filter_map { |cell| cells[cell] }.flatten.find do |candidate|
            Vector3.length(Vector3.subtract(corners[candidate], point)) <= TOLERANCE_M
          end
          unless index
            index = corners.length
            corners << point
          end
          near.each { |cell| (cells[cell] ||= []) << index }
          index
        end
      end
    end

    def cells_of(point)
      x, y, z = point.map do |value|
        [value - TOLERANCE_M, value + TOLERANCE_M].map { |side| (side / CELL_M).floor }.uniq
      end
      x.product(y, z)
    end

    # ---------------------------------------------------------------- Shells

    # 1 or -1 for each Face, so that neighbours run their shared Edge in opposite directions; nil when no choice does.
    def matched_signs(count, turns)
      neighbours = Hash.new { |hash, index| hash[index] = [] }
      turns.each do |left, right, turn|
        neighbours[left] << [right, turn]
        neighbours[right] << [left, turn]
      end
      signs = {}
      count.times do |first|
        next if signs.key?(first)

        signs[first] = 1
        queue = [first]
        while (index = queue.shift)
          neighbours[index].each do |other, turn|
            sign = signs[index] * turn
            queue << other unless signs.key?(other)
            return nil if signs.fetch(other, sign) != sign

            signs[other] = sign
          end
        end
      end
      signs
    end

    # The Face indexes of each connected surface. Surfaces that touch along an Edge count as one.
    def shells(count, links)
      parent = (0...count).to_a
      root = lambda do |index|
        index = parent[index] = parent[parent[index]] while parent[index] != index
        index
      end
      links.each { |left, right, _turn| parent[root.call(left)] = root.call(right) }
      (0...count).group_by { |index| root.call(index) }.values
    end

    # Whether two shells run through each other, so that neither stands clear of the other nor lies inside it:
    # honeybee turns the Faces of such a pair one by one and its sum is no volume.
    def meeting?(parts, shells)
      shells.combination(2).any? do |one, other|
        next false if apart?(parts, one, other)

        pierces?(parts, one, other) || pierces?(parts, other, one)
      end
    end

    # Whether the boxes around two shells stand clear of each other.
    def apart?(parts, one, other)
      near, far = [one, other].map do |shell|
        shell.flat_map { |face| parts[face].loops.flatten(1) }.transpose.map(&:minmax)
      end
      near.zip(far).any? { |(low, high), (other_low, other_high)| high <= other_low || other_high <= low }
    end

    # Whether an Edge of one shell passes through a Face of the other, its ends aside.
    def pierces?(parts, one, other)
      one.any? do |face|
        parts[face].loops.any? do |loop|
          loop.each_index.any? do |at|
            run = Vector3.subtract(loop[at], loop[at - 1])
            length = Vector3.length(run)
            other.any? do |target|
              along = plane_crossing(parts[target], loop[at - 1], run)
              next false unless along && (along * length).between?(TOLERANCE_M, length - TOLERANCE_M)

              within?(parts[target], loop[at - 1].zip(run).map { |value, step| value + (step * along) })
            end
          end
        end
      end
    end

    # How many other shells each shell lies inside: odd for a void.
    def depths(parts, shells)
      return [0] if shells.length == 1

      shells.each_index.map do |index|
        entry, crossings = first_entry(parts, shells, index)
        next 0 unless entry

        crossings.each_with_index.count do |hits, other|
          other != index && hits.count { |hit| hit <= entry + TOLERANCE_M }.odd?
        end
      end
    end

    # Along a line through one shell: where it first enters that shell, and where it crosses every shell.
    def first_entry(parts, shells, index)
      shells[index].each do |face|
        middle = parts[face].loops[0].first(3).transpose.map { |values| values.sum / 3.0 }
        crossings = shells.map { |shell| shell.filter_map { |other| crossing(parts[other], middle) } }
        return [crossings[index].min, crossings] if crossings[index].any?
      end
      nil
    end

    # How far along RAY from `point`, either way, a line crosses a Face; nil where it misses it.
    def crossing(part, point)
      distance = plane_crossing(part, point, RAY)
      distance if distance && inside?(part, point.zip(RAY).map { |value, step| value + (step * distance) })
    end

    # How many times `run` from `point` reaches a Face's plane; nil along it.
    def plane_crossing(part, point, run)
      slope = Vector3.dot(run, part.area)
      return nil if slope.abs <= Vector3.length(run) * Vector3.length(part.area) * PARALLEL

      Vector3.dot(Vector3.subtract(part.loops[0][0], point), part.area) / slope
    end

    # Whether a point in a Face's plane lies in the Face or on its outline.
    def within?(part, point)
      inside?(part, point) || part.loops.any? do |loop|
        loop.each_index.any? { |at| distance_to(loop[at - 1], loop[at], point) <= TOLERANCE_M }
      end
    end

    # How far a point stands from the Edge between two corners.
    def distance_to(from, to, point)
      run = Vector3.subtract(to, from)
      offset = Vector3.subtract(point, from)
      square = Vector3.dot(run, run)
      along = square.zero? ? 0.0 : (Vector3.dot(offset, run) / square).clamp(0.0, 1.0)
      Vector3.length(Vector3.subtract(offset, run.map { |value| value * along }))
    end

    # Whether a point in a Face's plane lies within its outline and outside its holes, seen along its widest side.
    def inside?(part, point)
      dropped = part.area.each_index.max_by { |axis| part.area[axis].abs }
      u, v = [0, 1, 2] - [dropped]
      part.loops.sum do |loop|
        loop.each_index.count do |at|
          here = loop[at]
          there = loop[at - 1]
          (here[v] > point[v]) != (there[v] > point[v]) &&
            point[u] < ((there[u] - here[u]) * (point[v] - here[v]) / (there[v] - here[v])) + here[u]
        end
      end.odd?
    end
    private_class_method :turned_m3, :drawn_m3, :part, :vector_area, :edges, :closed_links, :cancelled, :split,
                         :corner_finder, :cells_of, :matched_signs, :shells, :meeting?, :apart?, :pierces?, :depths,
                         :first_entry, :crossing, :plane_crossing, :within?, :distance_to, :inside?
  end
end
