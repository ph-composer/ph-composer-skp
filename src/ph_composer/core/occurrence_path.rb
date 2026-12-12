# frozen_string_literal: true

module PhComposer
  # The read-only walk of a root-to-container path, through Groups and components alike, for reads that
  # list what is inside one container without the user selecting it (context/AGENT_INTERFACE.md, "Model
  # context"). It reports what a write resolver refuses (a lock, a hidden step, storage another placement
  # shares) instead of refusing it, so a read can say why an action would. It names no feature.
  module OccurrencePath
    # One resolved container: `instances` are the Groups and components along the path, outermost first;
    # `entities` the collection the last one holds, or the Model's at the root; `transform` maps that
    # collection's contents to world coordinates, composed once from the root, which gives world positions
    # whether or not a context is open (context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit contexts").
    # `locked`, `hidden` and `shared` are true when any step along the path is.
    Resolved = Struct.new(:path, :instances, :entities, :transform, :locked, :hidden, :shared, keyword_init: true)
    # A native name longer than this many characters is cut in a candidate or inventory row, which names the
    # field in `truncated`: SketchUp bounds no name, and a row must fit the agent reply budget. 256 characters
    # are at most 1 KiB of UTF-8.
    NAME_CHARACTERS = 256

    # One read's lookup of a collection's children. SketchUp can look up an id without enumerating
    # the collection. The native result still has to belong to this parent, since a path through
    # shared component storage names an occurrence, not just its leaf's id.
    class Lookup
      def initialize(model)
        @model = model
        @by_id = {}
        @by_collection = {}.compare_by_identity
      end

      def matching(entities, id)
        if @model.respond_to?(:find_entity_by_persistent_id) && entities.respond_to?(:parent)
          entity = @by_id.fetch(id) { @by_id[id] = @model.find_entity_by_persistent_id(id, :entities => true) }
          return entity && entity.parent == entities.parent ? [entity] : []
        end

        (@by_collection[entities] ||= entities.to_a.group_by(&:persistent_id)).fetch(id, [])
      end
    end

    module_function

    def resolve(scope_or_model, path)
      ids = integer_path(path)
      entities = root_entities(scope_or_model)
      instances = ids.map do |id|
        matches = entities.to_a.select { |entity| entity.persistent_id == id }
        raise CodedError.new("target.not_found", "No single entity #{id} is at that step.") unless matches.length == 1

        entity = matches.first
        entities = contents(entity)
        unless entities
          raise CodedError.new("target.wrong_kind", "Entity #{id} is not a Group or component, so it holds nothing.")
        end

        entity
      end
      transform = instances.reduce(Geom::Transformation.new) { |carried, entity| carried * entity.transformation }
      locked = instances.any? { |entity| !BuildingVersions.version_entity?(entity) && entity.locked? }
      Resolved.new(:path => ids, :instances => instances, :entities => entities, :transform => transform,
                   :locked => locked, :hidden => instances.any? { |entity| hidden?(entity) },
                   :shared => instances.any? { |entity| shared?(entity) })
    end

    def root_entities(scope_or_model)
      model = scope_or_model.is_a?(Scope) ? scope_or_model.model : scope_or_model
      model.entities
    end

    # Resolves a root-to-entity persistent-id path without raising, returning `[entity, ...]` or nil when any
    # step is missing or repeated.
    def along(scope_or_model, path, lookup: nil)
      entities = root_entities(scope_or_model)
      entity = nil
      integer_path(path).map do |persistent_id|
        return nil unless entities

        matches = if lookup
                    lookup.matching(entities, persistent_id)
                  else
                    entities.to_a.select { |candidate| candidate.persistent_id == persistent_id }
                  end
        return nil unless matches.length == 1

        entity = matches.first
        entities = contents(entity)
        entity
      end
    end

    def entity_at(scope_or_model, path, lookup: nil)
      along(scope_or_model, path, :lookup => lookup)&.last
    end

    def collection_at(scope_or_model, path, lookup: nil)
      ids = integer_path(path)
      return root_entities(scope_or_model) if ids.empty?

      entity = entity_at(scope_or_model, ids, :lookup => lookup)
      entity ? contents(entity) : nil
    end

    def integer_path(value)
      raise ArgumentError unless value.is_a?(Array)

      value.map { |id| Integer(id) }
    rescue ArgumentError, TypeError
      raise CodedError.new("params.invalid", "A path holds persistent-id integers only.")
    end

    # A Group's or component's contents; nil for anything that holds nothing.
    def contents(entity)
      if entity.is_a?(Sketchup::Group)
        entity.entities
      elsif entity.is_a?(Sketchup::ComponentInstance)
        entity.definition.entities
      end
    end

    # `fields` (name => text) with each text longer than NAME_CHARACTERS cut, and `truncated` naming the cut
    # fields; no `truncated` key when nothing was cut.
    def bounded_names(fields)
      cut = fields.select { |_key, text| text.to_s.length > NAME_CHARACTERS }.keys
      bounded = fields.to_h { |key, text| [key, cut.include?(key) ? text.to_s[0, NAME_CHARACTERS] : text] }
      cut.empty? ? bounded : bounded.merge("truncated" => cut)
    end

    # Hidden itself, or on a tag that is hidden, or in a hidden tag folder.
    def hidden?(entity)
      return true if entity.respond_to?(:hidden?) && entity.hidden?

      tag = entity.respond_to?(:layer) ? entity.layer : nil
      while tag
        return true if tag.respond_to?(:visible?) && !tag.visible?

        tag = tag.respond_to?(:folder) ? tag.folder : nil
      end
      false
    end

    # Component storage, or a Group whose definition another Group shares: what is inside it is drawn by every
    # placement, so a write to one occurrence would reach the others.
    def shared?(entity)
      return true if entity.is_a?(Sketchup::ComponentInstance)

      definition = entity.respond_to?(:definition) ? entity.definition : nil
      definition.respond_to?(:instances) && definition.instances.length > 1
    end
  end
end
