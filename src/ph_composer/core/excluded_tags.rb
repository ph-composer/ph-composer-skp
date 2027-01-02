# frozen_string_literal: true

require_relative "dictionaries"
require_relative "errors"
require_relative "json_walk"
require_relative "deep_copy"
require_relative "json_schema"
require_relative "records/entity_store"
require_relative "schema_shapes"
require_relative "model_settings"
require_relative "excluded_tags/tree"
require_relative "excluded_tags/safety"

module PhComposer
  # Model-owned SketchUp tag and tag-folder exclusion settings and fast skip predicate
  # (context/CONTRACTS.md, "Excluded SketchUp tags").
  #
  # A Group or ComponentInstance on an excluded tag (outside every Zone) that holds no
  # PH-Composer record itself or deeper inside is passed by unread across open, edits, Make Zone,
  # reads and export. Stored per Model (shared by every Building Version, never copied with geometry).
  module ExcludedTags
    DICTIONARY = "ph_composer.excluded_tags"
    CLEAN_KEY = "verified_clean_definitions"
    SCHEMA_VERSION = 1
    DEFAULTS = {
      "schema_version" => SCHEMA_VERSION,
      "entries" => [],
      "suggestion_dismissed" => false
    }.freeze

    ENTRY_SCHEMA = SchemaShapes.object({
      "kind" => { "type" => "string", "enum" => %w[tag folder] },
      "persistent_id" => { "type" => "integer", "minimum" => 1 },
      "name" => { "type" => "string", "minLength" => 1 }
    }).freeze

    SETTINGS_SCHEMA = SchemaShapes.object({
      "schema_version" => { "type" => "integer", "enum" => [SCHEMA_VERSION] },
      "entries" => { "type" => "array", "items" => ENTRY_SCHEMA },
      "suggestion_dismissed" => { "type" => "boolean" }
    }).freeze

    # ModelSettings treats JSON `null` as absent; here a present dictionary holding `null` is
    # unreadable, so corrupted data is never silently reset.
    class Settings < ModelSettings
      def read(model)
        if store.marks?(model) && stored(model).nil?
          raise CodedError.new("record.unreadable",
                               "#{label} settings cannot be used: the stored setting is null.")
        end

        super
      end
    end

    SETTINGS = Settings.new(
      :dictionary => DICTIONARY, :defaults => DEFAULTS, :schema => SETTINGS_SCHEMA,
      :label => "Excluded SketchUp tags", :step_name => "update_excluded_tags",
      :affected => [{ "kind" => "excluded_tags", "id" => DICTIONARY, "change" => "updated" }]
    ) do |values|
      entries = values["entries"]
      next [] unless entries.is_a?(Array)

      keys = entries.map { |entry| [entry["kind"], entry["persistent_id"]] }
      keys.uniq.length == keys.length ? [] : ["entries contain duplicate tag or folder ids"]
    end

    # Cached skip lookup for one open Model: excluded tag persistent ids, live tag index, and
    # lazily computed kept container object_ids (built only when an entity sits on an excluded tag).
    State = Struct.new(:excluded_tag_ids, :live, :kept_object_ids, :keyword_init => true)

    class << self
      # Answers `excluded_tags_cache(model)` for open sessions; set by Sessions.
      attr_writer :registry

      def read(model)
        SETTINGS.read(model)
      end

      # Fast O(1) check used by RecordFree, ContainerWatch, Scope, EntityScope and copy watches:
      # whether `entity` is a Group or ComponentInstance on an excluded tag that holds no
      # PH-Composer record itself or deeper inside, and is not inside a Zone or marked Shading
      # container. Returns false on unreadable settings so corrupted settings never hide geometry.
      def skip?(model, entity, inside_record: false)
        return false if inside_record
        return false unless model && Records::RecordFree.container?(entity)
        return false if Records::EntityStore.skips_walk?(entity)
        return false if Records::RecordFree.recorded?(entity)
        return false if definition_recorded?(entity.definition)

        state = state_for(model)
        return false if state.excluded_tag_ids.empty?

        tag = entity.respond_to?(:layer) ? entity.layer : nil
        return false unless tag && tag.respond_to?(:persistent_id)
        return false unless state.excluded_tag_ids.key?(tag.persistent_id)

        kept = kept_object_ids_for(model, state)
        return false if kept.key?(entity.object_id)

        !inside_protected_ancestor?(model, entity)
      end

      # Whether a walk passes `entity` by: either marked as an underlay (`skips_walk?`) or
      # excluded by SketchUp tag (`skip?`). Inside a Zone or marked Shading container (`inside_record`),
      # only `skips_walk?` applies.
      def passed_by?(model, entity, inside_record: false)
        Records::EntityStore.skips_walk?(entity) || skip?(model, entity, :inside_record => inside_record)
      end

      # Drops any cached exclusion lookup for `model`, or for every open session when nil.
      def invalidate(model = nil)
        @registry&.invalidate_excluded_tags(model)
      end

      # Drops only cached holder object_ids while preserving the resolved tag/folder index.
      # Used by `BuildingVersions.make_unique_deep`, which replaces Group instances without changing tags.
      def invalidate_holders(model)
        cache = model && @registry&.excluded_tags_cache(model)
        state = cache && cache[:state]
        state.kept_object_ids = nil if state
      end

      # Drops in-session verified-clean entries (for Undo/Redo) while keeping persisted `CLEAN_KEY`.
      def clear_session_clean(model)
        session = @registry&.session_for(model)
        session&.feature_state(:excluded_tags_clean_defs) { {} }&.clear
        invalidate(model)
      end

      # Removes a definition from both in-session and persisted verified-clean sets whenever a
      # non-container entity (Face or Edge) receives a PH-Composer dictionary.
      def unverify_definition(entity)
        return unless entity.respond_to?(:parent)

        parent = entity.parent
        return unless parent.respond_to?(:instances) && parent.respond_to?(:persistent_id)

        def_id = parent.persistent_id
        return unless def_id.is_a?(Integer)

        model = entity.respond_to?(:model) ? entity.model : nil
        return unless model

        session = @registry&.session_for(model)
        session&.feature_state(:excluded_tags_clean_defs) { {} }&.delete(def_id)
        stored = stored_clean_definitions(model)
        if stored.delete(def_id)
          write_clean_definitions(model, stored)
        end
        invalidate(model)
      end

      # Combined conservative map of verified-clean definitions (`def_id => [length, guid, child_ids]`)
      # from persisted `CLEAN_KEY` plus in-session verifications. Malformed persisted data returns `{}`.
      def verified_clean_map(model)
        map = stored_clean_definitions(model)
        session = @registry&.session_for(model)
        session_map = session&.feature_state(:excluded_tags_clean_defs) { {} }
        session_map&.each { |id, sig| map[id] = sig }
        map
      end

      # Caches one verified-clean definition signature in the current session so subsequent reads
      # (including preview -> apply and post-delete summaries) do not rescan it.
      def cache_clean_definition(model, def_id, sig)
        session = @registry&.session_for(model)
        return unless session

        session.feature_state(:excluded_tags_clean_defs) { {} }[def_id] = sig
      end

      # Persists the verified-clean definition map on `model` beside the settings record.
      def write_clean_definitions(model, map)
        clean = {}
        map.each do |id, sig|
          next unless id.is_a?(Integer) && id.positive? && valid_clean_sig?(sig)

          clean[id.to_s] = sig
        end
        if clean.empty?
          model.attribute_dictionary(DICTIONARY, false)&.delete_key(CLEAN_KEY)
        else
          model.set_attribute(DICTIONARY, CLEAN_KEY, CanonicalJson.generate(clean))
        end
      end

      # Read-only view for `ph_composer.excluded_tags.get` (Setup section & agents). Never counts Edges.
      def summary(model, scope: Scope.active(model))
        settings = read(model)
        live = Tree.index(model)
        entries = settings.fetch("entries")
        excluded_ids = Tree.excluded_tag_ids(live, entries)
        if excluded_ids.empty?
          return {
            "entries" => Tree.resolve_entries(live, entries),
            "totals" => { "excluded_groups" => 0, "kept_groups" => 0 },
            "kept" => [],
            "suggestion_dismissed" => settings.fetch("suggestion_dismissed")
          }
        end

        analysis = Safety.analyze(model, live, excluded_ids, :scope => scope)
        {
          "entries" => Tree.resolve_entries(live, entries),
          "totals" => { "excluded_groups" => analysis.excluded_groups, "kept_groups" => analysis.kept_groups },
          "kept" => analysis.kept_holders.map(&:to_h),
          "suggestion_dismissed" => settings.fetch("suggestion_dismissed")
        }
      end

      # Live tag and folder tree with outside-Zone Group counts for the picker dialog. Never counts Edges.
      def tag_tree(model, scope: Scope.active(model))
        settings = read(model)
        live = Tree.index(model)
        excluded_ids = Tree.excluded_tag_ids(live, settings.fetch("entries"))
        analysis = Safety.analyze(model, live, excluded_ids, :scope => scope)
        { "tree" => Tree.picker_tree(live, analysis.group_counts) }
      end

      # Export-tab suggestion: unexcluded record-free tags holding at least `threshold` unique Edges.
      def suggest(model, scope: Scope.active(model), threshold: Safety::SUGGESTION_EDGE_THRESHOLD)
        settings = read(model)
        if settings.fetch("suggestion_dismissed")
          return { "dismissed" => true, "threshold_edges" => threshold, "tags" => [] }
        end

        live = Tree.index(model)
        excluded_ids = Tree.excluded_tag_ids(live, settings.fetch("entries"))
        tags = Safety.suggest_tags(model, live, excluded_ids, :threshold => threshold, :scope => scope)
        { "dismissed" => false, "threshold_edges" => threshold, "tags" => tags }
      end

      # Kept-holder rows for `ph_composer.excluded_tags.export_preflight`.
      def preflight_findings(model, scope: Scope.active(model))
        settings = read(model)
        entries = settings.fetch("entries")
        return [] if entries.empty?

        live = Tree.index(model)
        excluded_ids = Tree.excluded_tag_ids(live, entries)
        return [] if excluded_ids.empty?

        Safety.analyze(model, live, excluded_ids, :scope => scope).kept_holders.map do |holder|
          {
            "code" => "excluded_tags.holder_kept",
            "section" => "ph_composer.excluded_tags.preflight",
            "object_id" => holder.object_id,
            "message" => "#{holder.message} The tag is excluded, but this is still exported.",
            "blocks_export" => false,
            "locate" => { "name" => "ph_composer.excluded_tags.locate", "params" => { "path" => holder.holder_path } }
          }
        end
      end

      # True when `entity` is a Zone, claiming container, or marked Shading container whose
      # interior geometry must never be skipped by tag exclusion.
      def protected_container?(entity)
        Records::EntityStore.stops_version_walk?(entity) || Records::EntityStore.envelope_excluded?([entity])
      end

      # True when any placement of `entity` sits beneath a Zone, claiming container, or marked
      # Shading container. Shared by `skip?`, `count_groups`, and `suggest_tags`.
      def inside_protected_ancestor?(model, entity)
        pending = [entity]
        seen = { entity.object_id => true }
        until pending.empty?
          current = pending.pop
          next unless current.respond_to?(:parent)

          parent = current.parent
          next if parent.nil? || parent.equal?(model) || !parent.respond_to?(:instances)

          parent.instances.each do |inst|
            next unless Records::RecordFree.container?(inst)
            return true if protected_container?(inst)
            next if seen[inst.object_id]

            seen[inst.object_id] = true
            pending << inst
          end
        end
        false
      end

      private

      def definition_recorded?(definition)
        definition.respond_to?(:attribute_dictionaries) && Records::RecordFree.recorded?(definition)
      end

      def stored_clean_definitions(model)
        raw = model.get_attribute(DICTIONARY, CLEAN_KEY)
        return {} unless raw.is_a?(String)

        parsed = JSON.parse(raw)
        return {} unless parsed.is_a?(Hash)

        parsed.each_with_object({}) do |(key, sig), hash|
          next unless key.is_a?(String) && /\A[1-9]\d*\z/.match?(key) && valid_clean_sig?(sig)

          hash[key.to_i] = sig
        end
      rescue JSON::ParserError
        {}
      end

      def valid_clean_sig?(sig)
        sig.is_a?(Array) && sig.length == 3 &&
          sig[0].is_a?(Integer) && sig[0] >= 0 &&
          sig[1].is_a?(String) &&
          sig[2].is_a?(Array) && sig[2].all? { |cid| cid.is_a?(Integer) && cid.positive? }
      end

      def kept_object_ids_for(model, state)
        state.kept_object_ids ||= Safety.kept_object_ids(
          model, :live => state.live, :excluded_tag_ids => state.excluded_tag_ids
        ).freeze
      end

      def state_for(model)
        cache = @registry&.excluded_tags_cache(model)
        return build_state(model) unless cache

        cache[:state] ||= build_state(model)
      end

      def build_state(model)
        settings = begin
          read(model)
        rescue CodedError
          return State.new(:excluded_tag_ids => {}.freeze, :live => nil, :kept_object_ids => {}.freeze)
        end
        entries = settings.fetch("entries")
        return State.new(:excluded_tag_ids => {}.freeze, :live => nil, :kept_object_ids => {}.freeze) if entries.empty?

        live = Tree.index(model)
        excluded_ids = Tree.excluded_tag_ids(live, entries)
        if excluded_ids.empty?
          return State.new(:excluded_tag_ids => {}.freeze, :live => live, :kept_object_ids => {}.freeze)
        end

        # Defer kept_object_ids until an entity actually sits on an excluded tag.
        State.new(:excluded_tag_ids => excluded_ids.freeze, :live => live, :kept_object_ids => nil)
      end
    end
  end
end
