# frozen_string_literal: true

module PhComposer
  module Zones
    # The Zone handlers the declarations register: reads, Make, Edit and the repairs. Each only reads
    # and proposes; the dispatcher owns the native operation.

    MakePlan = Struct.new(:step_options, :scopes, :result, keyword_init: true)

    module_function

    def reference_entries(model)
      Occurrences.zones(model).map do |zone|
        Records::ReferenceEntry.new(:kind => REFERENCE_KIND, :key => zone.path, :record => zone.record)
      end
    end

    # Which Zone occurrence holds each root-to-entity path, or why none does, and the refusal a write through
    # the path meets (Occurrences.containment). It walks only along each path, so a pointer move may ask.
    def containment(request, paths:)
      children = OccurrencePath::Lookup.new(request.model)
      { "paths" => paths.map do |path|
        found = Occurrences.containment(request.scope, path, :children => children)
        { "path" => path, "zone" => found.zone && containment_zone(request.engine, found.zone),
          "entity_path" => found.entity_path, "reason" => found.reason, "write_refusal" => found.write_refusal }
      end }
    end

    # A Zone's reference with its name and its Building-Segment and Level names, read as zones.all shows them.
    def containment_zone(engine, zone)
      record = zone.record
      names = Options.display(engine, record)
      zone.reference.merge("name" => record.fetch("name"), "building_segment" => names["building_segment"],
                           "level" => names["level"])
    end

    def repair_split_face(request, proposal, zone:, face_id:, zones:, retaining_entity_path: nil)
      plan = SplitIdentityRepair.plan(request, :zone => zone, :face_id => face_id, :zones => zones,
                                               :retaining_entity_path => retaining_entity_path)
      scopes = plan.fetch(:scope_paths).map { |path| Operations::EntityScope.new(path) }
      proposal.add_step(SplitIdentityRepair::Step.new(plan), :scopes => scopes)
      plan.fetch(:value)
    end

    def repair_identity(request, proposal, zone_path:)
      zone = Repair.occurrence_at(request.scope, zone_path)
      plan = Repair.identity_plan(request.scope, zone, request.revision, request.registry.catalog, request.engine)
      proposal.add_step(RepairIdentityStep.new(:reference => zone.reference, :plan => plan),
                        :scopes => [Operations::EntityScope.new(zone.path[0...-1])])
      { "zone_id" => plan.fetch(:record).fetch("id"), "retired_pairs" => retired_pairs(plan) }
    end

    # The explicit route out of a copied Zone: storage of its own, then a new identity, as one step.
    # The original keeps its id, Faces and pairs; the copy's Surface pairs are retired.
    def make_independent(request, proposal, zone_path:, copy_added: [])
      zone = Repair.occurrence_at(request.scope, zone_path)
      refusal = Repair.independence_refusal(request.scope, zone)
      raise refusal if refusal

      catalog = request.registry.catalog
      plan = Repair.identity_plan(request.scope, zone, request.revision, catalog, request.engine, :isolating => true)
      proposal.add_step(MakeIndependentStep.new(:reference => zone.reference, :plan => plan, :catalog => catalog),
                        :scopes => [Operations::EntityScope.new(zone.path[0...-1])])
      # Features owning records inside the occurrence add their steps after this one, so they apply
      # once storage is isolated. Zones names none of them (context/CONTRACTS.md, "Compound proposals").
      request.contribute_transition(TRANSITION, "zone_path" => zone.path, "old_zone_id" => zone.record.fetch("id"),
                                                "new_zone_id" => plan.fetch(:record).fetch("id"),
                                                "mapping" => plan.fetch(:mapping), "revision" => request.revision,
                                                "copy_added" => copy_added,
                                                "references" => plan.fetch(:reference_plan).entries.map do |entry|
                                                  { "kind" => entry.kind, "key" => entry.key, "record" => entry.record }
                                                end)
      { "zone_id" => plan.fetch(:record).fetch("id"), "retired_pairs" => retired_pairs(plan),
        "storage_isolated" => MakeIndependentStep.shared_storage?(zone.entity) }
    end

    # One plain Group a native copy added whole, given storage of its own (CopiedGroups). A Group with
    # nothing to isolate proposes nothing. Only the outermost shared Group can be isolated without
    # touching the original's contents.
    def isolate_copied_group(request, proposal, group_path:)
      path = Occurrences.integer_path(group_path)
      entities = Repair.path_entities(request.model, path)
      request.scope.check_building_entities!(entities, :mutable => true)
      group = entities.last
      raise CodedError.new("target.wrong_kind", "That is not a Group.") unless group.is_a?(Sketchup::Group)
      if entities[0...-1].any? { |entity| Occurrences.shared_storage?(entity) }
        raise CodedError.new("target.shared_definition", "A container above that Group shares its contents.")
      end
      raise CodedError.new("target.locked", "That Group or one above it is locked.") if entities.any?(&:locked?)
      return { "isolated" => false } unless Occurrences.shared_storage?(group)

      proposal.add_step(IsolateCopiedGroupStep.new(:path => path),
                        :scopes => [Operations::EntityScope.new(path[0...-1])])
      { "isolated" => true }
    end

    def plan_refusal(request, zone)
      Repair.identity_plan(request.scope, zone, request.revision, request.registry.catalog, request.engine,
                           :isolating => true)
      nil
    rescue CodedError => error
      error
    end

    def retired_pairs(plan)
      plan.fetch(:faces).count { |face| face.fetch(:before)&.fetch("boundary_condition", nil) == "Surface" }
    end

    def restore(request, proposal, parent_path:, zone_id:)
      record, offer = Repair.restore_plan(request.scope, parent_path, zone_id)
      if Options::Adoption.needs_adoption?(request.engine, record)
        Options.refuse("zone.options_adoption_required", "Adopt the recoverable choices before Restore")
      end
      parent_path = Occurrences.integer_path(parent_path)
      members = Occurrences.entities_at(request.model, parent_path)
      claim_refusal!(request.model, offer.fetch("entity_ids").map { |id| Occurrences.unique_entity(members, id) })
      step = MakeZoneStep.new(:parent_path => parent_path, :entity_ids => offer.fetch("entity_ids"),
                              :record => record, :regroup => true)
      proposal.add_step(step, :scopes => [Operations::EntityScope.new(parent_path)])
      proposal.add_finding(
        "code" => "zone.restore_is_limited", "severity" => "info",
        "message" => "Restore recovers the Zone id, Building-Segment and Level. " \
                     "#{offer.fetch('unrecoverable').join(', ')} went with the Group and are not recovered."
      )
      { "zone_id" => record.fetch("id"), "member_count" => offer.fetch("member_count"),
        "unrecoverable" => offer.fetch("unrecoverable") }
    end

    # One page of Zone occurrences in path order, filtered by id or path; `fields` projects each row to
    # its identity, state and the named values. The Make Zone target and the restorable Zones are
    # small and whole on every page.
    def list(request)
      params = request.params
      zones = Occurrences.zones(request.scope)
      duplicates = duplicate_ids(zones)
      counts = zones.map { |zone| zone.record.fetch("id") }.tally
      zones = zones.select { |zone| params["ids"].include?(zone.record.fetch("id")) } if params.key?("ids")
      zones = zones.select { |zone| params["paths"].include?(zone.path) } if params.key?("paths")
      zones = zones.sort_by(&:path)
      page, next_cursor = Pages.slice(request, "#{FEATURE_ID}.list", zones, :key => :path.to_proc)
      rows = page.map do |zone|
        row = zone_view(zone, duplicates.include?(zone.record.fetch("id")), request, counts)
        params.key?("fields") ? project_row(row, params["fields"]) : row
      end
      whole = overview(request.scope, rows).merge("make_zone" => make_target(request.model))
      if params["overview"] == "summary"
        target = whole.fetch("make_zone")
        whole = whole.reject { |key, _value| %w[make_zone restorable findings].include?(key) }
                     .merge("restorable_total" => whole.fetch("restorable").length,
                            "finding_total" => whole.fetch("findings").length,
                            "make_zone_entity_count" => target && target.fetch("entity_ids").length)
      end
      whole.merge("next_cursor" => next_cursor, "total" => zones.length)
    end

    RESTORABLE_LIST = "#{FEATURE_ID}.restorable.list"
    RESTORABLE_DETAIL = "#{FEATURE_ID}.restorable.detail"
    FINDINGS_LIST = "#{FEATURE_ID}.findings.list"
    OCCURRENCES_READ = "#{FEATURE_ID}.occurrences"
    INVENTORY_READ = "#{FEATURE_ID}.inventory"
    # What a restore offer row leaves out, which grows with the exploded Zone: restorable.detail reads them.
    OFFER_DETAIL = %w[entity_ids choice_record].freeze

    # One bounded page of the restore offers, by Zone id, without their member ids or choice record:
    # zones.restore needs only `parent_path` and `zone_id`. Labels are cut as every name in a row is.
    def restorable(request)
      offers = Repair.orphans(request.scope).sort_by { |offer| offer.fetch("zone_id") }
      rows = offers.map do |offer|
        offer.reject { |key, _value| OFFER_DETAIL.include?(key) }
             .merge(OccurrencePath.bounded_names(offer.slice("building_segment", "level")))
      end
      page, next_cursor = Pages.bounded(request, RESTORABLE_LIST, rows, :key => ->(row) { row.fetch("zone_id") })
      { "restorable" => page, "next_cursor" => next_cursor, "total" => rows.length }
    end

    # One part of one restore offer, exactly, in fragments (shell/fragments.rb).
    def restorable_detail(request)
      zone_id = request.params.fetch("zone_id")
      offer = Repair.orphans(request.scope).find { |row| row.fetch("zone_id") == zone_id }
      raise CodedError.new("target.not_found", "No exploded Zone #{zone_id} can be restored.") unless offer

      { "zone_id" => zone_id }
        .merge(Fragments.detail(request, RESTORABLE_DETAIL, offer, request.params.fetch("path"),
                                :parts => offer.keys - %w[zone_id]))
    end

    # One bounded page of the Zone findings list and all carry, in their order.
    def findings(request)
      found = Occurrences.component_findings(request.scope) + Occurrences.ownership_findings(request.scope)
      # A message quotes a Zone's name, which can be of any length; the row is cut so it never crowds the page.
      rows = found.each_with_index.map do |finding, index|
        [index, finding.merge("message" => finding.fetch("message")[0, RecordQueries::MAX_MESSAGE])]
      end
      page, next_cursor = Pages.bounded(request, FINDINGS_LIST, rows, :key => ->(row) { [row.first] })
      { "findings" => page.map(&:last), "next_cursor" => next_cursor, "total" => rows.length }
    end

    # Every Zone occurrence's identity, values and extension data, and nothing of its Faces: what another feature
    # needs to colour or assign Zones, which an unreadable Face record elsewhere does not refuse (`all` validates
    # each Face for its area totals).
    def occurrences(request)
      zones = Occurrences.zones(request.scope)
      duplicates = duplicate_ids(zones)
      rows = zones.map do |zone|
        ambiguous = duplicates.include?(zone.record.fetch("id"))
        Schema.view(zone.record).slice("id", "values", "extension_data")
              .merge("reference" => zone.reference, "state" => zone_state(zone, ambiguous))
      end
      { "zones" => rows }
    end

    # Keep the selection-sensitive Make Zone target in the public whole read.
    def all(request)
      request.query(INVENTORY_READ).merge("make_zone" => make_target(request.model))
    end

    # Every Zone occurrence, without native selection. Scripts page `list` instead.
    def inventory(request)
      zones = Occurrences.zones(request.scope)
      duplicates = duplicate_ids(zones)
      counts = zones.map { |zone| zone.record.fetch("id") }.tally
      rows = zones.map do |zone|
        request.snapshot_reads&.checkpoint
        zone_view(zone, duplicates.include?(zone.record.fetch("id")), request, counts)
      end
      request.snapshot_reads&.checkpoint
      overview(request.scope, rows).merge("building_segments" => segment_sums(rows))
    end

    # Each Building Segment's Face area over its Zone occurrences, keyed by Building Segment id, or "" for
    # Zones in no Building Segment.
    def segment_sums(rows)
      rows.group_by { |row| row.fetch("values").fetch("building_segment_id") }.map do |key, members|
        { "key" => key.to_s, "zone_count" => members.length,
          "face_area_m2" => members.sum(0.0) { |row| row.fetch("face_area_m2") },
          "unclassified_face_area_m2" => members.sum(0.0) { |row| row.fetch("unclassified_face_area_m2") } }
      end
    end

    def overview(scope_or_model, rows)
      { "zones" => rows, "restorable" => Repair.orphans(scope_or_model),
        "findings" => Occurrences.component_findings(scope_or_model) + Occurrences.ownership_findings(scope_or_model),
        "units" => { "ground_depth_mm" => "mm", "face_area_m2" => "m2", "unclassified_face_area_m2" => "m2" } }
    end

    def duplicate_ids(zones)
      zones.group_by { |zone| zone.record.fetch("id") }.select { |_id, rows| rows.length > 1 }.keys
    end

    def project_row(row, fields)
      row.slice("id", "reference", "state").merge("values" => row.fetch("values").slice(*fields))
    end

    # `name` defaults to the next free "Zone N".
    def make(request, proposal, parent_path:, entity_ids:, name: nil)
      parent_path = Occurrences.integer_path(parent_path)
      entity_ids = entity_ids.map { |id| Integer(id) }
      validate_make_target!(request.model, parent_path, entity_ids, :scope => request.scope)
      zone_id = Records::Identity.derived("zon", "model" => request.model.guid, "revision" => request.revision,
                                                 "parent_path" => parent_path, "entity_ids" => entity_ids.sort)
      if Occurrences.zones(request.scope).any? { |zone| zone.record.fetch("id") == zone_id }
        raise CodedError.new("target.ambiguous", "The proposed Zone identity is already present.")
      end

      name ||= default_name(request.scope)
      segment = Options.ensure_default(request, proposal, :check_adoption => request.scope.versioned?)
      record = Schema.validate!(
        "id" => zone_id, "schema_version" => ZONE_SCHEMA_VERSION, "name" => name,
        "building_segment_id" => segment.fetch("id"), "level_id" => nil,
        "ground_depth_mm" => 0.0, "user_data" => {}, "extension_data" => {},
        "choice_evidence" => Options.evidence(
          request.engine,
          { "building_segment_id" => segment.fetch("id"), "level_id" => nil },
          proposal
        )
      )
      plan_make_step(request, proposal, parent_path, entity_ids, record)
    end

    def plan_make_step(request, proposal, parent_path, entity_ids, record)
      version_plan = version_make_plan(request, parent_path, entity_ids, record.fetch("id"))
      step = MakeZoneStep.new(:parent_path => parent_path, :entity_ids => entity_ids,
                              :record => record, **version_plan.step_options)
      proposal.add_step(step, :scopes => version_plan.scopes)
      settings = Faces::Settings.read(request.model)
      if settings.fetch("suggest_on_make")
        suggestion = Faces::SuggestMadeZoneStep.new(:zone_id => record.fetch("id"),
                                                    :request => request, :settings => settings)
        proposal.add_step(suggestion, :scopes => version_plan.scopes)
      end
      version_plan.result
    end

    def version_make_plan(request, parent_path, entity_ids, zone_id)
      base_scope = Operations::EntityScope.new(parent_path)
      unless request.scope.versioned?
        version_id = Records::Identity.derived(BuildingVersions::ID_PREFIX,
                                               "model" => request.model.guid, "revision" => request.revision,
                                               "parent_path" => parent_path, "entity_ids" => entity_ids.sort)
        version_name = BuildingVersions::DEFAULT_FIRST_NAME
        first_record = BuildingVersions.build_record(:id => version_id, :name => version_name)
        return MakePlan.new(
          :step_options => { :first_version_record => first_record, :catalog => request.registry.catalog },
          :scopes => [base_scope, BuildingVersions::MutationScope.new(:catalog => request.registry.catalog)],
          :result => { "zone_id" => zone_id, "version_id" => version_id, "version_name" => version_name,
                       "created_version" => true, "adopted_into_version" => false }
        )
      end

      active = request.scope.entry
      adopting = Array(request.model.active_path).none? { |entity| entity.equal?(active.entity) }
      plan = adopting ? { :adopt_version => { :id => active.id, :path => active.path } } : {}
      scopes = if adopting
                 [base_scope, Operations::EntityScope.new(active.path), BuildingVersions::MutationScope.new]
               else
                 [base_scope]
               end
      MakePlan.new(
        :step_options => plan, :scopes => scopes,
        :result => { "zone_id" => zone_id, "version_id" => active.id, "version_name" => active.name,
                     "created_version" => false, "adopted_into_version" => adopting }
      )
    end

    def update(request, proposal, reference:, values:, expected_values:)
      occurrence = Occurrences.resolve_editable_zone(request.model, reference)
      before = occurrence.record
      if Options::Adoption.needs_adoption?(request.engine, before)
        Options.refuse("zone.options_adoption_required", "Adopt copied Zone choices before editing")
      end
      changed = expected_values.keys.reject { |key| before[key] == expected_values[key] }
      unless changed.empty?
        raise CodedError.new("target.changed", "The Zone changed since it was read (#{changed.join(', ')}).")
      end

      after = DeepCopy.call(before)
      values.each { |key, value| after[key] = DeepCopy.call(value) }
      # The first option a Zone names in a Model without option settings gives the Model its settings and
      # default Segment, so the Zone's evidence names this Model and needs no adoption.
      if Options.settings(request.engine, proposal).nil? && after.values_at("building_segment_id", "level_id").any?
        Options.ensure_default(request, proposal)
      end
      after["choice_evidence"] = Options.evidence(request.engine, after, proposal)
      return { "zone_id" => before.fetch("id") } if before == after

      after = Schema.validate!(Schema.current(after))

      scope = Operations::EntityScope.new(reference.fetch("zone_path")[0...-1])
      proposal.add_step(UpdateZoneStep.new(:reference => reference, :before => before, :after => after),
                        :scopes => [scope])
      { "zone_id" => after.fetch("id") }
    end

    # The user_data and installed extension payloads of explicit Zone occurrences, guarded by the two
    # maps as last read, in one step per Zone (context/CONTRACTS.md, "Records and extension data").
    def update_metadata(request, proposal, updates:)
      catalog = request.registry.catalog
      rows = Records::Metadata.distinct_updates(updates).map do |update|
        reference = update.fetch("reference")
        before = Occurrences.resolve_editable_zone(request.model, reference).record
        after = Records::Metadata.planned(request.engine, catalog, before, update, "Zone")
        Schema.validate!(after)
        [reference, before, after]
      end
      rows.each do |reference, before, after|
        next if before == after

        proposal.add_step(UpdateZoneStep.new(:reference => reference, :before => before, :after => after),
                          :scopes => [Operations::EntityScope.new(reference.fetch("zone_path")[0...-1])])
      end
      { "updates" => rows.map do |reference, _before, after|
        { "reference" => reference, "extension_status" => Records::Metadata.status_map(after, catalog) }
      end }
    end

    def zone_view(zone, ambiguous, request, counts)
      state = zone_state(zone, ambiguous)
      faces = Occurrences.faces(zone)
      Schema.view(zone.record).merge(face_totals(faces)).merge(
        "extension_status" => Records::Metadata.status_map(zone.record, request.registry.catalog),
        "display" => Options.display(request.engine, zone.record),
        "reference" => zone.reference,
        "state" => state,
        "face_count" => faces.length,
        "independence" => state == "found" ? nil : independence(request, zone, counts.fetch(zone.record.fetch("id")))
      )
    end

    # The occurrence's Face area, whole and unclassified, in square metres through each Face's own
    # transform: the panel shows and sorts these and never sums Faces itself. Unclassified is the Face
    # rows' rule, a Face with no recorded values; a stored record is validated as the Face read validates it.
    def face_totals(faces)
      areas = faces.map do |face|
        record = Faces::FACE_STORE.read(face.entity)
        Faces::Schema.validate!(record) if record
        [Faces::Geometry.area_m2(face), record.nil? || Faces::Schema.values(record).empty?]
      end
      { "face_area_m2" => areas.sum(0.0) { |area, _| area },
        "unclassified_face_area_m2" => areas.sum(0.0) { |area, unclassified| unclassified ? area : 0.0 } }
    end

    # Whether Make Zone independent can act on this occurrence and, when it cannot, why, in the words
    # the panel shows. Availability runs the same plan the action does, so a copy rule or a duplicated
    # Face id that would refuse is never offered. `retired_pairs` is what acting would cost.
    def independence(request, zone, id_count)
      refusal = Repair.independence_refusal(request.scope, zone, :id_count => id_count) || plan_refusal(request, zone)
      surface = Occurrences.faces(zone).count do |face|
        Faces::FACE_STORE.read(face.entity)&.fetch("boundary_condition", nil) == "Surface"
      end
      { "available" => refusal.nil?, "code" => refusal&.code, "reason" => refusal&.message,
        "retired_pairs" => surface }
    end

    # The native menu's read-only availability check. Submission reads the same target through
    # the public Zone query, which carries the revision required by the Make Zone action.
    def make_target(model)
      selected = model.selection.to_a
      parent_path = Occurrences.active_path(model)
      parent = Occurrences.entities_at(model, parent_path)
      return nil if selected.empty? || selected.any? { |entity| !parent.include?(entity) }
      return nil unless make_zone_shape?(selected)

      target = { "parent_path" => parent_path, "entity_ids" => selected.map(&:persistent_id) }
      validate_make_target!(model, target.fetch("parent_path"), target.fetch("entity_ids"))
      target
    rescue CodedError
      nil
    end

    def validate_make_target!(model, parent_path, entity_ids, scope: nil)
      unless Occurrences.active_path(model) == parent_path
        raise CodedError.new("target.edit_path_changed", "The active edit path changed before Make Zone.")
      end

      entities = Occurrences.entities_at(model, parent_path)
      selected = entity_ids.map { |id| Occurrences.unique_entity(entities, id) }
      refusal = make_refusal(model, Array(model.active_path), selected, :scope => scope)
      raise refusal if refusal
    end

    # The refusal Make Zone gives `selected` in the edit context `context`, the Groups from the root to their
    # parent, or nil when it would make the Zone. One rule for the action, which passes the open context, and
    # for `make_candidates`, which passes each candidate's own; `zones` lets a read over many candidates walk
    # the Model's Zones once.
    def make_refusal(model, context, selected, zones: nil, scope: nil)
      scope ||= Scope.active(model)
      unless make_zone_shape?(selected)
        return CodedError.new("target.wrong_kind", "Make Zone accepts one Group or loose Faces and Edges.")
      end

      version_refusal = version_make_refusal(model, scope, context)
      return version_refusal if version_refusal

      version_selection_refusal!(selected)
      claim_refusal!(model, selected, :context => context)
      if context.any? { |entity| ZONE_STORE.read(entity) }
        return CodedError.new("target.wrong_hierarchy", "A Zone cannot be made inside another Zone.")
      end

      selected_group_refusal(model, context.map(&:persistent_id), selected, zones)
    rescue CodedError => error
      error
    end

    def version_make_refusal(model, scope, context)
      unless scope.versioned?
        unless BuildingVersions.index(model).empty?
          return CodedError.new("record.unreadable",
                                "The file has Building Groups without a Building Versions state record.")
        end
        if context.any? { |entity| BuildingVersions.version_entity?(entity) }
          return CodedError.new("target.wrong_hierarchy",
                                "A Zone cannot be made inside an unindexed Building Group.")
        end

        return nil
      end

      scope.require_writable!
      marked = context.select { |entity| BuildingVersions.version_entity?(entity) }
      if marked.empty?
        if scope.entry.shared_above || Occurrences.shared_storage?(scope.entry.entity)
          return CodedError.new("target.shared_definition",
                                "Building Version \"#{scope.entry.name}\" shares its definition; make it unique " \
                                "before adding a Zone.")
        end

        return nil
      end

      scope.check_site_path!(context)
      nil
    end

    def version_selection_refusal!(selected)
      if selected.any? { |entity| BuildingVersions.version_entity?(entity) }
        raise CodedError.new("target.wrong_kind", "A Building Version Group cannot be made into a Zone.")
      end
      return unless BuildingVersions.contains_version_entity?(selected)

      raise CodedError.new("target.wrong_hierarchy",
                           "The selected Group holds a Building Version and cannot be made into a Zone.")
    end

    def selected_group_refusal(_model, _parent_path, selected, _zones)
      selected.each do |entity|
        if entity.is_a?(Sketchup::Group) && contains_zone_mark?(entity)
          return CodedError.new("target.wrong_hierarchy", "The selected Group is already or contains a Zone.")
        end

        locked = entity.respond_to?(:locked?) && entity.locked?
        return CodedError.new("target.locked", "The selected Group is locked.") if locked
      end
      nil
    end

    def contains_zone_mark?(root)
      queue = [root]
      until queue.empty?
        entity = queue.shift
        next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        next if BuildingVersions.version_entity?(entity)
        next if entity.is_a?(Sketchup::ComponentInstance) && entity.definition.behavior.cuts_opening?
        return true if entity.is_a?(Sketchup::Group) && ZONE_STORE.marks?(entity)

        contents = OccurrencePath.contents(entity)
        queue.concat(contents.to_a) if contents
      end
      false
    end

    # What Make Zone and Restore refuse in what they would group: an entity another feature claims, at any depth
    # inside it, or an open context it is in (Records::EntityStore.claimed_within?). A Zone hosts other features'
    # objects through their records, never by taking their Groups into its own (context/EXTENSIBILITY.md,
    # "Native menu items"). `context` is the Groups the selection sits in, the open ones unless a read names others.
    def claim_refusal!(model, selected, context: Array(model.active_path))
      if Records::EntityStore.claimed?(selected + context)
        raise CodedError.new("target.wrong_kind", "The selection already belongs to PH-Composer, so it cannot be " \
                                                  "made into a Zone.")
      end
      return unless Records::EntityStore.claimed_within?(selected)

      raise CodedError.new("target.wrong_hierarchy", "The selected Group holds geometry another PH-Composer " \
                                                     "feature owns, so it cannot be made into a Zone. Nothing was " \
                                                     "written.")
    end

    # Make Zone takes one Group, or loose Faces and Edges.
    def make_zone_shape?(selected)
      (selected.length == 1 && selected.first.is_a?(Sketchup::Group)) ||
        selected.all? { |entity| entity.is_a?(Sketchup::Face) || entity.is_a?(Sketchup::Edge) }
    end

    def default_name(scope_or_model)
      Records::Names.numbered("Zone", Occurrences.zones(scope_or_model).map { |zone| zone.record.fetch("name") },
                              :compare => :itself.to_proc)
    end

    # A copied Zone is ambiguous and shared at once, and shared storage is reported first: it is the
    # condition that blocks every repair, and it names what the user has to do. Reporting only the
    # ambiguity would point at identity repair, which is the one thing not available here.
    def zone_state(zone, ambiguous)
      return "shared_definition" if zone.shared_definition
      return "ambiguous" if ambiguous
      return "wrong_hierarchy" if zone.nested

      "found"
    end
    private_class_method :zone_view, :validate_make_target!, :make_zone_shape?, :zone_state, :overview, :segment_sums,
                         :duplicate_ids, :project_row, :independence, :retired_pairs, :plan_refusal,
                         :plan_make_step, :version_make_plan, :version_make_refusal, :version_selection_refusal!,
                         :selected_group_refusal, :contains_zone_mark?
  end
end
