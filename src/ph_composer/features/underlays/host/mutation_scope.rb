# frozen_string_literal: true

module PhComposer
  module Underlays
    # The rollback check every underlay write declares beside the Model root's Operations::EntityScope, for what
    # that scope does not read: the definitions, each by id, name and how many entities it holds directly, so an
    # unused one is seen; the tags, by id, name, visibility and folder; the tag folders; the active tag; each root
    # entity's tag, lock and visibility; and each named target, the root Group the step changes, by its
    # definition and direct count. A drawing is never read Edge by Edge.
    class MutationScope
      PATH = ["#{FEATURE_ID}.mutation"].freeze

      # `targets`: the persistent ids of the existing root Groups the step changes; none for an import.
      def initialize(targets: [])
        @targets = targets.map { |id| Integer(id) }.freeze
      end

      def path
        PATH
      end

      def capture(model)
        CanonicalJson.digest(state(model))
      end

      def unchanged?(model, before)
        capture(model) == before
      rescue StandardError
        false
      end

      private

      def state(model)
        layers = model.layers
        roots = OccurrencePath.root_entities(model).to_a
        { "definitions" => model.definitions.to_a.map { |definition| definition_row(definition) }.sort_by(&:to_s),
          "tags" => layers.to_a.map { |tag| tag_row(tag) }.sort_by(&:to_s),
          "folders" => folder_rows(layers.folders, []).sort_by(&:to_s),
          "active_tag" => id_of(model.active_layer),
          "roots" => roots.map { |entity| root_row(entity) }.sort_by(&:to_s),
          "targets" => @targets.map { |id| target_row(roots, id) } }
      end

      def definition_row(definition)
        [definition.persistent_id, definition.name.to_s, definition.entities.length]
      end

      def tag_row(tag)
        [tag.persistent_id, tag.name.to_s, tag.visible?, folder_name(tag)]
      end

      # Each folder by its place among the folders, name and visibility, at any depth.
      def folder_rows(folders, parents)
        Array(folders).flat_map do |folder|
          place = parents + [folder.name.to_s]
          nested = folder.respond_to?(:folders) ? folder.folders : []
          [[place, folder.visible?]] + folder_rows(nested, place)
        end
      end

      def root_row(entity)
        [entity.persistent_id, entity.respond_to?(:layer) ? id_of(entity.layer) : nil,
         entity.respond_to?(:locked?) ? entity.locked? : nil, entity.respond_to?(:hidden?) ? entity.hidden? : nil]
      end

      # The target as found at the root, or nil when it is gone.
      def target_row(roots, id)
        found = roots.select { |entity| entity.persistent_id == id }
        return [id, nil] unless found.length == 1

        definition = found.first.definition
        [id, definition.persistent_id, definition.entities.length]
      end

      def folder_name(tag)
        tag.respond_to?(:folder) && tag.folder ? tag.folder.name.to_s : nil
      end

      def id_of(tag)
        tag.respond_to?(:persistent_id) ? tag.persistent_id : nil
      end
    end
  end
end
