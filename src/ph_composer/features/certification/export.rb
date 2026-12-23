# frozen_string_literal: true

module PhComposer
  module Certification
    # The Phius certification export section: one record per exported Building Segment, for the Python section
    # that sets its honeybee-ph BldgSegment's `phius_certification` (python/ph_composer_translation/
    # certification_sections.py), its number of floors, its source energy and CO2e factors, which are the program's
    # or the entered ones (EnergyFactors), and its performance limits (Limits). The settings are this feature's
    # extension on Zones' Segment records, so the section claims them on the Segment kind (`entity_projections`);
    # Zones' section reads each Segment and hands over the claimed fields of the ones an exported Zone names. Its own
    # projection names the exported Segments and the export identifier each becomes in the HBJSON. A Segment
    # with no settings exports the defaults, written out rather than left to honeybee-ph's.
    module SegmentExport
      SECTION = "#{FEATURE_ID}.export.segments"
      ZONES = Zones::ExportProjection::SECTION
      CLAIM = { "namespace" => Segment::NAMESPACE, "target_kind" => Segment::SEGMENT_KIND,
                "source_section" => ZONES, "fields" => Segment::FIELDS }.freeze
      FACTORS = "energy_factors"
      LIMITS = "limits"
      VALUES = ([Segment::CERTIFIED] + Segment::CHOICES.keys + [Segment::FLOORS]).freeze
      # What the Python section reports for conformance and the report: each Segment's values as it set them, whether
      # its number of floors and each factor was entered, the note on where the entered factors come from, and its
      # limits with where each comes from.
      RESULT = { "building_segments" => [PhComposer::Export::Privacy.fields(
        %w[export_identifier name number_of_floors_entered] + VALUES + [EnergyFactors::NOTE, Limits::FROM]
      ).merge(FACTORS => [PhComposer::Export::Privacy.fields(
        %w[fuel] + EnergyFactors::KINDS.keys.flat_map { |kind| [kind, "#{kind}_entered"] }
      )], LIMITS => [PhComposer::Export::Privacy.fields(%w[limit value entered note])])] }.freeze

      module_function

      def install(feature)
        feature.export_contributor(SECTION, :section_version => 5, :requires => [ZONES], :result => RESULT,
                                            :entity_projections => [CLAIM], :preflight => Preflight::NAME,
                                            :report => method(:report),
                                            :projection => method(:records)) { |reader| records(reader) }
      end

      # One record per exported Building Segment record, in id order. The records are also the section's
      # projection, so a feature that requires this one reads each Segment's category as exported
      # (`reader.section(SECTION)`).
      def records(reader)
        stored = reader.entity_projection(Segment::NAMESPACE, Segment::SEGMENT_KIND).to_h do |row|
          [row.fetch("id"), row.fetch("payload")]
        end
        exported = reader.section(ZONES).select { |row| row.fetch("exported") }
        named = exported.map do |row|
          row.values_at("building_segment_id", "building_segment_export_identifier", "building_segment")
        end
        named.uniq.sort.map do |id, export_identifier, name|
          { "id" => id, "export_identifier" => export_identifier, "name" => name }
            .merge(exported_values(Segment.values(stored[id])))
        end
      end

      # A Segment's settings as its record carries them: the choices, the number of floors, each fuel's factors
      # worked out from the program and the entered numbers, and the limits.
      def exported_values(values)
        values.slice(*VALUES).merge(FACTORS => EnergyFactors.rows(values),
                                    EnergyFactors::NOTE => EnergyFactors.exported_note(values),
                                    Limits::FROM => values.fetch(Limits::FROM), LIMITS => Limits.rows(values))
      end

      # The export report's Building Segments section: each one's certification program and number of floors as the
      # Python result reports them, what WUFI-Passive gets for a program it does not have, and each one's factors.
      def report(result, display_units)
        segments = result.fetch("building_segments", [])
        return [] if segments.empty?

        rows = segments.map do |row|
          floors = row.fetch(Segment::FLOORS).to_s
          [row.fetch("name"), row.fetch(Segment::CERTIFIED) ? "Yes" : "No",
           Program.exported(row.fetch("program")).label,
           row.fetch("number_of_floors_entered") ? floors : "#{floors} (not entered)"]
        end
        shared = if result.respond_to?(:section)
                   result.section(ZONES).fetch("shared_segment_boundaries", [])
                 else
                   result.fetch("shared_segment_boundaries", [])
                 end
        table = Export::ReportHtml.table(["Building Segment", "Certified", "Certification program", "Number of floors"],
                                         rows.sort)
        cased = segments.select { |row| row.fetch(Segment::CERTIFIED) }
        [Export::ReportHtml.section("Building Segments", table + wufi_passive_notes(cased) +
                                                         SharedFacesReport.call(segments, shared, display_units) +
                                                         case_reports(cased, display_units))]
      end

      # The factors and limits METr and WUFI-Passive get, so of the certified Segments alone; nothing with none.
      def case_reports(cased, display_units)
        return "" if cased.empty?

        FactorReport.call(cased, display_units) + LimitReport.call(cased, display_units)
      end

      def wufi_passive_notes(segments)
        programs = segments.map { |row| Program.exported(row.fetch("program")) }.uniq.select(&:wufi_passive)
        programs.sort_by(&:label).map do |program|
          Export::ReportHtml.paragraph(
            "WUFI-Passive has no #{program.label}. A WUFI-Passive file that PHX makes from this HBJSON says " \
            "#{Program::ALL.fetch(program.wufi_passive).label}, so the source energy target WUFI-Passive shows is " \
            "not the Phius #{program.edition} one."
          )
        end.join
      end
    end
  end
end
