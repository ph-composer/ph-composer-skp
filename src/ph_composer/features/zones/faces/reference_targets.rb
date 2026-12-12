# frozen_string_literal: true

module PhComposer
  module Zones
    module Faces
      REFERENCE_KIND = "#{PREFIX}.face"

      # Includes orphan records and every placement of shared component storage. Restricting this
      # inventory to Zones would silently admit UUID ambiguity outside the authoring scope.
      module ReferenceTargets
        module_function

        def entries(scope_or_model)
          scope = Scope.coerce(scope_or_model)
          found = []
          scope.building_roots.each do |root|
            walk(root.entities, root.path, found, :descend_versions => scope.file?)
          end
          found
        end

        def walk(entities, path, found, descend_versions: false)
          entities.each do |entity|
            current = path + [entity.persistent_id]
            if entity.is_a?(Sketchup::Face)
              record = FACE_STORE.read(entity)
              if record
                found << Records::ReferenceEntry.new(:kind => REFERENCE_KIND, :key => current, :record => record)
              end
            elsif entity.is_a?(Sketchup::Group)
              next if !descend_versions && BuildingVersions.version_entity?(entity)

              walk(entity.entities, current, found, :descend_versions => descend_versions)
            elsif entity.is_a?(Sketchup::ComponentInstance)
              next if !descend_versions && BuildingVersions.version_entity?(entity)

              walk(entity.definition.entities, current, found, :descend_versions => descend_versions)
            end
          end
          found
        end
        private_class_method :walk
      end
    end
  end
end
