# frozen_string_literal: true

module PhComposer
  module Zones
    module Adjacency
      # Read-only detection of touching exported Zones whose shared Faces Solve adjacencies would
      # pair now, excluding Faces the user explicitly classified as non-Surface (Adiabatic or
      # AttachedZone) and Faces already paired. Uses Zone AABB sweep-and-prune and Face AABB /
      # normal / coplanar prefilters so 200-Zone preflights avoid O(N^2) polygon clipping, and reads
      # without mutable checks so locked Zones and Versions are still checked.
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
        ZoneCandidates = Data.define(:zone, :faces, :box)

        module_function

        # Distinct [first_zone, second_zone] pairs (deterministically ordered) that have at least
        # one touching Face pair Solve would pair now.
        def zone_pairs(zones, index)
          return [] if zones.length < 2

          entries = zones.filter_map { |zone| zone_candidates(zone, index) }
          return [] if entries.length < 2

          matches = candidate_matches(entries, index)
          return [] if matches.empty?

          accepted = accept_matches(matches)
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

        def zone_candidates(zone, index)
          faces = index.faces(zone).filter_map { |face| candidate(face, index) }
          return nil if faces.empty?

          ZoneCandidates.new(:zone => zone, :faces => faces, :box => merge_boxes(faces.map(&:box)))
        rescue CodedError
          # A Zone with invalid geometry already reports its refusal in open_zone_findings.
          nil
        end

        def candidate(face, index)
          record = readable_record(face.entity)
          return nil unless record && Faces::Schema.problems(record).empty? && record["face_type"]

          boundary = record["boundary_condition"]
          return nil if INTENTIONAL_NON_SURFACE.include?(boundary)
          return nil if boundary == "Surface" && index.live_adjacency_state(face, record) == "current"

          measurements = index.face_measurements(face)
          Candidate.new(:occurrence => face, :record => record, :measurements => measurements,
                        :box => face_box(measurements.loops_m))
        end

        def candidate_matches(entries, index)
          sorted = entries.sort_by { |entry| entry.box.min_x }
          matches = []
          sorted.each_with_index do |left_zone, left_index|
            ((left_index + 1)...sorted.length).each do |right_index|
              right_zone = sorted[right_index]
              break if right_zone.box.min_x > left_zone.box.max_x + BOX_TOLERANCE_M
              next unless left_zone.box.overlaps?(right_zone.box, BOX_TOLERANCE_M)

              collect_pair_matches(left_zone.faces, right_zone.faces, index, matches)
            end
          end
          matches
        end

        def collect_pair_matches(left_faces, right_faces, index, matches)
          left_faces.each do |left|
            right_faces.each do |right|
              next unless possible_pair?(left, right)

              left_geom = index.face_geometry(left.occurrence)
              right_geom = index.face_geometry(right.occurrence)
              result = Overlap.between(left_geom, right_geom,
                                       :plane_tolerance_m => PLANE_TOLERANCE_M,
                                       :angle_tolerance_degrees => NORMAL_ANGLE_TOLERANCE_DEGREES,
                                       :point_tolerance_m => POINT_TOLERANCE_M)
              next unless result.paired?

              left_side = { :occurrence => left.occurrence, :record => left.record, :geometry => left_geom }
              right_side = { :occurrence => right.occurrence, :record => right.record, :geometry => right_geom }
              result.regions_m.each_with_index do |region, number|
                matches << { :left => left_side, :right => right_side, :overlap => result,
                             :region_m => region, :region_number => number }
              end
            end
          end
        end

        def possible_pair?(left, right)
          return false unless left.box.overlaps?(right.box, BOX_TOLERANCE_M)
          # Two Faces already linked by one Surface pair (stale or current) are reported by adjacency.stale.
          return false if Adjacency.reciprocal?(left.record, right.record)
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

        def match_face_key(side)
          occurrence = side.fetch(:occurrence)
          [occurrence.zone.path, occurrence.path]
        end

        def readable_record(entity)
          Faces::FACE_STORE.read(entity)
        rescue CodedError
          nil
        end

        private_class_method :zone_sort_key, :zone_candidates, :candidate, :candidate_matches, :collect_pair_matches,
                             :possible_pair?, :face_box, :merge_boxes, :accept_matches, :match_face_key,
                             :readable_record
      end
    end
  end
end
