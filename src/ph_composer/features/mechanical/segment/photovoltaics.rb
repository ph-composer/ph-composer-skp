# frozen_string_literal: true

module PhComposer
  module Mechanical
    # Which photovoltaic Arrays a Building Segment has: a structured extension on the Segment record holding their
    # ids (context/CONTRACTS.md, "Mechanical equipment"). An Array is a definition that names no Segment, so the list
    # lives here, where deleting a Segment takes it along. It is its own extension because the photovoltaic export
    # claims it. A Segment with no payload has none.
    #
    # An Array belongs to one Segment: only this module writes the list, through Zones' `stage_extension` in the
    # caller's proposal, and it moves an Array, taking it out of every other Segment first. A payload this version
    # does not understand is never rewritten: as a target it refuses, and elsewhere it stays as stored.
    module SegmentPhotovoltaics
      NAMESPACE = "#{FEATURE_ID}.segment_photovoltaics"
      SEGMENT_KIND = Zones::Options::SEGMENT_KIND
      STAGE = Serves::State::STAGE
      ARRAY_IDS = "array_ids"
      FIELDS = [ARRAY_IDS].freeze
      ID = /\A#{Photovoltaics::KIND.id_prefix}_[A-Za-z0-9]{12}\z/
      # The refusal each status of a target Segment's payload gives, as the metadata check names them.
      REFUSALS = { "invalid" => "extension.invalid", "outdated" => "extension.migration_required",
                   "unavailable" => "extension.unavailable" }.freeze
      # One Building Segment as the operations read it: its name, its Arrays from an understood payload, and the
      # payload's status, nil for none.
      Segment = Struct.new(:id, :name, :array_ids, :status, keyword_init: true)

      module_function

      # Every reason `payload` is not a whole payload: `array_ids` alone, a list of Array ids, none twice.
      def problems(payload)
        extra = payload.keys - FIELDS
        found = extra.empty? ? [] : ["unknown fields #{extra.sort.join(', ')}"]
        ids = payload[ARRAY_IDS]
        return found + ["#{ARRAY_IDS} must be a list of Array ids"] unless ids.is_a?(Array) && ids.all? do |id|
          ID.match?(id.to_s)
        end

        ids.uniq.length == ids.length ? found : found + ["#{ARRAY_IDS} holds an id twice"]
      end

      EXTENSION = Records::Extension.new(
        :namespace => NAMESPACE, :schema_version => 1, :export_relevance => "required",
        :references => [{ "path" => "$.#{ARRAY_IDS}", "target_kind" => PHOTOVOLTAIC_KIND, "cardinality" => "many" }],
        :validate => method(:problems)
      )

      # The Arrays an understood payload holds; none for no payload or one this version does not understand.
      def array_ids(payload)
        payload ? Array(payload[ARRAY_IDS]).dup : []
      end

      # Every Building Segment of the Model, by id.
      def segments(request)
        engine = request.engine
        engine.ids(SEGMENT_KIND).sort.map do |id|
          record = engine.find(SEGMENT_KIND, id)
          payload, status = SegmentSettings.stored(request, record, NAMESPACE)
          Segment.new(:id => id, :name => record.fetch("name"), :array_ids => array_ids(payload), :status => status)
        end
      end

      # The Segment holding `array_id`; nil for none. Where a metadata write left it in two, the first by id of those
      # in `exported`, the ids of the Segments with an exported Zone, as the export takes it, else the first by id.
      def holder(segments, array_id, exported = [])
        holders = segments.select { |segment| segment.array_ids.include?(array_id) }
        holders.find { |segment| exported.include?(segment.id) } || holders.first
      end

      # The ids of the Building Segments with an exported Zone, from the live ExportZones `zones`.
      def exported_ids(zones)
        zones.select(&:exported).filter_map(&:segment_id).uniq
      end

      # Puts `array_id` in the Segment `segment_id`, or in none with nil, taking it out of every other Segment, as
      # one staging in the caller's proposal. Answers the Segment it is in.
      def place(request, array_id, segment_id)
        all = segments(request)
        target = segment_id && target!(all, segment_id)
        payloads = all.filter_map do |segment|
          next unless segment.status.nil? || segment.status == "understood"

          ids = segment.equal?(target) ? segment.array_ids | [array_id] : segment.array_ids - [array_id]
          [segment.id, ids] unless ids == segment.array_ids
        end
        stage(request, payloads)
        segment_id
      end

      def target!(segments, segment_id)
        target = segments.find { |segment| segment.id == segment_id }
        raise CodedError.new("target.not_found", "Building Segment #{segment_id} does not exist.") unless target
        return target if target.status.nil? || target.status == "understood"

        named = Records::Names.titled("Building Segment", target.name, target.id)
        raise CodedError.new(REFUSALS.fetch(target.status, "extension.schema_unsupported"),
                             "The Arrays of #{named} are #{target.status}, so no Array can be put there.",
                             "building_segment_id" => target.id)
      end

      def stage(request, payloads)
        return if payloads.empty?

        segments = payloads.map { |id, ids| { "id" => id, "payload" => { ARRAY_IDS => ids } } }
        request.participate(STAGE, "namespace" => NAMESPACE, "segments" => segments)
      end
    end
  end
end
