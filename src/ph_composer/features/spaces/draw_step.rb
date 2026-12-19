# frozen_string_literal: true

module PhComposer
  module Spaces
    # Draws one or more Space floor Groups from validated CCW 2D outlines and elevations. Each Space
    # lives in its own Group, so adjacent outlines that share an edge work in one call. Places Spaces
    # inside the active Building Version when the Model is versioned, or at the Model root otherwise.
    class DrawSpacesStep
      attr_reader :affected

      def initialize(spaces:, target_version: nil)
        @spaces = spaces.map do |item|
          Draw::PlannedSpace.new(:outline_m => DeepCopy.frozen(item.outline_m),
                                 :base_height_m => item.base_height_m,
                                 :space => DeepCopy.frozen(item.space),
                                 :volume => DeepCopy.frozen(item.volume),
                                 :segment => DeepCopy.frozen(item.segment),
                                 :zone_reference => item.zone_reference && DeepCopy.frozen(item.zone_reference))
        end.freeze
        @target_version = target_version && DeepCopy.frozen(target_version)
        @affected = initial_affected
      end

      def descriptor
        base = {
          "name" => "draw_spaces",
          "spaces" => @spaces.map do |item|
            { "outline_m" => item.outline_m, "base_height_m" => item.base_height_m,
              "space" => item.space, "volume" => item.volume, "segment" => item.segment,
              "zone_reference" => item.zone_reference }
          end
        }
        base["target_version"] = @target_version if @target_version
        base
      end

      def temporary_ids
        @spaces.flat_map do |item|
          [item.space.fetch("id"), item.volume.fetch("id"), item.volume.fetch("floor_id"),
           item.segment.fetch("id")]
        end
      end

      def apply(model, _slots)
        EditContext.enter_root(model)
        target_entities, target_path, target_transform = prepare_target(model)
        matrix = target_transform.to_a
        FaceGeometry.check_transform!(matrix)
        inverse = target_transform.inverse
        verify_zones!(model)
        @affected = @spaces.map do |item|
          draw_space(model, target_entities, target_path, matrix, inverse, item)
        end
      end

      private

      def initial_affected
        @spaces.map { |item| { "kind" => SPACE_KIND, "id" => item.space.fetch("id"), "change" => "created" } }
      end

      def prepare_target(model)
        if @target_version
          target = BuildingVersions.find_writable_entry!(model, @target_version.fetch(:id),
                                                         @target_version.fetch(:path))
          return [target.entity.entities, target.path, target.transform]
        end

        unless BuildingVersions.state(model).nil? && BuildingVersions.index(model).empty?
          raise CodedError.new("target.changed", "Building Versions changed before draw apply.")
        end

        [OccurrencePath.root_entities(model), [], Geom::Transformation.new]
      end

      def verify_zones!(model)
        references = @spaces.filter_map(&:zone_reference).uniq
        return if references.empty?

        scope = Scope.active(model)
        index = Zones::Index.new(scope)
        references.each do |reference|
          Zones::Occurrences.resolve_zone(scope, reference, :mutable => false, :index => index)
        end
      end

      def draw_space(model, target_entities, target_path, matrix, inverse, item)
        space_group = target_entities.add_group
        BuildingVersions.set_untagged(model, space_group)
        volume_group = space_group.entities.add_group
        BuildingVersions.set_untagged(model, volume_group)
        face = add_floor_face!(model, volume_group.entities, item.outline_m, item.base_height_m, matrix, inverse)

        space_path = target_path + [space_group.persistent_id]
        SPACE_STORE.write(space_group, item.space)
        space_group.name = Names.space(item.space) if space_group.respond_to?(:name=)
        home = Protection.local_transform(model, volume_group, space_path).to_a
        VOLUME_STORE.write(volume_group, item.volume.merge("home_transform" => home))
        volume_group.name = Names.volume(item.volume) if volume_group.respond_to?(:name=)
        FLOOR_SEGMENT_STORE.write(face, item.segment)
        volume_group.locked = true

        id = item.space.fetch("id")
        { "kind" => SPACE_KIND, "id" => id, "change" => "created",
          "reference" => { "space_id" => id, "entity_path" => space_path } }
      end

      def add_floor_face!(model, entities, outline_m, base_height_m, matrix, inverse)
        z_in = PlanOutline.check_host_coordinate!(base_height_m, "base_height_m")
        points = outline_m.map do |x_m, y_m|
          x_in = PlanOutline.check_host_coordinate!(x_m, "Outline x")
          y_in = PlanOutline.check_host_coordinate!(y_m, "Outline y")
          point = Geom::Point3d.new(x_in, y_in, z_in).transform(inverse)
          unless point.x.finite? && point.y.finite? && point.z.finite?
            raise CodedError.new("geometry.invalid", "Transformed outline coordinates exceed finite host bounds.")
          end

          point
        end
        face = entities.add_face(points)
        raise CodedError.new("geometry.failed", "SketchUp could not create the Space floor Face.") unless face

        BuildingVersions.set_untagged(model, face)
        Array(face.edges).each { |edge| BuildingVersions.set_untagged(model, edge) }
        local = face.normal
        world = FaceGeometry.world_normal([local.x, local.y, local.z], matrix)
        face.reverse! if world[2].negative?
        face
      end
    end
  end
end
