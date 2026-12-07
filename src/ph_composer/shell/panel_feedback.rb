# frozen_string_literal: true

module PhComposer
  # The feedback form works without a Model. Replies belong to the page that started the request.
  module PanelFeedback
    MESSAGES = %w[feedback.context feedback.submit feedback.cancel feedback.mailto].freeze

    module_function

    # Keep one opening request for the page that was shown, even if it has yet to start.
    def open(page, incident, ready:)
      @opening = [page, { "incident" => incident }]
      open_queued(page) if ready
    end

    def open_queued(page)
      return unless @opening && @opening.first.equal?(page)

      _page, payload = @opening
      @opening = nil
      page.reply("feedback.open", payload)
    end

    def close
      @opening = nil
      Feedback.cancel
    end

    def route(page, type, payload)
      case type
      when "feedback.context" then page.reply("feedback.context", Feedback.context(payload))
      when "feedback.submit" then Feedback.submit(payload) { |answer| page.reply("feedback.result", answer) }
      when "feedback.cancel" then cancel(payload["request_id"])
      when "feedback.mailto" then open_email(page, payload)
      end
    rescue CodedError => error
      reply_error(page, type, payload["request_id"], "refused", error.code, error.message)
    rescue StandardError => error
      Diagnostics.incident("panel_feedback", error)
      reply_error(page, type, payload["request_id"], "failed", "unavailable",
                  "Could not complete the feedback request. Try again or copy your message.")
    end

    def cancel(request_id)
      return unless request_id.is_a?(String) && request_id.ascii_only? && Feedback::REQUEST_ID.match?(request_id)

      Feedback.cancel(request_id)
    end

    def open_email(page, payload)
      return if UI.openURL(Feedback.mailto_url(payload))

      page.reply("panel.failure", "message" => "Could not open your email app. Copy your feedback instead.")
    end

    def reply_error(page, type, request_id, status, code, message)
      if %w[feedback.context feedback.submit].include?(type)
        page.reply("feedback.result", "request_id" => request_id, "status" => status,
                                      "code" => code, "message" => message)
      else
        page.reply("panel.failure", "message" => message)
      end
    end
  end
end
