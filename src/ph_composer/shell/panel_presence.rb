# frozen_string_literal: true

module PhComposer
  # What the panel says when the Model it showed is gone. Closing the active document with others open fires
  # no Ruby callback and leaves no active Model (context/SKETCHUP_HOST_BEHAVIOR.md), so the panel learns it
  # from the next thing it hears, a request or its window gaining focus, and then shows that no Model is
  # active instead of the closed Model's last snapshot.
  module PanelPresence
    CLOSED = "That Model is closed. Click a document window to show it here."

    module_function

    # Why a request for a Model the panel no longer shows was refused: it closed, or another is shown now.
    def inactive_message
      Sessions.current ? Panel::SESSION_CHANGED : CLOSED
    end

    # A snapshot of no Model, with the keys `panel.snapshot` declares; the page shows its no-Model state.
    def empty_snapshot
      { "product" => EXTENSION_NAME, "version" => VERSION, "session" => nil, "revision" => nil, "file_name" => nil,
        "edit_path" => [], "preferences" => Preferences.snapshot, "sections" => {} }
    end

    # Pruning cancels the closed session's own refresh timer. Schedule a separate presence check
    # so there is no synchronous publication while Sessions is pruning, or need for a focus event.
    def observe_detach(page, publish_snapshot)
      Sessions.on_host_event(:session_detached) do |session|
        next unless page.call.last == session.id

        detach_timer.schedule do
          dialog, shown = page.call
          publish_snapshot.call(Sessions.current) if dialog && shown && Sessions.find(shown).nil?
        end
      end
    end

    def detach_timer
      @detach_timer ||= CoalescedTimer.new
    end

    def refresh(session, shown, publish_snapshot)
      current = Sessions.current
      if session&.valid? && current.equal?(session)
        publish_snapshot.call(session, :incremental => true)
      elsif current.nil? && shown
        publish_snapshot.call(nil)
      end
    end

    # Before the panel handles any message: once no Model is active, show none, once; when its window gains
    # focus (`panel.focus`) and another Model is active than the one shown, show that one.
    def catch_up(type, shown, publish_snapshot)
      return if type == "panel.ready" || type == "panel.resync"

      current = Sessions.current
      if current.nil?
        publish_snapshot.call(nil) if shown
      elsif type == "panel.focus" && current.id != shown
        publish_snapshot.call(current)
      end
    end
  end

  on_reset("panel_presence") { PanelPresence.detach_timer.cancel }
end
