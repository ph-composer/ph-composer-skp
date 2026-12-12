# frozen_string_literal: true

module PhComposer
  module LineGroups
    # Make <group>: loose lines already drawn in one collection, wrapped where they are in a new line group linked to
    # one record. SketchUp deletes a Group left empty at the commit that made it, so no line group starts empty
    # (context/SKETCHUP_HOST_BEHAVIOR.md, "Making a line group"). One rule answers the action and the selection read,
    # which reports it so the panel offers Make only when it can run.
    module Make
      module_function

      # The Edges `paths` (root-to-Edge, as the selection read gives them) name and the containers above them, root
      # first, all in one collection. Refuses a path that resolves to no Edge or to lines in two collections.
      def resolve!(spec, model, paths)
        index = spec.child_lookup.call
        found = paths.map { |path| GroupTarget.along!(model, path, index) }
        found.each_with_index do |along, at|
          next if along.last.is_a?(Sketchup::Edge)

          raise CodedError.new("target.wrong_kind", "#{paths[at].inspect} names no line; a #{spec.label} is made " \
                                                    "from Edges only.")
        end
        parents = found.map { |along| along[0...-1] }.uniq { |above| above.map(&:persistent_id) }
        if parents.length > 1
          raise CodedError.new("target.wrong_hierarchy", "The lines sit in #{parents.length} different Groups; " \
                                                         "make a #{spec.label} from lines drawn in one.")
        end

        [parents.first || [], found.map(&:last)]
      end

      # What making a group from `edges`, directly in the last of `containers`, meets, as `{ code, message }`, or nil
      # when it can run. `others` counts selected entities that are not Edges; `contained` answers containment rows
      # for root-to-entity paths (GroupOperations.contained).
      def refusal(spec, model, containers, edges, contained:, others: 0, scope: nil)
        shape_refusal(spec, model, containers, edges, others) ||
          placement_refusal(spec, model, containers, edges, contained, :scope => scope)
      end

      # The Faces `edges` close: every Face one of them bounds whose Edges, every loop's, are all among them. Make
      # erases these in its own operation, so a planar loop SketchUp filled still makes a group; a Face with any
      # other Edge refuses, and nothing outside the selection is touched.
      def closed_faces(edges)
        chosen = edges.to_h { |edge| [edge.persistent_id, true] }
        edges.flat_map(&:faces).uniq(&:persistent_id).select do |face|
          face.edges.all? { |edge| chosen.key?(edge.persistent_id) }
        end
      end

      # Lines, loose, in the open context: the group is made where they are drawn, the way native Make Group works.
      def shape_refusal(spec, model, containers, edges, others)
        if others.positive?
          return coded("target.wrong_kind", "Select lines only: #{others} other selected " \
                                            "#{others == 1 ? 'entity is' : 'entities are'} not a line.")
        end
        return coded("params.invalid", "Select the loose lines to make a #{spec.label} from.") if edges.empty?
        unless Array(model.active_path).map(&:persistent_id) == containers.map(&:persistent_id)
          return coded("target.edit_path_changed", "The lines are not in the open context; open the Group they are " \
                                                   "drawn in first.")
        end
        closed = closed_faces(edges).map(&:persistent_id)
        return nil if edges.all? { |edge| (edge.faces.map(&:persistent_id) - closed).empty? }

        coded("target.wrong_kind", "A selected line bounds a Face drawn with lines outside the selection; erase " \
                                   "the Face, keep its lines, then Make #{spec.label} again.")
      end

      # The rule a line group's own writes follow: outside every line group of its kind, every Group another feature
      # owns and every Zone, reached through plain, unlocked, unshared Groups. A Zone holds the lines when it is above
      # them, so the containment read takes an Edge's own path.
      def placement_refusal(spec, model, containers, edges, contained, scope: nil)
        scope ||= Scope.active(model)
        vref = version_refusal(spec, scope, containers)
        return vref if vref
        if containers.any? { |entity| spec.group?(entity) }
          return coded(spec.code(:group_nested), "The lines are already in a #{spec.label}.")
        end
        if Records::EntityStore.claimed?(containers)
          return coded("target.wrong_hierarchy", "The lines sit in a Group another PH-Composer feature owns; move " \
                                                 "them out first.")
        end
        if (in_zone = zone_refusal(spec, containers, edges, contained))
          return in_zone
        end

        GroupTarget.write_refusal(spec, containers)
      end

      def zone_refusal(spec, containers, edges, contained)
        zone = contained.call([(containers + [edges.first]).map(&:persistent_id)]).first["zone"]
        if zone
          inside = Records::Names.titled("Zone", zone.fetch("name"))
          return coded(spec.code(:group_in_zone), "The lines sit inside #{inside}; a #{spec.label} sits outside " \
                                                  "every Zone, so move them out first.")
        end
        return nil unless containers.any? { |entity| Records::EntityStore.reports_outside_version?(entity) }

        coded(spec.code(:group_in_zone),
              "The lines sit inside a Zone; a #{spec.label} sits outside every Zone, so move them out first.")
      end

      def version_refusal(spec, scope, containers)
        unless scope.versioned?
          if !BuildingVersions.index(scope.model).empty?
            return coded("record.unreadable", "The file has Building Groups without a Building Versions state record.")
          end
          if containers.any? { |entity| BuildingVersions.version_entity?(entity) }
            return coded("target.wrong_hierarchy",
                         "The lines sit inside a Building Group without a Building Versions state record.")
          end

          return nil
        end

        scope.require_writable!
        marked = containers.select { |entity| BuildingVersions.version_entity?(entity) }
        if marked.empty?
          if scope.entry.shared_above || OccurrencePath.shared?(scope.entry.entity)
            return coded("target.shared_definition",
                         "Building Version \"#{scope.entry.name}\" shares its definition; make it unique " \
                         "before making a #{spec.label}.")
          end

          return nil
        end

        refusal = scope.site_path_refusal(containers)
        refusal ? coded(refusal.first, refusal.last) : nil
      rescue CodedError => error
        coded(error.code, error.message)
      end

      def coded(code, message)
        { "code" => code, "message" => message }
      end
      private_class_method :shape_refusal, :placement_refusal, :zone_refusal, :version_refusal, :coded
    end
  end
end
