# frozen_string_literal: true

module PhComposer
  module Underlays
    # The point tool: two points picked in the viewport for the Place step (context/EXTENSIBILITY.md, "Viewport
    # tools"). It writes nothing and calls no action. The points it takes are session state, read by the panel
    # through the point_tool snapshot section, and each run carries its own number so the panel never takes the
    # points of an earlier run for its own.
    #
    # - **drawing**: two ends of lines on the underlay being placed, and only on it, in the Group's own coordinates
    #   in metres, as `edges.list` gives them, so Place again reads the same numbers however the Group is placed.
    #   The end taken is the one nearest the pointer on screen, of every line the pick found on that Group, and
    #   only within SNAP_PX of it: a click on the middle of a long line takes nothing.
    # - **model**: two points anywhere in the Model, [x, y, height] in metres, through SketchUp's inference.
    #
    # Escape takes point 1 back, then ends the tool. The tool ends by itself once it holds two points. Point 1 is
    # the start of a gesture (context/EXTENSIBILITY.md, "Viewport tools"): another cancel, a suspension and a
    # callback that raised all drop it, and point 2 is refused, with point 1, when the revision or the open edit
    # context moved after point 1.
    class PointTool
      PURPOSES = %w[drawing model].freeze
      COUNT = 2
      INCHES_PER_M = Drawing::INCHES_PER_M
      LABEL_COLOUR = [184, 59, 59].freeze
      OFF_DRAWING = "Pick an end of a line on %s."
      MOVED = "The Model changed after point 1. Pick point 1 again."
      # How far from the pointer, in logical pixels (the unit of the pointer's own x and y from SketchUp 2025), an
      # end of a picked line may be and still be taken. Half the line pick's square would refuse an end the pick
      # itself reached; the square's side reaches every one of them without reaching along a long line.
      SNAP_PX = Pick::LINE_APERTURE

      def initialize(session)
        @session = session
        @run = 0
        @purpose = nil
        @id = nil
        @name = nil
        @points = []
        @gesture = nil
        @active = false
      end

      # Gives the viewport to the tool for a new run of `purpose`, on the underlay `id` for drawing points.
      # Refuses underlay.group_open while a Group is open, and target.not_found for an underlay that is gone.
      def start(purpose, id = nil)
        model = @session.model
        Drawing.check_closed!(model)
        found = purpose == "drawing" ? Drawing.find!(model, id) : nil
        @run += 1
        @purpose = purpose
        @id = found && id
        @name = found&.group&.name.to_s
        @points = []
        @gesture = nil
        @hover = nil
        @input = Sketchup::InputPoint.new
        model.select_tool(self) if !active? && model.respond_to?(:select_tool)
        @active = true
        show_instructions
        @session.request_refresh
        state
      end

      # Only this tool: a stop arriving after another tool replaced it leaves that tool running. With `run`, only
      # that run: a stop meant for an earlier run leaves a later one picking.
      def stop(run = nil)
        return self unless active?
        return self if run && run != @run

        model = @session.model
        model.select_tool(nil) if model.respond_to?(:select_tool)
        @active = false
        self
      end

      def active?
        @active == true
      end

      # The run, what it picks, and the points taken so far: [x, y] for a drawing, [x, y, height] for the Model.
      # Each coordinate list is a copy, so a caller changing it changes nothing here.
      def state
        { "active" => active?, "run" => @run, "purpose" => @purpose, "id" => @id,
          "points_m" => @points.map { |point| point.fetch(:m).dup } }
      end

      # Sketchup::Tool. The host calls these; nothing else does.

      def activate
        @active = true
        show_instructions
        @session.request_refresh
      end

      def deactivate(view)
        @active = false
        @hover = nil
        view.invalidate if view.respond_to?(:invalidate)
        @session.request_refresh
      end

      # Escape takes point 1 back while it is the only point; otherwise it ends the tool. Any other cancel (the
      # tool chosen again, Undo) takes point 1 back and leaves the tool picking.
      def onCancel(reason, view)
        if @points.length == 1
          abandon_gesture
          view.invalidate if view.respond_to?(:invalidate)
        elsif reason.to_i.zero?
          stop
        end
      end

      # Orbit or another tool lent the viewport: the gesture in progress is over.
      def suspend(view)
        abandon_gesture
        @hover = nil
        view.invalidate if view.respond_to?(:invalidate)
      end

      def resume(view)
        show_instructions
        view.invalidate if view.respond_to?(:invalidate)
      end

      def onMouseMove(_flags, x, y, view)
        @hover = pick(view, x, y)
        view.tooltip = @hover ? @hover.fetch(:tooltip) : off_drawing if view.respond_to?(:tooltip=)
        view.invalidate if view.respond_to?(:invalidate)
      rescue StandardError => error
        report_exception(error, view)
      end

      def onLButtonDown(_flags, x, y, view)
        return unless active?

        # A click is rare enough to look for the drawing at the root each time; a move is not.
        return gone if @purpose == "drawing" && !drawing_present?

        picked = pick(view, x, y)
        return refuse_pick unless picked
        return moved if @points.length == 1 && @gesture != gesture

        @gesture = gesture if @points.empty?
        @points << picked
        @session.request_refresh
        if @points.length >= COUNT
          stop
        else
          show_instructions
        end
        view.invalidate if view.respond_to?(:invalidate)
      rescue CodedError => error
        announce(error.message, :warning)
      rescue StandardError => error
        report_exception(error, view)
      end

      # The inference under the pointer and the points taken, numbered as the panel numbers them.
      def draw(view)
        @input.draw(view) if @input&.display? && @purpose == "model"
        marks = @points.map { |point| point.fetch(:world) }
        marks << @hover.fetch(:world) if @hover
        if !marks.empty? && view.respond_to?(:draw_points)
          view.draw_points(marks, 10, 2, Sketchup::Color.new(*LABEL_COLOUR))
        end
        # draw_text places its text in screen coordinates, so each label goes at its point's place on screen.
        return unless view.respond_to?(:draw_text) && view.respond_to?(:screen_coords)

        @points.each_with_index do |point, index|
          screen = view.screen_coords(point.fetch(:world))
          view.draw_text(Geom::Point3d.new(screen.x + 6, screen.y - 18, 0), (index + 1).to_s)
        end
      rescue StandardError => error
        report_exception(error, view)
      end

      def getInstructorContentDirectory
        nil
      end

      def detach
        @hover = nil
        return unless @active

        @active = false
        model = @session.model
        model.select_tool(nil) if model.respond_to?(:select_tool)
      end

      private

      # `{ :m, :world, :tooltip }` for the point under the pointer, or nil when this run cannot take it.
      def pick(view, x, y)
        return drawing_point(view, x, y) if @purpose == "drawing"

        @input&.pick(view, x, y)
        model_point
      end

      # What point 2 must share with point 1: the revision and the open edit context.
      def gesture
        [@session.revision, Array(@session.model.active_path).map(&:object_id)]
      end

      # Point 1, held alone, is dropped; two points are a finished run and stay.
      def abandon_gesture
        return unless @points.length == 1

        @points = []
        @gesture = nil
        show_instructions
        @session.request_refresh
      end

      def moved
        @points = []
        @gesture = nil
        @session.request_refresh
        announce(MOVED, :warning)
      end

      def model_point
        return nil unless @input&.valid?

        world = @input.position
        { :m => [world.x, world.y, world.z].map { |value| value.to_f / INCHES_PER_M }, :world => world,
          :tooltip => @input.tooltip.to_s }
      end

      # Of every line the pick found on this underlay, and only this one, the end nearest the pointer on screen and
      # within SNAP_PX of it, in the Group's own coordinates: every container below the Group, not the Group itself.
      def drawing_point(view, x, y)
        best = nil
        Pick.edge_paths(view, x, y, :aperture => Pick::LINE_APERTURE).each do |path|
          next unless path.length >= 2 && own_group?(path.first)

          placed = path.first.transformation
          inside = path[1...-1].reduce(Geom::Transformation.new) { |sum, entity| sum * entity.transformation }
          [path.last.start.position, path.last.end.position].each do |position|
            local = position.transform(inside)
            world = local.transform(placed)
            off = screen_distance(view, world, x, y)
            next if off.nil? || off > SNAP_PX
            next if best && best.fetch(:off) <= off

            best = { :local => local, :world => world, :off => off }
          end
        end
        return nil unless best

        local = best.fetch(:local)
        { :m => [local.x.to_f / INCHES_PER_M, local.y.to_f / INCHES_PER_M], :world => best.fetch(:world),
          :tooltip => "Endpoint" }
      end

      # Pixels from the pointer to `world` on screen, or nil for a host that cannot say.
      def screen_distance(view, world, x, y)
        return nil unless view.respond_to?(:screen_coords)

        screen = view.screen_coords(world)
        Math.hypot(screen.x.to_f - x.to_f, screen.y.to_f - y.to_f)
      end

      def own_group?(entity)
        Schema::STORE.marks?(entity) && Drawing.readable(entity)&.fetch("id") == @id
      end

      def drawing_present?
        Drawing.find!(@session.model, @id)
        true
      rescue CodedError
        false
      end

      def gone
        @points = []
        @gesture = nil
        stop
        announce("That drawing is no longer in the Model.", :warning)
      end

      def refuse_pick
        return unless Sketchup.respond_to?(:status_text=)

        Sketchup.status_text = @purpose == "drawing" ? off_drawing : "Pick a point in the Model."
      end

      def off_drawing
        @purpose == "drawing" ? format(OFF_DRAWING, @name.to_s.empty? ? "the drawing" : @name) : ""
      end

      # Routine guidance goes to the status bar alone, so it never covers the panel.
      def show_instructions
        return unless Sketchup.respond_to?(:status_text=)

        where = @purpose == "drawing" ? "on #{@name.to_s.empty? ? 'the drawing' : @name}" : "in the Model"
        Sketchup.status_text = if @points.empty?
                                 "Pick point 1 #{where}. Escape stops."
                               else
                                 "Pick point 2 #{where}. Escape takes point 1 back."
                               end
      end

      def announce(message, tone)
        @session.notice(message, :tone => tone)
        Sketchup.status_text = message if Sketchup.respond_to?(:status_text=)
      end

      def report_exception(error, view)
        @hover = nil
        abandon_gesture
        Diagnostics.exception("underlay_point_tool", error)
        view.tooltip = "" if view.respond_to?(:tooltip=)
        view.invalidate if view.respond_to?(:invalidate)
      end
    end

    module_function

    # This Model's point tool, held as session feature state, so a closing Model takes it with it.
    def point_tool(session)
      session.feature_state(:underlays_point_tool) { PointTool.new(session) }
    end
  end
end
