# frozen_string_literal: true

module PhComposer
  module Spaces
    # Plans `ph_composer.spaces.draw`: validates a batch of 2D plan outlines, optional hosting Zones,
    # elevations and heights, reserves explicit numbers upfront, and stages one DrawSpacesStep (plus
    # the Model's last_height_m update when an explicit height_m was supplied) as one Undo step.
    module Draw
      # Kept to 100 rows so created or refused responses fit Pages::REPLY_BYTES.
      LIMIT = 100
      DEFAULT_FACTOR = 1.0
      PlannedSpace = Data.define(:outline_m, :base_height_m, :space, :volume, :segment, :zone_reference)

      module_function

      def call(request, proposal, spaces:)
        placement = BuildingPlacement.refusal(request.scope, [])
        raise CodedError.new(*placement) if placement

        inverse_matrix = if request.scope.versioned?
                           FaceGeometry.check_transform!(request.scope.entry.transform.to_a)
                           request.scope.entry.transform.inverse.to_a
                         end
        EditContext.shown!(request.model) unless EditContext.current(request.model).empty?
        default_height_m = Settings.default_height_m(request.model)
        zone_index = request.locate_index(ZONE_KIND) if spaces.any? { |row| row["zone"] }
        zone_cache = {}
        floor_z_cache = {}
        checked = validate_rows(request, spaces, default_height_m, inverse_matrix, zone_index, zone_cache,
                                floor_z_cache)
        planned, last_explicit_height_m = build_planned_spaces(request, checked)
        step, scopes, version_result = build_step_plan(request.scope, planned)
        proposal.add_step(step, :scopes => scopes)
        Authoring.record_height(request, proposal, last_explicit_height_m) if last_explicit_height_m
        { "space_ids" => planned.map { |item| item.space.fetch("id") }, **version_result }
      end

      def validate_rows(request, spaces, default_height_m, inverse_matrix, zone_index, zone_cache, floor_z_cache)
        checked = []
        refused = {}
        spaces.each_with_index do |row, index|
          checked << validate_row(request, row, default_height_m, inverse_matrix, zone_index, zone_cache, floor_z_cache)
        rescue CodedError => error
          refused[index] = error
        end
        raise PlanOutline.batch_refusal(spaces, refused, "Spaces") unless refused.empty?

        checked
      end

      def validate_row(request, row, default_height_m, inverse_matrix, zone_index, zone_cache, floor_z_cache)
        polygon = PlanOutline.normalize!(row.fetch("outline_m"))
        zone_ref, located = resolve_cached_zone(request, row["zone"], zone_index, zone_cache)
        base_m = resolve_base_height_m(row, zone_ref, located, floor_z_cache)
        PlanOutline.check_host_coordinate!(base_m, "base_height_m")
        check_transform_bounds!(inverse_matrix, polygon.points_m, base_m)
        explicit_height = row.key?("height_m") && !row["height_m"].nil?
        height_m = explicit_height ? PlanOutline.finite_number!(row.fetch("height_m"), "height_m") : default_height_m
        unless height_m.positive?
          raise CodedError.new("validation.failed", "height_m must be greater than 0.")
        end

        PlanOutline.check_host_coordinate!(height_m, "height_m")

        weighting_factor = row.fetch("weighting_factor", DEFAULT_FACTOR)
        { :outline_m => polygon.points_m, :base_height_m => base_m, :height_m => height_m,
          :explicit_height => explicit_height, :zone_ref => zone_ref, :name => row["name"].to_s,
          :number => row["number"], :weighting_factor => weighting_factor }
      end

      def check_transform_bounds!(inverse_matrix, points_m, base_m)
        return unless inverse_matrix

        points_m.each { |x_m, y_m| PlanOutline.check_transformed_point!(x_m, y_m, base_m, inverse_matrix) }
      end

      def resolve_cached_zone(request, raw_zone, zone_index, zone_cache)
        return [nil, nil] if raw_zone.nil?

        ref = Authoring.zone_reference(raw_zone)
        key = [ref.fetch("zone_id"), ref.fetch("zone_path")]
        status, payload = zone_cache.fetch(key) do
          zone_cache[key] = [:ok, request.locate(ZONE_KIND, ref, :mutable => false, :index => zone_index)]
        rescue CodedError => error
          zone_cache[key] = [:error, error]
        end
        raise payload if status == :error

        [ref, payload]
      end

      def resolve_base_height_m(row, zone_ref, located, floor_z_cache)
        if row.key?("base_height_m") && !row["base_height_m"].nil?
          return PlanOutline.finite_number!(row.fetch("base_height_m"), "base_height_m")
        end

        unless located
          raise CodedError.new("geometry.invalid", "base_height_m is required when no hosting Zone is given.")
        end

        key = [zone_ref.fetch("zone_id"), zone_ref.fetch("zone_path")]
        status, payload = floor_z_cache.fetch(key) do
          floor_z_cache[key] = [:ok, zone_floor_z!(located, zone_ref.fetch("zone_id"))]
        rescue CodedError => error
          floor_z_cache[key] = [:error, error]
        end
        raise payload if status == :error

        payload
      end

      def zone_floor_z!(located, zone_id)
        floor_zs = []
        all_zs = []
        zone_transform = located.transform * located.entity.transformation
        collect_face_zs(located.entity.entities, [], zone_transform, floor_zs, all_zs)
        return floor_zs.min unless floor_zs.empty?
        return all_zs.min unless all_zs.empty?

        raise CodedError.new("geometry.invalid",
                             "Zone #{zone_id} has no envelope Faces to supply base_height_m.")
      end

      def collect_face_zs(entities, containers, transform, floor_zs, all_zs)
        entities.each do |entity|
          if entity.is_a?(Sketchup::Face)
            next if Zones::Occurrences.envelope_excluded?(containers + [entity])

            min_z = entity.vertices.map { |vertex| vertex.position.transform(transform).z.to_f }.min
            next unless min_z

            min_z_m = min_z * FaceGeometry::INCH_TO_M
            all_zs << min_z_m
            record = Zones::Occurrences.face_record(entity)
            floor_zs << min_z_m if record && record["face_type"] == "Floor"
          elsif entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
            next if BuildingVersions.version_entity?(entity) || Zones::Occurrences.zone_record?(entity)
            next if entity.is_a?(Sketchup::ComponentInstance) && entity.definition.behavior.cuts_opening?

            child_entities = entity.is_a?(Sketchup::Group) ? entity.entities : entity.definition.entities
            collect_face_zs(child_entities, containers + [entity], transform * entity.transformation,
                            floor_zs, all_zs)
          end
        end
      end

      def build_planned_spaces(request, checked)
        scan = Occurrences.scan(request.scope)
        reserved = Hash.new { |hash, key| hash[key] = [] }
        checked.each do |item|
          zone_id = item[:zone_ref]&.fetch("zone_id")
          reserved[zone_id] << item[:number] if item[:number]
        end

        allocate = Records::Identity.allocator(request, request.params)
        last_explicit_height_m = nil
        planned = checked.map do |item|
          last_explicit_height_m = item[:height_m] if item[:explicit_height]
          zone_id = item[:zone_ref]&.fetch("zone_id")
          number = item[:number] || allocate_number(scan, zone_id, reserved[zone_id])
          build_planned_space(allocate, item, zone_id, number)
        end
        [planned, last_explicit_height_m]
      end

      def allocate_number(scan, zone_id, reserved)
        number = Authoring.next_number(scan, zone_id, reserved)
        reserved << number
        number
      end

      def build_planned_space(allocate, item, zone_id, number)
        space = {
          "id" => allocate.call("spc"), "schema_version" => 1, "name" => item[:name],
          "number" => number, "default_height_m" => item[:height_m], "next_volume_sequence" => 2
        }
        space["zone_id"] = zone_id if zone_id
        volume = Authoring.new_volume(allocate, 1, item[:height_m])
        segment = Authoring.new_segment(allocate).merge("weighting_factor" => item[:weighting_factor])
        Spaces.validate!(SPACE, space)
        Spaces.validate!(VOLUME, volume)
        Spaces.validate!(FLOOR_SEGMENT, segment)
        PlannedSpace.new(:outline_m => item[:outline_m], :base_height_m => item[:base_height_m],
                         :space => space, :volume => volume, :segment => segment,
                         :zone_reference => item[:zone_ref])
      end

      def build_step_plan(scope, planned)
        if scope.versioned?
          target_version = Authoring.active_version(scope)
          step = DrawSpacesStep.new(:spaces => planned, :target_version => target_version)
          scopes = [Operations::EntityScope.new(scope.entry.path, :members => []), BuildingVersions::MutationScope.new]
          version_result = { "version_id" => scope.entry.id, "version_name" => scope.entry.name }
          return [step, scopes, version_result]
        end

        step = DrawSpacesStep.new(:spaces => planned)
        scopes = [Operations::EntityScope.new([], :members => []), BuildingVersions::MutationScope.new]
        [step, scopes, {}]
      end

      private_class_method :validate_rows, :validate_row, :check_transform_bounds!, :resolve_cached_zone,
                           :resolve_base_height_m, :zone_floor_z!, :collect_face_zs, :build_planned_spaces,
                           :allocate_number, :build_planned_space, :build_step_plan
    end
  end
end
