# frozen_string_literal: true

require "digest"
require "json"

# Opt-in development instrumentation of the installed extension. Load through the local host bridge.
# Only timings, code labels and byte counts reach the capture. Stop before reading or writing it.
module PhComposerInteractionProbe
  LIMIT = 12_000
  TICK_MS = 25
  PANEL_CALLBACK = "ph_composer_perf"
  PANEL_READY_CALLBACK = "ph_composer_perf_ready"
  PANEL_SCRIPT = File.join(__dir__, "interaction_probe.js")
  PAGE_SOURCE = File.binread(PANEL_SCRIPT).freeze
  SOURCE_SHA256 = {
    File.basename(__FILE__) => Digest::SHA256.file(__FILE__).hexdigest.freeze,
    File.basename(PANEL_SCRIPT) => Digest::SHA256.hexdigest(PAGE_SOURCE).freeze
  }.freeze
  MESSAGE_TYPES = { "panel.snapshot" => "full", "panel.delta" => "partial" }.freeze
  # These contextual operations can exceed a bounded API reply without reading a whole Model inventory.
  CONTEXTUAL_READS = %w[ph_composer.ducting.ducts.selection_all ph_composer.piping.pipes.selection_all
                        ph_composer.thermal_bridges.edges.selection_all ph_composer.windows.units.selection].freeze

  TARGETS = {
    PhComposer::HostObservers::SelectionObserver => { :selection_changed => "host.selection" },
    PhComposer::HostObservers::ModelObserver => {
      :onActivePathChanged => "host.edit_path", :onTransactionCommit => "host.commit",
      :onTransactionUndo => "host.undo", :onTransactionRedo => "host.redo"
    },
    PhComposer::HostObservers::LayersObserver => { :tags_changed => "host.tags" },
    PhComposer::HostObservers::ToolsObserver => { :onActiveToolChanged => "host.tool",
                                                  :onToolStateChanged => "host.tool_state" },
    PhComposer::Sessions.singleton_class => { :notify_refresh => "session.refresh" },
    PhComposer::ColourBy::Service => { :rebuild => "colour_by.rebuild", :rebuild_readouts => "colour_by.readouts" },
    PhComposer::ColourBy::Overlay => { :draw => "colour_by.draw" }
  }.freeze

  class Capture
    GroupedBuild = Struct.new(:id, :started, :read_ms, :publication_ms, :canceled, keyword_init: true)

    attr_reader :id, :last_tick_ms

    def initialize(id, tick_ms, expected)
      @id = id
      @tick_ms = tick_ms
      @expected = JSON.generate(expected).gsub("\u2028", "\\u2028").gsub("\u2029", "\\u2029")
      @started_ms = now
      @last_tick_ms = @started_ms
      @events = []
      @dropped = 0
      @messages = 0
      @builds = 0
      @grouped_builds = {}.compare_by_identity
      @param_ids = {}
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
    end

    def span(name, **details)
      started = now
      result = yield
      completed = true
      result
    ensure
      record(name, started, now - started, :failed => !completed, **details)
    end

    def tick
      current = now
      record("host.timer_gap", @last_tick_ms, current - @last_tick_ms)
      @last_tick_ms = current
    end

    def publication
      previous = @publication
      publication = @publication = {}
      started = now
      result = yield
      completed = true
      result
    ensure
      if publication[:build] || publication[:script]
        finished = now
        previous&.fetch(:nested, nil)&.push([started, finished])
        record("panel.snapshot", started, finished - started, :failed => !completed)
      end
      @publication = previous
    end

    def build
      previous = @build
      @builds += 1
      @build = @builds
      @publication[:build] = @build if @publication
      span("snapshot.build", :build => @build) { yield }
    ensure
      @build = previous
    end

    def grouped_publication(work)
      previous_publication, previous_work = @publication, @grouped_work
      @grouped_work = work
      publication = @publication = { :nested => [] }
      publication[:build] = @grouped_builds[work]&.id
      started = now
      result = yield
      complete = true
      result
    ensure
      grouped = @grouped_builds[work]
      if grouped
        finished = now
        sent = publication[:script]
        turn_end = grouped_turn(grouped, started, finished, publication.fetch(:nested))
        if sent
          record("snapshot.build", grouped.started, grouped.read_ms, :build => grouped.id,
                                                                     :wall_ms => finished - grouped.started)
          record("panel.snapshot", grouped.started, grouped.publication_ms, :build => grouped.id,
                                                                            :script_at_ms => sent,
                                                                            :failed => !complete)
          @grouped_builds.delete(work)
        elsif grouped.canceled
          record_grouped_end(work, "snapshot.discarded", turn_end)
        end
      end
      @publication, @grouped_work = previous_publication, previous_work
    end

    def grouped_builder?(builder)
      @grouped_work&.build.equal?(builder)
    end

    def end_grouped(work)
      grouped = @grouped_builds[work]
      return unless grouped

      if @grouped_work.equal?(work)
        # The final turn removes the pending build before it sends the script.
        grouped.canceled = true
      else
        record_grouped_end(work, "snapshot.discarded", now)
      end
    end

    def slice
      previous = @build
      started = now
      nested = @publication.fetch(:nested)
      first_nested = nested.length
      grouped = @grouped_builds[@grouped_work] ||= GroupedBuild.new(
        :id => (@builds += 1), :started => started, :read_ms => 0.0, :publication_ms => 0.0
      )
      @build = @publication[:build] = grouped.id
      result = yield
      complete = true
      result
    ensure
      elapsed = now - started - nested.drop(first_nested).sum { |before, after| after - before }
      grouped.read_ms += elapsed
      record("snapshot.slice", started, elapsed, :build => grouped.id, :failed => !complete)
      @build = previous
    end

    def section(section)
      started = now
      build = @build
      timing = read_timing(build)
      outcome = yield
    ensure
      record("snapshot.section", started, now - started, :build => build, :section => section.name,
                                                         :query => section.query, :outcome => section_status(outcome),
                                                         :timing => timing)
    end

    def measure_query(query, handler)
      return handler unless @build

      inventory = query.response&.fetch("bounded", true) == false && !CONTEXTUAL_READS.include?(query.name)
      lambda do |request|
        key = [query.name, request.params]
        params_id = @param_ids[key] ||= @param_ids.size + 1
        span("query.handler", :build => @build, :query => query.name, :params_id => params_id,
                              :inventory => inventory, :timing => read_timing(@build)) do
          handler.call(request)
        end
      end
    end

    def wire(script, type, payload)
      @messages += 1
      posted = now
      @publication[:script] = posted if @publication
      message = @messages
      sections = payload.fetch("sections", {}).transform_values { |outcome| section_status(outcome) }
      record("panel.script", posted, 0, :message => message, :bytes => script.bytesize,
                                        :type => type, :message_type => MESSAGE_TYPES.fetch(type),
                                        :build => @publication&.fetch(:build, nil), :sections => sections)
      # Keep the original expression so the page's clock starts after Chromium parses it.
      "{ const perf = window.PhComposerInteractionProbe; const mark = perf && perf.before();\n" \
        "let delivered = false; try { #{script}; delivered = true; } finally {\n" \
        "if (perf) perf.after(#{id}, #{message}, mark, delivered, #{@expected});\n} }"
    end

    def panel(raw)
      return unless raw.is_a?(String) && raw.bytesize <= 512

      values = JSON.parse(raw)
      return unless values.is_a?(Array) && values.length == 8

      run, message, stage, started, elapsed, visibility, disposition, matched = values
      return unless run == id && message.is_a?(Integer) && message.between?(1, @messages)
      return unless [started, elapsed].all? { |value| value.is_a?(Numeric) && value.finite? && value >= 0 }
      return unless %w[receive frame].include?(stage) && %w[visible hidden].include?(visibility)
      return unless %w[applied obsolete failed render_failed superseded].include?(disposition)
      return unless [true, false, nil].include?(matched)

      record("web.#{stage}", now, elapsed, :message => message, :page_start_ms => started, :visibility => visibility,
                                           :disposition => disposition, :matched => matched)
    rescue JSON::ParserError
      nil
    end

    def result
      stopped = now
      @grouped_builds.keys.each { |work| record_grouped_end(work, "snapshot.incomplete", stopped) }
      { :schema => 2, :capture => id, :clock => "host monotonic ms", :start_ms => @started_ms,
        :stop_ms => stopped, :tick_ms => @tick_ms, :dropped => @dropped, :events => @events.dup }
    end

    private

    def read_timing(build)
      build && @grouped_builds[@grouped_work]&.id == build ? "elapsed" : "active"
    end

    # A canceled handler can finish active work after a synchronous replacement returns.
    # Keep both active intervals with their original timestamps for the observation window.
    def grouped_turn(grouped, start, finish, nested)
      first = start
      last_active = start
      (nested + [[finish, finish]]).each do |pause_at, resume_at|
        if pause_at > first
          grouped.publication_ms += pause_at - first
          record("panel.snapshot.turn", first, pause_at - first, :build => grouped.id)
          last_active = pause_at
        end
        first = resume_at
      end
      last_active
    end

    def record_grouped_end(work, name, finished)
      grouped = @grouped_builds.delete(work)
      record(name, grouped.started, grouped.publication_ms, :build => grouped.id,
                                                            :wall_ms => finished - grouped.started)
    end

    def section_status(outcome)
      status = outcome["status"] if outcome.is_a?(Hash)
      %w[completed refused].include?(status) ? status : "failed"
    end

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

    def ready(...)
      dialog = @dialog
      PhComposerInteractionProbe.load_page(dialog)
      super
    end
  end

  module LegacyPublication
    private

    def publish_snapshot(...)
      capture = PhComposerInteractionProbe.capture
      capture ? capture.publication { super } : super
    end
  end

  module DialogPublication
    def publish(...)
      capture = PhComposerInteractionProbe.capture
      capture ? capture.publication { super } : super
    end
  end

  module GroupedPublication
    private

    def advance_background(work)
      capture = PhComposerInteractionProbe.capture
      capture ? capture.grouped_publication(work) { super } : super
    end

    def cancel_background
      work = @background
      super
    ensure
      PhComposerInteractionProbe.capture&.end_grouped(work) if work
    end
  end

  module SnapshotSlice
    def advance(...)
      capture = PhComposerInteractionProbe.capture
      capture&.grouped_builder?(self) ? capture.slice { super } : super
    end
  end

  module Wire
    def script(type, payload)
      capture = PhComposerInteractionProbe.capture
      return super unless capture && MESSAGE_TYPES.key?(type)

      script = capture.span("panel.encode") { super }
      capture.wire(script, type, payload)
    end
  end

  module SnapshotBuild
    def build(...)
      capture = PhComposerInteractionProbe.capture
      capture ? capture.build { super } : super
    end

    def section_outcome(_context, section)
      capture = PhComposerInteractionProbe.capture
      capture ? capture.section(section) { super } : super
    end
  end

  module QueryHandler
    def handler
      original = super
      capture = PhComposerInteractionProbe.capture
      capture ? capture.measure_query(self, original) : original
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
      if PhComposer::Panel.respond_to?(:publish_snapshot, true)
        PhComposer::Panel.singleton_class.prepend(LegacyPublication)
      else
        PhComposer::PanelPublications.prepend(DialogPublication)
      end
      if defined?(PhComposer::Snapshot::Build) &&
         PhComposer::PanelPublications.private_method_defined?(:advance_background)
        PhComposer::PanelPublications.prepend(GroupedPublication)
        PhComposer::Snapshot::Build.prepend(SnapshotSlice)
      end
      PhComposer::PanelMessages.singleton_class.prepend(Wire)
      PhComposer::Snapshot.singleton_class.prepend(SnapshotBuild)
      PhComposer::Declarations::Query.prepend(QueryHandler)
      @installed = true
    end

    def start(tick_ms: TICK_MS, expected: nil)
      raise ArgumentError, "Stop the active capture first." if @capture
      raise ArgumentError, "Use a timer interval of 10–250 ms." unless (10..250).cover?(tick_ms)

      install
      dialog = PhComposer::Panel.instance_variable_get(:@dialog)
      @next_id = @next_id.to_i + 1
      capture = Capture.new(@next_id, tick_ms, expected)
      @timer = UI.start_timer(tick_ms / 1000.0, true) { capture.tick if @capture.equal?(capture) }
      @capture = capture
      { :capture => capture.id, :now_ms => capture.now,
        :web_needs_reopen => dialog && !dialog.instance_variable_get(:@ph_composer_perf_attached) }
    end

    def source_identity
      dialog = PhComposer::Panel.instance_variable_get(:@dialog)
      { :sources => SOURCE_SHA256, :dialog_open => !dialog.nil?,
        :page_sha256 => dialog&.instance_variable_get(:@ph_composer_perf_page_sha256) }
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
      dialog.add_action_callback(PANEL_READY_CALLBACK) do |_context, sha256|
        next unless sha256.is_a?(String) && /\A[0-9a-f]{64}\z/.match?(sha256)

        dialog.instance_variable_set(:@ph_composer_perf_page_sha256, sha256)
      end
      dialog.instance_variable_set(:@ph_composer_perf_attached, true)
    end

    def load_page(dialog)
      return unless dialog

      sha256 = SOURCE_SHA256.fetch(File.basename(PANEL_SCRIPT))
      @page_script ||= "((phcProbeHash) => {\n#{PAGE_SOURCE}\n})(#{JSON.generate(sha256)});"
      dialog.execute_script(@page_script)
    end

    private

    def wrap(wrappers, target, method, label)
      wrappers.define_method(method) do |*args, **keywords, &block|
        capture = PhComposerInteractionProbe.capture
        return super(*args, **keywords, &block) unless capture

        details = case label
                  when "host.tool" then { :tool => args.fetch(2) }
                  when "host.tool_state" then { :tool => args.fetch(2), :state => args.fetch(3) }
                  else {}
                  end
        capture.span(label, **details) { super(*args, **keywords, &block) }
      end
      wrappers.send(:private, method) if target.private_method_defined?(method)
    end
  end
end
