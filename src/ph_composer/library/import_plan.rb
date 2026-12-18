# frozen_string_literal: true

require "set"

module PhComposer
  module Library
    # How each row of a library compares with the records here, kind by kind (context/CONTRACTS.md, "Library
    # providers and catalogs", Library import). Pure: it reads each kind's catalog entry and one local read of
    # that kind, given in dependency order, and names no kind. A row names records of other kinds by their library
    # record ids, so the values here are put in the same terms: each local record a referrer names is named by the
    # library record it was copied from, or that it matched by name. An Assembly whose Materials matched by name
    # then compares as equal to the record it was copied as, and two local copies of one Material are both that
    # Material.
    #
    # Three sets of values decide a matched row: the values here, the library's now, and the library's at the
    # last import (the copy's `source.snapshot`). Only the fields the row gives are compared; a field it leaves
    # out is never compared, as a replacement never writes it.
    class ImportPlan
      STATES = %w[new same link library_changed local_changed both_changed same_name ambiguous gone blocked].freeze
      # The choices each state offers, the default first; a state in NO_DEFAULT has none.
      CHOICES = {
        "new" => ["create"], "same" => [], "link" => ["use_library"],
        "library_changed" => %w[use_library keep_local], "local_changed" => %w[keep_local use_library],
        "both_changed" => %w[keep_local use_library], "same_name" => %w[keep_local use_library],
        "ambiguous" => %w[keep_local use_library], "gone" => [], "blocked" => []
      }.freeze
      NO_DEFAULT = %w[both_changed same_name ambiguous].freeze
      # The states whose one local candidate stands for the library row in the rows that name it.
      MATCHED = %w[same link library_changed local_changed both_changed same_name].freeze

      # One kind to compare: its declaration, catalog entry and local read.
      Kind = Struct.new(:declaration, :entry, :locals, keyword_init: true) do
        def adapter
          declaration.adapter
        end

        def wire_kind
          adapter.wire_kind
        end

        # The one catalog row `params` names by `library_id` and `record_id`, as Coordinator.row_in finds it, through
        # an index of the entry's rows built once.
        def catalog_row(params)
          @catalog_rows ||= entry.fetch("rows").group_by { |row| row.values_at("library_id", "record_id") }
          Coordinator.only_row(@catalog_rows.fetch(params.values_at("library_id", "record_id"), []))
        end
      end

      attr_reader :rows

      # `kinds` in dependency order: a kind after every kind it names. `provider_kind` is the source identity's.
      def initialize(kinds, provider_kind:)
        @kinds = kinds
        @provider_kind = provider_kind
        @catalog = kinds.to_h { |kind| [kind.wire_kind, kind.entry.fetch("rows").to_set { |row| row_key(row) }] }
        @origins = Hash.new { |hash, key| hash[key] = Hash.new { |by_kind, kind| by_kind[kind] = {} } }
        @referrers = []
        seed_from_sources
        @rows = kinds.flat_map { |kind| compare_kind(kind) }
        add_needed_by
      end

      # The row of `kind` for `library_id` and `record_id`, or nil.
      def row(kind, library_id, record_id)
        @index ||= @rows.to_h { |row| [row.values_at("kind", "library_id", "record_id"), row] }
        @index[[kind, library_id, record_id]]
      end

      # What a reviewed row is checked against at import: the row as the library gives it, its state and each local
      # candidate's authored values.
      def self.digest(row, snapshot, candidates)
        CanonicalJson.digest("kind" => row.fetch("kind"), "library_id" => row.fetch("library_id"),
                             "record_id" => row.fetch("record_id"), "state" => row.fetch("state"),
                             "snapshot" => snapshot,
                             "candidates" => candidates.map { |local| local.slice("id", "expected_values") })
      end

      private

      # Every local record copied from a library of this provider stands for the library record it came from, even
      # one the library no longer holds.
      def seed_from_sources
        @kinds.each do |kind|
          kind.locals.each do |local|
            source = local["source"]
            next unless library_source?(source) && source["record_kind"] == kind.wire_kind

            @origins[source.fetch("library_id")][kind.wire_kind][local.fetch("id")] = source.fetch("record_id")
          end
        end
      end

      def library_source?(source)
        source.is_a?(Hash) && source["kind"] == "library" && source["provider_kind"] == @provider_kind
      end

      def compare_kind(kind)
        left_out = left_out_rows(kind)
        rows = kind.entry.fetch("rows").map { |row| compare_row(kind, row) }
        rows + left_out.map { |(library_id, record_id), code| blocked_note(kind, library_id, record_id, code) } +
          gone_rows(kind, left_out)
      end

      def row_key(row)
        row.values_at("library_id", "record_id")
      end

      # Each row the catalog left out, by library and record id, with its note's code.
      def left_out_rows(kind)
        kind.entry.fetch("warnings").each_with_object({}) do |note, found|
          next unless LibraryFile::LEFT_OUT.include?(note["code"]) && note["record_id"] && note["library_id"]

          found[[note.fetch("library_id"), note.fetch("record_id")]] ||= note.fetch("code")
        end
      end

      def compare_row(kind, row)
        adapter = kind.adapter
        library_id = row.fetch("library_id")
        mapped = Coordinator.map(adapter, row.fetch("snapshot"))
        missing = Dependencies.targets(adapter, mapped).reject do |target|
          @catalog.fetch(target.fetch("kind"), Set.new).include?([library_id, target.fetch("id")])
        end
        return blocked(kind, row, "library.dependency_missing", missing) unless missing.empty?

        source = { "provider_kind" => @provider_kind, "library_id" => library_id,
                   "record_kind" => kind.wire_kind, "record_id" => row.fetch("record_id") }
        resolution = Coordinator.resolve(adapter, source, mapped, kind.locals)
        fields = (mapped.keys & row.fetch("snapshot").keys)
        candidates = resolution.fetch("candidates").map do |candidate|
          local = kind.locals.id(candidate.fetch("id"))
          candidate_row(adapter, local, candidate, mapped, fields, library_id)
        end
        state = state_of(kind, resolution, candidates, source, fields)
        if MATCHED.include?(state)
          @origins[library_id][kind.wire_kind][candidates.first.fetch("id")] ||= row.fetch("record_id")
        end
        result(kind, row, state, candidates, mapped)
      end

      # Local values with each record they name in another kind named by the record of `library_id` it stands for.
      def in_library_terms(adapter, values, library_id)
        kinds = adapter.dependencies&.kinds || []
        ids = kinds.to_h { |kind| [kind, @origins[library_id][kind]] }.reject { |_kind, found| found.empty? }
        Dependencies.remap(adapter, values, DeepCopy.call(ids))
      end

      def candidate_row(adapter, local, candidate, incoming, fields, library_id)
        here = in_library_terms(adapter, local.fetch("mapped"), library_id)
        { "id" => local.fetch("id"), "here" => here, "display_label" => candidate["display_label"],
          "differences" => differences(here, incoming, fields), "local" => local,
          "comparison_available" => candidate.fetch("comparison_available"),
          "source_changed" => candidate.fetch("source_changed") }
      end

      # The fields of `fields` whose value here differs from the incoming one.
      def differences(here, incoming, fields)
        fields.sort.filter_map do |field|
          next if here[field] == incoming[field]

          { "field" => field, "local" => DeepCopy.call(here[field]), "incoming" => DeepCopy.call(incoming[field]) }
        end
      end

      def state_of(kind, resolution, candidates, source, fields)
        case resolution.fetch("outcome")
        when "create" then "new"
        when "ambiguous_source", "ambiguous_name" then "ambiguous"
        else
          candidate = candidates.first
          local = candidate.fetch("local")
          by_source = Resolver.same_source?(local["source"], source)
          different = !candidate.fetch("differences").empty?
          return different ? "same_name" : "link" unless by_source
          return candidate.fetch("source_changed") == false ? "same" : "link" unless different

          changed(kind, candidate, local, source.fetch("library_id"), fields)
        end
      end

      # Which side changed since the last import: the library, when its values' fingerprint differs from the one
      # stored, and here, when the values here differ from the ones last imported on a field the row still gives.
      def changed(kind, candidate, local, library_id, fields)
        return "both_changed" unless candidate.fetch("comparison_available")

        library = candidate.fetch("source_changed")
        here = edited_here?(kind.adapter, local, library_id, fields)
        return "both_changed" if here.nil? || library == here

        library ? "library_changed" : "local_changed"
      end

      # Whether the values here differ from the ones last imported, on the fields both that import and this row
      # give: a field the row no longer gives is not written, so an edit to it is no conflict. Nil when the copy
      # holds no snapshot that maps.
      def edited_here?(adapter, local, library_id, fields)
        snapshot = local.dig("source", "snapshot")
        return nil unless snapshot.is_a?(Hash)

        last = Coordinator.map(adapter, snapshot)
        here = in_library_terms(adapter, local.fetch("mapped"), library_id)
        !differences(here, last, fields & snapshot.keys).empty?
      rescue CodedError
        nil
      end

      def result(kind, row, state, candidates, mapped)
        only = candidates.length == 1 ? candidates.first : nil
        value = base(kind, row.fetch("library_id"), row.fetch("record_id"), row.fetch("display_label"), state)
        listed = candidates.map do |candidate|
          candidate.slice("id", "display_label", "differences")
                   .merge("removed_user_data" => removed_user_data(candidate.fetch("local"), mapped))
        end
        value.merge!("candidates" => listed, "differences" => only ? only.fetch("differences") : [],
                     "removed_user_data" => only ? listed.first.fetch("removed_user_data") : [])
        value["expected_digest"] = self.class.digest(value, row.fetch("snapshot"),
                                                     candidates.map { |candidate| candidate.fetch("local") })
        @referrers << [value, kind.adapter, mapped]
        value
      end

      # A row's fields every state gives, its candidates and choices still to fill in.
      def base(kind, library_id, record_id, label, state)
        { "kind" => kind.wire_kind, "library_id" => library_id, "record_id" => record_id, "display_label" => label,
          "state" => state, "candidates" => [], "differences" => [], "choices" => CHOICES.fetch(state),
          "default_choice" => NO_DEFAULT.include?(state) ? nil : CHOICES.fetch(state).first, "needed_by" => [],
          "removed_user_data" => [], "expected_digest" => nil }
      end

      # A row that cannot be imported: one naming a record its library does not hold (`missing`, each `kind` and
      # `id`), or one the catalog left out, with its note's code.
      def blocked(kind, row, code, missing)
        base(kind, row.fetch("library_id"), row.fetch("record_id"), row.fetch("display_label"), "blocked")
          .merge("reason" => code, "missing" => missing)
      end

      def blocked_note(kind, library_id, record_id, code)
        base(kind, library_id, record_id, nil, "blocked").merge("reason" => code, "missing" => [])
      end

      # The records here copied from a library this catalog holds, whose row it no longer has. A library whose rows
      # of this kind were withheld (an unavailable note, or a kind-wide warning) says nothing about them.
      def gone_rows(kind, left_out)
        libraries = @kinds.flat_map { |each| each.entry.fetch("rows").map { |row| row.fetch("library_id") } }.to_set
        withheld = (kind.entry.fetch("unavailable") + kind.entry.fetch("warnings")).filter_map do |note|
          note["library_id"] if !note.key?("record_id") && !note.key?("index")
        end
        libraries -= withheld
        present = kind.entry.fetch("rows").to_set { |row| row_key(row) } | left_out.keys.to_set
        kind.locals.filter_map do |local|
          source = local["source"]
          next unless library_source?(source) && source["record_kind"] == kind.wire_kind
          next unless libraries.include?(source.fetch("library_id"))
          next if present.include?(source.values_at("library_id", "record_id"))

          label = Admission.label_for(kind.adapter, local.fetch("mapped"))
          base(kind, source.fetch("library_id"), source.fetch("record_id"), label, "gone")
            .merge("candidates" => [{ "id" => local.fetch("id"), "display_label" => label, "differences" => [],
                                      "removed_user_data" => [] }])
        end
      end

      # Each part here holding user_data (an object with an `id` and `user_data` anywhere in the authored values)
      # whose id the library's values no longer hold, which a replacement would drop.
      def removed_user_data(local, mapped)
        kept = objects(mapped).map { |hash| hash["id"] }.grep(String).to_set
        objects(local.fetch("expected_values")).filter_map do |hash|
          data = hash["user_data"]
          hash["id"] if hash["id"].is_a?(String) && data.is_a?(Hash) && !data.empty? && !kept.include?(hash["id"])
        end.uniq
      end

      # Every object nested in a JSON value.
      def objects(value)
        case value
        when Hash then [value] + value.values.flat_map { |child| objects(child) }
        when Array then value.flat_map { |child| objects(child) }
        else []
        end
      end

      # Each row's `needed_by`: the rows that name it.
      def add_needed_by
        @referrers.each do |referrer, adapter, mapped|
          Dependencies.targets(adapter, mapped).each do |target|
            needed = row(target.fetch("kind"), referrer.fetch("library_id"), target.fetch("id"))
            needed&.fetch("needed_by")&.push(referrer.slice("kind", "library_id", "record_id"))
          end
        end
      end
    end
  end
end
