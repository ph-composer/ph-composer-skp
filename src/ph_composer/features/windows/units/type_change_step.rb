# frozen_string_literal: true

require "set"
require_relative "definition_writer"
require_relative "definition_index"
require_relative "definition_geometry"
require_relative "mutation_scope"
require_relative "world_geometry"
require_relative "native_unit"
require_relative "host_guard"
require_relative "../placement/host"
require_relative "../placement/fit"

module PhComposer
  module Windows
    module Units
      # The caller supplies validated Types, public-resolved hosts and the outline of every Unit off the
      # primary definition keyed by occurrence path (`outsider_outlines_m`), then owns the
      # proposal/operation. Only the indexed primary definition changes.
      class TypeChangeStep
        attr_reader :affected, :scope, :findings

        def initialize(model:, before:, after:, expected_records: {}, hosts: {}, outsider_outlines_m: nil)
          @before = DeepCopy.call(before)
          @after = DeepCopy.call(after)
          unless @before.fetch("id") == @after.fetch("id")
            raise CodedError.new("params.invalid", "A Type change must preserve its identity.")
          end

          definition = DefinitionIndex.resolve(model, @before.fetch("id"))
          @definition_id = definition&.persistent_id
          @version_prefixes = BuildingVersions.state(model).nil? ? [] : BuildingVersions.index(model).map(&:path)
          occurrences = Scope.all_version_scopes(model).flat_map do |version_scope|
            Occurrences.all(version_scope.allowing_version_lock)
          end
          @unit_count = occurrences.count { |item| item.entity.definition.persistent_id == @definition_id }
          # A Type with no primary definition has no placed Units, so nothing native changes.
          if definition
            @before_plan = DefinitionPlan.build(@before)
            @after_plan = DefinitionPlan.build(@after)
            check_stamp!(definition)
          end
          @geometry_changed = !definition.nil? && @before_plan.signature != @after_plan.signature
          @name_changed = !definition.nil? && @before.fetch("name") != @after.fetch("name")
          @rows = []
          @affected = []
          @findings = []
          @outsiders = {}
          definition_ids = @definition_id ? [@definition_id] : []
          definition_ids += occurrences.map { |item| item.entity.definition.persistent_id } if @geometry_changed
          @scope = MutationScope.new(:definition_ids => definition_ids, :all_versions => true)
          prepare_needed!(model, definition, occurrences, expected_records, hosts, outsider_outlines_m) if needed?
          @guard = scope.capture(model, :expected_records => expected_records)
        end

        def prepare_needed!(model, definition, occurrences, expected_records, hosts, outsider_outlines_m)
          check_edit_context!(model)
          @rows = prepare_rows(model, occurrences, expected_records, hosts, outsider_outlines_m)
          @outsiders = outsiders_of(outsider_outlines_m)
          if @geometry_changed && !DefinitionGeometry.matches?(definition,
                                                               :type_id => @before.fetch("id"), :plan => @before_plan)
            @findings << { "code" => "window.edited_geometry_replaced",
                           "message" => "This Type edit replaces the edited primary Window geometry.",
                           "references" => @rows.map { |row| DeepCopy.call(row.fetch("reference")) } }
          end
          check_fit!
          @affected = @rows.map do |row|
            { "kind" => REFERENCE_KIND, "id" => row.fetch("record").fetch("id"),
              "change" => "geometry_updated", "reference" => row.fetch("reference") }
          end if @geometry_changed
        end

        def needed?
          @definition_id && (@geometry_changed || @name_changed)
        end

        # Whether the change redraws the Type's placed Windows, for a new size, layout or Export as.
        def redraws?
          needed? && @geometry_changed
        end

        def descriptor
          DeepCopy.call({ "name" => "change_window_type_definition", "before" => @before, "after" => @after,
                          "definition_id" => @definition_id, "geometry_changed" => @geometry_changed,
                          "native_guard" => @guard, "units" => @rows,
                          "outsider_outlines_m" => HostGuard.outline_rows(@outsiders) })
        end

        def apply(model, _slots)
          return unless needed?

          check_edit_context!(model)
          unless scope.capture(model) == @guard
            raise CodedError.new("target.changed", "Window native state changed after preview.")
          end

          definition = DefinitionIndex.resolve(model, @before.fetch("id"))
          current = Scope.all_version_scopes(model).flat_map do |version_scope|
            Occurrences.all(version_scope.allowing_version_lock)
          end
          resolved = @rows.map do |row|
            NativeUnit.unchanged!(current, row.fetch("reference").fetch("entity_path"), row.fetch("record"))
          end
          verify_users!(definition, resolved, :code => "target.changed")
          @rows.zip(resolved).each { |row, item| HostGuard.verify!(item, row["host_geometry"]) }
          DefinitionWriter.rewrite(:model => model, :definition => definition, :type => @after,
                                   :plan => @after_plan) if @geometry_changed
          definition.name = DefinitionWriter::NAME_PREFIX + @after.fetch("name") if @name_changed
          if @geometry_changed
            @rows.zip(resolved).each do |row, item|
              item.entity.transformation = Geom::Transformation.new(row.fetch("after_matrix"))
            end
          end
        end

        private

        def check_stamp!(definition)
          unless DEFINITION_STORE.read(definition)&.fetch("window_type_id", nil) == @before.fetch("id")
            raise CodedError.new("target.changed", "The indexed Window definition no longer matches its Type.")
          end
        end

        def prepare_rows(model, occurrences, expected, hosts, outsiders)
          canonical = occurrences.select { |item| item.entity.definition.persistent_id == @definition_id }
          file_scope = Scope.file(model)
          native = file_scope.building_roots.each_with_object({}) do |root, found|
            found.merge!(canonical_parents(root.entities, root.path, root.transform,
                                           :descend_versions => file_scope.file?))
          end
          unless canonical.map(&:path).sort == native.keys.sort
            raise CodedError.new("record.unreadable", "Every primary Window instance needs a valid Unit record.")
          end

          definition = model.definitions.to_a.find { |entry| entry.persistent_id == @definition_id }
          verify_users!(definition, canonical)
          canonical.map do |item|
            Occurrences.mutable!(item)
            Occurrences.assert_leaf!(item) if @geometry_changed
            record = expected.fetch(item.path, item.record)
            Units.validate!(record)
            unless record.fetch("window_type_id") == @before.fetch("id")
              raise CodedError.new("reference.invalid", "A primary Window instance refers to a different Type.")
            end

            row = instance_row(item, record, native.fetch(item.path))
            capture_host!(row, item, hosts, outsiders) if @geometry_changed && item.entity.glued_to
            row
          end
        end

        # Glued rows are tested, so they need every outsider's outline; a batch of unglued rows needs none.
        def outsiders_of(outlines_m)
          return {} if @rows.none? { |row| row["host_geometry"] }

          HostGuard.outsiders!(outlines_m, @rows.map { |row| row.fetch("reference").fetch("entity_path") }.to_set)
        end

        def verify_users!(definition, items, code: "record.unreadable")
          unless definition.instances.map(&:persistent_id).sort == items.map { |item|
                                                                     item.entity.persistent_id
                                                                   }.uniq.sort
            raise CodedError.new(code, "Every primary Window user must be a reachable authored Unit.")
          end
        end

        def instance_row(item, record, parent)
          matrix = item.entity.transformation.to_a
          changed = if @geometry_changed
                      WorldGeometry.reanchor(matrix, :before => @before_plan, :after => @after_plan,
                                                     :anchor => record.fetch("anchor"))
                    else
                      matrix
                    end
          { "reference" => { "unit_id" => record.fetch("id"), "entity_path" => item.path.dup },
            "record" => DeepCopy.call(record), "matrix" => matrix, "after_matrix" => changed,
            "world_matrix" => item.transform.to_a,
            "after_world_matrix" => (parent * Geom::Transformation.new(changed)).to_a,
            "definition_id" => @definition_id, "glued_face_id" => item.entity.glued_to&.persistent_id }
        end

        def capture_host!(row, item, hosts, outsiders)
          host = hosts[item.path]
          unless host && outsiders
            raise CodedError.new("window.host_required",
                                 "Supply the host and complete other-unit outlines for each glued Window.")
          end
          row["host_geometry"] = HostGuard.capture(item, host)
          row["host_key"] = host.parent_path + [host.entity.persistent_id]
        end

        # Each glued row's planned outline against the outsiders and every other row's planned outline beside
        # it. Unglued rows are neighbours only, so a batch with no glued row maps nothing.
        def check_fit!
          return if @rows.none? { |row| row["host_geometry"] }

          blocked = []
          glued_rows = @rows.group_by { |row| version_key(row.fetch("reference").fetch("entity_path")) }
          outsiders_by_version = @outsiders.group_by { |path, _| version_key(path) }.transform_values(&:to_h)
          glued_rows.each do |vkey, vrows|
            next if vrows.none? { |row| row["host_geometry"] }

            planned = vrows.to_h { |row| [row.fetch("reference").fetch("entity_path"), outline(row)] }
            index = HostGuard.batch_index(outsiders_by_version.fetch(vkey, {}), planned)
            vrows.each do |row|
              next unless row["host_geometry"]

              path = row.fetch("reference").fetch("entity_path")
              begin
                HostGuard.fit!(row.fetch("host_geometry"), planned.fetch(path),
                               index.near(planned.fetch(path), :except => path))
              rescue CodedError => error
                raise unless %w[window.overhang window.overlap].include?(error.code)

                blocked << { "reference" => row.fetch("reference"), "code" => error.code, "message" => error.message }
              end
            end
          end
          return if blocked.empty?

          raise CodedError.new(blocked.first.fetch("code"), "The Type edit does not fit every Window host.",
                               "unit_count" => @unit_count, "blocked_units" => blocked)
        end

        def version_key(path)
          @version_prefixes.find { |prefix| path.length >= prefix.length && path[0, prefix.length] == prefix }
        end

        def outline(row)
          WorldGeometry.map(@after_plan, row.fetch("after_world_matrix")).outer_polygon_m
        end

        def check_edit_context!(model)
          return unless NativeUnit.editing?(model, @definition_id)

          raise CodedError.new("window.definition_editing",
                               "Close the primary Window definition before changing its Type.",
                               "unit_count" => @unit_count, "definition_id" => @definition_id)
        end

        # Capture parent bases directly; world * local.inverse introduces cancellation drift in
        # otherwise valid mirrored/scaled host transforms. Also includes unstamped instances.
        def canonical_parents(entities, path = [], transform = Geom::Transformation.new, ancestors = [],
                              descend_versions: false)
          entities.each_with_object({}) do |entity, found|
            next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
            next if !descend_versions && BuildingVersions.version_entity?(entity)

            definition = entity.definition
            if ancestors.include?(definition.persistent_id)
              raise CodedError.new("record.unreadable", "Window instance storage is recursive.")
            end

            current = path + [entity.persistent_id]
            found[current] = transform if entity.is_a?(Sketchup::ComponentInstance) &&
                                          definition.persistent_id == @definition_id
            found.merge!(canonical_parents(definition.entities, current, transform * entity.transformation,
                                           ancestors + [definition.persistent_id],
                                           :descend_versions => descend_versions))
          end
        end
      end
    end
  end
end
