# frozen_string_literal: true

module PhComposer
  module Shading
    module Mark
      module_function

      # The kind a reference row names, or nil for an entity the mark never sits on.
      def kind(entity)
        if entity.is_a?(Sketchup::Face) then "face"
        elsif entity.is_a?(Sketchup::Group) then "group"
        elsif entity.is_a?(Sketchup::ComponentInstance) then "component_instance"
        end
      end
    end
  end
end
