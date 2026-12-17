# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The photovoltaic export (context/CONTRACTS.md, "Mechanical equipment"): one record per complete Array of each
    # Building Segment with an exported Zone, as PhotovoltaicPlan works it out, for the Python section that adds each
    # to its Room as a PhPhotovoltaicDevice (python/ph_composer_translation/mechanical_sections.py). Which Arrays a
    # Segment has is this feature's extension on Zones' Segment record, so the section claims it on the Segment kind
    # (`entity_projections`); Zones' section hands over the lists of the Segments an exported Zone names. It reads each
    # Array with its `user_data`, which the device carries, and each Segment's category and Phius program from the
    # Certification section, for the program checks.
    #
    # The preflight's rows come from the same plan (`preflight_rows`), and the export report's Photovoltaics section
    # from the Python result (PhotovoltaicReport).
    module PhotovoltaicExport
      SECTION = "#{FEATURE_ID}.export.photovoltaics"
      ZONES = Zones::ExportProjection::SECTION
      CERTIFICATION = Certification::SegmentExport::SECTION
      CLAIM = { "namespace" => SegmentPhotovoltaics::NAMESPACE, "target_kind" => SegmentPhotovoltaics::SEGMENT_KIND,
                "source_section" => ZONES, "fields" => SegmentPhotovoltaics::FIELDS }.freeze
      VALUES = %w[capacity_kw annual_production_kwh utilization_factor location onsite_method offsite_kind].freeze
      # One result row per Array: what conformance reads back and the report shows. The three `_type` fields are the
      # device's METr option numbers as set. `digest` is the SHA-256 of the device's honeybee-ph dictionary as
      # translated. The Python section's test holds its rows to these keys
      # (tests/fixtures/mechanical/photovoltaic_result_fields.json).
      ROW_FIELDS = (%w[id zone_id zone_name building_segment_id segment display_name identifier] + VALUES +
                    %w[location_type onsite_utilization_type offsite_utilization_type digest]).freeze
      RESULT_FIELDS = { "photovoltaics" => ROW_FIELDS }.freeze
      RESULT = RESULT_FIELDS.transform_values { |keys| [PhComposer::Export::Privacy.fields(keys)] }.freeze

      module_function

      def install(feature)
        feature.export_contributor(SECTION, :section_version => 2, :requires => [ZONES, CERTIFICATION],
                                            :result => RESULT,
                                            :entity_projections => [CLAIM],
                                            :report => PhotovoltaicReport.method(:report)) { |reader| records(reader) }
      end

      # The records, once the plan finds nothing blocking; every other finding is a note.
      def records(reader)
        arrays = reader.records(PHOTOVOLTAIC_KIND, :user_data => true).to_h { |row| [row.fetch("id"), row] }
        plan = PhotovoltaicPlan.call(:segments => exported_segments(reader), :arrays => arrays)
        VentilationExport.raise_blocking!(plan.findings)
        plan.findings.each { |finding| reader.note(finding.code, finding.record_id, finding.message) }
        plan.records
      end

      # Each Building Segment an exported Zone names, with those Zones, its claimed Arrays and its certification
      # settings as exported.
      def exported_segments(reader)
        lists = reader.entity_projection(SegmentPhotovoltaics::NAMESPACE, SegmentPhotovoltaics::SEGMENT_KIND)
                      .to_h { |row| [row.fetch("id"), SegmentPhotovoltaics.array_ids(row.fetch("payload"))] }
        certification = reader.section(CERTIFICATION).to_h { |row| [row.fetch("id"), row] }
        zones = reader.section(ZONES).select { |row| row.fetch("exported") && row["building_segment_id"] }
        zones.group_by { |row| row.fetch("building_segment_id") }.map do |id, rows|
          PhotovoltaicPlan::Segment.new(:id => id, :name => rows.first.fetch("building_segment"),
                                        :zone_ids => rows.map { |row| row.fetch("zone_id") }.uniq,
                                        :array_ids => lists.fetch(id, []), **program(certification[id]))
        end
      end

      # A Segment's category, its program's label and its program's level, from its certification settings; none
      # where they cannot be read.
      def program(values)
        return {} unless values

        facts = Certification::Program::ALL.fetch(values.fetch("program"))
        { :category => values.fetch("category"), :program => facts.label, :level => facts.level }
      end

      # The plan over the live Model: the Segments the live ExportZones `zones` export, read from their records. A
      # Segment whose list this version does not understand has none here, and one the Model does not hold or cannot
      # read is left out: Zones' checks block the export on either.
      def live_plan(request, zones, arrays, unreadable)
        segments = zones.select { |zone| zone.exported && zone.segment_id }.group_by(&:segment_id)
                        .filter_map do |id, members|
          array_ids = live_array_ids(request, id)
          array_ids && PhotovoltaicPlan::Segment.new(:id => id, :name => members.first.segment,
                                                     :zone_ids => members.map(&:id), :array_ids => array_ids,
                                                     **live_program(request, id))
        end
        PhotovoltaicPlan.call(:segments => segments, :arrays => arrays, :unreadable => unreadable)
      end

      # A Segment's live certification settings as `program` reads them; none where they cannot be read, which
      # Certification's own check reports.
      def live_program(request, id)
        program(Certification::Segment.read(request, id).fetch("values"))
      rescue CodedError
        {}
      end

      # One Segment's Arrays as stored, none for a list this version does not understand; nil for a Segment the
      # Model does not hold or cannot read.
      def live_array_ids(request, id)
        record = request.engine.find(SegmentPhotovoltaics::SEGMENT_KIND, id)
        SegmentPhotovoltaics.array_ids(SegmentSettings.stored(request, record, SegmentPhotovoltaics::NAMESPACE).first)
      rescue CodedError => error
        raise unless %w[target.not_found record.unreadable].include?(error.code)

        nil
      end

      # The preflight's Array rows: a blocking row for each unreadable Array and each metadata problem the export
      # refuses (a reserved `user_data` key, an extension payload it cannot leave out), then the plan's findings over
      # the live Model, each with the code and object the export notes. `zones` are the live ExportZones and
      # `references` each Zone's occurrence reference by id, which no Array finding names; an Array's row locates it
      # in the Arrays table.
      def preflight_rows(request, zones, references)
        engine = request.engine
        records, unreadable = DefinitionLists.read(engine, PHOTOVOLTAIC_KIND, engine.ids(PHOTOVOLTAIC_KIND).sort)
        rows = unreadable.map do |row|
          Preflight.row(row.fetch("code"), SECTION, row.fetch("id"), row.fetch("message"), true)
        end
        rows.concat(Export::MetadataCheck.findings(request, records, :section => SECTION, :user_data => true))
        arrays = records.to_h { |record| [record.fetch("id"), record] }
        plan = live_plan(request, zones, arrays, unreadable.map { |row| row.fetch("id") })
        rows + plan.findings.map do |found|
          Preflight.row(found.code, SECTION, found.record_id, found.message, found.blocks,
                        Locate.row_locate(found.record_id, references))
        end
      end
    end
  end
end
