# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # The pieces of earlier cuts that can be one wall again, read from the Model for Plan.
      #
      # Pieces are joined when they share one `cut_id` in one Zone and one parent, are still Outdoors or Ground
      # walls (Plan reads no other), and make one outline (Rejoin). Each Edge of the old line must bound exactly
      # two of them: erasing an Edge that also bounds a third Face would take that Face with it. Pieces that
      # fail any of these are walls of their own, as they stand.
      module JoinedWalls
        DICTIONARY_PREFIX = "ph_composer."
        POINT_TOLERANCE_IN = Adjacency::POINT_TOLERANCE_M / FaceGeometry::INCH_TO_M

        module_function

        # `walls` in path order, each group of joinable pieces replaced by one joined Plan::Wall where its first
        # piece stood.
        def call(walls)
          joined = {}
          walls.group_by { |wall| cut_key(wall) }.each do |key, pieces|
            next if key.nil? || pieces.length < 2

            wall = join(pieces)
            pieces.each { |piece| joined[piece.key] = wall } if wall
          end
          walls.filter_map do |wall|
            whole = joined[wall.key]
            next wall unless whole
            next whole if whole.members.first.equal?(wall)
          end
        end

        # Whether an Edge of the old line carries a record of any PH-Composer feature, or erasing the old line
        # would heal two collinear perimeter Edge halves that carry differing `ph_composer.*` records
        # (context/SKETCHUP_HOST_BEHAVIOR.md, "Components, glue and edge attributes"). Either would erase or drop
        # a record, so the wall is left in its pieces. Zones reads the dictionary names and values without naming
        # any other feature.
        def line_assigned?(wall)
          wall.line_edges.any? { |edge| !edge_records(edge).empty? } || healed_edge_conflict?(wall)
        end

        def healed_edge_conflict?(wall)
          line_edges = wall.line_edges
          other_edges = wall.occurrence.entities.to_a.grep(Sketchup::Edge) - line_edges
          endpoints = line_edges.flat_map { |edge| [edge.start.position, edge.end.position] }
          endpoints.any? do |point|
            meeting = other_edges.select { |edge| meets_point?(edge, point) }
            meeting.combination(2).any? do |first, second|
              collinear_through?(first, second, point) && edge_records(first) != edge_records(second)
            end
          end
        end

        def edge_records(edge)
          Array(edge.attribute_dictionaries).each_with_object({}) do |dictionary, found|
            next unless dictionary.name.start_with?(DICTIONARY_PREFIX)

            values = dictionary.each_with_object({}) { |(key, value), pairs| pairs[key] = value }
            found[dictionary.name] = values unless values.empty?
          end
        end

        def meets_point?(edge, point)
          same_point?(edge.start.position, point) || same_point?(edge.end.position, point)
        end

        def same_point?(left, right)
          Math.sqrt(((left.x - right.x)**2) + ((left.y - right.y)**2) + ((left.z - right.z)**2)) <= POINT_TOLERANCE_IN
        end

        def collinear_through?(first, second, point)
          far_first = same_point?(first.start.position, point) ? first.end.position : first.start.position
          far_second = same_point?(second.start.position, point) ? second.end.position : second.start.position
          v1 = [far_first.x - point.x, far_first.y - point.y, far_first.z - point.z]
          v2 = [far_second.x - point.x, far_second.y - point.y, far_second.z - point.z]
          l1 = Vector3.length(v1)
          l2 = Vector3.length(v2)
          l1 > POINT_TOLERANCE_IN && l2 > POINT_TOLERANCE_IN && (Vector3.dot(v1, v2) / (l1 * l2)) < -1.0 + 1.0e-6
        end

        def cut_key(wall)
          cut_id = wall.record.dig("grade", "cut_id")
          cut_id && [wall.occurrence.zone.path, wall.occurrence.path[0...-1], cut_id]
        end

        def join(pieces)
          first = pieces.first
          edges = FaceSplit.edges_between(pieces.map { |piece| piece.occurrence.entity })
          return nil if edges.empty? || edges.any? { |edge| edge.faces.length != 2 }

          loops_m = Rejoin.outline(pieces.map(&:geometry), Adjacency::POINT_TOLERANCE_M)
          return nil unless loops_m

          Plan::Wall.new(:occurrence => first.occurrence, :record => first.record,
                         :geometry => FaceGeometry.build(:loops_m => loops_m, :normal => first.geometry.normal),
                         :members => pieces, :line_edges => edges)
        end
      end
    end
  end
end
