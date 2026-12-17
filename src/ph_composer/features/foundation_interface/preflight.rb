# frozen_string_literal: true

module PhComposer
  module FoundationInterface
    # `ph_composer.foundation_interface.export_preflight`, over each exported Building Segment; none of its rows
    # blocks.
    #
    # - Ground Faces and no foundation interface: the type is the consultant's call, so none is added for them.
    # - An interface with a value that has neither an entry nor a default: it is left out of the export whole, so
    #   no stand-in number reaches METr looking like a real one.
    # - An interface and no Ground Face.
    module Preflight
      NAME = "#{FEATURE_ID}.export_preflight"

      module_function

      def install(feature)
        feature.query(NAME, :description => "Foundation interface export checks: a Building Segment with Ground " \
                                            "Faces and no foundation interface, an interface with a value missing, " \
                                            "which is left out of the export, and an interface on a Segment with " \
                                            "no Ground Face. Never blocks.",
                            :refuses => [], :params => SchemaShapes.object({}),
                            :result => Export::PREFLIGHT_RESULT, :examples => [{}]) { |request| call(request) }
      end

      # The exported Segments come from the live Zones, so an interface with a value missing is named whatever the
      # geometry holds. Which Segments have Ground Faces is read from a snapshot, as the export would write them
      # (`segment_envelope`), so Zones' Face storage stays its own.
      def call(request)
        records = Zones::Occurrences.zones(request.scope).map(&:record)
        ids = records.select { |record| Zones::Schema.exported?(record) }
                     .map { |record| record.fetch("building_segment_id") }.uniq.sort
        ground = ids.all? { |id| readable?(request, id) } ? ground_segments(request) : nil
        { "findings" => ids.flat_map { |id| segment_rows(request, id, ground) }, "repairs" => [] }
      end

      # The ids of the exported Segments whose merged Room keeps a Ground Face, or nil when the snapshot or a record
      # it reads is refused. The export would stop on that refusal, and the check that owns it says why, so the two
      # Ground rows are left out rather than guessed.
      def ground_segments(request)
        reader = snapshot_reader(request)
        reader.within(InterfaceExport::SECTION) do
          InterfaceExport.exported_zones(reader).filter_map { |id, zones| id if ground?(reader, id, zones) }
        end
      rescue CodedError
        nil
      end

      # Whether the Segment record can be read. Zones' export projection reads every Segment an exported Zone names,
      # so the snapshot is read only when all of them can be; the record check blocks the export on one that cannot.
      def readable?(request, id)
        request.engine.find(Segment::SEGMENT_KIND, id)
        true
      rescue CodedError => error
        raise unless %w[target.not_found record.unreadable].include?(error.code)

        false
      end

      def snapshot_reader(request)
        snapshot = Export::GeometrySnapshot.capture(request.scope, :revision => request.session.revision)
        records = Export::RecordReader.new(request.engine, request.registry.catalog,
                                           :claims => Export::Collection.claims(request.registry),
                                           :reserved => Export::Collection.reserved(request.registry))
        Export::SnapshotReader.new(records, snapshot, :registry => request.registry)
      end

      # Whether the Room PHX merges from the Segment's exported Zones `zones` keeps a Ground Face.
      def ground?(reader, id, zones)
        entries = zones.map { |row| row.fetch("zone_id") }.uniq
                       .filter_map { |zone_id| Zones::ExportProjection.zone_entry(reader, zone_id)&.first }
        Zones::Faces::ExportProjection.segment_envelope(reader, entries, id)
                                      .any? { |face| face.boundary_condition == "Ground" }
      end

      # One Segment's rows; `ground` is `ground_segments`. A Segment whose record or interfaces cannot be read gives
      # none: the record check blocks the export on it.
      def segment_rows(request, id, ground)
        read = Segment.read(request, id)
        return [] unless [nil, "understood"].include?(read.fetch("extension_status"))

        name = request.engine.find(Segment::SEGMENT_KIND, id).fetch("name")
        interfaces = Segment.interfaces(read.fetch("values"))
        rows = interfaces.filter_map { |interface| value_missing(name, interface) }
        rows.concat(ground_rows(name, interfaces, ground.include?(id))) if ground
        rows.map do |code, message|
          { "code" => code, "section" => InterfaceExport::SECTION, "object_id" => id, "message" => message,
            "blocks_export" => false }
        end
      rescue CodedError => error
        raise unless %w[target.not_found record.unreadable].include?(error.code)

        []
      end

      def ground_rows(name, interfaces, ground)
        return [[Codes::MISSING, missing_message(name)]] if ground && interfaces.empty?
        return [[Codes::NO_GROUND, no_ground_message(name, interfaces.length)]] if !ground && interfaces.any?

        []
      end

      def value_missing(name, interface)
        missing = interface.fetch("missing")
        return if missing.empty?

        labels = missing.map { |key| Segment::VALUES.fetch(key).label }
        [Codes::VALUE_MISSING,
         "The #{interface.fetch('name')} foundation interface of Building Segment #{name} has no " \
         "#{words(labels)} entered, so it is left out of the export. Enter #{missing.length == 1 ? 'it' : 'them'} " \
         "in the Segment's settings."]
      end

      def missing_message(name)
        "Building Segment #{name} has Ground Faces and no foundation interface, so METr gets none for it. Add one " \
          "in the Segment's settings."
      end

      def no_ground_message(name, count)
        "Building Segment #{name} has #{count == 1 ? 'a foundation interface' : "#{count} foundation interfaces"} " \
          "and no Ground Face. Remove #{count == 1 ? 'it' : 'them'} in the Segment's settings, or classify its " \
          "Faces against the ground as Ground."
      end

      # `a`, `a and b`, `a, b and c`.
      def words(list)
        list.length < 2 ? list.join : "#{list[0..-2].join(', ')} and #{list.last}"
      end
    end
  end
end
