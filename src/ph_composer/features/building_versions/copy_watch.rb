# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Recognizes native copies of the active Building Group on drop (BV-37, BV-58, BV-53) and finishes them
    # transparently in the same Undo step as Duplicate's isolation/rewrite pass, then hides and locks the
    # copy as an inactive version while leaving the active version unchanged. Unrecognised copied Building
    # Groups are removed transparently without aborting the joined native Undo step when safe, or left with
    # an accurate warning when removal would disturb open or multi-child containers.
    module CopyWatch
      FINISH_ACTION = "#{FEATURE_ID}.finish_native_copy"

      module_function

      def state(session)
        session.feature_state(:building_versions_copy_watch) { State.new(session) }
      end

      def install(feature)
        %i[session_created model_opened model_activated].each do |event|
          feature.on_host_event(event) { |session| state(session).refresh_known }
        end
        feature.on_host_event(:container_added) { |session, entity| state(session).added(entity) }
        feature.on_host_event(:transaction_undone) { |session| state(session).reset }
        feature.on_host_event(:transaction_redone) { |session| state(session).reset }
        Sessions.all.each { |session| state(session).refresh_known }
      end

      class State
        def initialize(session)
          @session = session
          @work = DeferredWork.new { |jobs| run(jobs.fetch(:added)) }
          @running = false
          @known_pids = {}
          refresh_known
        end

        def refresh_known
          return unless @session.valid?

          model = @session.model
          return @known_pids.clear if safe_state(model).nil?

          @known_pids = safe_index(model).each_with_object({}) do |entry, map|
            map[entry.entity.persistent_id] = true
          end
        end

        def added(entity)
          return if record_mutating_addition?(entity)
          return if safe_state(@session.model).nil? && !BuildingVersions.version_entity?(entity)

          pairs = version_pairs(entity)
          return if pairs.empty?

          job = detect_copy_job(entity, pairs)
          if job.nil?
            pairs.each { |version_entity, _| @known_pids[version_entity.persistent_id] = true }
            return
          end

          @work.queue(:added, job) { |queued, more| merge_jobs(queued, more) }
        rescue StandardError => error
          Diagnostics.exception("building_versions_copy_watch_added", error) unless
            ContainerWatch.deleted_reference?(error)
        end

        def reset
          @work.cancel unless @running
          refresh_known unless @running
        end

        def pending?
          @work.pending?
        end

        def settle
          @work.settle
        end

        def detach
          @work.detach
          @known_pids.clear
        end

        private

        def record_mutating_addition?(entity)
          return false unless @running || @session.mutating?

          if BuildingVersions.version_entity?(entity) || !safe_state(@session.model).nil?
            version_pairs(entity).each { |version_entity, _| @known_pids[version_entity.persistent_id] = true }
          end
          true
        end

        def detect_copy_job(entity, pairs)
          counts = safe_index(@session.model).filter_map(&:id).tally
          new_pids = pairs.filter_map do |version_entity, id|
            pid = version_entity.persistent_id
            pid if !@known_pids.key?(pid) && counts.fetch(id, 0) > 1
          end
          wrapper_copies = wrapper_copies_for(entity, pairs, counts)
          return nil if new_pids.empty? && wrapper_copies.empty?

          { :new_pids => new_pids, :wrapper_copies => wrapper_copies }
        end

        def wrapper_copies_for(entity, pairs, counts)
          return [] if BuildingVersions.version_entity?(entity) || !OccurrencePath.shared?(entity)

          wrapper_pid = entity.persistent_id
          pairs.filter_map do |_version_entity, id|
            [wrapper_pid, id] if counts.fetch(id, 0) > 1
          end.uniq
        end

        def merge_jobs(queued, more)
          {
            :new_pids => (queued.fetch(:new_pids) | more.fetch(:new_pids)),
            :wrapper_copies => (queued.fetch(:wrapper_copies) | more.fetch(:wrapper_copies))
          }
        end

        def run(job)
          return unless @session.valid?

          @running = true
          model = @session.model
          entries = BuildingVersions.index(model)
          copy_entries = selected_copy_entries(entries, job)
          copy_paths = copy_entries.map(&:path)
          copy_entries.each do |target|
            live_entries = BuildingVersions.index(model)
            copy_entry = live_entries.find { |entry| entry.path == target.path }
            next unless copy_entry

            process_entry(model, safe_state(model), live_entries, copy_paths, copy_entry, job)
          end
        rescue StandardError => error
          Diagnostics.exception("building_versions_copy_watch", error)
          @session.notice("A copied Building Group could not be finished. Use Duplicate in PH-Composer.",
                          :tone => :warning)
        ensure
          @running = false
          refresh_known
        end

        def selected_copy_entries(entries, job)
          new_pids = job.fetch(:new_pids)
          wrapper_copies = job.fetch(:wrapper_copies)
          entries.select do |entry|
            new_pids.include?(entry.entity.persistent_id) ||
              wrapper_copies.any? { |wrapper_pid, id| entry.id == id && entry.path.include?(wrapper_pid) }
          end
        end

        def process_entry(model, model_state, entries, copy_paths, copy_entry, job)
          return if copy_entry.component? || through_component?(model, copy_entry.path)
          return warn_open_copy if open_in_edit_path?(model, copy_entry.entity)

          original = matching_original(model_state, entries, copy_paths, copy_entry)
          return remove_unrecognised(model, copy_entry, :job => job) unless original

          result = HostFollowUp.run(@session, FINISH_ACTION,
                                    [{ "copy_path" => copy_entry.path, "source_id" => original.id }])
          if result.fetch("status") == "completed"
            value = result.fetch("values").first
            @session.changed(:building_versions, :copy_watch)
            @session.notice("Saved copy as Building Version \"#{value.fetch('name')}\".", :tone => :info)
          else
            remove_unrecognised(model, copy_entry, :reason => result["message"], :job => job)
          end
        end

        def matching_original(model_state, entries, copy_paths, copy_entry)
          return nil if model_state.nil? || !copy_entry.group? || copy_entry.shared_above || copy_entry.locked_above

          originals = entries.select do |entry|
            entry.group? && entry.id == copy_entry.id && !entry.entity.equal?(copy_entry.entity) &&
              !copy_paths.include?(entry.path)
          end
          originals.length == 1 ? originals.first : nil
        end

        def remove_unrecognised(model, entry, job:, reason: nil)
          target = removal_target(model, entry, job)
          removed = target ? erase_transparently(model, target) : false
          @session.changed(:building_versions, :copy_watch)
          @session.notice(removal_notice(removed, reason), :tone => :warning)
        end

        def removal_target(model, entry, job)
          if entry.shared_above
            wrapper_removal_target(model, entry, job)
          elsif !entry.locked_above && !through_component?(model, entry.path) &&
                !open_in_edit_path?(model, entry.entity)
            entry.entity
          end
        end

        def wrapper_removal_target(model, entry, job)
          wrapper_pids = job.fetch(:wrapper_copies).filter_map { |wpid, id| wpid if id == entry.id }
          chain = OccurrencePath.along(model, entry.path)
          return nil unless chain

          index = chain.index { |item| wrapper_pids.include?(item.persistent_id) }
          return nil unless index

          wrapper = chain[index]
          return nil unless wrapper.is_a?(Sketchup::Group) && wrapper.entities.length == 1 &&
                            wrapper.entities.first.equal?(entry.entity)
          return nil if open_in_edit_path?(model, wrapper)
          return nil if chain[0..index].any? { |item| item.respond_to?(:locked?) && item.locked? }
          return nil if chain[0...index].any? { |item| item.is_a?(Sketchup::ComponentInstance) }

          wrapper
        end

        def erase_transparently(model, target)
          return false if open_in_edit_path?(model, target)

          removed = false
          @session.exclusive do
            @session.mutate do
              started = model.start_operation("Remove Copied Building Group", true, false, true)
              raise ModelOperation::OperationError, "SketchUp refused to remove copied Building Group." unless started

              begin
                BuildingVersions.erase_group(target)
                removed = true
              rescue StandardError => error
                Diagnostics.exception("building_versions_copy_watch_remove", error)
              ensure
                model.commit_operation
              end
              true
            end
          end
          removed
        end

        def removal_notice(removed, reason)
          detail = reason && !reason.empty? ? reason : nil
          if removed
            if detail
              return "Could not save copied Building Group as a version: #{detail} Use Duplicate in PH-Composer."
            end

            return "Removed unrecognised Building Group copy. Use Duplicate in PH-Composer."
          end

          suffix = detail ? ": #{detail}" : "."
          "Could not finish or remove the copied Building Group automatically#{suffix} " \
            "Undo or delete the copy, and use Duplicate in PH-Composer."
        end

        def warn_open_copy
          @session.notice(
            "Could not save or remove the copied Building Group while it is open for editing. " \
            "Close or undo it, and use Duplicate in PH-Composer.",
            :tone => :warning
          )
        end

        def open_in_edit_path?(model, target)
          EditContext.current(model).any? { |entity| entity.equal?(target) }
        end

        def through_component?(model, path)
          entities = OccurrencePath.along(model, path[0...-1])
          entities ? entities.any? { |entity| entity.is_a?(Sketchup::ComponentInstance) } : false
        end

        def version_pairs(entity, found = [])
          if entity.is_a?(Sketchup::Group) && BuildingVersions.version_entity?(entity)
            record = begin
              BuildingVersions::VERSION_STORE.read(entity)
            rescue CodedError
              nil
            end
            found << [entity, record["id"]] if record.is_a?(Hash) && record["id"].is_a?(String)
          end
          contents = OccurrencePath.contents(entity)
          contents&.each do |child|
            version_pairs(child, found) if child.is_a?(Sketchup::Group) || child.is_a?(Sketchup::ComponentInstance)
          end
          found
        end

        def safe_state(model)
          BuildingVersions.state(model)
        rescue CodedError
          nil
        end

        def safe_index(model)
          BuildingVersions.index(model)
        rescue CodedError
          []
        end
      end
    end
  end
end
