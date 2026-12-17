# frozen_string_literal: true

require_relative "native_unit"
require_relative "occurrences"
require_relative "world_geometry"
require_relative "../../../core/face_capture"

module PhComposer
  module Windows
    module Units
      # Puts Windows somewhere else on a Face beside them in their own parent storage, and glues them there. It
      # writes only each instance's transform and glue, never a record.
      class MoveStep
        NOT_RIGID = { :scaled => ["window.scaled", "scaled"], :sheared => ["window.sheared", "sheared"],
                      :mirrored => ["window.mirrored", "mirrored"] }.freeze

        # One Window to move: its occurrence, the record it will have by then, the located host and the world
        # matrix it takes there.
        Move = Struct.new(:item, :record, :host, :matrix, :outline_m, :keyword_init => true) do
          def geometry
            host.geometry
          end
        end

        # The outline of a Window that may take a new place: writable, rigid, and drawn as its Type is.
        def self.movable_plan!(item, type)
          raise CodedError.new("window.unknown_type", "The Window's Type is not in the Model.") unless type

          Occurrences.mutable!(item)
          transform = WorldGeometry.transform_state(item.transform.to_a)
          NOT_RIGID.each do |state, (code, word)|
            raise CodedError.new(code, "A #{word} Window cannot be moved; repair it first.") if transform[state]
          end
          plan = DefinitionPlan.build(type)
          return plan if DefinitionGeometry.matches?(item.entity.definition, :type_id => type.fetch("id"),
                                                                             :plan => plan)

          raise CodedError.new("window.definition_changed", "Reset the Window geometry to its Type first.")
        end

        attr_reader :affected

        # `change` is the word the outcome's `affected` rows use.
        def initialize(moves:, change:)
          @rows = moves.map do |move|
            reference = move.item.reference.merge("unit_id" => move.record.fetch("id"))
            local = move.host.transform.inverse * Geom::Transformation.new(move.matrix)
            DeepCopy.call("reference" => reference, "record" => move.record, "host" => move.host.reference,
                          "native_before" => NativeUnit.preimage(move.item),
                          "host_geometry" => move.host.geometry.to_h, "matrix" => local.to_a)
          end
          @locator = moves.first.host.locator or raise ArgumentError, "A move's host must be located."
          @change = change.dup.freeze
          @affected = @rows.map do |row|
            { "kind" => REFERENCE_KIND, "id" => row.dig("record", "id"), "change" => @change,
              "reference" => DeepCopy.call(row.fetch("reference")) }
          end
          @captured = []
        end

        def descriptor
          DeepCopy.call("name" => "move_window_units", "change" => @change, "moves" => @rows)
        end

        def temporary_ids
          []
        end

        # Every Window and host is proved unchanged before the first is written.
        def apply(model, _slots)
          items = live_items(model)
          faces = live_faces(model)
          @rows.zip(items).each do |row, item|
            entity, face = item.entity, faces.fetch(row.fetch("host"))
            @captured << [entity, entity.transformation.to_a, entity.glued_to]
            entity.transformation = Geom::Transformation.new(row.fetch("matrix"))
            entity.glued_to = face
            next if entity.glued_to == face

            raise CodedError.new("geometry.failed", "The Window could not glue to its Face in its new place.")
          end
        end

        # Writes back what `apply` changed, for a host follow-up that cannot abort; nothing when apply did not
        # reach its writes.
        def restore
          @captured.each do |entity, matrix, glue|
            entity.transformation = Geom::Transformation.new(matrix)
            entity.glued_to = glue
          end
        end

        private

        def live_items(model)
          scope = Scope.active(model)
          index = Occurrences.index(scope)
          @rows.map do |row|
            item = Occurrences.resolve(scope, row.fetch("reference"), :mutable => true, :index => index)
            unless item.record == row.fetch("record") && NativeUnit.preimage(item) == row.fetch("native_before")
              NativeUnit.changed!("A Window changed before it could be moved.")
            end
            item
          end
        end

        def live_faces(model)
          @rows.uniq { |row| row.fetch("host") }.to_h do |row|
            located = @locator.call(model, row.fetch("host"), :mutable => true)
            unless FaceCapture.call(located.entity, located.transform).to_h == row.fetch("host_geometry")
              NativeUnit.changed!("The host Face changed before the Window could be moved.")
            end
            [row.fetch("host"), located.entity]
          end
        end
      end
    end
  end
end
