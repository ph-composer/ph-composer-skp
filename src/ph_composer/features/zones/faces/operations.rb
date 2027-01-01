# frozen_string_literal: true

module PhComposer
  module Zones
    module Faces
      # The Face handlers the declarations register: the reads, Classify, Suggest and Reverse. The
      # Attached zone writes are in attached_zone_operations.rb. Each only reads and proposes; the
      # dispatcher owns the native operation.

      module_function

      # Refusals that leave a Face unwritable where it sits; the user's remedy is on the Group.
      UNWRITABLE_CODES = %w[target.shared_definition target.locked].freeze

      # What the palette shows: what the tool is set to, and what it may be set to. The words each
      # value is shown by belong to whichever surface shows it; the stored honeybee string is the
      # contract (context/UBIQUITOUS_LANGUAGE.md).
      def tool_state(session)
        tool = classify_tool(session)
        {
          "active" => tool.active?,
          "palette" => tool.palette.each_with_object({}) { |(field, intent), chosen| chosen[field] = intent["value"] },
          "face_types" => ASSIGNABLE_FACE_TYPES,
          "boundary_conditions" => PALETTE_BOUNDARIES,
          "gesture_face_limit" => gesture_face_limit
        }
      end

      # Locate changes the camera and the viewport's outline, and Select the selection and the camera,
      # and nothing else, which is why they are view commands rather than actions: registering one as an
      # action would manufacture an Undo entry for a read (context/AGENT_INTERFACE.md, "Focused
      # reads and visual context").
      # `faces` names Face occurrences; `zones`, Zone occurrences whose Faces are all located. One of the two.
      def locate(request, faces: nil, zones: nil)
        unless faces.nil? ^ zones.nil?
          raise CodedError.new("params.invalid", "Name faces or zones to locate, not both.")
        end

        if zones
          found, missing = Locate.zones(request.session, zones)
          return { "found" => found, "missing" => missing }
        end
        found = Locate.call(request.session, faces)
        { "found" => found.length, "missing" => faces.length - found.length }
      end

      def select(request, faces:)
        found = Locate.select(request.session, faces)
        { "found" => found.length, "missing" => faces.length - found.length }
      end

      # One page of Face occurrences in root-to-Face path order, filtered by Zone id, Zone path or Face
      # id. The walk covers the Model once; only the page's rows are measured and resolved, and with
      # `fields` a row is its reference and the named values, with no geometry or derived state.
      def list(request)
        params = request.params
        index = Zones::Index.new(request.scope)
        occurrences = Zones::Occurrences.zones(request.scope, :index => index).flat_map do |zone|
          next [] if params.key?("zone_ids") && !params["zone_ids"].include?(zone.record.fetch("id"))
          next [] if params.key?("zone_paths") && !params["zone_paths"].include?(zone.path)

          Zones::Occurrences.faces(zone, :index => index)
        end
        if params.key?("ids")
          occurrences = occurrences.select do |face|
            params["ids"].include?(FACE_STORE.read(face.entity)&.fetch("id", nil))
          end
        end
        occurrences = occurrences.sort_by { |face| face.zone.path + face.path }
        page, next_cursor = Pages.slice(request, "#{PREFIX}.list", occurrences,
                                        :key => ->(face) { face.zone.path + face.path })
        load_catalog = AssemblyAssignment.catalog_reader(request)
        load_settings = settings_reader(request)
        rows = page.map do |face|
          next projected_view(face, params["fields"]) if params.key?("fields")

          face_view(request, face, :index => index, :load_catalog => load_catalog, :load_settings => load_settings)
        end
        { "faces" => rows, "units" => { "area_m2" => "m2" }, "next_cursor" => next_cursor,
          "total" => occurrences.length }
      end

      # Every Face, whole: the panel's projection. Scripts page `list` instead. One walk for the whole
      # read: without the index this resolved every Surface Face's counterpart separately, which walked
      # the Model again for each one and made the read quadratic in Faces.
      def all(request)
        base = base_inventory(request)
        load_catalog = AssemblyAssignment.catalog_reader(request)
        load_settings = settings_reader(request)
        rows = base.fetch(:rows).map do |entry|
          record = entry.fetch(:record)
          row = entry.fetch(:row)
          hint_found = AssemblyAssignment.hint_findings(request, record, :load_catalog => load_catalog)
          assembly_state = AssemblyAssignment.state(request, record, :load_catalog => load_catalog)
          merged = row.merge("suggested" => Geometry.suggestion(entry.fetch(:suggestion), load_settings.call),
                             "assembly_state" => assembly_state,
                             "attached_zone_state" => AttachedZone.reference_state(request.engine, record),
                             "findings" => hint_found + entry.fetch(:pair_findings) +
                                           Schema.opaque_shading_findings(record))
          merged.merge("state" => row_state(merged))
        end
        { "faces" => rows, "units" => { "area_m2" => "m2" }, "zone_volumes" => base.fetch(:zone_volumes),
          "assembly_usage" => base.fetch(:assembly_usage) }
      end

      # Geometry consumers need the assigned ids, without resolving the records they name.
      def geometry(request)
        base = base_inventory(request)
        # Preserve the geometry query's refusal on corrupt classification settings.
        Settings.read(request.model) unless base.fetch(:rows).empty?
        rows = base.fetch(:rows).map do |entry|
          entry.fetch(:row).slice("reference", "area_m2", "values", "adjacency_state")
        end
        { "faces" => rows, "units" => { "area_m2" => "m2" }, "zone_volumes" => base.fetch(:zone_volumes),
          "assembly_usage" => base.fetch(:assembly_usage) }
      end

      def inventory_key(request)
        generation = request.snapshot_reads&.model_generation
        return unless generation && generation == request.session.panel_generations.model_generation
        return unless request.proposal.nil? && request.scope.kind == :active

        [generation, request.scope.cache_key]
      end

      def base_inventory(request)
        key = inventory_key(request)
        return build_base_inventory(request) unless key

        cache = request.session.feature_state(:zones_faces_base) { {} }
        return cache.fetch(:data) if cache[:key] == key

        data = DeepCopy.frozen(build_base_inventory(request))
        cache.replace(:key => key, :data => data)
        data
      end

      # The Zone overview can run before Faces on a cold build. Only reuse a complete inventory,
      # leaving a standalone Zone read independent of adjacency and other Face-only findings.
      def cached_zone_totals(request)
        key = inventory_key(request)
        return unless key

        cache = request.session.feature_state(:zones_faces_base) { {} }
        return unless cache[:key] == key

        cache[:zone_totals] ||= cache.fetch(:data).fetch(:rows).group_by do |entry|
          entry.fetch(:row).fetch("reference").fetch("zone_path")
        end.transform_values do |entries|
          areas = entries.map do |entry|
            row = entry.fetch(:row)
            [row.fetch("area_m2"), row.fetch("values").empty?]
          end
          Zones.sum_face_areas(areas)
        end
      end

      def build_base_inventory(request)
        index = Zones::Index.for(request)
        zones = index.zones
        entries = []
        volumes = zones.map do |zone|
          written = Zones::Occurrences.faces(zone, :index => index).filter_map do |face|
            request.snapshot_reads&.checkpoint
            measurements = index.face_measurements(face)
            entry = face_base_entry(request, face, :index => index, :measurements => measurements)
            entries << entry
            measurements.loops_m if written?(entry.fetch(:row))
          end
          { "zone_path" => zone.path, "volume_m3" => index.zone_volume_m3(zone, :written => written) }
        end
        generation = request.snapshot_reads&.model_generation
        if generation && generation == request.session.panel_generations.model_generation
          Selection.identities(request.session).remember(generation, zones,
                                                         entries.map { |entry| entry.fetch(:row).fetch("reference") })
        end
        { :rows => entries, :zone_volumes => volumes,
          :assembly_usage => AssemblyAssignment.usage(entries.map { |entry| entry.fetch(:row) }) }
      end

      def face_base_entry(request, occurrence, index:, measurements:)
        record = FACE_STORE.read(occurrence.entity)
        Schema.validate!(record) if record
        reference = occurrence.reference(record&.fetch("id", nil))
        row = {
          "reference" => reference, "zone_name" => occurrence.zone.record.fetch("name"),
          "area_m2" => measurements.area_m2, "values" => record ? Schema.values(record) : {},
          "user_data" => record ? DeepCopy.call(record.fetch("user_data", {})) : {},
          "extension_data" => record ? DeepCopy.call(record.fetch("extension_data", {})) : {},
          "extension_status" => record ? Records::Metadata.status_map(record, request.registry.catalog) : {},
          "adjacency_state" => Zones::Adjacency.state(index.scope, occurrence, record, :index => index)
        }
        { :row => row, :record => record, :suggestion => Geometry.suggestion_facts(occurrence, measurements),
          :pair_findings => AssemblyAssignment.pair_findings(request, record, index) }
      end

      # Whether the Faces section writes the Face of an `all` row, as its extraction decides (`ExportProjection`): it
      # has a boundary condition and, on a Surface, a current pair.
      def written?(row)
        boundary = row.dig("values", "boundary_condition")
        !boundary.nil? && (boundary != "Surface" || row["adjacency_state"] == "current")
      end

      # File-wide Assembly usage across every readable version, isolating inactive version corruption into
      # `incomplete_versions` rather than blocking the active Faces table or export preflight.
      def file_assembly_usage(request)
        scope = request.scope
        return { "assemblies" => geometry(request).fetch("assembly_usage") } if !scope.versioned? || scope.file?

        incomplete = []
        all_rows = Scope.all_version_scopes(request.model).flat_map do |version_scope|
          if version_scope.same_version?(scope)
            geometry(request).fetch("faces")
          else
            inactive_assembly_rows(version_scope, incomplete)
          end
        end
        result = { "assemblies" => AssemblyAssignment.usage(all_rows) }
        result["incomplete_versions"] = incomplete.uniq unless incomplete.empty?
        result
      end

      def inactive_assembly_rows(version_scope, incomplete)
        label = version_scope.version_name || version_scope.version_id || "unreadable"
        unless version_scope.readable?
          incomplete << label
          return []
        end

        index = Zones::Index.new(version_scope)
        Zones::Occurrences.zones(version_scope, :index => index).flat_map do |zone|
          inactive_zone_assembly_rows(zone, index, label, incomplete)
        end
      rescue CodedError
        incomplete << label
        []
      end

      def inactive_zone_assembly_rows(zone, index, label, incomplete)
        Zones::Occurrences.faces(zone, :index => index).filter_map do |face|
          face_usage_row(face)
        rescue CodedError
          incomplete << label
          nil
        end
      rescue CodedError
        incomplete << label
        []
      end

      def face_usage_row(face)
        record = FACE_STORE.read(face.entity)
        return nil unless record

        Schema.validate!(record)
        return nil unless record["assembly_id"]

        { "reference" => face.reference(record.fetch("id")),
          "area_m2" => Geometry.measure(face).area_m2,
          "values" => { "assembly_id" => record.fetch("assembly_id") } }
      end

      # The narrow host read: one row per path naming a Zone Face, by the pick rule, with the refusal a
      # write to it would meet from its path. It scans only the collections along each path, never the
      # whole Model, so a viewport tool may call it on a pointer move. A hosting
      # feature reads this instead of `all`, which computes suggestions, adjacency and Assembly state
      # for every Face. Zone state needs every Zone occurrence, so it stays with the Zone reads.
      def host_context(request, paths:)
        children = Zones::ChildLookup.new
        rows = paths.filter_map do |path|
          occurrence = Zones::Occurrences.occurrence_at(request.scope, path, :children => children)
          next unless occurrence

          record = FACE_STORE.read(occurrence.entity)
          Schema.validate!(record) if record
          { "path" => path, "reference" => occurrence.reference(record&.fetch("id", nil)),
            "values" => record ? Schema.values(record) : {},
            "write_refusal" => Zones::Occurrences.write_refusal(occurrence, :children => children) }
        end
        { "faces" => rows }
      end

      def projected_view(occurrence, fields)
        record = FACE_STORE.read(occurrence.entity)
        Schema.validate!(record) if record
        { "reference" => occurrence.reference(record&.fetch("id", nil)),
          "values" => record ? Schema.values(record).slice(*fields) : {} }
      end

      # The user_data and installed extension payloads of recorded Faces, guarded by the two maps as
      # last read, in one step (context/CONTRACTS.md, "Records and extension data"). A Face with no record
      # has no metadata to update and refuses as resolving it does.
      def update_metadata(request, proposal, updates:)
        catalog = request.registry.catalog
        rows = Records::Metadata.distinct_updates(updates).map do |update|
          reference = update.fetch("reference")
          before = FACE_STORE.read(Zones::Occurrences.resolve_face(request.model, reference, :mutable => true).entity)
          after = Records::Metadata.planned(request.engine, catalog, before, update, "Face")
          Schema.validate!(after)
          { "reference" => reference, "before" => before, "after" => after, "change" => "updated", "stamp" => nil }
        end
        changed = rows.reject { |row| row.fetch("before") == row.fetch("after") }
        unless changed.empty?
          paths = changed.map { |row| row.fetch("reference").fetch("zone_path") }
          scopes = Operations::EntityScope.for_members(paths)
          proposal.add_step(ClassifyStep.new(:updates => changed), :scopes => scopes)
        end
        { "updates" => rows.map do |row|
          { "reference" => row.fetch("reference"),
            "extension_status" => Records::Metadata.status_map(row.fetch("after"), catalog) }
        end }
      end

      # One gesture, one step, all or nothing. Targets are deduplicated by occurrence before anything
      # is resolved, so an over-limit gesture refuses without walking the Model once per Face.
      def classify(request, proposal, faces:, intent:, expected_values: {})
        plan_classification(request, proposal, faces, intent, expected_values)
      end

      def plan_classification(request, proposal, faces, intent, expected)
        validate_intent!(intent)
        references = deduplicate(faces)
        check_limit!(references.length)

        # One walk for the whole gesture. Nothing here changes the Model: the proposal is applied
        # afterwards, by steps that resolve against the live Model themselves.
        index = Zones::Index.new(request.scope)
        targets = references.map do |reference|
          occurrence = Zones::Occurrences.resolve_face(request.scope, reference, :mutable => true, :index => index)
          record = FACE_STORE.read(occurrence.entity)
          check_expected!(record, expected)
          [occurrence, record]
        end
        retirements = plan_retirements(request, targets, intent, :index => index)
        check_limit!((targets.map { |occurrence, _record| Zones::Occurrences.key(occurrence.reference) } +
                      retirements.keys).uniq.length)

        updates = classify_updates(request, targets, retirements, intent)
        updates.concat(retirement_only_updates(targets, retirements))
        named = if %w[set clear].include?(intent.dig("assembly_id", "mode"))
                  targets.select { |_occurrence, record| record }
                         .map { |occurrence, record| [occurrence.reference(record.fetch("id")), record] }
                else
                  []
                end
        AssemblyAssignment.mirror_pairs(request, updates, index, :named => named)
        check_limit!(updates.length)
        return { "face_ids" => [] } if updates.empty?

        paths = updates.map { |row| row.fetch("reference").fetch("zone_path") }
        scopes = Operations::EntityScope.for_members(paths)
        proposal.add_step(ClassifyStep.new(:updates => updates), :scopes => scopes)
        { "face_ids" => updates.reject { |update| update.fetch("change") == "retired" }
                               .map { |update| update.fetch("after").fetch("id") } }
      end

      # `skip_unwritable` is Make Zone's suggestion: a Face in a shared or locked child Group stays
      # unclassified, visible in validation, rather than refusing the Zone it is being made in.
      def auto_classify(request, proposal, zone:, skip_unwritable: false)
        # One walk for the whole batch, so the Zone it resolves is the Zone the index walked and the
        # Faces come back from that same walk.
        index = Zones::Index.new(request.scope)
        zone = Zones::Occurrences.resolve_zone(request.scope, zone, :mutable => true, :index => index)
        stamp = Zones::Schema.stamp(zone.record)
        # No gesture ceiling here: Auto-classify is a separate named batch over one Zone the user
        # already owns, not a pointer gesture whose target set the user cannot see.
        unrecorded = Zones::Occurrences.faces(zone, :index => index)
                                       .reject { |occurrence| FACE_STORE.read(occurrence.entity) }
        # Each target resolves for mutation now, so a Face in a shared or locked Group refuses here,
        # with its instruction, rather than failing when the step applies.
        unrecorded = unrecorded.select do |occurrence|
          Zones::Occurrences.resolve_face(request.scope, occurrence.reference, :mutable => true, :index => index)
          true
        rescue CodedError => error
          raise unless skip_unwritable && UNWRITABLE_CODES.include?(error.code)

          false
        end
        updates = unrecorded.map do |occurrence|
          suggested = Geometry.suggested_values(occurrence, :settings => Settings.read(request.model))
          record = new_record(request, occurrence).merge(suggested)
          { "reference" => occurrence.reference, "before" => nil, "after" => Schema.validate!(record),
            "stamp" => stamp, "change" => "created" }
        end
        unless updates.empty?
          scopes = [Operations::EntityScope.for_member(zone.path)]
          proposal.add_step(ClassifyStep.new(:updates => updates), :scopes => scopes)
        end
        { "classified" => updates.length,
          "kept" => Zones::Occurrences.faces(zone, :index => index).length - updates.length }
      end

      # The one geometry repair this feature owns. The record survives untouched; the changed normal
      # is what makes any Surface pair read stale on the next reconciliation.
      def reverse(request, proposal, face:)
        reference = face
        Zones::Occurrences.resolve_face(request.model, reference, :mutable => true)
        scope = Operations::EntityScope.for_member(reference.fetch("zone_path"))
        proposal.add_step(ReverseFaceStep.new(:reference => reference), :scopes => [scope])
        {}
      end

      # Clear classification: each Face's record removed, so it reads as never classified, in one step. It
      # refuses whole when any Face is one side of a Surface pair (retire the pair with Classify first), hosts
      # a glued cutting component such as a Window, or is still named by another record. The Zone stamp stays:
      # the Face is still the Zone's.
      def clear_classification(request, proposal, faces:)
        references = deduplicate(faces)
        check_limit!(references.length)
        index = Zones::Index.new(request.scope)
        updates = references.map do |reference|
          occurrence = Zones::Occurrences.resolve_face(request.scope, reference, :mutable => true, :index => index)
          record = FACE_STORE.read(occurrence.entity)
          check_clearable!(request, occurrence, record)
          { "reference" => reference, "before" => record }
        end
        paths = updates.map { |row| row.fetch("reference").fetch("zone_path") }
        scopes = Operations::EntityScope.for_members(paths)
        proposal.add_step(ClearClassificationStep.new(:updates => updates), :scopes => scopes)
        { "face_ids" => updates.map { |update| update.fetch("before").fetch("id") } }
      end

      def check_clearable!(request, occurrence, record)
        id = record.fetch("id")
        if record["boundary_condition"] == "Surface"
          raise CodedError.new("face.surface_paired", "Face #{id} is one side of a Surface pair. Set another " \
                                                      "boundary condition with Classify to retire the pair first.")
        end
        if occurrence.entity.get_glued_instances.any? { |instance| instance.definition.behavior.cuts_opening? }
          raise CodedError.new("face.aperture_host", "Face #{id} hosts a glued cutting component, such as a Window. " \
                                                     "Remove or rehost it first.")
        end
        request.engine.check_identity_removal!(REFERENCE_KIND, id)
      end

      # The Faces this delete rewrites, as they will stand, so the engine's reference check reads the
      # reassignment rather than the Faces it is about to replace.
      def reassignment_plan(updates)
        entries = updates.map do |update|
          reference = update.fetch("reference")
          Records::ReferenceEntry.new(:kind => REFERENCE_KIND,
                                      :key => reference.fetch("zone_path") + reference.fetch("entity_path"),
                                      :record => update.fetch("after"))
        end
        Records::ReferencePlan.new(:entries => entries)
      end

      # What the user can do about each kind of Face a reassigning write (the Attached zone delete,
      # Assembly assignment) cannot reach. A Face outside every Zone has no reason code of its own; one
      # inside a Zone carries the code its resolution refused.
      STRANDED_ROUTES = {
        "outside_zone" => "Restore its Zone, or remove it",
        "outside_envelope" => "clear what takes it out of its Zone's envelope",
        "target.shared_definition" => "open its shared Group with Edit Group and close it, or explode its component",
        "target.locked" => "unlock its Group or Zone"
      }.freeze

      # Why a Face record at a root path is in no Zone's Face inventory: `outside_envelope` for a Face inside a
      # Zone that has left its envelope, else `outside_zone`, read along the path (Occurrences.containment).
      def stranded_reason(model, path)
        reason = Zones::Occurrences.containment(model, path).reason
        reason == "outside_envelope" ? reason : "outside_zone"
      end

      # The first measured row reads settings after validating the record and measuring its area.
      def settings_reader(request)
        settings = nil
        -> { settings ||= Settings::DEFINITION.read_for(request) }
      end

      def face_view(request, occurrence, index:, load_catalog:, load_settings:,
                    measurements: Geometry.measure(occurrence))
        record = FACE_STORE.read(occurrence.entity)
        Schema.validate!(record) if record
        reference = occurrence.reference(record&.fetch("id", nil))
        zone_name = occurrence.zone.record.fetch("name")
        view = {
          "reference" => reference, "zone_name" => zone_name,
          "area_m2" => measurements.area_m2, "values" => record ? Schema.values(record) : {},
          "user_data" => record ? DeepCopy.call(record.fetch("user_data", {})) : {},
          "extension_data" => record ? DeepCopy.call(record.fetch("extension_data", {})) : {},
          "extension_status" => record ? Records::Metadata.status_map(record, request.registry.catalog) : {},
          "suggested" => Geometry.suggested_values(occurrence, :settings => load_settings.call,
                                                               :measurements => measurements),
          "attached_zone_state" => AttachedZone.reference_state(request.engine, record),
          "adjacency_state" => Zones::Adjacency.state(index.scope, occurrence, record, :index => index),
          "assembly_state" => AssemblyAssignment.state(request, record, :load_catalog => load_catalog),
          "findings" => AssemblyAssignment.findings(request, occurrence, record, index,
                                                    :load_catalog => load_catalog) +
                        Schema.opaque_shading_findings(record)
        }
        view.merge("state" => row_state(view))
      end

      # The three words every surface that shows a Face uses, the same ones a Colour-by legend row
      # carries: no record at all, a record that cannot be exported as it stands, or a complete one.
      # Derived here and never in a view, so no screen coins a fourth word. It judges the whole record,
      # so it can be stricter than a legend row (context/EXTENSIBILITY.md, "Colour-by modes").
      def row_state(view)
        values = view.fetch("values")
        return "unclassified" if values.empty?

        incomplete = values["face_type"].nil? || values["boundary_condition"].nil? ||
                     (view["attached_zone_state"] && view["attached_zone_state"] != "resolved") ||
                     (view["adjacency_state"] && view["adjacency_state"] != "current") ||
                     %w[dangling invalid].include?(view["assembly_state"])
        incomplete ? "incomplete" : "classified"
      end

      def deduplicate(references)
        references.uniq { |reference| Zones::Occurrences.key(reference) }
      end

      # The gesture ceiling. Public with check_expected!, new_record and reassignment_plan because
      # Assembly assignment (assembly_assignment.rb) applies the same rules to its own Face gesture.
      def check_limit!(count)
        limit = gesture_face_limit
        return if count <= limit

        raise CodedError.new("gesture.too_large",
                             "One gesture affects at most #{limit} Faces; this one affects #{count}.")
      end

      def retiring?(record, intent)
        boundary = intent["boundary_condition"]
        record && record["boundary_condition"] == "Surface" && boundary &&
          !(boundary.fetch("mode") == "keep" ||
            (boundary.fetch("mode") == "set" && boundary["value"] == "Surface"))
      end

      def plan_retirements(request, targets, intent, index:)
        retiring = targets.select { |_occurrence, record| retiring?(record, intent) }
        return {} if retiring.empty?

        Zones.retire_pairs(request, retiring, index)
      end

      def classify_updates(request, targets, retirements, intent)
        planned = targets.map do |occurrence, record|
          key = Zones::Occurrences.key(occurrence.reference)
          # A Face the gesture also retires is patched from its retired record, so it is written once.
          base = retirements.key?(key) ? retirements.fetch(key).after : record
          after = patched_record(request, occurrence, base, intent)
          [occurrence, record, after]
        end
        check_opaque_shading_eligibility!(planned, intent)
        planned.filter_map do |occurrence, record, after|
          next unless after

          stamp = Zones::Schema.stamp(occurrence.zone.record)
          next if record == after && Zones::STAMP_STORE.read(occurrence.entity) == stamp

          { "reference" => occurrence.reference(record&.fetch("id", nil)), "before" => record, "after" => after,
            "stamp" => stamp, "change" => record ? "updated" : "created" }
        end
      end

      # Setting `opaque_shading_factor` validates every target in the batch before any step is proposed,
      # reporting every ineligible Face together (bounded in `detail["faces"]` so large batches stay under
      # Agent Access reply budgets).
      MAX_INELIGIBLE_SHADING_DETAIL = 50

      def check_opaque_shading_eligibility!(planned, intent)
        return unless intent.dig("opaque_shading_factor", "mode") == "set"

        ineligible = planned.filter_map do |occurrence, record, after|
          next if after && Schema.opaque_shading_eligible?(after)

          ref = occurrence.reference(record&.fetch("id", nil))
          { :reference => ref, :label => ineligible_shading_label(ref, after) }
        end
        return if ineligible.empty?

        listed = ineligible.first(5).map { |entry| entry.fetch(:label) }.join(", ")
        extra = ineligible.length > 5 ? ", and #{ineligible.length - 5} more" : ""
        detail = { "faces" => ineligible.first(MAX_INELIGIBLE_SHADING_DETAIL).map { |entry| entry.fetch(:reference) },
                   "total_ineligible" => ineligible.length }
        detail["truncated"] = true if ineligible.length > MAX_INELIGIBLE_SHADING_DETAIL
        raise CodedError.new(
          "face.opaque_shading_ineligible",
          "Opaque shading reduction factor applies only to exterior (Outdoors) opaque Faces " \
          "(Wall, RoofCeiling, Floor). Invalid Face(s): #{listed}#{extra}.",
          detail
        )
      end

      def ineligible_shading_label(reference, record)
        id = reference["entity_id"] || "path #{reference.fetch('entity_path').inspect}"
        return "#{id} (unclassified)" unless record

        reasons = []
        type = record["face_type"]
        boundary = record["boundary_condition"]
        reasons << (type ? ColourModes::FACE_TYPE_LABELS.fetch(type, type) : "no Face type") unless
          OPAQUE_FACE_TYPES.include?(type)
        reasons << (boundary ? ColourModes::BOUNDARY_LABELS.fetch(boundary, boundary) : "no boundary") unless
          boundary == "Outdoors"
        "#{id} (#{reasons.join(', ')})"
      end

      # A counterpart dragged in by retirement that the gesture does not itself classify. It loses its
      # boundary condition and keeps everything else.
      def retirement_only_updates(targets, retirements)
        classified = targets.map { |occurrence, _record| Zones::Occurrences.key(occurrence.reference) }
        retirements.reject { |key, _update| classified.include?(key) }.map do |_key, update|
          { "reference" => update.reference, "before" => update.before, "after" => update.after, "stamp" => nil,
            "change" => "retired" }
        end
      end

      def new_record(request, occurrence)
        {
          "id" => Records::Identity.derived("fac", "model" => request.model.guid, "revision" => request.revision,
                                                   "zone_path" => occurrence.zone.path,
                                                   "entity_path" => occurrence.path),
          "schema_version" => 1, "user_data" => {}, "extension_data" => {}
        }
      end

      def patched_record(request, occurrence, before, intent)
        return nil if before.nil? && intent.values.none? { |operation| operation.fetch("mode") == "set" }

        record = before ? DeepCopy.call(before) : new_record(request, occurrence)
        intent.each do |field, operation|
          case operation.fetch("mode")
          when "keep" then next
          when "clear" then record.delete(field)
          when "set"
            value = operation.fetch("value")
            record[field] = field == "opaque_shading_factor" ? value.to_f : value
          end
        end
        # A Face whose Assembly the gesture sets or clears is the authored side of its Surface pair.
        record.delete("assembly_reversed") if %w[set clear].include?(intent.dig("assembly_id", "mode"))
        AssemblyAssignment.fill_hints(request, record, intent)
        # The reference belongs to the condition. Moving off AttachedZone drops it, so no Face keeps a
        # reference its own condition no longer explains; but a caller asking for the reference
        # without the condition is refused rather than having the value quietly discarded.
        unless record["boundary_condition"] == "AttachedZone"
          if intent.dig("attached_zone_id", "mode") == "set"
            raise CodedError.new("params.invalid",
                                 "Setting attached_zone_id needs the AttachedZone boundary condition.")
          end

          record.delete("attached_zone_id")
        end
        Schema.validate!(record)
      end

      def validate_intent!(intent)
        raise CodedError.new("params.invalid", "Classify needs at least one field intent.") if intent.empty?

        intent.each do |field, operation|
          mode = operation.fetch("mode")
          value = operation["value"]
          if mode == "set" && value.nil?
            raise CodedError.new("params.invalid", "Set intent for #{field} needs a value.")
          end
          if field == "face_type" && mode == "set" && !ASSIGNABLE_FACE_TYPES.include?(value)
            raise CodedError.new("params.invalid", "Classify sets Wall, RoofCeiling or Floor.")
          end

          if field == "boundary_condition" && mode == "set" && !ASSIGNABLE_BOUNDARIES.include?(value)
            raise CodedError.new("params.invalid",
                                 "Classify sets #{ASSIGNABLE_BOUNDARIES.join(', ')}; Surface is the solver's.")
          end

          next unless field == "opaque_shading_factor" && mode == "set"
          next if value.is_a?(Numeric) && value.finite? && value >= 0 && value <= 1

          raise CodedError.new("params.invalid",
                               "opaque_shading_factor must be a finite number from 0 to 1.")
        end
      end

      def check_expected!(before, expected)
        values = before ? Schema.values(before) : {}
        changed = expected.keys.reject { |key| values[key] == expected[key] }
        return if changed.empty?

        raise CodedError.new("target.changed", "The Face changed since it was read (#{changed.join(', ')}).")
      end
      private_class_method :projected_view
      private_class_method :settings_reader, :face_view, :patched_record, :validate_intent!, :deduplicate,
                           :retiring?, :plan_retirements, :classify_updates, :check_opaque_shading_eligibility!,
                           :ineligible_shading_label, :retirement_only_updates, :plan_classification, :check_clearable!
    end
  end
end
