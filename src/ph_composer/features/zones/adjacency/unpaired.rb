# frozen_string_literal: true

require "set"

module PhComposer
  module Zones
    module Adjacency
      # Read-only detection of touching exported Zones whose shared Faces Solve adjacencies would
      # pair now, excluding Faces the user explicitly classified as non-Surface (Adiabatic or
      # AttachedZone) and Faces already paired. Uses Zone AABB sweep-and-prune, Face AABB /
      # opposed-normal / coplanar prefilters, and lazy reciprocal promotion so clean 200-Zone
      # models avoid unnecessary polygon clipping while contested-neighbour partitioning sees the
      # exact same competitors and traversal order as Solve. Reads without mutable checks so locked
      # Zones and Versions are still checked.
      module Unpaired
        # Boundary conditions the user assigns explicitly as non-Surface (Suggest never writes them).
        INTENTIONAL_NON_SURFACE = %w[Adiabatic AttachedZone].freeze
        BOX_TOLERANCE_M = 0.001
        OPPOSED_COS = Math.cos(NORMAL_ANGLE_TOLERANCE_DEGREES * Math::PI / 180.0) - 1.0e-12

        Box = Data.define(:min_x, :max_x, :min_y, :max_y, :min_z, :max_z) do
          def overlaps?(other, tolerance)
            min_x <= other.max_x + tolerance && other.min_x <= max_x + tolerance &&
              min_y <= other.max_y + tolerance && other.min_y <= max_y + tolerance &&
              min_z <= other.max_z + tolerance && other.min_z <= max_z + tolerance
          end
        end

        Candidate = Data.define(:occurrence, :record, :measurements, :box)
        ZoneCandidates = Data.define(:zone, :order, :faces, :box)

        module_function

        # Distinct [first_zone, second_zone] pairs (deterministically ordered) among `exported_zones`
        # that have at least one touching Face pair Solve would pair now. `all_zones` provides the
        # full traversal order and competitors Solve sees during contested partitioning.
        def zone_pairs(all_zones, exported_zones, index)
          return [] if exported_zones.length < 2

          exported_paths = exported_zones.to_set(&:path)
          entries = all_zones.each_with_index.filter_map { |zone, order| zone_candidates(zone, order, index) }
          return [] if entries.length < 2

          matches, reciprocals = candidate_matches(entries, index)
          return [] if matches.empty?

          matches = promote_contested_reciprocals(matches, reciprocals, index)
          accepted = accept_matches(matches).select { |match| warning_match?(match, exported_paths) }
          pairs = accepted.map do |match|
            pair = [match.fetch(:left).fetch(:occurrence).zone, match.fetch(:right).fetch(:occurrence).zone]
            pair.sort_by { |zone| zone_sort_key(zone) }
          end
          pairs.uniq { |first, second| [first.path, second.path] }
               .sort_by { |first, second| [zone_sort_key(first), zone_sort_key(second)] }
        end

        def zone_sort_key(zone)
          [zone.record.fetch("name").downcase, zone.record.fetch("id"), zone.path]
        end

        def zone_candidates(zone, order, index)
          faces = index.faces(zone).filter_map { |face| candidate(face, index) }
          return nil if faces.empty?

          ZoneCandidates.new(:zone => zone, :order => order, :faces => faces, :box => merge_boxes(faces.map(&:box)))
        rescue CodedError
          # A Zone with invalid geometry already reports its refusal in open_zone_findings.
          nil
        end

        def candidate(face, index)
          record = readable_record(face.entity)
          return nil unless record && Faces::Schema.problems(record).empty? && record["face_type"]

          measurements = index.face_measurements(face)
          Candidate.new(:occurrence => face, :record => record, :measurements => measurements,
                        :box => face_box(measurements.loops_m))
        end

        def candidate_matches(entries, index)
          sorted = entries.sort_by { |entry| [entry.box.min_x, entry.order] }
          matches = []
          reciprocals = []
          sorted.each_with_index do |first_zone, first_index|
            ((first_index + 1)...sorted.length).each do |second_index|
              second_zone = sorted[second_index]
              break if second_zone.box.min_x > first_zone.box.max_x + BOX_TOLERANCE_M
              next unless first_zone.box.overlaps?(second_zone.box, BOX_TOLERANCE_M)

              # Preserve Solve's Zone traversal order so directional coplanarity matches Adjacency.examine.
              left_zone, right_zone = first_zone.order < second_zone.order ? [first_zone, second_zone] :
                                                                             [second_zone, first_zone]
              collect_pair_matches(left_zone.faces, right_zone.faces, index, matches, reciprocals)
            end
          end
          [matches, reciprocals]
        end

        def collect_pair_matches(left_faces, right_faces, index, matches, reciprocals)
          left_faces.each do |left|
            right_faces.each do |right|
              next unless possible_pair?(left, right)

              if Adjacency.reciprocal?(left.record, right.record)
                reciprocals << [left, right]
                next
              end
              append_overlap_matches(left, right, index, matches)
            end
          end
        end

        # Include already-reciprocal pairs only when one of their Faces also appears in an unpaired
        # match, so contested-neighbour partitioning matches Solve without clipping clean pairs.
        def promote_contested_reciprocals(matches, reciprocals, index)
          return matches if reciprocals.empty?

          touched = Set.new
          matches.each do |match|
            touched.add(match_face_key(match.fetch(:left)))
            touched.add(match_face_key(match.fetch(:right)))
          end
          promoted = matches.dup
          reciprocals.each do |left, right|
            next unless touched.include?(face_key(left.occurrence)) || touched.include?(face_key(right.occurrence))

            append_overlap_matches(left, right, index, promoted)
          end
          promoted
        end

        def append_overlap_matches(left, right, index, matches)
          left_geom = index.face_geometry(left.occurrence)
          right_geom = index.face_geometry(right.occurrence)
          result = Overlap.between(left_geom, right_geom,
                                   :plane_tolerance_m => PLANE_TOLERANCE_M,
                                   :angle_tolerance_degrees => NORMAL_ANGLE_TOLERANCE_DEGREES,
                                   :point_tolerance_m => POINT_TOLERANCE_M)
          return unless result.paired?

          left_side = { :occurrence => left.occurrence, :record => left.record, :geometry => left_geom }
          right_side = { :occurrence => right.occurrence, :record => right.record, :geometry => right_geom }
          result.regions_m.each_with_index do |region, number|
            matches << { :left => left_side, :right => right_side, :overlap => result,
                         :region_m => region, :region_number => number }
          end
        end

        def warning_match?(match, exported_paths)
          left = match.fetch(:left)
          right = match.fetch(:right)
          return false unless exported_paths.include?(left.fetch(:occurrence).zone.path) &&
                              exported_paths.include?(right.fetch(:occurrence).zone.path)

          left_record = left.fetch(:record)
          right_record = right.fetch(:record)
          return false if Adjacency.reciprocal?(left_record, right_record)

          !INTENTIONAL_NON_SURFACE.include?(left_record["boundary_condition"]) &&
            !INTENTIONAL_NON_SURFACE.include?(right_record["boundary_condition"])
        end

        def possible_pair?(left, right)
          return false unless left.box.overlaps?(right.box, BOX_TOLERANCE_M)
          return false unless Vector3.dot(left.measurements.normal, right.measurements.normal) <= -OPPOSED_COS

          right_origin = right.measurements.loops_m.fetch(0).fetch(0)
          left_origin = left.measurements.loops_m.fetch(0).fetch(0)
          offset = Vector3.dot(right.measurements.normal, right_origin)
          (Vector3.dot(right.measurements.normal, left_origin) - offset).abs <= PLANE_TOLERANCE_M
        end

        def face_box(loops_m)
          outer = loops_m.fetch(0)
          first = outer.fetch(0)
          min_x = max_x = first[0]
          min_y = max_y = first[1]
          min_z = max_z = first[2]
          outer.drop(1).each do |x, y, z|
            min_x = x if x < min_x
            max_x = x if x > max_x
            min_y = y if y < min_y
            max_y = y if y > max_y
            min_z = z if z < min_z
            max_z = z if z > max_z
          end
          Box.new(:min_x => min_x, :max_x => max_x, :min_y => min_y, :max_y => max_y,
                  :min_z => min_z, :max_z => max_z)
        end

        def merge_boxes(boxes)
          first = boxes.fetch(0)
          min_x = first.min_x
          max_x = first.max_x
          min_y = first.min_y
          max_y = first.max_y
          min_z = first.min_z
          max_z = first.max_z
          boxes.drop(1).each do |box|
            min_x = box.min_x if box.min_x < min_x
            max_x = box.max_x if box.max_x > max_x
            min_y = box.min_y if box.min_y < min_y
            max_y = box.max_y if box.max_y > max_y
            min_z = box.min_z if box.min_z < min_z
            max_z = box.max_z if box.max_z > max_z
          end
          Box.new(:min_x => min_x, :max_x => max_x, :min_y => min_y, :max_y => max_y,
                  :min_z => min_z, :max_z => max_z)
        end

        def accept_matches(matches)
          counts = Hash.new(0)
          matches.each do |match|
            counts[match_face_key(match.fetch(:left))] += 1
            counts[match_face_key(match.fetch(:right))] += 1
          end
          simple, contested = matches.partition do |match|
            !match.fetch(:overlap).partition &&
              counts[match_face_key(match.fetch(:left))] == 1 &&
              counts[match_face_key(match.fetch(:right))] == 1
          end
          contested.empty? ? simple : simple + Adjacency.accept_matches(contested)
        end

        def face_key(occurrence)
          [occurrence.zone.path, occurrence.path]
        end

        def match_face_key(side)
          face_key(side.fetch(:occurrence))
        end

        def readable_record(entity)
          Faces::FACE_STORE.read(entity)
        rescue CodedError
          nil
        end

        private_class_method :zone_sort_key, :zone_candidates, :candidate, :candidate_matches, :collect_pair_matches,
                             :promote_contested_reciprocals, :append_overlap_matches, :warning_match?,
                             :possible_pair?, :face_box, :merge_boxes, :accept_matches, :face_key, :match_face_key,
                             :readable_record
      end
    end
  end
end
