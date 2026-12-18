# frozen_string_literal: true

require_relative "../../../core/view_framing"

module PhComposer
  module Zones
    module Faces
      # Locate and Select, the two ways a caller reaches an explicit set of Face references in the
      # viewport. Other features use both.
      #
      # Locate brings the Faces into view and outlines them (LocateHighlight). It leaves SketchUp's
      # selection alone, so a set the panel has checked, or a selection the user made, survives it.
      # Select replaces the selection with the Faces and brings them into view, for a caller that wants
      # the native selection itself (an agent handing the user a set to act on).
      #
      # Neither writes a record, opens a Model operation or leaves an Undo entry, which is why they are
      # view commands (Declarations::ViewCommand), `ph_composer.zones.faces.locate` and `.select`,
      # rather than registered actions: an action would manufacture an Undo entry for a read.
      module Locate
        module_function

        # Answers the occurrences it could resolve. A reference that no longer resolves is skipped
        # rather than refusing the rest: Locate is a way of finding things, and the caller's list may
        # be as old as the last read it came from.
        def call(session, references)
          show(session, resolve(session.model, references))
        end

        # Locate over every Face of the Zone occurrences `zones` names ({ zone_id, zone_path }), read when the
        # caller asks, so a caller naming a whole Zone carries two ids, not its Faces. Answers the Zone
        # references that matched an occurrence and those that did not, as counts.
        def zones(session, zones)
          scope = Scope.active(session.model)
          index = Zones::Index.new(scope)
          wanted = Array(zones).map { |zone| [zone["zone_id"], zone["zone_path"]] }
          matched = Zones::Occurrences.zones(scope, :index => index).select do |zone|
            wanted.include?([zone.record.fetch("id"), zone.path])
          end
          found = matched.flat_map { |zone| Zones::Occurrences.faces(zone, :index => index) }
          show(session, found)
          located = matched.map { |zone| [zone.record.fetch("id"), zone.path] }.uniq.length
          [located, wanted.uniq.length - located]
        end

        def show(session, found)
          zoom(session.model, found)
          Faces.locate_highlight(session).show(found)
          found
        end

        # SketchUp 26.1.188's Selection#add adds out-of-context Faces to Model#selection without
        # highlighting them, which breaks ph_composer.zones.faces.selection (context/SKETCHUP_HOST_BEHAVIOR.md).
        # Select filters to occurrences in the active edit context, frames all resolved Faces, and does not
        # change active_path: changing it advances the session revision (context/CONTRACTS.md, "Revisions,
        # transactions and host execution") and would cancel a pending gesture, which is too much for a read.
        def select(session, references)
          model = session.model
          found = resolve(model, references)
          selectable = in_active_context(model, found)
          selection = model.selection
          selection.clear
          selection.add(selectable.map(&:entity).uniq) unless selectable.empty?
          zoom(model, found)
          found
        end

        def in_active_context(model, occurrences)
          return [] if occurrences.empty?

          active_path = Array(model.active_path).map(&:persistent_id)
          active_entities = EditContext.entities(model).to_a.to_h { |entity| [entity.persistent_id, entity] }
          occurrences.select do |occurrence|
            (occurrence.zone.path + occurrence.path)[0...-1] == active_path &&
              active_entities[occurrence.entity.persistent_id] == occurrence.entity
          end
        end

        def resolve(model, references)
          scope = Scope.active(model)
          index = Zones::Index.new(scope)
          Array(references).filter_map do |reference|
            Zones::Occurrences.resolve_face(scope, reference, :allow_unassigned => true, :index => index)
          rescue CodedError
            nil
          end
        end

        # Frames the Faces by their world bounds: each Face's vertices through its occurrence transform.
        def zoom(model, found)
          return if found.empty?

          view = model.respond_to?(:active_view) ? model.active_view : nil
          points = found.flat_map do |face|
            face.entity.vertices.map { |vertex| vertex.position.transform(face.transform) }
          end
          ViewFraming.call(view, points, found.map(&:entity))
        end

        private_class_method :resolve, :zoom, :show
      end
    end
  end
end
