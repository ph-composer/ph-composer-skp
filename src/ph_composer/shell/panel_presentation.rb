# frozen_string_literal: true

module PhComposer
  # The generation of every section sent to one panel page. A delta rebuilds every dirty section,
  # so the unchanged sections were already represented at their current generations.
  class PanelPresentation
    attr_reader :session, :sequence, :header, :generations, :sections

    def initialize(session, sequence)
      @session = session&.id
      @sequence = sequence
      @sections = Registry.current.snapshot_sections.values
      @generations = session&.panel_generations&.for_publication
      @header = snapshot_header(session) if session
    end

    def message(session, previous: nil)
      return ["panel.snapshot", PanelPresence.empty_snapshot.merge(order)] unless session

      delta = delta_base?(previous)
      changed = delta ? sections.select { |section| dirty?(section, previous) } : sections
      payload = Snapshot.build(yield, :sections => changed).merge(order).merge("edit_path" => edit_path(session.model))
      require_replacement if payload.fetch("sections").values.any? { |outcome| outcome["code"] == "session.busy" }
      return ["panel.delta", payload.merge("base_sequence" => previous.sequence)] if delta

      session.panel_generations.remember_definitions { ContainerWatch.for(session).definitions_by_instance }
      ["panel.snapshot", payload.merge(header)]
    end

    def require_replacement
      @requires_replacement = true
    end

    def requires_replacement?
      @requires_replacement
    end

    private

    def order
      { "presentation_sequence" => sequence }
    end

    def delta_base?(previous)
      previous && !previous.requires_replacement? && previous.session == session && previous.header == header &&
        previous.sections == sections &&
        previous.generations.fetch(:model) == generations.fetch(:model)
    end

    def dirty?(section, previous)
      dependencies = section.dependencies
      return true if dependencies.nil? || dependencies == :always

      dependencies.any? do |dependency|
        previous.generations.fetch(dependency) != generations.fetch(dependency)
      end
    end

    def snapshot_header(session)
      { "product" => EXTENSION_NAME, "version" => VERSION, "file_name" => File.basename(session.model.path.to_s),
        "preferences" => Preferences.snapshot }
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
    def initialize(current_dialog, deliver, context_for)
      @current_dialog = current_dialog
      @deliver = deliver
      @context_for = context_for
      @sequence = 0
      @restore = CoalescedTimer.new
      @detach = CoalescedTimer.new
      reset_visibility
    end

    def session
      @presented&.session
    end

    # A focus callback can arrive while execute_script is delivering a Model replacement.
    def presence_session
      @publishing ? @publishing.session : session
    end

    def reply(type, payload)
      @deliver.call(type, payload)
    end

    def publish(session, incremental: false, background: false, consume_refresh: false)
      return unless @current_dialog.call && Sessions.current.equal?(session)

      paused = @hidden || @restore.pending?
      if background && paused
        @deferred_at = @sequence
        return
      end

      # An explicit snapshot can cover a paused refresh. Keep that work pending until a usable snapshot is sent.
      if paused || consume_refresh
        canceled = session&.refresh&.cancel
        @deferred_at = @sequence if paused && canceled
      end
      base = @presented if incremental && @presented&.sequence == @sequence
      sequence = @sequence += 1
      presentation = PanelPresentation.new(session, sequence)
      @publishing = presentation
      type, payload = presentation.message(session, :previous => base) { @context_for.call(session) }
      return unless owns?(sequence, session)

      reply(type, payload)
      return unless owns?(sequence, session)

      @deferred_at = sequence if presentation.requires_replacement? && deferred?
      @presented = presentation
      return if presentation.requires_replacement?

      # An explicit full reply can satisfy the resync before the restore timer runs.
      @resync_at = nil if type == "panel.snapshot" && @resync_at && @resync_at < sequence
      PanelOutbox.take(session.id).each { |outbound_type, item| reply(outbound_type, item) } if session
    rescue StandardError => error
      Diagnostics.exception("panel_snapshot", error)
    ensure
      @publishing = nil if presentation && @publishing.equal?(presentation)
    end

    def visibility_changed(state, needs_resync: false)
      # Both visibility transitions have been verified on this host (context/SKETCHUP_HOST_BEHAVIOR.md).
      return unless Sketchup.platform == :platform_osx && Sketchup.version == "26.1.188"

      hidden = state == "hidden"
      return if hidden == @hidden

      @hidden = hidden
      if hidden
        @restore.cancel
      else
        @resync_at = @sequence if needs_resync
        @restore.schedule { catch_up }
      end
    end

    def reset_visibility
      @hidden = false
      @deferred_at = nil
      @resync_at = nil
      @restore.cancel
    end

    def retry_deferred
      return if @hidden || (@publishing && @publishing.session == Sessions.current&.id)

      @restore.schedule { catch_up } if @resync_at || deferred?
    end

    # Pruning cancels the closed session's refresh. Defer the presence check until pruning is over.
    def detached(detached_session)
      return unless session == detached_session.id

      @detach.schedule do
        shown = session
        next unless @current_dialog.call && shown && Sessions.find(shown).nil?

        publish(Sessions.current, :incremental => false, :background => true)
      end
    end

    def close
      @restore.cancel
      @detach.cancel
    end

    private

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
