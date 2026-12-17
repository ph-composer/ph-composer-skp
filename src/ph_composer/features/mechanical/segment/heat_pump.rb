# frozen_string_literal: true

module PhComposer
  module Mechanical
    # The heat pump settings of one Building Segment: the share of its space heating its blended heat pump covers,
    # and its dehumidification (HeatPumps::Dehumidification), a structured extension on the Segment record beside
    # SegmentSettings (context/CONTRACTS.md, "Heating coverage" and "Dehumidification"). A null share, the default, is
    # automatic: what the Segment's Electric Heaters leave (HeatingCoverage). It is its own extension because the heat
    # pump export claims it, and the SegmentSettings export reads that one's blends.
    module SegmentHeatPump
      NAMESPACE = "#{FEATURE_ID}.segment_heat_pump"
      COVERAGE = "heating_coverage"
      DEFAULTS = { COVERAGE => nil }.merge(HeatPumps::Dehumidification::DEFAULTS).freeze
      FIELDS = DEFAULTS.keys.freeze

      module_function

      # Every reason `payload` is not a heat pump settings payload. The dehumidification fields may be left out, so
      # settings stored before they existed stay understood.
      def problems(payload)
        extra = payload.keys - FIELDS
        found = extra.empty? ? [] : ["unknown fields #{extra.sort.join(', ')}"]
        found << "missing field #{COVERAGE}" unless payload.key?(COVERAGE)
        share = payload[COVERAGE]
        unless share.nil? || (SegmentSettings.finite?(share) && share.between?(0, 1))
          found << "#{COVERAGE} must be a fraction from 0 to 1, or null"
        end
        found + HeatPumps::Dehumidification.problems(payload)
      end

      EXTENSION = Records::Extension.new(:namespace => NAMESPACE, :schema_version => 1,
                                         :export_relevance => "required", :validate => method(:problems))

      # One Segment's settings, as SegmentSettings.read answers its own.
      def read(request, id)
        payload, status = SegmentSettings.stored(request, request.engine.find(SegmentSettings::SEGMENT_KIND, id),
                                                 NAMESPACE)
        { "id" => id, "values" => values(payload), "stored" => !payload.nil?, "extension_status" => status }
      end

      # Every field's value, from an understood payload or the defaults.
      def values(payload)
        DEFAULTS.merge((payload || {}).slice(*FIELDS))
      end
    end
  end
end
