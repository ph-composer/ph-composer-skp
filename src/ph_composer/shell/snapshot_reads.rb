# frozen_string_literal: true

require "set"

module PhComposer
  # Validated results shared by the plain queries of one snapshot build. Dispatch and
  # HandlerRequest still admit each caller and detach the answer at their respective boundaries.
  class SnapshotReads
    Read = Struct.new(:dependencies, :reusable, :value, :record_kinds, :untracked)
    private_constant :Read

    # Wraps a Records::Engine during snapshot reads to record which record kinds each query touches.
    # Broad or unknown engine operations mark the current read untracked so it falls back to :all.
    class TrackedEngine
      KIND_READS = %i[find kind named find_part ids raw_read view].freeze
      UNTRACKED_METHODS = %i[projected incoming_references reference_counts version_incoming_references].freeze

      def initialize(engine, reads)
        @engine = engine
        @reads = reads
      end

      def scope
        @engine.scope
      end

      def model
        @engine.model
      end

      def identity
        @engine.identity
      end

      KIND_READS.each do |method_name|
        define_method(method_name) do |kind_id, *args, **kwargs, &block|
          @reads.record_kind_read(kind_id)
          @engine.public_send(method_name, kind_id, *args, **kwargs, &block)
        end
      end

      def resolve_reference(kind_id, id, reference_plan: nil, change_set: nil)
        if reference_plan
          @reads.mark_untracked
        else
          @reads.record_kind_read(kind_id)
        end
        @engine.resolve_reference(kind_id, id, :reference_plan => reference_plan, :change_set => change_set)
      end

      UNTRACKED_METHODS.each do |method_name|
        define_method(method_name) do |*args, **kwargs, &block|
          @reads.mark_untracked
          @engine.public_send(method_name, *args, **kwargs, &block)
        end
      end

      def respond_to_missing?(method_name, include_private = false)
        @engine.respond_to?(method_name, include_private) || super
      end

      def method_missing(method_name, *args, **kwargs, &block)
        @reads.mark_untracked
        @engine.public_send(method_name, *args, **kwargs, &block)
      end
    end

    attr_reader :model_generation

    # Shares read results within one non-panel pass without touching panel-snapshot caches.
    def self.shared
      reads = new(nil)
      yield reads
    ensure
      reads&.close
    end

    def initialize(model_generation, &checkpoint)
      @model_generation = model_generation
      @checkpoint = checkpoint
      @values = {}
      @section_failures = {}
      @pending = []
      @active_scopes = {}.compare_by_identity
      @walks = {} unless checkpoint
      @observed_kinds = nil
      @observed_untracked = false
    end

    def observe_section
      @observed_kinds = Set.new
      @observed_untracked = false
      value = yield
      [value, @observed_untracked ? :all : @observed_kinds.dup.freeze]
    ensure
      @observed_kinds = nil
      @observed_untracked = false
    end

    def record_kind_read(kind_id)
      return mark_untracked unless kind_id.is_a?(String) && !kind_id.empty?

      if (current = @pending.last)
        current.record_kinds.add(kind_id) unless current.untracked
      elsif @observed_kinds && !@observed_untracked
        @observed_kinds.add(kind_id)
      end
    end

    def mark_untracked
      if (current = @pending.last)
        current.untracked = true
      elsif @observed_kinds
        @observed_untracked = true
      end
    end

    def active_scope(model)
      @active_scopes[model] ||= Scope.active(model)
    end

    # What the block found walking the live Model, kept for the rest of the pass (HandlerRequest#shared_walk).
    # It can hold live entities, so it is handed out as it is, and a build with a checkpoint, which the user can
    # edit between, keeps none. A walk that raises is not kept. The block is given whether its value will be kept.
    def walk(key)
      return yield(false) unless @walks

      @walks.fetch(key) { @walks[key] = yield(true) }
    end

    # Call between units of read work, after any native collection iteration has returned.
    def checkpoint
      @checkpoint&.call(@pending.length <= 1)
    end

    def key(name, params, scope: nil)
      [name, scope&.cache_key, CanonicalJson.generate(params)]
    rescue JSON::GeneratorError, JSON::NestingError, Encoding::CompatibilityError
      # Keep the normal read path if the params cannot be serialized for sharing.
      nil
    end

    def section_failure(key)
      @section_failures[key]
    end

    def remember_section_failure(key, outcome)
      @section_failures[key] = DeepCopy.call(outcome) if @values
    end

    # Record attempts before the cycle and params checks. Even an attempted read whose error was
    # rescued can change a result under a different ancestry.
    def dependency(name, recursive)
      current = @pending.last
      return unless current

      current.dependencies.add(name)
      current.reusable = false if recursive
    end

    # Reuse would skip request-local memo access or dependency checks from a derived proposal or
    # projection. A successful read that does either cannot answer for another request.
    def exclude_current
      current = @pending.last
      current.reusable = false if current
    end

    def read(stack, key)
      # A dependency can be called from a native iterator higher in the stack. Only the
      # top-level admission can yield here, although any admission checks for cancellation.
      @checkpoint&.call(@pending.empty?)
      return yield unless @values

      saved = @values[key]
      if saved && stack.none? { |name| saved.dependencies.include?(name) }
        if (current = @pending.last)
          current.dependencies.merge(saved.dependencies)
          propagate_record_kinds(current, saved.record_kinds, saved.untracked)
        else
          merge_into_observed(saved.record_kinds, saved.untracked)
        end
        return saved.value
      end

      evaluate(key) { yield }
    end

    # An accidentally retained handler request cannot use this build's results after it returns.
    def close
      @values = nil
      @walks = nil
      @section_failures.clear
      @active_scopes.clear
      @checkpoint = nil
    end

    private

    def propagate_record_kinds(target, kinds, untracked)
      target.untracked ||= untracked
      target.record_kinds.merge(kinds) unless target.untracked
    end

    def merge_into_observed(kinds, untracked)
      return unless @observed_kinds

      @observed_untracked ||= untracked
      @observed_kinds.merge(kinds) unless @observed_untracked
    end

    def evaluate(key)
      current = Read.new(Set.new, !key.nil?, nil, Set.new, false)
      @pending << current
      complete = false
      value = yield
      if current.reusable && @values
        checkpoint
        current.value = DeepCopy.call(value)
        @values[key] = current
      end
      complete = true
      value
    ensure
      @pending.pop
      parent = @pending.last
      if parent
        parent.dependencies.merge(current.dependencies)
        propagate_record_kinds(parent, current.record_kinds, current.untracked)
        parent.reusable &&= complete && current.reusable
      else
        merge_into_observed(current.record_kinds, current.untracked)
      end
    end
  end
end
