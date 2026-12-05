# frozen_string_literal: true

require "json"

module PhComposer
  module Export
    # The report that travels beside the HBJSON. It checks the translator's result document against the
    # composed privacy allowlist, renders the shell's sections and each contributor's own from a
    # ResultView of its fields, and embeds the result document unchanged for any later reader.
    module Report
      STYLESHEET = File.join(__dir__, "report.css")
      RESULT_ELEMENT_ID = "phc-export-result"
      STATE_LABELS = {
        "complete" => "Export complete", "complete_with_findings" => "Export complete with findings",
        "failed" => "Export not created"
      }.freeze
      # A run that wrote no model still reports every section's figures, under this line (the figures a user
      # needs to clear a block are the ones a blocked run computed).
      BLOCKED_LINE = "These figures come from a run that wrote no model. Resolve the blocking findings, then " \
                     "export again."

      module_function

      # `result` is the parsed result document; `notes` are the collection's findings about what was
      # left out of the extraction. Raises CodedError `export.privacy_undeclared` before rendering
      # anything if the result carries a field no declaration names. `published` says whether the run wrote
      # its pair; by default, whether the result is publishable and carries a canonical model. A run that did
      # not publish renders the same sections, titled as not created and opening with BLOCKED_LINE; the rule
      # names no section. `exporter_section`, the HTML of the section an exporter's run adds
      # (ExporterOutput#report_section), follows the contributors' sections; it is not part of the result
      # document, so the embedded result is the same with or without it.
      def render(result, notes: [], display_units: "SI", registry: Registry.current, published: nil,
                 exporter_section: nil)
        Privacy.validate!(result, registry)
        published = result.dig("summary", "publishable") && !result["canonical_model"].nil? if published.nil?
        blocked = !published
        title = STATE_LABELS.fetch(blocked ? "failed" : result.fetch("state"))
        sections = [
          summary(result.fetch("summary")),
          *registry.export_contributors.values.flat_map do |contributor|
            contributor.report ? Array(contributor.report.call(ResultView.new(result, contributor), display_units)) : []
          end,
          *Array(exporter_section),
          findings("Findings", result.fetch("findings"), "No findings."),
          findings("Left out of the export", notes, "Nothing was left out.")
        ]
        <<~HTML
          <!doctype html>
          <html lang="en">
          <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>#{ReportHtml.h(title)}</title>
          <style>#{File.read(STYLESHEET, :encoding => 'UTF-8')}</style>
          </head>
          <body>
          <main>
          <p class="eyebrow">PH-Composer</p>
          <h1>#{ReportHtml.h(title)}</h1>
          #{blocked ? ReportHtml.paragraph(BLOCKED_LINE) : ''}
          <p>Values in this report are shown in #{ReportHtml.h(display_units)} units. HBJSON values remain SI.</p>
          #{sections.join("\n")}
          <footer>Run #{ReportHtml.h(result.fetch('run_id'))}</footer>
          </main>
          <script id="#{RESULT_ELEMENT_ID}" type="application/json">#{embedded_json(result)}</script>
          </body>
          </html>
        HTML
      end

      # The result document as the report embeds it. `JSON.parse` of the element's text returns it.
      def embedded_json(result)
        JSON.generate(result).gsub("<", "\\u003c").gsub(">", "\\u003e").gsub("&", "\\u0026")
      end

      def summary(summary)
        rows = [["Objects translated", summary.fetch("objects")], ["Objects unavailable", summary.fetch("unavailable")],
                ["Findings", summary.fetch("findings")]]
        ReportHtml.section("Summary", ReportHtml.table(%w[Item Count], rows))
      end
      private_class_method :summary

      def findings(title, rows, empty)
        return ReportHtml.section(title, ReportHtml.paragraph(empty)) if rows.empty?

        table = rows.map { |row| [row.fetch("object_id"), row.fetch("message")] }
        ReportHtml.section(title, ReportHtml.table(%w[Object Finding], table))
      end
      private_class_method :findings
    end
  end
end
