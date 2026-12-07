# frozen_string_literal: true

require "json"
require "uri"

module PhComposer
  # A user-triggered shell request. The draft belongs to the panel, and the relay response never
  # supplies text to display. Neither composing nor sending feedback needs an open Model.
  module Feedback
    module Config
      # Forks can set ENDPOINT to their own HTTPS relay or nil to disable direct submission.
      ENDPOINT = "https://feedback.bldgtyp.com/v1/submit"
      TARGET_LABEL = "BLDGTYP"
      FALLBACK_EMAIL = "phtools@bldgtyp.com"
    end

    CATEGORIES = { "general" => "General", "bug" => "Bug", "idea" => "Idea", "question" => "Question" }.freeze
    ACTIVE_TABS = %w[climate overview programs assemblies windows thermal_bridges
                     mechanical library export setup].freeze
    MAX_MESSAGE_LENGTH = 10_000
    MAX_DIAGNOSTICS_BYTES = 256 * 1024
    MAX_BODY_BYTES = 320 * 1024
    MAX_RESPONSE_BYTES = 1_024
    EMAIL_ATOM = /\A[a-zA-Z0-9!\#$%&'*+\/=?^_`{|}~-]+\z/.freeze
    DOMAIN_LABEL = /\A[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\z/.freeze
    REQUEST_ID = /\A[a-zA-Z0-9:_-]{1,96}\z/.freeze
    RECEIPT_ID = /\Afb_[0-9a-f]{24}\z/.freeze
    # The whitespace recognized by the relay's String.trim, including nonbreaking spaces.
    BLANK = /\A[\t\n\v\f\r \u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]*\z/.freeze
    OMIT_DIAGNOSTICS = "The diagnostic report is too large to send. Uncheck it and try again."
    UNAVAILABLE = "Could not reach the feedback service. Check your connection and try again, or copy your message."

    Attempt = Struct.new(:request_id, :transport, :reply, keyword_init: true)

    # The host calls back on the main thread and has no timeout of its own. Keep the request alive
    # until it settles, and clear it before cancelling so a late callback cannot deliver an answer.
    class NativeTransport
      TIMEOUT_SECONDS = 15

      def start(body, headers, &reply)
        request = Sketchup::Http::Request.new(Config::ENDPOINT, Sketchup::Http::POST)
        @request = request
        request.headers = headers
        request.body = body
        @deadline = now + TIMEOUT_SECONDS
        @timer = UI.start_timer(TIMEOUT_SECONDS, false) do
          next unless @request.equal?(request)

          cancel
          reply.call(:timeout, nil)
        end
        request.start do |answered, response|
          next unless @request.equal?(answered)

          if now >= @deadline
            cancel
            reply.call(:timeout, nil)
          else
            clear
            reply.call(*response_data(response))
          end
        end
      end

      def cancel
        request = @request
        clear
        request&.cancel
      rescue StandardError
        # Cancellation is best effort. Any later answer is ignored.
        nil
      end

      private

      def clear
        timer = @timer
        @request = @timer = @deadline = nil
        CoalescedTimer.stop(timer)
      rescue StandardError
        nil
      end

      def response_data(response)
        status = response.status_code
        body = response.body if status == 200 || status == 202
        [status, body]
      rescue StandardError
        [nil, nil]
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end

    class << self
      def context(payload)
        about = submission_context(payload)
        @preview_id = nil
        preview = if payload["preview"].equal?(true)
                    report = SupportReport.capture(:incident => about["incident"])
                    @preview_id = report.fetch("capture_id")
                    report
                  end
        { "request_id" => correlation_id(payload), "about" => about, "target_label" => Config::TARGET_LABEL,
          "fallback_email" => Config::FALLBACK_EMAIL, "preview_capture" => preview }
      end

      # A new correlation ID gets one result. Replaying the pending ID waits for its original result.
      # An injected transport follows NativeTransport's start(body, headers) and cancel contract.
      def submit(payload, transport: NativeTransport.new, &reply)
        request_id = correlation_id(payload)
        unless request_id
          return reply.call(result(nil, "refused", "invalid_request", "Open the feedback form and try again."))
        end
        return if @pending&.request_id == request_id

        if @pending
          return reply.call(result(request_id, "refused", "busy", "Feedback is already being sent."))
        end

        begin
          encoded = encode_submission(payload)
        rescue CodedError => error
          return reply.call(result(request_id, "refused", error.code, error.message))
        end

        attempt = Attempt.new(:request_id => request_id, :transport => transport, :reply => reply)
        @pending = attempt
        start_transport(attempt, encoded)
      end

      # A panel can abandon its pending request. The relay could already have accepted it.
      # With no ID, closing the panel also invalidates the preview.
      def cancel(request_id = nil)
        @preview_id = nil if request_id.nil?
        attempt = @pending
        return unless attempt && (request_id.nil? || request_id == attempt.request_id)

        @pending = nil
        attempt.transport.cancel
      end

      def mailto_url(payload)
        category = CATEGORIES.fetch(category_key(payload["category"]))
        message = feedback_text(payload["message"])
        tab = active_tab(payload["active_tab"])
        body = message.gsub(/\r\n?|\n/, "\r\n")
        body += "\r\n\r\nActive tab: #{tab}" if tab
        query = URI.encode_www_form("subject" => "[#{EXTENSION_NAME} #{VERSION} | #{category}]", "body" => body)
        "mailto:#{Config::FALLBACK_EMAIL}?#{query.gsub('+', '%20')}"
      end

      private

      def correlation_id(payload)
        value = payload["request_id"]
        value if value.is_a?(String) && value.valid_encoding? && REQUEST_ID.match?(value)
      end

      def category_key(value)
        key = value.nil? ? "general" : value
        return key if CATEGORIES.key?(key)

        raise CodedError.new("invalid_category", "Choose a feedback category.")
      end

      def feedback_text(value)
        text = utf8_text(value)
        if !text || BLANK.match?(text) || text.length > MAX_MESSAGE_LENGTH
          raise CodedError.new("invalid_message", "Enter a message between 1 and 10,000 characters.")
        end

        text
      end

      def utf8_text(value)
        return unless value.is_a?(String)

        text = value.dup.force_encoding(Encoding::UTF_8)
        text if text.valid_encoding? && !text.include?("\0")
      end

      def reply_mailbox(value)
        return nil if value.nil? || value == ""
        return value if valid_mailbox?(value)

        raise CodedError.new("invalid_email", "Enter a single email address or leave it blank.")
      end

      def valid_mailbox?(value)
        return false unless value.is_a?(String) && value.ascii_only? && value.bytesize <= 254
        return false if value.match?(/[\r\n]/)

        local, domain, extra = value.split("@", -1)
        return false if !domain || extra || local.empty? || local.bytesize > 64

        labels = domain.split(".", -1)
        labels.length >= 2 && labels.all?(DOMAIN_LABEL) && local.split(".", -1).all?(EMAIL_ATOM)
      end

      def active_tab(value)
        return value if value.nil? || ACTIVE_TABS.include?(value)

        raise CodedError.new("invalid_context", "Open the feedback form again to refresh the active tab.")
      end

      def incident(value)
        return value if value.nil? || (value.is_a?(String) && value.ascii_only? && Diagnostics::INCIDENT.match?(value))

        raise CodedError.new("invalid_context", "Open the feedback form again to refresh the incident reference.")
      end

      def submission_context(payload)
        about = SupportReport.about
        host = about.fetch("host")
        { "product" => EXTENSION_NAME, "version" => about.fetch("version"), "build" => about.fetch("build"),
          "commit" => about.fetch("commit"), "sketchup" => host.fetch("sketchup"), "platform" => host.fetch("platform"),
          "ruby" => host.fetch("ruby"), "supported_host" => host.fetch("supported"),
          "active_tab" => active_tab(payload["active_tab"]), "incident" => incident(payload["incident"]) }
      end

      def diagnostics(payload)
        consent = payload["include_diagnostics"]
        return nil if consent.nil? || consent.equal?(false)

        capture_id = payload["capture_id"]
        report = SupportReport.text(capture_id) if consent.equal?(true) && @preview_id && capture_id == @preview_id
        text = utf8_text(report)
        if text.nil? || text.empty?
          raise CodedError.new("diagnostics_preview_required", "Preview the diagnostic report again or uncheck it.")
        end
        raise CodedError.new("diagnostics_too_large", OMIT_DIAGNOSTICS) if text.bytesize > MAX_DIAGNOSTICS_BYTES

        text
      end

      def encode_submission(payload)
        unless Config::ENDPOINT
          raise CodedError.new("disabled", "Direct feedback is disabled. Copy your message or open your email app.")
        end

        body = JSON.generate("schema_version" => 1, "category" => category_key(payload["category"]),
                             "message" => feedback_text(payload["message"]),
                             "reply_to" => reply_mailbox(payload["reply_to"]),
                             "context" => submission_context(payload), "diagnostics" => diagnostics(payload))
        raise CodedError.new("diagnostics_too_large", OMIT_DIAGNOSTICS) if body.bytesize > MAX_BODY_BYTES

        body
      end

      def start_transport(attempt, body)
        headers = { "Content-Type" => "application/json", "Accept" => "application/json",
                    "X-PH-Composer-Version" => VERSION }
        started = attempt.transport.start(body, headers) do |status, response|
          settle(attempt, status, response)
        end
        fail_start(attempt) unless started
      rescue StandardError
        fail_start(attempt)
      end

      def fail_start(attempt)
        return unless @pending.equal?(attempt)

        cancel(attempt.request_id)
        attempt.reply.call(result(attempt.request_id, "failed", "unavailable", UNAVAILABLE))
      end

      def settle(attempt, status, response)
        return unless @pending.equal?(attempt)

        @pending = nil
        attempt.reply.call(response_result(attempt.request_id, status, response))
      end

      def response_result(request_id, status, body)
        case status
        when 200, 202
          return result(request_id, "sent", "accepted", "Feedback sent. Thank you.") if accepted?(body)
        when 400
          return result(request_id, "failed", "rejected", "The feedback service could not accept this message.")
        when 429
          return result(request_id, "failed", "rate_limited", "The feedback service is busy. Wait before trying again.")
        when :timeout
          return result(request_id, "failed", "timeout", "The feedback service did not reply in time. " \
                                                         "It may already have received your message.")
        end
        result(request_id, "failed", "unavailable", UNAVAILABLE)
      end

      def accepted?(body)
        return false unless body.is_a?(String) && body.bytesize <= MAX_RESPONSE_BYTES

        text = utf8_text(body)
        return false unless text

        receipt = JSON.parse(text, :max_nesting => 3)
        return false unless receipt.is_a?(Hash) && receipt.size == 2 && receipt["ok"].equal?(true)

        id = receipt["id"]
        id.is_a?(String) && id.ascii_only? && RECEIPT_ID.match?(id)
      rescue JSON::ParserError
        false
      end

      def result(request_id, status, code, message)
        { "request_id" => request_id, "status" => status, "code" => code, "message" => message }
      end
    end
  end

  on_reset("feedback") { Feedback.cancel }
end
