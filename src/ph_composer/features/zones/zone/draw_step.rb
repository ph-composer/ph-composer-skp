# frozen_string_literal: true

module PhComposer
  module Zones
    # Draws one or more closed Zone prisms from validated CCW 2D outlines and elevation bounds inside
    # the active Building Version (creating the first Building Version on an unversioned Model).
    # Builds each Face directly with add_face and explicit world-normal orientation rather than pushpull.
    class DrawZonesStep
      attr_reader :affected

      def initialize(zones:, revision:, first_version_record: nil, catalog: nil, target_version: nil,
                     suggest_settings: nil)
        @zones = zones.map do |item|
          Draw::PlannedZone.new(:outline_m => DeepCopy.frozen(item.outline_m),
                                :base_height_m => item.base_height_m,
                                :top_height_m => item.top_height_m,
                                :record => DeepCopy.frozen(item.record))
        end.freeze
        @revision = revision
        @first_version_record = first_version_record && DeepCopy.frozen(first_version_record)
        @catalog = catalog
        @target_version = target_version && DeepCopy.frozen(target_version)
        @suggest_settings = suggest_settings && DeepCopy.frozen(suggest_settings)
        @affected = initial_affected
      end

      def descriptor
        base = {
          "name" => "draw_zones", "revision" => @revision,
          "zones" => @zones.map do |item|
            { "outline_m" => item.outline_m, "base_height_m" => item.base_height_m,
              "top_height_m" => item.top_height_m, "record" => item.record }
          end
        }
        base["first_version_record"] = @first_version_record if @first_version_record
        base["target_version"] = @target_version if @target_version
        base["suggest_settings"] = @suggest_settings if @suggest_settings
        base
      end

      def temporary_ids
        ids = @zones.map { |item| item.record.fetch("id") }
        ids << @first_version_record.fetch("id") if @first_version_record
        ids
      end

      def apply(model, slots)
        EditContext.enter_root(model)
        if @suggest_settings && Faces::Settings.read(model) != @suggest_settings
          raise CodedError.new("target.changed", "Zone settings changed after preview. Nothing was written.")
        end

        target_entities, target_path, target_transform, extra = prepare_target(model)
        matrix = target_transform.to_a
        FaceGeometry.check_transform!(matrix)
        inverse = target_transform.inverse
        zone_affected = @zones.map do |item|
          draw_zone(model, target_entities, target_path, target_transform, matrix, inverse, item, slots)
        end
        @affected = extra + zone_affected
      end

      private

      def initial_affected
        extra = if @first_version_record
                  [{ "kind" => "building_version", "id" => @first_version_record.fetch("id"), "change" => "created" }]
                else
                  []
                end
        extra + @zones.map { |item| { "kind" => "zone", "id" => item.record.fetch("id"), "change" => "created" } }
      end

      def prepare_target(model)
        if @first_version_record
          unless BuildingVersions.state(model).nil? && BuildingVersions.index(model).empty?
            raise CodedError.new("target.changed", "Building Versions changed before draw apply.")
          end

          building = OccurrencePath.root_entities(model).add_group
          BuildingVersions.set_untagged(model, building)
          BuildingVersions.write_record(building, @first_version_record)
          building.name = @first_version_record.fetch("name") if building.respond_to?(:name=)
          BuildingVersions.migrate_model_version_records(model, building, @catalog) if @catalog
          version_id = @first_version_record.fetch("id")
          BuildingVersions.write_state(model, :active_id => version_id, :order => [version_id])
          return [building.entities, [building.persistent_id], building.transformation,
                  [{ "kind" => "building_version", "id" => version_id, "change" => "created" }]]
        end

        target = BuildingVersions.find_writable_entry!(model, @target_version.fetch(:id), @target_version.fetch(:path))
        [target.entity.entities, target.path, target.transform, []]
      end

      def draw_zone(model, target_entities, target_path, target_transform, matrix, inverse, item, slots)
        record = item.record
        group = target_entities.add_group
        BuildingVersions.set_untagged(model, group)
        build_prism!(model, group.entities, item, matrix, inverse)
        ZONE_STORE.write(group, record)
        group.name = record.fetch("name") if group.respond_to?(:name=)
        Names.track(model, group)
        zone_path = target_path + [group.persistent_id]
        classify_faces(model, group, zone_path, target_transform * group.transformation, record) if @suggest_settings
        reference = { "zone_id" => record.fetch("id"), "zone_path" => zone_path }
        slots[record.fetch("id")] = reference
        { "kind" => "zone", "id" => record.fetch("id"), "change" => "created", "reference" => reference }
      end

      def build_prism!(model, entities, item, matrix, inverse)
        outline = item.outline_m
        bottom = outline.map { |x, y| point_local(x, y, item.base_height_m, inverse) }
        top = outline.map { |x, y| point_local(x, y, item.top_height_m, inverse) }
        add_oriented_face!(model, entities, bottom.reverse, [0.0, 0.0, -1.0], matrix)
        add_oriented_face!(model, entities, top, [0.0, 0.0, 1.0], matrix)
        outline.each_index do |index|
          following = (index + 1) % outline.length
          dx = outline[following][0] - outline[index][0]
          dy = outline[following][1] - outline[index][1]
          wall_points = [bottom[index], bottom[following], top[following], top[index]]
          add_oriented_face!(model, entities, wall_points, [dy, -dx, 0.0], matrix)
        end
        expected = outline.length + 2
        actual = entities.grep(Sketchup::Face).length
        return if actual == expected

        raise CodedError.new("geometry.failed",
                             "Expected #{expected} Faces for Zone \"#{item.record.fetch('name')}\", got #{actual}.")
      end

      def add_oriented_face!(model, entities, points, expected_normal, matrix)
        face = entities.add_face(points)
        raise CodedError.new("geometry.failed", "SketchUp could not create a Face from the outline.") unless face

        BuildingVersions.set_untagged(model, face)
        Array(face.edges).each { |edge| BuildingVersions.set_untagged(model, edge) }
        local = face.normal
        world = FaceGeometry.world_normal([local.x, local.y, local.z], matrix)
        dot = world[0] * expected_normal[0] + world[1] * expected_normal[1] + world[2] * expected_normal[2]
        face.reverse! if dot.negative?
        face
      end

      def point_local(x_m, y_m, z_m, inverse)
        x_in = PlanOutline.check_host_coordinate!(x_m, "Outline x")
        y_in = PlanOutline.check_host_coordinate!(y_m, "Outline y")
        z_in = PlanOutline.check_host_coordinate!(z_m, "Elevation z")
        point = Geom::Point3d.new(x_in, y_in, z_in).transform(inverse)
        unless point.x.finite? && point.y.finite? && point.z.finite?
          raise CodedError.new("geometry.invalid", "Transformed outline coordinates exceed finite host bounds.")
        end

        point
      end

      def classify_faces(model, group, zone_path, zone_transform, record)
        zone = ZoneOccurrence.new(:entity => group, :path => zone_path, :transform => zone_transform,
                                  :record => record, :shared_definition => false, :nested => false,
                                  :locked_parent => false)
        stamp = Schema.stamp(record)
        group.entities.grep(Sketchup::Face).each do |face|
          occurrence = FaceOccurrence.new(:entity => face, :zone => zone, :path => [face.persistent_id],
                                          :transform => zone_transform, :entities => group.entities)
          suggested = Faces::Geometry.suggested_values(occurrence, :settings => @suggest_settings)
          face_id = Records::Identity.derived("fac", "model" => model.guid, "revision" => @revision,
                                                     "zone_path" => zone_path, "entity_path" => [face.persistent_id])
          face_record = Faces::Schema.validate!(
            { "id" => face_id, "schema_version" => 1, "user_data" => {}, "extension_data" => {} }.merge(suggested)
          )
          Faces::FACE_STORE.write(face, face_record)
          STAMP_STORE.write(face, stamp)
        end
      end
    end
  end
end
