# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Operations
    # One immutable-preview proposal combining record writes with feature-owned SketchUp steps. Steps
    # hold detached paths and values; they resolve live entities again when applied.
    class Proposal
      # @rbs!
      #   @scopes: Array[untyped]
      #   @captures: Hash[untyped, untyped]?
      #   @commit_checks: Array[Proc]

      attr_reader :record_changes #: Records::ChangeSet
      attr_reader :steps #: Array[untyped]
      attr_reader :findings #: Array[untyped]

      # @rbs () -> void
      def initialize
        @record_changes = Records::ChangeSet.new
        @steps = []
        @scopes = []
        @findings = []
        @captures = nil
        @commit_checks = []
      end

      # A check that must still pass when the proposal is applied, not only when it was staged: a
      # time-bound permission such as a library use check. Dispatch runs every one immediately before
      # the native transaction opens (`run_commit_checks!`); one that raises refuses the whole proposal.
      #
      # @rbs () { () -> void } -> Array[Proc]
      def add_commit_check(&check)
        @commit_checks << check
      end

      # @rbs () -> void
      def run_commit_checks!
        @commit_checks.each(&:call)
      end

      # @rbs (untyped step, scopes: untyped) -> untyped
      def add_step(step, scopes:)
        @steps << step
        Array(scopes).each { |scope| add_scope(scope) }
        step
      end

      # @rbs (untyped finding) -> Array[untyped]
      def add_finding(finding)
        @findings << DeepCopy.call(finding)
      end

      # @rbs (Sketchup::Model model) -> Hash[untyped, untyped]
      def capture(model)
        captures = {} #: Hash[untyped, untyped]
        @scopes.each { |scope| captures[scope] = scope.capture(model) }
        @captures = captures
      end

      # Stops at the first step that raises. A caller that restores the steps itself passes a block, which is
      # given each step just before it applies.
      #
      # @rbs (Sketchup::Model model, Records::Engine engine) ?{ (untyped step) -> void } -> untyped
      def apply(model, engine)
        slots = {} #: Hash[untyped, untyped]
        @steps.each do |step|
          yield step if block_given?
          step.apply(model, slots)
        end
        engine.apply(record_changes)
      end

      # @rbs (Sketchup::Model model, Records::Engine engine) -> bool
      def unchanged?(model, engine)
        captures = @captures
        return false unless captures

        engine.unchanged?(record_changes) && captures.all? { |scope, before| scope.unchanged?(model, before) }
      end

      # @rbs () -> String
      def digest
        value = {
          "record_changes" => record_changes.writes.map(&:descriptor),
          "steps" => steps.map(&:descriptor), "findings" => findings
        }
        CanonicalJson.digest(replace_temporary_ids(value, temporary_id_mapping))
      end

      # @rbs () -> Array[Hash[String, untyped]]
      def affected
        record_changes.affected + steps.flat_map(&:affected)
      end

      # @rbs () -> bool
      def empty?
        record_changes.empty? && steps.empty?
      end

      # @rbs () -> Exception?
      def refusal
        record_changes.refusal
      end

      # @rbs (Exception error) -> Exception
      def refuse(error)
        record_changes.refuse(error)
      end

      # Confines record writes while the block runs (Records::ChangeSet#guarded).
      #
      # @rbs (Array[String] kinds, String code) { () -> untyped } -> untyped
      def guarded(kinds, code, &block)
        record_changes.guarded(kinds, code, &block)
      end

      # @rbs (String kind, before: Hash[String, untyped]?, after: Hash[String, untyped]?) -> untyped
      def put(kind, before:, after:)
        record_changes.put(kind, :before => before, :after => after)
      end

      # @rbs (String kind, String id, after: Hash[String, untyped]?) -> Integer
      def restage(kind, id, after:)
        record_changes.restage(kind, id, :after => after)
      end

      # @rbs (String kind, before: Hash[String, untyped]) -> untyped
      def delete(kind, before:)
        record_changes.delete(kind, :before => before)
      end

      # @rbs (String kind, String id) -> Records::ChangeSet::Write?
      def find(kind, id)
        record_changes.find(kind, id)
      end

      # @rbs () -> Array[Records::ChangeSet::Write]
      def writes
        record_changes.writes
      end

      # @rbs (String kind, ?from: Integer) -> Array[Records::ChangeSet::Write]
      def writes_of(kind, from: 0)
        record_changes.writes_of(kind, :from => from)
      end

      # @rbs (String kind) -> Integer
      def restages_of(kind)
        record_changes.restages_of(kind)
      end

      private

      # One capture per path. Two entity scopes on it become one that covers what both steps change.
      #
      # @rbs (untyped scope) -> untyped
      def add_scope(scope)
        index = @scopes.index { |item| item.path == scope.path }
        return @scopes << scope unless index

        held = @scopes[index]
        @scopes[index] = held.merge(scope) if held.is_a?(EntityScope) && scope.is_a?(EntityScope)
      end

      # @rbs () -> Hash[String, String]
      def temporary_id_mapping
        ids = record_changes.writes.select { |write| write.before.nil? }.map(&:id)
        ids.concat(steps.flat_map { |step| step.respond_to?(:temporary_ids) ? step.temporary_ids : [] })
        mapping = {} #: Hash[String, String]
        ids.uniq.each_with_index { |id, index| mapping[id] = "$created:#{index + 1}" }
        mapping
      end

      # @rbs (untyped value, Hash[String, String] mapping) -> untyped
      def replace_temporary_ids(value, mapping)
        case value
        when Hash
          mapped = {} #: Hash[String, untyped]
          value.each { |key, item| mapped[key] = replace_temporary_ids(item, mapping) }
          mapped
        when Array
          value.map { |item| replace_temporary_ids(item, mapping) }
        when String
          mapping.fetch(value, value)
        else
          value
        end
      end
    end
  end
end
