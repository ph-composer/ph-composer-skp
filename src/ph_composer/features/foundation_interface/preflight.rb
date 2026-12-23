# frozen_string_literal: true

module PhComposer
  module FoundationInterface
    # `ph_composer.foundation_interface.export_preflight`, over each exported Building Segment; none of its rows
    # blocks.
    #
    # - Ground Faces and no foundation interface: the type is the consultant's call, so none is added for them.
    # - An interface with a value that has no entry, none found in the Model and no default: it is left out of the
    #   export whole, so no stand-in number reaches METr looking like a real one.
    # - An interface and no Ground Face.
    #
    # Each row's `locate` runs `foundation_interface.locate`, which opens the Segment's settings dialog, where its
    # Foundation section is.
    module Preflight
      NAME = "#{FEATURE_ID}.export_preflight"
      LOCATE = "#{FEATURE_ID}.locate"
      LOCATE_PARAMS = SchemaShapes.object({
        "building_segment_id" => SchemaShapes.id("bsg", "The Building Segment whose settings dialog opens.")
      }).freeze

      module_function

      def install(feature)
        feature.query(NAME, :description => "Foundation interface export checks: a Building Segment with Ground " \
                                            "Faces and no foundation interface, an interface with a value missing, " \
                                            "which is left out of the export, and an interface on a Segment with " \
                                            "no Ground Face. Never blocks.",
                            :refuses => Zones::Refuses::READ, :params => SchemaShapes.object({}),
                            :result => Export::PREFLIGHT_RESULT, :examples => [{}]) { |request| call(request) }
        feature.view_command(LOCATE, :description => "Open the Zones tab and a Building Segment's settings dialog, " \
                                                     "where its foundation interfaces are set.",
                                     :refuses => %w[session.inactive], :params => LOCATE_PARAMS,
                                     :side_effects => "Opens or raises the panel on the Zones tab.",
                                     :result => SchemaShapes.object({ "opened" => { "type" => "boolean" } }),
                                     :examples => [{ "building_segment_id" => "bsg_Ab12Cd34Ef56" }]) do |request|
          request.session.open_in_panel("ph_composer.zones",
                                        { "segmentSettings" => request.params.fetch("building_segment_id") })
          { "opened" => true }
        end
      end

      # What the checks read from one snapshot of the Model: the ids of the exported Segments whose merged Room keeps
      # a Ground Face, and each Segment's Suggestion::Found list by id.
      Reading = Struct.new(:ground_ids, :found, keyword_init: true)

      # The exported Segments come from the live Zones, so an interface with a value missing is named whatever the
      # geometry holds. Which Segments have Ground Faces, and what the Model gives each interface, is read from a
      # snapshot, as the export would write them (`segment_envelope`, Live), so Zones' Face storage stays its own.
      def call(request)
        records = Zones::Index.for(request).zones.map(&:record)
        ids = records.select { |record| Zones::Schema.exported?(record) }
                     .map { |record| record.fetch("building_segment_id") }.uniq.sort
        model = ids.all? { |id| readable?(request, id) } ? model_reading(request, ids) : nil
        { "findings" => ids.flat_map { |id| segment_rows(request, id, model) }, "repairs" => [] }
      end

      # The Reading, or nil when the snapshot or a record it reads is refused. The export would stop on that
      # refusal, and the check that owns it says why, so the Ground rows and the Model's values are left out rather
      # than guessed.
      def model_reading(request, ids)
        Live.reading(request) do |reader|
          ground = InterfaceExport.exported_zones(reader).filter_map { |id, zones| id if ground?(reader, id, zones) }
          found = ids.to_h do |id|
            types = Segment.read(request, id).dig("values", Segment::INTERFACES).map { |entry| entry.fetch("type") }
            [id, types.empty? ? [] : Live.suggest(reader, id, types)]
          end
          Reading.new(:ground_ids => ground, :found => found)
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

      # Whether the Room PHX merges from the Segment's exported Zones `zones` keeps a Ground Face.
      def ground?(reader, id, zones)
        entries = zones.map { |row| row.fetch("zone_id") }.uniq
                       .filter_map { |zone_id| Zones::ExportProjection.zone_entry(reader, zone_id)&.first }
        Zones::Faces::ExportProjection.segment_envelope(reader, entries, id)
                                      .any? { |face| face.boundary_condition == "Ground" }
      end

      # One Segment's rows; `model` is `model_reading`. A Segment whose record or interfaces cannot be read gives
      # none: the record check blocks the export on it.
      def segment_rows(request, id, model)
        read = Segment.read(request, id)
        return [] unless [nil, "understood"].include?(read.fetch("extension_status"))

        name = request.engine.find(Segment::SEGMENT_KIND, id).fetch("name")
        found = model ? model.found.fetch(id, []) : []
        interfaces = Segment.interfaces(read.fetch("values"), found.map(&:values))
        rows = interfaces.each_with_index.filter_map do |interface, index|
          value_missing(name, interface, model && found[index])
        end
        rows.concat(ground_rows(name, interfaces, model.ground_ids.include?(id))) if model
        locate = { "name" => LOCATE, "params" => { "building_segment_id" => id } }
        rows.map do |code, message|
          { "code" => code, "section" => InterfaceExport::SECTION, "object_id" => id, "message" => message,
            "blocks_export" => false, "locate" => DeepCopy.call(locate) }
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

      # `found` is the interface's Suggestion::Found, or nil when the Model could not be read.
      def value_missing(name, interface, found)
        missing = interface.fetch("missing")
        return if missing.empty?

        labels = missing.map { |key| Segment::VALUES.fetch(key).label }
        where = found ? "entered or found in the Model" : "entered"
        reasons = found ? missing.map { |key| found.reasons.fetch(key) }.uniq.join(" ") : ""
        [Codes::VALUE_MISSING,
         "The #{interface.fetch('name')} foundation interface of Building Segment #{name} has no " \
         "#{words(labels)} #{where}, so it is left out of the export. #{"#{reasons} " unless reasons.empty?}" \
         "Enter #{missing.length == 1 ? 'it' : 'them'} under Foundation in the Segment's settings."]
      end

      def missing_message(name)
        "Building Segment #{name} has Ground Faces and no foundation interface, so METr gets none for it. Add one " \
          "under Foundation in the Segment's settings."
      end

      def no_ground_message(name, count)
        "Building Segment #{name} has #{count == 1 ? 'a foundation interface' : "#{count} foundation interfaces"} " \
          "and no Ground Face. Remove #{count == 1 ? 'it' : 'them'} under Foundation in the Segment's settings, or " \
          "classify its Faces against the ground as Ground."
      end

      # `a`, `a and b`, `a, b and c`.
      def words(list)
        list.length < 2 ? list.join : "#{list[0..-2].join(', ')} and #{list.last}"
      end
    end
  end
end
