# frozen_string_literal: true

module PhComposer
  # The one registry of open Model sessions and the only code that keys anything by `model.object_id`.
  #
  # Every open Model keeps its session while it stays open, so switching between documents neither
  # ends a session nor invalidates its callers. A closed Model's session is dropped the next time the
  # registry is read, or by ActiveModelWatch within a quarter of a second. Reopening a file creates a
  # new Model, and so a new session identity.
  module Sessions
    # What the host observers publish for a session.
    # `container_added` carries the added Group or ComponentInstance and `instance_modified` the changed
    # ComponentInstance (ContainerWatch). `record_added` follows an addition that brought a record into a Group or
    # component a read may have passed by inside the commit before it.
    HOST_EVENTS = %i[
      session_created session_detached model_opened model_activated transaction_committed transaction_undone
      transaction_redone active_path_changed selection_changed camera_changed tags_changed pre_save post_save
      container_added record_added instance_modified rendering_options_changed section_plane_changed model_exploded
      scene_changed
    ].freeze

    class << self
      def install
        # The composition root opens the active Model's session again once it has restored the features
        # (extension.rb), as it does at load.
        PhComposer.on_reset("sessions") { reset }
        return if @installed

        @app_observer = HostObservers::AppObserver.new
        Sketchup.add_observer(@app_observer)
        if defined?(Sketchup::Pages) && Sketchup::Pages.respond_to?(:add_frame_change_observer)
          @frame_change_id = Sketchup::Pages.add_frame_change_observer(HostObservers::FrameChangeObserver.new)
        end
        @activated_model = Sketchup.active_model
        @installed = true
      end

      # The session of the Model already open, created once every subscriber is registered, so its
      # `session_created` reaches them: the composition root calls this after composing the features.
      def open_active
        self.for(Sketchup.active_model) if Sketchup.active_model
      end

      def for(model)
        return nil unless model

        existing = sessions[model.object_id]
        return existing if existing

        session = ModelSession.new(model)
        model_observer = HostObservers::ModelObserver.new
        selection_observer = HostObservers::SelectionObserver.new
        model.add_observer(model_observer)
        model.selection.add_observer(selection_observer) if model.selection.respond_to?(:add_observer)
        layers_observer = HostObservers::LayersObserver.new
        model.layers.add_observer(layers_observer) if model.layers.respond_to?(:add_observer)
        rendering_options = model.respond_to?(:rendering_options) ? model.rendering_options : nil
        rendering_observer = HostObservers::RenderingOptionsObserver.new(model)
        rendering_options&.add_observer(rendering_observer)
        view = model.respond_to?(:active_view) ? model.active_view : nil
        view_observer = HostObservers::ViewObserver.new
        view.add_observer(view_observer) if view.respond_to?(:add_observer)
        tools = model.respond_to?(:tools) ? model.tools : nil
        tools_observer = HostObservers::ToolsObserver.new(model)
        tools.add_observer(tools_observer) if tools.respond_to?(:add_observer)
        session.add_observers(ModelSession::Observers.new(:model => model_observer, :selection => selection_observer,
                                                          :layers => layers_observer, :view => view_observer,
                                                          :rendering => [rendering_options, rendering_observer],
                                                          :tools => [tools, tools_observer]))
        sessions[model.object_id] = session
        ActiveModelWatch.start
        session.host_event(:session_created)
        session
      end

      def opened(model)
        @activated_model = Sketchup.active_model
        self.for(model).host_event(:model_opened)
      end

      # SketchUp now shows `model`, or no Model when it is nil. A feature that fails on the event does not keep the
      # panel on the other Model.
      def activated(model)
        @activated_model = model
        session = self.for(model)
        session&.host_event(:model_activated)
      ensure
        notify_refresh(session)
      end

      # Whether SketchUp shows another Model than the last one reported. ActiveModelWatch asks four times a second.
      def unannounced_activation?
        !Sketchup.active_model.equal?(@activated_model)
      end

      # Reports the active Model when no callback announced it, or when the caller `missed` a switch that has since
      # been undone.
      def report_unannounced_activation(missed: false)
        activated(Sketchup.active_model) if missed || unannounced_activation?
      end

      # Whether any Model is open. SketchUp 2026 names none as active for a while after the active one closes, even
      # with others open (context/SKETCHUP_HOST_BEHAVIOR.md), so the sessions are asked then. SketchUp lists no open
      # Models: one open since before PH-Composer loaded and never shown since has no session and is not counted.
      def model_open?
        !Sketchup.active_model.nil? || open_sessions.any?
      end

      # The session an Undo or Redo callback belongs to. SketchUp reports the transactions of an operation on a
      # Model it is not showing to the shown Model's observers, with the shown Model as the argument
      # (context/SKETCHUP_HOST_BEHAVIOR.md); a callback that arrives while another session is inside its own
      # operation (a change request or an `operating` block) is that session's, so neither Model's revision is
      # misread. Any other Undo or Redo is the named Model's: native Undo and Redo act on the shown Model only.
      def for_transaction(model)
        operating_session(model) || self.for(model)
      end

      # Publishes a commit callback. One that arrives while a session is inside its own operation is that
      # session's. Any other commit may belong to any open Model, since an outside script's operation on a
      # Model SketchUp is not showing reaches the shown Model's observers (context/SKETCHUP_HOST_BEHAVIOR.md):
      # the named Model's session hears it as a host event, and every other open session counts it as an
      # outside commit, so a later invoke on an earlier read of any of them is stale (context/CONTRACTS.md,
      # "Revisions, transactions and host execution"). With one Model open, its session hears every commit.
      def transaction_committed(model)
        owner = operating_session(model)
        return owner.host_event(:transaction_committed) if owner

        named = self.for(model)
        open_sessions.each { |session| session.unattributed_commit unless session.equal?(named) }
        named.host_event(:transaction_committed)
      end

      # The open session with this id, or nil when it was never issued or its Model has closed.
      def find(id)
        all.find { |session| session.id == id }
      end

      # What the open Model's walks may pass by (Records::RecordFree), or nil for a Model with no session.
      def record_free(model)
        session = sessions[model.object_id]
        session && ContainerWatch.for(session).record_free
      end

      def session_for(model)
        model ? sessions[model.object_id] : nil
      end

      def excluded_tags_cache(model)
        session = sessions[model.object_id]
        session&.excluded_tags_cache
      end

      def invalidate_excluded_tags(model = nil)
        if model
          sessions[model.object_id]&.invalidate_excluded_tags
        else
          sessions.each_value(&:invalidate_excluded_tags)
        end
      end

      # A record changed in the collection with this key, or in one that could not be named (nil). Keys repeat
      # between Models, and a collection read again needlessly is still read right.
      def record_changed(collection_key)
        invalidate_excluded_tags
        sessions.each_value { |session| ContainerWatch.for(session).record_free.changed(collection_key) }
      end

      # Every open session, in the order the Models opened.
      def all
        drop_closed
        sessions.values
      end

      # Detaches the session of every Model that has closed.
      def drop_closed
        sessions.values.reject(&:valid?).each { |session| detach(session.model) }
      end

      # Every open session, read without pruning: detaching a closed one runs contributed subscribers, which a
      # host callback or a finished install must not set off. `drop_closed` detaches it soon after.
      def open_sessions
        sessions.values.select(&:valid?)
      end

      def current
        Sketchup.active_model ? self.for(Sketchup.active_model) : nil
      end

      def on_change(&block)
        register_subscriber(change_subscribers, block)
      end

      def on_refresh(&block)
        register_subscriber(refresh_subscribers, block)
      end

      def on_notice(&block)
        register_subscriber(notice_subscribers, block)
      end

      # A native route asking the panel to show the page an owner's operations are worked on, with an
      # intent for that page (ModelSession#open_in_panel).
      def on_panel_open(&block)
        register_subscriber(panel_open_subscribers, block)
      end

      # Subscribers run in subscription order, which is `install` order, and an error propagates to
      # the observer that published the event.
      def on_host_event(kind, &block)
        host_event!(kind)
        register_subscriber(host_event_subscribers[kind], block)
      end

      def notify_host_event(session, kind, *arguments)
        host_event!(kind)
        host_event_subscribers[kind].dup.each { |subscriber| subscriber.call(session, *arguments) }
      end

      def notify_change(session, source, detail)
        notify_subscribers(change_subscribers, session, source, detail)
      end

      def notify_refresh(session)
        notify_subscribers(refresh_subscribers, session)
      end

      def notify_notice(session, message, tone)
        notify_subscribers(notice_subscribers, session, message, tone)
      end

      def notify_panel_open(session, owner, intent)
        notify_subscribers(panel_open_subscribers, session, owner, intent)
      end

      def detach(model)
        return false unless model

        session = sessions.delete(model.object_id)
        return true unless session

        # A closed Model's view can raise TypeError when asked (context/SKETCHUP_HOST_BEHAVIOR.md); its observers
        # went with it. The session's own timers and deferred work stop either way.
        begin
          remove_observers(model, session.observers)
        rescue TypeError
          raise if !model.respond_to?(:valid?) || model.valid?
        ensure
          session.detach
        end
        notify_host_event(session, :session_detached)
        true
      end

      def reset
        ActiveModelWatch.stop
        sessions.values.dup.each { |session| detach(session.model) }
        Sketchup.remove_observer(@app_observer) if @app_observer
        if @frame_change_id && defined?(Sketchup::Pages) && Sketchup::Pages.respond_to?(:remove_frame_change_observer)
          Sketchup::Pages.remove_frame_change_observer(@frame_change_id)
        end
        @sessions = {}
        @app_observer = nil
        @frame_change_id = nil
        @installed = false
        install
      end

      private

      # The session inside its own operation: the named Model's first, else any other open one.
      def operating_session(model)
        own = sessions[model.object_id]
        return own if own&.valid? && own.operating?

        open_sessions.find(&:operating?)
      end

      def remove_observers(model, observers)
        model.remove_observer(observers.model) if observers.model && model.respond_to?(:remove_observer)
        selection = model.selection
        selection.remove_observer(observers.selection) if observers.selection && selection.respond_to?(:remove_observer)
        layers = model.respond_to?(:layers) ? model.layers : nil
        layers.remove_observer(observers.layers) if observers.layers && layers.respond_to?(:remove_observer)
        view = model.respond_to?(:active_view) ? model.active_view : nil
        view.remove_observer(observers.view) if observers.view && view.respond_to?(:remove_observer)
        rendering_options, rendering_observer = observers.rendering
        rendering_options&.remove_observer(rendering_observer)
        tools, tools_observer = observers.tools
        tools.remove_observer(tools_observer) if tools.respond_to?(:remove_observer)
      end

      def register_subscriber(subscribers, block)
        raise ArgumentError, "A session subscriber block is required." unless block

        subscribers << block
        -> { subscribers.delete(block) }
      end

      def notify_subscribers(subscribers, *arguments)
        subscribers.dup.each do |subscriber|
          subscriber.call(*arguments)
        rescue *CONTRIBUTED_ERRORS => error
          Diagnostics.exception("session_subscriber", error)
        end
      end

      def change_subscribers
        @change_subscribers ||= []
      end

      def refresh_subscribers
        @refresh_subscribers ||= []
      end

      def notice_subscribers
        @notice_subscribers ||= []
      end

      def panel_open_subscribers
        @panel_open_subscribers ||= []
      end

      def host_event!(kind)
        raise ArgumentError, "Unknown host event: #{kind.inspect}." unless HOST_EVENTS.include?(kind)
      end

      def host_event_subscribers
        @host_event_subscribers ||= Hash.new { |subscribers, kind| subscribers[kind] = [] }
      end

      def sessions
        @sessions ||= {}
      end
    end
  end

  Records::RecordFree.registry = Sessions
  ExcludedTags.registry = Sessions
end
