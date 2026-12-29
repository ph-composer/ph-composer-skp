# frozen_string_literal: true

require_relative "panel_model_watch"

module PhComposer
  # Which Model the panel shows as Models open, close and change places, and what it says when the one it showed is
  # gone. SketchUp does not announce every change (context/SKETCHUP_HOST_BEHAVIOR.md), so besides the activation
  # callback the panel learns it from PanelModelWatch and from the page's own messages.
  module PanelPresence
    CLOSED = "That Model is closed. Click a document window to show it here."

    module_function

    # Every page message but the feedback form's passes here first. A switch is reported before anything answers
    # the message, so no answer shows the page a Model that was not reported. The watch runs from the page being
    # ready until its window closes, except while the page reports itself hidden.
    def heard(page, type, payload, ready:)
      Sessions.report_unannounced_activation unless type == "panel.resync"
      case type
      when "panel.ready" then PanelModelWatch.start
      when "panel.visibility" then payload.fetch("state") == "hidden" ? PanelModelWatch.stop : PanelModelWatch.start
      end
      catch_up(type, page.presence_session, page.method(:publish)) if ready
    end

    # The page asked for one full snapshot of the active Model, so a switch is reported only once it has it.
    def resync(page)
      page.resync
      Sessions.report_unannounced_activation
    end

    # No window is left to follow a Model or to take a native route waiting for one.
    def page_closed
      PanelModelWatch.stop
      PanelOutbox.forget_route
    end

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
