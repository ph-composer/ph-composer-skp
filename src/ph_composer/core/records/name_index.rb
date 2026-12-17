# frozen_string_literal: true

module PhComposer
  module Records
    # The records of each kind by name as one change set leaves them, for Engine#named. The stored records are
    # written only by Engine#apply, so for one change set they are read and checked once; each staged write's name
    # is worked out once too, since a staged write is frozen and `restage` replaces it with another. With no change
    # set, nothing is kept between calls.
    class NameIndex
      attr_reader :change_set

      def initialize(change_set)
        @change_set = change_set
        @stored = {}
        @staged = {}.compare_by_identity
      end

      # Frozen rows of `id` and `name`, each record of `kind` holding `name` by Names.key. `ids` lists the stored
      # records, `read` reads one and `check` checks one as Engine#find does, raising its refusal. A stored record
      # that fails refuses here unless the change set stages it again, as a read through the change set would see.
      def named(kind, name, ids:, read:, check:)
        wanted = Names.key(name)
        staged = @change_set ? @change_set.writes_of(kind.id) : []
        keys = staged.to_h { |write| [write.id, staged_key(write, check)] }
        index, refusals = @stored[kind.id] ||= stored(ids.call, read, check)
        refusals.each { |id, error| raise error unless keys.key?(id) }
        index.fetch(wanted, []).reject { |row| keys.key?(row.fetch("id")) } +
          staged.filter_map { |write| row(write.after) if keys.fetch(write.id) == wanted }
      end

      private

      # The name key of a staged write's record, checked, or nil for a delete.
      def staged_key(write, check)
        return @staged[write] if @staged.key?(write)

        @staged[write] = write.after && Names.key(check.call(write.id, write.after).fetch("name"))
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
