# frozen_string_literal: true

module PhComposer
  # What waits for the panel's page to show a session's Model: that session's notices, bounded, and the one
  # native route asking for the page where an owner's operations are worked on (Panel.open_at). The page gets
  # them once it has started and shows that Model, notices first, the route after its snapshot. A later route
  # replaces one waiting. Closing the window or presenting another Model discards the pending route.
  module PanelOutbox
    MAX_NOTICES = 20

    module_function

    def waiting?
      !@route.nil? || !notices.empty?
    end

    def hold_notice(item)
      notices << item
      notices.shift while notices.length > MAX_NOTICES
    end

    def take_notice(session_id)
      index = notices.index { |item| item["session"] == session_id }
      notices.delete_at(index) if index
    end

    def hold_route(item)
      @route = item
    end

    def take_route(session_id)
      return unless @route && @route["session"] == session_id

      route = @route
      forget_route
      route
    end

    def forget_route
      @route = nil
    end

    def forget_other_route(session_id)
      forget_route if @route && @route["session"] != session_id
    end

    def notices
      @notices ||= []
    end

    def reset
      @notices = []
      @route = nil
    end
  end

  on_reset("panel_outbox") { PanelOutbox.reset }
end
