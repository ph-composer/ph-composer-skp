# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Records
    # The complete set of record writes one operation proposes. Handlers build it without writing;
    # the dispatcher validates it whole, then the engine applies it inside one native operation.
    # Each write keeps the record as it was, so an abort can be verified against it. A proposal that
    # raises marks the set refused, and the dispatcher never applies a refused set.
    class ChangeSet
      Write = Data.define(
        :kind, #: String
        :id, #: String
        :before, #: Hash[String, untyped]?
        :after #: Hash[String, untyped]?
      )

      class Write
        # The write as a proposal's descriptor and a contribution snapshot both record it.
        #
        # @rbs () -> Hash[String, untyped]
        def descriptor
          { "kind" => kind, "id" => id, "before" => before, "after" => after }
        end

        # @rbs () -> String
        def change
          return "created" if before.nil?
          return "deleted" if after.nil?

          "updated"
        end
      end

      # @rbs @writes: Array[Write]
      # @rbs @positions: Hash[[String, String], Integer]
      # @rbs @kinds: Hash[String, Array[Integer]]
      # @rbs @restages: Hash[String, Integer]
      # @rbs @guards: Array[[Array[String], String]]?
      # @rbs @refusal: StandardError?

      attr_reader :refusal #: StandardError?

      # @rbs () -> void
      def initialize
        @writes = []
        # Each staged write's position in @writes, by [kind, id], so `find` is a lookup however many are staged.
        @positions = {}
        @kinds = Hash.new do |positions, kind|
          empty = [] #: Array[Integer]
          positions[kind] = empty
        end
        @restages = Hash.new(0)
        @refusal = nil
        @guards = nil
      end

      # The staged writes, in order, as a frozen list of frozen writes: the only way to add or change
      # one is `put`, `restage` and `delete`, which the write guard sees.
      #
      # @rbs () -> Array[Write]
      def writes
        @writes.dup.freeze
      end

      # Marks the set as refused. The engine calls this when a proposal raises, so a handler that
      # rescues the refusal cannot commit what was staged before it.
      #
      # @rbs (StandardError error) -> StandardError
      def refuse(error)
        @refusal ||= error
      end

      # While the block runs, every write must be to one of `kinds`; any other refuses the whole set
      # with `code`. The foundation confines a contributor that shares another's proposal this way
      # (a proposal participant, a library callback), whether it writes through an engine or calls
      # `put` itself. Guards nest; the innermost decides, so a contributor may delegate to a narrower
      # or different owner for the length of that owner's call.
      #
      # @rbs (Array[String] kinds, String code) { () -> untyped } -> untyped
      def guarded(kinds, code)
        guards = @guards
        unless guards
          guards = [] #: Array[[Array[String], String]]
          @guards = guards
        end
        guards.push([kinds, code])
        yield
      ensure
        @guards&.pop
      end

      # Records the write unless it would change nothing, so a no-change edit opens no operation.
      #
      # @rbs (String kind, before: Hash[String, untyped]?, after: Hash[String, untyped]?) -> untyped
      def put(kind, before:, after:)
        raise ArgumentError, "a record change needs a before or after value" if before.nil? && after.nil?

        guard!(kind)

        source = after || before || raise(ArgumentError, "a record change needs a before or after value")
        id = source.fetch("id").to_s
        raise ArgumentError, "#{kind} #{id} is already in this change set." if find(kind, id)
        return if before == after

        # The admitted write keeps its own frozen values, so nothing the caller retains can change it.
        write = Write.new(:kind => DeepCopy.frozen(kind), :id => DeepCopy.frozen(id),
                          :before => DeepCopy.frozen(before), :after => DeepCopy.frozen(after))
        @positions[[write.kind, write.id]] = @writes.length
        @kinds[write.kind] << @writes.length
        @writes << write
      end

      # Replaces what an already staged write leaves behind, keeping its `before`. The owner's second
      # pass over a record it just staged (a create completed with remapped extension data) uses this
      # rather than editing the staged record, which is frozen; the write guard sees it like a `put`.
      #
      # @rbs (String kind, String id, after: Hash[String, untyped]?) -> Integer
      def restage(kind, id, after:)
        guard!(kind)
        index = @positions[[kind, id]]
        raise ArgumentError, "#{kind} #{id} is not in this change set." unless index

        existing = @writes[index]
        raise ArgumentError, "#{kind} #{id} is not in this change set." unless existing

        @writes[index] = existing.with(:after => DeepCopy.frozen(after))
        @restages[existing.kind] += 1
      end

      # @rbs (String kind, before: Hash[String, untyped]) -> untyped
      def delete(kind, before:)
        put(kind, :before => before, :after => nil)
      end

      # @rbs (String kind, String id) -> Write?
      def find(kind, id)
        index = @positions[[kind, id]]
        index && @writes[index]
      end

      # The staged writes of `kind`, in order, from the `from`th on.
      #
      # @rbs (String kind, ?from: Integer) -> Array[Write]
      def writes_of(kind, from: 0)
        empty_indices = [] #: Array[Integer]
        @kinds.fetch(kind, empty_indices).drop(from).filter_map { |index| @writes[index] }
      end

      # How many times `restage` has replaced a staged write of `kind`: a reader that keeps what it has seen of
      # `writes_of` reads them all again when this moves.
      #
      # @rbs (String kind) -> Integer
      def restages_of(kind)
        @restages[kind]
      end

      # @rbs () -> bool
      def empty?
        @writes.empty?
      end

      # What a caller reads back: every record the operation created or changed.
      #
      # @rbs () -> Array[Hash[String, String]]
      def affected
        @writes.map { |write| { "kind" => write.kind, "id" => write.id, "change" => write.change } }
      end

      private

      # @rbs (String kind) -> void
      def guard!(kind)
        kinds, code = @guards&.last
        return if kinds.nil? || code.nil? || kinds.include?(kind)

        error = CodedError.new(code, "This contribution cannot stage a #{kind} write.")
        refuse(error)
        raise error
      end
    end
  end
end
