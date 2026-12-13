# frozen_string_literal: true

module PhComposer
  module BuildingVersions
    # Tracks the active Building Group in memory per session so an exploded, deleted, or emptied active
    # version can be reported accurately and recovered via Undo, Rebuild, Switch, or Discard (BV-21, BV-22,
    # BV-36, BV-49). Normal live-version commits check the cached active entity in O(1) without walking root.
    module LossWatch
      Snapshot = Struct.new(:id, :name, :record, :dictionaries, :child_ids, :parent_path, keyword_init: true)
      LossRecord = Struct.new(:id, :snapshot, :cause, :steps_since_loss, :revision, keyword_init: true)
      RecoveredLoss = Struct.new(:loss, :depth, keyword_init: true)

      module_function

      def state(session)
        session.feature_state(:building_versions_loss_watch) { State.new(session) }
      end

      def install(feature)
        %i[session_created model_opened].each do |event|
          feature.on_host_event(event) { |session| state(session).refresh_baseline }
        end
        feature.on_host_event(:model_activated) { |session| state(session).activated }
        feature.on_host_event(:active_path_changed) { |session| state(session).track_edit_path }
        feature.on_host_event(:model_exploded) { |session| state(session).exploded }
        feature.on_host_event(:transaction_committed) { |session| state(session).committed }
        feature.on_host_event(:transaction_undone) { |session| state(session).undone }
        feature.on_host_event(:transaction_redone) { |session| state(session).redone }
        Sessions.all.each { |session| state(session).refresh_baseline }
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

      def unknown_lost_info(active_id)
        { "id" => active_id, "name" => nil, "cause" => "unknown", "can_undo" => false,
          "can_rebuild" => false, "loose_child_count" => 0 }
      end

      class State
        def initialize(session)
          @session = session
          @snapshots = {}
          @recovered_losses = []
          @redo_losses = []
          @loss = nil
          @saw_explode = false
          @open_version_id = nil
          @pending_close_version_id = nil
          clear_active_cache!
        end

        def track_edit_path
          return unless @session.valid?

          current = LossWatch.open_version_id(@session.model)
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

        def activated
          return unless @session.valid?

          @saw_explode = false
          clear_active_cache!
          model = @session.model
          model_state = LossWatch.safe_state(model)
          entries = model_state ? LossWatch.safe_index(model) : []
          active_id = model_state&.fetch("active_id", nil)
          if @loss && active_id == @loss.id && entries.none? { |entry| entry.id == active_id }
            return track_edit_path
          end

          @loss = nil
          snapshot_active_group(model, model_state, entries) if model_state
          track_edit_path
        rescue StandardError => error
          Diagnostics.exception("building_versions_loss_watch", error)
        end

        def refresh_baseline
          return unless @session.valid?

          model = @session.model
          @saw_explode = false
          @loss = nil
          @recovered_losses.clear
          @redo_losses.clear
          clear_active_cache!
          model_state = LossWatch.safe_state(model)
          snapshot_active_group(model, model_state) unless model_state.nil?
          track_edit_path
        rescue StandardError => error
          Diagnostics.exception("building_versions_loss_watch", error)
        end

        # Native `onExplode` arrives after `onTransactionCommit`; Ruby `Group#explode` arrives before it while
        # the exploded Group is already missing. Require released children to upgrade an existing Delete so an
        # unrelated Group#explode cannot relabel a prior Delete in the same revision.
        def exploded
          if @loss && @loss.revision == @session.revision && @loss.cause == "deleted" &&
             !live_children(@session.model, @loss.snapshot).empty?
            @loss.cause = "exploded"
            @session.changed(:building_versions, :loss_watch)
            return
          end

          return unless @loss.nil? && @session.valid? && active_missing_now?(@session.model)

          @saw_explode = true
        end

        def committed
          return unless @session.valid?

          @redo_losses.clear
          model = @session.model
          track_edit_path
          model_state = LossWatch.safe_state(model)
          return record_discarded_state if model_state.nil?

          if (record = active_group_live_record(model, model_state["active_id"]))
            increment_recovery_depth unless @session.joining_undo_step?
            return snapshot_entity(@active_entity, record, @active_parent_path)
          end

          handle_commit_state(model, model_state, LossWatch.safe_index(model))
        rescue StandardError => error
          Diagnostics.exception("building_versions_loss_watch", error)
        ensure
          @saw_explode = false
          @pending_close_version_id = nil unless @session.valid? && LossWatch.open_version_id(@session.model)
        end

        def undone
          return if !@session.valid? || @session.mutating?

          apply_history_transition(:undo)
        rescue StandardError => error
          Diagnostics.exception("building_versions_loss_watch", error)
        end

        def redone
          return if !@session.valid? || @session.mutating?

          apply_history_transition(:redo)
        rescue StandardError => error
          Diagnostics.exception("building_versions_loss_watch", error)
        end

        def lost_info(model)
          model_state = LossWatch.safe_state(model)
          return nil unless model_state && (active_id = model_state["active_id"])
          return nil if LossWatch.safe_index(model).any? { |entry| entry.id == active_id }

          loss = lost_record(model)
          return LossWatch.unknown_lost_info(active_id) unless loss

          children = loss.cause == "exploded" ? live_children(model, loss.snapshot) : []
          { "id" => active_id, "name" => loss.snapshot.name, "cause" => loss.cause,
            "can_undo" => loss.steps_since_loss.zero?,
            "can_rebuild" => loss.cause == "exploded" && !children.empty?,
            "loose_child_count" => children.length }
        end

        def lost_record(model)
          model_state = LossWatch.safe_state(model)
          return nil unless model_state && (active_id = model_state["active_id"])
          return nil unless @loss && @loss.id == active_id
          return nil if LossWatch.safe_index(model).any? { |entry| entry.id == active_id }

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
          @recovered_losses.clear
          @redo_losses.clear
          @loss = nil
          clear_active_cache!
        end

        private

        def record_discarded_state
          if @loss
            @recovered_losses << RecoveredLoss.new(:loss => @loss, :depth => 0)
            @loss = nil
          end
          clear_active_cache!
        end

        def handle_commit_state(model, model_state, entries)
          active_id = model_state["active_id"]
          if active_id && entries.none? { |entry| entry.id == active_id }
            clear_active_cache!
            if @loss && @loss.id == active_id
              @loss.steps_since_loss += 1 unless @session.joining_undo_step?
            else
              record_new_loss(active_id)
            end
          else
            settle_live_commit(active_id)
            snapshot_active_group(model, model_state, entries)
          end
        end

        def settle_live_commit(active_id)
          if @loss && @loss.id == active_id
            @recovered_losses << RecoveredLoss.new(:loss => @loss, :depth => 0)
            @loss = nil
          elsif @loss && @loss.id != active_id
            drop_switched_loss(@loss.id)
            @loss = nil
          elsif !@session.joining_undo_step?
            increment_recovery_depth
          end
        end

        def apply_history_transition(direction)
          @saw_explode = false
          clear_active_cache!
          model = @session.model
          model_state = LossWatch.safe_state(model)
          if model_state.nil? && @loss.nil? && @snapshots.empty? && @recovered_losses.empty?
            return track_edit_path
          end

          entries = LossWatch.safe_index(model)
          active_id = model_state&.fetch("active_id", nil)
          if active_id && entries.none? { |entry| entry.id == active_id }
            transition_to_missing(active_id, direction)
          else
            transition_to_live(model, model_state, entries, direction)
          end
          track_edit_path
        end

        def transition_to_missing(active_id, direction)
          if @loss && @loss.id == active_id
            @loss.steps_since_loss += direction == :undo ? -1 : 1
          elsif direction == :undo
            pop_recovered_loss(active_id)
          else
            @loss = @redo_losses.last&.id == active_id ? @redo_losses.pop : nil
          end
        end

        def transition_to_live(model, model_state, entries, direction)
          if direction == :undo
            @redo_losses << @loss if @loss
            @loss = nil
            decrement_recovery_depth
          else
            settle_redo_live(model_state)
          end
          snapshot_active_group(model, model_state, entries) if model_state
        end

        def settle_redo_live(model_state)
          active_id = model_state&.fetch("active_id", nil)
          if @loss && (model_state.nil? || @loss.id == active_id)
            @recovered_losses << RecoveredLoss.new(:loss => @loss, :depth => 0)
            @loss = nil
          elsif @loss
            drop_switched_loss(@loss.id)
            @loss = nil
          else
            increment_recovery_depth
          end
        end

        def pop_recovered_loss(active_id)
          top = @recovered_losses.last
          if top && top.depth.zero? && top.loss.id == active_id
            @recovered_losses.pop
            @loss = top.loss
            @snapshots[active_id] = @loss.snapshot
          else
            @loss = nil
          end
        end

        def drop_switched_loss(lost_id)
          @snapshots.delete(lost_id)
          @recovered_losses.reject! { |entry| entry.loss.id == lost_id }
        end

        def increment_recovery_depth
          @recovered_losses.last.depth += 1 if @recovered_losses.any?
        end

        def decrement_recovery_depth
          @recovered_losses.last.depth -= 1 if @recovered_losses.any? && @recovered_losses.last.depth.positive?
        end

        def record_new_loss(active_id)
          snapshot = @snapshots[active_id]
          return unless snapshot

          cause = loss_cause(active_id)
          @loss = LossRecord.new(:id => active_id, :snapshot => snapshot, :cause => cause,
                                 :steps_since_loss => 0, :revision => @session.revision)
          @session.changed(:building_versions, :loss_watch)
        end

        def loss_cause(active_id)
          return "exploded" if @saw_explode
          return "emptied" if [@open_version_id, @pending_close_version_id].include?(active_id)

          "deleted"
        end

        def active_missing_now?(model)
          model_state = LossWatch.safe_state(model)
          active_id = model_state&.fetch("active_id", nil)
          return false unless active_id
          return false if active_group_live_record(model, active_id)

          LossWatch.safe_index(model).none? { |entry| entry.id == active_id }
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

        def snapshot_active_group(model, model_state, entries = LossWatch.safe_index(model))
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
      end
    end
  end
end
