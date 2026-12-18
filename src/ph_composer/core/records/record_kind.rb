# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Records
    # A stored record kind: its id, schema version, id prefix and fields. Validation here is pure: it
    # reads explicit values and never touches SketchUp, so a kind's rules run in any test.
    #
    # A stored record is flat JSON:
    #
    #   {"id": "exp_Ab12Cd34Ef56", "schema_version": 1, "label": "Sill", "length_mm": 1200.0,
    #    "definition_id": "exd_...", "user_data": {...}, "extension_data": {...}}
    #
    # `user_data` is JSON-compatible metadata under contributor namespaces, preserved and never
    # interpreted (context/EXTENSIBILITY.md). `extension_data` holds versioned payloads that
    # registered extensions own (extension.rb). Both are optional; absent reads as empty.
    class RecordKind
      RESERVED_KEYS = %w[id schema_version user_data extension_data].freeze #: Array[String]
      HOMES = %i[model version].freeze #: Array[Symbol]

      # @rbs!
      #   @nested_references: Array[Reference]
      #   @validate: untyped
      #   @id_pattern: Regexp
      #   @owner_writes_metadata: bool

      attr_reader :id #: String
      attr_reader :label #: String
      attr_reader :schema_version #: Integer
      attr_reader :id_prefix #: String
      attr_reader :fields #: Array[Field | Reference]
      attr_reader :retired_fields #: Array[String]
      attr_reader :store #: DictionaryStore
      attr_reader :parts #: Array[Part]
      attr_reader :metadata_follow_up #: untyped
      attr_reader :home #: Symbol

      # `validate`, when given, is `->(values) { [finding, ...] }` for rules a schema cannot express. The kind
      # keeps frozen copies of its id, label, prefix and fields; `validate`, `store` and `metadata_follow_up`
      # are kept as given.
      #
      # `owner_writes_metadata` is true for an internal kind no script annotates, such as Zone option
      # settings: ph_composer.records.update_metadata refuses it as target.wrong_kind.
      #
      # `metadata_follow_up`, when given, is `->(request, proposal) { ... }`, for a kind whose owner keeps
      # copies of its records elsewhere, such as Zone options copied into each Zone's evidence. After
      # ph_composer.records.update_metadata stages a batch that changes a record of the kind, it calls the
      # follow-up once with the operation's request and proposal; the follow-up reads the staged records
      # through the proposal, adds the owner's dependent steps to it, or refuses the whole batch. Kinds that
      # share one follow-up object are followed up once per batch. The kind itself never calls it.
      #
      # `parts` are the Records::Part declarations of nested objects that carry their own `user_data`, such as
      # an Assembly's Layers and Layer-Segments; the kind validates each part's map as it does the record's.
      #
      # @rbs (id: String, label: String, schema_version: Integer, id_prefix: String, fields: Array[Field | Reference],
      #       ?retired_fields: Array[String], ?validate: untyped, ?store: DictionaryStore?,
      #       ?references: Array[Reference], ?owner_writes_metadata: bool, ?metadata_follow_up: untyped,
      #       ?parts: Array[Part], ?home: Symbol) -> void
      def initialize(id:, label:, schema_version:, id_prefix:, fields:, retired_fields: [], validate: nil, store: nil,
                     references: [], owner_writes_metadata: false, metadata_follow_up: nil, parts: [], home: :model)
        @id = DeepCopy.frozen(id)
        @label = DeepCopy.frozen(label)
        @schema_version = schema_version
        @id_prefix = DeepCopy.frozen(id_prefix)
        @fields = fields.map { |field| Fields.detached(field) }.freeze
        @retired_fields = retired_fields.map { |key| DeepCopy.frozen(key) }.freeze
        @nested_references = references.map { |reference| Fields.detached(reference) }.freeze
        @validate = validate
        @store = store || DictionaryStore.new(id)
        @id_pattern = Identity.pattern(id_prefix)
        @owner_writes_metadata = owner_writes_metadata
        @metadata_follow_up = metadata_follow_up
        @parts = parts.map { |part| Fields.detached(part) }.freeze
        @home = home
      end

      # @rbs () -> bool
      def owner_writes_metadata?
        @owner_writes_metadata
      end

      # @rbs () -> Array[Reference]
      def references
        refs = [] #: Array[Reference]
        @fields.each { |entry| refs << entry if entry.is_a?(Reference) }
        refs + @nested_references
      end

      # @rbs (String key) -> (Field | Reference | nil)
      def field(key)
        fields.find { |field| field.key == key }
      end

      # The JSON Schema of this kind's values, published by discovery and used for validation.
      #
      # @rbs () -> Hash[String, untyped]
      def values_schema
        properties = {} #: Hash[String, untyped]
        fields.each { |field| properties[field.key] = field.schema }
        {
          "type" => "object",
          "additionalProperties" => false,
          "required" => fields.select(&:required).map(&:key),
          "properties" => properties
        }
      end

      # @rbs () -> Descriptor
      def descriptor
        Descriptor.new(:kind => id, :label => label, :schema_version => schema_version,
                       :values_schema => values_schema, :references => references, :parts => parts,
                       :home => home.to_s)
      end

      # Every reason a `parts` declaration does not fit this kind's values schema, for registration.
      #
      # @rbs () -> Array[String]
      def part_declaration_problems
        paths = parts.map(&:path)
        parts.flat_map { |part| part.declaration_problems(values_schema, paths) }
      end

      # Why `metadata_follow_up` cannot serve, for registration: empty when it is absent or callable.
      #
      # @rbs () -> Array[String]
      def follow_up_problems
        return [] if @metadata_follow_up.nil? || @metadata_follow_up.respond_to?(:call)

        ["metadata_follow_up must be callable"]
      end

      # [part, member] for the part `part_ids` names in `record`, the member being the object inside
      # `record`; nil when no declared part has a member at that id path.
      #
      # @rbs (Hash[String, untyped] record, Array[String] part_ids) -> [Part, Hash[String, untyped]]?
      def part(record, part_ids)
        parts.each do |part|
          member = part.find(record, part_ids)
          return [part, member] if member
        end
        nil
      end

      # [[target_kind, id], ...] for every core reference `record` holds (Descriptor#referenced_targets
      # answers the same for an entity-owned target).
      #
      # @rbs (Hash[String, untyped] record) -> Array[[String, String]]
      def referenced_targets(record)
        references.flat_map { |reference| reference.ids(record).map { |id| [reference.target_kind, id] } }
      end

      # @rbs (Hash[String, untyped] record) -> Hash[String, untyped]
      def without_retired_fields(record)
        return record if retired_fields.empty? || !record.is_a?(Hash)

        cleaned = record.reject { |key, _value| retired_fields.include?(key) }
        source = cleaned["source"]
        if source.is_a?(Hash) && source["snapshot"].is_a?(Hash)
          snapshot = source["snapshot"] #: Hash[String, untyped]
          cleaned["source"] = source.merge(
            "snapshot" => snapshot.reject { |key, _value| retired_fields.include?(key) }
          )
        end
        cleaned
      end

      # @rbs (Hash[String, untyped] record) -> Hash[String, untyped]
      def values(record)
        without_retired_fields(record).reject { |key, _value| RESERVED_KEYS.include?(key) }
      end

      # @rbs (Hash[String, untyped] record) -> Hash[String, untyped]
      def raw_values(record)
        record.reject { |key, _value| RESERVED_KEYS.include?(key) }
      end

      # Validate an already-stored record (tolerates retired fields omitted by `without_retired_fields`).
      #
      # @rbs (Hash[String, untyped] record) -> Array[String]
      def stored_problems(record)
        problems(without_retired_fields(record))
      end

      # Every reason `record` is not a valid stored record of this kind. Empty means it may be written.
      #
      # @rbs (untyped record) -> Array[String]
      def problems(record)
        return ["#{label} record must be a JSON object"] unless record.is_a?(Hash)

        found = [] #: Array[String]
        found << "#{label} id #{record['id'].inspect} is invalid" unless @id_pattern.match?(record["id"].to_s)
        unless record["schema_version"] == schema_version
          found << "#{label} #{record['id']} uses schema version #{record['schema_version'].inspect}, " \
                   "not #{schema_version}"
        end
        unfiltered = raw_values(record)
        found.concat(JsonSchema.validate(unfiltered, values_schema))
        found.concat(metadata_problems(record))
        found.concat(Array(@validate&.call(unfiltered))) if found.empty?
        found
      end

      private

      # @rbs (Hash[String, untyped] record) -> Array[String]
      def metadata_problems(record)
        found = [] #: Array[String]
        %w[user_data extension_data].each do |key|
          next unless record.key?(key)

          found.concat(map_problems(record[key], key))
        end
        parts.each { |part| found.concat(part_problems(part, record)) }
        found
      end

      # A part's members are named by an id unique within their parent, and any map they carry is plain JSON.
      #
      # @rbs (Part part, Hash[String, untyped] record) -> Array[String]
      def part_problems(part, record)
        parent = parts.find { |candidate| part.path.start_with?("#{candidate.path}.") }&.label || label
        found = [] #: Array[String]
        part.sibling_groups(record).each do |members|
          ids = members.map { |member| member["id"] }
          found << "#{part.label} ids must be unique within their #{parent}." unless ids.uniq.length == ids.length
          members.select { |member| member.key?("user_data") }.each do |member|
            found.concat(map_problems(member["user_data"], "#{part.label} #{member['id']} user_data"))
          end
        end
        found
      end

      # @rbs (untyped value, String name) -> Array[String]
      def map_problems(value, name)
        found = [] #: Array[String]
        found << "#{name} must be a JSON object" unless value.is_a?(Hash)
        found.concat(JsonValue.problems(value).map { |problem| "#{name} #{problem}" })
      end
    end
  end
end
