# frozen_string_literal: true

require "json"

module PhComposer
  # The messages between the panel page and Ruby. The panel is one client of the public interface
  # (context/CONTRACTS.md, "Public interface"): it sends `action.invoke` and reads snapshot sections,
  # and nothing here carries business behavior. Every message is `{"type": ..., "payload": {...}}`.
  module PanelMessages
    INBOUND = {
      "panel.ready" => [],
      # A page failure for the log: its event, section, error class and the panel's own frames.
      "panel.diagnostic" => %w[event section error_class frames],
      # Opens Help & Diagnostics, at the incident a failure notice named when there is one.
      "panel.support" => %w[incident],
      # SketchUp's own Undo or Redo for the Model the panel showed, from the platform shortcut in the panel.
      "panel.undo" => %w[session],
      "panel.redo" => %w[session],
      # The panel's window gained focus, so the host can bring it to the active Model, or to none.
      "panel.focus" => [],
      "panel.visibility" => %w[state],
      "panel.resync" => %w[session base_sequence],
      # The Setup view's entries, and running one by name (SetupEntries). Neither is an API operation.
      "panel.setup_entries" => [],
      "panel.setup_open" => %w[name],
      "feedback.context" => %w[request_id active_tab incident preview],
      "feedback.submit" => %w[request_id category message reply_to active_tab include_diagnostics capture_id incident],
      "feedback.cancel" => %w[request_id],
      "feedback.mailto" => %w[category message active_tab],
      # `session` names the Model session the panel showed; `expected_revision` the revision it rendered.
      "action.invoke" => %w[request_id session name params expected_revision],
      # What became of an earlier action.invoke whose result the page never received. It never runs the
      # action again; the answer is that request's action.result. A channel's transport may add the
      # revision it rendered, as it does to the action; status ignores it.
      "action.status" => %w[request_id session expected_revision],
      # A viewport-state command for the Model the panel showed. It changes no record, so it carries no
      # expected revision: there is nothing for a stale one to protect.
      "view.invoke" => %w[request_id session name params],
      # A session- or machine-state command, such as adding a library on this machine. It changes no
      # record, so it carries no expected revision either.
      "setup.invoke" => %w[request_id session name params],
      "query.invoke" => %w[request_id session name params],
      "file_export.invoke" => %w[request_id session name params],
      "preferences.set" => %w[request_id key value scope system],
      # The Export command for the Model the panel showed. It is the shell's own command, not a Model action.
      # `exporter`, a declared exporter's name, also writes that exporter's file (Export::Workflow).
      "export.start" => %w[request_id session repairs exporter],
      "export.preflight" => %w[request_id session],
      # `part: "report"` with its `cursor` reads a finished run's report in fragments for the tab to show.
      "export.status" => %w[request_id session task_id part cursor],
      "export.cancel" => %w[request_id session task_id],
      "export.latest" => %w[request_id session]
    }.freeze

    OUTBOUND = {
      "panel.snapshot" => %w[product version build session revision file_name edit_path preferences sections
                             section_aliases presentation_sequence],
      "panel.delta" => %w[session revision edit_path sections authoritative row_splices base_sequence
                          presentation_sequence],
      "action.result" => %w[request_id session outcome presentation_sequence],
      "view.result" => %w[request_id session outcome presentation_sequence],
      "setup.result" => %w[request_id session outcome presentation_sequence],
      "query.result" => %w[request_id session outcome],
      "file_export.result" => %w[request_id session outcome],
      "preferences.result" => %w[request_id status message preferences],
      "export.result" => %w[request_id session outcome],
      "panel.notice" => %w[session message tone],
      "panel.setup" => %w[entries],
      "feedback.open" => %w[incident],
      "feedback.context" => %w[request_id about target_label fallback_email preview_capture],
      "feedback.result" => %w[request_id status code message],
      # A native route's request to show the page where `owner`'s operations are worked on (Panel.open_at).
      "panel.navigate" => %w[session owner intent],
      "panel.failure" => %w[message]
    }.freeze

    class Malformed < UserError; end

    module_function

    # The type and payload of one message from the page, or Malformed.
    def parse(raw)
      message = JSON.parse(raw.to_s)
      raise Malformed, "The panel message is not an object." unless message.is_a?(Hash)

      type = message["type"]
      payload = message.fetch("payload", {})
      raise Malformed, "The panel message type #{type.inspect} is not accepted." unless INBOUND.key?(type)
      raise Malformed, "The #{type} payload must be an object." unless payload.is_a?(Hash)

      stray = payload.keys - INBOUND.fetch(type)
      raise Malformed, "The #{type} payload carries #{stray.join(', ')}." unless stray.empty?

      check_resync!(payload) if type == "panel.resync"
      check_visibility!(payload) if type == "panel.visibility"

      [type, payload]
    rescue JSON::ParserError
      raise Malformed, "The panel message is not JSON."
    end

    def check_resync!(payload)
      base = payload["base_sequence"]
      session = payload["session"]
      session_valid = payload.key?("session") && (session.nil? || (session.is_a?(String) && !session.empty?))
      return if session_valid && base.is_a?(Integer) && base >= 0

      raise Malformed, "The panel's resync request needs a session and base sequence."
    end
    private_class_method :check_resync!

    def check_visibility!(payload)
      return if %w[hidden visible].include?(payload["state"])

      raise Malformed, "The panel's visibility message needs a visible or hidden state."
    end
    private_class_method :check_visibility!

    # The script that delivers one message to the page.
    def script(type, payload)
      declared = OUTBOUND.fetch(type) { raise ArgumentError, "#{type} is not an outbound panel message." }
      stray = payload.keys - declared
      raise ArgumentError, "#{type} does not declare #{stray.join(', ')}." unless stray.empty?

      "PhComposerUI.get(\"panel\").receive(#{JSON.generate('type' => type, 'payload' => payload)})"
    end
  end
end
