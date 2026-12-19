# frozen_string_literal: true

module PhComposer
  module Zones
    module Grade
      # The SketchUp read behind a drawn grade: the selected Faces, Groups and components at their root-to-entity
      # paths, into a pure Surface of world triangles in metres. Reads only.
      #
      # A surface sits outside every Zone, at the Model root or in the active Building Version. A path into
      # another version refuses as Shading's site paths do (`Scope#site_path_refusal`); a lock on the active
      # version does not, since this reads.
      module SelectedSurface
        module_function

        # The Surface the paths select. Refuses `grade.surface_invalid` for nothing selected, a selection inside
        # or holding a Zone, an underlay or a selection inside one, or one with only upright Faces, and
        # `grade.surface_too_large` past TRIANGLE_LIMIT.
        def read(scope, paths)
          invalid!("Select the grade surface: nothing is selected.") if paths.empty?

          faces = paths.flat_map { |path| faces_at(scope, path) }.uniq { |face, transform| [face, transform.to_a] }
          triangles = []
          faces.each do |face, transform|
            mesh = face.mesh(0)
            if triangles.length + mesh.count_polygons > TRIANGLE_LIMIT
              raise CodedError.new("grade.surface_too_large",
                                   "The grade surface has more than #{TRIANGLE_LIMIT} triangles. Simplify it, or " \
                                   "select only the part around the building.")
            end

            mesh.polygons.each do |polygon|
              triangles << polygon.map { |index| FaceCapture.point_m(mesh.point_at(index.abs).transform(transform)) }
            end
          end
          surface = Surface.from_triangles(triangles)
          invalid!("The grade surface has no Face that is not upright.") if surface.triangles.empty?

          surface
        end

        # SketchUp's selection as surface paths, root to entity through the open edit context, with what it is
        # (`describe`). Anything selected that is not a Face, Group or component is ignored. Refuses as `read`
        # does, so a selection that cannot be the grade says why.
        def selection(scope, model)
          prefix = Array(model.active_path).map(&:persistent_id)
          chosen = model.selection.to_a.select do |entity|
            entity.is_a?(Sketchup::Face) || OccurrencePath.contents(entity)
          end
          paths = chosen.map { |entity| prefix + [entity.persistent_id] }
          read(scope, paths)
          { "surface" => paths, "label" => label(chosen) }
        end

        # What the surface at `paths` is, in a few words: the name of its one Group or component, or how many
        # Faces, Groups or components it holds; nil when nothing is there.
        def describe(scope, paths)
          entities = paths.filter_map { |path| OccurrencePath.along(scope, path)&.last }
          entities.empty? ? nil : label(entities)
        end

        def label(entities)
          if entities.length == 1 && !entities.first.is_a?(Sketchup::Face)
            entity = entities.first
            name = entity.name.to_s
            name = entity.definition.name.to_s if name.empty? && entity.is_a?(Sketchup::ComponentInstance)
            return name unless name.empty?
          end
          faces = entities.count { |item| item.is_a?(Sketchup::Face) }
          return count(faces, "Face") if faces == entities.length
          return count(entities.length, "Group") if faces.zero? && entities.all?(Sketchup::Group)

          count(entities.length, "item")
        end

        def count(number, noun)
          "#{number} #{noun}#{'s' unless number == 1}"
        end

        # The paths of a saved surface that no longer name what they did: gone, repeated, or in another Building
        # Version, so the next run asks for a new selection.
        def missing(scope, paths)
          paths.reject do |path|
            entities = OccurrencePath.along(scope, path)
            entities && usable?(scope, entities)
          end
        end

        # Every Face the path names, with its world transform: the Face itself, or every Face inside the Group or
        # component, at any depth, passing by a container every walk passes by (Records::EntityStore.skips_walk?).
        def faces_at(scope, path)
          entities = OccurrencePath.along(scope, path)
          unless entities
            raise CodedError.new("target.not_found", "The grade surface at #{path.inspect} no longer exists.")
          end

          unless usable?(scope, entities)
            refusal = scope.site_path_refusal(entities)
            code = refusal.first == "target.locked" ? "target.not_found" : refusal.first
            message = code == refusal.first ? refusal.last : "That surface belongs to an inactive Building Version."
            raise CodedError.new(code, message)
          end

          invalid!("The grade surface is inside a Zone.") if entities.any? { |entity| Occurrences.zone_record?(entity) }
          if entities.any? { |entity| Records::EntityStore.skips_walk?(entity) }
            invalid!("The grade surface is a CAD underlay, which is never read. Draw the grade or select its Faces.")
          end

          above = entities[0...-1].reduce(Geom::Transformation.new) do |carried, entity|
            carried * entity.transformation
          end
          leaf = entities.last
          return [[leaf, above]] if leaf.is_a?(Sketchup::Face)

          contents = OccurrencePath.contents(leaf)
          invalid!("Select Faces, Groups or components for the grade surface.") unless contents

          found = []
          walk(contents, above * leaf.transformation, found)
          found
        end

        def walk(entities, transform, found)
          entities.each do |entity|
            if entity.is_a?(Sketchup::Face)
              found << [entity, transform]
            elsif Records::EntityStore.skips_walk?(entity)
              next
            elsif (contents = OccurrencePath.contents(entity))
              invalid!("The grade surface holds a Zone or a Building Version.") if zone?(entity)
              walk(contents, transform * entity.transformation, found)
            end
          end
        end

        # A container a surface may not be in or hold: a Zone, or a Building Version below the selection.
        def zone?(entity)
          Occurrences.zone_record?(entity) || BuildingVersions.version_entity?(entity)
        end

        # Whether a surface path may serve the active Building Version. A lock stops a write, not this read, but
        # a locked active version answers `target.locked` for a path into another version too, so the lock is
        # accepted only on a path that passes through no version but the active one.
        def usable?(scope, entities)
          refusal = scope.site_path_refusal(entities)
          return true if refusal.nil?
          return false unless refusal.first == "target.locked"

          active = scope.entry&.entity
          entities.none? { |entity| BuildingVersions.version_entity?(entity) && !entity.equal?(active) }
        end

        def invalid!(message)
          raise CodedError.new("grade.surface_invalid", message)
        end
      end
    end
  end
end
