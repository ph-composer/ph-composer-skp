# frozen_string_literal: true

require_relative "definition_index"

module PhComposer
  module Windows
    module Units
      # Schedules one coalesced post-transaction `active_view.refresh` when a Window definition is
      # rewritten in place or when Undo/Redo touches a Model that holds Window definitions, so
      # SketchUp 2027 repaints cached pane materials (context/SKETCHUP_HOST_BEHAVIOR.md).
      module ViewRefresh
        module_function

        def install(feature)
          %i[transaction_undone transaction_redone].each do |event|
            feature.on_host_event(event) { |session| schedule_if_definitions(session) }
          end
        end

        def state(session)
          session.feature_state(:windows_viewport_refresh) { State.new(session) }
        end

        def schedule_for(model)
          session = Sessions.open_sessions.find { |candidate| candidate.model.equal?(model) }
          state(session).schedule if session
        end

        def schedule_if_definitions(session)
          return unless session.valid? && any_definitions?(session.model)

          state(session).schedule
        end

        def refresh_view(model)
          view = model.respond_to?(:active_view) ? model.active_view : nil
          view.refresh if view.respond_to?(:refresh)
        end

        def any_definitions?(model)
          !DefinitionIndex.read(model).empty?
        rescue CodedError
          false
        end
        private_class_method :any_definitions?

        class State
          def initialize(session)
            @session = session
            @timer = CoalescedTimer.new(session)
          end

          def schedule
            @timer.schedule { ViewRefresh.refresh_view(@session.model) }
          end

          # Not named `pending?`: ModelSession#busy_reason treats `pending?` as blocking deferred Model work.
          def scheduled?
            @timer.pending?
          end

          def detach
            @timer.cancel
          end
        end
      end
    end
  end
end
