# frozen_string_literal: true

require_relative "../test_helper"

class FeedbackTest < PhComposerTestCase
  Feedback = PhComposer::Feedback
  SupportReport = PhComposer::SupportReport
  Request = Sketchup::Http::Request
  Transport = Feedback::NativeTransport
  RECEIPT = '{"ok":true,"id":"fb_0123456789abcdef01234567"}'
  DRAFT = { "request_id" => "feedback:1", "category" => "bug", "message" => "  A note about feedback.\n",
            "reply_to" => "reader+reply@example.com", "active_tab" => "assemblies", "incident" => "PHC-3FA9C1" }.freeze

  def setup
    super
    @answers = []
    PhComposer::Diagnostics.path_override = File.join(@agent_home, "feedback.log")
  end

  def test_default_context_and_submission_use_only_the_build_and_host_allowlist
    about = SupportReport.about.merge("manifest" => "secret-manifest", "log" => { "path" => "secret-log" },
                                      "leftover" => { "files" => ["secret-file"] }, "model" => "secret-model")
    about.fetch("host")["username"] = "secret-user"
    expected_context = { "product" => "PH-Composer", "version" => PhComposer::VERSION, "build" => "development",
                         "commit" => nil, "sketchup" => "26.0.0", "platform" => "macOS", "ruby" => RUBY_VERSION,
                         "supported_host" => true, "active_tab" => "assemblies", "incident" => "PHC-3FA9C1" }
    Sketchup.stub(:active_model, -> { flunk "Feedback read the active Model" }) do
      SupportReport.stub(:about, about) do
        context = Feedback.context(DRAFT)
        assert_equal({ "request_id" => "feedback:1", "about" => expected_context, "target_label" => "BLDGTYP",
                       "fallback_email" => "phtools@bldgtyp.com", "preview_capture" => nil }, context)
        assert_empty Request.instances
        submit(DRAFT)
      end
    end

    request = Request.instances.fetch(0)
    assert_equal "https://feedback.bldgtyp.com/v1/submit", request.url
    assert_equal Sketchup::Http::POST, request.method
    assert_equal({ "Content-Type" => "application/json", "Accept" => "application/json",
                   "X-PH-Composer-Version" => PhComposer::VERSION }, request.headers)
    assert_equal({ "schema_version" => 1, "category" => "bug", "message" => DRAFT.fetch("message"),
                   "reply_to" => "reader+reply@example.com", "context" => expected_context, "diagnostics" => nil },
                 JSON.parse(request.body))
    assert_empty @answers

    request.respond(202, RECEIPT)

    assert_equal [{ "request_id" => "feedback:1", "status" => "sent", "code" => "accepted",
                    "message" => "Feedback sent. Thank you." }], @answers
    assert_nil timer_id
  end

  def test_validation_refusals_start_no_transport_and_echo_no_draft_content
    [{ "message" => "\t\u00A0\uFEFF" }, { "message" => "\xFF".b }, { "message" => "secret\0text" },
     { "message" => "🙂" * 10_001 }, { "message" => nil }].each do |changes|
      assert_refused("invalid_message", DRAFT.merge(changes))
    end
    ["victim@example.com\r\nBcc: other@example.com", "\r\n", "a..b@example.com", "a@b.example.", "a@-b.example",
     "Person <a@b.example>", "a@b.example,c@d.example", "é@example.com", "#{'a' * 65}@example.com"].each do |mail|
      assert_refused("invalid_email", DRAFT.merge("reply_to" => mail))
    end
    assert_refused("invalid_category", DRAFT.merge("category" => "other"))
    assert_refused("invalid_context", DRAFT.merge("active_tab" => "Client secret information"))
    assert_refused("invalid_context", DRAFT.merge("incident" => "PHC-3fa9c1"))
    assert_refused("invalid_request", DRAFT.merge("request_id" => "someone@example.com"))
    assert_nil @answers.last.fetch("request_id")
    refute_includes JSON.generate(@answers), "example.com"
    assert_nil timer_id
  end

  def test_no_diagnostics_are_read_without_explicit_opt_in_even_with_a_preview_id
    capture = Feedback.context(DRAFT.merge("preview" => true)).fetch("preview_capture")

    SupportReport.stub(:text, ->(*) { flunk "Feedback read diagnostics without consent" }) do
      submit(DRAFT.merge("category" => nil, "reply_to" => "", "include_diagnostics" => false,
                         "capture_id" => capture.fetch("capture_id")))
    end

    body = JSON.parse(Request.instances.fetch(0).body)
    assert_equal "general", body.fetch("category")
    assert_nil body.fetch("reply_to")
    assert_nil body.fetch("diagnostics")
  end

  def test_a_report_from_help_or_an_old_preview_does_not_authorize_attachment
    elsewhere = SupportReport.capture.fetch("capture_id")
    opted_in = DRAFT.merge("include_diagnostics" => true)
    assert_refused("diagnostics_preview_required", opted_in.merge("capture_id" => elsewhere))
    first = Feedback.context(DRAFT.merge("preview" => true)).fetch("preview_capture").fetch("capture_id")
    second = Feedback.context(DRAFT.merge("preview" => true)).fetch("preview_capture").fetch("capture_id")
    assert_refused("diagnostics_preview_required", opted_in.merge("capture_id" => first))
    invalid_consent = opted_in.merge("capture_id" => second, "include_diagnostics" => "true")
    assert_refused("diagnostics_preview_required", invalid_consent)

    SupportReport.capture
    SupportReport.stub(:capture, ->(*) { flunk "Send silently captured a new report" }) do
      assert_refused("diagnostics_preview_required", opted_in.merge("capture_id" => second))
    end
  end

  def test_feedback_context_previews_the_actual_report_for_the_selected_incident
    preview = Feedback.context(DRAFT.merge("preview" => true)).fetch("preview_capture")
    assert_includes preview.fetch("text"), "Incident: PHC-3FA9C1"
    assert_equal SupportReport.text(preview.fetch("capture_id")), preview.fetch("text")

    submit(DRAFT.merge("include_diagnostics" => true, "capture_id" => preview.fetch("capture_id")))

    assert_equal preview.fetch("text").b, JSON.parse(Request.instances.fetch(0).body).fetch("diagnostics").b
  end

  def test_an_attachment_at_its_byte_limit_fits_with_a_multibyte_message_and_preserves_preview_bytes
    line = JSON.generate("event" => "panel_diagnostic", "extension_version" => "0.2.0a1", "section" => "assemblies",
                         "error_class" => "TypeError", "timestamp" => "2026-12-07T15:00:00Z",
                         "frames" => ["a" * 100]) + "\n"
    report = report_bytes(line, Feedback::MAX_DIAGNOSTICS_BYTES)
    message = "🙂" * 8_000
    preview = preview_and_send(report, message)

    body = Request.instances.fetch(0).body
    assert_operator body.bytesize, :<=, Feedback::MAX_BODY_BYTES
    decoded = JSON.parse(body)
    assert_equal message, decoded.fetch("message")
    assert_equal preview.fetch("text").b, decoded.fetch("diagnostics").b
    assert_equal Feedback::MAX_DIAGNOSTICS_BYTES, decoded.fetch("diagnostics").bytesize
    Request.instances.fetch(0).respond(202, RECEIPT)
    assert_equal "sent", @answers.last.fetch("status")
  end

  def test_full_capture_and_final_json_are_checked_separately_and_can_be_retried_without_diagnostics
    line = "{\"event\":\"test\"}\n"
    preview_and_send(report_bytes(line, Feedback::MAX_DIAGNOSTICS_BYTES + 1), "Draft")
    assert_equal "diagnostics_too_large", @answers.last.fetch("code")
    assert_empty Request.instances

    message = "🙂" * Feedback::MAX_MESSAGE_LENGTH
    preview_and_send(report_bytes(line, Feedback::MAX_DIAGNOSTICS_BYTES), message)
    assert_equal %w[refused diagnostics_too_large], @answers.last.values_at("status", "code")
    assert_includes @answers.last.fetch("message"), "Uncheck it and try again"
    assert_empty Request.instances

    submit(DRAFT.merge("message" => message, "include_diagnostics" => false))
    decoded = JSON.parse(Request.instances.fetch(0).body)
    assert_equal message, decoded.fetch("message")
    assert_nil decoded.fetch("diagnostics")
  end

  def test_mailto_keeps_the_fixed_recipient_and_escapes_subject_body_and_line_breaks
    message = "Hello + help?\n&bcc=someone@example.com#🙂"
    url = Feedback.mailto_url(DRAFT.merge("message" => message))

    address, query = url.split("?", 2)
    assert_equal "mailto:phtools@bldgtyp.com", address
    refute_match(/[+\r\n]/, query)
    assert_equal({ "subject" => "[PH-Composer #{PhComposer::VERSION} | Bug]",
                   "body" => "Hello + help?\r\n&bcc=someone@example.com#🙂\r\n\r\nActive tab: assemblies" },
                 URI.decode_www_form(query).to_h)
    assert_empty Request.instances
    assert_empty UI.opened_urls
  end

  def test_forks_can_disable_the_relay_and_keep_the_email_fallback
    config = Feedback::Config
    endpoint = config.send(:remove_const, :ENDPOINT)
    config.const_set(:ENDPOINT, nil)

    assert_refused("disabled", DRAFT)
    assert_match(/\Amailto:phtools@bldgtyp.com\?/, Feedback.mailto_url(DRAFT))
  ensure
    config.send(:remove_const, :ENDPOINT)
    config.const_set(:ENDPOINT, endpoint)
  end

  def test_only_a_200_or_202_with_the_expected_receipt_is_success
    invalid = [[200, "not JSON"], [202, '{"ok":true,"id":"secret-provider"}'], [202, "{\"ok\":false,\"id\":null}"],
               [202, RECEIPT.sub("true", "1")], [202, RECEIPT.sub("}", ',"provider":"secret-provider"}')],
               [202, RECEIPT + " " * Feedback::MAX_RESPONSE_BYTES], [202, "{\"ok\":true,\"id\":\"\xFF\"}".b],
               [202, '{"ok":true,"id":"\udc00"}'],
               [201, RECEIPT], [302, RECEIPT], [503, "secret-provider"], [0, "secret-provider"]]
    invalid.each do |status, body|
      submit(DRAFT)
      Request.instances.last.respond(status, body)
      assert_equal %w[failed unavailable], @answers.last.values_at("status", "code")
    end
    [[400, "rejected"], [429, "rate_limited"], [200, "accepted"]].each do |status, code|
      submit(DRAFT)
      Request.instances.last.respond(status, RECEIPT)
      assert_equal code, @answers.last.fetch("code")
    end
    refute_includes JSON.generate(@answers), "secret-provider"
    refute_includes JSON.generate(@answers), "fb_0123456789abcdef01234567"
  end

  def test_native_start_refusal_and_timeout_both_settle_and_allow_retry
    Request.start_result = false
    submit(DRAFT)
    assert_equal %w[failed unavailable], @answers.last.values_at("status", "code")
    assert_nil timer_id

    Request.start_result = true
    submit(DRAFT)
    request = Request.instances.last
    assert UI.run_timer(timer_id)
    assert_equal Sketchup::Http::STATUS_CANCELED, request.status
    assert_equal %w[failed timeout], @answers.last.values_at("status", "code")
    assert_nil timer_id
    assert_equal 2, @answers.length
  end

  def test_an_answer_after_its_deadline_times_out_even_if_the_timer_has_not_run
    clock = 100.0
    transport = Transport.new
    transport.stub(:now, -> { clock }) do
      submit(DRAFT, :transport => transport)
      clock += Transport::TIMEOUT_SECONDS
      Request.instances.last.respond(202, RECEIPT)
    end
    assert_equal %w[failed timeout], @answers.last.values_at("status", "code")
    assert_nil timer_id
  end

  def test_cancel_ignores_late_native_callbacks_and_keeps_the_next_request_running
    submit(DRAFT)
    request = Request.instances.last
    old_callback = request.instance_variable_get(:@callback)
    old_timer = UI.instance_variable_get(:@timers).find { |timer| timer.id == timer_id }.block
    Feedback.cancel("unknown:2")
    assert_equal Sketchup::Http::STATUS_PENDING, request.status
    Feedback.cancel(DRAFT.fetch("request_id"))
    assert_equal Sketchup::Http::STATUS_CANCELED, request.status
    assert_nil timer_id

    submit(DRAFT.merge("request_id" => "feedback:2"))
    old_callback.call(request, Sketchup::Http::Response.new(:status_code => 202, :body => RECEIPT))
    old_timer.call
    assert_empty @answers

    Request.instances.last.respond(202, RECEIPT)
    assert_equal [["feedback:2", "sent"]], @answers.map { |answer| answer.values_at("request_id", "status") }
    assert_nil timer_id
  end

  def test_injected_transport_holds_one_request_and_never_answers_the_same_request_twice
    fake = Class.new do
      attr_reader :reply, :calls

      def start(_body, _headers, &reply)
        @calls = (@calls || 0) + 1
        @reply = reply
        true
      end

      def cancel; end
    end.new
    submit(DRAFT, :transport => fake)
    submit(DRAFT, :transport => fake)
    submit(DRAFT.merge("request_id" => "feedback:2"), :transport => fake)
    assert_equal 1, fake.calls
    assert_empty Request.instances
    fake.reply.call(202, RECEIPT)
    fake.reply.call(503, "ignored")
    assert_equal [%w[feedback:2 refused busy], %w[feedback:1 sent accepted]],
                 @answers.map { |answer| answer.values_at("request_id", "status", "code") }
  end

  private

  def submit(payload, **options)
    Feedback.submit(payload, **options) { |answer| @answers << answer }
  end

  def assert_refused(code, payload)
    submit(payload)
    assert_equal ["refused", code], @answers.last.values_at("status", "code")
    assert_empty Request.instances
  end

  # A support report header followed by JSON lines. Fill the final line to reach the requested size.
  def report_bytes(line, bytes)
    header = "PH-Composer support report\nReport format: 1\n\n--- log ---\n"
    count, remainder = (bytes - header.bytesize).divmod(line.bytesize)
    header + line * (count - 1) + line.chomp + " " * remainder + "\n"
  end

  def preview_and_send(report, message)
    capture = { "capture_id" => "near-limit", "captured_at" => "2026-12-07T15:00:00Z", "text" => report }
    preview = SupportReport.stub(:capture, capture) do
      Feedback.context(DRAFT.merge("preview" => true)).fetch("preview_capture")
    end
    SupportReport.stub(:text, ->(id) { report if id == capture.fetch("capture_id") }) do
      submit(DRAFT.merge("message" => message, "include_diagnostics" => true,
                         "capture_id" => capture.fetch("capture_id")))
    end
    preview
  end

  def timer_id
    UI.timer_intervals.key(Transport::TIMEOUT_SECONDS)
  end
end
