# frozen_string_literal: true

module PhComposer
  module Zones
    # Plans `ph_composer.zones.draw`: validates a batch of 2D plan outlines and elevation bounds,
    # allocates deterministic Zone ids (and a first Building Version on an unversioned Model), and
    # stages one DrawZonesStep so the whole batch lands in a single Undo step.
    module Draw
      # Matches Windows::Units::Batch::LIMIT so 100 created or refused rows fit Pages::REPLY_BYTES.
      LIMIT = 100
      PlannedZone = Data.define(:outline_m, :base_height_m, :top_height_m, :record)

      module_function

      def call(request, proposal, zones:)
        placement = BuildingPlacement.refusal(request.scope, [])
        raise CodedError.new(*placement) if placement

        inverse_matrix = if request.scope.versioned?
                           FaceGeometry.check_transform!(request.scope.entry.transform.to_a)
                           request.scope.entry.transform.inverse.to_a
                         end
        EditContext.shown!(request.model) unless EditContext.current(request.model).empty?
        if request.scope.versioned? && Options.settings(request.engine).nil? &&
           Options::Adoption.preview(request, Options::Inventory.rows(request.scope)).fetch("required")
          Options.refuse("zone.options_adoption_required", "Adopt existing Zone choices before making another Zone")
        end

        face_settings = Faces::Settings.read(request.model)
        checked = validate_rows(request, zones, inverse_matrix)
        default_segment = Options.ensure_default(request, proposal, :check_adoption => request.scope.versioned?)
        planned = build_planned_zones(request, proposal, checked, default_segment.fetch("id"))
        suggest_settings = face_settings.fetch("suggest_on_make") ? face_settings : nil
        version_plan = build_version_plan(request, planned, suggest_settings)
        proposal.add_step(version_plan.fetch(:step), :scopes => version_plan.fetch(:scopes))
        version_plan.fetch(:result)
      end

      def validate_rows(request, zones, inverse_matrix)
        checked = []
        refused = {}
        zones.each_with_index do |row, index|
          checked << validate_row(request, row, inverse_matrix)
        rescue CodedError => error
          refused[index] = error
        end
        raise PlanOutline.batch_refusal(zones, refused, "Zones") unless refused.empty?

        checked
      end

      def validate_row(request, row, inverse_matrix)
        polygon = PlanOutline.normalize!(row.fetch("outline_m"))
        base_m, top_m = PlanOutline.check_heights!(row.fetch("base_height_m"), row.fetch("top_height_m"))
        check_transform_bounds!(inverse_matrix, polygon.points_m, base_m, top_m)
        ground_depth_mm = PlanOutline.finite_number!(row.fetch("ground_depth_mm", 0.0), "ground_depth_mm")
        segment_id = row.key?("building_segment_id") ? row.fetch("building_segment_id") : :default
        request.engine.find(Options::SEGMENT_KIND, segment_id) if segment_id != :default && !segment_id.nil?
        level_id = row["level_id"]
        request.engine.find(Options::LEVEL_KIND, level_id) if level_id

        { :outline_m => polygon.points_m, :base_height_m => base_m, :top_height_m => top_m,
          :name => row["name"], :segment_id => segment_id, :level_id => level_id,
          :ground_depth_mm => ground_depth_mm }
      end

      def check_transform_bounds!(inverse_matrix, points_m, base_m, top_m)
        return unless inverse_matrix

        points_m.each do |x_m, y_m|
          PlanOutline.check_transformed_point!(x_m, y_m, base_m, inverse_matrix)
          PlanOutline.check_transformed_point!(x_m, y_m, top_m, inverse_matrix)
        end
      end

      def build_planned_zones(request, proposal, checked, default_segment_id)
        existing = Occurrences.zones(request.scope)
        existing_ids = existing.map { |zone| zone.record.fetch("id") }
        used_names = existing.map { |zone| zone.record.fetch("name") }
        checked.each { |item| used_names << item[:name] if item[:name] }
        allocate = Records::Identity.allocator(request, request.params)

        checked.map do |item|
          zone_id = allocate.call("zon")
          if existing_ids.include?(zone_id)
            raise CodedError.new("target.ambiguous", "The proposed Zone identity is already present.")
          end

          existing_ids << zone_id
          name = item[:name] || allocate_name(used_names)
          segment_id = item[:segment_id] == :default ? default_segment_id : item[:segment_id]
          record = build_record(request, proposal, zone_id, name, segment_id, item[:level_id], item[:ground_depth_mm])
          PlannedZone.new(:outline_m => item[:outline_m], :base_height_m => item[:base_height_m],
                          :top_height_m => item[:top_height_m], :record => record)
        end
      end

      def allocate_name(used_names)
        name = Records::Names.numbered("Zone", used_names, :compare => :itself.to_proc)
        used_names << name
        name
      end

      def build_record(request, proposal, zone_id, name, segment_id, level_id, ground_depth_mm)
        evidence = Options.evidence(request.engine, { "building_segment_id" => segment_id, "level_id" => level_id },
                                    proposal)
        Schema.validate!(
          "id" => zone_id, "schema_version" => ZONE_SCHEMA_VERSION, "name" => name,
          "building_segment_id" => segment_id, "level_id" => level_id,
          "ground_depth_mm" => ground_depth_mm, "user_data" => {}, "extension_data" => {},
          "choice_evidence" => evidence
        )
      end

      def build_version_plan(request, planned, suggest_settings)
        zone_ids = planned.map { |item| item.record.fetch("id") }
        unless request.scope.versioned?
          version_id = Records::Identity.derived(BuildingVersions::ID_PREFIX,
                                                 "model" => request.model.guid, "revision" => request.revision,
                                                 "zones" => zone_ids)
          version_name = BuildingVersions::DEFAULT_FIRST_NAME
          first_record = BuildingVersions.build_record(:id => version_id, :name => version_name)
          step = DrawZonesStep.new(:zones => planned, :revision => request.revision,
                                   :first_version_record => first_record, :catalog => request.registry.catalog,
                                   :suggest_settings => suggest_settings)
          scopes = [Operations::EntityScope.new([], :members => []),
                    BuildingVersions::MutationScope.new(:catalog => request.registry.catalog)]
          return { :step => step, :scopes => scopes,
                   :result => { "zone_ids" => zone_ids, "version_id" => version_id, "version_name" => version_name,
                                "created_version" => true } }
        end

        active = request.scope.entry
        step = DrawZonesStep.new(:zones => planned, :revision => request.revision,
                                 :target_version => { :id => active.id, :path => active.path },
                                 :suggest_settings => suggest_settings)
        scopes = [Operations::EntityScope.new(active.path, :members => []), BuildingVersions::MutationScope.new]
        { :step => step, :scopes => scopes,
          :result => { "zone_ids" => zone_ids, "version_id" => active.id, "version_name" => active.name,
                       "created_version" => false } }
      end

      private_class_method :validate_rows, :validate_row, :build_planned_zones, :allocate_name,
                           :build_record, :build_version_plan
    end
  end
end
