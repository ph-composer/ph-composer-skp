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

      def self.close_edit_context_inside!(model, target_entity = nil)
        open = EditContext.current(model)
        return if open.empty?
        return if target_entity && open.none? { |entity| entity.equal?(target_entity) }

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
        open = EditContext.current(model)
        Steps.close_edit_context_inside!(model) if open.any? { |entity| BuildingVersions.version_entity?(entity) }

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
        Steps.close_edit_context_inside!(model)
        current = BuildingVersions.state(model)
        order = current ? current.fetch("order") : BuildingVersions.index(model).filter_map(&:id)
        BuildingVersions.write_state(model, :active_id => @target_id, :order => order)
        BuildingVersions.apply_visibility(model, target)
      end
    end

    class DeleteStep
      attr_reader :affected

      def initialize(target_id:, target_path:, next_active_id:, next_order:)
        @target_id = target_id
        @target_path = target_path.dup.freeze
        @next_active_id = next_active_id
        @next_order = next_order.dup.freeze
        @affected = [{ "kind" => "building_version", "id" => @target_id, "change" => "deleted" }]
      end

      def descriptor
        { "name" => "delete_building_version", "target_id" => @target_id, "target_path" => @target_path,
          "next_active_id" => @next_active_id, "next_order" => @next_order }
      end

      def apply(model, _slots)
        target = Steps.find_entry!(model, @target_id, @target_path)
        if target.locked_flag?
          raise CodedError.new("target.locked",
                               "Building Version \"#{target.name}\" is locked. Unlock it in Manage versions before " \
                               "deleting it.")
        end
        if EditContext.current(model).any? { |entity| BuildingVersions.version_entity?(entity) }
          Steps.close_edit_context_inside!(model)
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

        Steps.close_edit_context_inside!(model, entry.entity) if @after.fetch("locked")
        BuildingVersions.write_record(entry.entity, @after)
        entries = BuildingVersions.index(model)
        active_id = BuildingVersions.state(model)&.fetch("active_id", nil)
        active = active_id ? entries.find { |item| item.id == active_id } : nil
        BuildingVersions.apply_visibility(model, active, entries)
      end
    end
  end
end
