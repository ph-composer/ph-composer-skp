# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Records
    # A maintained extension's structured data on records (context/CONTRACTS.md, "Records and
    # extension data"). A record carries one envelope per namespace under `extension_data`:
    #
    #   {"example.review": {"schema_version": 2, "payload": {...},
    #    "references": [{"path": "$.checked_against", "target_kind": "example.part", "cardinality": "one"}],
    #    "export_relevance": "required"}}
    #
    # The envelope stores its own reference declarations and export relevance, so a record keeps
    # them even where the extension is not installed. Preserving a payload never implies it was
    # understood, validated or may be exported.
    class Extension
      RELEVANCE = %w[required local_only unknown].freeze #: Array[String]

      # How a record's envelope for one namespace stands against what is installed.
      #   understood   registered, stored at the current version, and its payload and reference
      #                declarations meet the installed contract
      #   invalid      registered and current, but the payload fails the installed validator or the
      #                envelope does not declare the installed references. Kept as stored; nothing
      #                that depends on it (copy, migration, export) may use it
      #   outdated     registered, stored at an older version that migrations can raise
      #   unsupported  a newer version than installed, or an envelope that cannot be read
      #   unavailable  no extension with this namespace is installed
      STATUSES = %w[understood invalid outdated unsupported unavailable].freeze #: Array[String]
      # The same, as discovery publishes it beside the installed extensions.
      STATUS_MEANINGS = {
        "understood" => "Installed, current, and the payload meets the installed contract.",
        "invalid" => "Installed and current, but the payload or its references fail the installed contract; " \
                     "kept as stored and never copied, migrated or exported.",
        "outdated" => "Stored at an older version the installed migrations can raise.",
        "unsupported" => "Stored at a newer version than installed, at an older one the installed migrations " \
                         "cannot raise, or not readable as an envelope.",
        "unavailable" => "No extension with this namespace is installed; the envelope is preserved as stored."
      }.freeze #: Hash[String, String]

      # @rbs!
      #   @validate: untyped
      #   @validate_stored: untyped

      attr_reader :namespace #: String
      attr_reader :schema_version #: Integer
      attr_reader :references #: Array[Hash[String, untyped]]
      attr_reader :export_relevance #: String
      attr_reader :copy #: Symbol
      attr_reader :migrations #: Hash[Integer, untyped]

      # `references` are the current version's declarations. `migrations` maps a version to
      # `->(payload) { payload_at_the_next_version }`. `validate` is `->(payload) { [finding, ...] }`.
      # `copy` is :remap (declared references follow a duplicated collection) or :refuse.
      #
      # @rbs (namespace: String, schema_version: Integer, ?references: Array[Hash[String | Symbol, untyped]],
      #       ?export_relevance: String, ?migrations: Hash[Integer, untyped], ?validate: untyped,
      #       ?validate_stored: untyped, ?copy: Symbol) -> void
      def initialize(namespace:, schema_version:, references: [], export_relevance: "unknown",
                     migrations: {}, validate: nil, validate_stored: nil, copy: :remap)
        @namespace = DeepCopy.frozen(namespace)
        @schema_version = schema_version
        @references = DeepCopy.frozen(references.map { |reference| DeepCopy.string_keys(reference) })
        @export_relevance = DeepCopy.frozen(export_relevance)
        @migrations = migrations.freeze
        @validate = validate
        @validate_stored = validate_stored
        @copy = copy
      end

      # What `describe` answers for this namespace: the installed contract only. A declaration carries a
      # validator, not a JSON Schema, so `payload_schema` is null rather than one inferred from data.
      #
      # @rbs () -> Hash[String, untyped]
      def descriptor
        { "namespace" => namespace, "schema_version" => schema_version, "references" => DeepCopy.call(references),
          "export_relevance" => export_relevance, "copy" => @copy.to_s, "migrates_from" => migrations.keys.sort,
          "payload_schema" => nil, "statuses" => STATUS_MEANINGS }
      end

      # @rbs (untyped payload) -> Array[String]
      def problems(payload)
        check_payload(payload, @validate)
      end

      # Validate an already-stored payload (allows retired fields when `validate_stored` is given).
      #
      # @rbs (untyped payload) -> Array[String]
      def stored_problems(payload)
        check_payload(payload, @validate_stored || @validate)
      end

      # Every reason a current-version envelope does not meet this installed contract. Empty means it is
      # understood. A validator that raises counts as a finding, never as a pass.
      #
      # @rbs (Hash[String, untyped] envelope) -> Array[String]
      def envelope_problems(envelope)
        canonical = ->(list) { list.map { |reference| CanonicalJson.generate(reference) }.sort } #: Proc
        empty_refs = [] #: Array[Hash[String, untyped]]
        declared = canonical.call(Array(envelope.fetch("references", empty_refs)))
        empty_errors = [] #: Array[String]
        found = declared == canonical.call(references) ? empty_errors : [
          "references differ from the installed declaration"
        ]
        found + stored_problems(envelope.fetch("payload"))
      rescue *CONTRIBUTED_ERRORS => error
        ["the installed validator failed (#{error.class})"]
      end

      # @rbs (untyped payload, untyped validator) -> Array[String]
      def check_payload(payload, validator)
        found = JsonValue.problems(payload)
        found.concat(Array(validator&.call(payload))) if found.empty?
        found
      end
      private :check_payload

      # A current-version envelope for `payload`, carrying this declaration's references.
      #
      # @rbs (untyped payload) -> Hash[String, untyped]
      def envelope(payload)
        {
          "schema_version" => schema_version, "payload" => payload,
          "references" => DeepCopy.call(references), "export_relevance" => export_relevance
        }
      end

      # The envelope's status given the installed extension for its namespace, or nil.
      #
      # @rbs (untyped envelope, Extension? installed) -> String
      def self.status(envelope, installed)
        return "unsupported" unless readable?(envelope) && envelope.is_a?(Hash)
        return "unavailable" unless installed

        version = envelope.fetch("schema_version") #: Integer
        if version == installed.schema_version
          return installed.envelope_problems(envelope).empty? ? "understood" : "invalid"
        end
        return "unsupported" if version > installed.schema_version

        migratable = (version...installed.schema_version).all? { |step| installed.migrations.key?(step) }
        migratable ? "outdated" : "unsupported"
      end

      # Whether the envelope's versioned shape can be read at all; only then are its declared
      # references usable.
      #
      # @rbs (untyped envelope) -> bool
      def self.readable?(envelope)
        return false unless envelope.is_a?(Hash) && envelope["schema_version"].is_a?(Integer)
        return false unless envelope.key?("payload")
        return false unless RELEVANCE.include?(envelope.fetch("export_relevance", "unknown"))

        empty_refs = [] #: Array[untyped]
        refs = Array(envelope.fetch("references", empty_refs)) #: Array[untyped]
        refs.all? do |reference|
          reference.is_a?(Hash) && reference["path"].to_s.start_with?("$.") &&
            reference["target_kind"].is_a?(String) && %w[one many].include?(reference["cardinality"])
        end
      end

      # The payload with every declared reference whose id is in `mapping` replaced by its counterpart.
      #
      # @rbs (untyped payload, Array[Hash[String, untyped]] references, Hash[String, String] mapping,
      #       ?reference_plan: ReferencePlan?, ?mapping_kind: String?) -> untyped
      def self.remap(payload, references, mapping, reference_plan: nil, mapping_kind: nil)
        references.reduce(DeepCopy.call(payload)) do |copy, reference|
          keys = reference.fetch("path").delete_prefix("$.").split(".")
          parent = keys[0...-1].reduce(copy) { |node, key| node.is_a?(Hash) ? node[key] : nil }
          leaf = keys.last
          next copy unless leaf && parent.is_a?(Hash) && parent.key?(leaf)

          typed_mapping = reference_mapping(mapping, reference, reference_plan, mapping_kind)
          current = parent[leaf]
          parent[leaf] =
            if current.is_a?(Array)
              current.map { |id| typed_mapping.fetch(id, id) }
            else
              typed_mapping.fetch(current, current)
            end
          copy
        end
      end

      # @rbs (Hash[String, String] mapping, Hash[String, untyped] reference,
      #       ReferencePlan? plan, String? mapping_kind) -> Hash[String, String]
      def self.reference_mapping(mapping, reference, plan, mapping_kind)
        empty = {} #: Hash[String, String]
        return reference.fetch("target_kind") == mapping_kind ? mapping : empty if mapping_kind
        return mapping unless plan

        targets = plan.entries.select { |entry| entry.kind == reference.fetch("target_kind") }
        ids = targets.map { |entry| entry.record.fetch("id") }
        mapping.select { |_source, copied| ids.include?(copied) }
      end
      private_class_method :reference_mapping

      # [[target_kind, id], ...] that every readable envelope in `record`'s extension_data declares it names, its
      # extension installed or not: what the incoming-reference scan reads beside the core references. A null
      # `references`, which `readable?` accepts, names nothing.
      #
      # @rbs (Hash[String, untyped] record) -> Array[[String, String]]
      def self.envelope_targets(record)
        empty_ext = {} #: Hash[String, untyped]
        empty_refs = [] #: Array[Hash[String, untyped]]
        ext_data = record.fetch("extension_data", empty_ext) #: Hash[String, untyped]
        ext_data.values.select { |envelope| readable?(envelope) }.flat_map do |envelope|
          referenced_ids(envelope.fetch("payload"), Array(envelope.fetch("references", empty_refs)))
        end
      end

      # The ids a payload's declared references name, as [target_kind, id] pairs.
      #
      # @rbs (untyped payload, Array[Hash[String, untyped]] references) -> Array[[String, String]]
      def self.referenced_ids(payload, references)
        references.flat_map do |reference|
          keys = reference.fetch("path").delete_prefix("$.").split(".")
          value = keys.reduce(payload) { |node, key| node.is_a?(Hash) ? node[key] : nil }
          kind = reference.fetch("target_kind") #: String
          ids = Array(value) #: Array[untyped]
          ids.compact.map { |id| [kind, id.to_s] }
        end
      end

      # Copy rules are shared by catalog records and entity-owned feature records. A copied
      # identity must not carry references whose meaning the installed extension cannot check.
      #
      # @rbs (Hash[String, untyped] data, Catalog catalog, String label, String id) -> void
      def self.check_copy_rules!(data, catalog, label, id)
        data.each do |namespace, envelope|
          installed = catalog.extension(namespace)
          status = status(envelope, installed)
          next if status == "understood" && installed && installed.copy == :remap

          Metadata.refuse_extension!(namespace, id, status) if status == "invalid"
          raise CodedError.new(
            "copy.rule_missing",
            "#{label} #{id} carries #{namespace} data (#{status}) that cannot be copied safely.",
            "id" => id, "namespace" => namespace, "status" => status
          )
        end
      end

      # Entity-owned records pass their Engine so declared references are checked before
      # a host operation opens. Catalog records validate staged references through Engine itself.
      #
      # @rbs (Hash[String, untyped] data, Catalog catalog, String label, String id, Hash[String, String] mapping,
      #       ?engine: Engine?, ?reference_plan: ReferencePlan?, ?mapping_kind: String?) -> Hash[String, untyped]
      def self.copy_data(data, catalog, label, id, mapping, engine: nil, reference_plan: nil, mapping_kind: nil)
        check_copy_rules!(data, catalog, label, id)
        empty_refs = [] #: Array[Hash[String, untyped]]
        copied = DeepCopy.call(data) #: Hash[String, untyped]
        copied.each_value do |envelope|
          envelope["payload"] = remap(envelope.fetch("payload"), envelope.fetch("references", empty_refs), mapping,
                                      :reference_plan => reference_plan, :mapping_kind => mapping_kind)
        end
        check_copy_rules!(copied, catalog, label, id)
        if engine
          copied.each_value do |envelope|
            referenced_ids(envelope.fetch("payload"),
                           envelope.fetch("references", empty_refs)).each do |target_kind, target_id|
              engine.resolve_reference(target_kind, target_id, :reference_plan => reference_plan)
            end
          end
        end
        copied
      end
    end
  end
end
