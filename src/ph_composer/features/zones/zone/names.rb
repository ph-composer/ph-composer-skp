# frozen_string_literal: true

module PhComposer
  module Zones
    # Native Group names are current; the stored record name is the fallback when blank. Projection
    # is pure. Only clearing a native name needs deferred host work, joined to the user's Undo step.
    module Names
      module_function

      def valid?(name)
        name.is_a?(String) && !name.empty?
      end

      def project(record, native_name)
        Schema.validate!(record)
        DeepCopy.call(record).merge("name" => valid?(native_name) ? native_name : record.fetch("name"))
      end

      def read(entity)
        record = ZONE_STORE.read(entity)
        record && project(record, entity.respond_to?(:name) ? entity.name : nil)
      end

      def state(session)
        session.feature_state(:zones_names) { State.new(session) }
      end

      def track(model, group)
        state(Sessions.for(model)).observe(group)
      end

      # A Group added to any container arrives as the session's `container_added` host event
      # (session/container_watch.rb); the copy watcher hears the same event.
      def install(feature)
        %i[session_created model_activated transaction_committed transaction_undone transaction_redone].each do |event|
          feature.on_host_event(event) { |session| state(session).schedule }
        end
        feature.on_host_event(:container_added) { |session, entity| state(session).added(entity) }
        Sessions.all.each { |session| state(session).baseline }
      end

      class Observer < Sketchup::EntityObserver
        def initialize(state)
          super()
          @state = state
        end

        # SketchUp keeps this object after its Model has closed (context/SKETCHUP_HOST_BEHAVIOR.md, "Models that
        # have closed").
        def release
          @state = nil
        end

        def onChangeEntity(entity)
          @state&.name_changed(entity)
        end

        def onEraseEntity(_entity)
          @state&.schedule
        end
      end

      # The deferred pass finds the Zone Groups again and restores any cleared name. Its policy is its own:
      # only a cleared name waiting for restoration makes the session wait, because finding the Groups
      # writes nothing, and the pass carries on through Undo and Redo.
      class State
        def initialize(session)
          @session = session
          @work = DeferredWork.new(session) { |_jobs| pass }
          @observer = Observer.new(self)
          @groups = {}
          @last_valid = {}
          @seen_native = {}
          @blank = {}
          @raw_records = {}
          @restoring = false
        end

        def schedule
          return false if @restoring

          @work.queue(:pass, true)
        end

        # Composition is outside a native observer callback; establish existing Groups here so
        # their first native rename is observed even when it is immediately followed by clearing.
        def baseline
          @work.cancel
          discover
        end

        def pending?
          @restoring || @blank.keys.any? { |id| @seen_native[id] }
        end

        # Named creation observes the new Group before returning to native input. Other native
        # copies and opened files are discovered in the deferred transaction pass.
        def observe(group)
          id = group.persistent_id
          previous = @groups[id]
          if previous && !previous.equal?(group)
            unobserve(previous)
          end
          group.add_observer(@observer) unless previous.equal?(group)
          @groups[id] = group
          name_changed(group)
        end

        # Native clipboard-pasted Groups carry their instance dictionary when added. Observing that
        # one new Group immediately preserves a subsequent rename/clear pair before discovery.
        def added(entity)
          record = stored_record(entity) if entity.is_a?(Sketchup::Group)
          if record && Names.valid?(record["name"])
            @last_valid[entity.persistent_id] ||= record.fetch("name")
            observe(entity)
          end
          schedule if entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        rescue StandardError => error
          # An observer callback must not raise into SketchUp. An addition already deleted has no name to keep.
          Diagnostics.exception("zone_name_added", error) unless ContainerWatch.deleted_reference?(error)
        end

        # One entity property is recorded in the callback, including intermediate valid renames
        # before a coalesced timer runs. No attributes, hierarchy or native names are written here.
        def name_changed(group)
          id = group.persistent_id
          if Names.valid?(group.name)
            @last_valid[id] = group.name.dup
            @seen_native[id] = true
            @blank.delete(id)
          else
            @blank[id] = true
          end
          schedule if @blank[id] && !@restoring
        end

        # Brings names current now, whether or not a pass is queued: a read that settles the session sees
        # every Zone Group observed and every cleared name restored.
        def settle
          schedule
          @work.settle
        end

        def detach
          @work.detach
          @groups.each_value { |group| unobserve(group) }
          @observer.release
          @groups.clear
          @last_valid.clear
          @seen_native.clear
          @blank.clear
          @raw_records.clear
        end

        private

        def pass
          discover
          return if @blank.empty?

          restore
        rescue StandardError => error
          Diagnostics.exception("zone_name_restore", error)
          @session.notice("The Zone name could not be restored. Enter a nonempty native name.", :tone => :warning)
        end

        def discover
          found = []
          walked = {}
          free = Records::RecordFree.for(@session.model)
          Scope.all_version_scopes(@session.model).each do |version_scope|
            version_scope.building_roots.each { |root| scan(root.entities, found, walked, free) }
          end
          live = found.map { |group, _name| group.persistent_id }
          (@groups.keys - live).each do |id|
            unobserve(@groups.delete(id))
            @last_valid.delete(id)
            @seen_native.delete(id)
            @blank.delete(id)
            @raw_records.delete(id)
          end
          found.each do |group, stored_name|
            @last_valid[group.persistent_id] ||= stored_name
            observe(group)
          end
        end

        # `walked` holds the container definition ids already scanned in this pass.
        def scan(entities, found, walked, free)
          entities.each do |entity|
            if entity.is_a?(Sketchup::Group)
              name = valid_zone_name(entity)
              found << [entity, name] if name
              definition_id = entity.definition.persistent_id
              next if walked.key?(definition_id) || free.skip?(entity)

              walked[definition_id] = true
              scan(entity.entities, found, walked, free)
            elsif entity.is_a?(Sketchup::ComponentInstance)
              definition_id = entity.definition.persistent_id
              next if walked.key?(definition_id) || free.skip?(entity)

              walked[definition_id] = true
              scan(entity.definition.entities, found, walked, free)
            end
          end
        end

        def valid_zone_name(entity)
          raw = entity.get_attribute(ZONE_STORE.dictionary, ZONE_STORE.key)
          return nil unless raw.is_a?(String)

          pid = entity.persistent_id
          cached = @raw_records[pid]
          return cached.last if cached && cached.first == raw

          record = stored_record(entity)
          return nil unless record && Names.valid?(record["name"])

          name = record.fetch("name")
          @raw_records[pid] = [raw, name]
          name
        end

        def stored_record(entity)
          record = ZONE_STORE.read(entity)
          record if record.is_a?(Hash) && Schema.problems(record).empty?
        rescue CodedError
          nil # Invalid records remain the public query/export validator's responsibility.
        end

        def unobserve(group)
          group.remove_observer(@observer) unless group.respond_to?(:valid?) && !group.valid?
        end

        def restore
          targets = @blank.keys.map { |id| [@groups.fetch(id), @last_valid.fetch(id)] }
          return if targets.empty?

          @restoring = true
          @session.joining_undo_step do
            @session.exclusive do
              @session.mutate do
                restore_operation(targets)
                true
              end
            end
          end
          @session.changed(:zones, :names)
        ensure
          @restoring = false
        end

        # A transparent operation must never abort its source operation (SketchUp Model API,
        # abort_operation). Validate before opening it and always close it by committing, even if
        # a host setter fails. A failure leaves the unresolved blank pending for native correction.
        def restore_operation(targets)
          unless targets.all? { |group, name| Names.valid?(name) && group.name.to_s.empty? }
            raise InternalError, "The Zone name restoration target changed."
          end

          model = @session.model
          started = model.start_operation("Restore Zone Name", true, false, true)
          raise InternalError, "SketchUp refused to restore the Zone name." unless started

          begin
            targets.each { |group, name| group.name = name }
          ensure
            raise InternalError, "SketchUp refused to close Zone name restoration." unless model.commit_operation
          end
        end
      end
    end
  end
end
