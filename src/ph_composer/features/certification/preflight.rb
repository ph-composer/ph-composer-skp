# frozen_string_literal: true

module PhComposer
  module Certification
    # `ph_composer.certification.export_preflight`: a warning for each exported Building Segment with no number of
    # floors whose exported Zones are on more than one Level, since it exports as 1. A Level is not always a
    # full-height floor, so a number that differs from the Levels is the user's and gets no warning.
    module Preflight
      NAME = "#{FEATURE_ID}.export_preflight"

      module_function

      def install(feature)
        feature.code(FLOORS_NOT_SET, :description => "A Building Segment has no number of floors and its Zones are " \
                                                     "on more than one Level, so it exports as one floor.")
        feature.query(NAME, :description => "Phius certification export checks: a Building Segment with no number " \
                                            "of floors whose Zones are on more than one Level. Never blocks.",
                            :refuses => [], :params => SchemaShapes.object({}),
                            :result => Export::PREFLIGHT_RESULT, :examples => [{}]) { |request| call(request) }
      end

      def call(request)
        records = Zones::Occurrences.zones(request.scope).map(&:record)
        by_segment = records.select { |record| Zones::Schema.exported?(record) }
                            .group_by { |record| record.fetch("building_segment_id") }
        { "findings" => by_segment.sort.filter_map { |id, zones| floors_row(request, id, zones) }, "repairs" => [] }
      end

      # One Segment's row, or nil. A Segment whose record or settings cannot be read gives none: the Zones check
      # blocks the export on it.
      def floors_row(request, id, zones)
        levels = Zones::Options.level_count(zones)
        return if levels < 2

        read = Segment.read(request, id)
        return unless [nil, "understood"].include?(read.fetch("extension_status"))
        return if read.fetch("values").fetch(Segment::FLOORS)

        name = request.engine.find(Segment::SEGMENT_KIND, id).fetch("name")
        { "code" => FLOORS_NOT_SET, "section" => SegmentExport::SECTION, "object_id" => id,
          "message" => floors_message(name, levels), "blocks_export" => false }
      rescue CodedError => error
        raise unless %w[target.not_found record.unreadable].include?(error.code)
      end

      def floors_message(name, levels)
        "Building Segment #{name} has no number of floors, so it exports as #{Segment::DEFAULT_FLOORS}, and its " \
          "Zones are on #{levels} Levels. Enter its full-height floors, basements included, under Phius " \
          "certification in its settings."
      end
    end
  end
end
