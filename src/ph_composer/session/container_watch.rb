# frozen_string_literal: true

module PhComposer
  # Reports each Group or ComponentInstance added to any container of one Model as the
  # `container_added` host event, with the entity. A native copy arrives as such an addition after its
  # transaction commits, already carrying its instance dictionaries (context/SKETCHUP_HOST_BEHAVIOR.md,
  # "Observers and edit contexts"), so a feature that reconciles copies needs the addition, not only
  # the commit. A ComponentInstance changed in place, as by native Move, is `instance_modified`. One
  # EntitiesObserver sits on the Model's entities and on every Group's and definition's entities; the set
  # is found again after each commit, Undo, Redo and activation, in one coalesced pass, and a container
  # just added is observed at once. It names no feature and holds no Model work, so it never makes the
  # session busy. It owns the session's `record_free`, the reading of each observed collection that lets a
  # walk pass by a container with no record in it (Records::RecordFree), and drops what an event makes doubtful.
  class ContainerWatch
    # The host events after which the set of containers may have changed.
    REDISCOVER = %i[session_created model_opened model_activated transaction_committed transaction_undone
                    transaction_redone tags_changed].freeze
    # The host events after which a collection can hold anything with no addition reported for it, and can be one
    # SketchUp deleted and made again without the observer. No reading is kept until the next pass has observed every
    # collection again.
    UNCERTAIN = %i[session_created model_opened model_activated transaction_undone transaction_redone].freeze
    DefinitionInventory = Struct.new(:by_instance, :placements)
    # One observer on every collection, as before the readings: nothing more is attached for them.
    class Observer < Sketchup::EntitiesObserver
      def initialize(watch)
        super()
        @watch = watch
      end

      # SketchUp keeps this object after its Model has closed (context/SKETCHUP_HOST_BEHAVIOR.md, "Models that
      # have closed").
      def release
        @watch = nil
      end

      def onElementAdded(_entities, entity)
        @watch&.element_added(entity)
      end

      def onElementModified(_entities, entity)
        @watch&.modified(entity)
      end

      # Activating a section plane raises no transaction, and this is the one observer on the Model's entities.
      def onActiveSectionPlaneChanged(_entities)
        @watch&.section_changed
      end
    end

    def self.for(session)
      session.feature_state(:container_watch) { new(session) }
    end

    # The host's refusal to read a container it deleted after reporting it added, as when the copy is undone
    # or erased within the same operation. There is then nothing to observe or reconcile, so a callback walking
    # the addition passes it by; any other error is still a defect to log.
    def self.deleted_reference?(error)
      error.is_a?(TypeError) && error.message.start_with?("reference to deleted")
    end

    attr_reader :record_free

    def initialize(session)
      @session = session
      @observer = Observer.new(self)
      @observed = {}
      @uncertain = false
      @doubted = {}
      @arrival = CoalescedTimer.new(session)
      @record_free = Records::RecordFree.new(:model => session.model) do |container_key|
        !@uncertain && @observed.key?(container_key)
      end
      @timer = CoalescedTimer.new(session)
    end

    # A new session is observed at once, so the first native copy after it opens is seen.
    def host_event(kind)
      if UNCERTAIN.include?(kind)
        @uncertain = true
        @record_free.clear
      end
      return discover if kind == :session_created

      @timer.schedule { discover } if REDISCOVER.include?(kind)
    end

    def section_changed
      @session.host_event(:section_plane_changed)
    end

    # SketchUp reports a native copy after its commit (context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit
    # contexts"). A read made inside that commit's callbacks may have passed this collection by, when something left
    # as the copy came, so a record in what was added is published, once for the batch, for whoever read then. The
    # collection stays doubted until the next pass: a plain addition reported first drops its reading.
    def element_added(entity)
      container_key = collection_key(entity)
      kept = @record_free.changed(container_key)
      # A mark can precede deferred observer removal. A shared definition still has live callers.
      parent = entity.parent
      if parent.respond_to?(:instances) && Records::RecordFree.container?(entity)
        placements = parent.instances
        return if !placements.empty? && placements.all? { |instance| ExcludedTags.passed_by?(@session.model, instance) }
      end

      @doubted[container_key] = true if kept && !kept.loose_record && container_key != Records::RecordFree::ROOT
      added(entity)
      return if !@doubted.key?(container_key) || @session.mutating? || !carries_record?(entity)

      @arrival.schedule { @session.host_event(:record_added) }
    rescue *CONTRIBUTED_ERRORS => error
      Diagnostics.exception("record_added", error) unless self.class.deleted_reference?(error)
    end

    def added(entity)
      return unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)

      return if Records::EntityStore.skips_walk?(entity)
      return if !inside_recorded_ancestor?(entity) && ExcludedTags.skip?(@session.model, entity)

      observe_within(key(entity), contents(entity), {},
                     :inside_record => inside_recorded_ancestor?(entity) ||
                                       ExcludedTags.protected_container?(entity))
      @session.host_event(:container_added, entity)
    rescue *CONTRIBUTED_ERRORS => error
      # An observer callback must not raise into SketchUp; a subscriber's failure is its own.
      Diagnostics.exception("container_added", error) unless self.class.deleted_reference?(error)
    end

    # Fires for every Edge and Face a gesture touches, so anything else is passed by before it costs a call.
    def modified(entity)
      return unless entity.is_a?(Sketchup::ComponentInstance)

      @session.host_event(:instance_modified, entity)
    rescue *CONTRIBUTED_ERRORS => error
      Diagnostics.exception("instance_modified", error) unless self.class.deleted_reference?(error)
    end

    # Observes every container now in the Model and stops observing those gone. Each collection is keyed
    # by its definition's persistent id, because `Group#entities` answers a new Ruby wrapper on every call
    # (context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit contexts"): a definition several placements
    # share is walked and observed once, and an unchanged one is not observed again. A collection unchanged since
    # it was read is not enumerated again, so loose geometry costs nothing here until something is added beside it.
    # A container every walk passes by (Records::EntityStore.skips_walk?) is neither entered nor observed.
    def discover
      @timer.cancel
      @doubted.clear
      observe_anew if @uncertain
      found = {}
      observe_within(Records::RecordFree::ROOT, @session.model.entities, found)
      (@observed.keys - found.keys).each do |container_key|
        unobserve(@observed.delete(container_key))
        @record_free.changed(container_key)
      end
    end

    def detach
      @timer.cancel
      @arrival.cancel
      @observed.each_value { |observed| unobserve(observed) }
      @observer.release
      @observed = {}
      @record_free.clear
    end

    # Detached definition ids for the native instances a panel snapshot can reference. The walk
    # visits shared storage once, while still distinguishing each instance using that storage.
    def definitions_by_instance(scope = Scope.active(@session.model))
      definitions = DefinitionInventory.new({}, {})
      inventory(Records::RecordFree::ROOT, @session.model.entities, {}, definitions, scope)
      definitions
    end

    private

    def carries_record?(entity)
      return !@record_free.skip?(entity) if Records::RecordFree.container?(entity)

      Records::RecordFree.recorded?(entity)
    end

    # Observed before it is read: a reading is kept only for a collection whose additions are heard.
    # Plain Groups inside a Zone or marked Shading container are always observed. A shared definition
    # first visited outside a Zone is revisited if another placement sits inside a Zone.
    def observe_within(container_key, entities, found, inside_record: false)
      return if found.key?(container_key) && (!inside_record || found[container_key])

      found[container_key] = inside_record || found[container_key] == true
      observe(container_key, entities)
      @record_free.containers(container_key, entities).each do |container|
        next if Records::EntityStore.skips_walk?(container)
        next if !inside_record && ExcludedTags.skip?(@session.model, container)

        child_inside = inside_record || ExcludedTags.protected_container?(container)
        observe_within(key(container), contents(container), found, :inside_record => child_inside)
      end
    end

    def inside_recorded_ancestor?(entity)
      pending = [entity]
      seen = { entity.object_id => true }
      until pending.empty?
        current = pending.pop
        next unless current.respond_to?(:parent)

        parent = current.parent
        next if parent.nil? || parent.is_a?(Sketchup::Model) || !parent.respond_to?(:instances)

        parent.instances.each do |inst|
          return true if ExcludedTags.protected_container?(inst)
          next if seen[inst.object_id]

          seen[inst.object_id] = true
          pending << inst
        end
      end
      false
    end

    def inventory(container_key, entities, found, definitions, scope)
      return if found.key?(container_key)

      found[container_key] = true
      @record_free.containers(container_key, entities).each do |container|
        next unless scope.enter_site_container?(container)

        definition_id = key(container)
        definitions.by_instance[container.persistent_id] = definition_id
        # An instance in unused storage still shares the definition when SketchUp opens the placed Group.
        definitions.placements[definition_id] ||= container.definition.instances.length
        inventory(definition_id, contents(container), found, definitions, scope)
      end
    end

    # Takes the observer off every collection, so the pass that follows puts it on each one it finds.
    def observe_anew
      observed = @observed
      @observed = {}
      @uncertain = false
      observed.each_value { |entities| unobserve(entities) }
    end

    # The wrapper the observer was added through is kept, so it is the one later removed.
    def observe(container_key, entities)
      return if @observed.key?(container_key)

      entities.add_observer(@observer)
      @observed[container_key] = entities
    end

    # The key of the collection an added entity is in: the Model's root or its definition's persistent id, or nil
    # when the host names neither, which drops every reading.
    def collection_key(entity)
      parent = entity.parent
      return Records::RecordFree::ROOT if parent.is_a?(Sketchup::Model)

      parent.respond_to?(:persistent_id) ? parent.persistent_id : nil
    end

    def key(container)
      container.definition.persistent_id
    end

    def contents(container)
      container.is_a?(Sketchup::ComponentInstance) ? container.definition.entities : container.entities
    end

    def unobserve(entities)
      entities.remove_observer(@observer)
    rescue TypeError => error
      # Entities has no valid? predicate. The host deletes its observers with the collection when a
      # Model closes or a definition is removed; only that native refusal is harmless.
      raise unless error.message == "reference to deleted Entities"
    end
  end
end
