# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Public schemas, queries, and actions for Building Versions.
    module Declarations
      CONTRACT_VERSION = 1

      module Shapes
        extend SchemaShapes

        VERSION_ID = described({ "type" => "string", "pattern" => "^bvr_[A-Za-z0-9]{12}$" },
                               "Building Version id.").freeze
        VERSION_NAME = described({ "type" => "string", "minLength" => 1 }, "Building Version name.").freeze
        COUNT = { "type" => "integer", "minimum" => 0 }.freeze
        PATH = list({ "type" => "integer" }, :description => "Root-to-Group persistent-id path.").freeze

        VERSION_ROW = object({
          "id" => { "type" => %w[string null] },
          "name" => { "type" => %w[string null] },
          "state" => { "type" => "string", "enum" => %w[group component unreadable] },
          "active" => { "type" => "boolean" },
          "existing" => { "type" => "boolean" },
          "locked" => { "type" => "boolean" },
          "copied_from_id" => { "type" => %w[string null] },
          "copied_from_name" => { "type" => %w[string null] },
          "path" => PATH,
          "hidden" => { "type" => "boolean" }
        }).freeze

        LOST_VERSION = object({
          "id" => VERSION_ID,
          "name" => { "type" => %w[string null] },
          "cause" => { "type" => "string", "enum" => %w[exploded deleted emptied unknown] },
          "can_undo" => { "type" => "boolean" },
          "can_rebuild" => { "type" => "boolean" },
          "loose_child_count" => COUNT
        }).freeze

        LIST_RESULT = object({
          "versioned" => { "type" => "boolean" },
          "active_id" => { "type" => %w[string null] },
          "visibility_agrees" => { "type" => "boolean" },
          "outside_count" => COUNT,
          "lost" => LOST_VERSION.merge("type" => %w[object null]).freeze,
          "versions" => list(VERSION_ROW)
        }).freeze

        DUPLICATE_PARAMS = object({ "name" => VERSION_NAME, "source_id" => VERSION_ID },
                                  :optional => ["source_id"]).freeze
        DUPLICATE_RESULT = object({ "id" => VERSION_ID, "name" => VERSION_NAME,
                                    "copied_from_id" => VERSION_ID }).freeze
        LOOSE_ACTION = described(
          { "type" => "string", "enum" => %w[keep delete] },
          "What to do with loose geometry from an exploded active Building Version (keep at root or delete)."
        ).freeze

        SWITCH_PARAMS = object({
          "version_id" => VERSION_ID,
          "loose_action" => LOOSE_ACTION
        }, :optional => ["loose_action"]).freeze
        SWITCH_RESULT = object({
          "active_id" => VERSION_ID, "locked" => { "type" => "boolean" }, "erased_loose_count" => COUNT
        }).freeze
        REBUILD_RESULT = object({
          "id" => VERSION_ID, "name" => VERSION_NAME, "regrouped_count" => COUNT
        }).freeze
        DISCARD_LOST_PARAMS = object({
          "loose_action" => LOOSE_ACTION
        }, :optional => ["loose_action"]).freeze
        DISCARD_LOST_RESULT = object({
          "discarded_id" => VERSION_ID, "erased_loose_count" => COUNT
        }).freeze
        FINISH_NATIVE_COPY_PARAMS = object(
          { "copy_path" => PATH, "source_id" => VERSION_ID, "source_path" => PATH },
          :optional => ["source_path"]
        ).freeze
        DELETE_PARAMS = object({ "version_id" => VERSION_ID }).freeze
        DELETE_RESULT = object({ "deleted_id" => VERSION_ID,
                                 "active_id" => { "type" => %w[string null] } }).freeze
        RENAME_PARAMS = object({ "version_id" => VERSION_ID, "name" => VERSION_NAME }).freeze
        RENAME_RESULT = object({ "id" => VERSION_ID, "name" => VERSION_NAME }).freeze
        REORDER_PARAMS = object({
          "order" => described(list(VERSION_ID), "Complete list of Building Version ids in the desired display order.")
        }).freeze
        REORDER_RESULT = object({ "order" => list(VERSION_ID) }).freeze
        SET_EXISTING_PARAMS = object({
          "version_id" => VERSION_ID,
          "existing" => described({ "type" => "boolean" },
                                  "True to mark this version as the Existing building (clears any other); " \
                                  "false to clear it.")
        }).freeze
        SET_EXISTING_RESULT = object({ "id" => VERSION_ID, "existing" => { "type" => "boolean" } }).freeze
        SET_LOCKED_PARAMS = object({
          "version_id" => VERSION_ID,
          "locked" => described({ "type" => "boolean" },
                                "True to lock this Building Version against edits; false to unlock it.")
        }).freeze
        SET_LOCKED_RESULT = object({ "id" => VERSION_ID, "locked" => { "type" => "boolean" } }).freeze
        ADOPT_OUTSIDE_PARAMS = object({ "name" => VERSION_NAME }, :optional => ["name"]).freeze
        ADOPT_OUTSIDE_RESULT = object({
          "version_id" => VERSION_ID,
          "version_name" => VERSION_NAME,
          "created_version" => { "type" => "boolean" },
          "adopted_count" => COUNT
        }).freeze
      end

      READ_REFUSES = %w[record.unreadable].freeze
      TARGET_REFUSES = %w[record.unreadable target.ambiguous target.changed target.not_found target.wrong_kind].freeze
      CONTEXT_REFUSES = (TARGET_REFUSES + ["session.inactive"]).freeze
      DUPLICATE_REFUSES = (CONTEXT_REFUSES + [Codes::DUPLICATE_NAME, "validation.failed",
                                              "target.shared_definition", "copy.rule_missing",
                                              "extension.invalid", "reference.invalid"]).freeze
      SWITCH_REFUSES = (CONTEXT_REFUSES + %w[target.locked target.shared_definition]).freeze
      DELETE_REFUSES = (CONTEXT_REFUSES + ["target.locked", Codes::LAST_VERSION]).freeze
      RENAME_REFUSES = (TARGET_REFUSES + [Codes::DUPLICATE_NAME, "validation.failed"]).freeze
      REORDER_REFUSES = TARGET_REFUSES
      SET_LOCKED_REFUSES = CONTEXT_REFUSES
      ADOPT_OUTSIDE_REFUSES = (CONTEXT_REFUSES + %w[target.locked target.shared_definition validation.failed
                                                    copy.rule_missing]).uniq.freeze
      REBUILD_REFUSES = (CONTEXT_REFUSES + %w[target.locked target.shared_definition validation.failed
                                              copy.rule_missing] + [Codes::NOT_REBUILDABLE]).uniq.freeze
      DISCARD_LOST_REFUSES = (CONTEXT_REFUSES + %w[target.locked target.shared_definition]).freeze
      FINISH_NATIVE_COPY_REFUSES = (CONTEXT_REFUSES + %w[target.locked target.shared_definition validation.failed
                                                         copy.rule_missing extension.invalid
                                                         reference.invalid]).uniq.freeze

      EXAMPLE_ID = "bvr_Ab12Cd34Ef56"
      EXAMPLE_SOURCE_ID = "bvr_Zz12Cd34Ef56"

      module_function

      def install(feature)
        validator = lambda do |record|
          BuildingVersions.valid_record?(record) ? [] : ["Building Version record is invalid."]
        end
        feature.reference_target(Records::ReferenceTarget.new(
          :id => REFERENCE_KIND, :label => "Building Version", :schema_version => SCHEMA_VERSION,
          :records => Operations.method(:reference_entries), :validate => validator,
          :home => :version, :scoped => true
        ))
        install_reads(feature)
        install_lifecycle(feature)
        install_metadata_actions(feature)
      end

      def install_reads(feature)
        feature.query("#{FEATURE_ID}.list",
                      :description => "List Building Versions in order, with active, Existing and Locked flags, " \
                                      "copy origin, visibility agreement, and count of Zones outside every version.",
                      :refuses => READ_REFUSES, :params => Shapes.object({}),
                      :result => Shapes::LIST_RESULT, :examples => [{}]) do |request|
          Operations.list(request)
        end
        feature.snapshot_section("#{FEATURE_ID}.versions", :query => "#{FEATURE_ID}.list", :dependencies => [:model])
      end

      def install_lifecycle(feature)
        feature.action("#{FEATURE_ID}.duplicate",
                       :description => "Copy a Building Version Group with all nested geometry and version-owned " \
                                       "records, keeping every object id, and make the copy active.",
                       :refuses => DUPLICATE_REFUSES, :transitions => [TRANSITION_PATHS_CHANGED],
                       :params => Shapes::DUPLICATE_PARAMS, :result => Shapes::DUPLICATE_RESULT,
                       :undo_name => "Duplicate Building Version", :user_only => true,
                       :side_effects => "Copies the Building Group, updates visibility and locks, and activates " \
                                        "the copy.",
                       :examples => [{ "name" => "Option B" },
                                     { "source_id" => EXAMPLE_ID, "name" => "Option B" }]) do |request, proposal|
          Operations.duplicate(request, proposal, :name => request.params.fetch("name"),
                                                  :source_id => request.params["source_id"])
        end

        feature.action("#{FEATURE_ID}.switch",
                       :description => "Make the named Building Version active, showing it and hiding and locking " \
                                       "every other version.",
                       :refuses => SWITCH_REFUSES, :params => Shapes::SWITCH_PARAMS, :result => Shapes::SWITCH_RESULT,
                       :undo_name => "Switch Building Version", :user_only => true,
                       :side_effects => "Updates the active Building Version mark, visibility, and locks, and " \
                                        "optionally keeps or deletes loose Zones from an exploded version.",
                       :examples => [{ "version_id" => EXAMPLE_ID },
                                     { "version_id" => EXAMPLE_ID, "loose_action" => "delete" }]) do |request, proposal|
          Operations.switch(request, proposal, :version_id => request.params.fetch("version_id"),
                                               :loose_action => request.params["loose_action"])
        end

        feature.action("#{FEATURE_ID}.delete",
                       :description => "Delete one unlocked Building Version and activate the next remaining one.",
                       :refuses => DELETE_REFUSES, :params => Shapes::DELETE_PARAMS, :result => Shapes::DELETE_RESULT,
                       :undo_name => "Delete Building Version", :user_only => true,
                       :side_effects => "Erases the Building Group and its version-owned records, and updates " \
                                        "the active version.",
                       :examples => [{ "version_id" => EXAMPLE_ID }]) do |request, proposal|
          Operations.delete(request, proposal, :version_id => request.params.fetch("version_id"))
        end
        install_adopt_outside(feature)
      end

      def install_adopt_outside(feature)
        feature.action("#{FEATURE_ID}.adopt_outside",
                       :description => "Adopt root Zones, Spaces, and line groups outside every Building Group " \
                                       "into the active Building Version, or group them into the first Building " \
                                       "Version in an unversioned file, leaving site Shading outside.",
                       :refuses => ADOPT_OUTSIDE_REFUSES, :transitions => [TRANSITION_PATHS_CHANGED],
                       :params => Shapes::ADOPT_OUTSIDE_PARAMS, :result => Shapes::ADOPT_OUTSIDE_RESULT,
                       :undo_name => "Adopt Outside Geometry", :user_only => true,
                       :side_effects => "Re-places or groups outside building geometry into the active Building " \
                                        "Group and rewrites internal adjacency pair paths.",
                       :examples => [{}, { "name" => "Building" }]) do |request, proposal|
          Operations.adopt_outside(request, proposal, :name => request.params["name"])
        end
        install_recovery(feature)
      end

      def install_recovery(feature)
        feature.action("#{FEATURE_ID}.rebuild",
                       :description => "Regroup the remembered geometry of an exploded active Building Version, " \
                                       "restore its version records from memory, and rewrite internal adjacency pairs.",
                       :refuses => REBUILD_REFUSES, :transitions => [TRANSITION_PATHS_CHANGED],
                       :params => Shapes.object({}), :result => Shapes::REBUILD_RESULT,
                       :undo_name => "Rebuild Building Version", :user_only => true,
                       :side_effects => "Groups the exploded version's children back into a Building Group.",
                       :examples => [{}]) do |request, proposal|
          Operations.rebuild(request, proposal)
        end

        feature.action("#{FEATURE_ID}.discard_lost",
                       :description => "Clear a lost Building Version when no other versions remain, returning the " \
                                       "file to its unversioned state.",
                       :refuses => DISCARD_LOST_REFUSES, :params => Shapes::DISCARD_LOST_PARAMS,
                       :result => Shapes::DISCARD_LOST_RESULT, :undo_name => "Discard Lost Building Version",
                       :user_only => true,
                       :side_effects => "Clears the Building Versions state record and optionally deletes loose " \
                                        "exploded geometry.",
                       :examples => [{}, { "loose_action" => "delete" }]) do |request, proposal|
          Operations.discard_lost(request, proposal, :loose_action => request.params.fetch("loose_action", "keep"))
        end

        feature.action("#{FEATURE_ID}.finish_native_copy",
                       :description => "Finish a natively copied Building Group as a hidden, locked inactive " \
                                       "Building Version.",
                       :refuses => FINISH_NATIVE_COPY_REFUSES, :transitions => [TRANSITION_PATHS_CHANGED],
                       :params => Shapes::FINISH_NATIVE_COPY_PARAMS, :result => Shapes::DUPLICATE_RESULT,
                       :undo_name => "Finish Copied Building Version", :user_only => true,
                       :side_effects => "Isolates nested Groups inside the copy, writes a copy version record, " \
                                        "rewrites internal adjacency pairs, and hides and locks the copy.",
                       :examples => [{ "copy_path" => [200], "source_id" => EXAMPLE_ID }]) do |request, proposal|
          Operations.finish_native_copy(request, proposal, :copy_path => request.params.fetch("copy_path"),
                                                           :source_id => request.params.fetch("source_id"),
                                                           :source_path => request.params["source_path"])
        end
      end

      def install_metadata_actions(feature)
        feature.action("#{FEATURE_ID}.rename",
                       :description => "Rename one Building Version, even when Locked.",
                       :refuses => RENAME_REFUSES, :params => Shapes::RENAME_PARAMS, :result => Shapes::RENAME_RESULT,
                       :undo_name => "Rename Building Version", :user_only => true,
                       :side_effects => "Updates the Building Version name and its Group name.",
                       :examples => [{ "version_id" => EXAMPLE_ID, "name" => "Option C" }]) do |request, proposal|
          Operations.rename(request, proposal, :version_id => request.params.fetch("version_id"),
                                               :name => request.params.fetch("name"))
        end

        feature.action("#{FEATURE_ID}.reorder",
                       :description => "Set the display order of the Building Versions in the file.",
                       :refuses => REORDER_REFUSES, :params => Shapes::REORDER_PARAMS,
                       :result => Shapes::REORDER_RESULT,
                       :undo_name => "Reorder Building Versions", :user_only => true,
                       :side_effects => "Updates the Model's Building Version order.",
                       :examples => [{ "order" => [EXAMPLE_ID, EXAMPLE_SOURCE_ID] }]) do |request, proposal|
          Operations.reorder(request, proposal, :order => request.params.fetch("order"))
        end

        feature.action("#{FEATURE_ID}.set_existing",
                       :description => "Mark or unmark a Building Version as the Existing building (at most one).",
                       :refuses => TARGET_REFUSES, :params => Shapes::SET_EXISTING_PARAMS,
                       :result => Shapes::SET_EXISTING_RESULT, :undo_name => "Mark Existing Building Version",
                       :user_only => true,
                       :side_effects => "Updates Existing flags across the Building Versions.",
                       :examples => [{ "version_id" => EXAMPLE_ID, "existing" => true }]) do |request, proposal|
          Operations.set_existing(request, proposal, :version_id => request.params.fetch("version_id"),
                                                     :existing => request.params.fetch("existing"))
        end

        feature.action("#{FEATURE_ID}.set_locked",
                       :description => "Lock or unlock a Building Version.",
                       :refuses => SET_LOCKED_REFUSES, :params => Shapes::SET_LOCKED_PARAMS,
                       :result => Shapes::SET_LOCKED_RESULT, :undo_name => "Lock Building Version",
                       :user_only => true,
                       :side_effects => "Updates the version lock flag and Group lock (closing an open edit " \
                                        "context when locking the active version).",
                       :examples => [{ "version_id" => EXAMPLE_ID, "locked" => true }]) do |request, proposal|
          Operations.set_locked(request, proposal, :version_id => request.params.fetch("version_id"),
                                                   :locked => request.params.fetch("locked"))
        end
      end
    end
  end
end
