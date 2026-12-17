# frozen_string_literal: true

module PhComposer
  module Project
    # The project details export section: one record with the entered fields, or none, for the Python section that
    # sets them on honeybee-ph's project team (python/ph_composer_translation/project_sections.py). The HBJSON and
    # the files made from it carry the names and addresses. The result document, and so the Export report's text,
    # says only which fields were written; the report file embeds the canonical HBJSON as it does for every run.
    module DetailsExport
      SECTION = "#{FEATURE_ID}.export.details"
      PREFLIGHT = "#{FEATURE_ID}.export_preflight"
      ID = "Project"
      NONE_ENTERED = "None are entered. METr and WUFI-Passive open with the building, client, owner and responsible " \
                     "person blank."
      WRITTEN = "The HBJSON and every file made from it hold what was entered for these fields, except the " \
                "project name, which WUFI-Passive has no field for. This page does not show it, but this file " \
                "embeds a copy of the HBJSON, so it holds it too. METr and WUFI-Passive call the designer the " \
                "responsible person."

      module_function

      def install(feature)
        feature.export_contributor(SECTION, :section_version => 1, :preflight => PREFLIGHT,
                                            :result => { "fields_written" => nil },
                                            :report => method(:report)) { |reader| records(reader) }
        feature.query(PREFLIGHT, :description => "Whether the project details can be exported: a blocking row when " \
                                                 "they cannot be read. It repeats no name or address.",
                                 :refuses => [], :params => SchemaShapes.object({}),
                                 :result => Export::PREFLIGHT_RESULT, :examples => [{}]) do |request|
          preflight(request)
        end
      end

      def records(reader)
        entered = snapshot_values(reader.snapshot).compact
        entered.empty? ? [] : [{ "id" => ID }.merge(entered)]
      end

      def snapshot_values(snapshot)
        settings = Details::SETTINGS
        text = snapshot.model_dictionaries.fetch(settings.store.dictionary, {})[settings.store.key]
        # The snapshot copies the attribute as SketchUp holds it, so a damaged one may not be text at all.
        raise CodedError.new("record.unreadable", "not text") unless text.nil? || text.is_a?(String)

        settings.validate!(settings.effective(text.nil? ? nil : JSON.parse(text)))
      rescue JSON::ParserError, CodedError
        raise Export::Blocked.new("record.unreadable", "The project details cannot be read, so the Model cannot be " \
                                                       "exported. Nothing was written.")
      end

      def preflight(request)
        Details::SETTINGS.read(request.model)
        { "findings" => [], "repairs" => [] }
      rescue CodedError => error
        { "findings" => [{ "code" => error.code, "section" => SECTION, "object_id" => ID,
                           "message" => error.message, "blocks_export" => true }], "repairs" => [] }
      end

      # Which fields of each party were written, never what they hold. `view` is the section's ResultView; nothing
      # renders when the run added no fields.
      def report(view, _display_units)
        written = view.fetch("fields_written", nil)
        return [] if written.nil?
        return [section(Export::ReportHtml.paragraph(NONE_ENTERED))] if written.empty?

        rows = Details::PARTIES.map do |party_id, party|
          fields = party.fields.select { |field| written.include?("#{party_id}_#{field}") }
          names = fields.map { |field| Details::FIELD_LABELS.fetch(field) }
          [party.label, names.empty? ? "Nothing entered" : names.join(", ").capitalize]
        end
        [section(Export::ReportHtml.table(["Project details", "Fields written"], rows) +
                 Export::ReportHtml.paragraph(WRITTEN))]
      end

      def section(body)
        Export::ReportHtml.section("Project details", body)
      end
      private_class_method :section
    end
  end
end
