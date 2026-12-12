# frozen_string_literal: true

module PhComposer
  # Detached identity counts shared by an inventory and its contextual panel selection.
  # Public queries continue to scan the live Model when they need duplicate counts.
  class PanelOccurrenceCounts
    def self.for(request, kind)
      return unless request.snapshot_reads&.model_generation

      request.session.feature_state([:panel_occurrence_counts, kind]) { new(request.session.panel_generations) }
    end

    def initialize(generations)
      @generations = generations
    end

    def remember(generation, counts)
      return unless generation == @generations.model_generation

      @generation = generation
      @counts = counts.freeze
    end

    def current(ids)
      @counts if @generation == @generations.model_generation && ids.all? { |id| @counts.key?(id) }
    end
  end
end
