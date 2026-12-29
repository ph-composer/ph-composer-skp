# frozen_string_literal: true

module PhComposer
  # Keeps the panel on the active Model while SketchUp's activation callback is silent: once a file has failed to
  # open, no observer hears a switch until another file opens (context/SKETCHUP_HOST_BEHAVIOR.md). There is one
  # panel, so one watch; PanelPresence decides when it runs.
  module PanelModelWatch
    INTERVAL = 0.25

    class << self
      # Checks at once as well, for a switch made while nothing was watching.
      def start
        return if @timer

        Sessions.report_unannounced_activation
        @timer = UI.start_timer(INTERVAL, true) { Sessions.report_unannounced_activation }
      end

      def stop
        CoalescedTimer.stop(@timer)
        @timer = nil
      end
    end
  end
end
