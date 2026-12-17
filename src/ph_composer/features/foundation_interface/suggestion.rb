# frozen_string_literal: true

module PhComposer
  module FoundationInterface
    # The values a Building Segment's foundation interfaces take from the Model where the user typed none, worked
    # out in pure Ruby over detached Face values (`Face`). The `segment.suggest` query and the export both call it
    # on Faces read from one captured snapshot (Live), so the dialog and the file give the same numbers. The rules
    # are in context/CONTRACTS.md, "Foundation interfaces".
    #
    # The Model is taken as drawn to the outside of the envelope. A Heated basement's area and perimeter move in by
    # each exposed Wall's Assembly thickness, as Phius measures them from the inside of the walls (2024 Certification
    # Guidebook, 1.4.4.4); the other two types are measured at the outside.
    module Suggestion
      # One Face of an exported Zone: its Zone and Building Segment, its type and boundary condition (nil when
      # unclassified), its world loops in metres, and its Assembly's construction resistance (no films) and
      # thickness, nil where it has no Assembly or none can be worked out.
      Face = Struct.new(:zone_id, :zone_name, :segment_id, :face_type, :boundary_condition, :loops_m, :area_m2,
                        :r_construction_m2k_w, :thickness_m, keyword_init: true) do
        def ground_floor?
          face_type == "Floor" && boundary_condition == "Ground"
        end

        def ground_wall?
          face_type == "Wall" && boundary_condition == "Ground"
        end
      end

      # What the Model gives one interface: each of its type's values, nil where none was found, with the reason
      # for each nil; the Zones whose Ground floors it covers, how many floors, and the Wall thicknesses it moved
      # in by (a Heated basement's only).
      Found = Struct.new(:type, :values, :reasons, :zone_ids, :floor_count, :wall_thicknesses_m,
                         keyword_init: true) do
        def to_h
          { "type" => type, "values" => values, "reasons" => reasons, "zone_ids" => zone_ids,
            "floor_count" => floor_count, "wall_thicknesses_m" => wall_thicknesses_m }
        end
      end

      # The film inside each Face, as the Assembly editor uses (ISO 6946). A Ground Face has no outside film.
      RSI_M2K_W = { "Floor" => 0.17, "Wall" => 0.13 }.freeze
      BASEMENT = "heated_basement"
      # The values this works out; every other value of a type is the user's, or its default.
      FROM_MODEL = %w[floor_area_m2 floor_u_w_m2k exposed_perimeter_m depth_below_grade_m wall_u_w_m2k].freeze
      # Kept and dropped Wall boundary conditions along an exposed edge. An Attached zone is not conditioned, so
      # its side counts; conditioned space beyond a Surface or Adiabatic Wall does not (1.4.4.4).
      EXPOSED = %w[Outdoors Ground AttachedZone].freeze
      DIGITS = 4

      module_function

      # One Found per entry of `types`, in order, for Building Segment `segment_id`. `faces` are the Faces of every
      # exported Zone, so an edge another Segment's Ground floor runs along is not exposed.
      def call(faces, segment_id, types)
        mine = faces.select { |face| face.segment_id == segment_id }
        floors = mine.select(&:ground_floor?)
        shares = share_out(floors, mine, types)
        types.each_with_index.map do |type, index|
          share = shares[index]
          share.is_a?(String) ? none(type, share) : found(type, share, faces, mine)
        end
      end

      # What Building Segment `segment_id` has against the ground, whatever its interfaces: how many Ground Faces,
      # Ground floors and Ground Walls, and the Ground floors' area at the outside, rounded. The panel shows it while
      # the Segment has no interface, and starts the first one as a Heated basement where a Wall is Ground.
      def ground(faces, segment_id)
        mine = faces.select { |face| face.segment_id == segment_id && face.boundary_condition == "Ground" }
        floors = mine.select(&:ground_floor?)
        { "face_count" => mine.length, "floor_count" => floors.length,
          "floor_area_m2" => floors.sum(&:area_m2).round(DIGITS), "wall_count" => mine.count(&:ground_wall?) }
      end

      # Each interface's Ground floors, or the reason it has none (a String), by its place in `types`.
      def share_out(floors, mine, types)
        if floors.empty?
          return types.map { "No Face in this Segment is a Ground floor." }
        elsif types.length == 1
          return [floors]
        end

        basements = types.count(BASEMENT)
        unless types.length == 2 && basements == 1
          reason = "#{types.length == 2 ? 'Two' : 'Three'} interfaces could cover these floors, so none is " \
                   "worked out."
          return types.map { reason }
        end

        walled = mine.select(&:ground_wall?).map(&:zone_id).uniq
        basement, rest = groups(floors).partition { |group| group.any? { |floor| walled.include?(floor.zone_id) } }
        types.map do |type|
          if type == BASEMENT
            next basement.flatten unless basement.empty?

            "No Ground floor in this Segment is in a Zone with a Ground Wall."
          else
            next rest.flatten unless rest.empty?

            "The Heated basement covers every Ground floor in this Segment."
          end
        end
      end

      # The Ground floors in groups that join: two join where they share a length of edge at the same height.
      def groups(floors)
        edges = floors.flat_map { |floor| PlanEdges.directed(floor) }
        grid = PlanEdges::Grid.new(edges)
        parent = floors.each_with_object({}.compare_by_identity) { |floor, found| found[floor] = floor }
        root = ->(floor) { parent[floor] == floor ? floor : (parent[floor] = root.call(parent[floor])) }
        edges.each do |edge|
          grid.near(edge.from, edge.to).each do |other|
            next if other.face.equal?(edge.face) || !PlanEdges.shared_length?(edge, other)

            parent[root.call(edge.face)] = root.call(other.face)
          end
        end
        floors.group_by { |floor| root.call(floor).object_id }.values
      end

      def none(type, reason)
        keys = Segment::TYPES.fetch(type).keys
        reasons = keys.to_h { |key| [key, FROM_MODEL.include?(key) ? reason : not_read(key)] }
        Found.new(:type => type, :values => keys.to_h { |key| [key, nil] }, :reasons => reasons, :zone_ids => [],
                  :floor_count => 0, :wall_thicknesses_m => [])
      end

      def found(type, floors, faces, mine)
        area = floors.sum(&:area_m2)
        edges = exposed_edges(floors, faces, mine)
        outside = outside_perimeter(edges)
        results = { "floor_area_m2" => [area, nil], "exposed_perimeter_m" => outside,
                    "floor_u_w_m2k" => u_value(floors, "Floor", "Ground floor", "floor U-value") }
        inside = nil
        if type == BASEMENT
          walls = mine.select(&:ground_wall?)
          results["depth_below_grade_m"] = depth(walls, outside)
          results["wall_u_w_m2k"] = u_value(walls, "Wall", "Ground Wall", "basement wall U-value",
                                            "No Wall in these Zones is Ground, so the wall U-value is unknown.")
          inside, reason = outside[0] ? inside(edges, area) : outside
          results["floor_area_m2"] = [inside && (area - inside.band_m2), reason]
          results["exposed_perimeter_m"] = [inside&.perimeter_m, reason]
        end
        pairs = Segment::TYPES.fetch(type).keys.to_h do |key|
          [key, exportable(key, *results.fetch(key) { [nil, not_read(key)] })]
        end
        Found.new(:type => type, :values => pairs.transform_values(&:first),
                  :reasons => pairs.filter_map { |key, (value, reason)| [key, reason] if value.nil? }.to_h,
                  :zone_ids => floors.map(&:zone_id).uniq.sort, :floor_count => floors.length,
                  :wall_thicknesses_m => inside ? inside.thicknesses_m : [])
      end

      # `[value, reason]` with the value rounded, or none where the rounded value is outside the range the export
      # takes, so a degenerate Model never passes a number Python would refuse.
      def exportable(key, value, reason)
        return [nil, reason] if value.nil?

        rounded = value.round(DIGITS)
        definition = Segment::VALUES.fetch(key)
        return [rounded, nil] if definition.above_zero ? rounded.positive? : rounded >= 0

        [nil, "The Model gives a #{definition.label} of #{rounded}, which is not one the export takes."]
      end

      def not_read(key)
        "PH-Composer does not read the #{Segment::VALUES.fetch(key).label} from the Model."
      end

      # The exposed perimeter at the outside, as `[value, reason]`.
      def outside_perimeter(edges)
        return [nil, edges] if edges.is_a?(String)

        length = edges.sum { |edge, _wall| edge.length_m }
        length.positive? ? [length, nil] : [nil, "No edge of these floors is exposed."]
      end

      # The area-weighted U-value of `faces` with the inside film for `face_type` and none outside, as
      # `[value, reason]`. An Assembly's own U-value is not used: its films follow its exterior condition, which may
      # not be Ground.
      def u_value(faces, face_type, noun, label, empty = nil)
        return [nil, empty] if faces.empty?

        missing = faces.find { |face| face.r_construction_m2k_w.nil? }
        if missing
          return [nil, "A #{noun} in Zone #{missing.zone_name} has no Assembly with a thermal resistance, so the " \
                       "#{label} is unknown."]
        end

        film = RSI_M2K_W.fetch(face_type)
        conductance = faces.sum { |face| face.area_m2 / (face.r_construction_m2k_w + film) }
        [conductance / faces.sum(&:area_m2), nil]
      end

      # Mean depth below grade: the Segment's Ground Wall area over the exposed perimeter at the outside, so an open
      # side of a walk-out adds perimeter and no Ground Wall.
      def depth(walls, (perimeter, reason))
        return [nil, reason] unless perimeter
        return [nil, "No Wall in these Zones is Ground, so the depth is unknown."] if walls.empty?

        [walls.sum(&:area_m2) / perimeter, nil]
      end

      # The exposed lengths of `floors`' edges, each with the Wall over it: `[[piece, wall], ...]`, or the reason
      # the perimeter is unknown. A length another exported Ground floor runs along the other way is a joint, a
      # party line or the edge of a pit, so it is not exposed; nor is one under a Surface, Adiabatic or air boundary
      # Wall.
      def exposed_edges(floors, faces, mine)
        others = PlanEdges::Grid.new(faces.select(&:ground_floor?).flat_map { |floor| PlanEdges.directed(floor) })
        walls_by_zone = mine.reject { |face| %w[Floor RoofCeiling].include?(face.face_type) }.group_by(&:zone_id)
        edges = []
        floors.each do |floor|
          walls = Array(walls_by_zone[floor.zone_id]).flat_map { |wall| wall_edges(wall) }
          PlanEdges.directed(floor).each do |piece|
            PlanEdges.unopposed(piece, others).each do |part|
              PlanEdges.covered_by(part, walls).each do |length, wall|
                if wall.nil? || wall.face_type.nil? || (wall.face_type == "Wall" && wall.boundary_condition.nil?)
                  return "Zone #{floor.zone_name} has a Ground floor edge with no classified Wall on it, so the " \
                         "exposed perimeter is unknown."
                end
                edges << [length, wall] if wall.face_type == "Wall" && EXPOSED.include?(wall.boundary_condition)
              end
            end
          end
        end
        edges
      end

      def wall_edges(wall)
        wall.loops_m.flat_map do |loop|
          loop.each_with_index.map { |point, index| [point, loop[(index + 1) % loop.length], wall] }
        end
      end

      # A Heated basement's exposed edges moved in to the inside of their Walls.
      Inside = Struct.new(:perimeter_m, :band_m2, :thicknesses_m, keyword_init: true)

      # A Heated basement moved in to the inside of its exposed Walls: the perimeter, the band of floor between the
      # outside and inside lines and the thicknesses used, as `[Inside, nil]`, or `[nil, reason]` when a Wall has no
      # Assembly or the Walls are too thick for the floor.
      #
      # Edge e has outside length L and Wall thickness t. Where exactly two exposed edges a and b meet, with turn φ
      # from a to b (positive at an outside corner), each is cut back by the distance from the corner to where the
      # two inside lines cross: a by (t_b - t_a cos φ) / sin φ, and b the same with a and b swapped; nothing when
      # they are in line. An end with no exposed neighbour is not cut back. Then L_in = L less both cuts, and the
      # band is the sum of t (L + L_in) / 2. A 10 m by 8 m floor with 0.3 m Walls gives 33.6 m and 69.56 m².
      #
      # A piece of a split Wall can come out below 0 near a corner; the pieces in line with it make up the
      # difference. A run of pieces in line with no length left as a whole, as across a bump-out no wider than its
      # two Walls, or a band as large as the floor, has no inside to measure.
      def inside(edges, area)
        bare = edges.find { |_edge, wall| wall.thickness_m.nil? }
        if bare
          return [nil, "A Wall on the exposed perimeter in Zone #{bare[1].zone_name} has no Assembly, so its " \
                       "thickness is unknown."]
        end

        thickness = edges.each_with_object({}.compare_by_identity) do |(edge, wall), found|
          found[edge] = wall.thickness_m
        end
        cuts = Hash.new(0.0).compare_by_identity
        run = {}.compare_by_identity
        edges.each { |edge, _wall| run[edge] = edge }
        corners(edges.map(&:first)).each do |before, after|
          angle = PlanEdges.turn(before, after)
          if Math.sin(angle).abs < 1e-9
            run[root(run, before)] = root(run, after) if Math.cos(angle).positive?
            next
          end

          cuts[before] += (thickness[after] - (thickness[before] * Math.cos(angle))) / Math.sin(angle)
          cuts[after] += (thickness[before] - (thickness[after] * Math.cos(angle))) / Math.sin(angle)
        end
        inner = edges.map { |edge, _wall| edge.length_m - cuts[edge] }
        band = edges.each_with_index.sum do |(edge, wall), index|
          wall.thickness_m * (edge.length_m + inner[index]) / 2.0
        end
        by_run = Hash.new(0.0).compare_by_identity
        edges.each_with_index { |(edge, _wall), index| by_run[root(run, edge)] += inner[index] }
        if band >= area || by_run.values.any? { |length| length <= PlanEdges::TOLERANCE_M }
          return [nil, "Moved in by its Walls' thickness, part of the floor is narrower than its Walls, so its " \
                       "inside area and perimeter are unknown."]
        end

        [Inside.new(:perimeter_m => inner.sum, :band_m2 => band,
                    :thicknesses_m => edges.map { |_edge, wall| wall.thickness_m.round(DIGITS) }.uniq.sort), nil]
      end

      # The first piece of the run of pieces in line that `piece` belongs to, in `run` (piece to the next one).
      def root(run, piece)
        run[piece].equal?(piece) ? piece : (run[piece] = root(run, run[piece]))
      end

      # Each place exactly two exposed edges meet, one ending and the next starting, as `[before, after]`.
      def corners(pieces)
        starts = Hash.new { |hash, key| hash[key] = [] }
        ends = Hash.new { |hash, key| hash[key] = [] }
        pieces.each do |piece|
          starts[point_key(piece.from)] << piece
          ends[point_key(piece.to)] << piece
        end
        pieces.filter_map do |before|
          key = point_key(before.to)
          starting = nearby(starts, key)
          [before, starting.first] if nearby(ends, key).length == 1 && starting.length == 1
        end
      end

      def point_key(point)
        point.map { |value| (value / PlanEdges::TOLERANCE_M).round }
      end

      # The entries of `index` within one key step of `key` in each direction, so points either side of a
      # rounding boundary still meet.
      def nearby(index, key)
        steps = [-1, 0, 1]
        steps.product(steps, steps).flat_map do |dx, dy, dz|
          index.fetch([key[0] + dx, key[1] + dy, key[2] + dz], [])
        end.uniq(&:object_id)
      end
    end
  end
end
