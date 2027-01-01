# frozen_string_literal: true

module PhComposer
  module Export
    # Native destination and explicit preflight repairs. The read-only task starts only afterward.
    module Workflow
      TITLE = "Export HBJSON"
      CANCELLED = "Export cancelled. Nothing was written."
      REPLACE_QUESTION = "Replace the existing HBJSON and Export report beside it?"

      module_function

      # The outcome of one Export command for `session`'s Model, in stages: the preflight, the repairs
      # the user chose from it, the native destination and replacement consent, a check that the Model
      # did not change behind the dialogs, the repairs themselves, a second preflight, then the task.
      # Each stage that stops the command answers with the outcome it stopped on. `exporter`, a declared
      # exporter's name (Exporters), asks for that exporter's file and writes the pair beside it.
      def start(session, context:, request:, repairs: [], exporter: nil)
        declared = Exporters::ALL[exporter]
        if exporter && !declared
          return Outcome.refused("params.invalid", "No exporter is named #{exporter}.", :revision => session.revision)
        end

        preflight = checked_preflight(session, context, declared)
        return preflight unless preflight["status"] == "completed"

        chosen = chosen_repairs(preflight, repairs)
        unless chosen
          return Outcome.refused("params.invalid", "Choose only declared preflight repairs.",
                                 :revision => session.revision)
        end

        destination, refused = consent(session, declared)
        return refused if refused
        return Outcome.build("cancelled", "export.cancelled", CANCELLED, "none", session.revision) unless destination
        return model_changed(session) unless unchanged?(session, preflight)

        failed = run_repairs(chosen, context, request)
        return failed if failed

        revalidated = checked_preflight(session, context, declared)
        return revalidated unless revalidated["status"] == "completed"

        replace = written_files(destination, declared).any? { |path| File.exist?(path) }
        Dispatch.new.export_task(context, :start, :exporter => exporter,
                                                  :approval => NativeApproval::Granted.new(:path => destination,
                                                                                           :replace => replace))
      end

      # The files a run to the HBJSON at `destination` writes: the exporter's file first when there is one,
      # then the HBJSON and its report.
      def written_files(destination, exporter)
        Exporters.files(destination, exporter) + [destination, ArtifactPair.report_path(destination)]
      end

      # The declared repairs the caller picked by id, or nil when it named one the preflight did not offer.
      def chosen_repairs(preflight, repairs)
        declared = preflight.fetch("value").fetch("repairs")
        return nil unless repairs.is_a?(Array) && (repairs - declared.map { |repair| repair.fetch("id") }).empty?

        declared.select { |repair| repairs.include?(repair.fetch("id")) }
      end

      # [destination, nil] from the native dialogs, nil when the user cancelled either, or [nil, refusal]
      # when the pair would refuse the destination, checked before anything asks to replace it. With an
      # exporter the dialog asks for its file, and the HBJSON is the same stem beside it.
      def consent(session, exporter)
        model = session.model
        directory = model.path.to_s.empty? ? nil : File.dirname(model.path)
        suffix = exporter ? exporter.suffix : ".hbjson"
        chosen = UI.savepanel(exporter ? exporter.title : TITLE, directory, "#{default_name(model)}#{suffix}")
        return nil if chosen.nil?

        destination = exporter ? Exporters.hbjson_path(chosen, exporter) : chosen
        problem = ArtifactPair.destination_problem(destination)
        return [nil, Outcome.refused("export.refused", problem, :revision => session.revision)] if problem
        return nil unless exporter ? confirm_files(chosen, destination, exporter) : NativeApproval.confirm_replace(
          destination, REPLACE_QUESTION
        )

        [destination, nil]
      end

      # One question naming all three files when any of them exists. The macOS Save sheet has already asked
      # about the exporter's file when the user named it as it is written, so when that file is the only one
      # there the sheet's answer stands; any other existing file needs this question.
      def confirm_files(chosen, destination, exporter)
        files = written_files(destination, exporter)
        existing = files.select { |path| File.exist?(path) }
        return true if existing.empty?
        return true if Sketchup.platform == :platform_osx && existing == [chosen] && files.first == chosen

        UI.messagebox(replace_question(files, exporter), MB_YESNO) == IDYES
      end

      def replace_question(files, exporter)
        "Replace the existing #{exporter.label} file, HBJSON and Export report?\n\n" \
          "#{files.map { |path| File.basename(path) }.join("\n")}"
      end

      # A native dialog may admit Model switches or changes, so the preflight's revision must still hold.
      def unchanged?(session, preflight)
        Sketchup.active_model.equal?(session.model) && session.valid? && session.revision == preflight["revision"]
      end

      def model_changed(session)
        Outcome.refused("export.model_changed", "The Model changed while choosing a destination. Try again.",
                        :revision => session.revision)
      end

      # Each chosen repair through its owner's public action, in order; the first that does not complete
      # is the outcome, and nil means every one did. After an earlier repair changes the Model, each later
      # repair reads fresh params from its owning contributor's preflight (matching both id and action) so
      # references created by the earlier one are included without rerunning unrelated contributors.
      def run_repairs(repairs, context, request)
        repairs.each_with_index do |repair, index|
          if index.positive?
            repair, failed = refreshed_repair(repair, context)
            return failed if failed
            next unless repair
          end

          outcome = API.invoke(:context => context, :name => repair.fetch("action"), :params => repair.fetch("params"),
                               :request => request.call)
          return outcome unless outcome["status"] == "completed"
        end
        nil
      end

      def refreshed_repair(repair, context)
        queries = contributor_preflights(repair.fetch("action"))
        return [repair, nil] if queries.empty?

        queries.each do |query_name|
          outcome = API.query(:context => context, :name => query_name)
          return [nil, outcome] unless outcome["status"] == "completed"

          match = outcome.dig("value", "repairs").find do |row|
            row.fetch("id") == repair.fetch("id") && row.fetch("action") == repair.fetch("action")
          end
          return [match, nil] if match
        end
        [nil, nil]
      end

      def contributor_preflights(action_name)
        registry = Registry.current
        owner = registry.actions[action_name]&.owner
        return [] unless owner

        registry.export_contributors.values.sort_by(&:name).filter_map do |contributor|
          contributor.preflight if contributor.preflight && contributor.owner == owner
        end
      end

      # The preflight, or export.blocked when a finding blocks the HBJSON or the exporter asked for.
      def checked_preflight(session, context, exporter)
        outcome = API.export_preflight(:context => context)
        return outcome unless outcome["status"] == "completed"

        findings = outcome.fetch("value").fetch("findings")
        if findings.any? { |finding| finding["blocks_export"] }
          return Outcome.refused("export.blocked", "Resolve the blocking findings before exporting.",
                                 :revision => session.revision, :findings => findings)
        end
        return outcome unless exporter && !Export.exporter_blockers(findings, exporter.name).empty?

        Outcome.refused("export.blocked", "Resolve the findings that block the #{exporter.label} file before " \
                                          "exporting it.", :revision => session.revision, :findings => findings)
      end
      private_class_method :checked_preflight, :chosen_repairs, :consent, :confirm_files, :replace_question,
                           :written_files, :unchanged?, :model_changed, :run_repairs, :refreshed_repair,
                           :contributor_preflights

      def default_name(model)
        name = File.basename(model.path.to_s, ".skp")
        name.empty? ? "model" : name
      end
    end
  end
end
