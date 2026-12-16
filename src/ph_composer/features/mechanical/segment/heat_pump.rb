# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The heat pump settings of one Building Segment: the share of its space heating its blended heat pump covers, a
    # structured extension on the Segment record beside SegmentSettings (context/CONTRACTS.md, "Heating coverage").
    # Null, the default, is automatic: what the Segment's Electric Heaters leave (HeatingCoverage). It is its own
    # extension because the heat pump export claims it, and the SegmentSettings export reads that one's blends.
    module SegmentHeatPump
      NAMESPACE = "#{FEATURE_ID}.segment_heat_pump"
      FIELD = "heating_coverage"
      DEFAULTS = { FIELD => nil }.freeze

      module_function

      # Every reason `payload` is not a whole heat pump settings payload.
      def problems(payload)
        return ["the payload must be exactly #{FIELD}"] unless payload.keys == [FIELD]

        value = payload.fetch(FIELD)
        return [] if value.nil? || (SegmentSettings.finite?(value) && value.between?(0, 1))

        ["#{FIELD} must be a fraction from 0 to 1, or null"]
      end

      EXTENSION = Records::Extension.new(:namespace => NAMESPACE, :schema_version => 1,
                                         :export_relevance => "required", :validate => method(:problems))

      # One Segment's settings, as SegmentSettings.read answers its own.
      def read(request, id)
        payload, status = SegmentSettings.stored(request, request.engine.find(SegmentSettings::SEGMENT_KIND, id),
                                                 NAMESPACE)
        { "id" => id, "values" => values(payload), "stored" => !payload.nil?, "extension_status" => status }
      end

      def values(payload)
        payload ? payload.slice(FIELD) : DEFAULTS.dup
      end
    end
  end
end
