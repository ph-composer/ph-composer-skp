# frozen_string_literal: true

module PhComposer
  module Zones
    module Options
      module_function

      # The Zone record field that names an option of `collection`.
      def zone_field(collection)
        collection == "building_segment" ? "building_segment_id" : "level_id"
      end

      def all(request)
        inventory = Inventory.rows(request.scope, &request.snapshot_reads&.method(:checkpoint))
        lists = KINDS.to_h do |collection, kind|
          usage = Usage.new(inventory, collection)
          rows = records(request.engine, kind.id).map do |record|
            request.engine.view(kind.id, record).slice("id", "schema_version", "values", "user_data", "extension_data")
                   .merge("usage" => usage[record.fetch("id")])
          end
          [collection == "level" ? "levels" : "building_segments", rows]
        end
        lists.merge("default_segment_id" => settings(request.engine)&.fetch("default_segment_id"),
                    "adoption" => Adoption.preview(request, inventory))
      end

      # A live Zone anywhere in the inventory hides its membership stamps, even if a stamp
      # still names a different option. Group once and count only the options the caller reads.
      class Usage
        def initialize(inventory, collection)
          @segment = collection == "building_segment"
          field = Options.zone_field(collection)
          @live_ids = Set.new
          @groups = inventory.group_by do |row|
            record = row.fetch(:record)
            @live_ids.add(record.fetch("id")) if row.fetch(:zone)
            record[field]
          end
        end

        def [](id)
          zones, stamps = @groups.fetch(id, []).partition { |row| row.fetch(:zone) }
          remembered = stamps.to_set { |row| row.fetch(:record).fetch("zone_id") }
          counts = { "live" => zones.length,
                     "recoverable" => remembered.count { |zone_id| !@live_ids.include?(zone_id) } }
          counts["levels"] = Options.level_count(zones.map { |row| row.fetch(:record) }) if @segment
          counts
        end
      end

      # How many different Levels the Zone `records` name; a Zone with no Level adds none.
      def level_count(records)
        records.map { |record| record["level_id"] }.compact.uniq.length
      end

      def choice_rows(engine, collection)
        records(engine, KINDS.fetch(collection).id).map { |row| row.slice("id", "name", "colour") }
      end

      def set_settings(request, proposal, default_id)
        request.engine.find(SEGMENT_KIND, default_id, :change_set => proposal.record_changes)
        before = settings(request.engine)
        if before
          request.engine.propose_update(SETTINGS_KIND, SETTINGS_ID, proposal,
                                        :values => { "default_segment_id" => default_id })
        else
          after = { "id" => SETTINGS_ID, "schema_version" => 1, "default_segment_id" => default_id,
                    "source_model_id" => Records::Identity.derived("zmo", "model" => request.model.guid) }
          refuse("validation.failed", "Invalid Zone option settings") unless SETTINGS.problems(after).empty?
          proposal.put(SETTINGS_KIND, :before => nil, :after => after)
        end
      end

      def ensure_default(request, proposal, check_adoption: true)
        current = settings(request.engine)
        return request.engine.find(SEGMENT_KIND, current.fetch("default_segment_id")) if current

        if check_adoption && Adoption.preview(request, Inventory.rows(request.scope)).fetch("required")
          refuse("zone.options_adoption_required", "Adopt existing Zone choices before making another Zone")
        end

        id = create_choice(request, proposal, "building_segment", Occurrences::DEFAULT_SEGMENT, "#1F7478")
        set_settings(request, proposal, id)
        request.engine.find(SEGMENT_KIND, id, :change_set => proposal.record_changes)
      end

      def create_choice(request, proposal, collection, name, colour, portable: nil)
        kind = KINDS.fetch(collection)
        values = { "name" => name.strip, "colour" => colour.upcase }
        if collection == "building_segment"
          values["export_identifier"] = portable&.fetch("export_identifier", nil) ||
                                        export_identifier("#{request.model.guid}:#{request.revision}:#{name}")
        end
        request.engine.propose_create(kind.id, proposal, :values => values,
                                                         :user_data => portable&.fetch("user_data", nil))
      end

      def copy_extensions(request, proposal, kind, portable, id, typed_mappings)
        payload = portable.fetch("extension_data", {})
        return if payload.empty?

        Records::Extension.check_copy_rules!(payload, request.registry.catalog, kind.label, portable.fetch("id"))
        remapped = DeepCopy.call(payload)
        remapped.each_value do |envelope|
          envelope.fetch("references", []).each do |reference|
            mapping = typed_mappings.fetch(reference.fetch("target_kind"), {})
            envelope["payload"] = Records::Extension.remap(envelope.fetch("payload"), [reference], mapping)
          end
        end
        projected = request.engine.projected(proposal.record_changes, :writable_kinds => [],
                                                                      :refusal_code => "validation.failed")
        validated = Records::Extension.copy_data(remapped, request.registry.catalog, kind.label,
                                                 portable.fetch("id"), {}, :engine => projected)
        after = proposal.find(kind.id, id).after.merge("extension_data" => validated)
        problems = kind.problems(after)
        refuse("validation.failed", problems.first) unless problems.empty?
        proposal.restage(kind.id, id, :after => after)
      end

      # Replaces one option collection as the dialog left it. The order is the commit order: guards on the
      # state the dialog read, the staged options, the replacement for each removed one, the default
      # Building Segment, the Zone rewrites, and last the deletions the rewrites leave unreferenced.
      # The Model keeps at least one Building Segment. A null `default_segment_id` while the current default
      # is removed moves the default to that Segment's destination, else to the first remaining Segment.
      def manage(request, proposal, collection:, options:, expected_options:, default_segment_id:,
                 expected_default_segment_id:, replacements:)
        inventory = Inventory.rows(request.scope)
        if Adoption.preview(request, inventory).fetch("required")
          refuse("zone.options_adoption_required", "Adopt copied choices before managing options")
        end
        before = choice_rows(request.engine, collection)
        unless before.sort_by { |row| row.fetch("id") } == expected_options.sort_by { |row| row.fetch("id") } &&
               settings(request.engine)&.fetch("default_segment_id") == expected_default_segment_id
          refuse("target.changed", "Zone options changed since the dialog opened")
        end
        kind = KINDS.fetch(collection)
        ids = options.map { |row| row.fetch("id") }
        refuse("params.invalid", "An option appears more than once") unless ids.uniq == ids
        if collection == "building_segment" && ids.empty?
          refuse("zone.option_last_segment", "Keep at least one Building Segment")
        end
        created = stage_options(request, proposal, collection, options)
        final_ids = ids.map { |id| created.fetch(id, id) }
        final = final_ids.map { |id| request.engine.find(kind.id, id, :change_set => proposal.record_changes) }
        validate_collection!(final, collection)
        removed = before.map { |row| row.fetch("id") } - final_ids
        refuse("params.invalid", "Replacement names an option that remains") unless (replacements.keys - removed).empty?
        mapping = replacement_mapping(inventory, collection, removed, replacements, created, final_ids)
        default_id = created.fetch(default_segment_id, default_segment_id)
        if default_id.nil? && collection == "building_segment" && removed.include?(expected_default_segment_id)
          default_id = mapping[expected_default_segment_id] || final_ids.first
        end
        stage_default_segment(request, proposal, collection, default_id, expected_default_segment_id, final_ids)
        discarded = removed_user_data(request.engine, kind, removed).merge(removed_extensions(request.engine, kind,
                                                                                              removed))
        reference_plan = rewrite(request, proposal, collection, mapping, inventory)
        removed.each do |id|
          request.engine.propose_delete(kind.id, id, proposal, :reference_plan => reference_plan)
        end
        { "created_ids" => created, "replacement_ids" => mapping }.merge(discarded)
      end

      # What removing options discards beyond user_data: each removed option that carried extension data, by
      # id with its namespaces sorted, in id order, the first Records::Metadata::REPORT_LIMIT of them, and how
      # many there are. Another feature's settings on a Building Segment live there, so they go with it in the
      # same step, and Undo brings them back.
      def removed_extensions(engine, kind, removed)
        rows = removed.sort.filter_map do |id|
          namespaces = engine.find(kind.id, id).fetch("extension_data", {}).keys.sort
          { "id" => id, "namespaces" => namespaces } unless namespaces.empty?
        end
        { "removed_extensions" => rows.first(Records::Metadata::REPORT_LIMIT),
          "removed_extensions_total" => rows.length }
      end

      # What removing options discards, for the result: each removed option whose map was not empty, by id
      # with the map's top-level keys, in id order, the first Records::Metadata::REPORT_LIMIT of them, and how
      # many there are. A survivor keeps its own map; maps are never combined (D-UD-5). Undo brings the
      # removed options back with their maps.
      def removed_user_data(engine, kind, removed)
        Records::Metadata.removed_user_data(kind, removed.sort.map { |id| engine.find(kind.id, id) })
      end

      # Each removed option id and the final option its users move to, or nil. A used option needs an
      # explicit entry in `replacements`; nil clears a Level or moves a Building Segment's Zones to No
      # Building Segment. An unused option maps to its replacement or nil.
      def replacement_mapping(inventory, collection, removed, replacements, created, final_ids)
        return {} if removed.empty?

        usage = Usage.new(inventory, collection)
        removed.to_h do |id|
          used = usage[id].values.any?(&:positive?)
          refuse("reference.in_use", "Choose a replacement for the used option") if used && !replacements.key?(id)

          target = created.fetch(replacements[id], replacements[id])
          if target && !final_ids.include?(target)
            refuse("reference.invalid", "Choose an option in the final collection")
          end
          [id, target]
        end
      end

      # The Model's default Building Segment must remain in the final collection; managing Levels leaves it.
      def stage_default_segment(request, proposal, collection, default_id, expected_default_id, final_ids)
        if collection == "building_segment"
          refuse("reference.invalid", "Choose the default Building Segment") unless final_ids.include?(default_id)
          set_settings(request, proposal, default_id) unless default_id == expected_default_id
        elsif default_id != expected_default_id
          refuse("params.invalid", "Level management cannot change the default Segment")
        end
      end

      def stage_options(request, proposal, collection, options)
        kind = KINDS.fetch(collection)
        created = {}
        options.each do |row|
          id = row.fetch("id")
          if id.start_with?("new:")
            # A single-option create may carry the new option's user_data, written with the record.
            portable = row.key?("user_data") ? { "user_data" => row.fetch("user_data") } : nil
            created[id] = create_choice(request, proposal, collection, row.fetch("name"), row.fetch("colour"),
                                        :portable => portable)
          else
            values = { "name" => row.fetch("name").strip, "colour" => row.fetch("colour").upcase }
            request.engine.propose_update(kind.id, id, proposal, :values => values)
          end
        end
        created
      end

      # The Level kind's metadata follow-up (RecordKind#metadata_follow_up): each Zone and member stamp keeps
      # a full copy of its Level as choice evidence, so a metadata write rebuilds that evidence from the staged
      # records in the same step. A copied Zone awaiting adoption names no option of this Model and is left as
      # it is; adoption builds its evidence later. An empty mapping moves no reference.
      def rewrite_evidence(request, proposal)
        adopted = Inventory.rows(request.scope).reject do |row|
          Adoption.needs_adoption?(request.engine, row.fetch(:record))
        end
        rewrite(request, proposal, "building_segment", {}, adopted)
      end

      def rewrite(request, proposal, collection, mapping, inventory = Inventory.rows(request.scope))
        field = zone_field(collection)
        writes = []
        entries = []
        inventory.each do |row|
          before = row.fetch(:record)

          after = DeepCopy.call(before)
          after[field] = mapping.fetch(before[field], before[field])
          after["choice_evidence"] = evidence(request.engine, after, proposal)
          next if after == before

          after = Schema.current(after)
          valid = row.fetch(:zone) ? Schema.problems(after).empty? : Schema.stamp?(after)
          refuse("validation.failed", "A Zone or membership stamp would not be valid after the change") unless valid

          add_rewrite(row, after, writes)
          record = row.fetch(:zone) ? after : after.merge("id" => after.fetch("zone_id"))
          entries << Records::ReferenceEntry.new(:kind => row.fetch(:zone) ? REFERENCE_KIND : STAMP_KIND,
                                                 :key => row.fetch(:path), :record => record)
        end
        add_writes(proposal, writes)
        Records::ReferencePlan.new(:entries => entries)
      end

      # Queues one record write as `[inventory row, record after]`. Shared storage can reach one
      # dictionary through several rows, so a second write to it must agree with the first.
      def add_rewrite(row, after, writes)
        refuse("target.locked", "A Zone or recoverable member is locked") if row.fetch(:locked)
        written = ->(candidate) { [candidate.fetch(:entity).object_id, candidate.fetch(:store).dictionary] }
        previous = writes.find { |candidate, _| written.call(candidate) == written.call(row) }
        if previous
          refuse("zone.options_conflict", "Shared storage has conflicting choice evidence") if previous.last != after
        else
          writes << [row, after]
        end
      end

      def add_writes(proposal, writes)
        return if writes.empty?

        paths = writes.map { |row, _| row.fetch(:path) }
        proposal.add_step(RewriteStep.new(writes), :scopes => Operations::EntityScope.for_members(paths))
      end

      # The id of the one option `value` names, by its id or its name. A value that is one option's id and
      # another's name is unclear, so it refuses as an unknown one does. A number is never a name.
      def existing_id(engine, collection, value)
        kind = KINDS.fetch(collection)
        wanted = value.is_a?(String) ? name_key(value) : nil
        matches = records(engine, kind.id).select do |row|
          row.fetch("id") == value || name_key(row.fetch("name")) == wanted
        end
        return matches.first.fetch("id") if matches.length == 1

        refuse("reference.invalid", "Choose one existing #{kind.label} by its id or its name")
      end
    end
  end
end
