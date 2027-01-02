# frozen_string_literal: true

module PhComposer
  module Shading
    # `shading.list`: every marked entity and every shading component, the Shading Faces grouped by the name they
    # export under, with their count and world area. A mark inside a cutting component is listed, so clear can
    # find it, but those Faces count in no component, as export does not read them. Two walks: Zones' walk of
    # its occurrences, which says which Groups are Zones without Shading reading Zones' records, then one walk
    # of the Model. A Face whose transform is singular refuses the read as geometry.invalid. Reads only.
    # `shading_faces` is the same two walks for a reader that needs only the Shading Face occurrences, such as
    # the Colour-by mode; `shading_face?` is the one rule both apply.
    module Inventory
      module_function

      def list(request)
        marked = []
        components = Hash.new do |hash, name|
          hash[name] = { "display_name" => name, "face_count" => 0, "area_m2" => 0.0 }
        end
        scope = request.scope
        zones = Targets.zone_names(scope)
        root = scope.site_root.first
        walk(root.entities, root.path, [], root.transform, zones, false,
             :scope => scope) do |entity, path, containers, transform, cut|
          marked << { "entity_path" => path, "kind" => Mark.kind(entity), "readable" => Mark.readable?(entity) } if
            Mark.marked?(entity)
          next unless shading_face?(entity, containers, cut)

          component = components[Reads.component_name(containers)]
          component["face_count"] += 1
          component["area_m2"] += area_m2(entity, transform)
        end
        { "marked" => marked.sort_by { |row| row.fetch("entity_path") },
          "components" => components.values.sort_by { |row| row.fetch("display_name") },
          "units" => { "area_m2" => "m2" } }
      end

      # One Shading Face occurrence's world area in m2; a singular transform refuses geometry.invalid. SketchUp's own
      # `Face#area(transform)` gives it when nothing is glued to the Face, the same figure as the Face's world loops
      # at a fraction of the cost. A glued cutting component makes `Face#area` subtract its opening, which the
      # loops, and so export, keep, so such a Face is read from its loops (context/SKETCHUP_HOST_BEHAVIOR.md).
      def area_m2(face, transform)
        return FaceCapture.call(face, transform).area_m2 unless face.get_glued_instances.empty?

        FaceGeometry.check_transform!(transform.to_a)
        face.area(transform) * SQUARE_INCH_TO_M2
      end

      # Yields each Shading Face occurrence, once per placement: the Face, its root path, the transform from its
      # collection to world and the component name it exports under.
      def shading_faces(scope_or_model)
        scope = Scope.coerce(scope_or_model)
        zones = Targets.zone_names(scope)
        root = scope.site_root.first
        walk(root.entities, root.path, [], root.transform, zones, false,
             :scope => scope) do |entity, path, containers, transform, cut|
          yield entity, path, transform, Reads.component_name(containers) if shading_face?(entity, containers, cut)
        end
      end

      # Whether `entity`, reached under `containers`, is a Shading Face that export reads: not inside a cutting
      # component, marked or inheriting a mark, and not a classified Zone Face shading only through a container,
      # which stays envelope.
      def shading_face?(entity, containers, cut)
        return false unless entity.is_a?(Sketchup::Face) && !cut

        Reads.exported?(:marked => Mark.marked?(entity), :owned => Targets.owned?(entity), :containers => containers,
                        :classified => Zones::Occurrences.classified_face?(entity))
      end

      # Yields each Face, Group and component with its root path, the Reads::Container rows above it, the
      # transform from its collection to world and whether a cutting component holds it, once per placement.
      # `zones` maps Zone paths to names.
      def walk(entities, path, containers, transform, zones, cut = false, scope: nil, &block)
        inside_record = containers.any? { |container| container.marked || !container.zone_name.nil? }
        entities.each do |entity|
          next if scope && !scope.enter_site_container?(entity, :inside_record => inside_record)
          next unless Mark.kind(entity)

          current = path + [entity.persistent_id]
          yield entity, current, containers, transform, cut
          next if entity.is_a?(Sketchup::Face) || passed_by?(entity, containers, scope)

          walk(Targets.contents(entity), current, containers + [Targets.container(entity, current, zones)],
               transform * entity.transformation, zones, cut || Targets.cutting?(entity), :scope => scope, &block)
        end
      end

      # A container with no record in it holds shading only through a mark above it.
      def passed_by?(entity, containers, scope)
        !scope.nil? && containers.none?(&:marked) && scope.record_free?(entity)
      end

      # Refuses Duplicate before mutation when any Shading mark inside `source_id` holds unreadable extension
      # data or a declared reference to the source Building Version that copy cannot remap.
      def check_version_copy_references!(model, catalog, source_id)
        source = BuildingVersions.index(model).find { |entry| entry.id == source_id }
        return unless source&.group?

        queue = [[source.entity, ExcludedTags.protected_container?(source.entity)]]
        until queue.empty?
          current, inside_record = queue.shift
          next if ExcludedTags.passed_by?(model, current, :inside_record => inside_record)

          check_shading_mark_copy_references!(current, catalog, source_id) if Mark::STORE.marks?(current)
          contents = OccurrencePath.contents(current)
          next unless contents

          child_inside = inside_record || Mark::STORE.marks?(current) || ExcludedTags.protected_container?(current)
          contents.each { |child| queue << [child, child_inside] unless BuildingVersions.version_entity?(child) }
        end
      end

      def check_shading_mark_copy_references!(entity, catalog, source_id)
        record = Mark::STORE.read(entity)
        unless record.is_a?(Hash)
          raise CodedError.new("record.unreadable", "Shading mark #{entity.persistent_id} is not a JSON object.")
        end

        ext_data = record.fetch("extension_data", {})
        unless ext_data.is_a?(Hash)
          raise CodedError.new("copy.rule_missing",
                               "Shading mark #{entity.persistent_id} carries unreadable extension_data.")
        end

        ext_data.each do |namespace, envelope|
          status = Records::Extension.status(envelope, catalog.extension(namespace))
          if !Records::Extension.readable?(envelope) || status == "invalid"
            raise CodedError.new("copy.rule_missing",
                                 "Shading mark #{entity.persistent_id} carries #{namespace} data whose references " \
                                 "cannot be established.")
          end
          refs = Array(envelope.fetch("references", []))
          targets = Records::Extension.referenced_ids(envelope.fetch("payload"), refs)
          next unless targets.include?([BuildingVersions::REFERENCE_KIND, source_id])

          raise CodedError.new("copy.rule_missing",
                               "Shading mark #{entity.persistent_id} references Building Version #{source_id}, " \
                               "which Duplicate cannot remap onto the copy.")
        end
      end
      private_class_method :check_shading_mark_copy_references!, :passed_by?
    end
  end
end
