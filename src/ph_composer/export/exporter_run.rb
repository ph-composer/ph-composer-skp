# frozen_string_literal: true

module PhComposer
  module Export
    # One export task's exporter (Task): its file beside the pair, what the preflight says about it, the
    # conversion's output, and the write. The file is staged before the pair is written and renamed into place
    # after it, so a failed or cancelled conversion, or a pair that fails, leaves a previous file as it was.
    class ExporterRun
      attr_reader :exporter, :path, :output

      # `exporter` is an Exporters::Declared; `destination` the run's HBJSON path.
      def initialize(exporter, destination, run_id)
        @exporter = exporter
        @path = Exporters.path(destination, exporter)
        @run_id = run_id
        @warnings = []
        @blockers = []
      end

      def name
        @exporter.name
      end

      def label
        @exporter.label
      end

      # Reads the run's preflight `findings`: the warnings about this file alone, for its report section, and
      # the rows that block it, in `fields`. True when something blocks it.
      def preflight(findings, fields)
        @warnings = Export.exporter_warnings(findings, name)
        @blockers = Export.exporter_blockers(findings, name).map { |row| row.slice(*fields) }
        !@blockers.empty?
      end

      # The refusal a run ends on, at `revision`, when `preflight` found something that blocks this file.
      def blocked(revision)
        Outcome.build("refused", "export.blocked", "Export not created. Resolve the findings that block the " \
                                                   "#{label} file.", "none", revision, :findings => @blockers)
      end

      # The runtime's `runtime.exported` document; only the first counts.
      def received(document)
        @output ||= ExporterOutput.read(document, @exporter)
      end

      # Lets the converted bytes go once the task has ended.
      def release
        @output&.release
      end

      # `staged`, the staged file's path or nil, says whether the converted file could be written.
      def report_section(staged)
        @output&.report_section(File.basename(@path), @warnings, :staged => !staged.nil?)
      end

      def summary
        @output&.summary
      end

      # The conversion's failure whole, detail included, or nil (ExporterOutput#failure_view).
      def failure
        @output&.failure_view
      end

      # What a task's snapshot adds for `run`, its ExporterRun or nil: the exporter's name, or nothing.
      def self.named(run)
        run ? { "exporter" => run.name } : {}
      end

      # The converted file staged beside its destination before the pair is written, or nil when the conversion
      # failed or the file cannot be staged: the pair is still written, and the outcome says the file was not.
      def stage
        return nil unless @output&.complete?

        @output.stage(@path, @run_id)
      rescue StandardError => error
        logged(error, "exporter_stage")
      end

      # Renames the staged file into place once the pair is written and adds its receipt to `artifacts` under
      # the exporter's name: the receipt, or nil when it was not staged or the rename failed, which leaves the
      # previous file.
      def place(staged, artifacts)
        return nil unless staged

        artifacts[name] = { "path" => @path }.merge(@output.place(staged, @path))
      rescue StandardError => error
        logged(error, "exporter_place")
      end

      # The code and message a written pair ends on, by what became of this file (`placed`, its receipt).
      def completed(placed)
        return ["export.exporter_failed", @output.failure_message] unless @output.complete?
        return ["export.complete", "#{label} file, HBJSON and Export report created."] if placed

        ["export.exporter_not_written", "The HBJSON and Export report were written, but the #{label} file could " \
                                        "not be. Any previous #{label} file is unchanged."]
      end

      private

      # The log keeps the step and the error's class; the file's name and the error's message stay out of it.
      def logged(error, stage)
        Diagnostics.log("export_exporter_file", "severity" => "error", "run_id" => @run_id, "stage" => stage,
                                                "error_class" => error.class.name)
        nil
      end
    end
  end
end
