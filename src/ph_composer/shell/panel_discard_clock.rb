# frozen_string_literal: true

module PhComposer
  # How long discarded builds have held back an update. Past the limit the next build runs in one turn.
  class PanelDiscardClock
    LIMIT_SECONDS = 2.0

    # The wait runs from the first discard since it was last cleared.
    def discarded
      @since ||= now
    end

    def clear
      @since = nil
    end

    def overdue?
      !@since.nil? && now - @since >= LIMIT_SECONDS
    end

    private

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
