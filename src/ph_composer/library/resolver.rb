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

      module_function

      def resolve(source:, mapped:, label:, locals:, fields: nil)
        exact = locals.select { |row| same_source?(row["source"], source) }
        return result("reuse", exact, mapped, fields) if exact.length == 1
        return result("ambiguous_source", exact, mapped, fields) if exact.length > 1

        key = label.strip.downcase
        names = locals.select { |row| row["display_label"]&.strip&.downcase == key }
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
