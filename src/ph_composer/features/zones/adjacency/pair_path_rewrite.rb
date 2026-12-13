# frozen_string_literal: true

module PhComposer
  module Zones
    module Adjacency
      # Rollback verification scope for existing paired Faces whose stored `adjacency` paths are
      # rewritten during `adopt_outside` or `rebuild`. Resolves only those pre-action Face paths.
      class PairRewriteScope
        def initialize(face_paths)
          @face_paths = Array(face_paths).map { |item| Array(item).map { |id| Integer(id) }.freeze }.uniq.freeze
        end

        def path
          ["ph_composer.zones.adjacency.pair_rewrite"] + @face_paths
        end

        def capture(model)
          rows = @face_paths.map do |face_path|
            parent = OccurrencePath.resolve(model, face_path[0...-1])
            face = parent.entities.to_a.find { |entity| entity.persistent_id == face_path.last }
            raise CodedError.new("target.not_found", "Face #{face_path.last} no longer resolves.") unless face

            record = Faces::FACE_STORE.read(face)
            [face_path, record && record["adjacency"]]
          end
          CanonicalJson.digest(rows)
        end

        def unchanged?(model, before)
          capture(model) == before
        rescue StandardError
          false
        end
      end

      # Rewrites stored persistent-id paths (`zone_path`, `entity_path`) on Surface adjacency endpoints
      # inside a Building Version whose paths moved (Duplicate, Rebuild, or adopting root geometry),
      # matching by durable Zone and Face record ids (context/CONTRACTS.md, "Adjacency pair").
      class RewritePairPathsStep
        attr_reader :affected

        LOCKED_MESSAGE = "Cannot rewrite adjacency records inside a locked Zone or Group. Unlock it first. " \
                         "Nothing was written."
        SHARED_MESSAGE = "Cannot duplicate a Building Version whose paired Surface Faces sit in shared storage " \
                         "(a ComponentInstance or shared Group). Make unique or explode it first. Nothing was written."

        def self.check_source!(model, source_id, source_path: nil, ignore_version_sharing: false)
          entry = BuildingVersions.index(model).find do |candidate|
            candidate.id == source_id && (source_path.nil? || candidate.path == source_path)
          end
          return unless entry&.group?

          zones = Occurrences.zones(Scope.for_entry(model, entry))
          shared = false
          zones.each do |zone|
            zone_shared = ignore_version_sharing ? shared_within_version?(entry, zone) : zone.shared_definition
            Occurrences.faces(zone).each do |occurrence|
              next unless Faces::FACE_STORE.marks?(occurrence.entity)

              record = Faces::FACE_STORE.read(occurrence.entity)
              face_record_id!(record)
              shared ||= record["adjacency"].is_a?(Hash) && (zone_shared || shared_below_zone?(occurrence))
            end
          end
          raise CodedError.new("target.shared_definition", SHARED_MESSAGE) if shared
        end

        def self.check_adopt_outside!(model)
          scope = Scope.active(model)
          outside = Occurrences.outside_zones(model)
          active = scope.versioned? ? Occurrences.zones(scope) : []
          check_rebuild_or_adopt!(active, outside)
        end

        def self.check_rebuild!(model, parent_path, child_ids)
          outside = Occurrences.outside_zones(model).select do |zone|
            zone.path.length > parent_path.length &&
              zone.path[0, parent_path.length] == parent_path &&
              child_ids.include?(zone.path[parent_path.length])
          end
          check_rebuild_or_adopt!([], outside)
        end

        def self.check_rebuild_or_adopt!(active, moving)
          all_zones = active + moving
          zones_by_id = unique_zones_by_id(all_zones)
          faces_by_id = unique_faces_by_id(all_zones)
          moving_ids = moving.map { |z| z.record.fetch("id") }.select { |id| zones_by_id.key?(id) }
          check_pair_rewrites!(faces_by_id, zones_by_id, moving_ids)
        end
        private_class_method :check_rebuild_or_adopt!

        def self.check_pair_rewrites!(faces_by_id, zones_by_id, moving_ids)
          rewritable_paths = []
          faces_by_id.each_value do |occurrence, before|
            adj = before["adjacency"]
            next unless adj.is_a?(Hash)
            next unless will_rewrite?(adj, zones_by_id, faces_by_id, moving_ids)

            raise CodedError.new("target.locked", LOCKED_MESSAGE) if locked_face_storage?(occurrence)
            raise CodedError.new("target.shared_definition", SHARED_MESSAGE) if shared_face_storage?(occurrence)

            rewritable_paths << (occurrence.zone.path + occurrence.path)
          end
          rewritable_paths
        end

        def self.will_rewrite?(adjacency, zones_by_id, faces_by_id, moving_ids)
          %w[self counterpart].any? do |side|
            endpoint = adjacency[side]
            next false unless endpoint.is_a?(Hash)

            zone_id = endpoint["zone_id"]
            zone_path = zones_by_id[zone_id]
            target_face = faces_by_id[endpoint["entity_id"]]
            next false unless zone_path && target_face

            moving_ids.include?(zone_id) || endpoint["zone_path"] != zone_path ||
              endpoint["entity_path"] != target_face.first.path
          end
        end

        def self.unique_zones_by_id(zones)
          counts = zones.map { |zone| zone.record.fetch("id") }.tally
          zones.each_with_object({}) do |zone, map|
            id = zone.record.fetch("id")
            map[id] = zone.path if counts[id] == 1
          end
        end

        def self.unique_faces_by_id(zones)
          counts = Hash.new(0)
          found = {}
          zones.each do |zone|
            Occurrences.faces(zone).each do |occurrence|
              next unless Faces::FACE_STORE.marks?(occurrence.entity)

              record = Faces::FACE_STORE.read(occurrence.entity)
              id = face_record_id!(record)
              counts[id] += 1
              found[id] = [occurrence, record]
            end
          end
          found.select { |id, _pair| counts[id] == 1 }
        end

        def self.face_record_id!(record)
          id = record.is_a?(Hash) ? record["id"] : nil
          return id if id.is_a?(String) && id.valid_encoding? && id.ascii_only? && Faces::ID_PATTERN.match?(id)

          raise CodedError.new("record.unreadable", "A Face record has an invalid id.")
        end
        private_class_method :check_pair_rewrites!, :will_rewrite?, :face_record_id!

        def self.locked_face_storage?(occurrence)
          return true if occurrence.zone.locked_parent || occurrence.zone.entity.locked?

          entities = occurrence.zone.entity.entities
          occurrence.path[0...-1].any? do |persistent_id|
            child = entities.to_a.find { |item| item.persistent_id == persistent_id }
            return true if child.nil? || (child.respond_to?(:locked?) && child.locked?)

            entities = OccurrencePath.contents(child)
            false
          end
        end

        def self.shared_within_version?(entry, zone)
          return true if entry.shared_above

          entities = entry.entity.entities
          zone.path[entry.path.length..].any? do |persistent_id|
            child = entities.to_a.find { |item| item.persistent_id == persistent_id }
            return true if child.nil? || Occurrences.shared_storage?(child)

            entities = OccurrencePath.contents(child)
            false
          end
        end

        def self.shared_face_storage?(occurrence)
          occurrence.zone.shared_definition || shared_below_zone?(occurrence)
        end

        def self.shared_below_zone?(occurrence)
          entities = occurrence.zone.entity.entities
          occurrence.path[0...-1].any? do |persistent_id|
            child = entities.to_a.find { |item| item.persistent_id == persistent_id }
            return true if child.nil? || Occurrences.shared_storage?(child)

            entities = OccurrencePath.contents(child)
            false
          end
        end

        def initialize(slot_key:, check_locked: false)
          @slot_key = slot_key
          @check_locked = check_locked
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

          scope = Scope.for_entry(model, entry).allowing_version_lock
          zones = Occurrences.zones(scope)
          zones_by_id = self.class.unique_zones_by_id(zones)
          faces_by_id = self.class.unique_faces_by_id(zones)
          rewrite_faces(faces_by_id, zones_by_id)
        end

        def restore
          return unless @rewritten

          @rewritten.reverse_each { |face, before| Faces::FACE_STORE.write(face, before) }
          @rewritten = nil
        end

        private

        def rewrite_faces(faces_by_id, zones_by_id)
          updates = []
          faces_by_id.each_value do |occurrence, before|
            next unless before["adjacency"].is_a?(Hash)

            after = updated_record(before, zones_by_id, faces_by_id)
            next unless after

            if @check_locked && self.class.locked_face_storage?(occurrence)
              raise CodedError.new("target.locked", LOCKED_MESSAGE)
            end
            if self.class.shared_face_storage?(occurrence)
              raise CodedError.new("target.shared_definition", SHARED_MESSAGE)
            end

            updates << [occurrence, before, after]
          end
          @rewritten = updates.map { |occurrence, before, _after| [occurrence.entity, before] }
          @affected = updates.map do |occurrence, _before, after|
            Faces::FACE_STORE.write(occurrence.entity, after)
            { "kind" => Faces::REFERENCE_KIND, "id" => after.fetch("id"), "change" => "updated",
              "reference" => occurrence.reference(after.fetch("id")) }
          end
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
