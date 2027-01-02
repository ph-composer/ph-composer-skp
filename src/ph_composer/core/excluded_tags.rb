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

    # Cached skip lookup for one open Model: excluded tag persistent ids and kept container object_ids.
    State = Struct.new(:excluded_tag_ids, :kept_object_ids, :keyword_init => true)

    class << self
      # Answers `excluded_tags_cache(model)` for open sessions; set by Sessions.
      attr_writer :registry

      def read(model)
        SETTINGS.read(model)
      end

      # Fast O(1) check used by RecordFree, ContainerWatch, Scope, EntityScope and copy watches:
      # whether `entity` is a Group or ComponentInstance on an excluded tag that holds no
      # PH-Composer record itself or deeper inside. Returns false on unreadable settings so
      # corrupted settings never hide building geometry.
      def skip?(model, entity)
        return false unless model && Records::RecordFree.container?(entity)
        return false if Records::EntityStore.skips_walk?(entity)

        state = state_for(model)
        return false if state.excluded_tag_ids.empty?

        tag = entity.respond_to?(:layer) ? entity.layer : nil
        return false unless tag && tag.respond_to?(:persistent_id)
        return false unless state.excluded_tag_ids.key?(tag.persistent_id)

        !state.kept_object_ids.key?(entity.object_id)
      end

      # Whether a walk outside Zones passes `entity` by: either marked as an underlay (`skips_walk?`)
      # or excluded by SketchUp tag (`skip?`).
      def passed_by?(model, entity)
        Records::EntityStore.skips_walk?(entity) || skip?(model, entity)
      end

      # Drops any cached exclusion lookup for `model`, or for every open session when nil.
      def invalidate(model = nil)
        @registry&.invalidate_excluded_tags(model)
      end

      # Read-only view for `ph_composer.excluded_tags.get` (Setup section & agents). Never counts Edges.
      def summary(model, scope: Scope.active(model))
        settings = read(model)
        live = Tree.index(model)
        entries = settings.fetch("entries")
        excluded_ids = Tree.excluded_tag_ids(live, entries)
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

      # Kept-holder rows for `ph_composer.model.export_preflight`.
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
            "section" => "ph_composer.excluded_tags",
            "object_id" => holder.object_id,
            "message" => "#{holder.message} The tag is excluded, but this is still exported.",
            "blocks_export" => false,
            "locate" => { "name" => "ph_composer.excluded_tags.locate", "params" => { "path" => holder.holder_path } }
          }
        end
      end

      private

      def state_for(model)
        cache = @registry&.excluded_tags_cache(model)
        return build_state(model) unless cache

        cache[:state] ||= build_state(model)
      end

      def build_state(model)
        settings = begin
          read(model)
        rescue CodedError
          return State.new(:excluded_tag_ids => {}.freeze, :kept_object_ids => {}.freeze)
        end
        entries = settings.fetch("entries")
        return State.new(:excluded_tag_ids => {}.freeze, :kept_object_ids => {}.freeze) if entries.empty?

        live = Tree.index(model)
        excluded_ids = Tree.excluded_tag_ids(live, entries)
        return State.new(:excluded_tag_ids => {}.freeze, :kept_object_ids => {}.freeze) if excluded_ids.empty?

        State.new(:excluded_tag_ids => excluded_ids.freeze,
                  :kept_object_ids => Safety.kept_object_ids(model).freeze)
      end
    end
  end
end
