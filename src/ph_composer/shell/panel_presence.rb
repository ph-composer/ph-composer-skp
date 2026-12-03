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
      { "product" => EXTENSION_NAME, "version" => VERSION, "build" => BuildIdentity.recorded,
        "session" => nil, "revision" => nil, "file_name" => nil,
        "edit_path" => [], "preferences" => Preferences.snapshot, "sections" => {} }
    end

    def refresh(session, shown, publish_snapshot)
      current = Sessions.current
      if session&.valid? && current.equal?(session)
        publish_snapshot.call(session, :incremental => true, :background => true)
      elsif current.nil? && shown
        publish_snapshot.call(nil, :background => true)
      end
    end

    # A message can reveal that the shown Model closed. Focus can also reveal that a different Model
    # is active. These background updates run separately from any reply the message needs.
    def catch_up(type, shown, publish_snapshot)
      return if %w[panel.ready panel.resync panel.visibility].include?(type)

      current = Sessions.current
      if current.nil?
        publish_snapshot.call(nil, :background => true) if shown
      elsif type == "panel.focus" && current.id != shown
        publish_snapshot.call(current, :background => true)
      end
    end
  end
end
