# frozen_string_literal: true

require "securerandom"
require "time"

module PhComposer
  # What Help & Diagnostics shows and what a support report holds (context/TECH_STACK.md, "Help &
  # Diagnostics"). Every value here is read when asked for: nothing starts Python, opens a listener,
  # reads a Model or writes anything.
  #
  # A report is one plain-text capture: a header a maintainer reads, then the newest log lines, each
  # rebuilt from the fields the log accepts. The capture is built once and kept under its id, so the
  # preview, the copy and the saved file are the same bytes.
  module SupportReport
    FORMAT = 1
    MAX_LOG_BYTES = 256 * 1024
    MAX_PROBLEMS = 20
    SUPPORTED_MACOS_MAJOR = 26
    SUPPORTED_TEXT = "SketchUp 2026 on macOS"
    OMITTED = "Model geometry and names, file paths, library contents, request and response data, " \
              "screenshots, tokens, environment variables and project data"
    # What a problem line says, by the event that recorded it; the event name itself stays in the log.
    PROBLEMS = [
      [/\Aoperation_failed\z/, "An edit or read could not be completed"],
      [/\Apanel_message\z/, "The panel could not complete a request"],
      [/\Apanel_/, "The panel could not show part of a page"],
      [/\Aexport_/, "Export could not finish"],
      [/\Aextension_load_failed\z/, "PH-Composer did not load"]
    ].freeze
    OTHER_PROBLEM = "An internal error was recorded"
    MAX_LEFTOVER_FILES = 20
    # A leftover file is named only when its relative path is plain words, dots, dashes and slashes.
    LEFTOVER_NAME = %r{\A[\w-]+(?:\.[\w-]+)*(?:/[\w-]+(?:\.[\w-]+)*)*\z}.freeze
    LEFTOVER_TEXT = "These files are left from an older build and were not loaded. To remove them, uninstall " \
                    "PH-Composer in Extension Manager, restart SketchUp and install it again."

    module_function

    # Version, build, host and log health, as the window's first view shows them.
    def about
      { "version" => VERSION, "build" => BuildIdentity.build, "development" => BuildIdentity.development?,
        "commit" => BuildIdentity.commit, "manifest" => BuildIdentity.manifest, "host" => host,
        "log" => Diagnostics.health, "leftover" => leftover }
    end

    # The foundation files this load skipped as left from an older build, or nil when there were none: how
    # many, the first MAX_LEFTOVER_FILES plain relative paths, and the sentence that says what to do.
    def leftover
      skipped = BuildIdentity.leftover_files
      return nil if skipped.empty?

      { "count" => skipped.length, "files" => skipped.grep(LEFTOVER_NAME).first(MAX_LEFTOVER_FILES),
        "text" => LEFTOVER_TEXT }
    end

    def host
      version = Sketchup.version.to_s
      major = version.split(".").first.to_i
      platform = Sketchup.platform == :platform_osx ? "macOS" : "Windows"
      { "sketchup" => version, "platform" => platform, "ruby" => RUBY_VERSION,
        "supported" => platform == "macOS" && major == SUPPORTED_MACOS_MAJOR, "supported_text" => SUPPORTED_TEXT }
    end

    # The newest failures the log holds, newest first, each by its time, words and incident reference.
    def problems
      records = log_lines.first.filter_map { |line| parse(line) }
      records.select { |record| record["severity"] == "error" }.last(MAX_PROBLEMS).reverse.map do |record|
        { "time" => record["timestamp"], "label" => problem_label(record["event"].to_s),
          "incident" => record["incident"] }
      end
    end

    # A new capture, kept under its id until the next one replaces it.
    def capture(incident: nil)
      lines, omitted, unreadable, discarded = log_lines
      id = SecureRandom.hex(8)
      captured_at = Time.now.utc.iso8601
      text = header(captured_at, incident, lines, [omitted, discarded], unreadable).join("\n") + "\n--- log ---\n" +
             lines.join
      @capture = { "capture_id" => id, "captured_at" => captured_at, "text" => text }.freeze
    end

    # The bytes a capture id names, or nil when that capture is no longer the current one.
    def text(capture_id)
      @capture && @capture["capture_id"] == capture_id ? @capture["text"] : nil
    end

    def reset_for_test
      @capture = nil
    end

    # Sanitized lines; how many earlier ones the size limit left out; the read error's class when the files
    # could not be read, in which case this session's in-memory lines stand in; and how many lines were not
    # readable records. This session's lines that never reached the file are merged in by time, so a failure
    # that could not be written still shows after writing recovers, and the merge is bounded again.
    def log_lines
      disk, omitted = Diagnostics.recent_lines(MAX_LOG_BYTES)
      written = disk.to_h { |line| [line, true] }
      unwritten = Diagnostics.tail.reject { |line| written[line] }
      merged = (disk + unwritten).each_with_index.sort_by { |line, index| [time(line), index] }.map(&:first)
      kept, trimmed = newest(merged)
      sanitize(kept).insert(1, omitted + trimmed).insert(2, nil)
    rescue StandardError => error
      sanitize(Diagnostics.tail).insert(1, 0).insert(2, error.class.name)
    end

    # The newest lines within MAX_LOG_BYTES, and how many older ones that left out.
    def newest(lines)
      kept = []
      total = 0
      lines.reverse_each do |line|
        break if total + line.bytesize > MAX_LOG_BYTES

        kept.unshift(line)
        total += line.bytesize
      end
      [kept, lines.length - kept.length]
    end

    # A line's timestamp for ordering; a line without one sorts first and is counted as unreadable later.
    def time(line)
      record = parse(line)
      record.is_a?(Hash) ? record["timestamp"].to_s : ""
    end

    # [kept lines, count of lines that were not readable records].
    def sanitize(lines)
      kept = lines.filter_map { |line| Diagnostics.sanitized(line) }.map { |line| "#{line}\n" }
      [kept, lines.length - kept.length]
    end

    def parse(line)
      JSON.parse(line)
    rescue JSON::ParserError
      nil
    end

    def problem_label(event)
      PROBLEMS.find { |pattern, _label| pattern.match?(event) }&.last || OTHER_PROBLEM
    end

    def header(captured_at, incident, lines, left_out, unreadable)
      details = about
      log = details["log"]
      [
        "PH-Composer support report", "Report format: #{FORMAT}", "Captured: #{captured_at}",
        "Version: #{VERSION}", "Build: #{details['build']}#{" (commit #{details['commit']})" if details['commit']}",
        "Runtime manifest: #{details['manifest']}",
        "SketchUp: #{details.dig('host', 'sketchup')} on #{details.dig('host', 'platform')}, Ruby #{RUBY_VERSION}",
        "Supported host: #{details.dig('host', 'supported') ? 'yes' : 'no'} (#{SUPPORTED_TEXT})",
        "Log: #{log['writing'] ? 'writing' : "not writing (#{log['last_error']})"}",
        *leftover_line(details["leftover"]),
        "Incident: #{Diagnostics::INCIDENT.match?(incident.to_s) ? incident : 'none selected'}",
        "Events: #{events_line(lines, left_out, unreadable)}",
        "Omitted: #{OMITTED}"
      ]
    end

    def leftover_line(found)
      return [] unless found

      named = found["files"]
      unnamed = found["count"] - named.length
      list = named.join(", ") + (unnamed.positive? ? "#{named.empty? ? '' : ', '}#{unnamed} more" : "")
      ["Files from an older build: #{found['count']} not loaded (#{list}). #{found['text']}"]
    end

    def events_line(lines, left_out, unreadable)
      omitted, discarded = left_out
      text = if unreadable
               "the log could not be read (#{unreadable}); showing this session's #{lines.length} events"
             elsif lines.empty?
               "none recorded; an empty log does not show that nothing failed"
             else
               first, last = [lines.first, lines.last].map { |line| parse(line)&.fetch("timestamp", nil) }
               "#{lines.length} from #{first} to #{last}"
             end
      text += "; #{omitted} earlier lines left out" if omitted.positive?
      text += "; #{discarded} unreadable lines left out" if discarded.positive?
      text
    end
  end

  on_reset("support_report") { SupportReport.reset_for_test }
end
