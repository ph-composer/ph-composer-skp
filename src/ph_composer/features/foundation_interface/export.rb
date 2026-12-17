# frozen_string_literal: true

module PhComposer
  module FoundationInterface
    # The foundation interface export section: one record per complete interface of each exported Building Segment,
    # for the Python section that adds it to a honeybee-ph Room (python/ph_composer_translation/
    # foundation_sections.py). The interfaces are this feature's extension on Zones' Segment records, so the section
    # claims them on the Segment kind (`entity_projections`); Zones' section hands over those of the Segments an
    # exported Zone names. PHX collects a Segment's foundations from every Room in it, so each goes on one Room: the
    # Segment's exported Zone with the lowest id. A blank value follows the Model (Suggestion, read from the export's
    # own snapshot), and an interface with a value still missing is left out whole; the preflight says so.
    module InterfaceExport
      SECTION = "#{FEATURE_ID}.export.interfaces"
      ZONES = Zones::ExportProjection::SECTION
      FACES = Zones::Faces::ExportProjection::SECTION
      CONSTRUCTIONS = Assemblies::ExportProjection::SECTION
      CLAIM = { "namespace" => Segment::NAMESPACE, "target_kind" => Segment::SEGMENT_KIND,
                "source_section" => ZONES, "fields" => Segment::FIELDS }.freeze
      VALUE_FIELDS = PhComposer::Export::Privacy.fields(Segment::VALUES.keys).freeze
      # What the Python section reports for conformance and the report: each interface as it was added, its values
      # and where each comes from.
      RESULT = { "foundation_interfaces" => [PhComposer::Export::Privacy.fields(
        %w[id zone_id building_segment type name]
      ).merge("values" => VALUE_FIELDS, "sources" => VALUE_FIELDS)] }.freeze
      SOURCE_WORDS = { Segment::ENTERED => "Entered", Segment::MODEL => "Model", Segment::DEFAULT => "Default" }.freeze

      module_function

      def install(feature)
        feature.export_contributor(SECTION, :section_version => 1, :requires => [ZONES, FACES, CONSTRUCTIONS],
                                            :result => RESULT, :entity_projections => [CLAIM],
                                            :preflight => Preflight::NAME,
                                            :report => method(:report)) { |reader| records(reader) }
      end

      # One record per complete interface, by Segment id and then by the interface's place in the Segment's list.
      # The identifier keeps that place, so leaving one out never renumbers the others.
      def records(reader)
        stored = reader.entity_projection(Segment::NAMESPACE, Segment::SEGMENT_KIND).to_h do |row|
          [row.fetch("id"), row.fetch("payload")]
        end
        exported_zones(reader).sort.flat_map do |id, zones|
          host = zones.min_by { |row| row.fetch("zone_id") }
          values = Segment.values(stored[id])
          Segment.interfaces(values, found(reader, id, values)).filter_map do |interface|
            next unless interface.fetch("missing").empty?

            record(host, interface)
          end
        end
      end

      # The Model's values for each interface of `values`, by its place in the list.
      def found(reader, id, values)
        types = values.fetch(Segment::INTERFACES).map { |entry| entry.fetch("type") }
        return [] if types.empty?

        Live.suggest(reader, id, types).map(&:values)
      end

      # The exported Zone occurrences, by the id of their Building Segment. A Zone whose Segment the Model does not
      # hold has none, and Zones' checks block the export on it.
      def exported_zones(reader)
        reader.section(ZONES).select { |row| row.fetch("exported") && row["building_segment_id"] }
              .group_by { |row| row.fetch("building_segment_id") }
      end

      def record(host, interface)
        { "id" => "#{host.fetch('building_segment_export_identifier')}_foundation_#{interface.fetch('number')}",
          "zone_id" => host.fetch("zone_id"), "building_segment" => host.fetch("building_segment") }
          .merge(interface.slice("type", "name", "values", "sources"))
      end

      # The export report's Foundation section: one row per value of each interface the Python result reports, in
      # the user's units, and whether it was entered, worked out from the Model or is a blank's default.
      def report(result, display_units)
        interfaces = result.fetch("foundation_interfaces", [])
        return [] if interfaces.empty?

        rows = interfaces.sort_by { |row| row.values_at("building_segment", "id") }.flat_map do |row|
          Segment::TYPES.fetch(row.fetch("type")).keys.map do |key|
            value = Segment::VALUES.fetch(key)
            [row.fetch("building_segment"), row.fetch("name"), value.label.sub(/\A./, &:upcase),
             Units.format(row.dig("values", key), :quantity => value.quantity, :system => display_units),
             SOURCE_WORDS.fetch(row.dig("sources", key))]
          end
        end
        table = Export::ReportHtml.table(["Building Segment", "Foundation interface", "Value", "Exported", "From"],
                                         rows)
        [Export::ReportHtml.section("Foundation", table)]
      end
    end
  end
end
