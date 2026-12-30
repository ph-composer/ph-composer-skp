# frozen_string_literal: true

module PhComposer
  # Reports a change of the active Model that SketchUp did not announce: once a file has failed to open, no observer
  # hears a switch until another file opens (context/SKETCHUP_HOST_BEHAVIOR.md). It also drops the session of a Model
  # that has closed, which no observer announces either. One timer serves every Model.
  # `Sessions` starts it with each session it creates; it ends itself once no Model is open.
  module ActiveModelWatch
    INTERVAL = 0.25

    class << self
      # The timer is kept here, so starting again, or loading this file again, never adds a second one.
      def start
        @timer ||= UI.start_timer(INTERVAL, true) { check }
      end

      def stop
        CoalescedTimer.stop(@timer)
        @timer = nil
      end

      private

      def check
        Sessions.report_unannounced_activation
        Sessions.drop_closed
        stop unless Sessions.model_open?
      end
    end
  end
end
