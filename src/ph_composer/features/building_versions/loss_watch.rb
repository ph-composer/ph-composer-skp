# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Tracks live Building Groups in memory per session so an exploded, deleted, or emptied active version
    # can be reported accurately and recovered via Undo, Rebuild, Switch, or Discard (BV-21, BV-22, BV-36, BV-49).
    module LossWatch
      Snapshot = Struct.new(:id, :name, :record, :dictionaries, :child_ids, :parent_path, keyword_init: true)
      LossRecord = Struct.new(:id, :snapshot, :cause, :revision, keyword_init: true)

      module_function

      def state(session)
        session.feature_state(:building_versions_loss_watch) { State.new(session) }
      end

      def install(feature)
        %i[session_created model_opened model_activated].each do |event|
          feature.on_host_event(event) { |session| state(session).refresh_baseline }
        end
        feature.on_host_event(:active_path_changed) { |session| state(session).track_edit_path }
        feature.on_host_event(:model_exploded) { |session| state(session).exploded }
        feature.on_host_event(:transaction_committed) { |session| state(session).committed }
        feature.on_host_event(:transaction_undone) { |session| state(session).reconcile_after_history }
        feature.on_host_event(:transaction_redone) { |session| state(session).reconcile_after_history }
        Sessions.all.each { |session| state(session).refresh_baseline }
      end

      class State
        def initialize(session)
          @session = session
          @snapshots = {}
          @last_causes = {}
          @loss = nil
          @saw_explode = false
          @open_version_id = nil
          @pending_close_version_id = nil
          clear_active_cache!
        end

        def track_edit_path
          return unless @session.valid?

          current = open_version_id(@session.model)
          if current
            @open_version_id = current
            @pending_close_version_id = nil
          elsif @open_version_id
            @pending_close_version_id = @open_version_id
            @open_version_id = nil
          end
        rescue StandardError => error
          Diagnostics.exception("building_versions_loss_watch", error)
        end

        def refresh_baseline
          return unless @session.valid?

          model = @session.model
          @saw_explode = false
          @loss = nil
          clear_active_cache!
          model_state = safe_state(model)
          snapshot_active_group(model, model_state) unless model_state.nil?
          track_edit_path
        rescue StandardError => error
          Diagnostics.exception("building_versions_loss_watch", error)
        end

        # SketchUp fires native `onExplode` after `onTransactionCommit`; upgrade the recorded loss in place.
        def exploded
          @saw_explode = true
          return unless @loss && @loss.revision == @session.revision && @loss.cause != "exploded"

          @loss.cause = "exploded"
          @last_causes[@loss.id] = "exploded"
          @session.changed(:building_versions, :loss_watch)
        end

        def committed
          return unless @session.valid?

          model = @session.model
          track_edit_path
          model_state = safe_state(model)
          return clear_prior_loss! if model_state.nil?

          if (record = active_group_live_record(model, model_state["active_id"]))
            return snapshot_entity(@active_entity, record, @active_parent_path)
          end

          handle_commit_state(model, model_state, safe_index(model))
        rescue StandardError => error
          Diagnostics.exception("building_versions_loss_watch", error)
        ensure
          @saw_explode = false
          @pending_close_version_id = nil unless open_version_id(@session.model)
        end

        def reconcile_after_history
          return unless @session.valid?

          @saw_explode = false
          clear_active_cache!
          model = @session.model
          model_state = safe_state(model)
          if model_state.nil? && @loss.nil? && @snapshots.empty?
            track_edit_path
            return
          end

          entries = safe_index(model)
          active_id = model_state&.fetch("active_id", nil)
          if active_id && entries.none? { |entry| entry.id == active_id }
            restore_loss_from_snapshot(active_id)
          else
            @loss = nil
            snapshot_active_group(model, model_state, entries)
          end
          track_edit_path
        rescue StandardError => error
          Diagnostics.exception("building_versions_loss_watch", error)
        end

        def lost_info(model)
          model_state = safe_state(model)
          return nil unless model_state && (active_id = model_state["active_id"])
          return nil if safe_index(model).any? { |entry| entry.id == active_id }

          loss = lost_record(model)
          return unknown_lost_info(active_id) unless loss

          children = loss.cause == "exploded" ? live_children(model, loss.snapshot) : []
          { "id" => active_id, "name" => loss.snapshot.name, "cause" => loss.cause,
            "can_undo" => @session.revision == loss.revision,
            "can_rebuild" => loss.cause == "exploded" && !children.empty?,
            "loose_child_count" => children.length }
        end

        def lost_record(model)
          model_state = safe_state(model)
          return nil unless model_state && (active_id = model_state["active_id"])
          return nil unless @loss && @loss.id == active_id
          return nil if safe_index(model).any? { |entry| entry.id == active_id }

          @loss
        end

        def live_children(model, snapshot)
          entities = OccurrencePath.resolve(model, snapshot.parent_path).entities
          by_id = entities.to_a.each_with_object({}) { |entity, map| map[entity.persistent_id] = entity }
          snapshot.child_ids.filter_map do |persistent_id|
            entity = by_id[persistent_id]
            entity unless entity.nil? || VERSION_STORE.marks?(entity)
          end
        rescue CodedError
          []
        end

        def pending?
          false
        end

        def detach
          @snapshots.clear
          @last_causes.clear
          @loss = nil
          clear_active_cache!
        end

        private

        def handle_commit_state(model, model_state, entries)
          if model_state.nil?
            clear_prior_loss!
            return
          end

          active_id = model_state["active_id"]
          if active_id && entries.none? { |entry| entry.id == active_id }
            clear_active_cache!
            record_new_loss(active_id) unless @loss && @loss.id == active_id
          else
            @snapshots.delete(@loss.id) if @loss && @loss.id != active_id
            @loss = nil
            snapshot_active_group(model, model_state, entries)
          end
        end

        def clear_prior_loss!
          @loss = nil
          clear_active_cache!
        end

        def clear_active_cache!
          @active_id = nil
          @active_entity = nil
          @active_parent_path = nil
        end

        def active_group_live_record(model, active_id)
          return nil unless @loss.nil? && active_id && @active_id == active_id && @active_entity &&
                            @active_parent_path&.empty?
          return nil if @active_entity.respond_to?(:deleted?) && @active_entity.deleted?
          return nil if @active_entity.respond_to?(:valid?) && !@active_entity.valid?

          parent = @active_entity.parent
          return nil unless parent.equal?(model) ||
                            (parent.respond_to?(:entities) &&
                             parent.entities.equal?(OccurrencePath.root_entities(model)))

          record = BuildingVersions::VERSION_STORE.read(@active_entity)
          record.is_a?(Hash) && record["id"] == active_id ? record : nil
        rescue CodedError, TypeError
          nil
        end

        def record_new_loss(active_id)
          snapshot = @snapshots[active_id]
          return unless snapshot

          cause = loss_cause(active_id)
          @last_causes[active_id] = cause
          @loss = LossRecord.new(:id => active_id, :snapshot => snapshot,
                                 :cause => cause, :revision => @session.revision)
          @session.changed(:building_versions, :loss_watch)
        end

        def loss_cause(active_id)
          return "exploded" if @saw_explode
          return "emptied" if [@open_version_id, @pending_close_version_id].include?(active_id)

          "deleted"
        end

        def restore_loss_from_snapshot(active_id)
          snapshot = @snapshots[active_id]
          unless snapshot
            @loss = nil
            return
          end

          cause = @last_causes.fetch(active_id, "deleted")
          @loss = LossRecord.new(:id => active_id, :snapshot => snapshot,
                                 :cause => cause, :revision => @session.revision)
        end

        def unknown_lost_info(active_id)
          { "id" => active_id, "name" => nil, "cause" => "unknown", "can_undo" => false,
            "can_rebuild" => false, "loose_child_count" => 0 }
        end

        def snapshot_active_group(model, model_state, entries = safe_index(model))
          active_id = model_state&.fetch("active_id", nil)
          counts = entries.filter_map(&:id).tally
          entry = active_id && counts[active_id] == 1 ? entries.find { |item| item.id == active_id } : nil
          return clear_active_cache! unless entry&.group?

          snapshot_entity(entry.entity, entry.record, entry.path[0...-1])
        end

        def snapshot_entity(entity, record, parent_path)
          id = record.fetch("id")
          @active_id = id
          @active_entity = entity
          @active_parent_path = parent_path.dup.freeze
          @snapshots[id] = Snapshot.new(
            :id => id, :name => record.fetch("name"), :record => DeepCopy.frozen(record),
            :dictionaries => DeepCopy.frozen(BuildingVersions.snapshot_dictionaries(entity)),
            :child_ids => entity.entities.to_a.map(&:persistent_id).freeze,
            :parent_path => @active_parent_path
          )
        end

        def open_version_id(model)
          Array(model.active_path).reverse_each do |entity|
            next unless BuildingVersions.version_entity?(entity)

            return BuildingVersions::VERSION_STORE.read(entity)&.fetch("id", nil)
          rescue CodedError
            return nil
          end
          nil
        end

        def safe_state(model)
          BuildingVersions.state(model)
        rescue CodedError
          nil
        end

        def safe_index(model)
          BuildingVersions.index(model)
        rescue CodedError
          []
        end
      end
    end
  end
end
