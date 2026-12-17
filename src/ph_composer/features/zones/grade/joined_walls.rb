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

        # Whether an Edge of the old line carries a record of any PH-Composer feature. Joining would erase it, so
        # the wall is left in its pieces. Zones reads the dictionary name only and names no other feature.
        def line_assigned?(wall)
          wall.line_edges.any? do |edge|
            (edge.attribute_dictionaries || []).any? { |dictionary| dictionary.name.start_with?(DICTIONARY_PREFIX) }
          end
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
