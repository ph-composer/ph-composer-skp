# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Recognizes native copies of the active Building Group on drop (BV-37, BV-58, BV-53) and finishes them
    # transparently in the same Undo step as Duplicate's isolation/rewrite pass, then hides and locks the
    # copy as an inactive version while leaving the active version unchanged. Unrecognised copied Building
    # Groups are removed transparently without aborting the joined native Undo step when safe, or left with
    # an accurate warning when removal would disturb open or multi-child containers.
    #
    # Undo and Redo drop any pending pass and never mutate the Model (matching Zones::CopyWatch and
    # Spaces::CopyWatch so Redo is never discarded on the real host). If Undo reverses a finisher that joined
    # a later transaction while leaving an unfinished copy behind, `undone` warns so the user can Undo once
    # more or delete the unfinished copy.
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
        feature.on_host_event(:transaction_undone) { |session| state(session).history_changed(:undo) }
        feature.on_host_event(:transaction_redone) { |session| state(session).history_changed(:redo) }
        Sessions.all.each { |session| state(session).refresh_known }
      end

      class State
        def initialize(session)
          @session = session
          @work = DeferredWork.new(session) { |jobs| run(jobs.fetch(:added)) }
          @running = false
          @known_pids = {}
          @tracked_copies = {}
          @tracked_wrappers = {}
          refresh_known
        end

        def refresh_known
          return unless @session.valid?

          model = @session.model
          return @known_pids.clear if safe_state(model).nil?

          @known_pids = safe_index(model).each_with_object({}) do |entry, map|
            entry.path.each { |pid| map[pid] = true }
          end
        end

        def added(entity)
          return if record_mutating_addition?(entity)
          return if safe_state(@session.model).nil? && !BuildingVersions.version_entity?(entity)

          pairs = version_pairs(entity)
          return if pairs.empty?

          job = detect_copy_job(entity, pairs)
          if job.nil?
            remember_added_container(entity, pairs)
            return
          end

          job.fetch(:new_copies).each { |pid, id| @tracked_copies[pid] = id }
          job.fetch(:wrapper_copies).each do |wpid, id|
            @tracked_wrappers[wpid] = (@tracked_wrappers[wpid] || []) | [id]
          end
          @work.queue(:added, job) { |queued, more| merge_jobs(queued, more) }
        rescue *CONTRIBUTED_ERRORS => error
          Diagnostics.exception("building_versions_copy_watch_added", error) unless
            ContainerWatch.deleted_reference?(error)
        end

        def reset
          @work.cancel unless @running
          refresh_known unless @running
        end

        def history_changed(direction)
          return if @running || @session.mutating?

          reset
          return if (@tracked_copies.empty? && @tracked_wrappers.empty?) || !@session.valid?

          entries = safe_index(@session.model)
          counts = entries.filter_map(&:id).tally
          unfinished = unfinished_tracked_copies(entries, counts)
          return if unfinished.empty?

          warn_unfinished_history(direction, unfinished.length)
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
          @tracked_copies.clear
          @tracked_wrappers.clear
        end

        private

        def record_mutating_addition?(entity)
          return false unless @running || @session.mutating?

          if BuildingVersions.version_entity?(entity) || !safe_state(@session.model).nil?
            remember_added_container(entity, version_pairs(entity))
          end
          true
        end

        def remember_added_container(entity, pairs)
          @known_pids[entity.persistent_id] = true
          pairs.each { |version_entity, _| @known_pids[version_entity.persistent_id] = true }
        end

        def detect_copy_job(entity, pairs)
          counts = safe_index(@session.model).filter_map(&:id).tally
          new_copies = pairs.filter_map do |version_entity, id|
            pid = version_entity.persistent_id
            [pid, id] if !@known_pids.key?(pid) && counts.fetch(id, 0) > 1
          end
          wrapper_copies = wrapper_copies_for(entity, pairs, counts)
          return nil if new_copies.empty? && wrapper_copies.empty?

          { :new_copies => new_copies, :wrapper_copies => wrapper_copies }
        end

        def wrapper_copies_for(entity, pairs, counts)
          return [] if BuildingVersions.version_entity?(entity) || !OccurrencePath.shared?(entity)

          wrapper_pid = entity.persistent_id
          return [] if @known_pids.key?(wrapper_pid)

          pairs.filter_map do |_version_entity, id|
            [wrapper_pid, id] if counts.fetch(id, 0) > 1
          end.uniq
        end

        def merge_jobs(queued, more)
          {
            :new_copies => (queued.fetch(:new_copies) | more.fetch(:new_copies)),
            :wrapper_copies => (queued.fetch(:wrapper_copies) | more.fetch(:wrapper_copies))
          }
        end

        def run(job)
          return unless @session.valid?

          @running = true
          model = @session.model
          targets = selected_copy_targets(BuildingVersions.index(model), job)
          copy_paths = targets.map(&:first)
          targets.each do |path, observed_id|
            live_entries = BuildingVersions.index(model)
            next unless live_entries.count { |entry| entry.id == observed_id } > 1

            copy_entry = live_entries.find { |entry| entry.path == path && entry.id == observed_id }
            next unless copy_entry

            process_entry(model, safe_state(model), live_entries, copy_paths, copy_entry, job)
          end
        rescue *CONTRIBUTED_ERRORS => error
          Diagnostics.exception("building_versions_copy_watch", error)
          @session.notice("A copied Building Group could not be finished. Use Duplicate in PH-Composer.",
                          :tone => :warning)
        ensure
          @running = false
          refresh_known
        end

        def selected_copy_targets(entries, job)
          new_copies = job.fetch(:new_copies)
          wrapper_copies = job.fetch(:wrapper_copies)
          entries.filter_map do |entry|
            next unless new_copies.include?([entry.entity.persistent_id, entry.id]) ||
                        wrapper_copies.any? { |wrapper_pid, id| entry.id == id && entry.path.include?(wrapper_pid) }

            [entry.path, entry.id]
          end
        end

        def process_entry(model, model_state, entries, copy_paths, copy_entry, job)
          return if copy_entry.component? || through_component?(model, copy_entry.path)
          return warn_open_copy if open_in_edit_path?(model, copy_entry.entity)

          original = matching_original(model_state, entries, copy_paths, copy_entry)
          return remove_unrecognised(model, copy_entry, :job => job) unless original

          params = { "copy_path" => copy_entry.path, "source_id" => original.id, "source_path" => original.path }
          result = HostFollowUp.run(@session, FINISH_ACTION, [params])
          if result.fetch("status") == "completed"
            value = result.fetch("values").first
            @tracked_copies[copy_entry.entity.persistent_id] = original.id
            @session.changed(:building_versions, :copy_watch)
            @session.notice("Saved copy as Building Version \"#{value.fetch('name')}\".", :tone => :info)
          else
            remove_unrecognised(model, copy_entry, :reason => result["message"], :job => job)
          end
        end

        def unfinished_tracked_copies(entries, counts)
          entries.select do |entry|
            next false unless entry.group? && counts.fetch(entry.id, 0) > 1

            @tracked_copies[entry.entity.persistent_id] == entry.id ||
              entry.path[0...-1].any? { |pid| @tracked_wrappers[pid]&.include?(entry.id) }
          end
        end

        def warn_unfinished_history(direction, count)
          label = count == 1 ? "a copied Building Group" : "#{count} copied Building Groups"
          message = if direction == :redo
                      "Redo restored #{label} unfinished with a duplicate version id. " \
                        "Redo again, undo, or delete the unfinished copy, and use Duplicate in PH-Composer."
                    else
                      "Undo left #{label} unfinished with a duplicate version id. " \
                        "Undo once more or delete the unfinished copy, and use Duplicate in PH-Composer."
                    end
          @session.notice(message, :tone => :warning)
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
          @session.joining_undo_step do
            @session.exclusive do
              @session.mutate { perform_transparent_erase(model, target).tap { |ok| removed = ok } }
            end
          end
          removed
        end

        def perform_transparent_erase(model, target)
          started = model.start_operation("Remove Copied Building Group", true, false, true)
          raise ModelOperation::OperationError, "SketchUp refused to remove copied Building Group." unless started

          was_locked = target.respond_to?(:locked?) && target.locked?
          erased = false
          begin
            BuildingVersions.erase_group(target)
            erased = true
          rescue *CONTRIBUTED_ERRORS => error
            Diagnostics.exception("building_versions_copy_watch_remove", error)
            restore_target_lock(target, was_locked)
          ensure
            committed = model.commit_operation
          end
          erased && committed
        end

        def restore_target_lock(target, was_locked)
          return unless was_locked && target.respond_to?(:locked=)
          return if target.respond_to?(:valid?) && !target.valid?

          target.locked = true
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
          model = entity.respond_to?(:model) ? entity.model : nil
          return found if ExcludedTags.passed_by?(model, entity)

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
