# frozen_string_literal: true

require "json"
require "rubygems"

module PhComposer
  # Check for updates, from Help & Diagnostics: the one request PH-Composer sends that is not to this
  # computer, and only when the user clicks. It is one plain GET to a fixed address with no identifier,
  # no Model data, no installed version and no headers of its own. The comparison happens here, against
  # this build's VERSION. Every link the answer offers is an address of this file. The response adds only
  # the version it named, once that has the form of one: the download is then the build that was checked,
  # and not one published since.
  #
  # SketchUp's request has no timeout of its own, and cancelling one delivers no callback
  # (context/SKETCHUP_HOST_BEHAVIOR.md, "Outbound HTTP"), so the check owns both: a timer cancels an
  # unanswered request and answers "could not check" itself. The request is held until it answers or is
  # cancelled, and one check runs at a time.
  module UpdateCheck
    URL = "https://ph-composer.com/latest.json"
    RELEASES_URL = "https://github.com/ph-composer/ph-composer-skp/releases"
    LINKS = {
      "download" => ["Download", "#{RELEASES_URL}/download/v%<version>s/ph_composer.rbz"],
      "notes" => ["Release notes", "#{RELEASES_URL}/tag/v%<version>s"],
      "releases" => ["Open releases page", RELEASES_URL]
    }.freeze
    TIMEOUT_SECONDS = 15
    # The answer is a few dozen bytes; a body this large is not the file this check reads.
    MAX_BODY_BYTES = 65_536
    # Contract section 1 of the release packet: MAJOR.MINOR.PATCH with an optional aN, bN or rcN.
    VERSION_SCHEME = /\A(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:(?:a|b|rc)[1-9]\d*)?\z/.freeze

    # Years a SketchUp version can have. Anything else in the file's `oldest_sketchup` is ignored.
    SKETCHUP_YEARS = (2026..2099).freeze

    # What the window shows. `outcome` is checking, newest, available, needs_sketchup or unavailable; `links`
    # names entries of LINKS, and `version` is the published build they open.
    Answer = Struct.new(:outcome, :message, :links, :version, keyword_init: true) do
      def payload
        { "outcome" => outcome, "message" => message,
          "links" => links.map { |name| { "name" => name, "label" => LINKS.fetch(name).first } } }
      end
    end
    # Shown from the click until the answer arrives.
    CHECKING = Answer.new(:outcome => "checking", :message => "Checking for updates…", :links => []).freeze
    UNAVAILABLE = Answer.new(:outcome => "unavailable", :message => "Could not check. Open the releases page.",
                             :links => %w[releases]).freeze

    class << self
      # Starts a check unless one is already running, and calls `on_answer` once with its Answer: later,
      # from the host's callback or the timeout, or at once if the request cannot be started.
      def start(&on_answer)
        return false if running?

        @answer = nil
        @on_answer = on_answer
        @request = Sketchup::Http::Request.new(URL, Sketchup::Http::GET)
        request = @request
        @deadline = now + TIMEOUT_SECONDS
        @timer = UI.start_timer(TIMEOUT_SECONDS, false) { timed_out(request) }
        raise InternalError, "SketchUp did not start the update request" unless request.start do |answered, response|
          received(answered, response)
        end

        true
      rescue StandardError => error
        Diagnostics.exception("update_check", error)
        settle(UNAVAILABLE)
        false
      end

      def running?
        !@request.nil?
      end

      # Stops a running check without answering, and forgets the last answer, as when its window closes.
      def cancel
        request = @request
        clear
        @answer = nil
        request&.cancel
      end

      # The answer for a response: newest, available, needs_sketchup or unavailable. Any status but 200, a
      # body that is not the expected JSON, or a version outside the scheme reads as "could not check". A build
      # that needs a later SketchUp than this one is named and never offered.
      def answer(status_code, body, installed: VERSION)
        latest = published(status_code, body)
        return UNAVAILABLE unless latest

        version = latest.fetch("version")
        return newest(installed) unless Gem::Version.new(version) > Gem::Version.new(installed)

        oldest = oldest_sketchup(latest)
        return needs_sketchup(version, oldest, installed) if oldest && HostVersions.older_than?(oldest)

        Answer.new(:outcome => "available", :message => "#{version} is available. You have #{installed}.",
                   :links => %w[download notes], :version => version)
      end

      # The address of a link the last answer offered. Any other name is refused, so a build that needs a later
      # SketchUp has no download, whatever the page asks for.
      def link_url(name)
        raise UserError, "That link is not one Help & Diagnostics offers." unless @answer&.links&.include?(name)

        format(LINKS.fetch(name).last, :version => @answer.version)
      end

      private

      def newest(installed)
        Answer.new(:outcome => "newest", :message => "You have the newest build, #{installed}.", :links => [])
      end

      def needs_sketchup(version, oldest, installed)
        Answer.new(:outcome => "needs_sketchup", :links => %w[notes], :version => version,
                   :message => "#{version} is available, but it needs SketchUp #{oldest} or newer. " \
                               "Keep #{installed} in this SketchUp.")
      end

      # The oldest SketchUp the published build supports, or nil when the file does not say so in a form this
      # build knows. The build is then offered as before the field existed.
      def oldest_sketchup(latest)
        year = latest["oldest_sketchup"]
        year.is_a?(Integer) && SKETCHUP_YEARS.cover?(year) ? year : nil
      end

      # The published file as a Hash with a version in the release scheme, or nil.
      def published(status_code, body)
        return nil unless status_code == 200 && body.is_a?(String) && body.bytesize <= MAX_BODY_BYTES

        # JSON is UTF-8; Ruby's parser lets an invalid byte through inside a string it never reads.
        text = body.dup.force_encoding(Encoding::UTF_8)
        return nil unless text.valid_encoding?

        latest = JSON.parse(text)
        return nil unless latest.is_a?(Hash) && latest["schema"].eql?(1)

        version = latest["version"]
        version.is_a?(String) && VERSION_SCHEME.match?(version) ? latest : nil
      rescue JSON::ParserError
        nil
      end

      # A timer can run late on a busy main thread, so an answer after the deadline is refused here too.
      def received(request, response)
        return unless request.equal?(@request)
        return settle(UNAVAILABLE) if now > @deadline

        settle(answer(response.status_code, response.body))
      rescue StandardError => error
        Diagnostics.exception("update_check", error)
        settle(UNAVAILABLE)
      end

      def timed_out(request)
        return unless request.equal?(@request)

        request.cancel
        settle(UNAVAILABLE)
      end

      # Answers once: the request and the timer go first, so a late callback or timer finds nothing.
      def settle(answer)
        on_answer = @on_answer
        clear
        @answer = answer
        on_answer&.call(answer)
      end

      def clear
        CoalescedTimer.stop(@timer)
        @timer = nil
        @deadline = nil
        @request = nil
        @on_answer = nil
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end

  on_reset("update_check") { UpdateCheck.cancel }
end
