# frozen_string_literal: true

module PhComposer
  module Underlays
    # The view commands over one underlay: show or hide it through its own tag, and Locate, which frames it.
    # Neither reads inside the drawing or opens an edit context.
    module View
      module_function

      # Shows or hides the underlay's own tag (Drawing.own_tag). A Group no longer on the tag its record names
      # refuses, so a user's tag is never hidden in its place.
      def set_visible(model, id, visible)
        found = Drawing.find!(model, id)
        tag = Drawing.own_tag(model, found)
        raise CodedError.new("target.not_found", "That underlay is no longer on a tag of its own.") unless tag

        tag.visible = visible
        model.active_view.invalidate if model.active_view.respond_to?(:invalidate)
        { "id" => id, "tag_name" => tag.name, "shown" => visible }
      end

      # Frames the underlay by its world bounds, and selects it when nothing is open for editing.
      def locate(model, id)
        found = Drawing.find!(model, id)
        group = found.group
        if Array(model.active_path).empty?
          model.selection.clear
          model.selection.add([group])
        end
        ViewFraming.call(model.active_view, corners(group), [group])
        { "id" => id, "entity_path" => found.path }
      end

      def corners(group)
        return [] unless group.respond_to?(:bounds)

        bounds = group.bounds
        (0..7).map { |index| bounds.corner(index) }
      end
    end
  end
end
