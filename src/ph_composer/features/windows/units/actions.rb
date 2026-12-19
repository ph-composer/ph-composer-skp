# frozen_string_literal: true

require_relative "batch"
require_relative "identity_step"
require_relative "place_step"
require_relative "read_context"

module PhComposer
  module Windows
    module Units
      module Actions
        module_function

        # Places every Window of `placements` or none. Each names its `host` Face, `type_id` and `anchor`, and
        # the `offsets` that place the anchor on the Face, in metres along its plane axes.
        def place(request, proposal, placements:)
          identity = Records::Identity.allocator(request, "placements" => placements)
          Mutation.prepare(request, proposal, :identity => identity)
          reads = ReadContext.new(request)
          several_hosts = placements.map { |row| row.fetch("host") }.uniq.length > 1
          primaries = {}
          batch = Batch.new(placements)
          batch.plan do |row|
            host = reads.host_reference(row.fetch("host"), :batch => several_hosts)
            placement(request, row, host, identity).tap { |item| primary!(request, item.type, primaries) }
          end
          batch.check_fit(reads.outsider_outlines)
          step = PlaceStep.new(:model => request.model, :placements => batch.planned!)
          parents = step.parent_paths.map { |path| PhComposer::Operations::EntityScope.new(path) }
          proposal.add_step(step, :scopes => [MutationScope.new(:definition_ids => step.definition_ids), *parents])
          { "unit_ids" => step.temporary_ids }
        end

        def placement(request, row, host, identity)
          type = request.engine.find(TYPE_KIND, row.fetch("type_id"))
          offsets = row.fetch("offsets")
          point = Placement::Offsets.point(host.geometry, :x_m => offsets.fetch("x_m"), :y_m => offsets.fetch("y_m"))
          record = { "id" => identity.call("wun"), "schema_version" => 1,
                     "window_type_id" => type.fetch("id"), "anchor" => row.fetch("anchor"),
                     "user_data" => DeepCopy.call(row.fetch("user_data", {})), "extension_data" => {} }
          UnitPlacement.at(:host => host, :type => type, :record => record, :point_m => point)
        end

        # A Type's primary definition must still be drawn as its Type, checked once per Type; each row of the
        # Type is refused for it.
        def primary!(request, type, checked)
          id = type.fetch("id")
          unless checked.key?(id)
            checked[id] = begin
              definition = DefinitionIndex.resolve(request.model, id)
              NativeUnit.check_primary!(definition, :type_id => id, :plan => DefinitionPlan.build(type)) if definition
              nil
            rescue CodedError => error
              error
            end
          end
          raise checked.fetch(id) if checked.fetch(id)
        end

        LIST = "#{FEATURE_ID}.units.list"
        DETAIL = "#{FEATURE_ID}.units.detail"
        # The parts of a Unit's row units.detail reaches; reference, id and schema_version are in every row.
        DETAIL_PARTS = %w[name values user_data extension_data extension_status host offsets findings].freeze

        # Paged: one page cut by size (Pages.bounded) whose rows are built only for that page, projected by
        # `fields` and, with `metadata` "summary", without the metadata maps (RecordQueries.summarize) and
        # with the native name cut as every name in a bounded row is.
        def list(request, paged: true)
          params = request.params
          check_fields!(params["fields"])
          reads = ReadContext.new(request)
          id_counts = reads.occurrences.group_by { |item| item.record.fetch("id") }.transform_values(&:length)
          # Every outline is read before any row, so a malformed Unit refuses the whole read.
          reads.outline_index
          items = reads.occurrences.sort_by(&:path)
          items = items.select { |item| params.fetch("ids").include?(item.record.fetch("id")) } if params.key?("ids")
          build = ->(item) { unit_row(request, reads, item, id_counts) }
          unless paged
            rows = items.map(&build)
            Mutation.remember_identities(request, id_counts)
            return { "units" => rows }
          end

          summary = params["metadata"] == "summary"
          prepare = ->(page) { page.map { |item| project(build.call(item), params["fields"], summary) } }
          rows, cursor = Pages.bounded(request, LIST, items, :key => :path.to_proc, :prepare => prepare)
          { "units" => rows, "next_cursor" => cursor, "total" => items.length }
        end

        # One part of one Unit's row, exactly, in fragments (shell/fragments.rb). The reference resolves as
        # every Unit action resolves it, so a moved, copied or re-identified Unit refuses rather than
        # answering another occurrence's data.
        def detail(request)
          reference = request.params.fetch("unit")
          item = Occurrences.resolve(request.scope, reference)
          reads = ReadContext.new(request)
          id_counts = reads.occurrences.count { |other| other.record.fetch("id") == item.record.fetch("id") }
          reads.outline_index
          row = unit_row(request, reads, item, item.record.fetch("id") => id_counts)
          { "unit_id" => reference.fetch("unit_id") }
            .merge(Fragments.detail(request, DETAIL, row, request.params.fetch("path"), :parts => DETAIL_PARTS))
        end

        def check_fields!(fields)
          unknown = Array(fields) - RECORD_KIND.fields.map(&:key)
          raise CodedError.new("params.invalid", "A Window unit has no field #{unknown.first}.") unless unknown.empty?
        end

        def project(row, fields, summary)
          values = row.fetch("values")
          row["values"] = values.slice(*fields) if fields
          return row unless summary

          RecordQueries.summarize(row, values).merge(OccurrencePath.bounded_names(row.slice("name")))
        end

        # One Unit occurrence as the list shows it, with the findings its Type, host and neighbours raise. Its
        # outline is tested only against the outlines the read's index finds beside it.
        def unit_row(request, reads, item, id_counts)
          type = reads.type(item)
          host = reads.host(item, :writable => false)
          canonical = reads.primary_definition(item.record.fetch("window_type_id"))
          transform = reads.transform(item)
          plan = type ? reads.plan(type) : nil
          matches = type ? reads.definition_matches?(item.entity.definition, type) : nil
          frame = host && type ? reads.host_frame(host) : nil
          outline = type ? reads.authored_outline(item) : nil
          neighbours = ->(outline_m) { reads.outline_index.near(outline_m, :except => item.path) }
          findings = State.findings(item, :type => type, :canonical_definition => canonical,
                                          :host_geometry => host&.geometry, :neighbour_outlines => neighbours,
                                          :host_values => host ? host.values : {},
                                          :host_state => host ? host.zone_state : nil,
                                          :shared_id => id_counts.fetch(item.record.fetch("id")) > 1,
                                          :plan => plan, :definition_matches => matches,
                                          :host_frame => frame, :outline_m => outline, :transform => transform)
          { "reference" => item.reference, "id" => item.record.fetch("id"), "schema_version" => 1,
            "name" => item.entity.name, "values" => RECORD_KIND.values(item.record),
            "user_data" => item.record.fetch("user_data", {}),
            "extension_data" => item.record.fetch("extension_data", {}),
            "extension_status" => Records::Metadata.status_map(item.record, request.registry.catalog),
            "host" => host&.reference,
            "offsets" => unit_offsets(reads, item, type, host, findings,
                                      :host_frame => frame, :plan => plan, :transform => transform),
            "findings" => findings }
        end

        def unit_offsets(reads, item, type, host, findings, host_frame: nil, plan: nil, transform: nil)
          return nil unless host && type
          return nil if findings.any? { |finding| finding.fetch("code") == "window.off_host" }

          resolved_plan = plan || reads.plan(type)
          anchor = if transform
                     WorldGeometry.anchor_parsed(resolved_plan, item.record.fetch("anchor"), transform)
                   else
                     WorldGeometry.anchor(resolved_plan, item.record.fetch("anchor"), item.transform.to_a)
                   end
          frame = host_frame || Placement::HostFrame.new(host.geometry)
          return nil if frame.plane.signed_distance_m(anchor).abs > FaceGeometry::QUANTUM_M

          Placement::Offsets.from_point(frame, anchor, :on_plane_checked => true).transform_values do |value|
            rounded = value.round(9)
            rounded.zero? ? 0.0 : rounded
          end
        end

        private_class_method :placement, :primary!, :unit_row, :unit_offsets, :check_fields!, :project
      end
    end
  end
end
