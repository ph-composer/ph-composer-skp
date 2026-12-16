# frozen_string_literal: true

module PhComposer
  module Certification
    # The Phius certification export section: one record per exported Building Segment, for the Python section
    # that sets its honeybee-ph BldgSegment's `phius_certification` (python/ph_composer_translation/
    # certification_sections.py) and its number of floors. The settings are this feature's extension on Zones'
    # Segment records, so the section claims them on the Segment kind (`entity_projections`); Zones' section
    # reads each Segment and hands over the claimed fields of the ones an exported Zone names. Its own
    # projection names the exported Segments and the export identifier each becomes in the HBJSON. A Segment
    # with no settings exports the defaults, written out rather than left to honeybee-ph's.
    module SegmentExport
      SECTION = "#{FEATURE_ID}.export.segments"
      ZONES = Zones::ExportProjection::SECTION
      CLAIM = { "namespace" => Segment::NAMESPACE, "target_kind" => Segment::SEGMENT_KIND,
                "source_section" => ZONES, "fields" => Segment::FIELDS }.freeze
      # What the Python section reports for conformance and the report: each Segment's values as it set them, and
      # whether its number of floors was entered or is the default.
      RESULT = { "building_segments" => [PhComposer::Export::Privacy.fields(
        %w[export_identifier name number_of_floors_entered] + Segment::FIELDS
      )] }.freeze

      module_function

      def install(feature)
        feature.export_contributor(SECTION, :section_version => 1, :requires => [ZONES], :result => RESULT,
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
          { "id" => id, "export_identifier" => export_identifier, "name" => name }.merge(Segment.values(stored[id]))
        end
      end

      # The export report's Building Segments section: each one's number of floors as the Python result reports it.
      def report(result, _display_units)
        rows = result.fetch("building_segments", []).map do |row|
          floors = row.fetch(Segment::FLOORS).to_s
          [row.fetch("name"), row.fetch("number_of_floors_entered") ? floors : "#{floors} (not entered)"]
        end
        return [] if rows.empty?

        [Export::ReportHtml.section("Building Segments",
                                    Export::ReportHtml.table(["Building Segment", "Number of floors"], rows.sort))]
      end
    end
  end
end
