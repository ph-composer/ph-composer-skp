# frozen_string_literal: true

# How the offline stub models a Face split. It is a model of the host, not evidence about it: the real
# split, its new persistent ids and its attribute survival were measured on SketchUp in the geometry
# probe, and the repair walkthrough re-measures them. What this exists for is to let the record
# consequences of a split be tested offline, which is a separate question from the geometry.
#
# It leans on the production overlap code to work out the remainder, which is fine for that purpose
# and would not be fine for testing the overlap code itself; that has its own tests against
# hand-checked shapes. Where a cut leaves several pieces, or the Face is concave or holed, the overlay
# code works out the remainders: one stays on the original Face and each other one is a new Face with
# the original's dictionaries.
#
# The unwelcome answers are modelled too, as measured (context/SKETCHUP_HOST_BEHAVIOR.md, "Cutting one
# Face into regions that touch"): the twin `add_face` leaves, the spike `add_line` leaves, and the vertex
# every cut adds to the Faces beside it. What is chosen here and not measured: the largest part keeps the
# original Face when lines cut it, and a Face that `find_faces` makes faces the other way.
module PhComposerStub
  OVERLAP = -> { PhComposer::Zones::Overlap }
  OVERLAY = -> { PhComposer::Zones::PolygonOverlay }
  # SketchUp takes two points closer than this, in inches, for one.
  SAME_POINT_IN = 0.001

  module_function

  def splittable?(host, drawn)
    return false if host.equal?(drawn)

    return false unless coplanar?(host, drawn)
    return lay_over(host, drawn).right_rest.empty? unless convex_pair?(host, drawn)

    host_points = plane_points(host)
    plane_points(drawn).all? { |point| inside?(point, host_points) }
  end

  # The Faces a split makes beyond the host and the drawn one.
  def split!(host, drawn)
    return split_outline!(host, drawn) unless convex_pair?(host, drawn)

    remainder = OVERLAP.call.difference(project(host), project(drawn))
    return [] if remainder.empty?
    return split_outline!(host, drawn) if shares_boundary?(host, drawn) && remainder.length > 1

    if shares_boundary?(host, drawn)
      host.replace_outline!(unproject(remainder.first, host))
    else
      host.add_hole!(drawn.outer_loop.vertices.map(&:position))
    end
    []
  end

  def convex_pair?(host, drawn)
    host.loops.length == 1 && [host, drawn].all? { |face| OVERLAP.call.convex?(project(face)) }
  end

  def lay_over(host, drawn)
    shapes = [host, drawn].map do |face|
      face.loops.map { |loop| loop.vertices.map { |vertex| flatten(vertex.position, face) } }
    end
    PhComposer::Zones::PolygonOverlay.call(*shapes, 1.0e-6)
  end

  def split_outline!(host, drawn)
    kept, *others = lay_over(host, drawn).left_rest.map { |part| part.map { |loop| unproject(loop, host) } }
    return [] unless kept

    dictionaries = (host.attribute_dictionaries || []).to_h { |dictionary| [dictionary.name, dictionary.to_h] }
    made = others.map do |outer, *holes|
      Sketchup::Face.new(Sketchup::Entities.allocate_persistent_id, dictionaries, :points => outer, :holes => holes,
                                                                                  :normal => host.normal)
    end
    host.replace_outline!(kept.first)
    host.loops.drop(1).each { |loop| host.remove_hole!(loop) }
    kept.drop(1).each { |hole| host.add_hole!(hole) }
    made
  end

  # A drawn region touching the host's boundary reshapes it; one sitting wholly inside it makes a
  # hole. The host does the same thing for the same reason.
  def shares_boundary?(host, drawn)
    host_points = plane_points(host)
    plane_points(drawn).any? { |point| on_boundary?(point, host_points) }
  end

  def coplanar?(host, drawn)
    drawn.vertices.all? { |vertex| on_plane?(vertex.position, host) }
  end

  def on_plane?(point, face)
    offset = point - face.outer_loop.vertices.first.position
    normal = face.normal
    ((offset.x * normal.x) + (offset.y * normal.y) + (offset.z * normal.z)).abs < SAME_POINT_IN
  end

  # Cuts `face` along the drawn `lines`, as [from, to] points, and answers the new Faces. `lines` that
  # reach the boundary cut it at once; a closed loop that does not is only cut out with `islands`, which
  # is what `Edge#find_faces` adds.
  def split_along_lines!(face, lines, islands: false)
    loops = face.loops.map { |loop| loop.vertices.map { |vertex| flatten(vertex.position, face) } }
    sides = OVERLAY.call.send(:directed_edges, loops)
    inside = lines.select { |line| line_inside?(line, face, sides) }
                  .map { |line| line.map { |point| flatten(point, face) } }
    inside = reaching(inside, sides) unless islands
    parts = parts_between(sides, inside)
    return [] if parts.length < 2

    kept, *others = parts.sort_by { |part| -OVERLAY.call.area(part) }.map do |part|
      part.map { |loop| wound_as(face, unproject(loop, face), loop.equal?(part.first)) }
    end
    dictionaries = (face.attribute_dictionaries || []).to_h { |dictionary| [dictionary.name, dictionary.to_h] }
    face.replace_outline!(kept.first)
    face.loops.drop(1).each { |loop| face.remove_hole!(loop) }
    kept.drop(1).each { |hole| face.add_hole!(hole) }
    others.map do |outer, *holes|
      made = Sketchup::Face.new(Sketchup::Entities.allocate_persistent_id, dictionaries,
                                :points => outer, :holes => holes, :normal => face.normal)
      made.reverse! if islands
      made
    end
  end

  def line_inside?(line, face, sides)
    return false unless line.all? { |point| on_plane?(point, face) }

    middle = flatten(midpoint(*line), face)
    OVERLAY.call.send(:inside?, middle, sides) &&
      sides.none? { |from, to| distance_to_segment(middle, from, to) < SAME_POINT_IN }
  end

  # The lines joined to the boundary, directly or through each other.
  def reaching(lines, sides)
    reached, rest = lines.partition do |line|
      line.any? { |point| sides.any? { |from, to| distance_to_segment(point, from, to) < SAME_POINT_IN } }
    end
    loop do
      ends = reached.flatten(1)
      joined, rest = rest.partition { |line| line.any? { |point| ends.any? { |other| close?(point, other) } } }
      return reached if joined.empty?

      reached += joined
    end
  end

  # Every closed part the boundary and the lines make: each line bounds a part on both its sides.
  def parts_between(sides, lines)
    points = (sides + lines).flatten(1).each_with_object([]) do |point, known|
      known << point unless known.any? { |other| close?(point, other) }
    end
    stretches = OVERLAY.call.method(:stretches)
    boundary = stretches.call(sides, points, SAME_POINT_IN)
    drawn = stretches.call(lines, points, SAME_POINT_IN)
    directed = (boundary + drawn + drawn.map(&:reverse)).uniq
    onward = directed.group_by(&:first).transform_values { |found| found.map(&:last) }
    loops = []
    until onward.empty?
      walk = OVERLAY.call.send(:trace, onward, points)
      return [] unless walk

      loops.concat(OVERLAY.call.send(:simple_loops, walk))
    end
    nested(loops.map { |loop| OVERLAY.call.corners(loop.map { |index| points[index] }) }
                .reject { |loop| loop.length < 3 })
  end

  # Each hole with the smallest outline round it that is larger than the hole: a loop drawn inside a
  # Face is both the outline of one part and a hole of the same size in another.
  def nested(loops)
    outers, holes = loops.partition { |loop| OVERLAY.call.send(:signed_area, loop).positive? }
    parts = outers.sort_by { |loop| OVERLAY.call.area([loop]) }.map { |loop| [loop] }
    holes.each do |hole|
      middle = OVERLAY.call.send(:midpoint, hole[0], hole[1])
      parts.find do |part|
        OVERLAY.call.area([part.first]) > OVERLAY.call.area([hole]) + 1.0e-6 &&
          OVERLAY.call.send(:inside?, middle, part.first.zip(part.first.rotate))
      end << hole
    end
    parts
  end

  # A Face's outer loop turns with its normal and its holes turn against it.
  def wound_as(face, points, outer)
    turned = Sketchup::Face.newell_normal(points)
    along = (turned.x * face.normal.x) + (turned.y * face.normal.y) + (turned.z * face.normal.z)
    along.positive? == outer ? points : points.reverse
  end

  # A point that lies on a Face's side becomes a corner of it, on every Face that has that side.
  def divide_sides!(faces, point)
    faces.each do |face|
      face.loops.each do |loop|
        corners = loop.vertices.map(&:position)
        index = corners.zip(corners.rotate).index { |from, to| between?(point, from, to) }
        loop.insert_corner!(index + 1, point) if index
      end
    end
  end

  # Drawing over part of a side leaves the Face running out along the drawn stretch and back.
  def spike_sides!(faces, from, to)
    faces.each do |face|
      face.loops.each do |loop|
        corners = loop.vertices.map(&:position)
        index = corners.zip(corners.rotate).index do |start, finish|
          overlap?([from, to], [start, finish]) && !same_segment?([from, to], [start, finish])
        end
        next unless index

        corner = corners[index]
        loop.insert_corner!(index + 1, midpoint(corner, corners[(index + 1) % corners.length]))
        loop.insert_corner!(index + 2, corner)
      end
    end
  end

  # Whether two segments run along each other for some length, in space.
  def overlap?(first, second)
    [first, second].permutation(2).any? do |(from, to), other|
      other.all? { |point| distance_to_line(point, from, to) < SAME_POINT_IN } &&
        (other.any? { |point| between?(point, from, to) } || same_segment?([from, to], other))
    end
  end

  def same_segment?(first, second)
    [second, second.reverse].any? do |other|
      first.zip(other).all? { |point, match| (point - match).length < SAME_POINT_IN }
    end
  end

  def between?(point, from, to)
    distance_to_line(point, from, to) < SAME_POINT_IN &&
      [from, to].all? do |corner|
        (point - corner).length >= SAME_POINT_IN && (point - corner).length < (to - from).length
      end
  end

  def distance_to_line(point, from, to)
    run = to - from
    arm = point - from
    cross = PhComposer::Vector3.cross(coordinates(run), coordinates(arm))
    PhComposer::Vector3.length(cross) / run.length
  end

  def midpoint(from, to)
    Geom::Point3d.new((from.x + to.x) / 2.0, (from.y + to.y) / 2.0, (from.z + to.z) / 2.0)
  end

  def close?(point, other)
    Math.hypot(point[0] - other[0], point[1] - other[1]) < SAME_POINT_IN
  end

  def plane_points(face)
    face.outer_loop.vertices.map { |vertex| flatten(vertex.position, face) }
  end

  def project(face)
    plane_points(face)
  end

  def unproject(points, face)
    axes = live_axes(face)
    fixed = fixed_axis(face)
    normal = [face.normal.x, face.normal.y, face.normal.z]
    origin = coordinates(face.outer_loop.vertices.first.position)
    offset = (normal[0] * origin[0]) + (normal[1] * origin[1]) + (normal[2] * origin[2])
    points.map do |pair|
      values = [0.0, 0.0, 0.0]
      values[axes[0]] = pair[0]
      values[axes[1]] = pair[1]
      values[fixed] = (offset - (normal[axes[0]] * pair[0]) - (normal[axes[1]] * pair[1])) / normal[fixed]
      Geom::Point3d.new(*values)
    end
  end

  def flatten(position, face)
    axes = live_axes(face)
    [coordinates(position)[axes[0]], coordinates(position)[axes[1]]]
  end

  def coordinates(position)
    [position.x, position.y, position.z]
  end

  def fixed_axis(face)
    [face.normal.x, face.normal.y, face.normal.z].map(&:abs).each_with_index.max.last
  end

  def live_axes(face)
    ([0, 1, 2] - [fixed_axis(face)])
  end

  def inside?(point, polygon)
    OVERLAP.call.convex?(polygon) ? convex_inside?(point, polygon) : true
  end

  def convex_inside?(point, polygon)
    signs = polygon.each_index.map do |index|
      following = polygon[(index + 1) % polygon.length]
      value = ((following[0] - polygon[index][0]) * (point[1] - polygon[index][1])) -
              ((following[1] - polygon[index][1]) * (point[0] - polygon[index][0]))
      value.abs < 1.0e-9 ? 0 : (value.positive? ? 1 : -1)
    end.reject(&:zero?)
    signs.uniq.length <= 1
  end

  def on_boundary?(point, polygon)
    polygon.each_index.any? do |index|
      following = polygon[(index + 1) % polygon.length]
      distance_to_segment(point, polygon[index], following) < 1.0e-6
    end
  end

  def distance_to_segment(point, from, to)
    length = Math.sqrt(((to[0] - from[0])**2) + ((to[1] - from[1])**2))
    return Math.sqrt(((point[0] - from[0])**2) + ((point[1] - from[1])**2)) if length < 1.0e-12

    along = (((point[0] - from[0]) * (to[0] - from[0])) + ((point[1] - from[1]) * (to[1] - from[1]))) /
            (length * length)
    clamped = [[along, 0.0].max, 1.0].min
    near = [from[0] + ((to[0] - from[0]) * clamped), from[1] + ((to[1] - from[1]) * clamped)]
    Math.sqrt(((point[0] - near[0])**2) + ((point[1] - near[1])**2))
  end
end
