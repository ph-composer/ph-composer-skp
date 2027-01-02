# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Query and mutation planning handlers for Building Versions. Reads never mutate; mutations propose
    # one atomic step (plus emitted path transitions where relevant) for Dispatch to commit.
    module Operations
      module_function

      def reference_entries(scope)
        candidates = if scope.file?
                       BuildingVersions.index(scope.model)
                     elsif scope.versioned? && scope.entry
                       [scope.entry]
                     else
                       []
                     end
        candidates.filter_map { |entry| reference_entry_for(entry) }
      end

      def list(request)
        model = request.model
        model_state = BuildingVersions.state(model)
        entries = BuildingVersions.ordered_entries(model)
        active_id = model_state&.fetch("active_id", nil)
        names_by_id = entries.each_with_object({}) do |entry, map|
          map[entry.id] = entry.name if entry.id
        end
        rows = entries.map do |entry|
          copied_from = entry.copied_from_id
          {
            "id" => entry.id,
            "name" => entry.name,
            "state" => entry.state,
            "active" => !entry.id.nil? && entry.id == active_id,
            "existing" => entry.existing? == true,
            "locked" => entry.locked_flag? == true,
            "copied_from_id" => copied_from,
            "copied_from_name" => copied_from ? names_by_id[copied_from] : nil,
            "path" => entry.path,
            "hidden" => entry.hidden == true
          }
        end
        {
          "versioned" => !model_state.nil?,
          "active_id" => active_id,
          "visibility_agrees" => BuildingVersions.visibility_agrees?(model),
          "outside_count" => BuildingVersions.outside_count(model),
          "lost" => LossWatch.state(Sessions.for(model)).lost_info(model),
          "versions" => rows
        }
      end

      # A site-only object moved into a Building Group would otherwise acquire a duplicate record id.
      def check_copy_contents!(root, model)
        pending = [[root, ExcludedTags.protected_container?(root)]]
        seen = {}
        until pending.empty?
          entity, inside_record = pending.pop
          if Records::EntityStore.skips_walk?(entity)
            raise CodedError.new("validation.failed", "Move site-only drawings out of the Building Group first.")
          end
          next if !inside_record && ExcludedTags.skip?(model, entity)

          key = [entity.definition, inside_record]
          next if seen[key]

          seen[key] = true
          child_inside = inside_record || ExcludedTags.protected_container?(entity)
          entity.definition.entities.each do |child|
            pending << [child, child_inside] if Records::RecordFree.container?(child)
          end
        end
      end

      def duplicate(request, proposal, name:, source_id: nil)
        model = request.model
        entries = BuildingVersions.ordered_entries(model)
        target_id = source_id || BuildingVersions.state(model)&.fetch("active_id", nil)
        source = find_editable_entry!(entries, target_id)
        EditContext.shown!(model) if Steps.will_close_for_duplicate?(model)
        trimmed = checked_unique_name!(entries, name)
        check_copy_contents!(source.entity, model)

        source_engine = Records::Engine.new(Scope.for_entry(model, source), request.registry.catalog)
        existing_ids = entries.filter_map(&:id)
        new_id = Records::Identity.fresh(ID_PREFIX, existing_ids, request.engine.identity)
        copy_record_base = BuildingVersions.build_record(
          :id => new_id, :name => trimmed, :existing => false, :locked => false, :copied_from_id => source.id,
          :user_data => source.record["user_data"] || {}, :extension_data => {}
        )
        copy_plan = Records::ReferencePlan.new(
          :entries => [Records::ReferenceEntry.new(:kind => REFERENCE_KIND, :key => source.path,
                                                   :record => copy_record_base)]
        )
        extension_data = Records::Extension.copy_data(
          source.record["extension_data"] || {}, request.registry.catalog, "Building Version", source.id,
          { source.id => new_id },
          :engine => source_engine, :reference_plan => copy_plan, :mapping_kind => REFERENCE_KIND
        )
        check_nested_version_references!(source_engine, source)
        copy_record = BuildingVersions.build_record(
          :id => new_id, :name => trimmed, :existing => false, :locked => false, :copied_from_id => source.id,
          :user_data => source.record["user_data"] || {}, :extension_data => extension_data
        )
        current_order = current_order(model, entries)
        next_order = current_order + [new_id]

        step = DuplicateStep.new(:source_id => source.id, :source_path => source.path,
                                 :copy_record => copy_record, :order => next_order, :slot_key => new_id)
        scopes = [MutationScope.new(:parent_paths => [source.path[0...-1]])]
        proposal.add_step(step, :scopes => scopes)
        request.contribute_transition(
          TRANSITION_PATHS_CHANGED,
          "slot_key" => new_id, "version_id" => new_id, "source_id" => source.id, "reason" => "duplicate"
        )
        { "id" => new_id, "name" => trimmed, "copied_from_id" => source.id }
      end

      def switch(request, proposal, version_id:, loose_action: nil)
        model = request.model
        entries = BuildingVersions.ordered_entries(model)
        target = find_editable_entry!(entries, version_id)
        model_state = BuildingVersions.state(model)
        prune_ids = missing_order_ids(model_state, entries)
        erase_parent_path, erase_child_ids = resolve_loose_delete(model, loose_action)
        if Steps.will_close_for_switch?(model, target.entity,
                                        :locking => target.locked_flag? == true,
                                        :erase_parent_path => erase_parent_path,
                                        :erase_child_ids => erase_child_ids)
          EditContext.shown!(model)
        end
        step = SwitchStep.new(:target_id => target.id, :target_path => target.path, :prune_ids => prune_ids,
                              :erase_parent_path => erase_parent_path, :erase_child_ids => erase_child_ids)
        parent_paths = erase_parent_path ? [erase_parent_path] : []
        proposal.add_step(step, :scopes => [MutationScope.new(:parent_paths => parent_paths)])
        { "active_id" => target.id, "locked" => target.locked_flag? == true,
          "erased_loose_count" => erase_child_ids.length }
      end

      def delete(request, proposal, version_id:)
        model = request.model
        entries = BuildingVersions.ordered_entries(model)
        target = find_editable_entry!(entries, version_id)
        if target.locked_flag?
          raise CodedError.new("target.locked",
                               "Building Version \"#{target.name}\" is locked. Unlock it in Manage versions before " \
                               "deleting it.")
        end
        group_entries = entries.select(&:group?)
        id_counts = entries.filter_map(&:id).tally
        unique_group_ids = group_entries.filter_map(&:id).select { |id| id_counts[id] == 1 } - [target.id]
        if unique_group_ids.empty?
          raise CodedError.new(Codes::LAST_VERSION, "Cannot delete the last Building Version.")
        end

        order = current_order(model, entries)
        position = order.index(target.id)
        next_order = order - [target.id]
        current_active = BuildingVersions.state(model)&.fetch("active_id", nil)
        changing_active = current_active == target.id
        next_active = changing_active ? next_group_id(next_order, unique_group_ids, position) : current_active
        if changing_active && next_active.nil?
          raise CodedError.new(Codes::LAST_VERSION, "Cannot delete the last Building Version.")
        end

        if Steps.will_close_for_delete?(model, target.entity, :changing_active => changing_active)
          EditContext.shown!(model)
        end
        step = DeleteStep.new(:target_id => target.id, :target_path => target.path,
                              :next_active_id => next_active, :next_order => next_order,
                              :changing_active => changing_active)
        scopes = [MutationScope.new(:parent_paths => [target.path[0...-1]])]
        proposal.add_step(step, :scopes => scopes)
        { "deleted_id" => target.id, "active_id" => next_active }
      end

      def rename(request, proposal, version_id:, name:)
        entries = BuildingVersions.ordered_entries(request.model)
        entry = find_editable_entry!(entries, version_id)
        trimmed = checked_unique_name!(entries, name, :excluding_id => entry.id)
        return { "id" => entry.id, "name" => entry.name } if entry.name == trimmed

        after = DeepCopy.call(entry.record).merge("name" => trimmed)
        BuildingVersions.validate_record!(after)
        step = RenameStep.new(:version_id => entry.id, :version_path => entry.path,
                              :before => entry.record, :after => after)
        scopes = [MutationScope.new]
        proposal.add_step(step, :scopes => scopes)
        { "id" => entry.id, "name" => trimmed }
      end

      def reorder(request, proposal, order:)
        model = request.model
        model_state = BuildingVersions.state(model)
        raise CodedError.new("target.not_found", "No Building Versions exist yet.") unless model_state

        expected = model_state.fetch("order")
        if order.uniq.length != order.length || order.sort != expected.sort
          raise CodedError.new("params.invalid", "Order must name every Building Version once.")
        end
        return { "order" => order } if order == expected

        step = ReorderStep.new(:expected_order => expected, :order => order)
        proposal.add_step(step, :scopes => [MutationScope.new])
        { "order" => order }
      end

      def set_existing(request, proposal, version_id:, existing:)
        entries = BuildingVersions.ordered_entries(request.model)
        target = find_editable_entry!(entries, version_id)
        if existing && (readonly_existing = entries.find do |entry|
                          !entry.group? && entry.existing? == true && entry.id != target.id
                        end)
          label = readonly_existing.name ? "\"#{readonly_existing.name}\"" : readonly_existing.id
          raise CodedError.new("target.wrong_kind",
                               "Building Version #{label} is Existing and read-only, so its Existing mark cannot " \
                               "be cleared.")
        end
        updates = existing_updates(entries, target, existing)
        unless updates.empty?
          proposal.add_step(SetExistingStep.new(:updates => updates, :target_id => target.id),
                            :scopes => [MutationScope.new])
        end
        { "id" => target.id, "existing" => existing }
      end

      def set_locked(request, proposal, version_id:, locked:)
        model = request.model
        entries = BuildingVersions.ordered_entries(model)
        target = find_editable_entry!(entries, version_id)
        if (target.locked_flag? == true) == locked
          return { "id" => target.id, "locked" => locked }
        end

        EditContext.shown!(model) if Steps.will_close_for_lock?(model, target.entity, :locking => locked)
        after = DeepCopy.call(target.record).merge("locked" => locked)
        BuildingVersions.validate_record!(after)
        step = SetLockedStep.new(:version_id => target.id, :version_path => target.path,
                                 :before => target.record, :after => after)
        scopes = [MutationScope.new]
        proposal.add_step(step, :scopes => scopes)
        { "id" => target.id, "locked" => locked }
      end

      def adopt_outside(request, proposal, name: nil)
        scope = request.scope
        return adopt_outside_into_first(request, proposal, name) unless scope.versioned?

        scope.require_writable!
        active = BuildingVersions.find_writable_entry!(request.model, scope.entry.id, scope.entry.path)
        entries = BuildingVersions.outside_entries(request.model)
        if entries.empty?
          return { "version_id" => active.id, "version_name" => active.name,
                   "created_version" => false, "adopted_count" => 0 }
        end
        BuildingVersions.check_outside_entries!(entries)

        EditContext.shown!(request.model) unless EditContext.current(request.model).empty?
        slot_key = "building_versions.adopt_outside.#{active.id}"
        step = AdoptOutsideStep.new(:outside_paths => entries.map(&:path), :slot_key => slot_key,
                                    :target_id => active.id, :target_path => active.path)
        source_parents = entries.map { |entry| entry.path[0...-1] }
        scopes = [MutationScope.new(:parent_paths => [[], active.path, *source_parents])]
        proposal.add_step(step, :scopes => scopes)
        request.contribute_transition(TRANSITION_PATHS_CHANGED, "reason" => "adopt_outside", "slot_key" => slot_key)
        { "version_id" => active.id, "version_name" => active.name,
          "created_version" => false, "adopted_count" => entries.length }
      end

      def adopt_outside_into_first(request, proposal, name)
        unless BuildingVersions.index(request.model).empty?
          raise CodedError.new("record.unreadable", "The file has Building Groups without a Building Versions state.")
        end

        entries = BuildingVersions.outside_entries(request.model)
        if entries.empty?
          raise CodedError.new("target.not_found",
                               "There are no Zones or building groups at root to group into a Building Version.")
        end
        BuildingVersions.check_outside_entries!(entries)

        EditContext.shown!(request.model) unless EditContext.current(request.model).empty?
        version_name = name.nil? ? DEFAULT_FIRST_NAME : checked_unique_name!([], name)
        version_id = Records::Identity.derived(
          ID_PREFIX, "model" => request.model.guid, "revision" => request.revision,
                     "operation" => "adopt_outside", "paths" => entries.map(&:path)
        )
        create_record = BuildingVersions.build_record(:id => version_id, :name => version_name)
        slot_key = "building_versions.adopt_outside.#{version_id}"
        catalog = request.registry.catalog
        step = AdoptOutsideStep.new(:outside_paths => entries.map(&:path), :slot_key => slot_key,
                                    :create_record => create_record, :catalog => catalog)
        source_parents = entries.map { |entry| entry.path[0...-1] }
        proposal.add_step(step, :scopes => [MutationScope.new(:catalog => catalog,
                                                              :parent_paths => [[], *source_parents])])
        request.contribute_transition(TRANSITION_PATHS_CHANGED, "reason" => "adopt_outside", "slot_key" => slot_key)
        { "version_id" => version_id, "version_name" => version_name,
          "created_version" => true, "adopted_count" => entries.length }
      end
      private_class_method :adopt_outside_into_first

      def rebuild(request, proposal)
        model = request.model
        loss = LossWatch.state(Sessions.for(model)).lost_record(model)
        unless loss && loss.cause == "exploded"
          raise CodedError.new(Codes::NOT_REBUILDABLE, "No exploded active Building Version can be rebuilt.")
        end

        children = LossWatch.state(Sessions.for(model)).live_children(model, loss.snapshot)
        if children.empty?
          raise CodedError.new(Codes::NOT_REBUILDABLE, "No released geometry remains from the exploded version.")
        end

        parent_path = loss.snapshot.parent_path
        check_loose_container!(model, parent_path, children)
        EditContext.shown!(model) unless EditContext.current(model).empty?

        child_ids = children.map(&:persistent_id)
        slot_key = "building_versions.rebuild.#{loss.id}"
        step = RebuildStep.new(:version_id => loss.id, :name => loss.snapshot.name,
                               :parent_path => parent_path, :child_ids => child_ids,
                               :dictionaries => loss.snapshot.dictionaries, :slot_key => slot_key)
        scopes = [MutationScope.new(:parent_paths => [parent_path])]
        proposal.add_step(step, :scopes => scopes)
        request.contribute_transition(
          TRANSITION_PATHS_CHANGED,
          "reason" => "rebuild", "slot_key" => slot_key, "parent_path" => parent_path, "child_ids" => child_ids
        )
        { "id" => loss.id, "name" => loss.snapshot.name, "regrouped_count" => child_ids.length }
      end

      def discard_lost(request, proposal, loose_action: "keep")
        model = request.model
        model_state = BuildingVersions.state(model)
        active_id = model_state&.fetch("active_id", nil)
        entries = BuildingVersions.index(model)
        if active_id.nil? || entries.any? { |entry| entry.id == active_id }
          raise CodedError.new("target.not_found", "No Building Version is currently lost.")
        end
        unless entries.empty?
          raise CodedError.new("target.wrong_kind", "Other Building Versions exist; switch to one of them instead.")
        end

        erase_parent_path, erase_child_ids = resolve_loose_delete(model, loose_action)
        EditContext.shown!(model) unless EditContext.current(model).empty?
        step = DiscardLostStep.new(:lost_id => active_id, :erase_parent_path => erase_parent_path,
                                   :erase_child_ids => erase_child_ids)
        parent_paths = erase_parent_path ? [erase_parent_path] : []
        proposal.add_step(step, :scopes => [MutationScope.new(:parent_paths => parent_paths)])
        { "discarded_id" => active_id, "erased_loose_count" => erase_child_ids.length }
      end

      def finish_native_copy(request, proposal, copy_path:, source_id:, source_path: nil)
        model = request.model
        model_state = BuildingVersions.state(model)
        raise CodedError.new("target.not_found", "This Model has no active Building Versions state.") unless model_state

        entries = BuildingVersions.ordered_entries(model)
        copy_entry = find_native_copy_entry!(entries, copy_path, source_id)
        if EditContext.current(model).any? { |entity| entity.equal?(copy_entry.entity) }
          raise CodedError.new("target.changed", "Close the copied Building Group before finishing it as a version.")
        end

        source = find_native_source_entry!(entries, source_id, copy_entry.path, :source_path => source_path)
        copy_name = next_copy_name(entries, source.name)
        source_engine = Records::Engine.new(Scope.for_entry(model, source), request.registry.catalog)
        new_id = Records::Identity.fresh(ID_PREFIX, entries.filter_map(&:id), request.engine.identity)
        copy_record = copied_record_for(source, source_engine, request.registry.catalog, new_id, copy_name)
        next_order = current_order(model, entries) + [new_id]

        step = FinishNativeCopyStep.new(
          :source_id => source.id, :source_path => source.path, :copy_path => copy_entry.path,
          :copy_record => copy_record, :active_id => model_state.fetch("active_id"),
          :order => next_order, :slot_key => new_id
        )
        scopes = [MutationScope.new(:parent_paths => [copy_entry.path[0...-1]], :dictionary_paths => [copy_entry.path]),
                  PhComposer::Operations::EntityScope.new(copy_entry.path)]
        proposal.add_step(step, :scopes => scopes)
        request.contribute_transition(
          TRANSITION_PATHS_CHANGED,
          "slot_key" => new_id, "version_id" => new_id, "source_id" => source.id,
          "source_path" => source.path, "reason" => "native_copy"
        )
        { "id" => new_id, "name" => copy_name, "copied_from_id" => source.id }
      end

      def find_editable_entry!(entries, version_id)
        raise CodedError.new("target.not_found", "No Building Version is active.") unless version_id

        matches = entries.select { |entry| entry.id == version_id }
        if matches.empty?
          raise CodedError.new("target.not_found", "There is no Building Version with id #{version_id}.")
        end
        if matches.length > 1
          raise CodedError.new("target.ambiguous", "Building Version #{version_id} occurs more than once.")
        end

        entry = matches.first
        return entry if entry.group?

        if entry.component?
          raise CodedError.new("target.wrong_kind",
                               "Building Version \"#{entry.name}\" is a component and is read-only.")
        end

        raise CodedError.new("record.unreadable", "Building Version #{version_id} cannot be read.")
      end
      private_class_method :find_editable_entry!

      def checked_unique_name!(entries, name, excluding_id: nil)
        trimmed = name.to_s.strip
        raise CodedError.new("validation.failed", "Building Version name cannot be blank.") if trimmed.empty?

        downcased = trimmed.downcase
        conflict = entries.any? do |entry|
          entry.id != excluding_id && entry.name && entry.name.strip.downcase == downcased
        end
        raise CodedError.new(Codes::DUPLICATE_NAME, "Another Building Version already has that name.") if conflict

        trimmed
      end
      private_class_method :checked_unique_name!

      def current_order(model, entries)
        BuildingVersions.state(model)&.fetch("order", nil) || entries.filter_map(&:id)
      end
      private_class_method :current_order

      def existing_updates(entries, target, existing)
        entries.filter_map do |entry|
          next unless entry.group?

          desired = entry.id == target.id ? existing : (existing ? false : entry.existing? == true)
          next if (entry.existing? == true) == desired

          after = DeepCopy.call(entry.record).merge("existing" => desired)
          BuildingVersions.validate_record!(after)
          { "id" => entry.id, "path" => entry.path, "before" => entry.record, "after" => after }
        end
      end
      private_class_method :existing_updates

      def reference_entry_for(entry)
        if entry.record
          return Records::ReferenceEntry.new(
            :kind => REFERENCE_KIND, :key => entry.path, :record => entry.record,
            :version_id => entry.id || string_or_nil(entry.record["id"]),
            :version_name => entry.name || string_or_nil(entry.record["name"])
          )
        end

        raw = begin
          BuildingVersions::VERSION_STORE.read(entry.entity)
        rescue CodedError
          nil
        end
        unless raw.is_a?(Hash)
          return Records::ReferenceEntry.new(
            :kind => REFERENCE_KIND, :key => entry.path, :record => {}, :opaque => true
          )
        end

        Records::ReferenceEntry.new(
          :kind => REFERENCE_KIND, :key => entry.path, :record => raw,
          :version_id => entry.id || string_or_nil(raw["id"]),
          :version_name => entry.name || string_or_nil(raw["name"])
        )
      end
      private_class_method :reference_entry_for

      def string_or_nil(value)
        value.is_a?(String) && !value.empty? ? value : nil
      end
      private_class_method :string_or_nil

      def check_nested_version_references!(source_engine, source)
        incoming = source_engine.version_incoming_references(
          REFERENCE_KIND, source.id, :removing => true, :exclude => [[REFERENCE_KIND, source.path]]
        )
        return if incoming.empty?

        referrer = incoming.first
        raise CodedError.new(
          "copy.rule_missing",
          "#{referrer.kind} #{referrer.record['id'] || referrer.key.inspect} references Building Version " \
          "#{source.id}, which Duplicate cannot remap onto the copy. Remove or update that extension reference first."
        )
      end
      private_class_method :check_nested_version_references!

      def next_group_id(next_order, group_ids, position)
        after = position ? next_order.drop(position) : []
        (after.find { |id| group_ids.include?(id) }) ||
          next_order.reverse.find { |id| group_ids.include?(id) } ||
          group_ids.first
      end
      private_class_method :next_group_id

      def missing_order_ids(model_state, entries)
        return [] unless model_state

        live_ids = entries.filter_map(&:id)
        model_state.fetch("order", []).reject { |id| live_ids.include?(id) }
      end
      private_class_method :missing_order_ids

      def resolve_loose_delete(model, loose_action)
        return [nil, []] unless loose_action == "delete"

        loss = LossWatch.state(Sessions.for(model)).lost_record(model)
        return [nil, []] unless loss && loss.cause == "exploded"

        children = LossWatch.state(Sessions.for(model)).live_children(model, loss.snapshot)
        return [nil, []] if children.empty?

        parent_path = loss.snapshot.parent_path
        check_loose_container!(model, parent_path, children)
        [parent_path, children.map(&:persistent_id)]
      end
      private_class_method :resolve_loose_delete

      def check_loose_container!(model, parent_path, children)
        parent_chain = OccurrencePath.along(model, parent_path) || []
        if parent_chain.any? { |entity| entity.respond_to?(:locked?) && entity.locked? } ||
           children.any? { |entity| entity.respond_to?(:locked?) && entity.locked? }
          raise CodedError.new("target.locked", "Unlock loose entities before modifying them.")
        end
        return unless parent_chain.any? { |entity| OccurrencePath.shared?(entity) } ||
                      children.any? { |entity| OccurrencePath.shared?(entity) }

        raise CodedError.new("target.shared_definition",
                             "Loose entities sit inside or share a definition; make them unique first.")
      end
      private_class_method :check_loose_container!

      def find_native_copy_entry!(entries, copy_path, source_id)
        entry = entries.find { |candidate| candidate.path == copy_path }
        raise CodedError.new("target.not_found", "Copied Building Group was not found.") unless entry
        unless entry.group? && entry.id == source_id
          raise CodedError.new("target.wrong_kind", "Copied entity is not a matching Building Group.")
        end
        raise CodedError.new("target.locked", "Copied Building Group sits inside a locked container.") if
          entry.locked_above
        raise CodedError.new("target.shared_definition", "Copied Building Group sits inside a shared container.") if
          entry.shared_above

        entry
      end
      private_class_method :find_native_copy_entry!

      def find_native_source_entry!(entries, source_id, copy_path, source_path: nil)
        matches = entries.select do |entry|
          entry.group? && entry.id == source_id && entry.path != copy_path &&
            (source_path.nil? || entry.path == source_path)
        end
        return matches.first if matches.length == 1

        code = matches.empty? ? "target.not_found" : "target.ambiguous"
        raise CodedError.new(code, "Could not identify the original Building Version for the copy.")
      end
      private_class_method :find_native_source_entry!

      def next_copy_name(entries, source_name)
        taken = entries.filter_map(&:name).map { |entry_name| entry_name.strip.downcase }
        base = source_name.to_s.strip
        first = "#{base} copy"
        return first unless taken.include?(first.downcase)

        suffix = 2
        loop do
          candidate = "#{base} copy #{suffix}"
          return candidate unless taken.include?(candidate.downcase)

          suffix += 1
        end
      end
      private_class_method :next_copy_name

      def copied_record_for(source, source_engine, catalog, new_id, copy_name)
        copy_record_base = BuildingVersions.build_record(
          :id => new_id, :name => copy_name, :existing => false, :locked => false, :copied_from_id => source.id,
          :user_data => source.record["user_data"] || {}, :extension_data => {}
        )
        copy_plan = Records::ReferencePlan.new(
          :entries => [Records::ReferenceEntry.new(:kind => REFERENCE_KIND, :key => source.path,
                                                   :record => copy_record_base)]
        )
        extension_data = Records::Extension.copy_data(
          source.record["extension_data"] || {}, catalog, "Building Version", source.id, { source.id => new_id },
          :engine => source_engine, :reference_plan => copy_plan, :mapping_kind => REFERENCE_KIND
        )
        check_nested_version_references!(source_engine, source)
        BuildingVersions.build_record(
          :id => new_id, :name => copy_name, :existing => false, :locked => false, :copied_from_id => source.id,
          :user_data => source.record["user_data"] || {}, :extension_data => extension_data
        )
      end
      private_class_method :copied_record_for
    end
  end
end
