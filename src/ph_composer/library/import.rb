# frozen_string_literal: true

require_relative "import_plan"

module PhComposer
  module Library
    # The review of a whole library against the Model (`compare`) and the import of the records the user chooses
    # (`import`), in one Undo step, all or nothing (context/CONTRACTS.md, "Library providers and catalogs", Library
    # import). Both read each kind they name, and every kind those depend on, at the generation the caller reviewed,
    # and each kind's local records once. Import goes through the same review, use check and owner callbacks as a
    # copy (Coordinator.apply), so it names no kind.
    module Import
      COMPARE = "ph_composer.library.compare"
      IMPORT = "ph_composer.library.import"
      UNDO_NAME = "Import from Library"
      MAX_ITEMS = 500
      # The states whose local record already holds the library's values.
      MATCHING = %w[same link].freeze
      OUTCOMES = { "create" => "created", "use_library" => "updated", "keep_local" => "kept" }.freeze

      extend SchemaShapes

      module_function

      def generations_param
        described({ "type" => "object", "additionalProperties" => Library::GENERATION },
                  "The catalog generation of each kind to compare, by wire kind, as load answers it. Name every " \
                  "kind those kinds depend on too; a stale one is refused as library.catalog_stale.")
      end

      def compare_params
        object({ "provider_id" => described(Library::TEXT, "A configured library, by the id providers lists."),
                 "generations" => generations_param, "compact" => COMPACT, "limit" => Pages::LIMIT,
                 "cursor" => Pages::CURSOR }, :optional => %w[compact limit cursor])
      end

      COMPACT = { "type" => "boolean",
                  "description" => "true gives each row's and candidate's difference_fields in place of its " \
                                   "differences. false, the default, answers them in full." }.freeze

      def item_schema
        object({ "kind" => Library::TEXT, "library_id" => Library::TEXT, "record_id" => Library::TEXT,
                 "choice" => described({ "type" => "string", "enum" => %w[create keep_local use_library] },
                                       "One of the row's choices. use_library on a link row only links it. A same or " \
                                       "link row also takes keep_local with an assignment."),
                 "local_id" => described(Library::TEXT, "The local candidate for keep_local or use_library; may be " \
                                                        "omitted when the row has one."),
                 "expected_digest" => described(Library::TEXT, "The row's expected_digest from compare."),
                 "assignment" => described(Library::OBJECT, "Optional, as for copy: where the owning feature also " \
                                                            "assigns the record, such as the Model's default " \
                                                            "installation.") },
               :optional => %w[local_id assignment])
      end

      def import_params
        items = { "type" => "array", "minItems" => 1, "maxItems" => MAX_ITEMS, "items" => item_schema }
        object({ "provider_id" => described(Library::TEXT, "A configured library, by the id providers lists."),
                 "generations" => generations_param,
                 "items" => described(items, "The rows to import, each with its choice; a row left out is " \
                                             "skipped.") })
      end

      COMPARE_EXAMPLE = { "provider_id" => "example", "generations" => { "example_parts" => 1 } }.freeze
      IMPORT_EXAMPLE = COMPARE_EXAMPLE.merge(
        "items" => [{ "kind" => "example_parts", "library_id" => "synthetic", "record_id" => "one",
                      "choice" => "create", "expected_digest" => "0" * 64 }]
      ).freeze

      def install(feature)
        feature.query(COMPARE, :description => "Compare every row of a library's kinds with the local records: " \
                                               "each row's state, differences, uses and choices, in pages.",
                               :refuses => Refuses::COMPARE, :params => compare_params, :result => Schemas.comparison,
                               :examples => [COMPARE_EXAMPLE]) do |request|
          compare(request)
        end
        feature.action(IMPORT, :description => "Import the chosen rows of a library in one Undo step, all or nothing.",
                               :refuses => Refuses::IMPORT, :params => import_params,
                               :result => Schemas.import_result, :undo_name => UNDO_NAME,
                               :side_effects => "Copies, replaces or links local definitions, with their optional " \
                                                "assignments, in one Undo step.",
                               :examples => [IMPORT_EXAMPLE]) do |request, proposal|
          import(request, proposal)
        end
      end

      # A compare's pages share one plan and its use counts: they are kept for the session while the catalog
      # generations and the Model revision they were read at stand, which are what every page's cursor is bound to.
      def compare(request)
        provider, entries = catalogs(request)
        revision = [request.params.fetch("generations").sort, request.revision]
        kept = request.session.feature_state("ph_composer.library.compare_plan") { {} }
        key = [provider.id, provider.provider_kind, revision]
        unless kept.key?(key)
          plan, kinds = plan(request, provider, entries)
          kept.replace(key => [plan, kinds, use_counts(request, kinds, plan.rows)])
        end
        plan, kinds, counts = kept.fetch(key)
        rows = plan.rows.each_with_index.to_a
        prepare = lambda do |sliced|
          page = with_uses(kinds, sliced.map(&:first), counts)
          request.params["compact"] ? page.map { |row| compact(row) } : page
        end
        page, next_cursor = Pages.bounded(request, COMPARE, rows, :key => ->((_row, index)) { [index] },
                                                                  :revision => revision, :prepare => prepare)
        { "provider_id" => request.params.fetch("provider_id"),
          "generations" => request.params.fetch("generations"),
          "states" => plan.rows.map { |row| row.fetch("state") }.tally,
          "rows" => page, "total" => rows.length, "next_cursor" => next_cursor }
      end

      # [provider, { kind => catalog entry }]: every kind `generations` names, and those they depend on, in
      # dependency order, each at the generation named.
      def catalogs(request)
        state = State.for(request.session)
        provider = state.provider(request.params.fetch("provider_id"), request.registry)
        generations = request.params.fetch("generations")
        entries = ordered(generations.keys, request.registry).to_h do |name|
          [name, state.fetch(provider.id, name, request.registry, :generation => generations.fetch(name))]
        end
        [provider, entries]
      end

      # [ImportPlan, its kinds], each kind with one local read.
      def plan(request, provider, entries)
        kinds = entries.map do |name, entry|
          declaration = State.kind(name, request.registry)
          locals = Coordinator.labelled_rows(declaration.adapter, CallbackInvoker.call(
            request, declaration, declaration.adapter.local_read, {}, :readonly => true
          ))
          ImportPlan::Kind.new(:declaration => declaration, :entry => entry, :locals => locals)
        end
        [ImportPlan.new(kinds, :provider_kind => provider.provider_kind), kinds]
      end

      # The kinds in dependency order, each after those it names; every kind a named kind depends on must be named.
      def ordered(names, registry)
        raise Error.new("params.invalid", "Name at least one kind.") if names.empty?

        dependencies = names.to_h do |name|
          [name, State.kind(name, registry).adapter.dependencies&.kinds || []]
        end
        unnamed = dependencies.values.flatten.uniq - names
        unless unnamed.empty?
          raise Error.new("params.invalid", "Name the generation of each kind the compared kinds depend on: " \
                                            "#{unnamed.join(', ')}.")
        end

        order = []
        until order.length == names.length
          ready = names.select { |name| !order.include?(name) && (dependencies.fetch(name) - order).empty? }
          raise Error.new("library.adapter_invalid", "Library dependencies refer to each other.") if ready.empty?

          order.concat(ready.sort)
        end
        order
      end

      # How many records here name each row's candidates, by [record kind, id], by the kind naming it, in every
      # Building Version, counted in one pass for the whole plan.
      def use_counts(request, kinds, rows)
        record_kinds = record_kinds(kinds)
        targets = rows.flat_map do |row|
          row.fetch("candidates").map { |candidate| [record_kinds.fetch(row.fetch("kind")), candidate.fetch("id")] }
        end
        targets.empty? ? {} : request.engine.reference_counts(targets.uniq)
      end

      def record_kinds(kinds)
        kinds.to_h { |kind| [kind.wire_kind, kind.declaration.record_kind] }
      end

      # The page's rows with `use_count` on each row and candidate, from the plan's `counts` (use_counts).
      def with_uses(kinds, rows, counts)
        record_kinds = record_kinds(kinds)
        rows.map do |row|
          record_kind = record_kinds.fetch(row.fetch("kind"))
          candidates = row.fetch("candidates").map do |candidate|
            candidate.merge("use_count" => counts.fetch([record_kind, candidate.fetch("id")], {}))
          end
          use = candidates.length == 1 ? candidates.first.fetch("use_count") : {}
          row.merge("candidates" => candidates, "use_count" => use)
        end
      end

      def compact(row)
        fields = ->(value) { value.fetch("differences").map { |difference| difference.fetch("field") } }
        row.reject { |key, _value| key == "differences" }
           .merge("difference_fields" => fields.call(row),
                  "candidates" => row.fetch("candidates").map do |candidate|
                    candidate.reject { |key, _value| key == "differences" }
                             .merge("difference_fields" => fields.call(candidate))
                  end)
      end

      def import(request, proposal)
        plan, kinds = plan(request, *catalogs(request))
        reviewed = request.params.fetch("items").map { |item| [item, reviewed_row(plan, item)] }
        unique = reviewed.map { |item, _row| item.values_at("kind", "library_id", "record_id") }
        raise Error.new("params.invalid", "Name each row once.") unless unique.uniq.length == unique.length

        positions = kinds.each_with_index.to_h { |kind, index| [kind.wire_kind, index] }
        ordered = reviewed.each_with_index.sort_by do |(item, _row), index|
          [item.fetch("choice") == "keep_local" ? 0 : 1, positions.fetch(item.fetch("kind")), index]
        end.map(&:first)
        copying = Hash.new { |hash, key| hash[key] = {} }
        ordered.each do |item, row|
          next unless item.fetch("choice") == "keep_local"

          copying[item.fetch("library_id")][[item.fetch("kind"), item.fetch("record_id")]] = local_id(item, row)
        end
        locals = kinds.to_h { |kind| [kind.wire_kind, kind.locals] }
        results = ordered.map { |item, row| imported(request, proposal, kinds, item, row, copying, locals) }
        summary(results)
      rescue *CONTRIBUTED_ERRORS => error
        proposal.refuse(error)
        raise
      end

      # The row an item names, checked against what the caller reviewed.
      def reviewed_row(plan, item)
        row = plan.row(item.fetch("kind"), item.fetch("library_id"), item.fetch("record_id"))
        raise named(Error.new("library.row_unavailable", "The library has no such row to import."), item) unless row
        unless row.fetch("expected_digest") == item.fetch("expected_digest")
          raise named(Error.new("library.comparison_changed", "#{row.fetch('display_label')} changed here or in " \
                                                              "the library since it was compared. Compare again."),
                      item)
        end
        choices = choices_for(row, item)
        unless choices.include?(item.fetch("choice"))
          raise named(Error.new("params.invalid", "#{row.fetch('display_label')} (#{row.fetch('state')}) offers " \
                                                  "#{choices.join(', ').then { |text|
                                                    text.empty? ? 'no choice' : text
                                                  }}."),
                      item)
        end

        row
      end

      # The choices the row offers this item: its own, and, on a row whose record already matches, keep_local for an
      # item that assigns the record.
      def choices_for(row, item)
        choices = row.fetch("choices")
        return choices unless item["assignment"] && MATCHING.include?(row.fetch("state"))

        choices | ["keep_local"]
      end

      def local_id(item, row)
        ids = row.fetch("candidates").map { |candidate| candidate.fetch("id") }
        return item["local_id"] if ids.include?(item["local_id"])
        return ids.first if item["local_id"].nil? && ids.length == 1

        raise named(Error.new("library.local_choice_required", "Choose one of the row's local candidates."), item)
      end

      def imported(request, proposal, kinds, item, row, copying, locals)
        kind = kinds.find { |each| each.wire_kind == item.fetch("kind") }
        catalog_row = kind.catalog_row(item)
        review = Coordinator.review(request, kind.declaration, kind.entry, catalog_row, :locals => locals)
        choice = item.fetch("choice")
        id = choice == "create" ? nil : local_id(item, row)
        call = Coordinator::Call.new(:copying => copying[item.fetch("library_id")], :locals => locals,
                                     :named => ->(error) { named(error, item) })
        value = Coordinator.apply(request, proposal, review,
                                  :choice => choice, :local_id => id, :assignment => item["assignment"],
                                  :expected_values => id && expected_values(review, id), :call => call,
                                  :link => row.fetch("state") == "link")
        copying[item.fetch("library_id")][[item.fetch("kind"), item.fetch("record_id")]] = value.fetch("local_id")
        linked = row.fetch("state") == "link" && choice == "use_library"
        outcome = linked ? "linked" : OUTCOMES.fetch(choice)
        item.slice("kind", "library_id", "record_id", "choice")
            .merge("local_id" => value.fetch("local_id"), "outcome" => outcome, "assigned" => value.fetch("assigned"),
                   "dependencies" => value.fetch("dependencies"))
      rescue CodedError => error
        raise named(error, item)
      end

      # The authored values of the local candidate the review compared, which a replacement is guarded by.
      def expected_values(review, id)
        review.resolution.fetch("candidates").find { |candidate| candidate.fetch("id") == id }
              &.fetch("expected_values")
      end

      # The refusal with the row it was refused for, as `item` (its kind, library id and record id), beside the
      # refusal's own details, which may name another row, such as a dependency.
      def named(error, item)
        detail = error.detail.is_a?(Hash) ? error.detail : {}
        return error if detail.key?("item")

        error.class.new(error.code, error.message,
                        detail.merge("item" => item.slice("kind", "library_id", "record_id")))
      end

      # How many records each outcome touched; `created` counts the dependencies an item brought, too, as the
      # notice "Added 12, updated 5" does.
      def summary(results)
        counts = %w[created updated linked kept].to_h do |outcome|
          [outcome, results.count { |result| result.fetch("outcome") == outcome }]
        end
        counts["created"] += results.sum do |result|
          result.fetch("dependencies").count { |dependency| dependency.fetch("outcome") == "created" }
        end
        counts.merge("items" => results)
      end
      private_class_method :catalogs, :plan, :ordered, :use_counts, :record_kinds, :with_uses, :compact, :reviewed_row,
                           :choices_for, :local_id, :imported, :expected_values, :named, :summary
    end
  end
end
