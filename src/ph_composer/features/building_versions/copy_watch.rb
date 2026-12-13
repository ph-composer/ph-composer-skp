# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Recognizes native copies of the active Building Group on drop (BV-37, BV-58, BV-53) and finishes them
    # transparently in the same Undo step as Duplicate's isolation/rewrite pass, then hides and locks the
    # copy as an inactive version while leaving the active version unchanged. Unrecognised copied Building
    # Groups are removed transparently with a notice offering Duplicate.
    module CopyWatch
      FINISH_ACTION = "#{FEATURE_ID}.finish_native_copy"

      module_function

      def state(session)
        session.feature_state(:building_versions_copy_watch) { State.new(session) }
      end

      def install(feature)
        feature.on_host_event(:container_added) { |session, entity| state(session).added(entity) }
        feature.on_host_event(:transaction_undone) { |session| state(session).reset }
        feature.on_host_event(:transaction_redone) { |session| state(session).reset }
      end

      class State
        def initialize(session)
          @session = session
          @work = DeferredWork.new { |jobs| run(jobs.fetch(:added)) }
          @running = false
        end

        def added(entity)
          return if @running || @session.mutating?
          return if safe_state(@session.model).nil? && !BuildingVersions.version_entity?(entity)

          ids = version_ids(entity)
          return if ids.empty?

          counts = BuildingVersions.index(@session.model).filter_map(&:id).tally
          return unless counts.any? { |id, count| count > 1 && ids.include?(id) }

          @work.queue(:added, [entity.persistent_id]) { |queued, more| queued | more }
        rescue StandardError => error
          Diagnostics.exception("building_versions_copy_watch_added", error) unless
            ContainerWatch.deleted_reference?(error)
        end

        def reset
          @work.cancel unless @running
        end

        def pending?
          @work.pending?
        end

        def settle
          @work.settle
        end

        def detach
          @work.detach
        end

        private

        def run(added_ids)
          return unless @session.valid?

          @running = true
          model = @session.model
          added_paths = BuildingVersions.index(model)
                                        .select { |entry| (entry.path & added_ids).any? }
                                        .map(&:path)
          added_paths.each do |path|
            model_state = safe_state(model)
            entries = BuildingVersions.index(model)
            copy_entry = entries.find { |entry| entry.path == path }
            process_entry(model, model_state, entries, added_ids, copy_entry) if copy_entry
          end
        rescue StandardError => error
          Diagnostics.exception("building_versions_copy_watch", error)
          @session.notice("A copied Building Group could not be finished. Use Duplicate in PH-Composer.",
                          :tone => :warning)
        ensure
          @running = false
        end

        def process_entry(model, model_state, entries, added_ids, copy_entry)
          return if copy_entry.component? || through_component?(model, copy_entry.path)

          original = matching_original(model_state, entries, added_ids, copy_entry)
          return remove_unrecognised(model, copy_entry) unless original

          result = HostFollowUp.run(@session, FINISH_ACTION,
                                    [{ "copy_path" => copy_entry.path, "source_id" => original.id }])
          if result.fetch("status") == "completed"
            value = result.fetch("values").first
            @session.changed(:building_versions, :copy_watch)
            @session.notice("Saved copy as Building Version \"#{value.fetch('name')}\".", :tone => :info)
          else
            remove_unrecognised(model, copy_entry, :reason => result["message"])
          end
        end

        def matching_original(model_state, entries, added_ids, copy_entry)
          return nil if model_state.nil? || !copy_entry.group? || copy_entry.shared_above || copy_entry.locked_above

          originals = entries.select do |entry|
            entry.group? && entry.id == copy_entry.id && (entry.path & added_ids).empty?
          end
          originals.length == 1 ? originals.first : nil
        end

        def remove_unrecognised(model, entry, reason: nil)
          unless entry.shared_above || entry.locked_above || through_component?(model, entry.path)
            @session.exclusive do
              @session.mutate do
                ModelOperation.perform(model, "Remove Copied Building Group", :transparent => true) do
                  BuildingVersions.erase_group(entry.entity)
                end
                true
              end
            end
          end
          @session.changed(:building_versions, :copy_watch)
          message = if reason && !reason.empty?
                      "Could not save copied Building Group as a version: #{reason} Use Duplicate in PH-Composer."
                    else
                      "Removed unrecognised Building Group copy. Use Duplicate in PH-Composer."
                    end
          @session.notice(message, :tone => :warning)
        end

        def through_component?(model, path)
          entities = OccurrencePath.along(model, path[0...-1])
          entities ? entities.any? { |entity| entity.is_a?(Sketchup::ComponentInstance) } : false
        end

        def version_ids(entity, found = [])
          if entity.is_a?(Sketchup::Group) && BuildingVersions.version_entity?(entity)
            record = begin
              BuildingVersions::VERSION_STORE.read(entity)
            rescue CodedError
              nil
            end
            found << record["id"] if record.is_a?(Hash) && record["id"].is_a?(String)
          end
          contents = OccurrencePath.contents(entity)
          contents&.each do |child|
            version_ids(child, found) if child.is_a?(Sketchup::Group) || child.is_a?(Sketchup::ComponentInstance)
          end
          found
        end

        def safe_state(model)
          BuildingVersions.state(model)
        rescue CodedError
          nil
        end
      end
    end
  end
end
