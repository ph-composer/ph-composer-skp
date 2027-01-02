# frozen_string_literal: true

module PhComposer
  module Spaces
    # `transform` maps the entity's own contents to world; for a Floor Segment, which has no contents,
    # it maps the Face's vertices (its Volume's contents) to world. Paths run from the Model root.
    SegmentOccurrence = Struct.new(:entity, :path, :transform, :record, :shared, :locked, keyword_init: true) do
      # A Face has no storage of its own: whatever shares it is above it.
      def shared_above
        shared
      end

      def reference
        { "floor_segment_id" => record.fetch("id"), "entity_path" => path.dup }
      end
    end

    # `nested` is a Volume below another container inside its Space rather than directly in it. On
    # every occurrence `shared` is storage another placement writes through and `locked` a lock the user
    # set, on the entity or a container above it. A Volume's own lock is its protection and is not one.
    # `shared_above` is storage shared by a container above the entity rather than by its own definition:
    # making the entity unique cannot isolate that.
    VolumeOccurrence = Struct.new(:entity, :path, :transform, :record, :segments, :nested, :shared, :shared_above,
                                  :locked, keyword_init: true) do
      def reference
        { "volume_id" => record.fetch("id"), "entity_path" => path.dup }
      end
    end

    # A Face with no Floor Segment record directly inside a Volume (a Floor candidate) or loose at a
    # Space's root (a candidate for a new Volume). `volume` is set for the first, `space` for the second.
    UnmarkedFace = Struct.new(:entity, :path, :transform, :space, :volume, :shared, :locked, keyword_init: true)

    # `shared` is storage another placement writes through, `shared_above` as for a Volume; `locked` a
    # lock on the Space or above it; `outer` the Space this one sits inside, when it is nested.
    SpaceOccurrence = Struct.new(:entity, :path, :transform, :record, :volumes, :shared, :shared_above, :locked,
                                 :outer, keyword_init: true) do
      def reference
        { "space_id" => record.fetch("id"), "entity_path" => path.dup }
      end
    end

    # One walk of a Model: every Space occurrence with its Volumes and Floor Segments, and the records
    # found where the hierarchy does not put them. Valid only while the Model is unchanged.
    Scan = Struct.new(:spaces, :orphan_volumes, :misplaced_segments, :unmarked_faces, keyword_init: true) do
      def volumes
        spaces.flat_map(&:volumes)
      end

      # Every Floor Segment in a Volume, a Volume outside every Space included.
      def segments
        (volumes + orphan_volumes).flat_map(&:segments)
      end
    end

    # Bounded reads of the Space hierarchy. A Space's Zone is the `zone_id` on its record, not where its
    # Group sits (Membership); the walk reads only Spaces' own records and includes every placement of
    # shared storage and every orphan, so a copied identity stays visible.
    module Occurrences
      module_function

      # `strict` says which records must read: true, every one (the reads, which report what does not);
      # a path, those at or below it, so a repair scoped to one occurrence does not depend on every other
      # record in the Model reading; false, none, for an inventory that only answers which ids exist. A
      # record that need not read and does not is left out, as though it were not there.
      def scan(scope_or_model, strict: true)
        scope = Scope.coerce(scope_or_model)
        found = Scan.new(:spaces => [], :orphan_volumes => [], :misplaced_segments => [], :unmarked_faces => [])
        reader = lambda do |store, kind, entity, path|
          read(store, kind, entity)
        rescue CodedError
          raise if strict == true || (strict.is_a?(Array) && path[0, strict.length] == strict)

          nil
        end
        scope.building_roots.each do |root|
          walk(root.entities, root.path, root.transform,
               :found => found, :reader => reader, :shared => root.shared, :locked => root.locked,
               :scope => scope)
        end
        found
      end

      # The strict scan every read of one pass shares (HandlerRequest#shared_walk): the Spaces read and the offset
      # check of one export preflight. A kept scan is frozen down to each record and path, but not the entities,
      # since a reader must not change what the next one sees.
      def shared(request)
        request.shared_walk("#{FEATURE_ID}.scan") do |kept|
          found = scan(request.scope)
          kept ? freeze_scan(found) : found
        end
      end

      def freeze_scan(found)
        volumes = found.volumes + found.orphan_volumes
        segments = found.segments + found.misplaced_segments
        found.spaces.each { |space| space.volumes.freeze }
        volumes.each { |volume| volume.segments.freeze }
        (found.spaces + volumes + segments).each do |occurrence|
          occurrence.record = DeepCopy.frozen(occurrence.record)
          [occurrence.path, occurrence].each(&:freeze)
        end
        found.unmarked_faces.each { |face| [face.path, face].each(&:freeze) }
        found.each(&:freeze).freeze
      end

      # Every Space outside every Building Version, as the spaces of a Scan holding nothing else: what no other
      # read sees, for the active version a Space can move into. It looks through Groups and components, never
      # at a Face or inside a Space, and leaves out a record that does not read. `volumes` is empty on each.
      def outside(scope)
        found = Scan.new(:spaces => [], :orphan_volumes => [], :misplaced_segments => [], :unmarked_faces => [])
        return found unless scope.kind == :active && scope.entry

        root = scope.site_root.first
        walk_outside(root.entities, root.path, root.transform, found.spaces, {}, :shared => root.shared,
                                                                                 :locked => root.locked,
                                                                                 :scope => scope)
        found
      end

      # `barren` holds the definitions found to have no Space below them, so a component placed many times, such
      # as a tree on the site, is walked once. A Space's record is on its placement, so each is read first.
      def walk_outside(entities, path, transform, spaces, barren, shared:, locked:, scope:)
        entities.to_a.each do |entity|
          next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          next if BuildingVersions.version_entity?(entity) || ExcludedTags.passed_by?(scope.model, entity)

          at = { :path => path + [entity.persistent_id], :transform => transform * entity.transformation,
                 :shared => shared || shared_storage?(entity), :locked => locked || entity.locked? }
          before = spaces.length
          if SPACE_STORE.marks?(entity)
            record = outside_record(entity)
            spaces << SpaceOccurrence.new(:entity => entity, :record => record, :volumes => [],
                                          :shared_above => shared, **at) if record
            next
          end
          next if barren[entity.definition]
          next barren[entity.definition] = true if scope.record_free?(entity)

          walk_outside(contents(entity), at.fetch(:path), at.fetch(:transform), spaces, barren,
                       :shared => at.fetch(:shared), :locked => at.fetch(:locked), :scope => scope)
          barren[entity.definition] = true if spaces.length == before
        end
      end

      def outside_record(entity)
        read(SPACE_STORE, SPACE, entity)
      rescue CodedError
        nil
      end

      def read(store, kind, entity)
        record = store.read(entity)
        record && Spaces.validate!(kind, record)
      end

      def walk(entities, path, transform, found:, reader:, scope:, shared: false, locked: false, space: nil,
               volume: nil, direct: false)
        entities.each do |entity|
          child_path = path + [entity.persistent_id]
          if entity.is_a?(Sketchup::Face)
            face(entity, child_path, transform, found, volume, direct, :shared => shared, :locked => locked,
                                                                       :reader => reader, :space => space)
          elsif entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
            container(entity, child_path, transform, found, :shared => shared, :locked => locked, :space => space,
                                                            :volume => volume, :direct => direct, :reader => reader,
                                                            :scope => scope)
          end
        end
      end

      def face(entity, path, transform, found, volume, direct, shared:, locked:, reader:, space: nil)
        record = reader.call(FLOOR_SEGMENT_STORE, FLOOR_SEGMENT, entity, path)
        unless record
          if direct && (volume || space)
            found.unmarked_faces << UnmarkedFace.new(:entity => entity, :path => path, :transform => transform,
                                                     :space => volume ? nil : space, :volume => volume,
                                                     :shared => shared, :locked => locked)
          end
          return
        end

        occurrence = SegmentOccurrence.new(:entity => entity, :path => path, :transform => transform, :record => record,
                                           :shared => shared, :locked => locked)
        volume && direct ? volume.segments << occurrence : found.misplaced_segments << occurrence
      end

      # A container with no record in it is passed by: a Face in it, even inside a Volume, is not directly in the
      # Volume, so it is no Floor candidate.
      def container(entity, path, transform, found, shared:, locked:, space:, volume:, direct:, reader:, scope:)
        version_container = BuildingVersions.version_entity?(entity)
        return if (version_container && !scope.file?) || scope.record_free?(entity)

        carried = transform * entity.transformation
        child_shared = shared || shared_storage?(entity)
        space_record = reader.call(SPACE_STORE, SPACE, entity, path)
        volume_record = reader.call(VOLUME_STORE, VOLUME, entity, path)
        # A Volume's own lock is its protection, which Spaces writes; any other lock is the user's.
        child_locked = locked || (entity.locked? && volume_record.nil?)
        context = { :found => found, :shared => child_shared, :locked => child_locked, :reader => reader,
                    :scope => scope }
        if space_record
          inner = SpaceOccurrence.new(:entity => entity, :path => path, :transform => carried, :record => space_record,
                                      :volumes => [], :shared => child_shared, :shared_above => shared,
                                      :locked => child_locked, :outer => space)
          found.spaces << inner
          walk(contents(entity), path, carried, **context, :space => inner, :direct => true)
        elsif volume_record
          occurrence = VolumeOccurrence.new(:entity => entity, :path => path, :transform => carried,
                                            :record => volume_record, :segments => [],
                                            :nested => !(direct && volume.nil?), :shared => child_shared,
                                            :shared_above => shared, :locked => child_locked)
          space ? space.volumes << occurrence : found.orphan_volumes << occurrence
          walk(contents(entity), path, carried, **context, :space => space, :volume => occurrence, :direct => true)
        else
          walk(contents(entity), path, carried, **context, :space => space, :volume => volume, :direct => false)
        end
      end

      # A Group whose definition another Group shares, or any ComponentInstance, is storage more than
      # one placement writes through (context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit contexts").
      def shared_storage?(entity)
        return true if entity.is_a?(Sketchup::ComponentInstance)

        definition = entity.respond_to?(:definition) ? entity.definition : nil
        !definition.nil? && definition.respond_to?(:instances) && definition.instances.length > 1
      end

      def contents(container)
        container.is_a?(Sketchup::Group) ? container.entities : container.definition.entities
      end

      # The entity a root-to-entity path names, through Groups and ComponentInstances; nil when the path
      # no longer resolves to exactly one entity at each step.
      def entity_at(model, path, lookup: nil)
        OccurrencePath.entity_at(model, path, :lookup => lookup)
      end

      private_class_method :walk, :face, :container, :contents, :walk_outside, :outside_record, :freeze_scan
    end
  end
end
