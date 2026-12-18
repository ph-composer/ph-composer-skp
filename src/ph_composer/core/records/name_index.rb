# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Records
    # The records of each kind by name as one change set leaves them, for Engine#named. The stored records are
    # written only by Engine#apply, so for one change set they are read and checked once. The change set's own
    # writes of a kind are folded in as they are staged (ChangeSet#writes_of), and read again whole only after a
    # `restage` replaced one. With no change set, nothing is kept between calls.
    class NameIndex
      # What the change set stages of one kind, as far as `seen` of its writes: each id's name key (nil for a
      # delete), the rows by name key, and the refusal of each write whose record fails its check.
      Staged = Struct.new(
        :seen, #: Integer
        :restages, #: Integer
        :keys, #: Hash[String, String?]
        :rows, #: Hash[String, Hash[String, Hash[String, String]]]
        :refusals #: Hash[String, CodedError]
      )

      # @rbs!
      #   @stored: Hash[String, [Hash[String, Array[Hash[String, String]]], Array[[String, CodedError]]]]
      #   @staged: Hash[String, Staged]

      attr_reader :change_set #: ChangeSet?

      # @rbs (ChangeSet? change_set) -> void
      def initialize(change_set)
        @change_set = change_set
        @stored = {}
        @staged = {}
      end

      # Frozen rows of `id` and `name`, each record of `kind` holding `name` by Names.key. `ids` lists the stored
      # records, `read` reads one and `check` checks one as Engine#find does, raising its refusal. A record that
      # fails refuses here, a stored one unless the change set stages it again, as a read through the change set
      # would see; with `skip_unreadable` it is left out instead.
      #
      # @rbs (RecordKind kind, String name, ids: Proc, read: Proc, check: Proc,
      #       ?skip_unreadable: bool) -> Array[Hash[String, String]]
      def named(kind, name, ids:, read:, check:, skip_unreadable: false)
        wanted = Names.key(name)
        staged = staged(kind.id, check)
        index, refusals = @stored[kind.id] ||= stored(ids.call, read, check)
        unless skip_unreadable
          refusals.each { |id, error| raise error unless staged.keys.key?(id) }
          staged.refusals.each_value { |error| raise error }
        end
        empty_rows = [] #: Array[Hash[String, String]]
        empty_map = {} #: Hash[String, Hash[String, String]]
        index.fetch(wanted, empty_rows).reject { |row| staged.keys.key?(row.fetch("id")) } +
          staged.rows.fetch(wanted, empty_map).values
      end

      private

      # The Staged of `kind_id`, brought up to date with the writes staged since it was last read.
      #
      # @rbs (String kind_id, Proc check) -> Staged
      def staged(kind_id, check)
        change_set = @change_set
        empty_keys = {} #: Hash[String, String?]
        empty_rows = {} #: Hash[String, Hash[String, Hash[String, String]]]
        empty_refusals = {} #: Hash[String, CodedError]
        return Staged.new(0, 0, empty_keys, empty_rows, empty_refusals) unless change_set

        restages = change_set.restages_of(kind_id)
        state = @staged[kind_id]
        if state&.restages != restages
          state = @staged[kind_id] = Staged.new(0, restages, empty_keys, empty_rows, empty_refusals)
        end
        writes = change_set.writes_of(kind_id, :from => state.seen)
        writes.each { |write| add(state, write, check) }
        state.seen += writes.length
        state
      end

      # @rbs (Staged state, ChangeSet::Write write, Proc check) -> untyped
      def add(state, write, check)
        state.keys[write.id] = nil
        after = write.after
        return unless after

        checked = check.call(write.id, after) #: Hash[String, untyped]
        key = Names.key(checked.fetch("name").to_s)
        state.keys[write.id] = key
        bucket = state.rows[key]
        unless bucket
          bucket = {} #: Hash[String, Hash[String, String]]
          state.rows[key] = bucket
        end
        bucket[write.id] = row(after)
      rescue CodedError => error
        state.refusals[write.id] = error
      end

      # [the stored records that pass `check`, as rows by name key; [id, refusal] for each that does not].
      #
      # @rbs (Array[String] ids, Proc read, Proc check)
      #   -> [Hash[String, Array[Hash[String, String]]], Array[[String, CodedError]]]
      def stored(ids, read, check)
        refusals = [] #: Array[[String, CodedError]]
        rows = ids.filter_map do |id|
          checked = check.call(id, read.call(id)) #: Hash[String, untyped]
          row(checked)
        rescue CodedError => error
          refusals << [id, error]
          nil
        end
        [rows.group_by { |row| Names.key(row.fetch("name")) }, refusals]
      end

      # @rbs (Hash[String, untyped] record) -> Hash[String, String]
      def row(record)
        { "id" => record.fetch("id").to_s, "name" => record.fetch("name").to_s }.freeze
      end
    end
  end
end
