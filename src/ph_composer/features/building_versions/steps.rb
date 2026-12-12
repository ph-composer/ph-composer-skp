# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Rollback verification scope covering the Model's Building Versions state dictionary, every indexed
    # Building Version's flags/visibility/record/name, and the active edit path.
    class MutationScope
      def path
        ["ph_composer.building_versions.state"]
      end

      def capture(model)
        state_attr = model.attribute_dictionary(MODEL_DICTIONARY)&.[](MODEL_KEY)
        versions = BuildingVersions.index(model).map do |entry|
          entity = entry.entity
          [entry.path, entry.state, entity.get_attribute(VERSION_DICTIONARY, VERSION_STORE.key),
           entity.respond_to?(:name) ? entity.name : nil,
           entity.respond_to?(:hidden?) ? entity.hidden? : nil,
           entity.respond_to?(:locked?) ? entity.locked? : nil]
        end
        CanonicalJson.digest("state" => state_attr, "versions" => versions,
                             "edit_path" => EditContext.current_ids(model))
      end

      def unchanged?(model, before)
        capture(model) == before
      rescue StandardError
        false
      end
    end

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

      def self.will_close_for_switch?(model, target_entity, locking:)
        EditContext.current(model).any? do |entity|
          (BuildingVersions.version_entity?(entity) && !entity.equal?(target_entity)) ||
            (locking && entity.equal?(target_entity))
        end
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

      def initialize(target_id:, target_path:)
        @target_id = target_id
        @target_path = target_path.dup.freeze
        @affected = [{ "kind" => "building_version", "id" => @target_id, "change" => "updated" }]
      end

      def descriptor
        { "name" => "switch_building_version", "target_id" => @target_id, "target_path" => @target_path }
      end

      def apply(model, _slots)
        target = Steps.find_entry!(model, @target_id, @target_path)
        if Steps.will_close_for_switch?(model, target.entity, :locking => target.locked_flag? == true)
          Steps.close_edit_context!(model)
        end
        current = BuildingVersions.state(model)
        order = current ? current.fetch("order") : BuildingVersions.index(model).filter_map(&:id)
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
  end
end
