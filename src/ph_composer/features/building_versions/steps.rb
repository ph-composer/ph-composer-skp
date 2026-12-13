# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Action steps for Building Versions. Each step resolves live entries by version id and path inside
    # apply, keeps rollback deterministic, and leaves no open edit context inside a Group being hidden,
    # locked, or erased.
    module Steps
      def self.find_entry!(model, version_id, path)
        entry = BuildingVersions.index(model).find { |row| row.id == version_id && row.path == path }
        raise CodedError.new("target.changed", "Building Version #{version_id} changed before apply.") unless entry
        unless entry.group?
          raise CodedError.new("target.wrong_kind", "Building Version #{version_id} is not an editable Group.")
        end

        entry
      end

      def self.will_close_for_duplicate?(model)
        EditContext.current(model).any? { |entity| BuildingVersions.version_entity?(entity) }
      end

      def self.will_close_for_switch?(model, target_entity, locking:, erase_parent_path: nil, erase_child_ids: [])
        closed_version = EditContext.current(model).any? do |entity|
          (BuildingVersions.version_entity?(entity) && !entity.equal?(target_entity)) ||
            (locking && entity.equal?(target_entity))
        end
        closed_version || loose_target_open?(model, erase_parent_path, erase_child_ids)
      end

      def self.loose_target_open?(model, erase_parent_path, erase_child_ids)
        return false if erase_child_ids.empty? || erase_parent_path.nil?

        open_path = EditContext.current(model).map(&:persistent_id)
        open_path.length > erase_parent_path.length &&
          open_path[0, erase_parent_path.length] == erase_parent_path &&
          erase_child_ids.include?(open_path[erase_parent_path.length])
      end

      def self.will_close_for_delete?(model, target_entity, changing_active:)
        if changing_active
          will_close_for_duplicate?(model)
        else
          EditContext.current(model).any? { |entity| entity.equal?(target_entity) }
        end
      end

      def self.will_close_for_lock?(model, target_entity, locking:)
        locking && EditContext.current(model).any? { |entity| entity.equal?(target_entity) }
      end

      def self.close_edit_context!(model)
        EditContext.enter_root(model)
      end

      def self.erase_loose_children!(model, parent_path, child_ids, label)
        parent = OccurrencePath.resolve(model, parent_path)
        by_id = parent.entities.to_a.each_with_object({}) { |entity, map| map[entity.persistent_id] = entity }
        targets = child_ids.map { |id| by_id[id] }
        raise CodedError.new("target.changed", "Loose geometry changed before #{label}.") if targets.any?(&:nil?)
        raise CodedError.new("target.locked", "Unlock loose entities before deleting them.") if
          targets.any? { |entity| entity.respond_to?(:locked?) && entity.locked? }

        parent.entities.erase_entities(*targets)
      end
    end

    class DuplicateStep
      attr_reader :affected

      def initialize(source_id:, source_path:, copy_record:, order:, slot_key:)
        @source_id = source_id
        @source_path = source_path.dup.freeze
        @copy_record = DeepCopy.frozen(copy_record)
        @order = order.dup.freeze
        @slot_key = slot_key
        @affected = [{ "kind" => "building_version", "id" => @copy_record.fetch("id"), "change" => "created" }]
      end

      def descriptor
        { "name" => "duplicate_building_version", "source_id" => @source_id, "source_path" => @source_path,
          "new_id" => @copy_record.fetch("id"), "version_name" => @copy_record.fetch("name"), "order" => @order,
          "slot_key" => @slot_key }
      end

      def temporary_ids
        [@copy_record.fetch("id")]
      end

      def apply(model, slots)
        source = Steps.find_entry!(model, @source_id, @source_path)
        Steps.close_edit_context!(model) if Steps.will_close_for_duplicate?(model)

        copy = source.entity.copy
        copy.locked = false if copy.respond_to?(:locked=) && copy.locked?
        BuildingVersions.make_unique_deep(copy)
        BuildingVersions.set_untagged(model, copy)
        BuildingVersions.copy_dictionaries(source.entity, copy, :skip => [VERSION_DICTIONARY])
        BuildingVersions.write_record(copy, @copy_record)
        copy.name = @copy_record.fetch("name") if copy.respond_to?(:name=)

        new_id = @copy_record.fetch("id")
        copy_path = @source_path[0...-1] + [copy.persistent_id]
        slots[@slot_key] = { "version_id" => new_id, "group_path" => copy_path }

        BuildingVersions.write_state(model, :active_id => new_id, :order => @order)
        entries = BuildingVersions.index(model)
        active = entries.find { |entry| entry.entity.equal?(copy) }
        BuildingVersions.apply_visibility(model, active, entries)
      end
    end

    class SwitchStep
      attr_reader :affected

      def initialize(target_id:, target_path:, prune_ids: [], erase_parent_path: nil, erase_child_ids: [])
        @target_id = target_id
        @target_path = target_path.dup.freeze
        @prune_ids = prune_ids.dup.freeze
        @erase_parent_path = erase_parent_path&.dup&.freeze
        @erase_child_ids = erase_child_ids.dup.freeze
        @affected = [{ "kind" => "building_version", "id" => @target_id, "change" => "updated" }]
      end

      def descriptor
        base = { "name" => "switch_building_version", "target_id" => @target_id, "target_path" => @target_path }
        base["prune_ids"] = @prune_ids unless @prune_ids.empty?
        unless @erase_child_ids.empty?
          base["erase_parent_path"] = @erase_parent_path
          base["erase_child_ids"] = @erase_child_ids
        end
        base
      end

      def apply(model, _slots)
        target = Steps.find_entry!(model, @target_id, @target_path)
        if Steps.will_close_for_switch?(model, target.entity,
                                        :locking => target.locked_flag? == true,
                                        :erase_parent_path => @erase_parent_path,
                                        :erase_child_ids => @erase_child_ids)
          Steps.close_edit_context!(model)
        end
        Steps.erase_loose_children!(model, @erase_parent_path, @erase_child_ids, "switching") unless
          @erase_child_ids.empty?
        current = BuildingVersions.state(model)
        order = (current ? current.fetch("order") : BuildingVersions.index(model).filter_map(&:id)) - @prune_ids
        BuildingVersions.write_state(model, :active_id => @target_id, :order => order)
        BuildingVersions.apply_visibility(model, target)
      end
    end

    class DeleteStep
      attr_reader :affected

      def initialize(target_id:, target_path:, next_active_id:, next_order:, changing_active:)
        @target_id = target_id
        @target_path = target_path.dup.freeze
        @next_active_id = next_active_id
        @next_order = next_order.dup.freeze
        @changing_active = changing_active == true
        @affected = [{ "kind" => "building_version", "id" => @target_id, "change" => "deleted" }]
      end

      def descriptor
        { "name" => "delete_building_version", "target_id" => @target_id, "target_path" => @target_path,
          "next_active_id" => @next_active_id, "next_order" => @next_order, "changing_active" => @changing_active }
      end

      def apply(model, _slots)
        target = Steps.find_entry!(model, @target_id, @target_path)
        if target.locked_flag?
          raise CodedError.new("target.locked",
                               "Building Version \"#{target.name}\" is locked. Unlock it in Manage versions before " \
                               "deleting it.")
        end
        entries = BuildingVersions.index(model)
        id_counts = entries.filter_map(&:id).tally
        remaining = entries.select { |row| row.group? && row.id != @target_id && id_counts[row.id] == 1 }
        if remaining.empty? || (@changing_active && remaining.none? { |row| row.id == @next_active_id })
          raise CodedError.new("target.changed", "The next Building Version is missing or ambiguous before delete.")
        end

        if Steps.will_close_for_delete?(model, target.entity, :changing_active => @changing_active)
          Steps.close_edit_context!(model)
        end

        parent_entities = target.entity.parent.entities
        target.entity.locked = false if target.entity.respond_to?(:locked=)
        parent_entities.erase_entities(target.entity)

        BuildingVersions.write_state(model, :active_id => @next_active_id, :order => @next_order)
        entries = BuildingVersions.index(model)
        active = @next_active_id ? entries.find { |entry| entry.id == @next_active_id } : nil
        BuildingVersions.apply_visibility(model, active, entries)
      end
    end

    class RenameStep
      attr_reader :affected

      def initialize(version_id:, version_path:, before:, after:)
        @version_id = version_id
        @version_path = version_path.dup.freeze
        @before = DeepCopy.frozen(before)
        @after = DeepCopy.frozen(after)
        @affected = [{ "kind" => "building_version", "id" => @version_id, "change" => "updated" }]
      end

      def descriptor
        { "name" => "rename_building_version", "version_id" => @version_id, "version_path" => @version_path,
          "before" => @before, "after" => @after }
      end

      def apply(model, _slots)
        entry = Steps.find_entry!(model, @version_id, @version_path)
        unless entry.record == @before
          raise CodedError.new("target.changed", "Building Version #{@version_id} changed before rename.")
        end

        BuildingVersions.write_record(entry.entity, @after)
        entry.entity.name = @after.fetch("name") if entry.entity.respond_to?(:name=)
      end
    end

    class ReorderStep
      attr_reader :affected

      def initialize(expected_order:, order:)
        @expected_order = expected_order.dup.freeze
        @order = order.dup.freeze
        @affected = @order.map { |id| { "kind" => "building_version", "id" => id, "change" => "updated" } }
      end

      def descriptor
        { "name" => "reorder_building_versions", "expected_order" => @expected_order, "order" => @order }
      end

      def apply(model, _slots)
        current = BuildingVersions.state(model)
        unless current && current.fetch("order") == @expected_order
          raise CodedError.new("target.changed", "The Building Version order changed before reorder.")
        end

        BuildingVersions.write_state(model, :active_id => current.fetch("active_id"), :order => @order)
      end
    end

    class SetExistingStep
      attr_reader :affected

      def initialize(updates:, target_id:)
        @updates = DeepCopy.frozen(updates)
        @target_id = target_id
        @affected = @updates.map do |row|
          { "kind" => "building_version", "id" => row.fetch("id"), "change" => "updated" }
        end
      end

      def descriptor
        { "name" => "set_existing_building_version", "updates" => @updates, "target_id" => @target_id }
      end

      def apply(model, _slots)
        if @updates.any? { |row| row.dig("after", "existing") == true } &&
           BuildingVersions.index(model).any? { |entry| !entry.group? && entry.existing? == true }
          raise CodedError.new("target.wrong_kind", "Another Building Version is Existing and read-only.")
        end

        resolved = @updates.map do |row|
          entry = Steps.find_entry!(model, row.fetch("id"), row.fetch("path"))
          unless entry.record == row.fetch("before")
            raise CodedError.new("target.changed", "Building Version #{row.fetch('id')} changed before update.")
          end

          [entry.entity, row.fetch("after")]
        end
        resolved.each { |entity, after| BuildingVersions.write_record(entity, after) }
      end
    end

    class SetLockedStep
      attr_reader :affected

      def initialize(version_id:, version_path:, before:, after:)
        @version_id = version_id
        @version_path = version_path.dup.freeze
        @before = DeepCopy.frozen(before)
        @after = DeepCopy.frozen(after)
        @affected = [{ "kind" => "building_version", "id" => @version_id, "change" => "updated" }]
      end

      def descriptor
        { "name" => "set_locked_building_version", "version_id" => @version_id, "version_path" => @version_path,
          "before" => @before, "after" => @after }
      end

      def apply(model, _slots)
        entry = Steps.find_entry!(model, @version_id, @version_path)
        unless entry.record == @before
          raise CodedError.new("target.changed", "Building Version #{@version_id} changed before lock update.")
        end

        if Steps.will_close_for_lock?(model, entry.entity, :locking => @after.fetch("locked"))
          Steps.close_edit_context!(model)
        end
        BuildingVersions.write_record(entry.entity, @after)
        entries = BuildingVersions.index(model)
        active_id = BuildingVersions.state(model)&.fetch("active_id", nil)
        active = active_id ? entries.find { |item| item.id == active_id } : nil
        BuildingVersions.apply_visibility(model, active, entries)
      end
    end

    class AdoptOutsideStep
      attr_reader :affected

      def initialize(outside_paths:, slot_key:, create_record: nil, catalog: nil, target_id: nil, target_path: nil)
        @outside_paths = outside_paths.map { |path| path.dup.freeze }.freeze
        @slot_key = slot_key
        @create_record = create_record && DeepCopy.frozen(create_record)
        @catalog = catalog
        @target_id = target_id
        @target_path = target_path&.dup&.freeze
        @affected = initial_affected
      end

      def descriptor
        base = { "name" => "adopt_outside_geometry", "outside_paths" => @outside_paths, "slot_key" => @slot_key }
        base["create_record"] = @create_record if @create_record
        base["target_id"] = @target_id if @target_id
        base["target_path"] = @target_path if @target_path
        base
      end

      def temporary_ids
        @create_record ? [@create_record.fetch("id")] : []
      end

      def apply(model, slots)
        Steps.close_edit_context!(model) unless EditContext.current(model).empty?
        entries = BuildingVersions.outside_entries(model)
        raise CodedError.new("target.changed", "Outside geometry changed before adoption.") unless
          entries.map(&:path) == @outside_paths

        BuildingVersions.check_outside_entries!(entries)

        @create_record ? apply_create(model, entries, slots) : apply_into_existing(model, entries, slots)
      end

      private

      def initial_affected
        return [{ "kind" => "building_version", "id" => @target_id, "change" => "updated" }] if @target_id

        [{ "kind" => "building_version", "id" => @create_record.fetch("id"), "change" => "created" }]
      end

      def apply_create(model, entries, slots)
        unless BuildingVersions.state(model).nil? && BuildingVersions.index(model).empty?
          raise CodedError.new("target.changed", "Building Versions changed before adoption.")
        end

        direct, nested = entries.partition { |entry| entry.path.length == 1 }
        building = build_first_group(model, direct, nested)
        nested.each do |entry|
          BuildingVersions.adopt_group(building, building.transformation, entry.entity, entry.transform)
        end
        BuildingVersions.set_untagged(model, building)
        BuildingVersions.write_record(building, @create_record)
        building.name = @create_record.fetch("name") if building.respond_to?(:name=)
        BuildingVersions.migrate_model_version_records(model, building, @catalog) if @catalog
        version_id = @create_record.fetch("id")
        BuildingVersions.write_state(model, :active_id => version_id, :order => [version_id])
        slots[@slot_key] = { "version_id" => version_id, "group_path" => [building.persistent_id] }
      end

      def build_first_group(model, direct, nested)
        root = OccurrencePath.root_entities(model)
        return root.add_group(direct.map(&:entity)) unless direct.empty?

        first = nested.shift
        placed_first = BuildingVersions.re_place_group(root, Geom::Transformation.new,
                                                       first.entity, first.transform)
        root.add_group([placed_first])
      end

      def apply_into_existing(model, entries, slots)
        target = BuildingVersions.find_writable_entry!(model, @target_id, @target_path)
        entries.each do |entry|
          BuildingVersions.adopt_group(target.entity, target.transform, entry.entity, entry.transform)
        end
        slots[@slot_key] = { "version_id" => target.id, "group_path" => target.path }
      end
    end

    class RebuildStep
      attr_reader :affected

      def initialize(version_id:, name:, parent_path:, child_ids:, dictionaries:, slot_key:)
        @version_id = version_id
        @name = name
        @parent_path = parent_path.dup.freeze
        @child_ids = child_ids.dup.freeze
        @dictionaries = DeepCopy.frozen(dictionaries)
        @slot_key = slot_key
        @affected = [{ "kind" => "building_version", "id" => @version_id, "change" => "updated" }]
      end

      def descriptor
        { "name" => "rebuild_building_version", "version_id" => @version_id, "parent_path" => @parent_path,
          "child_ids" => @child_ids, "slot_key" => @slot_key }
      end

      def apply(model, slots)
        Steps.close_edit_context!(model) unless EditContext.current(model).empty?
        unless BuildingVersions.state(model)&.fetch("active_id", nil) == @version_id &&
               BuildingVersions.index(model).none? { |entry| entry.id == @version_id }
          raise CodedError.new("target.changed", "Building Version #{@version_id} is no longer lost before rebuild.")
        end

        children = resolve_children!(model)
        parent = OccurrencePath.resolve(model, @parent_path)
        rebuilt = parent.entities.add_group(children)
        BuildingVersions.set_untagged(model, rebuilt)
        BuildingVersions.write_dictionaries(rebuilt, @dictionaries)
        rebuilt.name = @name if rebuilt.respond_to?(:name=)
        write_active_state!(model, rebuilt)
        slots[@slot_key] = { "version_id" => @version_id, "group_path" => @parent_path + [rebuilt.persistent_id] }
      end

      private

      def resolve_children!(model)
        parent = OccurrencePath.resolve(model, @parent_path)
        parent_chain = OccurrencePath.along(model, @parent_path) || []
        by_id = parent.entities.to_a.each_with_object({}) { |entity, map| map[entity.persistent_id] = entity }
        children = @child_ids.map { |id| by_id[id] }
        if children.any?(&:nil?) || children.any? { |entity| BuildingVersions.version_entity?(entity) }
          raise CodedError.new("target.changed", "Released geometry changed before rebuild.")
        end
        if parent_chain.any? { |entity| entity.respond_to?(:locked?) && entity.locked? } ||
           children.any? { |entity| entity.respond_to?(:locked?) && entity.locked? }
          raise CodedError.new("target.locked", "Unlock released geometry before rebuilding.")
        end
        if parent_chain.any? { |entity| OccurrencePath.shared?(entity) } ||
           children.any? { |entity| OccurrencePath.shared?(entity) }
          raise CodedError.new("target.shared_definition",
                               "Released geometry shares a definition; make it unique before rebuilding.")
        end

        children
      end

      def write_active_state!(model, rebuilt)
        current = BuildingVersions.state(model)
        order = current ? current.fetch("order").dup : BuildingVersions.index(model).filter_map(&:id)
        order << @version_id unless order.include?(@version_id)
        BuildingVersions.write_state(model, :active_id => @version_id, :order => order)
        entries = BuildingVersions.index(model)
        active = entries.find { |entry| entry.entity.equal?(rebuilt) }
        BuildingVersions.apply_visibility(model, active, entries)
      end
    end

    class DiscardLostStep
      attr_reader :affected

      def initialize(lost_id:, erase_parent_path: nil, erase_child_ids: [])
        @lost_id = lost_id
        @erase_parent_path = erase_parent_path&.dup&.freeze
        @erase_child_ids = erase_child_ids.dup.freeze
        @affected = [{ "kind" => "building_version", "id" => @lost_id, "change" => "deleted" }]
      end

      def descriptor
        base = { "name" => "discard_lost_building_version", "lost_id" => @lost_id }
        unless @erase_child_ids.empty?
          base["erase_parent_path"] = @erase_parent_path
          base["erase_child_ids"] = @erase_child_ids
        end
        base
      end

      def apply(model, _slots)
        Steps.close_edit_context!(model) unless EditContext.current(model).empty?
        current = BuildingVersions.state(model)
        unless current && current["active_id"] == @lost_id && BuildingVersions.index(model).empty?
          raise CodedError.new("target.changed", "Building Versions changed before discarding lost version.")
        end

        Steps.erase_loose_children!(model, @erase_parent_path, @erase_child_ids, "discarding lost version") unless
          @erase_child_ids.empty?
        BuildingVersions.delete_state(model)
      end
    end

    class FinishNativeCopyStep
      attr_reader :affected

      def initialize(source_id:, source_path:, copy_path:, copy_record:, active_id:, order:, slot_key:)
        @source_id = source_id
        @source_path = source_path.dup.freeze
        @copy_path = copy_path.dup.freeze
        @copy_record = DeepCopy.frozen(copy_record)
        @active_id = active_id
        @order = order.dup.freeze
        @slot_key = slot_key
        @affected = [{ "kind" => "building_version", "id" => @copy_record.fetch("id"), "change" => "created" }]
        @copy_entity = nil
      end

      def descriptor
        { "name" => "finish_native_copy_building_version", "source_id" => @source_id, "source_path" => @source_path,
          "copy_path" => @copy_path, "new_id" => @copy_record.fetch("id"), "order" => @order, "slot_key" => @slot_key }
      end

      def temporary_ids
        [@copy_record.fetch("id")]
      end

      def apply(model, slots)
        @model = model
        @before_state = DeepCopy.frozen(BuildingVersions.state(model))
        source = Steps.find_entry!(model, @source_id, @source_path)
        copy_entry = BuildingVersions.index(model).find { |entry| entry.path == @copy_path && entry.group? }
        raise CodedError.new("target.changed", "Copied Building Group disappeared before apply.") unless copy_entry
        if EditContext.current(model).any? { |entity| entity.equal?(copy_entry.entity) }
          raise CodedError.new("target.changed", "Close the copied Building Group before finishing it as a version.")
        end

        @copy_entity = copy_entry.entity
        capture_copy_preimage(@copy_entity, copy_entry)
        write_copy_version(model, source, @copy_entity)
        slots[@slot_key] = { "version_id" => @copy_record.fetch("id"), "group_path" => @copy_path }
      end

      def restore
        return unless @copy_entity && (!@copy_entity.respond_to?(:valid?) || @copy_entity.valid?)

        @copy_entity.locked = false if @copy_entity.respond_to?(:locked?) && @copy_entity.locked?
        restore_model_state(@model)
        @added_dicts.each do |name|
          dict = @copy_entity.attribute_dictionary(name, false)
          dict&.keys&.each { |key| dict.delete_key(key) }
        end
        BuildingVersions.write_record(@copy_entity, @before_record) if @before_record
        @copy_entity.name = @before_name if @before_name && @copy_entity.respond_to?(:name=)
        @copy_entity.hidden = @before_hidden unless @before_hidden.nil? || !@copy_entity.respond_to?(:hidden=)
        @copy_entity.locked = @before_locked unless @before_locked.nil? || !@copy_entity.respond_to?(:locked=)
        @copy_entity = nil
      end

      private

      def capture_copy_preimage(copy, copy_entry)
        @before_record = copy_entry.record && DeepCopy.frozen(copy_entry.record)
        @before_name = copy.respond_to?(:name) ? copy.name.to_s : nil
        @before_hidden = copy.respond_to?(:hidden?) ? copy.hidden? : nil
        @before_locked = copy.respond_to?(:locked?) ? copy.locked? : nil
        @added_dicts = []
      end

      def write_copy_version(model, source, copy)
        copy.locked = false if copy.respond_to?(:locked=) && copy.locked?
        BuildingVersions.make_unique_deep(copy)
        Array(source.entity.attribute_dictionaries).each do |dictionary|
          name = dictionary.name
          next if name.start_with?("SU_") || name == VERSION_DICTIONARY
          next if copy.attribute_dictionary(name, false)

          @added_dicts << name
          dictionary.each { |key, value| copy.set_attribute(name, key, DeepCopy.call(value)) }
        end
        BuildingVersions.set_untagged(model, copy)
        BuildingVersions.write_record(copy, @copy_record)
        copy.name = @copy_record.fetch("name") if copy.respond_to?(:name=)
        BuildingVersions.write_state(model, :active_id => @active_id, :order => @order)
        copy.hidden = true if copy.respond_to?(:hidden=)
        copy.locked = true if copy.respond_to?(:locked=)
      end

      def restore_model_state(model)
        return unless model

        if @before_state
          BuildingVersions.write_state(model, :active_id => @before_state.fetch("active_id"),
                                              :order => @before_state.fetch("order"))
        else
          BuildingVersions.delete_state(model)
        end
      end
    end
  end
end
