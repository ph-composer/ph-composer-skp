# frozen_string_literal: true

module PhComposer
  module Export
    # What stops a run before translation (`preflight_refusal`), and the findings its result carries beyond the
    # translation's own (Task): why it stopped when it failed as a whole, the collection's notes on what it left out,
    # one finding for passed-through user_data, and the preflight warnings no finding already reports, with the
    # summary count and state that follow from them.
    module RunFindings
      # The fields a result finding carries; a preflight row keeps only these.
      FIELDS = Privacy::SHELL.fetch("findings").first.keys.freeze
      BLOCKED = "Export not created. Resolve the blocking findings."

      module_function

      # The refusal a run ends on when its preflight `findings` block the HBJSON or, when none does, the file of
      # `exporter` (its ExporterRun or nil); nil when nothing blocks. Extraction refuses less than the preflight does
      # (it reads no Zone on a component), so `blocks_export` stops the run whatever the code.
      def preflight_refusal(findings, exporter, revision)
        message = BLOCKED
        blockers = Export.hbjson_blockers(findings)
        if blockers.empty? && exporter
          message = exporter.blocked_message
          blockers = exporter.preflight(findings)
        end
        return if blockers.empty?

        # The rows are the contributor's own objects, and the ended task keeps them.
        refused(DeepCopy.call(blockers.map { |row| row.slice(*FIELDS) }), revision, :message => message)
      end

      def refused(findings, revision, message: BLOCKED, value: nil)
        Outcome.build("refused", "export.blocked", message, "none", revision, :findings => findings, :value => value)
      end

      # Adds them to `result`, the runtime's result document, in place. `notes` are the collection's findings;
      # `warnings` the preflight's (Export.preflight_warnings).
      def complete!(result, notes, warnings)
        findings = result.fetch("findings")
        findings.unshift(failure_finding(result["failure"])) if result["failure"]
        findings.concat(notes.map { |note| note.merge("blocks_export" => false) })
        passed = passed_user_data(result.dig("canonical_model", "hbjson"))
        findings << passed if passed
        findings.concat(unreported(warnings, findings))
        result.fetch("summary")["findings"] = findings.length
        result["state"] = "complete_with_findings" if result["state"] == "complete" && !findings.empty?
        result
      end

      # The blocking finding for a run that stopped as a whole, such as two different systems under one identifier: no
      # object's own finding says why, so the panel and the report would otherwise ask for one that is not listed.
      def failure_finding(failure)
        { "code" => failure.fetch("code"), "section" => "canonical_model", "object_id" => nil,
          "message" => "The model could not be written: #{failure.fetch('detail')}",
          "blocks_export" => true }
      end

      # The preflight warnings no finding in `findings` already reports by code and object, once each, in
      # the result's finding fields. A contributor's note and its preflight row for one condition share
      # both, as do a preflight's repeated rows for one object, so each condition is listed once.
      def unreported(warnings, findings)
        key = ->(finding) { finding.values_at("code", "object_id") }
        reported = findings.map(&key)
        warnings.reject { |warning| reported.include?(key.call(warning)) }.uniq(&key)
                .map { |warning| warning.slice(*FIELDS) }
      end

      # One finding counting the HBJSON objects that carry a user's passed-through user_data, or nil.
      def passed_user_data(hbjson)
        return nil unless hbjson.is_a?(String)

        counts = HbjsonMetadata.passed(hbjson, Privacy.user_data_keys)
        return nil if counts.empty?

        listed = counts.sort.map { |type, count| "#{count} #{type}#{count == 1 ? '' : 's'}" }.join(", ")
        { "code" => "export.user_data_passed", "section" => "canonical_model", "object_id" => nil,
          "message" => "User data passed through to the HBJSON on #{listed}.", "blocks_export" => false }
      end
    end
  end
end
