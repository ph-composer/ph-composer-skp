# frozen_string_literal: true

require_relative "panel_command_results"
require_relative "panel_discard_clock"
require_relative "panel_section_changes"

module PhComposer
  # The current sections sent to one panel page. A context delta rebuilds the dirty sections.
  # An authoritative background refresh rereads the complete set and can shorten its delivery.
  class PanelPresentation
    attr_reader :session, :sequence, :header, :generations, :sections, :model_path, :outcomes, :revision,
                :section_record_kinds

    def self.merge_outcomes(base_outcomes, fresh_outcomes, revision)
      merged = {}
      base_outcomes.each do |name, outcome|
        next if fresh_outcomes.key?(name)

        merged[name] = if outcome["status"] == "completed" && outcome["revision"] != revision
                         outcome.merge("revision" => revision)
                       else
                         outcome
                       end
      end
      merged.merge(fresh_outcomes)
    end

    def initialize(session, sequence)
      @session = session&.id
      @sequence = sequence
      @sections = Registry.current.panel_sections
      @generations = session&.panel_generations&.for_publication
      @revision = session&.revision
      @refresh_generation = session&.refresh_generation
      @busy_reason = session&.busy_reason
      if session
        @model_path = session.model.path.to_s.dup.freeze
        @header = snapshot_header(session)
      end
    end

    def current?(session)
      current_model?(session) && session.refresh_generation == @refresh_generation &&
        session.panel_generations.for_publication == generations
    end

    def current_model?(session)
      session.revision == @revision && session.panel_generations.model_generation == generations.fetch(:model) &&
        session.panel_generations.record_kind_generations == generations.fetch(:record_kinds) &&
        session.busy_reason == @busy_reason && session.model.path.to_s == model_path &&
        snapshot_header(session) == header &&
        Registry.current.panel_sections == sections
    end

    def delta_base?(previous)
      compatible_base?(previous) && previous.generations.fetch(:model) == generations.fetch(:model) &&
        previous.generations.fetch(:record_kinds) == generations.fetch(:record_kinds)
    end

    def record_delta_base?(previous)
      compatible_base?(previous) && !previous.section_record_kinds.nil? &&
        previous.generations.fetch(:model) == generations.fetch(:model) &&
        previous.generations.fetch(:record_kinds) != generations.fetch(:record_kinds)
    end

    def changed_record_kinds(previous)
      before = previous.generations.fetch(:record_kinds)
      after = generations.fetch(:record_kinds)
      after.each_with_object(Set.new) do |(kind, count), changed|
        changed.add(kind) if before.fetch(kind, 0) != count
      end
    end

    def changed_sections(previous)
      sections.select { |section| dirty?(section, previous) }
    end

    def dirty_sections_for(previous)
      changed_kinds = changed_record_kinds(previous)
      changed_owners = changed_kinds.each_with_object(Set.new) do |kind, owners|
        owner = Registry.current.owner_of(kind)
        owners.add(owner) if owner
      end
      observed_map = previous.section_record_kinds
      sections.select do |section|
        next true if dirty?(section, previous)
        next true if !section.tracked_only && changed_owners.include?(section.owner)
        next true unless observed_map.key?(section.name)

        observed = observed_map.fetch(section.name)
        observed == :all || observed.intersect?(changed_kinds)
      end
    end

    def message(session, previous: nil)
      return ["panel.snapshot", PanelPresence.empty_snapshot.merge(order)] unless session

      delta = delta_base?(previous)
      record_delta = !delta && record_delta_base?(previous)
      changed = if delta
                  changed_sections(previous)
                elsif record_delta
                  dirty_sections_for(previous)
                else
                  sections
                end
      observed = {}
      snapshot = Snapshot.build(yield, :sections => changed, :record_kinds => observed)
      if record_delta
        merged_sections = PanelPresentation.merge_outcomes(previous.outcomes, snapshot.fetch("sections"),
                                                           snapshot.fetch("revision"))
        merged = snapshot.merge("sections" => merged_sections)
        return rebuilt_message(session, merged, :previous => previous,
                                                :section_record_kinds => previous.section_record_kinds.merge(observed))
      end
      return rebuilt_message(session, snapshot, :section_record_kinds => observed) unless delta

      payload = publication_payload(session, snapshot)
      @outcomes = previous.outcomes.merge(payload.fetch("sections"))
      @section_record_kinds = previous.section_record_kinds ? previous.section_record_kinds.merge(observed) : nil
      ["panel.delta", payload.merge("base_sequence" => previous.sequence)]
    end

    def rebuilt_message(session, snapshot, previous: nil, section_record_kinds: nil)
      @authoritative = true
      payload = publication_payload(session, snapshot)
      @outcomes = payload.fetch("sections")
      @section_record_kinds = section_record_kinds
      session.panel_generations.remember_definitions(generations.fetch(:model)) do
        ContainerWatch.for(session).definitions_by_instance
      end
      return ["panel.snapshot", payload.merge(header)] unless compatible_base?(previous) && !requires_replacement?

      changed, splices = PanelSectionChanges.between(sections, previous.outcomes, outcomes, payload.fetch("revision"))
      payload["sections"] = changed
      payload["authoritative"] = true
      payload["row_splices"] = splices unless splices.empty?
      ["panel.delta", payload.merge("base_sequence" => previous.sequence)]
    end

    def authoritative?
      @authoritative
    end

    def require_replacement
      @requires_replacement = true
    end

    def requires_replacement?
      @requires_replacement
    end

    private

    def compatible_base?(previous)
      previous && !previous.requires_replacement? && previous.session == session && previous.header == header &&
        previous.model_path == model_path && previous.sections == sections
    end

    def order
      { "presentation_sequence" => sequence }
    end

    def publication_payload(session, snapshot)
      require_replacement if snapshot.fetch("sections").values.any? { |outcome| outcome["code"] == "session.busy" }
      snapshot.merge(order).merge("edit_path" => edit_path(session.model))
    end

    def dirty?(section, previous)
      dependencies = section.dependencies
      return true if dependencies.nil? || dependencies == :always

      dependencies.any? do |dependency|
        previous.generations.fetch(dependency) != generations.fetch(dependency)
      end
    end

    def snapshot_header(session)
      aliases = Registry.current.snapshot_sections.values.filter_map do |section|
        [section.name, section.alias_of] if section.alias_of
      end
      info = { "product" => EXTENSION_NAME, "version" => VERSION, "build" => BuildIdentity.recorded,
               "file_name" => File.basename(session.model.path.to_s), "preferences" => Preferences.snapshot }
      info["section_aliases"] = aliases.to_h unless aliases.empty?
      info
    end

    # The names of the groups and components the user has opened for editing, outermost first.
    def edit_path(model)
      Array(model.active_path).map do |instance|
        name = instance.respond_to?(:name) ? instance.name.to_s : ""
        definition = instance.definition if name.empty? && instance.respond_to?(:definition)
        definition.respond_to?(:name) ? definition.name.to_s : name
      end
    end
  end

  # One dialog's publication order and background delivery. Reserve before building or sending,
  # since the host can deliver another callback while Ruby is still sending a message to this page.
  class PanelPublications
    # Hold the completed Model outcomes separately from any context reads that must be refreshed.
    class Background
      attr_reader :presentation, :session, :base, :build, :reading, :no_effect

      def initialize(presentation, session, base, no_effect:, in_one_turn:)
        @presentation = presentation
        @session = session
        @base = base
        @in_one_turn = in_one_turn
        @actions_committed = session.actions_committed
        @no_effect = no_effect && presentation.delta_base?(base) && base.authoritative? &&
                     base.section_record_kinds && base.current?(session)
      end

      def in_one_turn?
        @in_one_turn
      end

      def budget
        in_one_turn? ? Float::INFINITY : SECTION_BUDGET
      end

      # Whether a client's action changed the Model since this build was reserved. A repair that follows
      # a native edit is not one.
      def overtaken_by_action?
        session.actions_committed != @actions_committed
      end

      def start_read(context)
        if @snapshot
          @reading = PanelPresentation.new(session, presentation.sequence)
          sections = reading.changed_sections(presentation)
        elsif presentation.record_delta_base?(base) || no_effect
          @reading = presentation
          @carried_outcomes = base.outcomes
          @carried_record_kinds = base.section_record_kinds
          sections = presentation.dirty_sections_for(base)
        else
          @reading = presentation
          @carried_outcomes = nil
          @carried_record_kinds = nil
          sections = reading.sections
        end
        @build = Snapshot::Build.new(context, sections, session)
      end

      def result
        latest = build.result
        if @snapshot
          merged = PanelPresentation.merge_outcomes(@snapshot.fetch("sections"), latest.fetch("sections"),
                                                    latest.fetch("revision"))
          return latest.merge("sections" => merged)
        end
        return latest unless @carried_outcomes

        merged = PanelPresentation.merge_outcomes(@carried_outcomes, latest.fetch("sections"),
                                                  latest.fetch("revision"))
        latest.merge("sections" => merged)
      end

      def section_record_kinds
        base_kinds = @snapshot_record_kinds || @carried_record_kinds || {}
        base_kinds.merge(build.section_record_kinds)
      end

      def reread_context
        @snapshot ||= result
        @snapshot_record_kinds ||= section_record_kinds
        build.close
        @build = nil
        @in_one_turn = false
      end
    end
    private_constant :Background
    SECTION_BUDGET = 0.040

    attr_reader :load

    def initialize(current_dialog, deliver, context_for)
      @current_dialog = current_dialog
      @deliver = deliver
      @context_for = context_for
      @sequence = 0
      @restore = CoalescedTimer.new
      @detach = CoalescedTimer.new
      @background_timer = CoalescedTimer.new
      @command_results = PanelCommandResults.new
      @discard_clock = PanelDiscardClock.new
      reset_visibility
    end

    def session
      @presented&.session
    end

    # A focus callback can arrive while execute_script is delivering a Model replacement.
    def presence_session
      presentation = in_flight
      presentation ? presentation.session : session
    end

    def reply(type, payload)
      @deliver.call(type, payload)
    end

    def current_load?(load)
      @load.equal?(load) && @current_dialog.call
    end

    def current?(session, load)
      session.model.equal?(Sketchup.active_model) && current_load?(load) && session.valid?
    end

    # An admission refusal can still be waiting here even when the API took no mutation sequence.
    def queued_action_outcome(session, request_id)
      outcome = @command_results.action_outcome(session, request_id)
      outcome unless outcome&.fetch("status") == "pending"
    end

    def publish_after_command(session, type, payload)
      @command_results.hold(type, session, payload)
      work = @background
      if work&.session.equal?(session) && current_background?(work) &&
         (!work.no_effect || @command_results.unchanged_actions?(session))
        session.request_refresh unless type == "action.result"
        return
      end

      publish(session, :incremental => true, :background => true, :consume_refresh => true)
    end

    def publish(session, incremental: false, background: false, consume_refresh: false)
      return unless @current_dialog.call && Sessions.current.equal?(session)

      paused = @hidden || @restore.pending?
      if background && paused
        @deferred_at = @sequence
        return
      end
      work = @background
      return if background && incremental && !consume_refresh && work && work.session.equal?(session) &&
                current_background?(work)

      # An explicit snapshot can cover a paused refresh. Keep that work pending until a usable snapshot is sent.
      if paused || consume_refresh
        canceled = session&.refresh&.cancel
        @deferred_at = @sequence if paused && canceled
      end
      count_discard(work) if background && work
      cancel_background
      # A discarded build sent nothing, so the page still shows the publication before it. Once the page needs
      # a replacement, that publication is no base for a request that arrives while this one builds.
      @last_sent = nil unless incremental
      base = @presented if @presented&.sequence == @last_sent
      sequence = @sequence += 1
      presentation = PanelPresentation.new(session, sequence)
      if background && session && background_build?(session, presentation, base)
        @background = Background.new(presentation, session, base,
                                     :no_effect => @command_results.unchanged_actions?(session),
                                     :in_one_turn => @discard_clock.overdue? && session.busy_reason.nil?)
        # Another timer would let the next change in first, and that would discard this build too. Deferred
        # work needs that timer to settle, and until then every section refuses.
        return advance_background(@background) if @background.in_one_turn?

        return schedule_background(@background, :delay => session.panel_line_quiet_remaining)
      end

      @publishing = presentation
      type, payload = presentation.message(session, :previous => base) { @context_for.call(session) }
      deliver_presentation(presentation, session, type, payload)
    rescue StandardError => error
      cancel_background if presentation && @background&.presentation.equal?(presentation)
      defer_command_results(presentation, session)
      Diagnostics.exception("panel_snapshot", error)
    ensure
      finish_publication(presentation)
    end

    def resync
      # A quiet restore still needs to retry if this required reply fails or is busy.
      @resync_at = @sequence if @hidden || @restore.pending?
      publish(Sessions.current)
    end

    def visibility_changed(state)
      # Both visibility transitions have been verified on this host (context/SKETCHUP_HOST_BEHAVIOR.md).
      return unless Sketchup.platform == :platform_osx && Sketchup.version == "26.1.188"

      hidden = state == "hidden"
      return if hidden == @hidden

      @hidden = hidden
      @discard_clock.clear
      if hidden
        @restore.cancel
        @deferred_at = @sequence if cancel_background
      else
        @restore.schedule { catch_up }
      end
    end

    def reset_visibility
      cancel_background
      @load = Object.new
      @last_sent = nil
      @command_results.clear
      @hidden = false
      @discard_clock.clear
      @deferred_at = nil
      @resync_at = nil
      @restore.cancel
    end

    def retry_deferred
      presentation = in_flight
      return if @hidden || (presentation && presentation.session == Sessions.current&.id)

      @restore.schedule { catch_up } if @resync_at || deferred?
    end

    def open_route(session)
      return unless @current_dialog.call && Sessions.current.equal?(session)

      if usable_for?(session)
        deliver_route(session)
      elsif in_flight&.session != session.id
        session.request_refresh
      end
    end

    # Pruning cancels the closed session's refresh. Defer the presence check until pruning is over.
    def detached(detached_session)
      @command_results.forget(detached_session)
      return unless session == detached_session.id

      cancel_background if @background&.session.equal?(detached_session)
      @pending_detach = detached_session.id
      schedule_detach_check unless @publishing
    end

    def close
      cancel_background
      @command_results.clear
      @restore.cancel
      @detach.cancel
      @pending_detach = nil
    end

    private

    def in_flight
      @publishing || @background&.presentation
    end

    def background_build?(session, presentation, base)
      @command_results.action_waiting?(session) ||
        (@presented&.session == session.id && !presentation.delta_base?(base))
    end

    # Changes that keep coming discard every build before it completes. The wait counts while a command
    # result is held back or clients' actions make the changes. Native edits alone do not count: a
    # person drawing in a large Model would meet the long turn in the middle of a gesture.
    def count_discard(work)
      @discard_clock.discarded if work.overtaken_by_action? || @command_results.waiting?(work.session)
    end

    def schedule_background(work, delay: 0.0)
      @background_timer.schedule(:delay => delay) { advance_background(work) }
    end

    # Publish only after all sections still describe the same Model state, and keep the reserved
    # sequence even if this work is discarded.
    def advance_background(work)
      return unless @background.equal?(work)
      return restart_background(work) unless current_background?(work)

      quiet = work.session.panel_line_quiet_remaining
      return schedule_background(work, :delay => quiet) if quiet.positive?

      # One long turn for each wait: if this build is discarded as well, the wait starts again.
      @discard_clock.clear if work.in_one_turn?
      return restart_background(work) unless work.build || start_background_read(work)

      complete = work.build.advance(:budget => work.budget)
      return unless @background.equal?(work)
      return schedule_background(work) unless complete
      return restart_background(work) unless current_background?(work)

      finish_background_read(work)
    rescue StandardError => error
      cancel_background if @background.equal?(work)
      defer_command_results(work.presentation, work.session)
      Diagnostics.exception("panel_snapshot", error)
    end

    def start_background_read(work)
      context = @context_for.call(work.session)
      return unless current_background?(work)

      work.start_read(context)
    end

    # Preserve the Model reads across context changes. Any section with a dirty dependency,
    # or without a complete dependency declaration, must still describe the final presentation.
    def finish_background_read(work)
      session = work.session
      presentation = work.reading
      return reread_background_context(work) unless presentation.current?(session)

      type, payload = presentation.rebuilt_message(session, work.result,
                                                   :previous => work.base,
                                                   :section_record_kinds => work.section_record_kinds)
      return restart_background(work) unless current_background?(work)
      return reread_background_context(work) unless presentation.current?(session)

      session.refresh.cancel
      cancel_background
      @publishing = presentation
      deliver_presentation(presentation, session, type, payload)
    ensure
      finish_publication(presentation)
    end

    def reread_background_context(work)
      work.reread_context
      schedule_background(work)
    end

    def current_background?(work)
      @background.equal?(work) && !@hidden && work.session.valid? &&
        owns?(work.presentation.sequence, work.session) && work.presentation.current_model?(work.session)
    end

    def restart_background(work)
      return unless @background.equal?(work)

      count_discard(work)
      cancel_background
      current = Sessions.current
      return if current && (!current.valid? || current.refresh.pending?)

      publish(current, :incremental => true, :background => true)
    end

    def cancel_background
      return false unless @background

      @background_timer.cancel
      work, @background = @background, nil
      work.build&.close
      true
    end

    def deliver_presentation(presentation, session, type, payload)
      sequence = presentation.sequence
      return unless owns?(sequence, session)

      # Set before sending: a delivery that raises may still have reached the page.
      @last_sent = sequence
      reply(type, payload)
      return unless owns?(sequence, session)

      @deferred_at = sequence if presentation.requires_replacement? && deferred?
      @discard_clock.clear unless @presented&.session == presentation.session
      @presented = presentation
      @command_results.keep_only(session)
      if presentation.requires_replacement?
        defer_command_results(presentation, session)
        return
      end

      @discard_clock.clear
      PanelOutbox.forget_other_route(session&.id)
      # An explicit full reply can satisfy the resync before the restore timer runs.
      @resync_at = nil if type == "panel.snapshot" && @resync_at && @resync_at < sequence
      flush_command_results(presentation, session) if session
      if session && PanelOutbox.waiting?
        flush_notices(session)
        deliver_route(session)
      end
    end

    def flush_command_results(presentation, session)
      @command_results.each_undelivered do |type, payload|
        break unless presentation.current?(session) && @presented.equal?(presentation) && usable_for?(session)
        next if type == "action.result" && !presentation.authoritative?

        @command_results.deliver(type, payload) do
          reply(type, payload.merge("presentation_sequence" => presentation.sequence))
        end
      end
      if defer_command_results(presentation, session) && !@hidden && !session.refresh.pending?
        @restore.schedule { catch_up }
      end
    rescue StandardError => error
      defer_command_results(@presented, session)
      Diagnostics.exception("panel_result", error)
    end

    # Keep a failed reply or an update displaced during script delivery eligible for focus/restore recovery.
    def defer_command_results(presentation, session)
      return unless presentation && owns?(presentation.sequence, session)
      return unless @command_results.waiting?(session)

      @deferred_at = presentation.sequence
    end

    def finish_publication(presentation)
      return unless presentation && @publishing.equal?(presentation)

      @publishing = nil
      schedule_detach_check if @pending_detach
    end

    def schedule_detach_check
      @detach.schedule do
        next if @publishing

        detached, @pending_detach = @pending_detach, nil
        next unless @current_dialog.call && detached == session

        publish(Sessions.current, :background => true)
      end
    end

    def usable_for?(session)
      @current_dialog.call && Sessions.current.equal?(session) && @presented&.session == session.id &&
        @presented.sequence == @sequence && !@presented.requires_replacement? && !deferred? &&
        (!in_flight || in_flight.equal?(@presented))
    end

    def flush_notices(session)
      previous, @delivering_notices = @delivering_notices, session
      while usable_for?(session) && (item = PanelOutbox.take_notice(session.id))
        reply("panel.notice", item)
      end
    ensure
      @delivering_notices = previous
    end

    def deliver_route(session)
      return if @delivering_notices.equal?(session) || !usable_for?(session)

      item = PanelOutbox.take_route(session.id)
      reply("panel.navigate", item) if item
    end

    def catch_up
      return unless @current_dialog.call

      current = Sessions.current
      return unless @resync_at || deferred? || current&.refresh&.pending? || current&.id != session

      @deferred_at = @sequence
      publish(current, :incremental => @resync_at.nil?, :background => true, :consume_refresh => true)
    end

    def deferred?
      # Work deferred during a build or delivery is newer than that publication. An explicit reply can
      # otherwise cover the deferred work before restoration.
      @deferred_at && @deferred_at >= (@presented&.sequence || 0)
    end

    def owns?(sequence, session)
      Sessions.current.equal?(session) && @current_dialog.call && @sequence == sequence
    end
  end
end
