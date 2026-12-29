# frozen_string_literal: true

module Sketchup
  class EntitiesBuilder
    def initialize(entities)
      @entities = entities
      @drawn = {}
    end

    def add_edge(from, to)
      raise ArgumentError, "Duplicate points" if from == to

      @drawn[[from, to].map { |point| [point.x, point.y, point.z] }.sort] ||=
        Edge.new(Entities.allocate_persistent_id, from, to).tap do |edge|
          edge.layer = Sketchup.active_model.active_layer
          @entities << edge
        end
    end
  end

  class Entities
    # A model of the bulk builder (measured on 26.1.188, 2026-12-28: context/SKETCHUP_HOST_BEHAVIOR.md, "Drawing
    # many Edges"): it takes two points and draws one Edge, whole where others cross or overlap it, once where one
    # already joins them, on the active tag, and refuses two points the host takes as one.
    def build
      yield EntitiesBuilder.new(self)
      nil
    end
  end
end
