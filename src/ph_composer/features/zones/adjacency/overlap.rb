# frozen_string_literal: true

module PhComposer
  module Zones
    # Pure SI overlap geometry for the adjacency solver. Nothing here touches SketchUp: it takes two
    # captured Face snapshots and says what the solver may do with them. Keeping the decision here is
    # what lets every candidate, sliver and same-normal case be settled before any geometry moves.
    #
    # Outcomes, all reported before a single write:
    #
    #   :none          the Faces do not share a plane, or their outlines do not meet
    #   :full          each Face is entirely the other's counterpart; no split needed
    #   :partial       the shared region is a proper subset of at least one Face
    #   :same_normal   coplanar and overlapping but pointing the same way: overlapping Zones
    #   :sliver        a real overlap too small or too narrow to cut
    #   :glued_instances  a partial overlap that would cut a Face carrying glued components
    #   :unsupported   a shape this solver will not cut; reported, never guessed at
    #
    # Two convex outlines without holes are clipped into convex pieces. Any other shape goes through
    # PolygonOverlay, which works on the outlines themselves. Both apply the same thresholds.
    module Overlap
      # Independent area and width thresholds. They are about what is safe to draw, not about
      # tolerance.
      MINIMUM_AREA_M2 = 0.01
      MINIMUM_WIDTH_M = 0.01
      CLIP_ROUNDOFF_M = 1.0e-12
      # Overlay uses roundoff only. Applying the point tolerance to corners would change
      # cut geometry and could erase a local projection into the other Face.
      ROUNDOFF_M = FaceGeometry::COLLINEAR_TOLERANCE_M

      # `regions_m` holds each separate shared region as its loops, the outer loop first. `partition`
      # marks a partial match that is planned per Face, as a Face with several neighbours is, because
      # one convex outline does not describe it.
      Result = Struct.new(:kind, :regions_m, :area_m2, :reason, :left_remainders_m, :right_remainders_m,
                          :partition, keyword_init: true) do
        def paired?
          kind == :full || kind == :partial
        end

        # The first shared region's outline, which is the only one unless `partition` is set.
        def polygon_m
          regions_m&.first&.first
        end

        def to_h
          { "kind" => kind.to_s, "area_m2" => area_m2, "reason" => reason }.compact
        end
      end

      module_function

      def between(left, right, plane_tolerance_m:, angle_tolerance_degrees:, point_tolerance_m:,
                  ignore_shallow: true)
        return none unless coplanar?(left, right, plane_tolerance_m)

        aligned = alignment(left.normal, right.normal, angle_tolerance_degrees)
        return none unless aligned

        if aligned == :same && FaceGeometry.same_outline?(left, right, point_tolerance_m)
          return Result.new(:kind => :same_normal, :area_m2 => left.area_m2)
        end

        if FaceGeometry.equivalent_full_face?(left, right, :plane_tolerance_m => plane_tolerance_m,
                                                           :angle_tolerance_degrees => angle_tolerance_degrees,
                                                           :point_tolerance_m => point_tolerance_m)
          return Result.new(:kind => :full, :regions_m => [left.loops_m], :area_m2 => left.area_m2)
        end

        shared = shared_region(left, right)
        if ignore_shallow && [:sliver, :unsupported].include?(shared.kind)
          return none if shallow_contact?(left, right, point_tolerance_m)
        end

        # Beyond point tolerance, a same-normal overlap is a modelling error even when
        # too small to cut. Without an area the overlay could not establish an overlap.
        if aligned == :same && shared.area_m2
          return Result.new(:kind => :same_normal, :area_m2 => shared.area_m2)
        end

        if shared.kind == :partial &&
           ((left.has_glued_instances && !shared.left_remainders_m.empty?) ||
            (right.has_glued_instances && !shared.right_remainders_m.empty?))
          return Result.new(:kind => :glued_instances, :area_m2 => shared.area_m2,
                            :reason => "a Face with glued instances is not cut by this solver")
        end

        shared
      end

      # The two outlines clipped against each other in their shared plane, with what each Face would
      # be left holding. The clip needs two convex polygons to run at all; every other shape is laid
      # over instead.
      def shared_region(left, right)
        basis = plane_basis(left.normal, left.outer_loop.first)
        subject, clip = [left, right].map { |face| face.loops_m.map { |loop| project(loop, basis) } }
        return laid_over(subject, clip, basis) unless convex_shape?(subject) && convex_shape?(clip)

        clipped(subject.first, clip.first, basis)
      end

      # A pair may be very slightly out of parallel. Measure on the plane halfway
      # between the two normals, independent of which Face supplied the cut plane.
      def shallow_contact?(left, right, tolerance)
        sign = dot3(left.normal, right.normal).negative? ? -1 : 1
        normal = normalize(left.normal.zip(right.normal).map { |a, b| a + (sign * b) })
        points = (left.loops_m + right.loops_m).flatten(1)
        basis = plane_basis(normal, points.min)

        # Allow two floating-point steps per endpoint for placement and unit conversion.
        # Project their uncertainty along each edge normal. At a corner, where the
        # direction varies, the diagonal of the uncertainty box bounds every direction.
        errors = points.transpose.map do |axis|
          value = axis.map(&:abs).max.to_f
          4 * (value.next_float - value)
        end
        _, u, v = basis
        roundoff = lambda do |dx, dy|
          direction = u.zip(v).map { |x, y| ((x * dx) + (y * dy)).abs }
          dot3(errors, direction)
        end

        # Discard out-of-plane noise before checking straight runs. Each outline
        # can spend only half the uncertainty across the span on simplification.
        projected = [left, right].map { |face| face.loops_m.map { |loop| project(loop, basis) } }
        extent = projected.flatten.map(&:abs).max
        local_error = [4 * Float::EPSILON * extent, 2 * CLIP_ROUNDOFF_M].max
        precision = lambda do |(dx, dy, _)|
          length = Math.hypot(dx, dy)
          across = length.zero? ? 0.0 : roundoff.call(-dy / length, dx / length)
          [(local_error + across) / 2, ROUNDOFF_M].min
        end
        a, b = projected.map { |shape| shape.map { |loop| PolygonOverlay.corners(loop, &precision) } }
        radius = tolerance + local_error
        corner_error = Math.hypot(dot3(errors, u.map(&:abs)), dot3(errors, v.map(&:abs)))
        ContactDepth.shallow?(a, b, radius, radius + corner_error, &roundoff)
      end

      def clipped(subject, clip, basis)
        # Sutherland-Hodgman reads "inside" from one winding. Projecting a Face onto its own plane
        # can yield either, depending on which way the plane's frame happens to fall, so the clip
        # polygon is turned counter-clockwise before it is used as a set of half-planes.
        polygon = clip_polygon(subject, counter_clockwise(clip))
        return none if polygon.length < 3

        area = polygon_area(polygon)
        return none if area <= 0.0

        cut(basis, subject, clip, polygon, area)
      end

      # The thresholds apply to everything the cut would create, not only to the shared piece.
      #
      # The two thresholds are checked against different things, because the host makes one Face
      # per remainder and not one per convex piece: a shared region drawn inside a wall leaves a
      # single Face with a hole in it, not four strips. So area is judged on the Faces that will
      # actually exist, while width is judged on the convex decomposition, which is what finds the
      # narrowest neck of a remainder however the host chooses to represent it.
      def cut(basis, subject, clip, polygon, area)
        left_rest = difference(subject, polygon)
        right_rest = difference(clip, polygon)
        return sliver(area) if too_small?(polygon)
        return sliver(area) if remainder_too_small?(left_rest) || remainder_too_small?(right_rest)
        return sliver(area) if (left_rest + right_rest).any? { |piece| minimum_width(piece) < MINIMUM_WIDTH_M }

        Result.new(:kind => :partial, :regions_m => [[unproject(polygon, basis)]], :area_m2 => area,
                   :left_remainders_m => left_rest.map { |piece| unproject(piece, basis) },
                   :right_remainders_m => right_rest.map { |piece| unproject(piece, basis) })
      end

      # The same decision for concave outlines and holes, where the two Faces may share several
      # separate regions. Each part the overlay gives is one Face the host will make, so both
      # thresholds are judged on it directly. One part under a threshold skips the whole pair.
      def laid_over(subject, clip, basis)
        subject, clip = [subject, clip].map { |loops| loops.map { |loop| PolygonOverlay.corners(loop) } }
        parts = PolygonOverlay.call(subject, clip, ROUNDOFF_M)
        return unsupported("the two outlines could not be compared") unless parts
        return none if parts.shared.empty?

        area = parts.shared.sum { |part| PolygonOverlay.area(part) }
        return sliver(area) if parts.to_a.flatten(1).any? { |part| part_too_small?(part) }
        if parts.shared.any? { |part| PolygonOverlay.pinched?(part, ROUNDOFF_M) }
          return unsupported("the shared region touches itself at a point", area)
        end
        unless outlines_to_draw(subject, parts.shared, parts.left_rest) &&
               outlines_to_draw(clip, parts.shared, parts.right_rest)
          return unsupported("the cut would have to run round a hole in a Face", area)
        end

        left_rest, right_rest = [parts.left_rest, parts.right_rest].map do |rest|
          rest.map { |part| unproject(part.first, basis) }
        end
        Result.new(:kind => left_rest.empty? && right_rest.empty? ? :full : :partial, :partition => true,
                   :regions_m => parts.shared.map { |part| part.map { |loop| unproject(loop, basis) } },
                   :area_m2 => area, :left_remainders_m => left_rest, :right_remainders_m => right_rest)
      end

      def part_too_small?(part)
        PolygonOverlay.area(part) < MINIMUM_AREA_M2 || PolygonOverlay.narrower_than?(part, MINIMUM_WIDTH_M)
      end

      # The outlines that cut `face` into its shared regions and what is left, largest first, or nil
      # when there is no safe set.
      #
      # An outline is never drawn round a hole the Face already has, because nobody has measured
      # whether the host would keep that hole or fill it. A region round such a hole is left standing
      # by cutting away everything beside it. An outline the earlier cuts already made is not drawn
      # again.
      def outlines_to_draw(face, regions, rest)
        drawn = if face.length == 1
                  regions.flatten(1)
                else
                  ringed, plain = regions.partition { |region| region.length > 1 }
                  beside = ringed.empty? ? plain : plain + rest
                  return nil if ringed.length > 1 || beside.any? { |part| part.length > 1 }

                  beside.map(&:first)
                end
        parts = [face]
        drawn.sort_by.with_index { |outline, index| [-polygon_area(outline), index] }.select do |outline|
          next false if parts.any? { |part| FaceGeometry.loop_equal?(part.first, outline, ROUNDOFF_M) }

          cuts = parts.map { |part| PolygonOverlay.call(part, [outline], ROUNDOFF_M) }
          return nil unless cuts.all?

          parts = cuts.flat_map { |cut| cut.shared + cut.left_rest }
          true
        end
      end

      # What one side keeps, judged per Face the host will actually make.
      #
      # The convex decomposition is not that list. A shared region sitting wholly inside a Face
      # leaves a ring of pieces that touch each other, and the host makes one Face with a hole out
      # of it; a region cutting clean across leaves pieces that touch nothing, and the host makes
      # one Face each. So the pieces are grouped by whether they touch, and the area floor is
      # applied to each group.
      def remainder_too_small?(pieces)
        return false if pieces.empty?

        connected(pieces).any? { |group| group.sum { |piece| polygon_area(piece) } < MINIMUM_AREA_M2 }
      end

      # Pieces that share a boundary belong to the same Face. Two convex pieces of one decomposition
      # meet along a whole edge when they touch, so sharing two distinct corners is the test; one
      # shared corner is a touch at a point, which does not join two Faces.
      def connected(pieces)
        groups = pieces.map { |piece| [piece] }
        merged = true
        while merged
          merged = false
          groups.combination(2).each do |left, right|
            next unless left.any? { |a| right.any? { |b| adjacent?(a, b) } }

            left.concat(right)
            groups.delete(right)
            merged = true
            break
          end
        end
        groups
      end

      def adjacent?(left, right)
        shared = left.count { |point| right.any? { |other| same_point?(point, other) } }
        shared >= 2
      end

      def too_small?(polygon)
        polygon_area(polygon) < MINIMUM_AREA_M2 || minimum_width(polygon) < MINIMUM_WIDTH_M
      end

      # What is left of `subject` once `clip` is taken out of it, as convex pieces. One piece per
      # clip edge: the part of the subject outside that edge but inside every edge before it. For a
      # convex clip that decomposition is exact and never overlaps itself.
      def difference(subject, clip)
        ccw = counter_clockwise(clip)
        ccw.each_index.filter_map do |index|
          piece = clip_against_edge(subject, ccw[index], ccw[(index + 1) % ccw.length], :outside)
          index.times do |earlier|
            break if piece.length < 3

            piece = clip_against_edge(piece, ccw[earlier], ccw[(earlier + 1) % ccw.length])
          end
          piece if piece.length >= 3 && polygon_area(piece) > 0.0
        end
      end

      # Plan every shared region on one original Face together. Pairwise-valid cuts can leave a
      # sliver between neighbours, so the final remainder must be checked after all subtractions.
      # `outlines_m` is what to draw on the Face; an empty list means it is the shared region already.
      #
      # `laid_over` says that a match in the connected set was laid over. Every Face in the set is then
      # judged the same way, even a convex one cut into convex regions: clipping would judge the width
      # of pieces that only its own construction lines make.
      def partition(geometry, regions_m, laid_over:)
        basis = plane_basis(geometry.normal, geometry.outer_loop.first)
        original, *regions = [geometry.loops_m, *regions_m].map do |loops|
          loops.map { |loop| project(loop, basis) }
        end
        return outline_partition(original, regions, basis) if laid_over
        return nil unless [original, *regions].all? { |shape| convex_shape?(shape) }

        convex_partition(original.first, regions.map(&:first), regions_m.map(&:first))
      end

      def outline_partition(original, regions, basis)
        original, *regions = [original, *regions].map { |loops| loops.map { |loop| PolygonOverlay.corners(loop) } }
        rest = regions.reduce([original]) { |parts, region| parts && without(parts, region) }
        return nil unless rest

        area = PolygonOverlay.area(original)
        rest_area = rest.sum { |part| PolygonOverlay.area(part) }
        # Regions that overlap each other, or reach outside the Face, add up to more than the Face.
        total = rest_area + regions.sum { |region| PolygonOverlay.area(region) }
        return nil if (total - area).abs > area_tolerance(area)
        return nil if (regions + rest).any? { |part| part_too_small?(part) }

        outlines = outlines_to_draw(original, regions, rest)
        outlines && { :remainder_count => rest.length, :remainder_area_m2 => rest_area,
                      :outlines_m => outlines.map { |outline| unproject(outline, basis) } }
      end

      def without(parts, region)
        cuts = parts.map { |part| PolygonOverlay.call(part, region, ROUNDOFF_M) }
        cuts.flat_map(&:left_rest) if cuts.all?
      end

      # The convex pieces are an upper bound on native remainder Faces, not an assumed host result.
      def convex_partition(original, polygons, polygons_m)
        return nil if polygons.any? { |polygon| too_small?(polygon) }

        polygons.combination(2).each do |left, right|
          intersection = clip_polygon(left, counter_clockwise(right))
          return nil if intersection.length >= 3 && polygon_area(intersection) > 1.0e-8
        end

        remainder = [original]
        polygons.each do |polygon|
          inside = clip_polygon(original, counter_clockwise(polygon))
          return nil if (polygon_area(inside) - polygon_area(polygon)).abs > 1.0e-7

          remainder = remainder.flat_map { |piece| difference(piece, polygon) }
        end
        total = remainder.sum { |piece| polygon_area(piece) } + polygons.sum { |piece| polygon_area(piece) }
        return nil if (total - polygon_area(original)).abs > area_tolerance(polygon_area(original))
        return nil if remainder_too_small?(remainder)
        return nil if remainder.any? { |piece| minimum_width(piece) < MINIMUM_WIDTH_M }

        rest_area = remainder.sum { |piece| polygon_area(piece) }
        # Regions that cover the Face leave the last one standing once the others are cut.
        { :remainder_count => remainder.length, :remainder_area_m2 => rest_area,
          :outlines_m => rest_area <= 1.0e-7 ? polygons_m[0...-1] : polygons_m }
      end

      # How far the parts of a cut Face may add up from the whole, before and after the host cuts it.
      def area_tolerance(area_m2)
        [1.0e-6, area_m2 * 1.0e-8].max
      end

      # Sutherland-Hodgman: carry the subject through one half-plane per clip edge.
      def clip_polygon(subject, clip)
        clip.each_with_index.reduce(subject) do |current, (point, index)|
          break [] if current.empty?

          following = clip[(index + 1) % clip.length]
          clip_against_edge(current, point, following)
        end
      end

      def clip_against_edge(polygon, edge_start, edge_end, side = :inside)
        result = []
        polygon.each_with_index do |point, index|
          previous = polygon[index - 1]
          keep = inside?(point, edge_start, edge_end, side)
          kept_previous = inside?(previous, edge_start, edge_end, side)
          result << intersection(previous, point, edge_start, edge_end) if keep != kept_previous
          result << point if keep
        end
        dedupe(result)
      end

      def inside?(point, edge_start, edge_end, side = :inside)
        value = cross(edge_start, edge_end, point)
        side == :inside ? value >= -1.0e-12 : value <= 1.0e-12
      end

      def intersection(from, to, edge_start, edge_end)
        first = cross(edge_start, edge_end, from)
        second = cross(edge_start, edge_end, to)
        span = first - second
        return from if span.abs < 1.0e-15

        ratio = first / span
        [from[0] + ((to[0] - from[0]) * ratio), from[1] + ((to[1] - from[1]) * ratio)]
      end

      def cross(origin, target, point)
        ((target[0] - origin[0]) * (point[1] - origin[1])) - ((target[1] - origin[1]) * (point[0] - origin[0]))
      end

      def convex_shape?(loops)
        loops.length == 1 && convex?(loops.first)
      end

      # Counter-clockwise, so a clip polygon's inside test has one sign. A degenerate outline is not
      # convex for this purpose: it has no interior to clip against.
      def convex?(polygon)
        return false if polygon.length < 3

        signs = polygon.each_index.map do |index|
          value = cross(polygon[index - 1], polygon[index], polygon[(index + 1) % polygon.length])
          value.abs < 1.0e-12 ? 0 : (value.positive? ? 1 : -1)
        end.reject(&:zero?)
        return false if signs.empty?

        signs.uniq.length == 1
      end

      def counter_clockwise(polygon)
        signed = polygon.each_index.sum do |index|
          following = polygon[(index + 1) % polygon.length]
          (polygon[index][0] * following[1]) - (following[0] * polygon[index][1])
        end
        signed.negative? ? polygon.reverse : polygon
      end

      def polygon_area(polygon)
        doubled = polygon.each_index.sum do |index|
          following = polygon[(index + 1) % polygon.length]
          (polygon[index][0] * following[1]) - (following[0] * polygon[index][1])
        end
        doubled.abs / 2.0
      end

      # The narrowest the region gets: the smallest distance from any vertex to a non-adjacent edge,
      # bounded by the shortest edge. A region that is thin anywhere is one the host should not cut.
      def minimum_width(polygon)
        edges = polygon.each_index.map { |index| [polygon[index], polygon[(index + 1) % polygon.length]] }
        shortest = edges.map { |from, to| distance(from, to) }.min
        spans = polygon.flat_map do |point|
          edges.reject { |from, to| same_point?(from, point) || same_point?(to, point) }
               .map { |from, to| distance_to_segment(point, from, to) }
        end
        [shortest, *spans].compact.min || 0.0
      end

      def distance_to_segment(point, from, to)
        length = distance(from, to)
        return distance(point, from) if length < 1.0e-12

        along = (((point[0] - from[0]) * (to[0] - from[0])) + ((point[1] - from[1]) * (to[1] - from[1]))) /
                (length * length)
        clamped = [[along, 0.0].max, 1.0].min
        distance(point, [from[0] + ((to[0] - from[0]) * clamped), from[1] + ((to[1] - from[1]) * clamped)])
      end

      def distance(from, to)
        Math.sqrt(((to[0] - from[0])**2) + ((to[1] - from[1])**2))
      end

      def same_point?(left, right)
        distance(left, right) < CLIP_ROUNDOFF_M
      end

      def dedupe(polygon)
        polygon.each_with_index.reject { |point, index| same_point?(point, polygon[index - 1]) }.map(&:first)
      end

      # An orthonormal frame on the shared plane, so the clip runs in two dimensions and the result
      # comes back as world points the caller can draw.
      def plane_basis(normal, origin)
        seed = normal[0].abs < 0.9 ? [1.0, 0.0, 0.0] : [0.0, 1.0, 0.0]
        u = normalize(cross3(normal, seed))
        [origin, u, normalize(cross3(normal, u))]
      end

      def project(points, basis)
        origin, u, v = basis
        points.map do |point|
          relative = [point[0] - origin[0], point[1] - origin[1], point[2] - origin[2]]
          [dot3(relative, u), dot3(relative, v)]
        end
      end

      def unproject(points, basis)
        origin, u, v = basis
        points.map do |(a, b)|
          [origin[0] + (u[0] * a) + (v[0] * b), origin[1] + (u[1] * a) + (v[1] * b),
           origin[2] + (u[2] * a) + (v[2] * b)]
        end
      end

      def coplanar?(left, right, tolerance)
        left.loops_m.flatten(1).all? { |point| (dot3(right.normal, point) - right.plane_offset_m).abs <= tolerance }
      end

      # :opposed is the adjacency case; :same is the overlapping-Zones modeling error.
      def alignment(left, right, tolerance_degrees)
        limit = Math.cos(tolerance_degrees * Math::PI / 180.0) - 1.0e-12
        value = dot3(left, right)
        return :opposed if value <= -limit
        return :same if value >= limit

        nil
      end

      def cross3(left, right)
        [(left[1] * right[2]) - (left[2] * right[1]), (left[2] * right[0]) - (left[0] * right[2]),
         (left[0] * right[1]) - (left[1] * right[0])]
      end

      def dot3(left, right)
        left.zip(right).sum { |a, b| a * b }
      end

      def normalize(vector)
        length = Math.sqrt(vector.sum { |value| value**2 })
        raise CodedError.new("geometry.invalid", "The Face plane has no direction.") if length < 1.0e-12

        vector.map { |value| value / length }
      end

      def none
        Result.new(:kind => :none)
      end

      def sliver(area)
        Result.new(:kind => :sliver, :area_m2 => area,
                   :reason => "the shared region is under #{MINIMUM_AREA_M2} m2 or #{MINIMUM_WIDTH_M} m wide")
      end

      def unsupported(reason, area = nil)
        Result.new(:kind => :unsupported, :area_m2 => area, :reason => reason)
      end

      private_class_method :shared_region, :shallow_contact?, :clipped, :laid_over,
                           :part_too_small?, :outlines_to_draw, :outline_partition, :without, :convex_partition,
                           :convex_shape?, :cut, :remainder_too_small?, :connected, :adjacent?, :too_small?,
                           :counter_clockwise, :clip_against_edge, :inside?, :intersection, :cross,
                           :polygon_area, :minimum_width, :distance_to_segment, :distance,
                           :same_point?, :dedupe, :plane_basis, :project, :unproject, :coplanar?,
                           :alignment, :cross3, :dot3, :normalize, :none, :sliver, :unsupported
    end
  end
end
