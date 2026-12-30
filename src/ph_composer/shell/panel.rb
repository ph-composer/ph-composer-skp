# frozen_string_literal: true

require_relative "panel_presence"
require_relative "panel_presentation"
require_relative "panel_feedback"

module PhComposer
  # The HtmlDialog panel: one client of the public interface (context/CONTRACTS.md, "Public
  # interface"), showing the active Model. It connects to each session it shows with its own caller
  # handle and gives its mutations their sequence numbers; the page's request ids only correlate a
  # result with the view that asked.
  #
  # The panel never owns Model behavior. Features render into it through snapshot sections, and a
  # programmatic caller never opens or raises it.
  module Panel
    WIDTH = 1280
    HEIGHT = 800
    MIN_WIDTH = 360
    MIN_HEIGHT = 520
    PAGE = File.join(ROOT, "html", "index.html")
    # Host events after which the shown Model's snapshot is stale. A new session matters where activation
    # is not reported yet (ActiveModelWatch).
    REFRESH_EVENTS = %i[
      session_created model_opened transaction_committed transaction_undone transaction_redone active_path_changed
      tags_changed post_save
    ].freeze
    # Once a request id has been forgotten, an id the host does not hold may have been received and run.
    FORGOTTEN = Outcome.build(
      "refused", "request.outcome_unavailable",
      "PH-Composer can no longer tell whether that change was applied. Check the Model before making it again.",
      "unknown", nil
    ).freeze
    SESSION_CHANGED = "The panel now shows a different Model."
    EXPORT_TYPES = %w[export.start export.preflight export.status export.cancel export.latest].freeze
    # Export startup failure is reported before a task or a Model operation begins.
    EXPORT_FAILED = Outcome.build(
      "failed", "operation.failed", "Export could not start. Nothing was written.", "none", nil
    ).freeze
    # A view command reaches no record and opens no operation, so a failure there leaves the Model as it was.
    VIEW_FAILED = Outcome.build(
      "failed", "operation.failed", "The panel could not change what the viewport shows.", "none", nil
    ).freeze
    SETUP_FAILED = Outcome.build(
      "failed", "operation.failed", "The panel could not change that setup.", "none", nil
    ).freeze
    QUERY_FAILED = Outcome.build(
      "failed", "operation.failed", "The panel could not read that information.", "none", nil
    ).freeze
    # The panel could not tell whether an action ran, so it does not claim the Model is unchanged.
    # The page asked about a request id the host never received, so nothing ran.
    NOT_RECEIVED = Outcome.refused("request.not_received", "PH-Composer did not receive that change.",
                                   :revision => nil, :mutation => true).freeze
    UNEXPECTED = Outcome.build(
      "failed", "operation.failed",
      "The panel could not complete that request. Check the Model before continuing.", "unknown", nil
    ).freeze

    class << self
      def install
        return if @installed

        Sessions.on_refresh { |session| refresh(session) }
        Sessions.on_host_event(:session_detached) { |session| @publications&.detached(session) }
        Sessions.on_notice { |session, message, tone| notice(session, message, tone) }
        Sessions.on_panel_open { |session, owner, intent| open_at(session, owner, intent) }
        REFRESH_EVENTS.each do |kind|
          Sessions.on_host_event(kind) { |session| session.request_refresh if showing?(session) }
        end
        @installed = true
      end

      # Opens the panel, or brings an open one forward. Only a user command calls this.
      def show
        closed(@dialog) if @dialog && WindowRaise.ended?(@dialog)
        return @dialog.tap { |dialog| WindowRaise.request(dialog) } if @dialog

        (@dialog = build_dialog).tap(&:show)
      end

      def open?
        !@dialog.nil?
      end

      # Closes the panel's window and opens a new one, for a page that stopped rendering. An unsaved edit in
      # the old page goes with it; what was applied to the Model stays.
      def reopen
        dialog = @dialog
        dialog&.close
        closed(dialog) if dialog
        show
      end

      # Development only: a development composition entry (tools/examples/) adds a script that runs in the
      # page each time it opens, after the kit has started. Shipping features declare their modules in
      # html/ instead; nothing in the shipping build calls this.
      def add_development_script(path)
        development_scripts << File.expand_path(path) unless development_scripts.include?(File.expand_path(path))
      end

      # Refreshes the current Model, or clears a closed Model if the queued refresh learns it is gone.
      def refresh(session)
        page = @publications
        PanelPresence.refresh(session, page.session, page.method(:publish)) if @ready
      end

      # Whether an open, started panel shows this session's Model.
      def showing?(session)
        @ready && !WindowRaise.ended?(@dialog) && !session.nil? && session.equal?(Sessions.current)
      end

      # A session's notice reaches the open panel if it shows that session; otherwise it waits, bounded,
      # until the panel next shows it (PanelOutbox). It never opens the panel.
      def notice(session, message, tone)
        item = { "session" => session.id, "message" => message.to_s, "tone" => tone.to_s }
        if showing?(session) && @publications.session == session.id
          publish("panel.notice", item)
        else
          PanelOutbox.hold_notice(item)
        end
      end

      # Shows the panel (a user command asked) and its page for `owner` with `intent`, now or once the page shows
      # this session. The page finds the tab for `owner` itself, so nothing here names a feature or a tab.
      def open_at(session, owner, intent)
        PanelOutbox.hold_route("session" => session.id, "owner" => owner, "intent" => intent)
        show
        @publications&.open_route(session)
      end

      # Native menu and Help & Diagnostics use the same form as the panel button.
      def open_feedback(incident: nil)
        dialog = show
        PanelFeedback.open(@publications, incident, :ready => @ready) if @dialog.equal?(dialog)
      end

      def reset_for_test
        @dialog&.close
        @dialog = nil
        @ready = false
        @publications = nil
        @contexts = {}
        @sequences = {}
        @development_scripts = []
      end

      private

      def build_dialog
        dialog = UI::HtmlDialog.new(
          :dialog_title => EXTENSION_NAME, :preferences_key => "#{EXTENSION_ID}.panel", :scrollable => true,
          :resizable => true, :width => WIDTH, :height => HEIGHT, :min_width => MIN_WIDTH,
          :min_height => MIN_HEIGHT, :style => UI::HtmlDialog::STYLE_WINDOW
        )
        dialog.set_file(PAGE)
        # Bound to this dialog: a message from a page that has since closed is ignored.
        dialog.add_action_callback("ph_composer_message") { |_context, raw| receive(dialog, raw) }
        KeptDialogs.on_closed(dialog) { closed(dialog) }
        @ready = false
        reply = ->(type, payload) { publish(type, payload, :dialog => dialog) }
        @publications = PanelPublications.new(-> { @ready && @dialog.equal?(dialog) }, reply, method(:context_for))
        ClipboardKeys.attach(WindowRaise.attach(dialog))
      end

      def closed(dialog)
        return unless @dialog.equal?(dialog)

        @dialog = nil
        @ready = false
        PanelFeedback.close
        @publications.close
        @publications = nil
        PanelOutbox.forget_route
      end

      def receive(dialog, raw)
        return unless @dialog.equal?(dialog)

        page = @publications
        type, payload = PanelMessages.parse(raw)
      rescue PanelMessages::Malformed => error
        page.reply("panel.failure", "message" => error.message)
      else
        PanelPresence.after_answering(type) { handle(page, type, payload) }
      end

      # Every event logged while serving a message names the session and request it served.
      def handle(page, type, payload)
        references = Diagnostics.accepted("session" => payload["session"], "request" => payload["request_id"])
        Diagnostics.with_context(references) { route(page, type, payload) }
      end

      # A request the page is waiting on is always answered in its own shape, so the view that asked can
      # settle; an unexpected error is logged under an incident reference the failed outcome carries.
      def route(page, type, payload)
        return PanelFeedback.route(page, type, payload) if PanelFeedback::MESSAGES.include?(type)

        PanelPresence.catch_up(type, page.presence_session, page.method(:publish)) if @ready
        return unless page.equal?(@publications)

        case type
        when "panel.ready" then ready(page)
        when "panel.focus" then page.retry_deferred if @ready
        when "panel.visibility" then page.visibility_changed(payload.fetch("state")) if @ready
        when "panel.resync" then page.resync if @ready
        when "panel.diagnostic" then PanelDiagnostics.record(payload)
        when "panel.support" then SupportDialog.show(:incident => payload["incident"])
        when *SetupEntries::MESSAGES then page.reply("panel.setup", "entries" => SetupEntries.answer(type, payload))
        when "panel.undo", "panel.redo" then PanelHistory.step(type, payload["session"])
        when "action.invoke" then invoke(page, payload)
        when "action.status" then status(page, payload)
        when "view.invoke" then view(page, payload)
        when "setup.invoke" then setup(page, payload)
        when "query.invoke" then query(page, payload)
        when "file_export.invoke" then file_export(page, payload)
        when "preferences.set" then set_preference(page, payload)
        when *EXPORT_TYPES then export(page, type, payload)
        end
      rescue *CONTRIBUTED_ERRORS => error
        detail = { "detail" => Outcome.failure_detail(Diagnostics.incident("panel_message", error), error) }
        case type
        when "action.invoke", "action.status"
          reply_result(page, "action.result", payload, UNEXPECTED.merge(detail))
        when "view.invoke" then reply_result(page, "view.result", payload, VIEW_FAILED.merge(detail))
        when "setup.invoke" then reply_result(page, "setup.result", payload, SETUP_FAILED.merge(detail))
        when "query.invoke" then reply_result(page, "query.result", payload, QUERY_FAILED.merge(detail))
        when "file_export.invoke" then reply_result(page, "file_export.result", payload, EXPORT_FAILED.merge(detail))
        when *EXPORT_TYPES then reply_result(page, "export.result", payload, EXPORT_FAILED.merge(detail))
        when "preferences.set" then reply_preferences(page, payload, "failed", "Display preference could not be saved.")
        else page.reply("panel.failure", "message" => "The panel could not complete that request.")
        end
      end

      # A page that has just loaded numbers its requests from the start again, so the ids an earlier page
      # used are forgotten here rather than matched to the new page's.
      def ready(page)
        PanelRequests.reset
        Feedback.cancel
        page.reset_visibility
        @ready = true
        development_scripts.each { |path| run_development_script(path) if page.equal?(@publications) }
        PanelFeedback.open_queued(page)
        page.publish(Sessions.current)
      end

      # The active Model's session when the payload names it: the panel acts only on the Model it shows.
      def shown_session(payload)
        Sessions.current.then { |session| session if session && payload["session"] == session.id }
      end

      # The answer to a request for a Model the panel no longer shows: it closed, or another is shown now.
      def inactive_outcome(mutation: false)
        Outcome.refused("session.inactive", PanelPresence.inactive_message, :revision => nil, :mutation => mutation)
      end

      # The panel acts only on the Model it shows. The result follows the authoritative snapshot, so
      # the page confirms an edit against values the Model already holds.
      def invoke(page, payload)
        session = Sessions.current
        return refuse_inactive_action(page, session, payload) unless session && payload["session"] == session.id

        command(page, session, "action.result", payload, :mutation => true) do |context|
          sequence = next_sequence(session)
          PanelRequests.track(session, payload["request_id"], sequence)
          API.invoke(:context => context, :name => payload["name"].to_s, :params => payload.fetch("params", {}),
                     :request => { "sequence" => sequence, "expected_revision" => payload["expected_revision"] })
        end
      end

      def refuse_inactive_action(page, session, payload)
        load = page.load
        outcome = inactive_outcome(:mutation => true)
        reply_result(page, "action.result", payload, outcome)
        return unless session && page.current?(session, load)

        page.publish(session)
        return unless page.current?(session, load) && page.session == session.id

        page.reply("panel.notice", "session" => session.id, "message" => outcome.fetch("message"), "tone" => "warning")
      end

      # The retained outcome of an action whose result the page lost, under its original sequence; it never
      # runs again (TECH_STACK, "Panel protocol"). The snapshot comes first, so the answer reads against it.
      def status(page, payload)
        session = shown_session(payload)
        return reply_result(page, "action.result", payload, inactive_outcome) unless session

        command(page, session, "action.result", payload) do |context|
          request_id = payload["request_id"]
          queued = page.queued_action_outcome(session, request_id)
          next queued if queued

          sequence = PanelRequests.sequence(session, request_id)
          unknown = PanelRequests.forgotten?(session) ? FORGOTTEN : NOT_RECEIVED
          sequence ? retained_outcome(context, sequence) : unknown.merge("revision" => session.revision)
        end
      end

      # An expired outcome cannot say whether the change was kept, so it never reads as nothing written.
      def retained_outcome(context, sequence)
        outcome = API.outcome(:context => context, :request => { "sequence" => sequence })
        outcome["code"] == "request.outcome_unavailable" ? outcome.merge("effect" => "unknown") : outcome
      end

      # Selection, camera and the active Colour-by mode, for the Model the panel shows. A section may read
      # what the command changed, so a snapshot follows; the revision does not move, so nothing the page has
      # in flight goes stale.
      #
      # A refusal publishes no snapshot, because a section that refused with it would replace good data
      # with the same refusal.
      def view(page, payload)
        session = shown_session(payload)
        return reply_result(page, "view.result", payload, inactive_outcome) unless session

        command(page, session, "view.result", payload) do |context|
          API.view(:context => context, :name => payload["name"].to_s, :params => payload.fetch("params", {}))
        end
      end

      # Session and machine state for the Model the panel shows. A completed command is followed by a
      # snapshot, because a section may show what it changed; the revision does not move.
      def setup(page, payload)
        session = shown_session(payload)
        return reply_result(page, "setup.result", payload, inactive_outcome) unless session

        command(page, session, "setup.result", payload) do |context|
          NativeApproval.setup(context, payload["name"].to_s, payload.fetch("params", {}))
        end
      end

      def command(page, session, type, payload, mutation: false)
        load = page.load
        context = context_for(session)
        return unless page.current_load?(load)
        unless page.current?(session, load)
          return reply_result(page, type, payload, inactive_outcome(:mutation => mutation))
        end

        outcome = yield(context)
        return unless page.current?(session, load)

        if type == "action.result" || outcome.fetch("status") == "completed"
          page.publish_after_command(session, type, result_payload(payload, outcome))
        else
          reply_result(page, type, payload, outcome)
        end
      rescue *CONTRIBUTED_ERRORS => error
        raise if page.current?(session, load)

        Diagnostics.exception("panel_message", error)
      end

      # Read-only queries answer directly; they neither refresh the page nor consume a mutation sequence.
      def query(page, payload)
        session = shown_session(payload)
        outcome = if session
                    API.query(:context => context_for(session), :name => payload["name"].to_s,
                              :params => payload.fetch("params", {}))
                  else
                    inactive_outcome
                  end
        reply_result(page, "query.result", payload, outcome)
      end

      # Registered local file commands use their export grant without a mutation sequence or snapshot refresh.
      # The panel is a native client: it asks the user for a declared destination first (NativeApproval).
      def file_export(page, payload)
        session = shown_session(payload)
        outcome = if session
                    NativeApproval.file_export(context_for(session), payload["name"].to_s,
                                               payload.fetch("params", {}))
                  else
                    inactive_outcome
                  end
        reply_result(page, "file_export.result", payload, outcome)
      end

      # Export acts on the Model the panel shows, like an action, but it is the shell's command: it opens a
      # native destination dialog, so it never runs inside a Model operation.
      def export(page, type, payload)
        session = shown_session(payload)
        outcome = session ? export_request(type, payload, session) : inactive_outcome
        reply_result(page, "export.result", payload, outcome)
      end

      def export_request(type, payload, session)
        context = context_for(session)
        case type
        when "export.start"
          Export::Workflow.start(session, :context => context, :repairs => payload.fetch("repairs", []),
                                          :exporter => payload["exporter"],
                                          :request => -> {
                                                        { "sequence" => next_sequence(session),
                                                          "expected_revision" => session.revision }
                                                      })
        when "export.preflight" then with_exporters(API.export_preflight(:context => context))
        when "export.status"
          API.export_status(:context => context, :task_id => payload["task_id"], :part => payload["part"],
                            :cursor => payload["cursor"])
        when "export.cancel" then API.cancel_export(:context => context, :task_id => payload["task_id"])
        when "export.latest" then API.latest_export(:context => context)
        end
      end

      # The tab offers one Export button per declared exporter, so its preflight answer names them.
      def with_exporters(outcome)
        return outcome unless outcome["status"] == "completed" && outcome["value"].is_a?(Hash)

        outcome.merge("value" => outcome["value"].merge("exporters" => Export::Exporters.offered))
      end

      def run_development_script(path)
        @dialog.execute_script(File.read(path))
      rescue *CONTRIBUTED_ERRORS => error
        Diagnostics.exception("panel_development_script", error)
      end

      def reply_result(page, type, payload, outcome)
        page.reply(type, result_payload(payload, outcome))
      end

      def result_payload(payload, outcome)
        { "request_id" => payload["request_id"], "session" => payload["session"], "outcome" => outcome }
      end

      def set_preference(page, payload)
        Preferences.set(payload["key"], payload["value"], :scope => payload["scope"], :system => payload["system"])
        reply_preferences(page, payload, "completed", "Display preference saved.")
      rescue UserError => error
        reply_preferences(page, payload, "refused", error.message)
      end

      def reply_preferences(page, payload, status, message)
        page.reply("preferences.result", "request_id" => payload["request_id"], "status" => status,
                                         "message" => message, "preferences" => Preferences.snapshot)
      end

      # The panel's caller handle for a session, issued on first use and kept while the session lives.
      def context_for(session)
        @contexts ||= {}
        @contexts.delete_if { |id, _context| Sessions.find(id).nil? }
        @contexts[session.id] ||= API.connect(:session_id => session.id,
                                              :capabilities => %w[read view model_write setup export])
      end

      def next_sequence(session)
        @sequences ||= {}
        @sequences[session.id] = @sequences.fetch(session.id, 0) + 1
      end

      def publish(type, payload, dialog: @dialog)
        dialog.execute_script(PanelMessages.script(type, payload)) if dialog && @dialog.equal?(dialog)
      end

      def development_scripts
        @development_scripts ||= []
      end
    end
  end

  on_reset("panel") { Panel.reset_for_test }
end
