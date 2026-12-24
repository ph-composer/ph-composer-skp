# frozen_string_literal: true

require "json"

module PhComposer
  module Export
    # One detached traversal of the Model for every geometry contributor. Entries contain no live
    # SketchUp object, so a contributor cannot mutate the Model or rescan a definition behind export.
    class GeometrySnapshot
      Entry = Struct.new(:kind, :path, :transform, :dictionaries, :geometry, :native_name, :native,
                         :keyword_init => true) do
        def record(dictionary)
          text = dictionaries.dig(dictionary, "record")
          return nil if text.nil?
          unless text.is_a?(String)
            raise Blocked.new("record.unreadable", "The #{dictionary} entity record is not JSON text.")
          end

          record = JSON.parse(text)
          unless record.is_a?(Hash)
            raise Blocked.new("record.unreadable", "The #{dictionary} entity record is not a JSON object.")
          end

          record
        rescue JSON::ParserError
          raise Blocked.new("record.unreadable", "The #{dictionary} entity record is not valid JSON.")
        end

        def to_h
          { "kind" => kind, "path" => path, "transform" => transform,
            "dictionaries" => dictionaries, "geometry" => geometry&.to_h }
        end
      end

      # One Edge occurrence in world SI metres. Its vertex and Face ids are the container's own, so
      # Edges connect by a shared vertex id within one occurrence; coincident points in different
      # containers are not connected. A sibling Face's path is the Edge's path with the Face id last.
      EdgeGeometry = Struct.new(:points_m, :vertex_ids, :face_ids, :keyword_init => true) do
        def self.capture(edge, transform)
          FaceGeometry.check_transform!(transform.to_a)
          points = [edge.start, edge.end].map do |vertex|
            point = vertex.position.transform(transform)
            FaceCapture.point_m(point).freeze
          end
          unless points.flatten.all?(&:finite?)
            raise CodedError.new("geometry.invalid", "An Edge has a non-finite coordinate.")
          end

          new(:points_m => points.freeze, :vertex_ids => [edge.start, edge.end].map(&:persistent_id).freeze,
              :face_ids => edge.faces.map(&:persistent_id).sort.freeze)
        end

        def to_h
          { "points_m" => points_m, "vertex_ids" => vertex_ids, "face_ids" => face_ids }
        end
      end

      # The entry kinds `keep` is asked about.
      CONTAINER_KINDS = %w[group component_instance].freeze

      attr_reader :entries, :revision, :model_dictionaries, :version_dictionaries

      # A traversal resumed by UI timers. One slice bounds both entity count and elapsed host work. Two units of
      # work cannot be interrupted: a single native Face capture, and the first reading of what a Group or component
      # with no record holds (Records::RecordFree), which an earlier walk of the same pass has usually made.
      # `keep`, when given, narrows it to the containers it keeps (see `walk`).
      class Cursor
        attr_reader :entries, :count, :model_dictionaries, :version_dictionaries

        def initialize(scope_or_model, keep: nil)
          scope = Scope.coerce(scope_or_model)
          model = scope.model
          @model_dictionaries = GeometrySnapshot.read_dictionaries(model)
          @version_dictionaries = if scope.versioned?
                                    holder = %i[group component].include?(scope.state) ? scope.entry.entity : nil
                                    holder ? GeometrySnapshot.read_dictionaries(holder) : {}.freeze
                                  else
                                    @model_dictionaries
                                  end
          root = scope.site_root.first
          @walk = GeometrySnapshot.enum_for(:walk, root.entities, root.path, root.transform, {},
                                            :scope => scope, :in_version => !scope.versioned? || scope.file?,
                                            :keep => keep)
          @entries = []
          @count = 0
          @done = false
        end

        def advance(limit: 100, budget_seconds: 0.008)
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          limit.times do
            entry = @walk.next
            @entries << entry if entry
            @count += 1
            break if Process.clock_gettime(Process::CLOCK_MONOTONIC) - started >= budget_seconds
          end
          done?
        rescue StopIteration
          @done = true
        end

        def done?
          @done
        end
      end

      # The whole Model's snapshot, or with `keep` a partial one (`walk`).
      def self.capture(scope_or_model, revision:, keep: nil)
        cursor = Cursor.new(scope_or_model, :keep => keep)
        cursor.advance until cursor.done?
        new(cursor.entries, revision, :model_dictionaries => cursor.model_dictionaries,
                                      :version_dictionaries => cursor.version_dictionaries)
      end

      # The snapshot a query or check reads: the whole Model's, or with `keep` the part of it `capture` takes. The
      # contributors of one export preflight share a single whole capture (HandlerRequest#shared_walk) and one that
      # gives `keep` reads its part of that. A whole capture can be refused for geometry outside what `keep` holds,
      # so that reader then captures its own part, as any request does whose pass keeps no walk.
      def self.shared(request, keep: nil)
        whole = kept_whole(request)
        raise whole if whole.is_a?(CodedError) && keep.nil?
        return keep ? whole.part(keep) : whole if whole.is_a?(self)

        capture(request.scope, :revision => request.session.revision, :keep => keep)
      end

      # What the whole capture gave this pass, its refusal included, so a refused Model is not walked again for each
      # reader; nil when the pass keeps no walk.
      def self.kept_whole(request)
        request.shared_walk("ph_composer.export.geometry_snapshot") do |kept|
          capture(request.scope, :revision => request.session.revision).freeze_contents if kept
        rescue CodedError => error
          error
        end
      end

      # Yields an Entry for each entity the snapshot keeps and nil as a progress tick: for an entity it does
      # not keep, and for each child read while capturing a component definition the first time it is met
      # (native_facts). Cursor#count therefore measures traversal work, not entities. Faces and Edges inside
      # a cutting component are walked but not captured (`capture_geometry` false): the component's own
      # definition facts describe them.
      #
      # A Group or component that holds no record at any depth, with none on any container above it, is one tick and
      # is not entered: no record says what its Faces and Edges are, so no section can read them (`passed_by?`).
      #
      # `keep`, when given, takes a Group's or ComponentInstance's detached dictionaries and says whether the
      # snapshot holds it. The walk then still descends every container it does not pass by, but captures only
      # each container `keep` holds and everything inside it, exactly as a whole walk would; it reads no Face or
      # Edge outside them, and no other container's definition facts. Entry paths and transforms are the whole
      # walk's.
      def self.walk(entities, path, transform, definitions = {}, capture_geometry: true, scope: nil,
                    in_version: true, keep: nil, record_above: false, &block)
        entities.each do |entity|
          container = entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
          next if container && outside_scope?(entity, scope, in_version)

          entered = container && !passed_by?(entity, scope, record_above)
          face = !container && capture_geometry && !keep && entity.is_a?(Sketchup::Face)
          # Anything else the walk does not capture is a tick, read no further: a container it passes by, a Face or
          # Edge inside a cutting component or outside what `keep` holds, and any other entity.
          unless entered || face || (capture_geometry && !keep && entity.is_a?(Sketchup::Edge))
            block.call(nil)
            next
          end

          child_path = path + [entity.persistent_id]
          dictionaries = read_dictionaries(entity)
          if face
            block.call(Entry.new(:kind => "face", :path => child_path.freeze, :transform => transform.to_a.freeze,
                                 :dictionaries => dictionaries, :geometry => FaceCapture.call(entity, transform)))
          elsif !container
            block.call(Entry.new(:kind => "edge", :path => child_path.freeze, :transform => transform.to_a.freeze,
                                 :dictionaries => dictionaries, :geometry => EdgeGeometry.capture(entity, transform)))
          else
            child_transform = transform * entity.transformation
            kept = keep.nil? || keep.call(dictionaries)
            if kept
              kind = entity.is_a?(Sketchup::Group) ? "group" : "component_instance"
              block.call(Entry.new(:kind => kind, :path => child_path.freeze,
                                   :transform => child_transform.to_a.freeze, :dictionaries => dictionaries,
                                   :geometry => nil, :native_name => entity.name.to_s.dup.freeze,
                                   :native => native_facts(entity, definitions, &block)))
            else
              block.call(nil)
            end
            cuts = entity.is_a?(Sketchup::ComponentInstance) && entity.definition.behavior.cuts_opening?
            inside_version = in_version || (!scope&.entry.nil? && entity.equal?(scope.entry.entity))

            child_entities = entity.is_a?(Sketchup::Group) ? entity.entities : entity.definition.entities
            walk(child_entities, child_path, child_transform, definitions,
                 :capture_geometry => capture_geometry && !cuts, :scope => scope,
                 :in_version => inside_version, :keep => kept ? nil : keep,
                 :record_above => record_above || speaks_for_contents?(entity, dictionaries), &block)
          end
        end
      end

      # Whether the walk leaves out the container `entity`: one every walk passes by
      # (Records::EntityStore.skips_walk?), an inactive Building Version, or anything outside the one a version
      # scope reads.
      def self.outside_scope?(entity, scope, in_version)
        return true if Records::EntityStore.skips_walk?(entity)
        return false unless scope
        return scope.skip_outside_version?(entity) unless in_version

        scope.versioned? && !scope.file? && BuildingVersions.version_entity?(entity)
      end

      # Whether the walk passes `container` by as holding nothing an export reads. Its geometry counts only through a
      # record: one on it or inside it, or one above it, as a Zone's own Faces in a plain Group inside the Zone and
      # the Faces of a plain Group inside a marked shading Group do. `record_above` says a container above has one.
      def self.passed_by?(container, scope, record_above)
        !record_above && !scope.nil? && scope.record_free?(container)
      end

      # Whether a record on `container` can say what the geometry inside it is. Any dictionary counts, registered or
      # not, but the ones a Building Version keeps on its own container: they describe the version, and before the
      # Model has a version the same records are on the Model.
      def self.speaks_for_contents?(container, dictionaries)
        return false if dictionaries.empty?

        !BuildingVersions.only_version_records?(container, dictionaries.keys, Registry.current.catalog)
      end

      def self.native_facts(entity, definitions, &block)
        return nil unless entity.is_a?(Sketchup::ComponentInstance)

        definition = entity.definition
        # A detached Face capture remains the smallest resumable native work unit.
        facts = definitions[definition.persistent_id] ||= definition_facts(definition) { block.call(nil) }
        { "definition" => facts, "definition_name" => definition.name.to_s.dup.freeze,
          "glued_to_id" => entity.glued_to&.persistent_id }.freeze
      end

      # One component definition as detached facts: its dictionaries, behaviour and each direct child
      # Face or Edge in definition coordinates. Authoring captures a live definition the same way, so
      # authoring and export compare one shape. The block, if given, runs after each child.
      def self.definition_facts(definition)
        children = definition.entities.map do |child|
          captured = definition_entity(child)
          yield if block_given?
          captured
        end
        { "id" => definition.persistent_id, "dictionaries" => read_dictionaries(definition),
          "cuts_opening" => definition.behavior.cuts_opening?, "is2d" => definition.behavior.is2d?,
          "entities" => children.freeze }.freeze
      end

      def self.definition_entity(entity)
        result = { "dictionaries" => read_dictionaries(entity) }
        if entity.is_a?(Sketchup::Face)
          result.merge("kind" => "face", "geometry" => FaceCapture.call(entity, Geom::Transformation.new).to_h)
        elsif entity.is_a?(Sketchup::Edge)
          points = [entity.start.position, entity.end.position].map do |point|
            FaceCapture.point_m(point).freeze
          end
          result.merge("kind" => "edge", "points_m" => points.freeze)
        else
          result.merge("kind" => "other")
        end.freeze
      end
      private_class_method :kept_whole, :outside_scope?, :passed_by?, :speaks_for_contents?, :native_facts,
                           :definition_entity

      # Every PH-Composer dictionary on one entity or Model, detached. Public for Cursor, which reads
      # the Model's own dictionaries before it walks.
      def self.read_dictionaries(entity)
        Array(entity.attribute_dictionaries).each_with_object({}) do |dictionary, result|
          next unless dictionary.name.start_with?("#{DICTIONARY_PREFIX}.")

          values = {}
          dictionary.each { |key, value| values[key.to_s] = DeepCopy.call(value) }
          result[dictionary.name] = values.freeze
        end.freeze
      end

      def initialize(entries, revision, model_dictionaries: {}, version_dictionaries: model_dictionaries)
        @entries = entries.freeze
        @revision = revision
        @model_dictionaries = model_dictionaries.freeze
        @version_dictionaries = version_dictionaries.freeze
      end

      # The part of this whole snapshot that `capture` takes with the same `keep`: each container it holds and
      # everything inside, in order. The walk records a container before its contents, so one pass finds them.
      def part(keep)
        held = nil
        inside = entries.select do |entry|
          next true if held && contains?(held, entry)

          held = CONTAINER_KINDS.include?(entry.kind) && keep.call(entry.dictionaries) ? entry : nil
        end
        self.class.new(inside, revision, :model_dictionaries => model_dictionaries,
                                         :version_dictionaries => version_dictionaries)
      end

      # Freezes everything the snapshot hands out, so no reader of a shared one changes what the next sees. Entries
      # of one component share its definition's facts, which are frozen once. Returns the snapshot.
      def freeze_contents
        definitions = {}.compare_by_identity
        [model_dictionaries, version_dictionaries].each { |dictionaries| DeepCopy.freeze_tree(dictionaries) }
        entries.each do |entry|
          DeepCopy.freeze_tree(entry.dictionaries)
          entry.geometry&.each { |value| DeepCopy.freeze_tree(value) }
          entry.geometry&.freeze
          facts = entry.native&.fetch("definition")
          definitions[facts] ||= DeepCopy.freeze_tree(facts) if facts
          entry.freeze
        end
        self
      end

      def dictionaries_for(kind)
        kind.home == :version ? version_dictionaries : model_dictionaries
      end

      def records(dictionary, kind: nil)
        entries.filter_map do |entry|
          next if kind && entry.kind != kind

          record = entry.record(dictionary)
          [entry, record] if record
        end
      end

      # Indexed by path on first use, so a contributor resolving one path per Face does not rescan the entries.
      def entry_at(path, kind: nil)
        @by_path ||= entries.group_by(&:path)
        matches = @by_path.fetch(path, []).select { |entry| !kind || entry.kind == kind }
        if matches.length > 1
          raise Blocked.new("target.ambiguous", "An export occurrence path resolves more than once.")
        end

        matches.first
      end

      def descendants(parent, kind: nil)
        entries.select { |entry| (!kind || entry.kind == kind) && contains?(parent, entry) }
      end

      # Whether `entry` lies strictly inside `parent`, by occurrence path.
      def contains?(parent, entry)
        entry.path.length > parent.path.length && entry.path[0, parent.path.length] == parent.path
      end
    end

    # The existing metadata-safe record reader plus the one shared geometry snapshot.
    class SnapshotReader
      attr_reader :snapshot

      def initialize(records, snapshot, registry: Registry.current)
        @records = records
        @snapshot = snapshot
        @registry = registry
        @projections = {}
        @reading = nil
      end

      # Contributors share detached projections without repeating assessment or native reads.
      def projection(key)
        @projections.fetch(key) { @projections[key] = yield }
      end

      # Runs the block as the contributor for `section`: findings name it, and `section` reads only what
      # it declared.
      def within(section, &block)
        previous = @reading
        @reading = section
        @records.within(section, &block)
      ensure
        @reading = previous
      end

      # The detached projection another contributor registered, computed once per export. The reading
      # contributor must declare `name` in its `requires:`; registration has checked the layer.
      def section(name)
        reading = @registry.export_contributors[@reading]
        unless reading && reading.requires.include?(name)
          raise InternalError, "#{@reading.inspect} reads #{name} without declaring it in requires."
        end

        provider = @registry.export_contributors.fetch(name)
        raise InternalError, "#{name} registers no projection." unless provider.projection

        projection([:section, name]) { within(name) { provider.projection.call(self) } }
      end

      def records(*arguments, **keywords)
        @records.records(*arguments, **keywords)
      end

      def entity_record(record, fields:, target_kind: nil, path: nil, user_data: false, part: nil)
        @records.entity_record(record, :fields => fields, :target_kind => target_kind, :path => path,
                                       :user_data => user_data, :part => part)
      end

      def capture_entity(record, target_kind:, path:)
        @records.capture_entity(record, :target_kind => target_kind, :path => path)
      end

      def capture_record(record, target_kind:)
        @records.capture_record(record, :target_kind => target_kind)
      end

      # The declared fields of `namespace` envelopes on `target_kind` occurrences, as
      # `{"id", "path", "payload"}` rows (`path` null on a catalog record); the reading contributor must hold
      # that claim.
      def entity_projection(namespace, target_kind)
        @records.entity_projection(namespace, target_kind, :reader => @reading)
      end

      def findings
        @records.findings
      end

      def note(code, object_id, message)
        @records.note(code, object_id, message)
      end

      def reconcile!
        @records.reconcile!
      end
    end
  end
end
