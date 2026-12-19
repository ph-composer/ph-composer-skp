# frozen_string_literal: true

module PhComposer
  module Mechanical
    # What the photovoltaic Array catalog registers: the kind, the Building Segment extension that holds which Arrays a
    # Segment has, two reads, the panel's snapshot section and five actions, each one native Undo step. Create,
    # duplicate, assign and delete write the Array and the Segments' lists in one proposal, the lists through Zones'
    # `stage_extension` (SegmentPhotovoltaics); update is the shared catalog's. The reads add each Array's Building
    # Segment, its findings and its export readiness, from the export's own plan (PhotovoltaicExport.live_plan).
    module PhotovoltaicRegistration
      PREFIX = "#{FEATURE_ID}.photovoltaics"
      KIND = Photovoltaics::KIND
      STAGE = SegmentPhotovoltaics::STAGE
      EXISTS = ["The Array exists and is readable."].freeze
      UNIQUE = "Its name, trimmed and in any case, is not another Array's."
      SEGMENT_ID = Shapes.id("bsg", "The Building Segment.", :nullable => true)
      # Staging a Segment's list refuses as any Segment metadata write does, and a target Segment whose list this
      # version does not understand refuses with that payload's code.
      SEGMENT_REFUSES = %w[extension.invalid extension.migration_required extension.schema_unsupported
                           extension.unavailable reference.invalid].freeze
      READ_REFUSES = (VentilatorRegistration::PAGE + Serves::State::REFUSES).freeze
      ROW = Shapes.with(Shapes.row(KIND), {
        "export_name" => Shapes.described(Shapes::TEXT, "The name it exports under: its name with " \
                                                        "its capacity and maker, unless the name " \
                                                        "holds kW."),
        "credited_kwh" => Shapes.described({ "type" => %w[number null], "x-unit" => "kWh/yr" },
                                           "Its production times its factor; null while either " \
                                           "is blank."),
        "building_segment_id" => Shapes.described({ "type" => %w[string null] },
                                                  "The Building Segment that has it; null for " \
                                                  "none."),
        "building_segment" => Shapes.described({ "type" => %w[string null] },
                                               "That Segment's name; null for none."),
        "findings" => ServesRegistration::FINDINGS
      })
      LIST_PARAMS = DefinitionLists.params(ROW).tap do |params|
        params["properties"]["ids"]["items"] = Shapes.id(KIND.id_prefix, "An Array id.")
      end.freeze
      CREATE_PARAMS = Shapes.create(KIND).then do |params|
        params["properties"]["building_segment_id"] =
          Shapes.described(SEGMENT_ID, "The Building Segment that gets its production, null for none; absent for " \
                                       "the Model's default Segment, or none while the Model has no Zone yet.")
        params
      end.freeze
      ASSIGN_PARAMS = Shapes.object({
        "id" => Shapes.id(KIND.id_prefix, "The Array to move."),
        "building_segment_id" => Shapes.described(SEGMENT_ID, "The Building Segment that gets it, or null for " \
                                                              "none. It leaves every other Segment.")
      }).freeze
      ASSIGN_RESULT = Shapes.object({ "id" => Shapes::TEXT, "building_segment_id" => { "type" => %w[string null] } })
      CREATE_EXAMPLE = { "values" => { "name" => "Roof south", "capacity_kw" => 8.4,
                                       "annual_production_kwh" => 10_200.0, "utilization_factor" => 0.75,
                                       "manufacturer" => "Sonnwerk" } }.freeze
      UPDATE_EXAMPLE = { "id" => Shapes.example_id(KIND), "values" => { "utilization_factor" => 1.0 },
                         "expected_values" => { "utilization_factor" => 0.75 } }.freeze
      LIST_EXAMPLES = [{}, { "limit" => 20 }, { "fields" => %w[values building_segment_id findings] }].freeze
      # A finding's severity in a read row: one that keeps the Array out of the export warns, a blocking one errs.
      SEVERITY = { Codes::PV_CAPACITY_MISSING => "info" }.freeze

      module_function

      def install(feature)
        feature.record_kind(KIND)
        feature.extension(SegmentPhotovoltaics::EXTENSION)
        install_reads(feature)
        install_create_and_update(feature)
        install_duplicate_and_assign(feature)
        install_delete(feature)
      end

      def install_reads(feature)
        list = Photovoltaics::Reads::LIST
        feature.query(list, :description => "One bounded page of photovoltaic Arrays in id order, each with its " \
                                            "Building Segment and its findings.",
                            :refuses => READ_REFUSES, :params => LIST_PARAMS,
                            :result => DefinitionLists.result(ROW, :paged => true),
                            :examples => LIST_EXAMPLES) do |request|
          Photovoltaics::Reads.list(request, :extra => usage(request))
        end
        feature.query("#{PREFIX}.all", :description => "Every photovoltaic Array with its values, its Building " \
                                                       "Segment and its findings, for the panel snapshot.",
                                       :response => { "bounded" => false, "prefer" => list },
                                       :refuses => Serves::State::REFUSES, :params => Shapes::NONE,
                                       :result => DefinitionLists.result(ROW, :paged => false),
                                       :examples => [{}]) do |request|
          Photovoltaics::Reads.all(request, :extra => usage(request))
        end
        feature.snapshot_section(PREFIX, :query => "#{PREFIX}.all", :dependencies => [:model],
                                         :tracked_only => true, :row_field => "records")
      end

      # Each row's Building Segment, findings and export readiness, from one read of the Segments and one plan.
      def usage(request)
        segments = SegmentPhotovoltaics.segments(request)
        engine = request.engine
        records, unreadable = DefinitionLists.read(engine, PHOTOVOLTAIC_KIND, engine.ids(PHOTOVOLTAIC_KIND))
        zones = ExportZones.live(Serves::State.zones(request))
        plan = PhotovoltaicExport.live_plan(request, zones, records.to_h { |record| [record.fetch("id"), record] },
                                            unreadable.map { |row| row.fetch("id") })
        lambda do |record|
          id = record.fetch("id")
          holder = SegmentPhotovoltaics.holder(segments, id, SegmentPhotovoltaics.exported_ids(zones))
          found = plan.about(id)
          blockers = found.select { |row| PhotovoltaicPlan.leaves_out?(row) }.map(&:code)
          { "building_segment_id" => holder&.id, "building_segment" => holder&.name,
            "findings" => found.map { |row| Codes.finding(row.code, severity(row), row.message) },
            "export_ready" => blockers.empty?, "export_blockers" => blockers }
        end
      end

      def severity(finding)
        finding.blocks ? "error" : SEVERITY.fetch(finding.code, "warning")
      end

      def install_create_and_update(feature)
        feature.action("#{PREFIX}.create",
                       :description => "Create one #{KIND.label} in a Building Segment, on site with an entered " \
                                       "factor unless values say otherwise. Unless values give them, its " \
                                       "capacity, annual production, utilization factor, manufacturer and model " \
                                       "are blank; a blank production or entered factor leaves it out of the " \
                                       "export.",
                       :refuses => VentilatorRegistration::CREATE | SEGMENT_REFUSES, :params => CREATE_PARAMS,
                       :result => Shapes::RESULT, :participants => [STAGE], :undo_name => "Create #{KIND.label}",
                       :preconditions => [UNIQUE, "A named Building Segment exists."],
                       :side_effects => "Creates one version-owned definition and adds it to the Building " \
                                        "Segment's Arrays.",
                       :examples => [CREATE_EXAMPLE]) do |request, proposal|
          params = request.params
          segment_id = params.key?("building_segment_id") ? params["building_segment_id"] : default_segment(request)
          staged(proposal) do
            created = CatalogOperations.create(request, proposal, KIND.id, :defaults => Photovoltaics,
                                                                           :values => params.fetch("values"),
                                                                           :user_data => params["user_data"])
            SegmentPhotovoltaics.place(request, created.fetch("id"), segment_id)
            created
          end
        end
        feature.action("#{PREFIX}.update",
                       :description => "Edit guarded values of one #{KIND.label}; a changed expected value refuses " \
                                       "and writes nothing. Its Building Segment changes through assign.",
                       :refuses => VentilatorRegistration::EDIT, :params => Shapes.update(KIND),
                       :result => Shapes::RESULT, :undo_name => "Edit #{KIND.label}",
                       :preconditions => EXISTS + ["A new name: #{UNIQUE}"],
                       :side_effects => "Updates one definition and preserves its metadata.",
                       :examples => [UPDATE_EXAMPLE]) do |request, proposal|
          params = request.params
          CatalogOperations.update(request, proposal, KIND.id, :id => params.fetch("id"),
                                                               :values => params.fetch("values"),
                                                               :expected_values => params.fetch("expected_values"))
        end
      end

      def install_duplicate_and_assign(feature)
        feature.action("#{PREFIX}.duplicate",
                       :description => "Duplicate one #{KIND.label} with a new id and source derived; the copy " \
                                       "goes to the original's Building Segment.",
                       :refuses => VentilatorRegistration::DUPLICATE | SEGMENT_REFUSES,
                       :params => Shapes.duplicate(KIND), :result => Shapes::RESULT, :participants => [STAGE],
                       :undo_name => "Duplicate #{KIND.label}", :preconditions => EXISTS,
                       :side_effects => "Creates one definition, user_data copied, in the original's Building " \
                                        "Segment.",
                       :examples => [{ "id" => Shapes.example_id(KIND) }]) do |request, proposal|
          params = request.params
          id = params.fetch("id")
          staged(proposal) do
            exported = SegmentPhotovoltaics.exported_ids(ExportZones.live(Serves::State.zones(request)))
            holder = SegmentPhotovoltaics.holder(SegmentPhotovoltaics.segments(request), id, exported)
            copy = CatalogOperations.duplicate(request, proposal, KIND.id, :id => id, :name => params["name"])
            SegmentPhotovoltaics.place(request, copy.fetch("id"), holder&.id)
            copy
          end
        end
        feature.action("#{PREFIX}.assign",
                       :description => "Move one #{KIND.label} to a Building Segment, or to none with null. It " \
                                       "leaves every other Segment, so it is never counted twice.",
                       :refuses => %w[record.unreadable target.not_found target.wrong_kind validation.failed] +
                                   SEGMENT_REFUSES,
                       :params => ASSIGN_PARAMS, :result => ASSIGN_RESULT, :participants => [STAGE],
                       :undo_name => "Assign #{KIND.label}",
                       :preconditions => EXISTS + ["A named Building Segment exists."],
                       :side_effects => "Rewrites the Arrays of each Building Segment it leaves or joins.",
                       :examples => [{ "id" => Shapes.example_id(KIND), "building_segment_id" => "bsg_Ab12Cd34Ef56" },
                                     { "id" => Shapes.example_id(KIND),
                                       "building_segment_id" => nil }]) do |request, proposal|
          params = request.params
          id = params.fetch("id")
          staged(proposal) do
            request.engine.find(KIND.id, id)
            { "id" => id, "building_segment_id" => SegmentPhotovoltaics.place(request, id,
                                                                              params.fetch("building_segment_id")) }
          end
        end
      end

      def install_delete(feature)
        feature.action("#{PREFIX}.delete",
                       :description => "Delete one #{KIND.label}, taking it out of its Building Segment in the same " \
                                       "step.",
                       :refuses => VentilatorRegistration::DELETE | SEGMENT_REFUSES,
                       :params => Shapes.delete(KIND), :result => Shapes.with_removed_user_data(Shapes::RESULT),
                       :participants => [STAGE], :undo_name => "Delete #{KIND.label}", :preconditions => EXISTS,
                       :side_effects => "Deletes one definition and its metadata, and rewrites the Building " \
                                        "Segment that has it; Undo restores both.",
                       :examples => [{ "id" => Shapes.example_id(KIND) }]) do |request, proposal|
          params = request.params
          id = params.fetch("id")
          expected = params.fetch("expected_values", {})
          staged(proposal) do
            Serves::Operations.stale!(request, KIND.id, id, expected)
            SegmentPhotovoltaics.place(request, id, nil)
            CatalogOperations.delete(request, proposal, KIND.id, :id => id, :expected_values => expected)
          end
        end
      end

      # The Model's default Building Segment, nil while it has none.
      def default_segment(request)
        request.query("ph_composer.zones.options.all").fetch("default_segment_id")
      end

      # Runs an action's writes, refusing the whole proposal on any error, as the Serves operations do.
      def staged(proposal)
        yield
      rescue StandardError => error
        proposal.refuse(error)
        raise
      end
    end
  end
end
