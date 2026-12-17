# frozen_string_literal: true

module PhComposer
  module Zones
    # Cutting one Face along planned outlines, inside its own Zone, and reporting what the host made of
    # it. This is the only place the solver touches geometry.
    #
    # It does not decide the result: SketchUp decides how a Face splits, including whether the
    # remainder comes back as one Face with a hole or as several. This reads the container
    # afterwards and reports the coplanar Faces it finds, so the caller matches them by outline and
    # by surviving persistent id rather than assuming either.
    module FaceSplit
      INCH_TO_M = FaceGeometry::INCH_TO_M

      Piece = Struct.new(:entity, :geometry, :persistent_id, keyword_init: true)

      module_function

      # The Face as it stands, for the side a cut would not change.
      def whole(occurrence)
        Piece.new(:entity => occurrence.entity, :persistent_id => occurrence.entity.persistent_id,
                  :geometry => FaceCapture.call(occurrence.entity, occurrence.transform))
      end

      def apply(occurrence, polygon_m)
        apply_many(occurrence, [polygon_m])
      end

      # Capture the original before drawing: its plane finds the pieces, and its whole boundary plans the
      # lines. The native Face may change shape with the first line.
      #
      # Solve refuses a Face with glued instances. Split walls at grade passes `allow_glued`: it has checked
      # that each instance lies wholly on one piece, and glues it to that piece after the cut, because the host
      # leaves every instance glued to the original Face (context/SKETCHUP_HOST_BEHAVIOR.md, "Components, glue
      # and edge attributes").
      def apply_many(occurrence, polygons_m, allow_glued: false)
        if !allow_glued && occurrence.entity.get_glued_instances.any?
          raise CodedError.new("adjacency.glued_instances", "A Face with glued instances cannot be cut.")
        end

        entities = container(occurrence.entity)
        transform = occurrence.transform
        original = FaceCapture.call(occurrence.entity, transform)
        # Anything coplanar that is already there and is not the Face being cut is somebody else's.
        unrelated = coplanar_faces(entities, transform, original).map(&:persistent_id) -
                    [occurrence.entity.persistent_id]
        draw(entities, CutLines.call(polygons_m, original.loops_m, Adjacency::POINT_TOLERANCE_M), transform)

        pieces = coplanar_faces(entities, transform, original)
                 .reject { |piece| unrelated.include?(piece.persistent_id) }
        if pieces.length < 2
          raise CodedError.new("geometry.split_failed",
                               "The host did not split the Face along the shared outline.")
        end

        pieces.map { |piece| facing(piece, original, transform) }
      end

      # The Edges that bound two of `faces`: the line an earlier cut drew between them.
      def edges_between(faces)
        container(faces.first).to_a.grep(Sketchup::Edge).select do |edge|
          edge.faces.count { |face| faces.include?(face) } >= 2
        end
      end

      # Erase the line between the pieces of one earlier cut and answer the one Face the host leaves, which must
      # trace `loops_m`. Erasing an Edge between two Faces in one plane merges them, and a straight edge the line
      # had split heals (context/SKETCHUP_HOST_BEHAVIOR.md, "Cutting one Face into regions that touch"). Which
      # piece's Face survives is the host's choice, so the caller writes every record and every glue itself.
      def join(occurrences, loops_m)
        first = occurrences.first
        faces = occurrences.map(&:entity)
        entities = container(first.entity)
        transform = first.transform
        original = FaceCapture.call(first.entity, transform)
        edges = edges_between(faces)
        if edges.empty? || edges.any? { |edge| edge.faces.length != 2 }
          raise CodedError.new("geometry.split_failed", "The line between the pieces bounds other Faces.")
        end

        unrelated = coplanar_faces(entities, transform, original).map(&:persistent_id) - faces.map(&:persistent_id)
        entities.erase_entities(edges)
        found = tracing(coplanar_faces(entities, transform, original)
                          .reject { |piece| unrelated.include?(piece.persistent_id) }, loops_m)
        unless found.length == 1
          raise CodedError.new("geometry.split_failed", "The host did not join the pieces into one Face.")
        end

        facing(found.first, original, transform)
      end

      # The pieces that trace exactly these loops, the outer loop first, wherever a straight edge has gained a
      # vertex: a cut that ends on an edge adds one to every Face beside it (FaceGeometry.traces_loops?).
      def tracing(pieces, loops_m)
        pieces.select { |piece| FaceGeometry.traces_loops?(piece.geometry, loops_m, Adjacency::POINT_TOLERANCE_M) }
      end

      # A line that closes a part of the Face cuts it. A loop that touches no boundary cuts nothing by
      # itself: its lines still bound fewer than two Faces, and `find_faces` makes the Face inside it.
      def draw(entities, lines_m, transform)
        edges = lines_m.filter_map { |line| entities.add_line(*local_points(line, transform)) }
        edges.each { |edge| edge.find_faces if edge.valid? && edge.faces.length < 2 }
      end

      # The piece, turned to face the way the original did. A Face the host makes from a loop of lines
      # takes its own direction, and a pair needs its two Faces to oppose.
      def facing(piece, original, transform)
        return piece if Vector3.dot(piece.geometry.normal, original.normal).positive?

        piece.entity.reverse!
        Piece.new(:entity => piece.entity, :persistent_id => piece.persistent_id,
                  :geometry => FaceCapture.call(piece.entity, transform))
      end

      # Every Face in the container sharing the original's plane and orientation. A Zone holds the
      # rest of its box in the same collection, and none of that is a result of this cut.
      def coplanar_faces(entities, transform, original)
        entities.to_a.grep(Sketchup::Face).filter_map do |face|
          geometry = FaceCapture.call(face, transform)
          next unless same_plane?(geometry, original)

          Piece.new(:entity => face, :geometry => geometry, :persistent_id => face.persistent_id)
        end
      end

      # On the original's plane, judged by the original's own normal. A piece the host cut may come
      # back wound the other way, which flips its own plane offset, so its offset is not the thing
      # to compare.
      def same_plane?(candidate, original)
        aligned = candidate.normal.zip(original.normal).sum { |a, b| a * b }.abs
        return false unless aligned > 1.0 - 1.0e-6

        candidate.outer_loop.all? do |point|
          offset = point.zip(original.normal).sum { |a, b| a * b }
          (offset - original.plane_offset_m).abs <= Adjacency::PLANE_TOLERANCE_M
        end
      end

      def local_points(points_m, transform)
        inverse = transform.inverse
        points_m.map do |point|
          Geom::Point3d.new(point[0] / INCH_TO_M, point[1] / INCH_TO_M, point[2] / INCH_TO_M).transform(inverse)
        end
      end

      # A Face in a Group reaches its collection through its definition; the offline stub tracks the
      # collection directly. Both answer the same question: what am I drawn into.
      def container(face)
        return face.parent.entities if face.respond_to?(:parent) && face.parent.respond_to?(:entities)

        face.parent_entities
      end
      private_class_method :draw, :facing, :coplanar_faces, :same_plane?, :local_points, :container
    end
  end
end
