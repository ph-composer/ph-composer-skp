# frozen_string_literal: true

module PhComposer
  # Foundation capability exposing Model-scoped SketchUp tag and tag-folder exclusion
  # (`ph_composer.excluded_tags`), registered through the same contribution contracts as features
  # (context/CONTRACTS.md, "Excluded SketchUp tags").
  module ExcludedTagsFeature
    FEATURE_ID = "ph_composer.excluded_tags"
    GET = "#{FEATURE_ID}.get"
    TAGS = "#{FEATURE_ID}.tags"
    SUGGEST = "#{FEATURE_ID}.suggest"
    SET = "#{FEATURE_ID}.set"
    DISMISS_SUGGESTION = "#{FEATURE_ID}.dismiss_suggestion"
    LOCATE = "#{FEATURE_ID}.locate"
    PREFLIGHT = "#{FEATURE_ID}.export_preflight"
    SECTION = "#{FEATURE_ID}.preflight"
    HOLDER_KEPT_CODE = "excluded_tags.holder_kept"

    extend SchemaShapes

    ENTRY_INPUT = object({
      "kind" => { "type" => "string", "enum" => %w[tag folder],
                  "description" => "Whether persistent_id names a SketchUp tag or a SketchUp tag folder." },
      "persistent_id" => { "type" => "integer", "minimum" => 1,
                           "description" => "Persistent id of the SketchUp tag or tag folder." }
    }).freeze

    ENTRY_ROW = object({
      "kind" => { "type" => "string", "enum" => %w[tag folder] },
      "persistent_id" => { "type" => "integer", "minimum" => 1 },
      "stored_name" => { "type" => "string" },
      "name" => { "type" => "string" },
      "missing" => { "type" => "boolean" },
      "folder_name" => { "type" => %w[string null] },
      "covered_tags" => list({ "type" => "string" })
    }).freeze

    KEPT_ROW = object({
      "container_path" => list({ "type" => "integer" }),
      "holder_path" => list({ "type" => "integer" }),
      "kind" => { "type" => "string" },
      "label" => { "type" => "string" },
      "group_name" => { "type" => %w[string null] },
      "tag_id" => { "type" => "integer" },
      "tag_name" => { "type" => "string" },
      "message" => { "type" => "string" },
      "object_id" => { "type" => %w[string null] },
      "locate" => object({ "name" => { "type" => "string" }, "params" => { "type" => "object" } })
    }).freeze

    GET_RESULT = object({
      "entries" => list(ENTRY_ROW),
      "totals" => object({
        "excluded_groups" => { "type" => "integer", "minimum" => 0 },
        "kept_groups" => { "type" => "integer", "minimum" => 0 }
      }),
      "kept" => list(KEPT_ROW),
      "suggestion_dismissed" => { "type" => "boolean" }
    }).freeze

    TAGS_RESULT = object({
      "tree" => { "type" => "array", "items" => { "type" => "object" },
                  "description" => "Live SketchUp tag folders and top-level tags, excluding Untagged, with " \
                                   "outside-Zone Group counts." }
    }).freeze

    SUGGEST_TAG = object({
      "persistent_id" => { "type" => "integer", "minimum" => 1 },
      "name" => { "type" => "string" },
      "group_count" => { "type" => "integer", "minimum" => 0 },
      "edge_count" => { "type" => "integer", "minimum" => 0 }
    }).freeze

    SUGGEST_RESULT = object({
      "dismissed" => { "type" => "boolean" },
      "threshold_edges" => { "type" => "integer", "minimum" => 1 },
      "tags" => list(SUGGEST_TAG)
    }).freeze

    SET_PARAMS = object({
      "entries" => list(ENTRY_INPUT, :description => "SketchUp tags and tag folders to exclude in this Model."),
      "expected_entries" => list(ENTRY_INPUT,
                                 :description => "Optional previous entries list for optimistic concurrency.")
    }, :optional => ["expected_entries"]).freeze

    DISMISS_PARAMS = object({
      "dismissed" => { "type" => "boolean",
                       "description" => "Whether to dismiss the Export tag suggestion; defaults to true." }
    }, :optional => ["dismissed"]).freeze

    DISMISS_RESULT = object({
      "suggestion_dismissed" => { "type" => "boolean" }
    }).freeze

    LOCATE_PARAMS = object({
      "path" => { "type" => "array", "minItems" => 1, "items" => { "type" => "integer" },
                  "description" => "Root-to-entity persistent-id path of the kept object to frame." }
    }).freeze

    LOCATE_RESULT = object({
      "located" => { "type" => "boolean" },
      "path" => list({ "type" => "integer" }),
      "selected" => { "type" => "boolean" }
    }).freeze

    module_function

    def install(registry)
      feature = registry.feature(FEATURE_ID, :contract_version => Declarations::CONTRACT_VERSION)
      feature.code(HOLDER_KEPT_CODE,
                   :description => "A Group or component on an excluded SketchUp tag carries or contains PH-Composer " \
                                   "data, so it is still read and exported.")
      install_queries(feature)
      install_actions(feature)
      install_view_commands(feature)
      feature.export_contributor(SECTION, :section_version => 1, :preflight => PREFLIGHT)
      feature.snapshot_section("#{FEATURE_ID}.summary", :query => GET, :dependencies => [:model])
    end

    def install_queries(feature)
      feature.query(GET,
                    :description => "The Model's excluded SketchUp tags and folders, resolved against live tags, " \
                                    "with outside-Zone Group counts and kept PH-Composer holders. Never reads Edges.",
                    :params => object({}), :result => GET_RESULT, :refuses => %w[record.unreadable],
                    :examples => [{}]) do |request|
        ExcludedTags.summary(request.model, :scope => request.scope)
      end
      feature.query(TAGS,
                    :description => "The Model's live SketchUp tag folder and tag tree (excluding Untagged), with " \
                                    "the count of Groups and components on each outside every Zone. Never reads Edges.",
                    :params => object({}), :result => TAGS_RESULT, :refuses => %w[record.unreadable],
                    :examples => [{}]) do |request|
        ExcludedTags.tag_tree(request.model, :scope => request.scope)
      end
      feature.query(SUGGEST,
                    :description => "Unexcluded SketchUp tags whose record-free Groups outside Zones hold many " \
                                    "Edges and can be excluded to keep edits and Make Zone fast.",
                    :params => object({}), :result => SUGGEST_RESULT, :refuses => %w[record.unreadable],
                    :examples => [{}]) do |request|
        ExcludedTags.suggest(request.model, :scope => request.scope)
      end
      feature.query(PREFLIGHT,
                    :description => "Export preflight advisories for PH-Composer holders on excluded SketchUp tags.",
                    :params => object({}), :result => Export::PREFLIGHT_RESULT,
                    :refuses => %w[record.unreadable], :examples => [{}]) do |request|
        { "findings" => ExcludedTags.preflight_findings(request.model, :scope => request.scope), "repairs" => [] }
      end
    end

    def install_actions(feature)
      feature.action(SET,
                     :description => "Replace the Model's excluded SketchUp tags and tag folders in one Undo step. " \
                                     "Refuses Untagged and unknown ids; keeps stored names for missing entries.",
                     :params => SET_PARAMS, :result => GET_RESULT,
                     :refuses => %w[record.unreadable target.changed target.not_found validation.failed],
                     :undo_name => "Exclude SketchUp Tags",
                     :side_effects => "Stores the excluded SketchUp tags and folders on the Model.",
                     :examples => [{ "entries" => [{ "kind" => "folder",
                                                     "persistent_id" => 48_880 }] }]) do |request, proposal|
        set_entries(request, proposal)
      end
      feature.action(DISMISS_SUGGESTION,
                     :description => "Store whether the Export tag-exclusion suggestion is dismissed in this Model, " \
                                     "as its own Undo step.",
                     :params => DISMISS_PARAMS, :result => DISMISS_RESULT,
                     :refuses => %w[record.unreadable target.changed validation.failed],
                     :undo_name => "Dismiss Tag Exclusion Suggestion",
                     :side_effects => "Stores suggestion dismissal on the Model.",
                     :examples => [{ "dismissed" => true }]) do |request, proposal|
        dismiss_suggestion(request, proposal)
      end
    end

    def install_view_commands(feature)
      feature.view_command(LOCATE,
                           :description => "Frame a kept PH-Composer object on an excluded SketchUp tag in the " \
                                           "viewport and select it when it is in the active edit context.",
                           :params => LOCATE_PARAMS, :result => LOCATE_RESULT,
                           :refuses => %w[target.not_found],
                           :side_effects => "Moves the camera and updates selection if in the active edit context. " \
                                            "Writes no Model data and leaves no Undo entry.",
                           :examples => [{ "path" => [1201, 1205] }]) do |request|
        locate(request)
      end
    end

    # Stages the Model's persisted loose-record definition index inside the same Undo step as `set`.
    class LooseIndexStep
      def initialize(ids)
        @ids = ids
      end

      def panel_tag
        nil
      end

      def descriptor
        { "name" => "update_excluded_tags_loose_index", "ids" => @ids }
      end

      def apply(model, _slots = nil)
        ExcludedTags.write_loose_definition_ids(model, @ids)
        []
      end

      def affected
        []
      end
    end

    def set_entries(request, proposal)
      model = request.model
      before = ExcludedTags.read(model)
      check_expected_entries!(before, request.params["expected_entries"])
      live = ExcludedTags::Tree.index(model)
      stored_by_key = before.fetch("entries").to_h { |entry| [[entry["kind"], entry["persistent_id"]], entry] }
      built = build_entries(request.params.fetch("entries"), live, stored_by_key)
      normalized = ExcludedTags::Tree.normalize_entries(live, built)
      after = before.merge("entries" => normalized)
      ExcludedTags::SETTINGS.propose(model, proposal, :values => after, :expected_values => before)
      loose_ids = stage_loose_index(model, proposal, live, before, after)
      # Preview and post-apply readback: compute resolved view against `after` so preview matches apply.
      resolved_view(model, live, after, request.scope, :extra_loose_ids => loose_ids)
    end

    def dismiss_suggestion(request, proposal)
      model = request.model
      before = ExcludedTags.read(model)
      dismissed = request.params.fetch("dismissed", true) == true
      after = before.merge("suggestion_dismissed" => dismissed)
      ExcludedTags::SETTINGS.propose(model, proposal, :values => after, :expected_values => before)
      { "suggestion_dismissed" => dismissed }
    end

    def locate(request)
      model = request.model
      path = request.params.fetch("path")
      entities = OccurrencePath.along(model, path)
      unless entities && !entities.empty?
        raise CodedError.new("target.not_found", "No object was found at path #{path.inspect}.")
      end

      leaf = entities.last
      parent_transform = entities[0...-1].reduce(Geom::Transformation.new) { |acc, ent| acc * ent.transformation }
      points = world_bounds_points(leaf, parent_transform)
      ViewFraming.call(model.active_view, points, [leaf])
      selected = select_in_active_context(model, entities)
      { "located" => true, "path" => path, "selected" => selected }
    end

    def preflight_findings(request)
      ExcludedTags.preflight_findings(request.model, :scope => request.scope)
    rescue CodedError => error
      [{ "code" => error.code, "section" => FEATURE_ID, "object_id" => nil,
         "message" => error.message, "blocks_export" => true }]
    end

    def check_expected_entries!(before, expected)
      return if expected.nil?

      current_keys = before.fetch("entries").map { |entry| [entry["kind"], entry["persistent_id"]] }
      expected_keys = expected.map { |entry| [entry["kind"], entry["persistent_id"]] }
      return if current_keys == expected_keys

      raise CodedError.new("target.changed",
                           "Excluded SketchUp tags changed since they were read. Nothing was written.")
    end

    def build_entries(requested, live, stored_by_key)
      seen = {}
      requested.map do |entry|
        kind = entry.fetch("kind")
        pid = entry.fetch("persistent_id")
        key = [kind, pid]
        if seen[key]
          raise CodedError.new("validation.failed",
                               "Duplicate SketchUp #{kind} #{pid} in excluded tags. Nothing was written.")
        end
        seen[key] = true
        resolve_requested_entry(kind, pid, live, stored_by_key)
      end
    end

    def resolve_requested_entry(kind, pid, live, stored_by_key)
      if kind == "tag" && pid == live.untagged_id
        raise CodedError.new("validation.failed",
                             "Untagged cannot be excluded. Nothing was written.")
      end

      existing = stored_by_key[[kind, pid]]
      return DeepCopy.call(existing) if existing

      live_item = kind == "folder" ? live.folders_by_id[pid] : live.tags_by_id[pid]
      return { "kind" => kind, "persistent_id" => pid, "name" => live_item.name.to_s } if live_item

      raise CodedError.new("target.not_found",
                           "No SketchUp #{kind} with persistent id #{pid} exists in this Model. Nothing was written.")
    end

    def stage_loose_index(model, proposal, live, before, after)
      return [] if before == after

      after_ids = ExcludedTags::Tree.excluded_tag_ids(live, after.fetch("entries"))
      if after_ids.empty?
        proposal.add_step(LooseIndexStep.new([]), :scopes => [ExcludedTags::SETTINGS.scope])
        return []
      end

      before_ids = ExcludedTags::Tree.excluded_tag_ids(live, before.fetch("entries"))
      newly_excluded = after_ids.reject { |id, _| before_ids.key?(id) }
      existing = ExcludedTags.loose_definition_ids(model)
      loose_ids = if newly_excluded.empty?
                    existing.keys
                  else
                    ExcludedTags::Safety.find_loose_record_definitions(
                      model, live, newly_excluded, :existing_ids => existing
                    )
                  end
      proposal.add_step(LooseIndexStep.new(loose_ids), :scopes => [ExcludedTags::SETTINGS.scope])
      loose_ids
    end

    def resolved_view(model, live, settings, scope, extra_loose_ids: [])
      entries = settings.fetch("entries")
      excluded_ids = ExcludedTags::Tree.excluded_tag_ids(live, entries)
      if excluded_ids.empty?
        return {
          "entries" => ExcludedTags::Tree.resolve_entries(live, entries),
          "totals" => { "excluded_groups" => 0, "kept_groups" => 0 },
          "kept" => [],
          "suggestion_dismissed" => settings.fetch("suggestion_dismissed")
        }
      end

      session = Sessions.session_for(model)
      if session && !extra_loose_ids.empty?
        store = session.feature_state(:excluded_tags_loose_defs) { {} }
        extra_loose_ids.each { |id| store[id] = true }
      end
      analysis = ExcludedTags::Safety.analyze(model, live, excluded_ids, :scope => scope)
      {
        "entries" => ExcludedTags::Tree.resolve_entries(live, entries),
        "totals" => { "excluded_groups" => analysis.excluded_groups, "kept_groups" => analysis.kept_groups },
        "kept" => analysis.kept_holders.map(&:to_h),
        "suggestion_dismissed" => settings.fetch("suggestion_dismissed")
      }
    end

    def world_bounds_points(entity, parent_transform)
      return [] unless entity.respond_to?(:bounds)

      box = entity.bounds
      return [] unless box && (!box.respond_to?(:empty?) || !box.empty?)

      (0..7).map { |index| box.corner(index).transform(parent_transform) }
    end

    def select_in_active_context(model, entities)
      active = Array(model.active_path).map(&:persistent_id)
      parent_ids = entities[0...-1].map(&:persistent_id)
      return false unless active == parent_ids && model.respond_to?(:selection) && model.selection

      model.selection.clear
      model.selection.add(entities.last)
      true
    end

    private_class_method :install_queries, :install_actions, :install_view_commands, :set_entries,
                         :dismiss_suggestion, :locate, :check_expected_entries!, :build_entries,
                         :resolve_requested_entry, :stage_loose_index, :resolved_view,
                         :world_bounds_points, :select_in_active_context
  end
end
