# frozen_string_literal: true

require "set"

module PhComposer
  # Validated results shared by the plain queries of one snapshot build. Dispatch and
  # HandlerRequest still admit each caller and detach the answer at their respective boundaries.
  class SnapshotReads
    Read = Struct.new(:dependencies, :reusable, :value)
    private_constant :Read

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
    end

    def active_scope(model)
      @active_scopes[model] ||= Scope.active(model)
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
        @pending.last&.dependencies&.merge(saved.dependencies)
        return saved.value
      end

      evaluate(key) { yield }
    end

    # An accidentally retained handler request cannot use this build's results after it returns.
    def close
      @values = nil
      @section_failures.clear
      @active_scopes.clear
      @checkpoint = nil
    end

    private

    def evaluate(key)
      current = Read.new(Set.new, !key.nil?)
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
        parent.reusable &&= complete && current.reusable
      end
    end
  end
end
