# frozen_string_literal: true

require "json"

# Opt-in development instrumentation of the installed extension. Load through the local host bridge.
# Only timings, code labels and byte counts reach the capture. Stop before reading or writing it.
module PhComposerInteractionProbe
  LIMIT = 12_000
  TICK_MS = 25
  PANEL_CALLBACK = "ph_composer_perf"
  PANEL_SCRIPT = File.join(__dir__, "interaction_probe.js")

  TARGETS = {
    PhComposer::HostObservers::SelectionObserver => { :selection_changed => "host.selection" },
    PhComposer::HostObservers::ModelObserver => {
      :onActivePathChanged => "host.edit_path", :onTransactionCommit => "host.commit"
    },
    PhComposer::HostObservers::LayersObserver => { :tags_changed => "host.tags" },
    PhComposer::Sessions.singleton_class => { :notify_refresh => "session.refresh" },
    PhComposer::Panel.singleton_class => { :publish_snapshot => "panel.snapshot" },
    PhComposer::Snapshot.singleton_class => {
      :build => "snapshot.build", :section_outcome => ->(args) { "query.#{args.fetch(1).name}" }
    },
    PhComposer::ColourBy::Service => { :rebuild => "colour_by.rebuild", :rebuild_readouts => "colour_by.readouts" },
    PhComposer::ColourBy::Overlay => { :draw => "colour_by.draw" }
  }.freeze

  class Capture
    attr_reader :id

    def initialize(id, tick_ms)
      @id = id
      @tick_ms = tick_ms
      @started_ms = now
      @last_tick_ms = @started_ms
      @events = []
      @dropped = 0
      @messages = 0
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
    end

    def span(name)
      started = now
      result = yield
      completed = true
      result
    ensure
      record(name, started, now - started, :failed => !completed)
    end

    def tick
      current = now
      record("host.timer_gap", @last_tick_ms, current - @last_tick_ms)
      @last_tick_ms = current
    end

    def wire(script)
      @messages += 1
      message = @messages
      record("panel.script", now, 0, :message => message, :bytes => script.bytesize)
      # Keep the original expression at script scope so parsing happens before the page's clock starts.
      "if (window.PhComposerInteractionProbe) PhComposerInteractionProbe.before(#{id}, #{message});\n" \
        "try { #{script}; } finally {\n" \
        "if (window.PhComposerInteractionProbe) PhComposerInteractionProbe.after(#{id}, #{message});\n}"
    end

    def panel(raw)
      return unless raw.is_a?(String) && raw.bytesize <= 512

      values = JSON.parse(raw)
      return unless values.is_a?(Array) && values.length == 6

      run, message, stage, started, elapsed, visibility = values
      return unless run == id && message.is_a?(Integer) && message.between?(1, @messages)
      return unless [started, elapsed].all? { |value| value.is_a?(Numeric) && value.finite? && value >= 0 }
      return unless %w[receive frame].include?(stage) && %w[visible hidden].include?(visibility)

      record("web.#{stage}", now, elapsed, :message => message, :page_start_ms => started, :visibility => visibility)
    rescue JSON::ParserError
      nil
    end

    def result
      { :schema => 1, :capture => id, :clock => "host monotonic ms", :start_ms => @started_ms,
        :stop_ms => now, :tick_ms => @tick_ms, :dropped => @dropped, :events => @events }
    end

    private

    def record(name, started, elapsed, **details)
      if @events.size < LIMIT
        @events << { :name => name, :at_ms => started, :ms => elapsed }.merge(details)
      else
        @dropped += 1
      end
    end
  end

  module PanelAttachment
    private

    def build_dialog
      super.tap { |dialog| PhComposerInteractionProbe.attach_page(dialog) }
    end

    def ready
      dialog = @dialog
      PhComposerInteractionProbe.load_page(dialog)
      super
    end
  end

  module Wire
    def script(type, payload)
      capture = PhComposerInteractionProbe.capture
      return super unless capture && type == "panel.snapshot"

      script = capture.span("panel.encode") { super }
      capture.wire(script)
    end
  end

  class << self
    attr_reader :capture

    def install
      return if @installed

      TARGETS.each do |target, methods|
        methods.each_key { |method| target.instance_method(method) }
      end
      TARGETS.each do |target, methods|
        wrappers = Module.new
        methods.each { |method, label| wrap(wrappers, target, method, label) }
        target.prepend(wrappers)
      end
      PhComposer::Panel.singleton_class.prepend(PanelAttachment)
      PhComposer::PanelMessages.singleton_class.prepend(Wire)
      @installed = true
    end

    def start(tick_ms: TICK_MS)
      raise ArgumentError, "Stop the active capture first." if @capture
      raise ArgumentError, "Use a timer interval of 10–250 ms." unless (10..250).cover?(tick_ms)

      install
      dialog = PhComposer::Panel.instance_variable_get(:@dialog)
      @next_id = @next_id.to_i + 1
      capture = Capture.new(@next_id, tick_ms)
      @timer = UI.start_timer(tick_ms / 1000.0, true) { capture.tick if @capture.equal?(capture) }
      @capture = capture
      { :capture => capture.id, :now_ms => capture.now,
        :web_needs_reopen => dialog && !dialog.instance_variable_get(:@ph_composer_perf_attached) }
    end

    def stop
      return unless @capture

      capture, @capture = @capture, nil
      UI.stop_timer(@timer)
      @timer = nil
      capture.result
    end

    def attach_page(dialog)
      return unless dialog && !dialog.instance_variable_get(:@ph_composer_perf_attached)

      dialog.add_action_callback(PANEL_CALLBACK) { |_context, raw| @capture&.panel(raw) }
      dialog.instance_variable_set(:@ph_composer_perf_attached, true)
    end

    def load_page(dialog)
      return unless dialog

      @page_script ||= File.read(PANEL_SCRIPT)
      dialog.execute_script(@page_script)
    end

    private

    def wrap(wrappers, target, method, label)
      wrappers.define_method(method) do |*args, **keywords, &block|
        capture = PhComposerInteractionProbe.capture
        return super(*args, **keywords, &block) unless capture

        name = label.respond_to?(:call) ? label.call(args) : label
        capture.span(name) { super(*args, **keywords, &block) }
      end
      wrappers.send(:private, method) if target.private_method_defined?(method)
    end
  end
end
