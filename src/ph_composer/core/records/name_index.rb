# frozen_string_literal: true

module PhComposer
  module Records
    # The records of each kind by name as one change set leaves them, for Engine#named. The stored records are
    # written only by Engine#apply, so for one change set they are read and checked once. The change set's own
    # writes of a kind are folded in as they are staged (ChangeSet#writes_of), and read again whole only after a
    # `restage` replaced one. With no change set, nothing is kept between calls.
    class NameIndex
      # What the change set stages of one kind, as far as `seen` of its writes: each id's name key (nil for a
      # delete), the rows by name key, and the refusal of each write whose record fails its check.
      Staged = Struct.new(:seen, :restages, :keys, :rows, :refusals)

      attr_reader :change_set

      def initialize(change_set)
        @change_set = change_set
        @stored = {}
        @staged = {}
      end

      # Frozen rows of `id` and `name`, each record of `kind` holding `name` by Names.key. `ids` lists the stored
      # records, `read` reads one and `check` checks one as Engine#find does, raising its refusal. A record that
      # fails refuses here, a stored one unless the change set stages it again, as a read through the change set
      # would see; with `skip_unreadable` it is left out instead.
      def named(kind, name, ids:, read:, check:, skip_unreadable: false)
        wanted = Names.key(name)
        staged = staged(kind.id, check)
        index, refusals = @stored[kind.id] ||= stored(ids.call, read, check)
        unless skip_unreadable
          refusals.each { |id, error| raise error unless staged.keys.key?(id) }
          staged.refusals.each_value { |error| raise error }
        end
        index.fetch(wanted, []).reject { |row| staged.keys.key?(row.fetch("id")) } +
          staged.rows.fetch(wanted, {}).values
      end

      private

      # The Staged of `kind_id`, brought up to date with the writes staged since it was last read.
      def staged(kind_id, check)
        return Staged.new(0, 0, {}, {}, {}) unless @change_set

        restages = @change_set.restages_of(kind_id)
        state = @staged[kind_id]
        state = @staged[kind_id] = Staged.new(0, restages, {}, {}, {}) unless state&.restages == restages
        writes = @change_set.writes_of(kind_id, :from => state.seen)
        writes.each { |write| add(state, write, check) }
        state.seen += writes.length
        state
      end

      def add(state, write, check)
        state.keys[write.id] = nil
        return unless write.after

        key = Names.key(check.call(write.id, write.after).fetch("name"))
        state.keys[write.id] = key
        (state.rows[key] ||= {})[write.id] = row(write.after)
      rescue CodedError => error
        state.refusals[write.id] = error
      end

      # [the stored records that pass `check`, as rows by name key; [id, refusal] for each that does not].
      def stored(ids, read, check)
        refusals = []
        rows = ids.filter_map do |id|
          row(check.call(id, read.call(id)))
        rescue CodedError => error
          refusals << [id, error]
          nil
        end
        [rows.group_by { |row| Names.key(row.fetch("name")) }, refusals]
      end

      def row(record)
        { "id" => record.fetch("id"), "name" => record.fetch("name") }.freeze
      end
    end
  end
end
