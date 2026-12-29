# frozen_string_literal: true

module PhComposer
  module Underlays
    # Renames an underlay's Group and its own tag together (Drawing.own_tag). The tag takes `name (2)` and on when
    # another tag holds the name, so a user's own tag is never renamed or merged; a Group no longer on its own tag
    # is renamed alone.
    class RenameStep
      attr_reader :affected

      def initialize(id:, before:, name:)
        @id = id
        @before = DeepCopy.frozen(before)
        @name = name
        @affected = [{ "kind" => "underlay", "change" => "updated", "reference" => { "id" => id } }].freeze
      end

      def descriptor
        { "name" => "underlay_rename", "id" => @id, "underlay_name" => @name }
      end

      def apply(model, _slots)
        Drawing.check_closed!(model)
        found = Steps.current!(model, @id, @before)
        found.group.name = @name
        tag = Drawing.own_tag(model, found)
        tag.name = Drawing.unique_tag_name(model, @name, :except => tag) if tag
      end
    end

    # Erases an underlay's Group, and its own tag (Drawing.own_tag) when it is not the active tag and nothing else
    # in the Model is on it (TagUse). Whenever that cannot be shown the tag stays. The mark is this feature's own,
    # so it may go; any other feature's record inside the Group refuses target.foreign_records
    # (Records::EntityStore.check_subtree_removal!). The Group is unlocked first, since `erase_entities` passes a
    # locked Group by without saying so (context/SKETCHUP_HOST_BEHAVIOR.md).
    class RemoveStep
      attr_reader :affected

      def initialize(id:, before:)
        @id = id
        @before = DeepCopy.frozen(before)
        @affected = [{ "kind" => "underlay", "change" => "removed", "reference" => { "id" => id } }].freeze
      end

      def descriptor
        { "name" => "underlay_remove", "id" => @id }
      end

      def apply(model, _slots)
        Drawing.check_closed!(model)
        Removal.call(model, Steps.current!(model, @id, @before))
      end
    end

    # What Remove and Split share: erasing one underlay's Group with its own tag.
    module Removal
      module_function

      def call(model, found)
        group = found.group
        Records::EntityStore.check_subtree_removal!(group, found.path, :owned => [Schema::STORE])
        tag = Drawing.own_tag(model, found)
        removable = tag && TagUse.exclusive?(model, tag, group)
        group.locked = false
        OccurrencePath.root_entities(model).erase_entities(group)
        model.layers.remove(tag) if removable
      end
    end

    # Whether `group` alone uses `tag`: it is not the active tag, and nothing else is on it, from the root and
    # inside each Group and component at any depth, inside other underlays too, and in every definition in the
    # Model, placed or not. The Group's own contents go with it, so they are not read.
    module TagUse
      module_function

      def exclusive?(model, tag, group)
        id = tag.persistent_id
        return false if Drawing.same_tag?(model.active_layer, id)

        seen = { group.definition.persistent_id => true }
        pending = [OccurrencePath.root_entities(model)]
        model.definitions.each do |definition|
          pending << definition.entities unless seen.key?(definition.persistent_id)
          seen[definition.persistent_id] = true
        end
        !used?(pending, id, group, seen)
      end

      def used?(pending, id, group, seen)
        until pending.empty?
          pending.pop.to_a.each do |entity|
            next if entity.equal?(group)
            return true if entity.respond_to?(:layer) && Drawing.same_tag?(entity.layer, id)

            contents = Drawing.contents(entity)
            next unless contents && !seen.key?(entity.definition.persistent_id)

            seen[entity.definition.persistent_id] = true
            pending << contents
          end
        end
        false
      end
    end
  end
end
