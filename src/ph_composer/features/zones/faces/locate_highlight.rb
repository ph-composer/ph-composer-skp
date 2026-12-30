# frozen_string_literal: true

module PhComposer
  module Zones
    module Faces
      # What Locate leaves in the viewport: an outline on the Faces it framed, drawn by one
      # `Sketchup::Overlay` while there is something to show. It changes no selection and no Model, and
      # it lasts until the next Locate, the next selection change or an explicit clear, which is what
      # the panel sends on Escape and on its next pointer press.
      #
      # It is this feature's own overlay rather than a Colour-by mode: it shows whether or not Colour by
      # is on, and the Colour-by service names no feature.
      #
      # Split walls at grade draws its grade lines with a second one, under its own overlay id, so neither
      # clears the other: solid lines and dashed ones (`show_lines`).
      class LocateHighlight
        OVERLAY_ID = "#{EXTENSION_ID}.zones.locate"
        COLOUR = [0, 170, 200].freeze
        LINE_WIDTH = 4
        DASHED = "-"

        attr_reader :segments, :dashed, :overlay_id, :name, :description

        def initialize(session, overlay_id: OVERLAY_ID, name: "PH-Composer Locate",
                       description: "Outlines the Faces Locate framed.")
          @session = session
          @overlay_id = overlay_id
          @name = name
          @description = description
          @segments = []
          @dashed = []
          @overlay = nil
        end

        def active?
          !@segments.empty? || !@dashed.empty?
        end

        # `found` is the Face occurrences Locate resolved; each carries its parent-to-world transform.
        def show(found)
          show_lines(found.flat_map { |face| ColourBy::Tessellation.call(face.entity, face.transform).last })
        end

        # Lines in world points, two to a line: `solid` drawn whole and `dashed` broken.
        def show_lines(solid, dashed = [])
          @segments = solid
          @dashed = dashed
          active? ? attach_overlay : detach_overlay
          invalidate_view
          self
        end

        def clear
          return self unless active? || @overlay

          @segments = []
          @dashed = []
          detach_overlay
          invalidate_view
          self
        end

        def detach
          @segments = []
          @dashed = []
          detach_overlay
        end

        private

        # An overlay added through `OverlaysManager#add` starts disabled and never draws until it is
        # enabled (context/SKETCHUP_HOST_BEHAVIOR.md, "Overlays"). It is enabled once, when it is added,
        # so a user who unticks it in the Overlays panel keeps that choice until the outline goes.
        def attach_overlay
          model = live_model
          return if @overlay || model.nil?

          @overlay = Overlay.new(self)
          model.overlays.add(@overlay)
          @overlay.enabled = true if @overlay.respond_to?(:enabled=)
        end

        def detach_overlay
          overlay = @overlay
          @overlay = nil
          overlay&.release
          model = live_model
          model.overlays.remove(overlay) if overlay && model
        end

        def live_model
          model = @session.model
          return nil unless model.respond_to?(:overlays)

          model.respond_to?(:valid?) && !model.valid? ? nil : model
        end

        def invalidate_view
          model = live_model
          view = model.respond_to?(:active_view) ? model.active_view : nil if model
          view&.invalidate
        end

        # Draws the cached lines and nothing else; points are lifted toward the eye so a line does
        # not z-fight the Face edges it traces.
        class Overlay < Sketchup::Overlay
          def initialize(highlight)
            super(highlight.overlay_id, highlight.name, :description => highlight.description)
            @highlight = highlight
          end

          # SketchUp keeps this object after its Model has closed (context/SKETCHUP_HOST_BEHAVIOR.md, "Models that
          # have closed").
          def release
            @highlight = nil
          end

          def draw(view)
            return unless @highlight&.active?

            view.line_width = LINE_WIDTH
            view.drawing_color = Sketchup::Color.new(*COLOUR)
            [["", @highlight.segments], [DASHED, @highlight.dashed]].each do |stipple, points|
              next if points.empty?

              view.line_stipple = stipple if view.respond_to?(:line_stipple=)
              view.draw(GL_LINES, ColourBy::Tessellation.lift(points, view))
            end
          end
        end
      end

      module_function

      def locate_highlight(session)
        session.feature_state(:faces_locate_highlight) { LocateHighlight.new(session) }
      end
    end
  end
end
