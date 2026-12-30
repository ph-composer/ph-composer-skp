# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Restores Building Version visibility after a SketchUp Scene selection changes which versions are
    # hidden (BV-24, BV-57). Camera-, style-, and tag-only Scenes leave visibility agreeing and do nothing.
    # Corrections run in their own named non-transparent Undo step so they never fold into the user's last
    # modeling edit.
    module SceneWatch
      ACTION_NAME = "Restore version visibility"

      module_function

      def state(session)
        session.feature_state(:building_versions_scene_watch) { State.new(session) }
      end

      def install(feature)
        feature.on_host_event(:scene_changed) { |session, _from, to_page| state(session).scene_changed(to_page) }
        feature.on_host_event(:transaction_undone) { |session| state(session).reset }
        feature.on_host_event(:transaction_redone) { |session| state(session).reset }
      end

      class State
        def initialize(session)
          @session = session
          @work = DeferredWork.new(session) { |_jobs| run }
          @running = false
        end

        def scene_changed(to_page = nil)
          return if @running || @session.mutating? || !@session.valid?
          return unless scene_restores_hidden?(to_page)
          return if BuildingVersions.hidden_agrees?(@session.model)

          @work.queue(:scene, true) { |_queued, _more| true }
        rescue StandardError => error
          Diagnostics.exception("building_versions_scene_watch", error)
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

        def run
          return unless @session.valid?

          model = @session.model
          model_state = safe_state(model)
          return unless model_state && (active_id = model_state["active_id"])

          entries = BuildingVersions.index(model)
          active = entries.find { |entry| entry.group? && entry.id == active_id }
          return unless active
          return if BuildingVersions.hidden_agrees?(model, active, entries)

          apply_restore(model, active, entries)
        rescue StandardError => error
          Diagnostics.exception("building_versions_scene_watch", error)
        ensure
          @running = false
        end

        def apply_restore(model, active, entries)
          @running = true
          @session.exclusive do
            @session.mutate do
              ModelOperation.perform(model, ACTION_NAME, :transparent => false) do
                BuildingVersions.restore_hidden_visibility(model, active, entries)
              end
              true
            end
          end
          @session.changed(:building_versions, :scene_watch)
        end

        def scene_restores_hidden?(page)
          return true if page.nil?
          return page.use_hidden_objects? if page.respond_to?(:use_hidden_objects?)
          return page.use_hidden_objects if page.respond_to?(:use_hidden_objects)

          true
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
