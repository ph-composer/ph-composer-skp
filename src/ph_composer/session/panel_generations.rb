# frozen_string_literal: true

module PhComposer
  # Panel projections have separate invalidation from export, revision admission and the camera.
  class PanelGenerations
    DEPENDENCIES = %i[model selection edit_path].freeze
    MODEL_EVENTS = %i[transaction_redone model_opened tags_changed post_save].freeze

    def initialize(model)
      @model = model
      remember_path(Array(model.active_path))
      @values = DEPENDENCIES.to_h { |name| [name, 0] }
      @record_kinds = Hash.new(0)
    end

    def model_changed
      @values[:model] += 1
      @pending_path = nil
    end

    def record_kinds_changed(kinds)
      Array(kinds).each { |kind| @record_kinds[kind.to_s] += 1 }
      @pending_path = nil
    end

    def record_kind_generations
      @record_kinds.dup.freeze
    end

    def model_generation
      @values.fetch(:model)
    end

    def host_event(kind, owned_operation:, mutate_commit: false)
      case kind
      when :selection_changed
        @values[:selection] += 1
      when :transaction_committed
        if mutate_commit
          remember_path(Array(@model.active_path))
        else
          committed(owned_operation)
        end
      when :active_path_changed
        path_changed
      when :transaction_undone
        model_changed unless owned_operation
      else
        model_changed if MODEL_EVENTS.include?(kind)
      end
    end

    # A timer that reaches publication before a matching path callback has no evidence that the
    # commit was navigation. Treat it as Model data while servicing that refresh.
    def for_publication
      model_changed if @pending_path
      @values.merge(:record_kinds => record_kind_generations)
    end

    # Measured native Group entry can make its definition unique and replace the member ids.
    # Compare active containers with the last authoritative Model build, not only the path ids.
    def remember_definitions(generation)
      return unless measured_host? && generation == model_generation && @definition_generation != generation

      inventory = yield
      return unless generation == model_generation

      @definitions = inventory.by_instance
      @placements = inventory.placements
      @definition_generation = generation
    end

    private

    def committed(owned_operation)
      instances = Array(@model.active_path)
      current = path_ids(instances)
      # Only the measured host commits an Open/Close with the destination path already visible,
      # then delivers its path callback. Content immediately preceding it commits under the old path.
      # See context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit contexts".
      if !owned_operation && @pending_path.nil? && current && current != @path && measured_host? &&
         same_definitions?(instances)
        @pending_path = current
      else
        model_changed
      end
      remember_path(instances, current)
    end

    def path_changed
      instances = Array(@model.active_path)
      current = path_ids(instances)
      model_changed unless current && current == @pending_path && same_definitions?(instances)
      remember_path(instances, current)
      @pending_path = nil
      @values[:edit_path] += 1
    end

    def remember_path(instances, ids = path_ids(instances))
      @path = ids
      @path_instances = instances
    end

    def path_ids(instances)
      return nil unless instances.all? { |instance| valid?(instance) }

      instances.map(&:persistent_id)
    end

    def same_definitions?(instances)
      @definitions && (@path_instances + instances).all? do |instance|
        next false unless valid?(instance)

        definition = @definitions[instance.persistent_id]
        current = instance.definition
        definition && @placements.fetch(definition) == 1 &&
          definition == current.persistent_id && current.instances.length == 1
      end
    end

    def valid?(instance)
      !instance.respond_to?(:valid?) || instance.valid?
    end

    def measured_host?
      Sketchup.platform == :platform_osx && Sketchup.version == "26.1.188"
    end
  end
end
