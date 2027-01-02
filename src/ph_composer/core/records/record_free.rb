# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Records
    # The one test a walk that reads only records asks before it enters a Group or component: does it hold no
    # PH-Composer record at any depth? Such a container is passed by, and so is one whose record says every walk
    # passes it by, a CAD underlay's (context/CONTRACTS.md, "Geometry records"). A walk that reads geometry without
    # a record, such as a Zone's Faces, never asks it, and neither does a resolver following a path. The export
    # snapshot asks it only where no container above carries a record (Export::GeometrySnapshot.walk).
    #
    # One per open Model. What is kept is local to each definition's collection: its length, the Groups and
    # components directly in it, and whether a loose entity in it carries a record. Everything else is read live on
    # every call, the record on each Group or component and the definition each one places included, so a record
    # written deep inside needs no invalidation above it. A kept reading is used only while all of this holds, and
    # any doubt reads the collection again or answers that the container may hold a record:
    #
    # - the collection is one the session observes (ContainerWatch), so an entity added to it drops the reading;
    # - its length has not changed and none of its containers was deleted;
    # - the extension wrote no record on anything directly in it and deleted none (EntityStore), which SketchUp
    #   reports to no observer (context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit contexts");
    # - there was no Undo, Redo or abort, and no export started, since it was read.
    class RecordFree
      # The key of the Model's own collection, beside the persistent ids of the definitions.
      ROOT = :model #: Symbol

      Reading = Struct.new(
        :length, #: Integer
        :containers, #: Array[Sketchup::Group | Sketchup::ComponentInstance]
        :loose_record #: bool
      )

      class Reading
        # @rbs (Sketchup::Entities entities) -> bool
        def current?(entities)
          entities.length == length && containers.all? { |entity| !entity.respond_to?(:valid?) || entity.valid? }
        end
      end

      class << self
        # Answers `record_free(model)` and `record_changed(collection_key)`: the session registry, which owns what
        # is kept per Model. Without a session nothing is kept and no container is passed by.
        #
        # @rbs @registry: untyped

        attr_writer :registry #: untyped

        # @rbs (Sketchup::Model model) -> RecordFree
        def for(model)
          (@registry && @registry.record_free(model)) || new(:model => model) { false }
        end

        # The extension wrote or deleted a record on `entity`, so the collection it sits in is read again. For a
        # Group or component, whose own record is read live, this finds one made in the same operation, before
        # SketchUp reports the addition. A parent that names no definition drops every reading.
        #
        # @rbs (Sketchup::Entity entity) -> untyped
        def record_changed(entity)
          return if @registry.nil? || !entity.respond_to?(:parent)

          parent = entity.parent
          key = if parent.is_a?(Sketchup::Model)
                  ROOT
                elsif parent.respond_to?(:persistent_id)
                  parent.persistent_id # steep:ignore NoMethod
                end #: (Symbol | Integer | nil)
          @registry.record_changed(key)
        end

        # @rbs (untyped entity) -> bool
        def container?(entity)
          entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        end

        # Any dictionary of the extension's counts, readable, registered or not.
        #
        # @rbs (Sketchup::Entity entity) -> bool
        def recorded?(entity)
          dictionaries = entity.attribute_dictionaries
          !dictionaries.nil? && dictionaries.any? { |dictionary| Dictionaries.valid_name?(dictionary.name) }
        end
      end

      # @rbs!
      #   @model: Sketchup::Model?
      #   @observed: Proc
      #   @readings: Hash[Symbol | Integer, Reading]

      # `observed` answers whether the session observes the collection of a definition's persistent id.
      #
      # @rbs (?model: Sketchup::Model?) { (Symbol | Integer) -> bool } -> void
      def initialize(model: nil, &observed)
        @model = model
        @observed = observed
        @readings = {}
      end

      # Whether `container` carries no record and holds none at any depth, carries a record that every walk
      # passes by unread (EntityStore.skips_walk?), or sits on an excluded SketchUp tag without holding a record
      # (ExcludedTags.skip?).
      #
      # @rbs (Sketchup::Group | Sketchup::ComponentInstance container) -> bool
      def skip?(container)
        return true if EntityStore.skips_walk?(container)
        return true if ExcludedTags.skip?(@model, container)

        known = {} #: Hash[Integer, bool]
        free?(container, known)
      end

      # The Groups and components directly in a collection, in its order.
      #
      # @rbs (Symbol | Integer key, Sketchup::Entities entities) -> Array[Sketchup::Group | Sketchup::ComponentInstance]
      def containers(key, entities)
        reading(key, entities).containers
      end

      # Drops the reading of one collection and answers it, or drops every reading when none is named.
      #
      # @rbs ((Symbol | Integer)? key) -> Reading?
      def changed(key)
        return @readings.delete(key) unless key.nil?

        clear
        nil
      end

      # Definition persistent ids whose cached reading is known to hold a loose record. Reads no Entities.
      #
      # @rbs () -> Array[Integer]
      def loose_record_definition_ids
        @readings.each_with_object([]) do |(key, reading), ids|
          ids << key if key.is_a?(Integer) && reading.loose_record
        end
      end

      # @rbs () -> void
      def clear
        @readings.clear
      end

      private

      # `known` holds the answer for each definition's contents found in this call, so a block placed many times is
      # read once. Each placement's own record is still read.
      #
      # @rbs (Sketchup::Group | Sketchup::ComponentInstance container, Hash[Integer, bool] known) -> bool
      def free?(container, known)
        return true if EntityStore.skips_walk?(container)
        return true if ExcludedTags.skip?(@model, container)
        return false if RecordFree.recorded?(container)

        definition = container.definition
        key = definition.persistent_id
        known.fetch(key) { known[key] = contents_free?(key, definition.entities, known) }
      end

      # @rbs (Symbol | Integer key, Sketchup::Entities entities, Hash[Integer, bool] known) -> bool
      def contents_free?(key, entities, known)
        return false unless @observed.call(key)

        held = reading(key, entities)
        !held.loose_record && held.containers.all? { |child| free?(child, known) }
      end

      # @rbs (Symbol | Integer key, Sketchup::Entities entities) -> Reading
      def reading(key, entities)
        held = @readings[key]
        return held if held&.current?(entities)

        fresh = read(entities)
        @observed.call(key) ? @readings[key] = fresh : @readings.delete(key)
        fresh
      end

      # @rbs (Sketchup::Entities entities) -> Reading
      def read(entities)
        containers = [] #: Array[Sketchup::Group | Sketchup::ComponentInstance]
        loose_record = false
        entities.each do |entity|
          if entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
            containers << entity
          elsif !loose_record
            loose_record = RecordFree.recorded?(entity)
          end
        end
        Reading.new(entities.length, containers, loose_record)
      end

      NONE = new { false } #: RecordFree
      private_constant :Reading
    end
  end
end
