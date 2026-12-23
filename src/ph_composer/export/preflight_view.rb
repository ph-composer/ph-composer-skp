# frozen_string_literal: true

module PhComposer
  module Export
    # The aggregate export preflight (Dispatch#export_preflight) in each form a caller asks for: whole, as
    # before; compact, counted; or one part, a filtered page or one row (DiagnosticPages). Rows arrive keyed by
    # `[contributor place, index]` and carrying their contributor's `owner`, which the whole form leaves out.
    module PreflightView
      # The parts and the filters each takes.
      PARTS = { "findings" => %w[owner codes blocks_export object_id], "repairs" => %w[owner] }.freeze

      module_function

      # The options as given, nil values dropped, refused before any contributor runs when they are not a
      # read this answers. `exporter` only shapes the destination and `ready`, so the part reads leave it out.
      def check!(options)
        checked = TaskContract.check_options!("export_preflight", options)
        DiagnosticPages.check!(checked.reject { |key, _value| key == "exporter" }, PARTS)
        checked
      end

      # What `contributor`'s preflight outcome adds: its value, one blocking row under its section for a refusal
      # its query declares, or nil for an outcome that ends the whole preflight.
      def contributed(outcome, contributor, registry)
        return outcome.fetch("value") if outcome["status"] == "completed"

        declared = Refusals.declared(registry.queries.fetch(contributor.preflight), registry)
        return unless outcome["status"] == "refused" && declared.include?(outcome["code"])

        { "findings" => [{ "code" => outcome["code"], "section" => contributor.name, "object_id" => nil,
                           "message" => outcome["message"], "blocks_export" => true }], "repairs" => [] }
      end

      def append!(lists, value, owner, place, registry)
        %w[findings repairs].each do |list|
          value.fetch(list).each_with_index do |row, index|
            if list == "repairs" && registry.actions[row["action"]]&.owner != owner
              raise InternalError, "Preflight repair needs its owner's public action."
            end

            lists[list] << [[place, index], row.merge("owner" => owner)]
          end
        end
      end

      # `lists` holds the keyed `findings` and `repairs`; `location`, an approved destination's id, adds what
      # that destination holds (Export.destination_report), with `options["exporter"]` its file too. Every form
      # refuses a finding Export.check_finding! refuses.
      def answer(session, lists, location, options)
        lists.fetch("findings").each { |_key, row| Export.check_finding!(row) }
        exporter = Exporters.fetch(options["exporter"])
        destination = location && Export.destination_report(location, exporter)
        return part(session, lists, options) if options["part"]
        if options["compact"]
          return compact(lists.fetch("findings"), lists.fetch("repairs"), destination, exporter&.name)
        end

        strip = ->(keyed) { keyed.map { |_key, row| row.reject { |field, _value| field == "owner" } } }
        value = lists.transform_values(&strip)
        value["destination"] = destination if destination
        value
      end

      # Ready when nothing the preflight checks blocks, nothing blocks `exporter` when one is named, and a named
      # destination has no problem; the counts always cover the whole preflight.
      def compact(findings, repairs, destination, exporter = nil)
        rows = findings.map(&:last)
        counts = DiagnosticPages.counts(rows, repairs.map(&:last))
        blocked = counts.dig("totals", "blocking").positive? || !destination&.fetch("problem").nil? ||
                  (exporter && !Export.exporter_blockers(rows, exporter).empty?)
        value = { "ready" => !blocked }.merge(counts)
        destination ? value.merge("destination" => destination) : value
      end

      # A page of one part or one row of it, its cursor bound to the Model revision.
      def part(session, lists, options)
        name = options.fetch("part")
        request = DiagnosticPages::Request.new(:session => session, :params => options, :revision => session.revision)
        query = "export_preflight.#{name}"
        read = if options.key?("row")
                 DiagnosticPages.row(request, query, lists.fetch(name), options.fetch("row"))
               else
                 DiagnosticPages.page(request, query, lists.fetch(name), :list => name)
               end
        { "part" => name }.merge(read)
      end
    end
  end
end
