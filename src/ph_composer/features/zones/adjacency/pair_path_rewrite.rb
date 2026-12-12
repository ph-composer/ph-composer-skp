# frozen_string_literal: true

module PhComposer
  module Zones
    module Adjacency
      # Rewrites stored persistent-id paths (`zone_path`, `entity_path`) on Surface adjacency endpoints
      # inside a Building Version whose paths moved (Duplicate, Rebuild, or adopting root geometry),
      # matching by durable Zone and Face record ids (context/CONTRACTS.md, "Adjacency pair").
      class RewritePairPathsStep
        attr_reader :affected

        def initialize(slot_key:)
          @slot_key = slot_key
          @affected = []
          @rewritten = nil
        end

        def descriptor
          { "name" => "rewrite_pair_paths", "slot_key" => @slot_key }
        end

        def apply(model, slots)
          target = slots[@slot_key]
          return unless target

          entry = BuildingVersions.index(model).find do |candidate|
            candidate.id == target.fetch("version_id") && candidate.path == target.fetch("group_path")
          end
          unless entry&.group?
            raise CodedError.new("target.changed", "The target Building Version disappeared before rewriting pairs.")
          end

          scope = Scope.for_entry(model, entry)
          zones = Occurrences.zones(scope)
          zones_by_id = zones.to_h { |zone| [zone.record.fetch("id"), zone.path] }
          faces_by_id = collect_faces(zones)
          rewrite_faces(faces_by_id, zones_by_id)
        end

        def restore
          return unless @rewritten

          @rewritten.reverse_each { |face, before| Faces::FACE_STORE.write(face, before) }
          @rewritten = nil
        end

        private

        def collect_faces(zones)
          faces = {}
          zones.each do |zone|
            Occurrences.faces(zone).each do |occurrence|
              record = Faces::FACE_STORE.read(occurrence.entity)
              next unless record

              faces[record.fetch("id")] = [occurrence, record]
            end
          end
          faces
        end

        def rewrite_faces(faces_by_id, zones_by_id)
          rewritten = []
          affected = []
          faces_by_id.each_value do |occurrence, before|
            next unless before["adjacency"].is_a?(Hash)

            after = updated_record(before, zones_by_id, faces_by_id)
            next unless after

            rewritten << [occurrence.entity, before]
            Faces::FACE_STORE.write(occurrence.entity, after)
            affected << { "kind" => Faces::REFERENCE_KIND, "id" => after.fetch("id"), "change" => "updated",
                          "reference" => occurrence.reference(after.fetch("id")) }
          end
          @rewritten = rewritten
          @affected = affected
        end

        def updated_record(before, zones_by_id, faces_by_id)
          after = DeepCopy.call(before)
          adjacency = after.fetch("adjacency")
          changed = false
          %w[self counterpart].each do |side|
            endpoint = adjacency[side]
            next unless endpoint.is_a?(Hash)

            zone_path = zones_by_id[endpoint["zone_id"]]
            target_face = faces_by_id[endpoint["entity_id"]]
            next unless zone_path && target_face

            entity_path = target_face.first.path.dup
            next if endpoint["zone_path"] == zone_path && endpoint["entity_path"] == entity_path

            endpoint["zone_path"] = zone_path
            endpoint["entity_path"] = entity_path
            changed = true
          end
          changed ? after : nil
        end
      end
    end
  end
end
