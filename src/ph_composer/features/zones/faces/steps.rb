# frozen_string_literal: true

module PhComposer
  module Zones
    module Faces
      # Make Zone supplies its new occurrence through the proposal's temporary slots. Reuse Suggest's
      # planning and write steps inside that same native operation, so refusal rolls back the grouping.
      class SuggestMadeZoneStep
        attr_reader :affected

        def initialize(zone_id:, request:, settings:)
          @zone_id = zone_id
          @request = request
          @settings = DeepCopy.call(settings)
          @affected = []
        end

        def descriptor
          { "name" => "suggest_made_zone", "zone_id" => @zone_id, "settings" => @settings }
        end

        def apply(model, slots)
          unless Settings.read(model) == @settings
            raise CodedError.new("target.changed", "Zone settings changed after preview. Nothing was written.")
          end
          # The dispatcher applies on the session's Model, which is the planning request's Model.
          raise InternalError, "Suggest applies only to the Model it planned on." unless model.equal?(@request.model)

          live_request = @request.with(:scope => Scope.active(model))
          suggestion = Operations::Proposal.new
          Faces.auto_classify(live_request, suggestion, :zone => slots.fetch(@zone_id), :skip_unwritable => true)
          suggestion.apply(model, live_request.engine)
          @affected = suggestion.affected
        end
      end

      # Every Face one gesture touches, written in one step so a drag over forty Faces, and the
      # counterparts its retirements drag in, are one Undo entry and one all-or-nothing apply.
      class ClassifyStep
        attr_reader :affected

        def initialize(updates:, allow_version_lock: false)
          @allow_version_lock = allow_version_lock == true
          @updates = updates.map { |update| DeepCopy.call(update).freeze }.freeze
          @affected = @updates.map do |update|
            { "kind" => "face", "id" => update.fetch("after").fetch("id"),
              "change" => update.fetch("change"),
              "reference" => update.fetch("reference").merge("entity_id" => update.fetch("after").fetch("id")) }
          end
        end

        def descriptor
          { "name" => "classify_faces", "updates" => @updates }
        end

        def temporary_ids
          @updates.reject { |update| update.fetch("before") }.map { |update| update.fetch("after").fetch("id") }
        end

        # Resolve and check every target before writing any of them: a Face that moved since the
        # preview must abort the gesture, not leave the first half of it painted.
        #
        # That split is also what makes one index safe here. The resolution loop runs before the
        # first write, so the Model does not change underneath it, and the write loop uses the
        # occurrences it already holds rather than resolving again. A step that mutates as it goes,
        # as the adjacency cut does, must not be given one.
        def apply(model, _slots)
          active_scope = @allow_version_lock ? nil : Scope.active(model)
          resolver = @allow_version_lock ? Scope.path_resolver(model) : nil
          indexes = {}
          resolved = @updates.map do |update|
            reference = update.fetch("reference")
            scope = active_scope || resolver.call(reference.fetch("zone_path")).allowing_version_lock
            index = (indexes[scope.cache_key] ||= Zones::Index.new(scope))
            occurrence = Zones::Occurrences.resolve_face(scope, reference, :mutable => true, :index => index)
            current = FACE_STORE.read(occurrence.entity)
            unless current == update.fetch("before")
              raise CodedError.new("target.changed", "A Face changed after the gesture was previewed.")
            end

            [occurrence, update]
          end
          resolved.each do |occurrence, update|
            FACE_STORE.write(occurrence.entity, update.fetch("after"))
            stamp = update.fetch("stamp")
            Zones::STAMP_STORE.write(occurrence.entity, stamp) if stamp
          end
        end
      end

      # Clear classification's write: every Face's record removed, each checked against the record planned on
      # before any is removed, so a Face changed since the preview aborts the whole step.
      class ClearClassificationStep
        attr_reader :affected

        def initialize(updates:)
          @updates = updates.map { |update| DeepCopy.call(update).freeze }.freeze
          @affected = @updates.map do |update|
            id = update.fetch("before").fetch("id")
            { "kind" => "face", "id" => id, "change" => "cleared",
              "reference" => update.fetch("reference").merge("entity_id" => id) }
          end
        end

        def descriptor
          { "name" => "clear_classification", "updates" => @updates }
        end

        def apply(model, _slots)
          scope = Scope.active(model)
          index = Zones::Index.new(scope)
          resolved = @updates.map do |update|
            occurrence = Zones::Occurrences.resolve_face(scope, update.fetch("reference"), :mutable => true,
                                                                                           :index => index)
            unless FACE_STORE.read(occurrence.entity) == update.fetch("before")
              raise CodedError.new("target.changed", "A Face changed after Clear classification was previewed.")
            end

            occurrence
          end
          resolved.each { |occurrence| FACE_STORE.delete(occurrence.entity) }
        end
      end

      class ReverseFaceStep
        attr_reader :affected

        def initialize(reference:)
          @reference = DeepCopy.call(reference).freeze
          @affected = [{ "kind" => "face", "id" => @reference["entity_id"], "change" => "updated",
                         "reference" => @reference }]
        end

        def descriptor
          { "name" => "reverse_face", "reference" => @reference }
        end

        def apply(model, _slots)
          occurrence = Zones::Occurrences.resolve_face(model, @reference, :mutable => true)
          occurrence.entity.reverse!
        end
      end
    end
  end
end
