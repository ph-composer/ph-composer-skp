# frozen_string_literal: true

module PhComposer
  module Library
    # Resolves source identity before semantic equality. Inputs are detached projections, each local
    # carrying its `display_label`; no provider, Model or mutation callback is needed to decide
    # whether review is required. Labels match trimmed and case-folded; the vocabulary is the adapter's.
    # A local without a label can still match by source but never by label. `fields`, when given, are the fields
    # the row gives: only they are compared, since a replacement writes no other.
    module Resolver
      IDENTITY_FIELDS = %w[provider_kind library_id record_kind record_id].freeze

      # A kind's local read, each record with its `display_label`, indexed once by id, by the library row its
      # `source` names and by label, so resolving every row of a catalog against it costs a lookup a row rather
      # than a pass over the kind. Enumerable over the rows, which are not changed after.
      class Locals
        include Enumerable

        # `rows` as Locals; an adapter labels each row without a `display_label`, and without one such a row has
        # no label and matches by source only.
        def self.of(adapter, rows)
          rows.is_a?(Locals) ? rows : new(adapter, rows)
        end

        def initialize(adapter, rows)
          @rows = rows.map do |row|
            next row if adapter.nil? || row.key?("display_label")

            row.merge("display_label" => Admission.label_for(adapter, row.fetch("mapped")))
          end.freeze
          @ids = {}
          @rows.each { |row| @ids[row.fetch("id")] ||= row }
          @sources = @rows.group_by { |row| Locals.source_key(row["source"]) }.tap { |found| found.delete(nil) }
          @labels = @rows.group_by { |row| row["display_label"]&.strip&.downcase }.tap { |found| found.delete(nil) }
        end

        # A library source's identity fields, or nil for any other `source` (Resolver.same_source?).
        def self.source_key(source)
          IDENTITY_FIELDS.map { |key| source[key] } if source.is_a?(Hash) && source["kind"] == "library"
        end

        def each(&block)
          @rows.each(&block)
        end

        # The first local record with `id`, or nil.
        def id(id)
          @ids[id]
        end

        # The local records whose `source` names exactly `source`'s library row.
        def from(source)
          return [] unless IDENTITY_FIELDS.all? { |key| source.key?(key) }

          @sources.fetch(IDENTITY_FIELDS.map { |key| source[key] }, [])
        end

        # The local records whose label is `label`, trimmed and lower-cased.
        def labelled(label)
          @labels.fetch(label.strip.downcase, [])
        end
      end

      module_function

      def resolve(source:, mapped:, label:, locals:, fields: nil)
        locals = Locals.of(nil, locals)
        exact = locals.from(source)
        return result("reuse", exact, mapped, fields) if exact.length == 1
        return result("ambiguous_source", exact, mapped, fields) if exact.length > 1

        names = locals.labelled(label)
        return result("create", [], mapped, fields) if names.empty?
        return result("ambiguous_name", names, mapped, fields) if names.length > 1

        here = names.first.fetch("mapped")
        same = fields ? fields.all? { |field| here[field] == mapped[field] } : here == mapped
        result(same ? "reuse" : "review_required", names, mapped, fields)
      end

      # Whether a local record's `source` attribution names exactly `source`'s library row.
      def same_source?(local, source)
        local.is_a?(Hash) && local["kind"] == "library" &&
          IDENTITY_FIELDS.all? { |key| source.key?(key) && local[key] == source[key] }
      end

      def result(outcome, candidates, mapped, fields)
        {
          "outcome" => outcome,
          "candidates" => candidates.sort_by { |row| row.fetch("id") }.map do |row|
            values = row.fetch("mapped")
            differences = (fields || (values.keys | mapped.keys)).sort.filter_map do |field|
              next if values.key?(field) == mapped.key?(field) && values[field] == mapped[field]

              { "field" => field, "local" => DeepCopy.call(values[field]), "incoming" => DeepCopy.call(mapped[field]),
                "local_present" => values.key?(field), "incoming_present" => mapped.key?(field) }
            end
            { "id" => row.fetch("id"), "display_label" => row["display_label"]&.dup, "differences" => differences,
              "expected_values" => DeepCopy.call(row.fetch("expected_values", {})) }
          end
        }
      end
      private_class_method :result
    end
  end
end
