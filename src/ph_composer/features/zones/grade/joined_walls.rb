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
        HEALED_CONFLICT_MESSAGE = "Joining would heal a perimeter Edge whose two halves carry different records. " \
                                  "Match or clear those perimeter Edge records first."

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

        # Whether an Edge of the old line carries a non-empty record of any PH-Composer feature, or erasing the
        # seams in `erased_edges` would heal two collinear perimeter Edge halves carrying differing `ph_composer.*`
        # records (context/SKETCHUP_HOST_BEHAVIOR.md, "Components, glue and edge attributes").
        def line_assigned?(wall, erased_edges: wall.line_edges)
          seam_assigned?(wall) || healed_edge_conflict?(wall, :erased_edges => erased_edges)
        end

        # The user-facing refusal message for an assigned seam Edge or a conflicting healed perimeter Edge, or nil.
        def line_blocker_message(wall, seam_message, erased_edges: wall.line_edges)
          return seam_message if seam_assigned?(wall)
          return HEALED_CONFLICT_MESSAGE if healed_edge_conflict?(wall, :erased_edges => erased_edges)

          nil
        end

        def seam_assigned?(wall)
          wall.line_edges.any? { |edge| !edge_records(edge).empty? }
        end

        # SketchUp heals two collinear perimeter halves only when erasing `erased_edges` leaves exactly those two
        # Edges meeting the seam endpoint. Skip immediately when no surviving Edge in the container carries a
        # `ph_composer.*` record, and deduplicate seam endpoints before checking.
        def healed_edge_conflict?(wall, erased_edges: wall.line_edges)
          erased_set = (erased_edges || wall.line_edges).each_with_object({}) { |edge, set| set[edge] = true }
                                                        .compare_by_identity
          surviving = wall.occurrence.entities.to_a.grep(Sketchup::Edge).reject { |edge| erased_set.key?(edge) }
          tagged = surviving.select { |edge| !edge_records(edge).empty? }
          return false if tagged.empty?

          unique_endpoints(wall.line_edges).any? do |point|
            next false unless tagged.any? { |edge| meets_point?(edge, point) }

            meeting = surviving.select { |edge| meets_point?(edge, point) }
            meeting.length == 2 &&
              collinear_through?(meeting[0], meeting[1], point) &&
              edge_records(meeting[0]) != edge_records(meeting[1])
          end
        end

        def unique_endpoints(edges)
          edges.flat_map { |edge| [edge.start.position, edge.end.position] }.each_with_object([]) do |point, kept|
            kept << point unless kept.any? { |known| same_point?(known, point) }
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
