# frozen_string_literal: true

require "digest"
require "securerandom"

module PhComposer
  module Export
    # What an exporter's run gave the export task (Task), read from the runtime's `runtime.exported` document
    # (context/TECH_STACK.md, "The exporter seam"): the file's bytes, its findings and what wrote it, or its
    # failure. Its message, subject and detail can name Model content, so they reach the user's outcome and
    # report and never a log. A document in another shape is a failure at stage `unknown`.
    class ExporterOutput
      UNREADABLE = "The export runtime answered the conversion in a shape it does not declare."
      # The longest failure message and subject name the outcome carries; the report keeps the detail whole.
      MAX_TEXT = 500
      # The writes beside the destination: a staged file renamed over the exporter's file, so a failure leaves
      # what was there before.
      STAGE_MARK = ".ph-composer-export-"

      attr_reader :exporter, :content, :findings, :software, :failure

      # `document` is the runtime's answer for `exporter` (Exporters::Declared).
      def self.read(document, exporter)
        return failed(exporter, UNREADABLE) unless document.is_a?(Hash) && document["name"] == exporter.name

        case document["state"]
        when "complete" then complete(document, exporter)
        when "failed" then failure(document["failure"], exporter)
        else failed(exporter, UNREADABLE)
        end
      end

      def self.complete(document, exporter)
        findings = document["findings"]
        software = document.fetch("software", "")
        content = document["content_base64"]
        unless content.is_a?(String) && findings.is_a?(Array) && findings.all?(String) && software.is_a?(String)
          return failed(exporter, UNREADABLE)
        end

        new(exporter, :content => content.unpack1("m0"), :findings => findings,
                      :software => software)
      rescue ArgumentError
        failed(exporter, UNREADABLE)
      end

      def self.failure(failure, exporter)
        return failed(exporter, UNREADABLE) unless failure.is_a?(Hash)

        texts = failure.values_at("stage", "message", "detail")
        subject = failure["subject"]
        readable = texts.all?(String) &&
                   (subject.nil? || (subject.is_a?(Hash) && subject.values_at("kind", "name").all?(String)))
        return failed(exporter, UNREADABLE) unless readable

        new(exporter, :failure => failure.slice("stage", "detail").merge(
          "message" => failure["message"][0, MAX_TEXT],
          "subject" => subject && { "kind" => subject["kind"][0, MAX_TEXT], "name" => subject["name"][0, MAX_TEXT] }
        ))
      end

      def self.failed(exporter, message)
        new(exporter, :failure => { "stage" => "unknown", "message" => message, "subject" => nil, "detail" => "" })
      end
      private_class_method :complete, :failure, :failed

      def initialize(exporter, content: nil, findings: [], software: "", failure: nil)
        @exporter = exporter
        @content = content
        @findings = findings
        @software = software
        @failure = failure
      end

      def complete?
        @failure.nil?
      end

      # The outcome's view of it: never the content or the detail, which the report keeps.
      def summary
        return { "name" => @exporter.name, "state" => "complete", "findings" => @findings.length } if complete?

        { "name" => @exporter.name, "state" => "failed" }.merge(@failure.slice("stage", "message", "subject"))
      end

      # The whole failure, its detail included, for the owner's `exporter` part read; nil when it converted.
      def failure_view
        @failure && { "name" => @exporter.name }.merge(@failure.slice("stage", "message", "subject", "detail"))
      end

      # The sentence a failed conversion ends the run with; the HBJSON and its report were written.
      def failure_message
        "#{@exporter.label} conversion failed: #{@failure.fetch('message')} The HBJSON and Export report were " \
          "written; any previous #{@exporter.label} file is unchanged."
      end

      # The report's section for this exporter: what became of the conversion, what wrote it, the warnings
      # about its file (`warnings`, preflight rows about it alone, then its own findings) and, on failure, the
      # stage, subject and full detail. `file_name` is the exporter file's name beside the report.
      def report_section(file_name, warnings, staged: false)
        body = complete? ? converted(file_name, staged) : not_converted(file_name)
        listed = warnings.map { |row| row.fetch("message") } + @findings
        body += ReportHtml.heading(3, "Warnings") + ReportHtml.table(["Warning"], listed.map { |text| [text] }) \
          unless listed.empty?
        ReportHtml.section(@exporter.label, body)
      end

      # Stages the content beside `path`, written and read back, and answers the staged path, after removing
      # any staged file an interrupted run left there. Placing it is `place`; anything else leaves `discard` to
      # remove it. A stage that fails removes what it wrote.
      def stage(path, run_id)
        self.class.clear_stale(path)
        token = "#{run_id.to_s.gsub(/[^A-Za-z0-9_-]/, '_')}-#{SecureRandom.hex(6)}"
        staged = File.join(File.dirname(path), "#{self.class.stage_prefix(path)}#{token}.stage")
        File.open(staged, HostFiles::NEW_FILE, 0o666) do |file|
          file.write(@content)
          file.flush
          file.fsync
        end
        raise IOError, "The staged exporter file does not match its content." unless File.binread(staged) == @content.b

        staged
      rescue StandardError
        self.class.discard(staged)
        raise
      end

      # Renames the staged file, whose bytes `stage` verified, over `path` in one step, and answers their
      # receipt. A rename that fails leaves what was at `path`, and so does a file there that is no longer the one
      # whose digest is `replaces`, which the user agreed to replace.
      def place(staged, path, replaces)
        HostFiles.wait_while_held do
          raise IOError, "The exporter's file changed." unless ArtifactPair.digest(path) == replaces

          File.rename(staged, path)
        end
        { "sha256" => Digest::SHA256.hexdigest(@content), "bytes" => @content.bytesize }
      end

      # Lets the content go once the task has written it or ended: a kept task holds no file bytes.
      def release
        @content = nil
      end

      def self.discard(staged)
        File.delete(staged) if staged && File.file?(staged)
      rescue SystemCallError
        nil
      end

      def self.stage_prefix(path)
        ".#{File.basename(path)}#{STAGE_MARK}"
      end

      # Staged files an interrupted run left beside `path`, matched by name, never by a glob of the folder's. The file
      # system decides whether a name is `path`'s, since macOS and Windows usually ignore case.
      def self.clear_stale(path)
        folder = File.dirname(path)
        Dir.children(folder).each do |name|
          _, mark, token = name.rpartition(STAGE_MARK)
          next if mark.empty? || !token.end_with?(".stage")

          staged = File.join(folder, name)
          discard(staged) if File.identical?(File.join(folder, stage_prefix(path) + token), staged)
        end
      end

      private

      # Rendered once the file is staged and before it is put in place, the last step: a file that could not
      # be staged is reported as not written, and the last step's result is the export's outcome.
      def converted(file_name, staged)
        line = if staged
                 "Converted. The file is written and verified, and is put in place as #{file_name} once the " \
                   "HBJSON and this report are; the outcome of the export confirms that last step."
               else
                 "Converted, but #{file_name} could not be written. Any previous one is unchanged."
               end
        line += " Converted by #{@software}." unless @software.empty?
        ReportHtml.paragraph(line)
      end

      def not_converted(file_name)
        subject = @failure["subject"]
        facts = [["Stage", @failure.fetch("stage")], ["Message", @failure.fetch("message")]]
        facts << ["Subject", "#{subject.fetch('kind')} \"#{subject.fetch('name')}\""] if subject
        ReportHtml.paragraph("Not converted. No #{file_name} was written; any previous one is unchanged.") +
          ReportHtml.table(%w[Item Value], facts) +
          (@failure.fetch("detail").empty? ? "" : ReportHtml.preformatted(@failure.fetch("detail")))
      end
    end
  end
end
