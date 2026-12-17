# frozen_string_literal: true

module PhComposer
  module FoundationInterface
    # Reads the Model for the foundation suggestion: the Faces of every exported Zone, as detached Suggestion::Face
    # values, from one captured snapshot. The `segment.suggest` query and the checks capture their own, of the Zones
    # alone; the export passes the reader it already holds, of the whole Model, so the dialog and the file read the
    # same values. Zones and Faces are read through their export sections' projections and Assemblies through
    # theirs, which the export section declares in `requires:`; a Zone in no Building Segment is not read.
    module Live
      ZONES = Zones::ExportProjection::SECTION
      FACES = Zones::Faces::ExportProjection::SECTION
      CONSTRUCTIONS = Assemblies::ExportProjection::SECTION
      ZONE_CONTAINER = Zones::ExportProjection.method(:zone_container?)

      module_function

      # Yields a reader over a fresh snapshot of every Zone and everything inside it, reading as the foundation
      # export section, and returns the block's value. Nothing outside the Zones is read: on a 27-Zone Model the
      # whole-Model snapshot took about 1 s on the host (context/CONTRACTS.md, "Values from the Model"). A Zone, Face
      # or record the export would refuse raises its CodedError here too.
      def reading(request)
        snapshot = Export::GeometrySnapshot.capture(request.scope, :revision => request.session.revision,
                                                                   :keep => ZONE_CONTAINER)
        records = Export::RecordReader.new(request.engine, request.registry.catalog,
                                           :claims => Export::Collection.claims(request.registry),
                                           :reserved => Export::Collection.reserved(request.registry))
        reader = Export::SnapshotReader.new(records, snapshot, :registry => request.registry)
        reader.within(InterfaceExport::SECTION) { yield reader }
      end

      # The `segment.suggest` answer: each of `types` as the Model gives it on Building Segment `segment_id`, and what
      # the Segment has against the ground. Where the export would refuse what is read of the Zones, every value has
      # that reason, `ground` is null and `unreadable` says why.
      def answer(request, segment_id, types)
        found, ground = reading(request) do |reader|
          [suggest(reader, segment_id, types), Suggestion.ground(faces(reader), segment_id)]
        end
        { "id" => segment_id, "interfaces" => found.map(&:to_h), "ground" => ground, "unreadable" => nil }
      rescue CodedError => error
        reason = "The Model cannot be read: #{error.message}"
        { "id" => segment_id, "interfaces" => types.map { |type| Suggestion.none(type, reason).to_h },
          "ground" => nil, "unreadable" => error.message }
      end

      # The suggestion for each of `types` on Building Segment `segment_id`, from `reader`.
      def suggest(reader, segment_id, types)
        Suggestion.call(faces(reader), segment_id, types)
      end

      # Every Face of an exported Zone, read once per reader. A Face with no valid record is unclassified.
      def faces(reader)
        reader.projection(:foundation_interface_faces) do
          zones = reader.section(ZONES).select { |row| row.fetch("exported") && row["building_segment_id"] }
                        .to_h { |row| [row.fetch("zone_id"), row] }
          constructions = reader.section(CONSTRUCTIONS)
          reader.section(FACES).filter_map do |context|
            zone = zones[context["zone_id"]]
            next unless zone && !context.fetch("left_out")

            face(context, zone, constructions)
          end
        end
      end

      def face(context, zone, constructions)
        record = context["record"] || {}
        construction = constructions[record["assembly_id"]] || {}
        geometry = context.fetch("geometry")
        Suggestion::Face.new(:zone_id => zone.fetch("zone_id"), :zone_name => zone.fetch("name"),
                             :segment_id => zone.fetch("building_segment_id"), :face_type => record["face_type"],
                             :boundary_condition => record["boundary_condition"], :loops_m => geometry.loops_m,
                             :area_m2 => geometry.area_m2,
                             :r_construction_m2k_w => construction["r_construction_m2k_w"],
                             :thickness_m => construction["thickness_m"])
      end
      private_class_method :face
    end
  end
end
