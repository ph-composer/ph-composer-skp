# frozen_string_literal: true
# rbs_inline: enabled

require "json"

module PhComposer
  module Records
    # Reads records and proposes changes to them for one Model. It owns identity, reference checks,
    # metadata and extension-data rules (context/CONTRACTS.md, "Records and extension data"). Reads
    # never repair or write. Proposals add writes to a ChangeSet and never write; `apply` writes a
    # validated set and is called only inside the dispatcher's operation (shell/dispatch.rb).
    #
    # Refusals raise CodedError with a code from context/CONTRACTS.md, "Outcomes and codes".
    #
    # `identity` names each record a create or duplicate stages. A handler's engine derives them from its
    # request (HandlerRequest.for), so a preview and its invoke at one revision stage the same ids; an engine
    # built for a read or a repair check keeps the random default.
    # rubocop:disable Metrics/ClassLength -- cohesive Engine record boundary; Steep empty-collection annotations add 20 lines
    class Engine
      # @rbs!
      #   @catalog: Catalog
      #   @name_index: NameIndex?

      attr_reader :scope #: Scope
      attr_reader :model #: Sketchup::Model
      attr_reader :identity #: untyped

      # @rbs (Scope | Sketchup::Model model_or_scope, Catalog catalog, ?identity: untyped) -> void
      def initialize(model_or_scope, catalog, identity: Identity.method(:mint))
        @scope = Scope.coerce(model_or_scope)
        @model = @scope.model
        @catalog = catalog
        @identity = identity
        @name_index = nil
      end

      # ---------------------------------------------------------------- reads

      # The stored record, or a refusal naming why it cannot be used.
      # With a `change_set`, a record it stages is read as it will stand: a staged create is found and a
      # staged delete is not.
      #
      # @rbs (String kind_id, String id, ?change_set: ChangeSet?) -> Hash[String, untyped]
      def find(kind_id, id, change_set: nil)
        kind = @catalog.kind(kind_id)
        staged = change_set&.find(kind_id, id)
        checked(kind, id, staged ? DeepCopy.call(staged.after) : read(kind, id))
      end

      # @rbs (String kind_id) -> RecordKind
      def kind(kind_id)
        @catalog.kind(kind_id)
      end

      # The records of `kind_id` that hold `name` by the naming rule every catalog kind shares (Names.key), as
      # `change_set` leaves them, as frozen rows of `id` and `name` for Names.unique!. Every record of the kind is
      # checked as `find` checks it, so an unreadable one refuses as a read of the whole kind does. Through one
      # change set the stored records are read once (NameIndex): an owner that checks a name for each record a
      # proposal stages costs a lookup each time, not a read of the kind. `skip_unreadable` leaves an unreadable
      # record out instead, for an owner whose names are unique among its readable records.
      #
      # @rbs (String kind_id, String name,
      #       ?change_set: ChangeSet?, ?skip_unreadable: bool) -> Array[Hash[String, String]]
      def named(kind_id, name, change_set: nil, skip_unreadable: false)
        kind = @catalog.kind(kind_id)
        index = change_set ? name_index(change_set) : NameIndex.new(nil)
        index.named(kind, name, :ids => -> { ids(kind_id) }, :read => ->(id) { read(kind, id) },
                                :check => ->(id, record) { checked(kind, id, record) },
                                :skip_unreadable => skip_unreadable)
      end

      # The part of a stored record that `part_ids` names (Records::Part), as a detached object, or a
      # refusal naming the missing part.
      #
      # @rbs (String kind_id, String id, Array[String] part_ids, ?change_set: ChangeSet?) -> Hash[String, untyped]
      def find_part(kind_id, id, part_ids, change_set: nil)
        kind = @catalog.kind(kind_id)
        DeepCopy.call(located_part!(kind, find(kind_id, id, :change_set => change_set), part_ids).last)
      end

      # @rbs (String kind_id) -> Array[String]
      def ids(kind_id)
        kind = @catalog.kind(kind_id)
        holder = @scope.read_holder_for(kind)
        holder ? kind.store.ids(holder) : []
      end

      # Reads the stored hash directly from the kind's home without schema validation, or nil when absent.
      # Propagates JSON::ParserError so preflight and export checks can report corrupt records distinctly.
      #
      # @rbs (String kind_id, String id) -> Hash[String, untyped]?
      def raw_read(kind_id, id)
        kind = @catalog.kind(kind_id)
        holder = @scope.read_holder_for(kind)
        holder ? kind.store.read(holder, id) : nil
      end

      EMPTY_HASH = Hash.new.freeze #: Hash[String, untyped]
      EMPTY_STRINGS = Array.new.freeze #: Array[String]
      EMPTY_REFS = Array.new.freeze #: Array[Hash[String, untyped]]
      private_constant :EMPTY_HASH, :EMPTY_STRINGS, :EMPTY_REFS

      # The caller's view of a stored record: values apart from metadata, absent metadata as empty, and
      # each extension envelope's status. The stored record is not changed.
      #
      # @rbs (String kind_id, Hash[String, untyped] record) -> Hash[String, untyped]
      def view(kind_id, record)
        extension_data = record.fetch("extension_data", EMPTY_HASH)
        {
          "kind" => kind_id,
          "id" => record.fetch("id"),
          "schema_version" => record.fetch("schema_version"),
          "values" => DeepCopy.call(@catalog.kind(kind_id).values(record)),
          "user_data" => DeepCopy.call(record.fetch("user_data", EMPTY_HASH)),
          "extension_data" => DeepCopy.call(extension_data),
          "extension_status" => Metadata.status_map(record, @catalog)
        }
      end

      # The same reads through `change_set`, accepting writes only of `writable_kinds` into it
      # (ProjectedEngine). An empty list gives a read-only projection.
      #
      # @rbs (ChangeSet? change_set, writable_kinds: Array[String], refusal_code: String) -> ProjectedEngine
      def projected(change_set, writable_kinds:, refusal_code:)
        ProjectedEngine.new(self, change_set, :writable_kinds => writable_kinds, :refusal_code => refusal_code)
      end

      # ---------------------------------------------------------------- proposals

      # @rbs (String kind_id, ChangeSet change_set, values: Hash[String, untyped], ?user_data: untyped) -> String
      def propose_create(kind_id, change_set, values:, user_data: nil)
        staging(change_set) do
          kind = @catalog.kind(kind_id)
          @scope.write_holder_for(kind)
          id = Identity.fresh(kind.id_prefix, reserved_ids(kind, change_set), @identity)
          check_value_keys!(kind, values)
          record = { "id" => id, "schema_version" => kind.schema_version }.merge(DeepCopy.call(values))
          record["user_data"] = Metadata.checked_user_data(user_data) unless user_data.nil?
          propose(kind, change_set, nil, record)
          id
        end
      end

      # An ordinary edit. `values` replaces the named fields (nil removes an optional one); `user_data` is
      # kept as stored, since propose_metadata_update is its one write route on an existing record.
      # Extension payloads the edit does not name are carried through as they were stored, whether or
      # not their extension is installed. `expected_values` are the values the caller last read; any
      # that differ now refuse the edit.
      #
      # The same holds for each declared part (Records::Part) the values rebuild: a part that keeps its id
      # path keeps its stored map whether or not the values carry it, a new part starts without one, and a
      # map that differs from what is stored refuses (`keep_part_maps!`). Only a gesture that derives every
      # part's map from the stored record itself, as a Window grid split copies it into each piece, passes
      # `derived_part_maps: true` to store the maps its values carry.
      #
      # @rbs (String kind_id, String id, ChangeSet change_set, ?values: Hash[String, untyped],
      #       ?extension_payloads: Hash[String, untyped], ?expected_values: Hash[String, untyped],
      #       ?derived_part_maps: bool) -> untyped
      def propose_update(kind_id, id, change_set, values: {}, extension_payloads: {}, expected_values: {},
                         derived_part_maps: false)
        staging(change_set) do
          kind = @catalog.kind(kind_id)
          @scope.write_holder_for(kind)
          before = find(kind_id, id)
          check_expected!(kind, before, expected_values)
          after = kind.without_retired_fields(
            Metadata.updated(before, @catalog, :extension_payloads => extension_payloads)
          )
          check_value_keys!(kind, values)
          values.each { |key, value| value.nil? ? after.delete(key) : after[key] = DeepCopy.call(value) }
          keep_part_maps!(kind, before, after) unless derived_part_maps
          propose(kind, change_set, before, after)
        end
      end

      # A metadata write under Records::Metadata's rules: `update` is one entry of an update_metadata
      # batch, its `expected_metadata` checked against the record, its `user_data` and `extension_payloads`
      # written, and every value left as stored. A reference with `part_ids` names one of the record's parts
      # (Records::Part) instead, which takes `user_data` only. The record is read as `change_set` leaves it,
      # so several entries of one batch can write one record and its parts; the kind validates the result.
      # Returns the record or part as it will stand; a write of what is stored stages nothing.
      #
      # @rbs (String kind_id, String id, ChangeSet change_set, Hash[String, untyped] update) -> Hash[String, untyped]
      def propose_metadata_update(kind_id, id, change_set, update)
        staging(change_set) do
          kind = @catalog.kind(kind_id)
          @scope.write_holder_for(kind)
          staged = change_set.find(kind.id, id)
          before = find(kind_id, id, :change_set => change_set)
          after = kind.without_retired_fields(DeepCopy.call(before))
          label, target = metadata_target(kind, after, update)
          target.replace(Metadata.planned(self, @catalog, target, update, label, :change_set => change_set))
          if staged
            check_valid!(kind, after)
            check_references!(kind, after, change_set)
            change_set.restage(kind.id, id, :after => after)
          else
            propose(kind, change_set, before, after)
          end
          DeepCopy.call(target)
        end
      end

      # `reference_plan`, when given, is the entity records the same proposal rewrites first (a
      # feature moving every Face off the record it deletes); the reference check reads them as planned.
      # Returns what the delete discards of the record's and its parts' maps (Metadata.removed_user_data),
      # which a delete action reports.
      #
      # @rbs (String kind_id, String id, ChangeSet change_set, ?expected_values: Hash[String, untyped],
      #       ?reference_plan: ReferencePlan?) -> Hash[String, untyped]
      def propose_delete(kind_id, id, change_set, expected_values: {}, reference_plan: nil)
        staging(change_set) do
          kind = @catalog.kind(kind_id)
          @scope.write_holder_for(kind)
          before = find(kind_id, id)
          check_expected!(kind, before, expected_values)
          change_set.delete(kind.id, :before => before)
          check_identity_removal!(kind.id, id, :change_set => change_set, :reference_plan => reference_plan)
          Metadata.removed_user_data(kind, [before])
        end
      end

      # Duplicates records as one collection: every new id is allocated first, then each reference
      # between copied records points to the new counterpart while references outside the copy stay
      # shared. `user_data` is copied unchanged. A copy that needs copy rules the installed extensions
      # do not provide is refused whole. An optional block transforms detached authored values only;
      # identity and metadata remain engine-owned. Returns the old-to-new id mapping.
      #
      # @rbs (String kind_id, Array[String] ids, ChangeSet change_set)
      #   ?{ (Hash[String, untyped]) -> Hash[String, untyped] } -> Hash[String, String]
      def propose_duplicate(kind_id, ids, change_set)
        staging(change_set) do
          kind = @catalog.kind(kind_id)
          @scope.write_holder_for(kind)
          originals = ids.uniq.map { |id| find(kind_id, id) }
          originals.each do |record|
            Extension.check_copy_rules!(record.fetch("extension_data", EMPTY_HASH), @catalog, kind.label,
                                        record.fetch("id").to_s)
          end
          reserved = reserved_ids(kind, change_set)
          mapping = {} #: Hash[String, String]
          originals.each do |record|
            mapping[record.fetch("id").to_s] = Identity.fresh(kind.id_prefix, reserved, @identity)
          end
          copies = originals.map do |record|
            copy = copy_of(kind, record, mapping)
            if block_given?
              values = yield DeepCopy.call(kind.values(copy))
              unless values.is_a?(Hash)
                raise CodedError.new("params.invalid", "#{kind.label} duplicate values must be a JSON object.")
              end

              check_value_keys!(kind, values)
              copy = copy.select { |key, _value| RecordKind::RESERVED_KEYS.include?(key) }.merge(DeepCopy.call(values))
            end
            propose(kind, change_set, nil, copy, :check_references => false)
            copy
          end
          # A copy may name a counterpart staged after it, so references are checked once all are staged.
          copies.each { |copy| check_references!(kind, copy, change_set) }
          mapping
        end
      rescue *CONTRIBUTED_ERRORS => error
        change_set.refuse(error)
        raise
      end

      # Raises one namespace's payload to the installed version on each record, through the declared
      # migrations, validating the result. Any failure refuses the whole proposal, so the stored data
      # stays as it was. Returns each record's result: migrated, current or absent.
      #
      # @rbs (String kind_id, Array[String] ids, String namespace, ChangeSet change_set) -> Hash[String, String]
      def propose_migration(kind_id, ids, namespace, change_set)
        staging(change_set) do
          kind = @catalog.kind(kind_id)
          @scope.write_holder_for(kind)
          extension = @catalog.extension(namespace)
          results = {} #: Hash[String, String]
          ids.uniq.each do |id|
            before = find(kind_id, id)
            envelope = before.dig("extension_data", namespace)
            next(results[id] = "absent") unless envelope

            status = Extension.status(envelope, extension)
            Metadata.refuse_extension!(namespace, id, status) unless %w[understood outdated].include?(status)
            next(results[id] = "current") if status == "understood"
            raise InternalError, "Missing installed extension #{namespace}." unless extension

            after = DeepCopy.call(before) #: Hash[String, untyped]
            after["extension_data"][namespace] = extension.envelope(migrated_payload(extension, envelope, id))
            propose(kind, change_set, before, after)
            results[id] = "migrated"
          end
          results
        end
      end

      # ---------------------------------------------------------------- writes

      # @rbs (ChangeSet change_set) -> Array[ChangeSet::Write]
      def apply(change_set)
        @name_index = nil
        live_scope = @scope.kind == :active && @scope.state == :root ? Scope.active(@model) : @scope
        change_set.writes.each do |write|
          kind = @catalog.kind(write.kind)
          holder = live_scope.write_holder_for(kind)
          store = kind.store
          after = write.after
          after ? store.write(holder, after) : store.delete(holder, write.id)
        end
      end

      # Whether every record the change set names is stored exactly as it was before. The dispatcher
      # checks this after an abort before it reports the operation as rolled back.
      #
      # @rbs (ChangeSet change_set) -> bool
      def unchanged?(change_set)
        change_set.writes.all? { |write| read(@catalog.kind(write.kind), write.id) == write.before }
      rescue JSON::ParserError
        false
      end

      private

      # Runs a proposal; a refusal it raises also marks the change set refused (ChangeSet#refuse).
      #
      # @rbs [T] (ChangeSet change_set) { () -> T } -> T
      def staging(change_set)
        yield
      rescue Error => error
        change_set.refuse(error)
        raise
      end

      # The record, or a refusal: absent, or not valid for its kind.
      #
      # @rbs (RecordKind kind, String id, Hash[String, untyped]? record) -> Hash[String, untyped]
      def checked(kind, id, record)
        raise CodedError.new("target.not_found", "There is no #{kind.label} with id #{id}.") unless record

        problems = kind.stored_problems(record)
        return record if problems.empty?

        raise CodedError.new("record.unreadable", "#{kind.label} #{id} cannot be used: #{problems.first}.",
                             "findings" => problems)
      end

      # The NameIndex for `change_set`, the latest one `named` was asked about.
      #
      # @rbs (ChangeSet change_set) -> NameIndex
      def name_index(change_set)
        existing = @name_index
        return existing if existing && existing.change_set.equal?(change_set)

        @name_index = NameIndex.new(change_set)
      end

      # @rbs (RecordKind kind, String id) -> Hash[String, untyped]?
      def read(kind, id)
        holder = @scope.read_holder_for(kind)
        holder ? kind.store.read(holder, id) : nil
      rescue JSON::ParserError
        raise CodedError.new("record.unreadable", "#{kind.label} #{id} is not valid JSON.")
      end

      # @rbs (RecordKind kind, ChangeSet change_set, Hash[String, untyped]? before, Hash[String, untyped] after,
      #       ?check_references: bool) -> untyped
      def propose(kind, change_set, before, after, check_references: true)
        check_valid!(kind, after)
        check_references!(kind, after, change_set) if check_references
        change_set.put(kind.id, :before => before, :after => after)
      end

      # @rbs (RecordKind kind, Hash[String, untyped] record) -> void
      def check_valid!(kind, record)
        problems = kind.problems(record)
        return if problems.empty?

        raise CodedError.new("validation.failed", "#{kind.label} #{record['id']} is not valid: #{problems.first}.",
                             "findings" => problems)
      end

      # [label, object] for the metadata an update_metadata entry writes in `record`: the record itself, or
      # the part its reference's `part_ids` names, which carries no extension data.
      #
      # @rbs (RecordKind kind, Hash[String, untyped] record, Hash[String, untyped] update)
      #   -> [String, Hash[String, untyped]]
      def metadata_target(kind, record, update)
        part_ids = update.fetch("reference").fetch("part_ids", EMPTY_STRINGS)
        return [kind.label, record] if part_ids.empty?

        if update.key?("extension_payloads")
          raise CodedError.new("params.invalid", "A part carries user_data only; send extension payloads to " \
                                                 "its #{kind.label} record.")
        end

        part, member = located_part!(kind, record, part_ids)
        [part.label, member]
      end

      # @rbs (RecordKind kind, Hash[String, untyped] record, Array[String] part_ids) -> [Part, Hash[String, untyped]]
      def located_part!(kind, record, part_ids)
        found = kind.part(record, part_ids)
        return found if found

        raise CodedError.new("target.not_found", "#{kind.label} #{record['id']} has no part at " \
                                                 "#{part_ids.join(' / ')}.")
      end

      # One original with its new id, its references among the copied records pointed at their copies,
      # and its extension data copied under the installed copy rules.
      #
      # @rbs (RecordKind kind, Hash[String, untyped] record, Hash[String, String] mapping) -> Hash[String, untyped]
      def copy_of(kind, record, mapping)
        initial = kind.without_retired_fields(DeepCopy.call(record)) #: Hash[String, untyped]
        copy = kind.references.reduce(initial) do |value, field|
          field.target_kind == kind.id ? field.remap(value, mapping) : value
        end
        copy["id"] = mapping.fetch(record.fetch("id").to_s)
        if record.key?("extension_data")
          copy["extension_data"] = Extension.copy_data(record.fetch("extension_data"), @catalog, kind.label,
                                                       record.fetch("id").to_s, mapping, :mapping_kind => kind.id)
        end
        copy
      end

      # @rbs (RecordKind kind, Hash[String, untyped] record, ChangeSet change_set) -> void
      def check_references!(kind, record, change_set)
        targets = kind.referenced_targets(record)
        ext_data = record.fetch("extension_data", EMPTY_HASH) #: Hash[String, untyped]
        ext_data.each do |namespace, envelope|
          next unless Extension.status(envelope, @catalog.extension(namespace)) == "understood"

          targets.concat(Extension.referenced_ids(envelope.fetch("payload"),
                                                  envelope.fetch("references", EMPTY_REFS)))
        end
        targets.each do |target_kind, id|
          if kind.home == :model && target_home(target_kind) == :version
            raise CodedError.new("reference.invalid",
                                 "#{kind.label} lives on the Model and cannot reference #{target_kind}.")
          end

          resolve_reference(target_kind, id, :change_set => change_set)
        end
      end

      # @rbs (String kind_id) -> Symbol?
      def target_home(kind_id)
        return @catalog.kind(kind_id).home if @catalog.kind?(kind_id)

        @catalog.reference_target(kind_id)&.home
      end

      # Puts each part's stored map back on `after`, by id path from the record down: a part whose path is
      # in `before` keeps its map (an absent one stays absent), and any other part has none. A part that
      # sends a map other than the stored one (absent reading as {}) refuses, since a value edit never
      # writes metadata; ph_composer.records.update_metadata does.
      #
      # @rbs (RecordKind kind, Hash[String, untyped] before, Hash[String, untyped] after) -> void
      def keep_part_maps!(kind, before, after)
        kind.parts.each do |part|
          part.addressed_members(after).each do |part_ids, member|
            stored = part.find(before, part_ids)
            kept = stored.is_a?(Hash) ? stored["user_data"] : nil
            sent = member["user_data"]
            unless sent.nil? || sent == (kept || EMPTY_HASH)
              raise CodedError.new("params.invalid", "#{part.label} #{part_ids.join(' / ')} of #{kind.label} " \
                                                     "#{after['id']}: an edit keeps each part's user_data as " \
                                                     "stored; write it with ph_composer.records.update_metadata.")
            end

            kept.nil? ? member.delete("user_data") : member["user_data"] = DeepCopy.call(kept)
          end
        end
      end

      # Identity and metadata change only through their own arguments, never as a value.
      #
      # @rbs (RecordKind kind, Hash[String, untyped] values) -> void
      def check_value_keys!(kind, values)
        reserved = values.keys & RecordKind::RESERVED_KEYS
        return if reserved.empty?

        raise CodedError.new("params.invalid", "#{kind.label} values cannot set #{reserved.join(', ')}.")
      end

      # @rbs (RecordKind kind, Hash[String, untyped] record, Hash[String, untyped] expected_values) -> void
      def check_expected!(kind, record, expected_values)
        current = kind.without_retired_fields(record)
        changed = expected_values.keys.reject { |key| current[key] == expected_values[key] }
        return if changed.empty?

        raise CodedError.new("target.changed", "#{kind.label} #{record['id']} has changed since it was read " \
                                               "(#{changed.join(', ')}).", "fields" => changed)
      end

      # @rbs (Extension extension, Hash[String, untyped] envelope, String id) -> untyped
      def migrated_payload(extension, envelope, id)
        steps = envelope.fetch("schema_version")...extension.schema_version
        payload = steps.reduce(DeepCopy.call(envelope["payload"])) do |value, version|
          extension.migrations.fetch(version).call(value)
        end
        problems = extension.problems(payload)
        return payload if problems.empty?

        message = "#{extension.namespace} data on #{id} is not valid after migration: #{problems.first}."
        raise CodedError.new("extension.migration_failed", message, "findings" => problems)
      rescue *CONTRIBUTED_ERRORS => error
        raise if error.is_a?(CodedError)

        message = "#{extension.namespace} data on #{id} could not be migrated (#{error.class})."
        raise CodedError.new("extension.migration_failed", message)
      end

      # @rbs (RecordKind kind, ChangeSet change_set) -> Array[String]
      def reserved_ids(kind, change_set)
        ids(kind.id) + change_set.writes.select { |write| write.kind == kind.id }.map(&:id)
      end
    end
    # rubocop:enable Metrics/ClassLength
  end
end
