# frozen_string_literal: true

require_relative "occurrences"
require_relative "native_unit"
require_relative "primary_definitions"
require_relative "unit_placement"
require_relative "../../../core/face_capture"

module PhComposer
  module Windows
    module Units
      # Places every Unit of a proposal, on one host Face or many. The caller has checked each outline against
      # its host and against the others (Batch). Paths and authored values survive preview; live entities are
      # resolved at apply, all of them before the first write.
      class PlaceStep
        attr_reader :affected

        # What a host was at preview, and the Zones resolver that finds its live Face again.
        HostState = Struct.new(:reference, :parent_path, :geometry, :transform, :locator, :keyword_init => true)

        # `placements` are UnitPlacements, all in one Building Version.
        def initialize(model:, placements:)
          raise ArgumentError, "Choose at least one Window to place." if placements.empty?

          @rows = placements.map do |item|
            DeepCopy.call("record" => item.record, "type_id" => item.type.fetch("id"), "matrix" => item.matrix,
                          "host" => item.host.reference)
          end
          @types = placements.to_h { |item| [item.type.fetch("id"), [DeepCopy.call(item.type), item.plan]] }
          @hosts = placements.map(&:host).uniq(&:reference).to_h { |host| [host.reference, host_state(host)] }
          @definitions = PrimaryDefinitions.new(model, @types.values.map(&:first))
          verify_identities!(model)
          @affected = temporary_ids.map { |id| { "kind" => REFERENCE_KIND, "id" => id, "change" => change } }
        end

        def definition_ids
          @definitions.ids
        end

        # Each container a Window is placed in, once.
        def parent_paths
          @hosts.values.map(&:parent_path).uniq
        end

        def descriptor
          DeepCopy.call(@definitions.descriptor.merge(
            "name" => "place_window_units", "placements" => @rows,
            "hosts" => @hosts.values.map { |host| host.to_h.except(:locator).transform_keys(&:to_s) }
          ))
        end

        def temporary_ids
          @rows.map { |row| row.fetch("record").fetch("id") }
        end

        def apply(model, slots)
          @definitions.verify!(model)
          verify_identities!(model)
          located = @hosts.transform_values { |host| live_host(model, host) }
          @affected = @rows.map do |row|
            reference = place(model, row, located.fetch(row.fetch("host")))
            slots[reference.fetch("unit_id")] = reference
            { "kind" => REFERENCE_KIND, "id" => reference.fetch("unit_id"), "change" => change,
              "reference" => reference }
          end
        end

        private

        def change
          "placed"
        end

        def host_state(host)
          HostState.new(:reference => DeepCopy.call(host.reference), :parent_path => host.parent_path.dup,
                        :geometry => DeepCopy.call(host.geometry.to_h), :transform => host.transform.to_a,
                        :locator => host.locator || raise(ArgumentError, "A placement host must be located."))
        end

        # The live host, refused unless its Face is still exactly where the preview read it.
        def live_host(model, host)
          located = host.locator.call(model, host.reference, :mutable => true)
          geometry = FaceCapture.call(located.entity, located.transform).to_h
          return located if geometry == host.geometry && located.transform.to_a == host.transform

          NativeUnit.changed!("The host Face changed after preview.")
        end

        def place(model, row, located)
          record = row.fetch("record")
          definition = @definitions.resolve_or_create(model, *@types.fetch(row.fetch("type_id")))
          local = located.transform.inverse * Geom::Transformation.new(row.fetch("matrix"))
          WorldGeometry.transform_state(local.to_a)
          instance = NativeUnit.add_glued!(located.entities, definition, local, located.entity, record)
          { "unit_id" => record.fetch("id"), "entity_path" => located.parent_path + [instance.persistent_id] }
        end

        def verify_identities!(model)
          scope = Scope.for_path(model, @hosts.values.first.parent_path)
          held = Occurrences.all(scope).map { |item| item.record.fetch("id") }
          return if temporary_ids.uniq == temporary_ids && (temporary_ids & held).empty?

          NativeUnit.changed!("The new Window unit identity is already in use.")
        end
      end
    end
  end
end
