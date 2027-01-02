# frozen_string_literal: true

require "json"

module PhComposer
  module ExcludedTags
    # Upward record-holder safety, outside-Zone Group counts and Export suggestion Edge scan.
    #
    # On SketchUp, `model.definitions` lists every Group and ComponentDefinition in the Model, so
    # walking `definition.instances` and climbing `entity.parent` upward finds every container
    # holding a PH-Composer record (and every Group on a tag outside Zones) without ever opening
    # an excluded drawing's `entities` (context/SKETCHUP_HOST_BEHAVIOR.md).
    module Safety
      SUGGESTION_EDGE_THRESHOLD = 50_000

      # Dictionary prefixes mapped to user-facing holder kinds and nouns. Foundation code reads
      # dictionary names as plain strings and references no feature constants.
      HOLDER_KINDS = [
        ["ph_composer.zone", "zone", "Zone"],
        ["ph_composer.shading", "shading", "Shading"],
        ["ph_composer.space", "space", "Space"],
        ["ph_composer.window_unit", "window", "Window"],
        ["ph_composer.piping.group", "piping", "Piping group"],
        ["ph_composer.ducting.group", "ducting", "Ducting group"],
        ["ph_composer.building_version", "building_version", "Building Version"]
      ].freeze

      KeptHolder = Struct.new(:container_path, :holder_path, :kind, :label, :group_name,
                              :tag_id, :tag_name, :message, :object_id, :keyword_init => true) do
        def to_h
          {
            "container_path" => container_path,
            "holder_path" => holder_path,
            "kind" => kind,
            "label" => label,
            "group_name" => group_name,
            "tag_id" => tag_id,
            "tag_name" => tag_name,
            "message" => message,
            "object_id" => object_id,
            "locate" => { "name" => "ph_composer.excluded_tags.locate", "params" => { "path" => holder_path } }
          }
        end
      end

      Analysis = Struct.new(:kept_object_ids, :kept_holders, :group_counts, :excluded_groups, :kept_groups,
                            :keyword_init => true)

      module_function

      # Fast kept-container set for `ExcludedTags.skip?`: object_ids of every container that
      # carries a non-underlay PH-Composer record itself or encloses one on a root-reaching path.
      def kept_object_ids(model, live: nil, excluded_tag_ids: nil)
        kept = {}
        each_recorded_instance(model, :live => live, :excluded_tag_ids => excluded_tag_ids) do |instance, _loose_dict|
          each_root_chain(model, instance) do |chain|
            chain.each { |entity| kept[entity.object_id] = true }
          end
        end
        kept
      end

      # Returns true if `root` (such as a source Building Group being duplicated) contains any
      # site-only `skips_walk?` container (Underlay) at any depth, checked upward from definitions
      # so clean excluded CAD Groups are never enumerated.
      def contains_underlay?(model, root)
        found = false
        each_definition_instance(model) do |_defn, instance|
          next unless Records::EntityStore.skips_walk?(instance)

          each_root_chain(model, instance) do |chain|
            found = true if chain.any? { |entity| entity.equal?(root) }
          end
          return true if found
        end
        false
      end

      # Verifies containers on `target_tag_ids` once during `ph_composer.excluded_tags.set`,
      # reusing any already verified-clean signatures and returning a deterministic clean map
      # containing only definitions reachable under `target_tag_ids`.
      def verify_clean_definitions(model, live, target_tag_ids)
        clean_map = ExcludedTags.verified_clean_map(model)
        defs_by_id, pairs, children_by_def = definition_snapshot(model)
        checked = {}
        pairs.each do |definition, instance|
          next if Records::EntityStore.skips_walk?(instance)
          next if Records::RecordFree.recorded?(instance) || definition_recorded?(definition)

          tag_id = live_tag_id(instance, live)
          next unless tag_id && target_tag_ids.key?(tag_id)

          verify_subtree(model, definition, defs_by_id, children_by_def, clean_map, checked)
        end
        checked.keys.sort.each_with_object({}) do |id, result|
          result[id] = clean_map[id] if clean_map.key?(id)
        end
      end

      # Full read-only analysis for Setup, tag picker counts, and Export preflight. Never reads
      # Edges inside any verified-clean excluded Group or ComponentDefinition.
      def analyze(model, live, excluded_tag_ids, scope: Scope.active(model))
        kept_ids = {}
        holders_by_key = {}
        each_recorded_instance(model, :live => live, :excluded_tag_ids => excluded_tag_ids) do |instance, loose_dict|
          each_root_chain(model, instance) do |chain|
            chain.each { |entity| kept_ids[entity.object_id] = true }
            next if excluded_tag_ids.empty? || !in_scope_chain?(chain, scope)

            kept_holders_for_chain(chain, live, excluded_tag_ids, loose_dict).each do |holder|
              key = [holder.container_path, holder.holder_path]
              holders_by_key[key] ||= holder
            end
          end
        end

        kept_holders = holders_by_key.values.sort_by do |row|
          [row.tag_name.downcase, row.label.downcase, row.holder_path]
        end
        group_counts, excluded_groups = count_groups(model, live, excluded_tag_ids, kept_ids, scope)
        kept_groups = kept_holders.map(&:container_path).uniq.length
        Analysis.new(:kept_object_ids => kept_ids, :kept_holders => kept_holders,
                     :group_counts => group_counts, :excluded_groups => excluded_groups,
                     :kept_groups => kept_groups)
      end

      # Scans unexcluded, record-free containers outside Zones and marked Shading containers on
      # live non-Untagged tags and returns tags whose unique Edges reach `threshold`.
      def suggest_tags(model, live, excluded_tag_ids, threshold: SUGGESTION_EDGE_THRESHOLD,
                       scope: Scope.active(model))
        kept_ids = kept_object_ids(model, :live => live, :excluded_tag_ids => excluded_tag_ids)
        candidates_by_tag = Hash.new { |hash, key| hash[key] = [] }
        each_placed_container(model) do |instance, chain|
          next unless in_scope_chain?(chain, scope)
          next if inside_protected_or_underlay?(chain) || kept_ids.key?(instance.object_id)
          next if ExcludedTags.inside_protected_ancestor?(model, instance)

          tag_id = live_tag_id(instance, live)
          next unless tag_id && !excluded_tag_ids.key?(tag_id)
          next if chain[0...-1].any? { |anc| excluded_and_skipped?(anc, live, excluded_tag_ids, kept_ids) }

          candidates_by_tag[tag_id] << [instance, chain]
        end

        qualifying = []
        scan_cache = {}
        subtree_cache = {}
        candidates_by_tag.each do |tag_id, candidates|
          eligible_groups, edges = count_record_free_edges(
            candidates, live, excluded_tag_ids, kept_ids, scan_cache, subtree_cache
          )
          next if eligible_groups.zero? || edges < threshold

          tag = live.tags_by_id.fetch(tag_id)
          qualifying << { "persistent_id" => tag_id, "name" => tag.name.to_s,
                          "group_count" => eligible_groups, "edge_count" => edges }
        end
        qualifying.sort_by { |row| [-row.fetch("edge_count"), row.fetch("name").downcase, row.fetch("persistent_id")] }
      end

      # Counts eligible record-free containers and their unique Edges, omitting any container whose
      # unskipped subtree holds a loose Face/Edge PH-Composer record and suppressing same-tag
      # descendants only when an eligible ancestor already accounts for their Edges.
      def count_record_free_edges(candidates, live, excluded_tag_ids, kept_ids, scan_cache, subtree_cache)
        eligible = []
        eligible_ids = {}
        candidates.sort_by { |_inst, chain| chain.length }.each do |container, chain|
          next if chain[0...-1].any? { |anc| eligible_ids.key?(anc.object_id) }

          defs = container_record_free_defs(container, live, excluded_tag_ids, kept_ids, scan_cache, subtree_cache)
          next unless defs

          eligible_ids[container.object_id] = true
          eligible << defs
        end
        unique_defs = {}
        eligible.each { |defs| unique_defs.merge!(defs) }
        [eligible.length, unique_defs.values.sum]
      end

      def container_record_free_defs(container, live, excluded_tag_ids, kept_ids, scan_cache, subtree_cache)
        return nil unless Records::RecordFree.container?(container) && !Records::EntityStore.skips_walk?(container)
        return nil if Records::RecordFree.recorded?(container) || definition_recorded?(container.definition)

        definition_record_free_defs(container.definition, live, excluded_tag_ids, kept_ids, scan_cache, subtree_cache)
      end

      # Memoizes the unskipped record-free Edge map for one definition across all placements.
      def definition_record_free_defs(definition, live, excluded_tag_ids, kept_ids, scan_cache, subtree_cache,
                                      visiting = {})
        def_id = definition.persistent_id
        return subtree_cache[def_id] if subtree_cache.key?(def_id)
        return {} if visiting[def_id]

        visiting[def_id] = true
        info = scan_cache[def_id] ||= scan_definition_edges(definition)
        if info[:loose_record]
          visiting.delete(def_id)
          return subtree_cache[def_id] = nil
        end

        defs = { def_id => info[:edges] }
        info[:children].each do |child|
          next if Records::EntityStore.skips_walk?(child)
          next if excluded_and_skipped?(child, live, excluded_tag_ids, kept_ids)

          if Records::RecordFree.recorded?(child) || definition_recorded?(child.definition)
            visiting.delete(def_id)
            return subtree_cache[def_id] = nil
          end

          child_defs = definition_record_free_defs(
            child.definition, live, excluded_tag_ids, kept_ids, scan_cache, subtree_cache, visiting
          )
          unless child_defs
            visiting.delete(def_id)
            return subtree_cache[def_id] = nil
          end

          defs.merge!(child_defs)
        end
        visiting.delete(def_id)
        subtree_cache[def_id] = defs
      end

      def scan_definition_edges(definition)
        edges = 0
        loose_record = false
        children = []
        definition.entities.each do |entity|
          if entity.is_a?(Sketchup::Edge)
            edges += 1
            loose_record ||= Records::RecordFree.recorded?(entity)
          elsif Records::RecordFree.container?(entity)
            children << entity
          else
            loose_record ||= Records::RecordFree.recorded?(entity)
          end
        end
        { :edges => edges, :loose_record => loose_record, :children => children }
      end

      # Counts Groups and ComponentInstances on each non-Untagged tag outside Zones (and not
      # inside an underlay or another container on the same tag), plus how many on excluded tags
      # are currently skipped.
      def count_groups(model, live, excluded_tag_ids, kept_ids, scope)
        counts = Hash.new(0)
        excluded_count = 0
        each_placed_container(model) do |instance, chain|
          next unless in_scope_chain?(chain, scope)
          next if inside_protected_or_underlay?(chain)

          tag_id = live_tag_id(instance, live)
          next unless tag_id

          ancestors = chain[0...-1]
          counts[tag_id] += 1 unless ancestors.any? { |ancestor| live_tag_id(ancestor, live) == tag_id }
          next unless excluded_tag_ids.key?(tag_id) && !kept_ids.key?(instance.object_id)
          next if ExcludedTags.inside_protected_ancestor?(model, instance)
          next if ancestors.any? { |ancestor| excluded_and_skipped?(ancestor, live, excluded_tag_ids, kept_ids) }

          excluded_count += 1
        end
        [counts, excluded_count]
      end

      def excluded_and_skipped?(entity, live, excluded_tag_ids, kept_ids)
        tag_id = live_tag_id(entity, live)
        !tag_id.nil? && excluded_tag_ids.key?(tag_id) && !kept_ids.key?(entity.object_id)
      end

      # Yields `[instance, loose_dict]` for every container instance carrying a non-underlay
      # PH-Composer record on itself, its definition, or on a loose Face/Edge inside an excluded
      # container whose subtree is not verified clean (`ExcludedTags.verified_clean_map`).
      # Never enumerates any verified-clean excluded CAD Group.
      def each_recorded_instance(model, live: nil, excluded_tag_ids: nil, &block)
        defs_by_id, pairs, children_by_def = definition_snapshot(model)
        clean_map = excluded_tag_ids && !excluded_tag_ids.empty? ? ExcludedTags.verified_clean_map(model) : nil
        checked_subtrees = {}
        loose_defs = {}

        pairs.each do |definition, instance|
          next if Records::EntityStore.skips_walk?(instance)

          if Records::RecordFree.recorded?(instance) || definition_recorded?(definition)
            block.call(instance, nil)
            next
          end
          next unless clean_map && live

          tag_id = live_tag_id(instance, live)
          next unless tag_id && excluded_tag_ids.key?(tag_id)

          verify_subtree(model, definition, defs_by_id, children_by_def, clean_map, checked_subtrees, loose_defs)
        end

        loose_defs.each do |def_id, loose_dict|
          defn = defs_by_id[def_id]
          next unless defn

          defn.instances.each do |inst|
            next unless valid_container?(inst) && !Records::EntityStore.skips_walk?(inst)

            block.call(inst, loose_dict)
          end
        end
      end

      def definition_snapshot(model)
        defs_by_id = {}
        pairs = []
        child_sets = Hash.new { |hash, key| hash[key] = {} }
        each_definition_instance(model) do |definition, instance|
          def_id = definition.respond_to?(:persistent_id) ? definition.persistent_id : nil
          defs_by_id[def_id] = definition if def_id && !defs_by_id.key?(def_id)
          pairs << [definition, instance]
          next if def_id.nil? || Records::EntityStore.skips_walk?(instance)

          parent = instance.respond_to?(:parent) ? instance.parent : nil
          next unless parent.respond_to?(:instances) && parent.respond_to?(:persistent_id)

          parent_id = parent.persistent_id
          child_sets[parent_id][def_id] = true if parent_id.is_a?(Integer)
        end
        children_by_def = child_sets.transform_values { |set| set.keys.sort }
        [defs_by_id, pairs, children_by_def]
      end

      # Conservatively verifies that `definition` and its plain descendants hold no loose
      # Face/Edge PH-Composer records. Verified-clean entries (`[length, guid, child_ids]`) must
      # match both the definition's live count/guid AND its live direct child definition ids from
      # `children_by_def`, so a replaced nested definition never hides behind a stale parent entry.
      def verify_subtree(model, definition, defs_by_id, children_by_def, clean_map, checked, loose_defs = nil)
        def_id = definition.respond_to?(:persistent_id) ? definition.persistent_id : nil
        return if def_id.nil? || checked.key?(def_id)

        checked[def_id] = true
        actual_children = children_by_def.fetch(def_id, [])
        sig = clean_map[def_id]
        if sig && sig[0] == definition.entities.length && sig[1] == definition_guid(definition) &&
           sig[2].sort == actual_children && actual_children.all? { |child_id| defs_by_id.key?(child_id) }
          actual_children.each do |child_id|
            verify_subtree(model, defs_by_id.fetch(child_id), defs_by_id, children_by_def,
                           clean_map, checked, loose_defs)
          end
          return
        end

        loose_dict, child_defs = inspect_definition_loose_records(definition)
        if loose_dict
          loose_defs[def_id] = loose_dict if loose_defs
        else
          child_ids = child_defs.filter_map { |cdef| cdef.respond_to?(:persistent_id) ? cdef.persistent_id : nil }
                                .uniq.sort
          fresh_sig = [definition.entities.length, definition_guid(definition), child_ids]
          clean_map[def_id] = fresh_sig
          ExcludedTags.cache_clean_definition(model, def_id, fresh_sig)
        end
        child_defs.each do |cdef|
          verify_subtree(model, cdef, defs_by_id, children_by_def, clean_map, checked, loose_defs)
        end
      end

      def inspect_definition_loose_records(definition)
        loose_dict = nil
        child_defs = []
        seen_children = {}
        definition.entities.each do |entity|
          if Records::RecordFree.container?(entity)
            next if Records::EntityStore.skips_walk?(entity)

            cdef = entity.definition
            cid = cdef.respond_to?(:persistent_id) ? cdef.persistent_id : cdef.object_id
            unless seen_children[cid]
              seen_children[cid] = true
              child_defs << cdef
            end
          elsif loose_dict.nil? && Records::RecordFree.recorded?(entity)
            dicts = entity.attribute_dictionaries
            match = dicts && dicts.find { |d| Dictionaries.valid_name?(d.name) }
            loose_dict = match ? match.name : "ph_composer.other"
          end
        end
        [loose_dict, child_defs]
      end

      def definition_guid(definition)
        definition.respond_to?(:guid) ? definition.guid.to_s : ""
      end

      # Yields `[instance, chain]` for every placed container with a root-reaching path.
      def each_placed_container(model, &block)
        each_definition_instance(model) do |_definition, instance|
          next if Records::EntityStore.skips_walk?(instance)

          each_root_chain(model, instance) { |chain| block.call(instance, chain) }
        end
      end

      # Yields `[definition, instance]` for every live Group and ComponentInstance in `model`.
      # On SketchUp, `model.definitions` holds all Group and ComponentDefinitions so no `.entities`
      # collection is ever read. Only the offline test stub's `DefinitionList` omits Group
      # definitions (`stub_omits_groups?`), in which case Groups alone are collected from the root
      # without ever entering ComponentInstances.
      def each_definition_instance(model, &block)
        defs_list = model.respond_to?(:definitions) ? model.definitions : nil
        definitions = defs_list ? defs_list.to_a : []
        seen_instances = {}
        definitions.each do |defn|
          next if defn.respond_to?(:image?) && defn.image?

          defn.instances.each do |instance|
            next unless valid_container?(instance) && !seen_instances[instance.object_id]

            seen_instances[instance.object_id] = true
            block.call(defn, instance)
          end
        end
        return unless defs_list.respond_to?(:stub_omits_groups?) && defs_list.stub_omits_groups?

        collect_stub_groups(model, seen_instances, &block)
      end

      # Offline stub fallback when `DefinitionList` omits Group definitions. Never enters
      # ComponentInstances because ComponentDefinitions are already yielded from `model.definitions`.
      def collect_stub_groups(model, seen_instances, &block)
        root = OccurrencePath.resolve(model, []).entities
        return unless root

        pending = [root]
        seen_collections = { root.object_id => true }
        until pending.empty?
          collection = pending.shift
          collection.to_a.each do |entity|
            next unless entity.is_a?(Sketchup::Group)

            unless seen_instances[entity.object_id]
              seen_instances[entity.object_id] = true
              block.call(entity.definition, entity)
            end
            next if Records::EntityStore.skips_walk?(entity)

            child = OccurrencePath.contents(entity)
            next unless child && !seen_collections[child.object_id]

            seen_collections[child.object_id] = true
            pending << child
          end
        end
      end

      # Climbs `entity.parent` upward to `model` and yields each root-to-`entity` chain.
      # Containers inside unused definitions never reach `model` and yield nothing.
      def each_root_chain(model, entity, suffix = [], seen = {}, &block)
        return if seen[entity.object_id]

        chain = [entity] + suffix
        parent = entity.respond_to?(:parent) ? entity.parent : nil
        return block.call(chain) if parent.equal?(model)
        return unless parent.respond_to?(:instances)

        next_seen = seen.merge(entity.object_id => true)
        parent.instances.each do |parent_instance|
          next unless valid_container?(parent_instance)

          each_root_chain(model, parent_instance, chain, next_seen, &block)
        end
      end

      def kept_holders_for_chain(chain, live, excluded_tag_ids, loose_dict = nil)
        rows = []
        holder = chain.last
        holder_path = chain.map(&:persistent_id)
        kind, label, object_id = describe_holder(holder, loose_dict)
        chain.each_with_index do |outer, idx|
          break if idx.positive? && (zone_record?(chain[idx - 1]) || Records::EntityStore.skips_walk?(chain[idx - 1]))

          tag_id = live_tag_id(outer, live)
          next unless tag_id && excluded_tag_ids.key?(tag_id)

          direct = idx == chain.length - 1
          # A container carrying its own non-version record is reported by its own chain.
          next if !direct && non_version_record?(outer)
          next if !direct && chain[(idx + 1)...-1].any? { |mid| non_version_record?(mid) }

          tag_name = live.tags_by_id.fetch(tag_id).name.to_s
          group_name = direct ? nil : container_name(outer)
          message = kept_message(label, outer, group_name, tag_name, direct)
          rows << KeptHolder.new(:container_path => chain[0..idx].map(&:persistent_id),
                                 :holder_path => holder_path, :kind => kind, :label => label,
                                 :group_name => group_name, :tag_id => tag_id, :tag_name => tag_name,
                                 :message => message, :object_id => object_id)
        end
        rows
      end

      def non_version_record?(entity)
        Records::RecordFree.recorded?(entity) && !BuildingVersions.version_entity?(entity)
      end

      def kept_message(label, outer, group_name, tag_name, direct)
        return "#{label} is on #{tag_name}." if direct

        noun = outer.is_a?(Sketchup::ComponentInstance) ? "component" : "Group"
        "#{label} is inside the #{noun} #{group_name}, on #{tag_name}."
      end

      def describe_holder(entity, loose_dict = nil)
        HOLDER_KINDS.each do |dictionary, kind, noun|
          raw = entity.get_attribute(dictionary, "record")
          next if raw.nil? && loose_dict != dictionary

          record = raw ? parse_json_object(raw) : nil
          name = (record && record["name"].to_s.strip)
          name = container_name(entity, :fallback => "") if name.nil? || name.empty?
          label = name.empty? ? noun : "#{noun} #{name}"
          object_id = record && record["id"].is_a?(String) ? record["id"] : nil
          return [kind, label, object_id]
        end
        name = container_name(entity, :fallback => "")
        ["other", name.empty? ? "PH-Composer object" : "PH-Composer object #{name}", nil]
      end

      def container_name(entity, fallback: "Unnamed group")
        name = entity.respond_to?(:name) ? entity.name.to_s.strip : ""
        if name.empty? && entity.is_a?(Sketchup::ComponentInstance) && entity.definition.respond_to?(:name)
          name = entity.definition.name.to_s.strip
        end
        name.empty? ? fallback : name
      end

      def parse_json_object(raw)
        return nil unless raw.is_a?(String)

        parsed = JSON.parse(raw)
        parsed.is_a?(Hash) ? parsed : nil
      rescue JSON::ParserError
        nil
      end

      def in_scope_chain?(chain, scope)
        return true if !scope.versioned? || scope.file?

        active_entity = scope.entry&.entity
        chain.none? { |entity| BuildingVersions.version_entity?(entity) && !entity.equal?(active_entity) }
      end

      def inside_protected_or_underlay?(chain)
        chain[0...-1].any? do |entity|
          ExcludedTags.protected_container?(entity) || Records::EntityStore.skips_walk?(entity)
        end
      end

      def zone_record?(entity)
        !entity.get_attribute("ph_composer.zone", "record").nil?
      end

      def definition_recorded?(definition)
        definition.respond_to?(:attribute_dictionaries) && Records::RecordFree.recorded?(definition)
      end

      def live_tag_id(entity, live)
        tag = entity.respond_to?(:layer) ? entity.layer : nil
        return nil unless tag && tag.respond_to?(:persistent_id)

        pid = tag.persistent_id
        live.tags_by_id.key?(pid) ? pid : nil
      end

      def valid_container?(entity)
        Records::RecordFree.container?(entity) && (!entity.respond_to?(:valid?) || entity.valid?)
      end

      private_class_method :count_record_free_edges, :container_record_free_defs,
                           :definition_record_free_defs, :scan_definition_edges,
                           :count_groups, :excluded_and_skipped?,
                           :each_recorded_instance, :definition_snapshot, :verify_subtree,
                           :inspect_definition_loose_records, :definition_guid,
                           :each_placed_container, :each_definition_instance,
                           :collect_stub_groups, :each_root_chain, :kept_holders_for_chain,
                           :non_version_record?, :kept_message,
                           :describe_holder, :container_name, :parse_json_object, :in_scope_chain?,
                           :inside_protected_or_underlay?, :zone_record?,
                           :definition_recorded?, :live_tag_id, :valid_container?
    end
  end
end
