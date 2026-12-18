# frozen_string_literal: true

module PhComposer
  module Piping
    module Assignment
      # Assign, over the shared layer's resolve and write step (LineGroups::EdgeOperations, which also owns Clear and
      # the rewrite a Pipe Type delete makes). It refuses the whole command if one target is stale, outside a Piping
      # group, in a Piping group a Zone holds or behind a write refusal; the dispatcher owns the native operation.
      module Operations
        module_function

        # One record per Edge, all in one step: a fresh `ppe_` id on a first assignment, the Edge's own id and
        # metadata on a reassignment. The role's values are `role_values` over the Edge's own when it keeps its role,
        # else over the role's defaults; a value the role does not take refuses, and a new role drops the old one's.
        def assign(request, proposal, targets:, pipe_type_id:, role:, role_values:)
          extra = role_values.keys - Assignment.role_keys(role)
          unless extra.empty?
            raise CodedError.new("params.invalid", "A #{role} pipe does not take #{extra.join(', ')}.")
          end

          request.engine.find(PIPE_TYPE_KIND, pipe_type_id)
          allocate = Records::Identity.allocator(request, request.params)
          edges = LineGroups::EdgeOperations
          resolved = edges.resolve(LINE_GROUP, request, targets, :limit => Assignment.gesture_edge_limit)
          updates = resolved.filter_map do |reference, before|
            if before && before["schema_version"] != 1
              raise CodedError.new("validation.failed", "An Edge's pipe assignment is schema version " \
                                                        "#{before['schema_version'].inspect}, which this version " \
                                                        "cannot rewrite.")
            end

            after = (before || {}).slice("id", "user_data", "extension_data")
            after["id"] = allocate.call("ppe") unless Assignment.identity(after)
            kept = before && before["role"] == role ? before.slice(*Assignment.role_keys(role)) : {}
            after = { "user_data" => {}, "extension_data" => {} }.merge(after).merge(
              "schema_version" => 1, "pipe_type_id" => pipe_type_id, "role" => role
            ).merge(ROLE_VALUES.fetch(role)).merge(kept).merge(role_values)
            if role_values.key?("tap_name")
              normalized = Assignment.normalize_tap_name(role_values["tap_name"])
              normalized ? after["tap_name"] = normalized : after.delete("tap_name")
            end
            next if after == before

            edges.update(LINE_GROUP, reference, before, LINE_GROUP.validate_edge!(after))
          end
          edges.propose(LINE_GROUP, proposal, updates)
          { "edge_ids" => updates.map { |row| row.fetch("after").fetch("id") } }
        end

        # Set or clear `tap_name` on explicit twig Edges without changing their Pipe Type, id or metadata.
        def set_tap(request, proposal, edge_paths:, tap_name:)
          unique = edge_paths.uniq
          limit = Assignment.gesture_edge_limit
          if unique.length > limit
            raise CodedError.new("gesture.too_large",
                                 "One command changes at most #{limit} Edges; this one has #{unique.length}.")
          end

          index = request.locate_index(PIPE_KIND)
          resolved = unique.map { |path| resolve_twig(request, path, index) }
          LineGroups::GroupOperations.outside_zones!(
            LINE_GROUP, request, resolved.map { |reference, _before| reference["group_path"] }
          )
          normalized = Assignment.normalize_tap_name(tap_name)
          edges = LineGroups::EdgeOperations
          updates = resolved.filter_map do |reference, before|
            after = DeepCopy.call(before)
            normalized ? after["tap_name"] = normalized : after.delete("tap_name")
            next if after == before

            edges.update(LINE_GROUP, reference, before, LINE_GROUP.validate_edge!(after))
          end
          edges.propose(LINE_GROUP, proposal, updates)
          { "edge_ids" => updates.map { |row| row.fetch("after").fetch("id") } }
        end

        def resolve_twig(request, path, index)
          if path.length < 2
            raise CodedError.new("params.invalid", "Each Edge path must name a Piping group and an Edge.")
          end

          group_path = path[0...-1]
          _entities, before = LineGroups::EdgeTarget.resolve_edge(
            LINE_GROUP, request.scope, path, :group_path => group_path, :mutable => true, :index => index
          )
          raise CodedError.new("target.wrong_kind", "That Edge has no pipe assignment.") if before.nil?
          if before["schema_version"] != 1
            raise CodedError.new("validation.failed", "An Edge's pipe assignment is schema version " \
                                                      "#{before['schema_version'].inspect}, which this version " \
                                                      "cannot rewrite.")
          end

          problem = LINE_GROUP.edge_record_kind.problems(before).first
          raise CodedError.new("record.unreadable", "The pipe record cannot be read: #{problem}.") if problem
          raise CodedError.new("target.wrong_kind", "Only twig pipes take a tap name.") if before["role"] != "twig"

          [{ "group_path" => group_path, "entity_path" => path, "entity_id" => before["id"] }, before]
        end
        private_class_method :resolve_twig
      end
    end
  end
end
