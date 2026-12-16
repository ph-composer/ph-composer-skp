# frozen_string_literal: true

require_relative "vector3"

module PhComposer
  # The volume a set of Faces encloses, m³, as honeybee measures a Room's (`Room.volume`, ladybug_geometry's
  # `Polyface3D.volume`): the sum over Faces of first point · vector area / 3, from the world origin. Pure over
  # world loops in metres, outer loop first.
  #
  # That sum is the volume only when the Faces close with their fronts outward, which honeybee does not check. It
  # turns Faces outward itself, but only when every Edge is shared by exactly two Faces at the very same points. A
  # wall split beside an unsplit floor, or a floor inside a Space Group, closes without meeting that. So this answers
  # nil wherever honeybee's number would not be the volume.
  module EnclosedVolume
    # How far apart, relative to the volume, the three directions may measure it and still count as closed.
    CLOSED_TOLERANCE = 0.005

    # One Face: its loops with each hole wound against the outline, its vector area and its share of the volume
    # measured along x, y and z.
    Part = Struct.new(:loops, :area, :shares, keyword_init: true)

    module_function

    def m3(faces)
      parts = faces.map { |loops| part(loops) }
      drawn_outward_m3(parts) || turned_outward_m3(parts)
    end

    def part(loops)
      outer, *holes = loops
      area = vector_area(outer)
      holes = holes.map { |hole| Vector3.dot(vector_area(hole), area).positive? ? hole.reverse : hole }
      triangles = [outer, *holes].flat_map { |loop| fan(loop) }
      areas = triangles.map { |triangle| vector_area(triangle) }
      shares = [0, 1, 2].map do |axis|
        triangles.zip(areas).sum(0.0) { |points, normal| points.sum { |point| point[axis] } / 3.0 * normal[axis] }
      end
      Part.new(:loops => [outer, *holes], :area => [0, 1, 2].map { |axis| areas.sum(0.0) { |row| row[axis] } },
               :shares => shares)
    end

    def fan(loop)
      (1..(loop.length - 2)).map { |index| [loop[0], loop[index], loop[index + 1]] }
    end

    # Half the cross products of a loop's corners about its first point: its area along its normal.
    def vector_area(loop)
      fan = loop.drop(1).map { |point| Vector3.subtract(point, loop[0]) }
      fan.each_cons(2).map { |left, right| Vector3.cross(left, right) }
         .reduce([0.0, 0.0, 0.0]) { |sum, row| sum.zip(row).map { |a, b| a + (b / 2.0) } }
    end

    # A closed surface with its fronts outward measures one volume along x, y and z; a gap or a Face turned in does
    # not, unless it lies where it adds nothing to honeybee's sum either. Corners need not meet.
    def drawn_outward_m3(parts)
      along = [0, 1, 2].map { |axis| parts.sum(0.0) { |row| row.shares[axis] } }
      volume = along.sum / 3.0
      volume if volume.positive? && along.max - along.min <= volume * CLOSED_TOLERANCE
    end

    # Faces not all drawn outward, where every Edge is shared by two Faces at the same points: honeybee turns them.
    # One solid only: whether a second one adds its volume or is a void in the first is not worked out.
    def turned_outward_m3(parts)
      signs = matched_signs(parts)
      return nil unless signs

      parts.zip(signs).sum(0.0) { |row, sign| sign * Vector3.dot(row.loops[0][0], row.area) / 3.0 }.abs
    end

    # 1 or -1 for each Face, so that neighbours run their shared Edge in opposite directions; nil when an Edge is not
    # shared by exactly two, or the Faces are not one connected solid.
    def matched_signs(parts)
      edges = edges(parts)
      return nil if edges.empty? || edges.any? { |uses| uses.length != 2 }

      neighbours = Hash.new { |hash, index| hash[index] = [] }
      edges.each do |(left, left_forward), (right, right_forward)|
        turn = left_forward == right_forward ? -1 : 1
        neighbours[left] << [right, turn]
        neighbours[right] << [left, turn]
      end
      signs = { 0 => 1 }
      queue = [0]
      while (index = queue.shift)
        neighbours[index].each do |other, turn|
          sign = signs[index] * turn
          queue << other unless signs.key?(other)
          return nil if signs.fetch(other, sign) != sign

          signs[other] = sign
        end
      end
      signs.length == parts.length ? signs.sort.map(&:last) : nil
    end

    # Each Edge's uses, [Face index, whether the Face runs it from its lesser end].
    def edges(parts)
      found = Hash.new { |hash, ends| hash[ends] = [] }
      parts.each_with_index do |row, index|
        row.loops.each do |loop|
          # Adding 0.0 makes -0.0 and 0.0 one key.
          points = loop.map { |point| point.map { |value| value + 0.0 } }
          points.each_with_index do |point, at|
            following = points[(at + 1) % points.length]
            order = point <=> following
            found[order.negative? ? [point, following] : [following, point]] << [index, order.negative?] unless
              order.zero?
          end
        end
      end
      found.values
    end
    private_class_method :part, :fan, :vector_area, :drawn_outward_m3, :turned_outward_m3, :matched_signs, :edges
  end
end
