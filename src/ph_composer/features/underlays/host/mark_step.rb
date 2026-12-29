# frozen_string_literal: true

module PhComposer
  module Underlays
    # Whether a root Group can be marked as an underlay: one that holds only Edges, Groups and components at any
    # depth, at least one Edge, and no PH-Composer record anywhere in it. A drawing imported by hand or by a script
    # stays where it stands; marking never cleans inside it.
    module Markable
      SELECTION_LIMIT = 50

      module_function

      # nil when `entity`, at root path `path`, can be marked; otherwise [code, message].
      def refusal(entity, path)
        unless entity.is_a?(Sketchup::Group) && path.length == 1
          return ["target.wrong_kind", "Choose a Group at the Model root."]
        end
        return ["target.wrong_kind", "That Group is already an underlay."] if Schema::STORE.marks?(entity)
        return holds_other if ours?(entity)

        edges = count_edges(entity.entities, {})
        return holds_other if edges.nil?
        return ["underlay.empty", "That Group holds no Edges."] if edges.zero?

        nil
      end

      # Edges at any depth, or nil at the first entity that is not an Edge, Group or component, and at the first
      # PH-Composer record. Each definition is read once.
      def count_edges(entities, seen)
        entities.to_a.sum do |entity|
          return nil if ours?(entity) || !drawing_element?(entity)
          next 1 if entity.is_a?(Sketchup::Edge)

          contents = Drawing.contents(entity)
          next 0 if seen.key?(entity.definition.persistent_id)

          seen[entity.definition.persistent_id] = true
          inside = count_edges(contents, seen)
          return nil if inside.nil?

          inside
        end
      end

      # What a drawing may hold: Edges, and the Groups and components that hold more of them.
      def drawing_element?(entity)
        entity.is_a?(Sketchup::Edge) || entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
      end

      # Any PH-Composer dictionary, readable or not, on the entity or on a component's definition.
      def ours?(entity)
        [entity, entity.is_a?(Sketchup::ComponentInstance) ? entity.definition : nil].compact.any? do |holder|
          Array(holder.attribute_dictionaries).any? { |dictionary| dictionary.name.start_with?("ph_composer.") }
        end
      end

      def holds_other
        ["underlay.holds_other", "The Group holds more than Edges, Groups and components, or a PH-Composer " \
                                 "record, so it cannot be marked as an underlay."]
      end

      def check!(entity, path)
        found = refusal(entity, path)
        raise CodedError.new(*found) if found
      end

      # The root Group at `path`, a one-step root path.
      def resolve!(model, path)
        matches = OccurrencePath.root_entities(model).to_a.select { |entity| entity.persistent_id == path.first }
        raise CodedError.new("target.not_found", "Entity #{path.first} no longer exists.") if matches.empty?
        raise CodedError.new("target.ambiguous", "Entity #{path.first} resolves more than once.") if matches.length > 1
        raise CodedError.new("target.wrong_kind", "Choose a Group at the Model root.") unless path.length == 1

        matches.first
      end

      # The selected Groups and components at the Model root, each with whether it can be marked. Nothing is
      # selectable at the root while a Group is open, so then there are no rows. Reads no marked Group's contents.
      def selection(model)
        return { "groups" => [], "group_total" => 0 } unless Array(model.active_path).empty?

        taken = model.selection.to_a.select do |entity|
          entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        end.sort_by(&:persistent_id)
        rows = taken.first(SELECTION_LIMIT).map do |entity|
          path = [entity.persistent_id]
          found = refusal(entity, path)
          { "entity_path" => path, "name" => entity.name.to_s, "marked" => Schema::STORE.marks?(entity),
            "markable" => found.nil?, "code" => found&.first, "message" => found&.last }
        end
        { "groups" => rows, "group_total" => taken.length }
      end
    end

    # Names, locks, tags and marks one root Group where it stands. The record has no fit, and no file unless the
    # caller gives its `source`; the drawing's contents are left as they are.
    class MarkStep
      attr_reader :affected

      # `source`: { "file_name", "source_sha256" }, or nil when the caller does not say.
      def initialize(path:, id:, name:, source:)
        @path = path.dup.freeze
        @id = id
        @name = name
        @source = source ? DeepCopy.frozen(source) : { "file_name" => nil, "source_sha256" => nil }.freeze
        @affected = [{ "kind" => "underlay", "change" => "created", "reference" => { "id" => id } }].freeze
      end

      def descriptor
        { "name" => "underlay_mark", "id" => @id, "entity_path" => @path, "underlay_name" => @name }.merge(@source)
      end

      def apply(model, _slots)
        Drawing.check_closed!(model)
        group = Markable.resolve!(model, @path)
        Markable.check!(group, @path)
        tag = Drawing.add_tag(model, @name)
        Schema::STORE.write(group, { "schema_version" => Schema::SCHEMA_VERSION, "id" => @id, "kind" => "plan",
                                     "fit" => nil, "tag_persistent_id" => tag.persistent_id }.merge(@source))
        group.name = @name
        group.layer = tag
        group.locked = true
      end
    end
  end
end
