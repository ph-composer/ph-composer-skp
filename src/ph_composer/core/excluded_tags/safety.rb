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
      MAX_DEPTH = 64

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
      def kept_object_ids(model)
        kept = {}
        each_recorded_instance(model) do |instance|
          each_root_chain(model, instance) do |chain|
            chain.each { |entity| kept[entity.object_id] = true }
          end
        end
        kept
      end

      # Full read-only analysis for Setup, tag picker counts, and Export preflight. Never reads
      # Edges inside any Group or ComponentDefinition.
      def analyze(model, live, excluded_tag_ids, scope: Scope.active(model))
        kept_ids = {}
        holders_by_key = {}
        each_recorded_instance(model) do |instance|
          each_root_chain(model, instance) do |chain|
            chain.each { |entity| kept_ids[entity.object_id] = true }
            next if excluded_tag_ids.empty? || !in_scope_chain?(chain, scope)

            holder = kept_holder_for_chain(chain, live, excluded_tag_ids)
            next unless holder

            key = [holder.container_path, holder.holder_path]
            holders_by_key[key] ||= holder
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

      # Scans unexcluded, record-free containers outside Zones on live non-Untagged tags and
      # returns tags whose unique Edges reach `threshold` (sorted by edge_count desc, name asc).
      def suggest_tags(model, live, excluded_tag_ids, threshold: SUGGESTION_EDGE_THRESHOLD,
                       scope: Scope.active(model))
        kept_ids = kept_object_ids(model)
        containers_by_tag = Hash.new { |hash, key| hash[key] = [] }
        each_placed_container(model) do |instance, chain|
          next unless in_scope_chain?(chain, scope)
          next if inside_zone_or_underlay?(chain) || kept_ids.key?(instance.object_id)

          tag_id = live_tag_id(instance, live)
          next unless tag_id && !excluded_tag_ids.key?(tag_id)
          next if ancestor_excluded_or_same_tag?(chain[0...-1], live, excluded_tag_ids, tag_id)

          containers_by_tag[tag_id] << instance
        end

        qualifying = []
        containers_by_tag.each do |tag_id, containers|
          edges = count_unique_edges(containers)
          next if edges < threshold

          tag = live.tags_by_id.fetch(tag_id)
          qualifying << { "persistent_id" => tag_id, "name" => tag.name.to_s,
                          "group_count" => containers.length, "edge_count" => edges }
        end
        qualifying.sort_by { |row| [-row.fetch("edge_count"), row.fetch("name").downcase, row.fetch("persistent_id")] }
      end

      # Counts unique Edges across `containers`, reading each ComponentDefinition once.
      def count_unique_edges(containers)
        seen_defs = {}
        total = 0
        pending = containers.dup
        until pending.empty?
          container = pending.pop
          next unless Records::RecordFree.container?(container) && !Records::EntityStore.skips_walk?(container)

          definition = container.definition
          def_id = definition.persistent_id
          next if seen_defs[def_id]

          seen_defs[def_id] = true
          definition.entities.each do |entity|
            if entity.is_a?(Sketchup::Edge)
              total += 1
            elsif Records::RecordFree.container?(entity)
              pending << entity
            end
          end
        end
        total
      end

      # Counts Groups and ComponentInstances on each non-Untagged tag outside Zones (and not
      # inside an underlay or another container on the same tag), plus how many on excluded tags
      # are currently skipped.
      def count_groups(model, live, excluded_tag_ids, kept_ids, scope)
        counts = Hash.new(0)
        excluded_count = 0
        each_placed_container(model) do |instance, chain|
          next unless in_scope_chain?(chain, scope)
          next if inside_zone_or_underlay?(chain)

          tag_id = live_tag_id(instance, live)
          next unless tag_id

          ancestors = chain[0...-1]
          counts[tag_id] += 1 unless ancestors.any? { |ancestor| live_tag_id(ancestor, live) == tag_id }
          next unless excluded_tag_ids.key?(tag_id) && !kept_ids.key?(instance.object_id)
          next if ancestors.any? { |ancestor| excluded_and_skipped?(ancestor, live, excluded_tag_ids, kept_ids) }

          excluded_count += 1
        end
        [counts, excluded_count]
      end

      def excluded_and_skipped?(entity, live, excluded_tag_ids, kept_ids)
        tag_id = live_tag_id(entity, live)
        !tag_id.nil? && excluded_tag_ids.key?(tag_id) && !kept_ids.key?(entity.object_id)
      end

      def ancestor_excluded_or_same_tag?(ancestors, live, excluded_tag_ids, tag_id)
        ancestors.any? do |ancestor|
          anc_tag = live_tag_id(ancestor, live)
          !anc_tag.nil? && (anc_tag == tag_id || excluded_tag_ids.key?(anc_tag))
        end
      end

      # Yields every container instance carrying a non-underlay PH-Composer record (on itself or
      # on its definition), using `model.definitions` without entering any container's `entities`.
      def each_recorded_instance(model, &block)
        each_definition_instance(model) do |definition, instance|
          next if Records::EntityStore.skips_walk?(instance)
          next unless Records::RecordFree.recorded?(instance) || definition_recorded?(definition)

          block.call(instance)
        end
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
      # collection is ever read. Only when `model.definitions` carries no Group definitions while
      # `model.entities` holds Groups (the offline test stub) does it collect Groups from the root.
      def each_definition_instance(model, &block)
        definitions = model.respond_to?(:definitions) ? model.definitions.to_a : []
        has_group_defs = definitions.any? { |defn| defn.respond_to?(:group?) && defn.group? }
        seen_instances = {}
        definitions.each do |defn|
          next if defn.respond_to?(:image?) && defn.image?

          defn.instances.each do |instance|
            next unless valid_container?(instance) && !seen_instances[instance.object_id]

            seen_instances[instance.object_id] = true
            block.call(defn, instance)
          end
        end
        return if has_group_defs

        collect_stub_groups(model, seen_instances, &block)
      end

      # Offline stub fallback when `DefinitionList` omits Group definitions.
      def collect_stub_groups(model, seen_instances, &block)
        root = OccurrencePath.resolve(model, []).entities
        return unless root

        pending = [root]
        seen_collections = { root.object_id => true }
        until pending.empty?
          collection = pending.shift
          collection.to_a.each do |entity|
            next unless Records::RecordFree.container?(entity)

            if entity.is_a?(Sketchup::Group) && !seen_instances[entity.object_id]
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
        return if suffix.length >= MAX_DEPTH || seen[entity.object_id]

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

      def kept_holder_for_chain(chain, live, excluded_tag_ids)
        outer_idx = chain.index { |entity| excluded_tag_ids.key?(live_tag_id(entity, live)) }
        return nil unless outer_idx
        return nil if chain[0...outer_idx].any? { |entity|
          zone_record?(entity) || Records::EntityStore.skips_walk?(entity)
        }
        return nil if chain[outer_idx...-1].any? { |entity| Records::RecordFree.recorded?(entity) }

        outer = chain[outer_idx]
        holder = chain.last
        tag = live.tags_by_id.fetch(live_tag_id(outer, live))
        tag_name = tag.name.to_s
        kind, label, object_id = describe_holder(holder)
        direct = outer_idx == chain.length - 1
        group_name = direct ? nil : container_name(outer)
        message = kept_message(label, outer, group_name, tag_name, direct)
        KeptHolder.new(:container_path => chain[0..outer_idx].map(&:persistent_id),
                       :holder_path => chain.map(&:persistent_id), :kind => kind, :label => label,
                       :group_name => group_name, :tag_id => tag.persistent_id, :tag_name => tag_name,
                       :message => message, :object_id => object_id)
      end

      def kept_message(label, outer, group_name, tag_name, direct)
        return "#{label} is on #{tag_name}." if direct

        noun = outer.is_a?(Sketchup::ComponentInstance) ? "component" : "Group"
        "#{label} is inside the #{noun} #{group_name}, on #{tag_name}."
      end

      def describe_holder(entity)
        HOLDER_KINDS.each do |dictionary, kind, noun|
          raw = entity.get_attribute(dictionary, "record")
          next if raw.nil?

          record = parse_json_object(raw)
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

      def inside_zone_or_underlay?(chain)
        chain[0...-1].any? { |entity| zone_record?(entity) || Records::EntityStore.skips_walk?(entity) }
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

      private_class_method :count_groups, :excluded_and_skipped?, :ancestor_excluded_or_same_tag?,
                           :each_recorded_instance, :each_placed_container, :each_definition_instance,
                           :collect_stub_groups, :each_root_chain, :kept_holder_for_chain, :kept_message,
                           :describe_holder, :container_name, :parse_json_object, :in_scope_chain?,
                           :inside_zone_or_underlay?, :zone_record?,
                           :definition_recorded?, :live_tag_id, :valid_container?
    end
  end
end
