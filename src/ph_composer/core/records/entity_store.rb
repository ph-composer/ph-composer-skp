# frozen_string_literal: true
# rbs_inline: enabled

require "json"
require_relative "record_free"

module PhComposer
  module Records
    # Canonical JSON stored on one explicitly resolved SketchUp entity. The caller owns occurrence
    # resolution; this store never scans the Model or substitutes a similarly named entity.
    class EntityStore
      attr_reader :dictionary #: String
      attr_reader :key #: String

      # Whether any of `entities` carries a claiming store's record: it is already a feature's own object, so
      # another feature must not turn it into something else or build on it. A store claims when it is
      # constructed with `claims_entity: true`, so this check names no feature (context/EXTENSIBILITY.md,
      # "Native menu items"). A record that does not claim, a Zone Face's for one, leaves the entity open to that.
      #
      # @rbs (Array[Sketchup::Entity] entities) -> bool
      def self.claimed?(entities)
        stores = claiming.values
        entities.any? { |entity| stores.any? { |store| store.marks?(entity) } }
      end

      # Whether any of `entities`, or anything inside a Group or component among them at any depth, is claimed:
      # turning a container into something else takes its contents along, so a plain wrapper around a claimed
      # object is as taken as the object itself. A record that cannot be parsed still claims, since `marks?`
      # reads presence, so damaged data reads as occupied and is never repaired here.
      #
      # @rbs (Sketchup::Entities | Array[Sketchup::Entity] entities, ?model: Sketchup::Model?) -> bool
      def self.claimed_within?(entities, model: nil)
        pending = entities.to_a.dup
        seen = {} #: Hash[Integer, bool]
        until pending.empty?
          entity = pending.pop
          next unless entity
          return true if claimed?([entity])
          next if skips_walk?(entity)

          entity_model = model || (entity.respond_to?(:model) ? entity.model : nil)
          next if entity_model && ExcludedTags.skip?(entity_model, entity)

          contents = container_contents(entity)
          next if contents.nil? || seen[contents.object_id]

          seen[contents.object_id] = true
          pending.concat(contents.to_a)
        end
        false
      end

      # Whether a Face whose `inside` list this is has left its Zone's envelope: some entity in `inside` carries
      # an excluding store's record and none is claimed. `inside` runs from the first entity inside the Zone
      # Group down to the Face, the Face included, as Zones' `holding` returns it, so a record on the Zone Group
      # or above it never reaches the Zone's Faces. A store excludes when it is constructed with
      # `excludes_from_envelope: true`, so this check names no feature. By presence, as `claimed?` reads, so a
      # damaged record still excludes.
      #
      # @rbs (Array[Sketchup::Entity] inside) -> bool
      def self.envelope_excluded?(inside)
        stores = excluding.values
        inside.any? { |entity| stores.any? { |store| store.marks?(entity) } } && !claimed?(inside)
      end

      # `envelope_excluded?` over detached export entries, each read through its `dictionaries` map
      # (GeometrySnapshot::Entry), for a caller that holds no live entity. The same rule, by presence.
      #
      # @rbs (Array[untyped] entries) -> bool
      def self.envelope_excluded_entries?(entries)
        carried_entries?(excluding.values, entries) && !claimed_entries?(entries)
      end

      # `claimed?` over detached export entries, each read through its `dictionaries` map. By presence.
      #
      # @rbs (Array[untyped] entries) -> bool
      def self.claimed_entries?(entries)
        carried_entries?(claiming.values, entries)
      end

      # @rbs (Array[EntityStore] stores, Array[untyped] entries) -> bool
      def self.carried_entries?(stores, entries)
        entries.any? { |entry| stores.any? { |store| store.carried_by?(entry.dictionaries) } }
      end
      private_class_method :carried_entries?

      # What a selection is read against: the selected entities and every open context around them.
      #
      # @rbs (Sketchup::Model model) -> bool
      def self.selection_claimed?(model)
        claimed?(model.selection.to_a + Array(model.active_path))
      end

      # @rbs (Sketchup::Entity entity) -> Sketchup::Entities?
      def self.container_contents(entity)
        if entity.is_a?(Sketchup::Group)
          entity.entities
        elsif entity.is_a?(Sketchup::ComponentInstance)
          entity.definition.entities
        end
      end
      private_class_method :container_contents

      # How many of the records `check_subtree_removal!` refuses for its detail names; `total` counts them all.
      FOREIGN_RECORD_DETAIL = 20 #: Integer

      # Refuses `target.foreign_records` when `entity`, at the root-to-entity persistent-id `path`, or anything
      # inside it at any depth carries a record of a store outside `owned`: erasing or exploding it would take
      # another owner's data with it. It reads every entity store's record by presence, valid or not, wherever
      # it sits, so a record no read takes as valid (a Zone record on a component) still counts.
      #
      # @rbs (Sketchup::Entity entity, Array[Integer] path, owned: Array[EntityStore]) -> void
      def self.check_subtree_removal!(entity, path, owned:)
        foreign = records_within(entity, path, owned).reject { |store, _path| owned.include?(store) }
        return if foreign.empty?

        dictionaries = foreign.map { |store, _path| store.dictionary }.uniq
        raise CodedError.new("target.foreign_records",
                             "It holds data another feature owns (#{dictionaries.join(', ')}), which would go with " \
                             "it. Remove that data with its own feature first. Nothing was written.",
                             "total" => foreign.length,
                             "records" => foreign.first(FOREIGN_RECORD_DETAIL).map do |store, at|
                               { "dictionary" => store.dictionary, "key" => store.key, "path" => at }
                             end)
      end

      # Every [store, root-to-entity path] pair at or below `entity`. A foreign opaque mark
      # already prevents deletion. An owner removing its own mark must check for other records inside.
      #
      # @rbs (Sketchup::Entity entity, Array[Integer], Array[EntityStore]) -> Array[[EntityStore, Array[Integer]]]
      def self.records_within(entity, path, owned)
        boundaries = walk_skipping.values - owned
        found = [] #: Array[[EntityStore, Array[Integer]]]
        pending = [[entity, path]] #: Array[[Sketchup::Entity, Array[Integer]]]
        until pending.empty?
          current, at = pending.pop
          next unless current && at

          stores.each_value { |store| found << [store, at] if store.marks?(current) }
          next if boundaries.any? { |store| store.marks?(current) }

          contents = container_contents(current)
          contents&.each { |child| pending << [child, at + [child.persistent_id]] }
        end
        found.sort_by { |_store, found_path| found_path }
      end
      private_class_method :records_within

      # The registered stores whose record is on `entity`, readable or not, each as `dictionary`, `key` and
      # `claims` (whether the record makes the entity its feature's own object). By presence, so a damaged
      # record still shows; it names no feature, and reads no value.
      #
      # @rbs (Sketchup::Entity entity) -> Array[Hash[String, untyped]]
      def self.records_on(entity)
        stores.values.select { |store| store.marks?(entity) }.map do |store|
          { "dictionary" => store.dictionary, "key" => store.key,
            "claims" => claiming.key?([store.dictionary, store.key]) }
        end.sort_by { |row| [row.fetch("dictionary").to_s, row.fetch("key").to_s] }
      end

      # Whether `entity` carries a store that stops the version walk (a Zone or a claiming store).
      # Reads by presence, so damaged data still stops the walk cleanly.
      #
      # @rbs (Sketchup::Entity entity) -> bool
      def self.stops_version_walk?(entity)
        stores = version_boundaries.values
        stores.any? { |store| store.marks?(entity) }
      end

      # Whether every walk passes `entity` by without reading inside it: it carries the record of a store built
      # with `skips_walks: true`, readable or not, so a damaged record still skips. The store's own feature reads
      # the entity through its record, and a resolver following an explicit path still reaches it
      # (context/CONTRACTS.md, "Geometry records"). This check names no feature.
      #
      # @rbs (Sketchup::Entity entity) -> bool
      def self.skips_walk?(entity)
        walk_skipping.each_value { |store| return true if store.marks?(entity) }
        false
      end

      # Whether `entity` carries a Zone store counted as an outside Zone when sitting outside every Building Group.
      #
      # @rbs (Sketchup::Entity entity) -> bool
      def self.reports_outside_version?(entity)
        stores = outside_version_reporters.values
        stores.any? { |store| store.marks?(entity) }
      end

      # @rbs (EntityStore store) -> EntityStore
      def self.claim(store)
        claiming[[store.dictionary, store.key]] = store
      end

      # @rbs (EntityStore store) -> EntityStore
      def self.register(store)
        stores[[store.dictionary, store.key]] = store
      end

      # @rbs (EntityStore store) -> EntityStore
      def self.exclude(store)
        excluding[[store.dictionary, store.key]] = store
      end

      # @rbs (EntityStore store) -> EntityStore
      def self.stop_version_walk(store)
        version_boundaries[[store.dictionary, store.key]] = store
      end

      # @rbs (EntityStore store) -> EntityStore
      def self.skip_walks(store)
        walk_skipping[[store.dictionary, store.key]] = store
      end

      # @rbs (EntityStore store) -> EntityStore
      def self.report_outside_version(store)
        outside_version_reporters[[store.dictionary, store.key]] = store
      end

      # @rbs () -> Hash[[String, String], EntityStore]
      def self.stores
        @stores ||= {}
      end
      private_class_method :stores

      # @rbs () -> Hash[[String, String], EntityStore]
      def self.claiming
        @claiming ||= {}
      end
      private_class_method :claiming

      # @rbs () -> Hash[[String, String], EntityStore]
      def self.excluding
        @excluding ||= {}
      end
      private_class_method :excluding

      # @rbs () -> Hash[[String, String], EntityStore]
      def self.version_boundaries
        @version_boundaries ||= {}
      end
      private_class_method :version_boundaries

      # @rbs () -> Hash[[String, String], EntityStore]
      def self.walk_skipping
        @walk_skipping ||= {}
      end
      private_class_method :walk_skipping

      # @rbs () -> Hash[[String, String], EntityStore]
      def self.outside_version_reporters
        @outside_version_reporters ||= {}
      end
      private_class_method :outside_version_reporters

      # `claims_entity`: the record makes its entity the feature's own object (`claimed?`).
      # `excludes_from_envelope`: the record takes a Face, or the Faces inside a Group or component carrying it,
      # out of a Zone's envelope (`envelope_excluded?`).
      # `stops_version_walk`: the record stops the Building Versions index walk (all claiming stores, plus Zones).
      # `reports_outside_version`: marks Zones outside Building Groups for `outside_count`.
      # `skips_walks`: every walk passes the Group or component carrying the record by, unread (`skips_walk?`).
      #
      # @rbs (String dictionary, ?key: String, ?claims_entity: bool, ?excludes_from_envelope: bool,
      #       ?stops_version_walk: bool, ?reports_outside_version: bool, ?skips_walks: bool) -> void
      def initialize(dictionary, key: "record", claims_entity: false, excludes_from_envelope: false,
                     stops_version_walk: claims_entity, reports_outside_version: false, skips_walks: false)
        @dictionary = Dictionaries.register(dictionary)
        @key = key
        self.class.register(self)
        self.class.claim(self) if claims_entity
        self.class.exclude(self) if excludes_from_envelope
        self.class.stop_version_walk(self) if stops_version_walk
        self.class.report_outside_version(self) if reports_outside_version
        self.class.skip_walks(self) if skips_walks
      end

      # Whether `entity` holds a record here, readable or not.
      #
      # @rbs (Sketchup::Entity entity) -> bool
      def marks?(entity)
        !entity.get_attribute(dictionary, key).nil?
      end

      # Whether a detached `dictionaries` map ({dictionary => {key => value}}) holds a record here, readable or not.
      #
      # @rbs (Hash[String, Hash[String, untyped]] dictionaries) -> bool
      def carried_by?(dictionaries)
        empty = {} #: Hash[String, untyped]
        !(dictionaries[dictionary] || empty)[key].nil?
      end

      # The stored record, or nil when the entity holds none. Any other stored value refuses record.unreadable:
      # one that is not text, text that is not JSON, and JSON that is not an object, `null` included.
      #
      # @rbs (Sketchup::Entity entity) -> Hash[String, untyped]?
      def read(entity)
        text = entity.get_attribute(dictionary, key)
        return nil if text.nil?
        unless text.is_a?(String)
          raise CodedError.new("record.unreadable", "The #{dictionary} record is not valid JSON.")
        end

        record = JSON.parse(text)
        return record if record.is_a?(Hash)

        raise CodedError.new("record.unreadable", "The #{dictionary} record is not a JSON object.")
      rescue JSON::ParserError
        raise CodedError.new("record.unreadable", "The #{dictionary} record is not valid JSON.")
      end

      # @rbs (Sketchup::Entity entity, Hash[String, untyped] record) -> untyped
      def write(entity, record)
        entity.set_attribute(dictionary, key, CanonicalJson.generate(record))
        RecordFree.record_changed(entity)
        ExcludedTags.unverify_definition(entity) if !RecordFree.container?(entity) && !entity.is_a?(Sketchup::Model)
      end

      # @rbs (Sketchup::Entity entity) -> bool
      def delete(entity)
        deleted = entity.delete_attribute(dictionary, key)
        RecordFree.record_changed(entity)
        deleted
      end
    end
  end
end
