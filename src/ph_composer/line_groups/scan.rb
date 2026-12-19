# frozen_string_literal: true

module PhComposer
  module LineGroups
    # One walk of the Model finds every line group occurrence and its assigned Edges, through Groups and components,
    # once per placement. It writes nothing; a record that cannot be read is a row, never a raise.
    module Scan
      # An unreadable record's message can quote stored text of any length; a row is cut here.
      MAX_MESSAGE = RecordQueries::MAX_MESSAGE
      # One readable line group occurrence as the walk finds it: its root-to-Group path, record and name, the Edges
      # directly in it carrying an assignment record, the transform mapping its contents to world, and whether another
      # placement draws its storage.
      Occurrence = Struct.new(:path, :record, :name, :edges, :transform, :shared, keyword_init: true)
      # One assigned Edge occurrence, detached, its record read and checked: `path` is root to Edge; `group` is its line
      # group occurrence as `{ "group_id", "group_path", "name", <link_key>, "in_zone" }`; `points_m` are its two world
      # endpoints in metres and `vertex_ids` its two vertices' persistent ids, in the same order; `shared` as the
      # occurrence's.
      Edge = Struct.new(:path, :group, :record, :points_m, :vertex_ids, :shared, keyword_init: true)
      # A group whose stored record was read but fails its schema: its root-to-Group path, record and name. The walk
      # lists it as unreadable and reads none of its Edges; a linked record's delete still meets it
      # (GroupOperations.names_by_link).
      Invalid = Struct.new(:path, :record, :name, keyword_init: true)
      Walk = Struct.new(:groups, :unreadable, :invalid_groups, keyword_init: true)
      Container = Struct.new(:entities, :path, :world_transform, :shared, keyword_init: true)

      module_function

      # Every readable assignment of every readable occurrence as an Edge, and the group and Edge records that cannot be
      # read, each as `{ path, code, message }`, sorted by path. A record failing its schema, another schema version
      # included, is unreadable; an Edge whose group cannot be read is not read. With `zones`, the spec's containment
      # query says which groups a Zone holds, which only findings read; without it no group is held, so a read that
      # reports no finding does not refuse for an unreadable Zone record. `walked` is a `walk` the caller already made.
      def edges(spec, request, zones: true, walked: walk(spec, request.scope))
        groups, unreadable = walked
        unreadable = unreadable.dup
        held = GroupOperations.contained(spec, request, zones ? groups.map(&:path) : [])
                              .to_h { |row| [row.fetch("path"), !row["zone"].nil?] }
        found = groups.flat_map do |occurrence|
          path = occurrence.path
          group = { "group_id" => occurrence.record.fetch("id"), "group_path" => path, "name" => occurrence.name,
                    spec.link_key => occurrence.record[spec.link_key], "in_zone" => held.fetch(path, false) }
          occurrence.edges.filter_map { |edge| detach(spec, edge, group, occurrence, unreadable) }
        end
        [found, unreadable.sort_by { |row| row.fetch("path") }]
      end

      # Returns [readable occurrences, unreadable rows, invalid group records]. Transforms compose from the root
      # regardless of the active edit path (context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit contexts").
      def walk(spec, scope_or_model, edge_ids: nil)
        scope = Scope.coerce(scope_or_model)
        found = Walk.new(:groups => [], :unreadable => [], :invalid_groups => [])
        pending = scope.building_roots.map do |root|
          Container.new(:entities => root.entities, :path => root.path,
                        :world_transform => root.transform, :shared => root.shared)
        end
        until pending.empty?
          container = pending.shift
          container.entities.each do |entity|
            count_edge_id(spec, entity, edge_ids) if edge_ids
            contents = LineGroups.contents(entity)
            next unless contents
            next if (!scope.file? && BuildingVersions.version_entity?(entity)) || scope.record_free?(entity)

            child = Container.new(:entities => contents, :path => container.path + [entity.persistent_id],
                                  :world_transform => container.world_transform * entity.transformation,
                                  :shared => container.shared || shared?(entity))
            read_group(spec, entity, child, found) if spec.group?(entity)
            pending << child
          end
        end
        found.to_a
      end

      # The Type and linked equipment inventories use the same detached facts. The block
      # discards native Groups, Edges and transforms before the result crosses generations.
      # Count even stranded Edges and those in invalid groups for copied-selection flags.
      def inventory(spec, request)
        generation = request.snapshot_reads&.model_generation
        return yield walk(spec, request.scope) unless generation && request.scope.kind == :active
        return yield walk(spec, request.scope) unless generation == request.session.panel_generations.model_generation

        cache = request.session.feature_state([:line_inventory, spec.edge_kind]) { {} }
        key = [generation, request.scope.cache_key]
        return cache.fetch(:projection) if cache[:key] == key

        edge_ids = Hash.new(0)
        projection = yield walk(spec, request.scope, :edge_ids => edge_ids)
        if generation == request.session.panel_generations.model_generation
          PanelOccurrenceCounts.for(request, spec.edge_kind).remember(generation, edge_ids)
          cache.replace(:key => key, :projection => projection)
        end
        projection
      end

      def count_edge_id(spec, entity, edge_ids)
        return unless entity.is_a?(Sketchup::Edge) && spec.edge_store.marks?(entity)

        record, = LineGroups.read(entity, spec.edge_store)
        edge_ids[record["id"]] += 1 if record
      end

      # File-wide usage of one Type `id` across every version (and any stranded Edge outside versions), without
      # slowing active-version panel reads. `measure` receives `edge_occurrences` and returns `used_length_m`.
      def type_file_usage(spec, request, id, &measure)
        scope = request.scope
        model = request.model
        counts_by_bucket, incomplete = type_counts_by_bucket(spec, model, id)
        unless scope.versioned?
          return unversioned_type_usage(spec, request, id, counts_by_bucket.values.sum, incomplete, &measure)
        end

        scopes = Scope.all_version_scopes(model)
        incomplete ||= scopes.any? { |s| s.state == :unreadable || s.version_id.nil? }
        seen_ids = {}
        versions = []
        total_length = 0.0
        scopes.each do |version_scope|
          vid = version_scope.version_id
          incomplete ||= seen_ids.key?(vid) if vid
          seen_ids[vid] = true if vid
          count = counts_by_bucket.fetch(usage_bucket_key(version_scope), 0)
          next unless count.positive?

          length_m, version_incomplete = version_type_length(spec, request, version_scope, &measure)
          incomplete ||= version_incomplete
          total_length += length_m
          next if version_scope.state == :unreadable || vid.nil?

          versions << {
            "id" => vid,
            "name" => version_scope.version_name || vid,
            "active" => version_scope.same_version?(scope),
            "count" => count,
            "used_length_m" => length_m
          }
        end
        { "id" => id, "count" => counts_by_bucket.values.sum, "used_length_m" => total_length,
          "versions" => versions, "incomplete" => incomplete }
      end

      def unversioned_type_usage(spec, request, id, total_count, incomplete, &measure)
        if total_count.positive?
          length_m, version_incomplete = version_type_length(spec, request, request.scope, &measure)
          incomplete ||= version_incomplete
        else
          length_m = 0.0
        end
        { "id" => id, "count" => total_count, "used_length_m" => length_m,
          "versions" => [], "incomplete" => incomplete }
      end

      def type_counts_by_bucket(spec, model, id)
        resolver = Scope.path_resolver(model)
        counts = Hash.new(0)
        incomplete = false
        EdgeTarget.each_tagged(spec, Scope.file(model)) do |edge, path|
          record, problem = LineGroups.read(edge, spec.edge_store)
          if problem
            incomplete = true
            next
          end
          record &&= LineGroups.scannable(record)
          counts[usage_bucket_key(resolver.call(path))] += 1 if record && record[spec.type_key] == id
        end
        [counts, incomplete]
      end

      def usage_bucket_key(version_scope)
        version_scope.entry ? version_scope.entry.path : version_scope.cache_key
      end

      def version_type_length(spec, request, version_scope)
        walked = walk(spec, version_scope)
        found, unreadable = edges(spec, request.with(:scope => version_scope), :zones => false, :walked => walked)
        [yield(found), !unreadable.empty?]
      end

      # An unreadable record's row, its message cut to MAX_MESSAGE.
      def unreadable_row(path, problem)
        { "path" => path, "code" => "record.unreadable", "message" => problem.to_s[0, MAX_MESSAGE] }
      end

      def read_group(spec, entity, container, found)
        path = container.path
        record, problem = LineGroups.read(entity, spec.group_store)
        if record && (problem = spec.group_record_kind.problems(record).first)
          found.invalid_groups << Invalid.new(:path => path, :record => record, :name => entity.name.to_s)
        end
        return found.unreadable << unreadable_row(path, problem) if problem

        edges = entity.entities.select { |child| spec.edge?(child) }
        found.groups << Occurrence.new(:path => path, :record => record, :name => entity.name.to_s, :edges => edges,
                                       :transform => container.world_transform, :shared => container.shared)
      end

      # One Edge's assignment as an Edge, or nil with a row in `unreadable` for a record that is not a valid one.
      def detach(spec, edge, group, occurrence, unreadable)
        path = occurrence.path + [edge.persistent_id]
        record, problem = LineGroups.read(edge, spec.edge_store)
        problem ||= spec.edge_record_kind.problems(record).first
        if problem
          unreadable << unreadable_row(path, problem)
          return nil
        end

        vertices = [edge.start, edge.end]
        points = vertices.map { |vertex| FaceCapture.point_m(vertex.position.transform(occurrence.transform)) }
        Edge.new(:path => path, :group => group, :record => record, :points_m => points,
                 :vertex_ids => vertices.map(&:persistent_id), :shared => occurrence.shared)
      end

      # Component storage, or a Group whose definition another Group shares: geometry every placement of it shows,
      # counted per placement.
      def shared?(entity)
        return true if entity.is_a?(Sketchup::ComponentInstance)

        definition = entity.respond_to?(:definition) ? entity.definition : nil
        definition.respond_to?(:instances) && definition.instances.length > 1
      end
      private_class_method :read_group, :detach, :shared?, :count_edge_id
    end
  end
end
