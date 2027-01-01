# frozen_string_literal: true

module PhComposer
  module Zones
    # One walk of a Model, reused for the length of one read phase.
    #
    # Resolution is the same shape every time: find the Zone occurrence a reference names, find the
    # Face inside it, and check whether that Face's id is duplicated anywhere in the Model. Each of
    # those asks `Occurrences` to walk the Model, so a gesture over N Faces walked it about 2N times.
    # Measured on SketchUp 26.1.188, that is O(targets x Model Faces): a 50-target gesture cost 459 ms
    # in a 252-Face Model and 3,352 ms in a 2,004-Face one, and the Face read had the same defect
    # through `Adjacency.state`. With the index, the 50-target gesture costs 164 ms at 2,004 Faces.
    #
    # An index walks once and answers from what it found. Every walk is lazy, so a caller that
    # passes one pays for exactly the walks it would have paid for anyway, and no more.
    #
    # **It is only valid while the Model does not change.** It holds occurrence paths, transforms
    # and the records read at walk time. What qualifies is a phase with no write in it before its
    # last resolve: a query, the part of an action that resolves targets before proposing anything,
    # and `ClassifyStep`, which resolves and checks every target before it writes the first one.
    # What does not qualify is a step that mutates and then has to see what it did, which is why
    # the adjacency cut and every other geometry step keeps walking the live Model.
    class Index
      attr_reader :model, :scope

      # The index every read of one pass shares (HandlerRequest#shared_walk), so the contributors of one export
      # preflight walk the Zones once between them. Read through it: a request that can share nothing gets its own.
      def self.for(request)
        request.shared_walk("#{FEATURE_ID}.index") { |kept| new(request.scope, :shared => kept) }
      end

      # `shared` freezes what the index hands out, down to each record and path but not the entities, because readers
      # of different features then hold the same occurrences.
      def initialize(scope_or_model, shared: false)
        @scope = Scope.coerce(scope_or_model)
        @model = @scope.model
        @shared = shared
      end

      # An index answers for the Model and Scope it walked and no other. Reads take a Scope or Model and an
      # optional index, and one open Model's (or version's) index handed to another's read would answer about
      # the wrong document while the write landed on this one. Nothing does that today; this is what stops it
      # being silent if something ever does.
      def check!(scope_or_model)
        if scope_or_model.is_a?(Scope)
          return self if scope_or_model == @scope
        elsif scope_or_model.equal?(@model) && @scope.kind == :active
          return self
        end

        raise InternalError, "This occurrence index was built for another Scope or Model."
      end

      def zones
        scan.zones
      end

      # Each Zone record on a ComponentInstance, as [entity, path].
      def strays
        scan.strays
      end

      # The Faces of one Zone occurrence, walked once per Zone however often they are asked for.
      def faces(zone)
        @faces_by_path ||= {}
        @faces_by_path[zone.path] ||= Occurrences.scan_faces(zone).tap { |faces| freeze_faces(faces) if @shared }
      end

      def all_faces
        @all_faces ||= zones.flat_map { |zone| faces(zone) }
      end

      # Every Face occurrence carrying each Face record id, so the ambiguity check inside
      # `resolve_face` is a hash lookup rather than a walk of every Zone.
      def faces_by_id
        @faces_by_id ||= all_faces.group_by { |face| Occurrences.face_record(face.entity)&.fetch("id", nil) }
                                  .reject { |id, _faces| id.nil? }
      end

      def faces_with_id(id)
        faces_by_id.fetch(id, [])
      end

      # One Face occurrence's world loops, normal, area and highest Z, measured once per read pass.
      def face_measurements(face)
        @face_measurements ||= {}
        key = [face.zone.path, face.path]
        @face_measurements.fetch(key) do
          measured = Faces::Geometry.measure(face)
          freeze_measurements(measured) if @shared
          @face_measurements[key] = measured
        end
      end

      # One Face occurrence's detached FaceGeometry, reusing its cached measurements once per read pass.
      def face_geometry(face)
        @face_geometries ||= {}
        key = [face.zone.path, face.path]
        @face_geometries.fetch(key) do
          measured = face_measurements(face)
          geometry = FaceGeometry.build(:loops_m => measured.loops_m, :normal => measured.normal,
                                        :has_glued_instances => face.entity.get_glued_instances.any?)
          freeze_geometry(geometry) if @shared
          @face_geometries[key] = geometry
        end
      end

      # The live Surface adjacency state of `face` with its stored `record`, computed once per read pass.
      def live_adjacency_state(face, record)
        return nil unless record && record["boundary_condition"] == "Surface"

        @live_adjacency_states ||= {}
        key = [face.zone.path, face.path]
        @live_adjacency_states.fetch(key) do
          @live_adjacency_states[key] = Adjacency.state(@scope, face, record, :index => self)
        end
      end

      # The volume enclosed by `zone`'s written Faces (EnclosedVolume), computed once per read pass.
      # When `written` is omitted, reads each Face's stored record and keeps those export writes (skipping
      # invalid or unreadable Face records so a Zone closure check never hides a Face finding).
      def zone_volume_m3(zone, written: nil)
        @zone_volumes ||= {}
        return @zone_volumes[zone.path] if @zone_volumes.key?(zone.path)

        loops = written || written_face_loops(zone)
        @zone_volumes[zone.path] = EnclosedVolume.m3(loops)
      end

      private

      def written_face_loops(zone)
        faces(zone).filter_map do |face|
          record = readable_face_record(face.entity)
          next unless record && Faces::Schema.problems(record).empty?

          boundary = record["boundary_condition"]
          next if boundary.nil?
          next if boundary == "Surface" && live_adjacency_state(face, record) != "current"

          face_measurements(face).loops_m
        end
      end

      def readable_face_record(entity)
        Faces::FACE_STORE.read(entity)
      rescue CodedError
        nil
      end

      def scan
        @scan ||= Occurrences.scan_zones(@scope).tap { |found| freeze_scan(found) if @shared }
      end

      def freeze_scan(found)
        found.zones.each do |zone|
          zone.record = DeepCopy.frozen(zone.record)
          [zone.path, zone].each(&:freeze)
        end.freeze
        found.strays.each { |stray| [stray.last, stray].each(&:freeze) }.freeze
      end

      def freeze_faces(faces)
        faces.each { |face| [face.path, face].each(&:freeze) }.freeze
      end

      def freeze_measurements(measured)
        DeepCopy.freeze_tree(measured.loops_m)
        measured.normal.freeze
        measured.freeze
      end

      def freeze_geometry(geometry)
        DeepCopy.freeze_tree(geometry.loops_m)
        geometry.normal.freeze
        geometry.digest.freeze
        geometry.freeze
      end
    end

    # The children of each Entities collection by persistent id, for one read over many explicit paths.
    #
    # Resolving a path finds each step by scanning its collection, so a read of N paths into one Zone
    # scanned that Zone's entities about 2N times. Measured on SketchUp 26.1.188, 5,000 Edge paths in Zones
    # of 5,000 Edges cost 10 s in `containment` and 12 s in `faces.host_context`. A lookup scans
    # each collection a read steps into once, the first time, and answers every later step from that.
    #
    # It is valid for one read only, as an Index is: it holds what each collection held when first asked.
    # SketchUp keeps one Ruby object per collection, so collections are told apart by identity.
    class ChildLookup
      def initialize
        @by_collection = {}.compare_by_identity
      end

      def matching(entities, persistent_id)
        (@by_collection[entities] ||= entities.to_a.group_by(&:persistent_id)).fetch(persistent_id, [])
      end
    end
  end
end
