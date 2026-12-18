# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Records
    # The engine's read surface as the records will stand once a change set applies, for code that
    # joins another caller's proposal (a library kind owner's callback). Reads go through the change
    # set: a staged create is found, a staged delete is gone. Proposals are accepted only into that
    # change set and only for `writable_kinds`; any other write refuses the whole change set with
    # `refusal_code`. It never applies a change set; the dispatcher's engine does. It does not migrate
    # extension payloads. `projected` derives a further projection from the same root engine for the
    # same change set, which is how a participant delegates to a kind owner's callback.
    class ProjectedEngine
      # @rbs!
      #   @engine: Engine
      #   @change_set: ChangeSet?
      #   @writable_kinds: Array[String]
      #   @refusal_code: String

      # @rbs (Engine engine, ChangeSet? change_set, writable_kinds: Array[String], refusal_code: String) -> void
      def initialize(engine, change_set, writable_kinds:, refusal_code:)
        @engine = engine
        @change_set = change_set
        @writable_kinds = writable_kinds
        @refusal_code = refusal_code
      end

      # ---------------------------------------------------------------- reads

      # `change_set`, accepted so an owner's operation reads the same way under either engine, must be the one
      # this projection reads through.
      #
      # @rbs (String kind_id, String id, ?change_set: ChangeSet?) -> Hash[String, untyped]
      def find(kind_id, id, change_set: nil)
        same_change_set!(change_set)
        @engine.find(kind_id, id, :change_set => @change_set)
      end

      # @rbs (String kind_id) -> Array[String]
      def ids(kind_id)
        change_set = @change_set
        empty_writes = [] #: Array[ChangeSet::Write]
        staged = change_set ? change_set.writes.select { |write| write.kind == kind_id } : empty_writes
        (@engine.ids(kind_id) + staged.select(&:after).map(&:id) - staged.reject(&:after).map(&:id)).uniq
      end

      # @rbs (String kind_id, String name,
      #       ?change_set: ChangeSet?, ?skip_unreadable: bool) -> Array[Hash[String, String]]
      def named(kind_id, name, change_set: nil, skip_unreadable: false)
        same_change_set!(change_set)
        @engine.named(kind_id, name, :change_set => @change_set, :skip_unreadable => skip_unreadable)
      end

      # @rbs (String kind_id, String id) -> Hash[String, untyped]?
      def raw_read(kind_id, id)
        staged = @change_set&.find(kind_id, id)
        staged ? DeepCopy.call(staged.after) : @engine.raw_read(kind_id, id)
      end

      # @rbs () -> Scope
      def scope
        @engine.scope
      end

      # @rbs () -> Sketchup::Model
      def model
        @engine.model
      end

      # The root engine's id source, which HandlerRequest#with gives the engine it makes for another scope, as a
      # Window Type replaced from a library reads its placed Windows in each Building Version.
      #
      # @rbs () -> untyped
      def identity
        @engine.identity
      end

      # @rbs (String kind_id) -> RecordKind
      def kind(kind_id)
        @engine.kind(kind_id)
      end

      # @rbs (String kind_id, Hash[String, untyped] record) -> Hash[String, untyped]
      def view(kind_id, record)
        @engine.view(kind_id, record)
      end

      # @rbs (String kind_id, String id, ?reference_plan: ReferencePlan?, ?change_set: ChangeSet?) -> ReferenceEntry
      def resolve_reference(kind_id, id, reference_plan: nil, change_set: nil)
        same_change_set!(change_set)
        @engine.resolve_reference(kind_id, id, :reference_plan => reference_plan, :change_set => @change_set)
      end

      # @rbs (String kind_id, String id, ?removing: bool, ?reference_plan: ReferencePlan?) -> Array[ReferenceEntry]
      def incoming_references(kind_id, id, removing: false, reference_plan: nil)
        @engine.incoming_references(kind_id, id, :change_set => @change_set, :removing => removing,
                                                 :reference_plan => reference_plan)
      end

      # @rbs (String kind_id, String id, ?reference_plan: ReferencePlan?) -> void
      def check_identity_removal!(kind_id, id, reference_plan: nil)
        @engine.check_identity_removal!(kind_id, id, :change_set => @change_set, :reference_plan => reference_plan)
      end

      # A nil change set asks for a read-only view (a nested read, a library local read): it keeps this
      # projection's staged view and accepts no write.
      #
      # @rbs (ChangeSet? change_set, writable_kinds: Array[String], refusal_code: String) -> ProjectedEngine
      def projected(change_set, writable_kinds:, refusal_code:)
        if change_set.nil?
          raise InternalError, "A read-only projection cannot accept writes." unless writable_kinds.empty?

          return ProjectedEngine.new(@engine, @change_set, :writable_kinds => [], :refusal_code => refusal_code)
        end
        unless @change_set && change_set.equal?(@change_set)
          raise InternalError, "A projection can only be derived for the change set it reads through."
        end

        @engine.projected(change_set, :writable_kinds => writable_kinds, :refusal_code => refusal_code)
      end

      # ---------------------------------------------------------------- proposals

      # @rbs (String kind_id, ChangeSet change_set, values: Hash[String, untyped], ?user_data: untyped) -> String
      def propose_create(kind_id, change_set, values:, user_data: nil)
        writable!(kind_id, change_set)
        @engine.propose_create(kind_id, change_set, :values => values, :user_data => user_data)
      end

      # @rbs (String kind_id, String id, ChangeSet change_set, ?values: Hash[String, untyped],
      #       ?extension_payloads: Hash[String, untyped], ?expected_values: Hash[String, untyped],
      #       ?derived_part_maps: bool) -> untyped
      def propose_update(kind_id, id, change_set, values: {}, extension_payloads: {}, expected_values: {},
                         derived_part_maps: false)
        writable!(kind_id, change_set)
        @engine.propose_update(kind_id, id, change_set, :values => values,
                                                        :extension_payloads => extension_payloads,
                                                        :expected_values => expected_values,
                                                        :derived_part_maps => derived_part_maps)
      end

      # @rbs (String kind_id, String id, ChangeSet change_set, Hash[String, untyped] update) -> Hash[String, untyped]
      def propose_metadata_update(kind_id, id, change_set, update)
        writable!(kind_id, change_set)
        @engine.propose_metadata_update(kind_id, id, change_set, update)
      end

      # @rbs (String kind_id, String id, ChangeSet change_set, ?expected_values: Hash[String, untyped],
      #       ?reference_plan: ReferencePlan?) -> Hash[String, untyped]
      def propose_delete(kind_id, id, change_set, expected_values: {}, reference_plan: nil)
        writable!(kind_id, change_set)
        @engine.propose_delete(kind_id, id, change_set, :expected_values => expected_values,
                                                        :reference_plan => reference_plan)
      end

      # @rbs (String kind_id, Array[String] ids, ChangeSet change_set)
      #   ?{ (Hash[String, untyped]) -> Hash[String, untyped] } -> Hash[String, String]
      def propose_duplicate(kind_id, ids, change_set, &values)
        writable!(kind_id, change_set)
        @engine.propose_duplicate(kind_id, ids, change_set, &values)
      end

      private

      # @rbs (ChangeSet? change_set) -> void
      def same_change_set!(change_set)
        return if change_set.nil? || change_set.equal?(@change_set)

        raise InternalError, "A projection reads only through its own change set."
      end

      # @rbs (String kind_id, ChangeSet change_set) -> void
      def writable!(kind_id, change_set)
        return if @change_set && change_set.equal?(@change_set) && @writable_kinds.include?(kind_id)

        error = CodedError.new(@refusal_code, "This projection cannot stage a #{kind_id} write.")
        @change_set&.refuse(error)
        raise error
      end
    end
  end
end
