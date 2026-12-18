# frozen_string_literal: true
# rbs_inline: enabled

module PhComposer
  module Records
    # A record kind keeps its own copies of what it was declared with, so a contributor that edits a
    # Field, a Reference or a schema Hash after building the kind changes nothing the kind enforces.
    module Fields
      # A frozen copy of a declared Field or Reference whose schema and strings are its own.
      #
      # @rbs [T < Data] (T declaration) -> T
      def self.detached(declaration)
        raw = declaration #: untyped
        kwargs = raw.to_h.transform_values { |value| DeepCopy.frozen(value) } #: Hash[Symbol, untyped]
        copied = raw.class.new(**kwargs)
        copied.freeze
      end
    end

    # One stored value of a record kind, declared as a JSON Schema (core/json_schema.rb). A number
    # carries its SI unit as `x-unit`, and its key names the unit too: `length_mm`.
    #
    # @rbs skip
    Field = Data.define(:key, :schema, :required)

    # @rbs!
    #   class Field < Data
    #     attr_reader key: String
    #     attr_reader schema: Hash[String, untyped]
    #     attr_reader required: bool
    #     def self.new: (key: String, schema: Hash[String, untyped], ?required: bool) -> instance
    #     def with: (?key: String, ?schema: Hash[String, untyped], ?required: bool) -> instance
    #     def self.members: () -> [:key, :schema, :required]
    #     def members: () -> [:key, :schema, :required]
    #   end

    class Field
      # @rbs (key: String, schema: Hash[String, untyped], ?required: bool) -> void
      def initialize(key:, schema:, required: false)
        super(:key => key, :schema => schema, :required => required) # steep:ignore UnexpectedKeywordArgument
      end

      # @rbs () -> bool
      def reference?
        false
      end
    end

    # A field that names other records by id. `cardinality` is "one" (a string id) or "many" (a list
    # of ids). The engine checks that each target exists and remaps the ids when a duplicated
    # collection contains the target; nothing else about a string is ever read as a reference.
    #
    # @rbs skip
    Reference = Data.define(:key, :target_kind, :cardinality, :required)

    # @rbs!
    #   class Reference < Data
    #     attr_reader key: String
    #     attr_reader target_kind: String
    #     attr_reader cardinality: String
    #     attr_reader required: bool
    #     def self.new: (key: String, target_kind: String, cardinality: String, ?required: bool) -> instance
    #     def with: (?key: String, ?target_kind: String, ?cardinality: String, ?required: bool) -> instance
    #     def self.members: () -> [:key, :target_kind, :cardinality, :required]
    #     def members: () -> [:key, :target_kind, :cardinality, :required]
    #   end

    class Reference
      # @rbs (key: String, target_kind: String, cardinality: String, ?required: bool) -> void
      def initialize(key:, target_kind:, cardinality:, required: false)
        super(:key => key, :target_kind => target_kind, # steep:ignore UnexpectedKeywordArgument
              :cardinality => cardinality, :required => required) # steep:ignore UnexpectedKeywordArgument
      end

      # @rbs () -> bool
      def reference?
        true
      end

      # @rbs () -> Hash[String, untyped]
      def schema
        id = { "type" => "string", "description" => "Id of a #{target_kind} record." }
        cardinality == "many" ? { "type" => "array", "items" => id } : id
      end

      # The ids this field holds in `values`, as a list whatever the cardinality.
      #
      # @rbs (Hash[String, untyped] values) -> Array[String]
      def ids(values)
        leaf = key.split(".").last
        return [] unless leaf

        parents(values).flat_map { |parent| Array(parent[leaf]).compact }
      end

      # `values` with every id in `mapping` replaced by its counterpart; ids outside it are kept.
      #
      # @rbs (Hash[String, untyped] values, Hash[String, String] mapping) -> Hash[String, untyped]
      def remap(values, mapping)
        copy = DeepCopy.call(values) #: Hash[String, untyped]
        leaf = key.split(".").last
        return copy unless leaf

        parents(copy).each do |parent|
          next unless parent.key?(leaf)

          current = parent[leaf]
          parent[leaf] = current.is_a?(Array) ? current.map { |id|
                                                  mapping.fetch(id, id)
                                                } : mapping.fetch(current, current)
        end
        copy
      end

      # Registration checks the declaration against the shape, so a typo cannot make
      # an incoming reference invisible. Entity targets with an open schema retain
      # their existing validator-owned contract.
      #
      # @rbs (Hash[String, untyped] values_schema) -> Array[String]
      def declaration_problems(values_schema)
        unless key.is_a?(String) && /\A[a-z][a-z0-9_]*(\[\])?(\.[a-z][a-z0-9_]*(\[\])?)*\z/.match?(key)
          return ["reference key must be a dotted field path with optional [] array steps"]
        end
        return ["reference leaf must be a field; cardinality describes its ids"] if key.end_with?("[]")
        return ["reference cardinality must be one or many"] unless %w[one many].include?(cardinality)
        return [] unless values_schema.key?("properties")

        empty_hash = {} #: Hash[String, untyped]
        shape = values_schema #: Hash[String, untyped]?
        key.split(".").each do |part|
          array = part.end_with?("[]")
          name = array ? part[0...-2].to_s : part
          shape = shape&.fetch("properties", empty_hash)&.[](name)
          return ["reference #{key} is absent from the values schema"] unless shape
          next unless array

          return ["reference #{key} traverses a non-array field"] unless Array(shape["type"]).include?("array")

          shape = shape.fetch("items", empty_hash)
        end
        return ["reference #{key} is absent from the values schema"] unless shape

        types = Array(shape["type"]) - ["null"]
        expected = cardinality == "many" ? "array" : "string"
        return ["reference #{key} must name a #{expected} field"] unless types == [expected]
        return [] unless cardinality == "many"
        return [] if Array(shape.fetch("items", empty_hash)["type"]) == ["string"]

        ["reference #{key} must contain string ids"]
      end

      private

      # Dotted keys traverse objects; [] traverses every member of an array. Only the
      # declared leaf is a reference, never another string with the same value.
      #
      # @rbs (Hash[String, untyped] values) -> Array[Hash[String, untyped]]
      def parents(values)
        initial = [values] #: Array[untyped]
        parts = key.split(".")
        empty_parts = [] #: Array[String]
        parent_parts = parts[0...-1] || empty_parts
        reduced = parent_parts.reduce(initial) do |nodes, part|
          array = part.end_with?("[]")
          name = array ? part[0...-2].to_s : part
          nodes.flat_map do |node|
            empty_nodes = [] #: Array[untyped]
            next empty_nodes unless node.is_a?(Hash)

            child = node[name]
            array ? (child.is_a?(Array) ? child : empty_nodes) : [child]
          end
        end
        reduced.select { |node| node.is_a?(Hash) }
      end
    end

    # A nested object of a record kind that carries its own `user_data`: each member of an array of
    # objects reached by `path`, such as "layers[]", or "layers[].segments[]" for each Layer's
    # Layer-Segments. A member names itself by its "id", unique within its parent, so a part is addressed
    # by the id path from the record down: ["lyr_…"] for a Layer, ["lyr_…", "seg_…"] for one of its
    # Layer-Segments. Every shorter path is itself a declared part. A part carries no `extension_data`;
    # ph_composer.records.update_metadata writes its map (context/CONTRACTS.md, "Records and extension data").
    # @rbs skip
    Part = Data.define(:label, :path)

    # @rbs!
    #   class Part < Data
    #     attr_reader label: String
    #     attr_reader path: String
    #     def self.new: (label: String, path: String) -> instance
    #     def with: (?label: String, ?path: String) -> instance
    #     def self.members: () -> [:label, :path]
    #   end

    class Part
      # The array field names from the record down: ["layers", "segments"].
      #
      # @rbs () -> Array[String]
      def steps
        path.split(".").map { |step| step.chomp("[]") }
      end

      # The member `part_ids` names in `record`, as the object inside it, or nil when there is none.
      #
      # @rbs (Hash[String, untyped] record, Array[String] part_ids) -> Hash[String, untyped]?
      def find(record, part_ids)
        return nil unless part_ids.length == steps.length

        steps.zip(part_ids).reduce(record) do |node, (key, id)|
          members = node.is_a?(Hash) && key ? node[key] : nil
          found = members.is_a?(Array) ? members.find { |member| member.is_a?(Hash) && member["id"] == id } : nil
          break nil unless found.is_a?(Hash)

          found
        end
      end

      # Every member at this path in `record`, as the objects inside it.
      #
      # @rbs (Hash[String, untyped] record) -> Array[Hash[String, untyped]]
      def members(record)
        sibling_groups(record).flatten(1)
      end

      # Every member at this path in `record` as `[part_ids, member]`, `part_ids` being its id path from
      # the record down, as `find` takes it.
      #
      # @rbs (Hash[String, untyped] record) -> Array[[Array[String], Hash[String, untyped]]]
      def addressed_members(record)
        empty_ids = [] #: Array[String]
        empty_list = [] #: Array[untyped]
        initial = [[empty_ids, record]] #: Array[[Array[String], Hash[String, untyped]]]
        steps.reduce(initial) do |nodes, key|
          nodes.flat_map do |ids, node|
            list = node.is_a?(Hash) && node[key].is_a?(Array) ? node[key] : empty_list
            list.select { |member| member.is_a?(Hash) }.map { |member| [ids + [member["id"].to_s], member] }
          end
        end
      end

      # The members at this path in `record`, one list per parent, so ids can be checked within each.
      #
      # @rbs (Hash[String, untyped] record) -> Array[Array[Hash[String, untyped]]]
      def sibling_groups(record)
        initial = [record] #: Array[Hash[String, untyped]]
        empty_steps = [] #: Array[String]
        empty_raw = [] #: Array[untyped]
        parent_steps = steps[0...-1] || empty_steps
        parents = parent_steps.reduce(initial) do |nodes, key|
          nodes.flat_map do |node|
            raw = node.is_a?(Hash) && node[key].is_a?(Array) ? node[key] : empty_raw
            raw.select { |child| child.is_a?(Hash) }
          end
        end
        last_key = steps.last
        return [] unless last_key

        parents.select { |node| node.is_a?(Hash) && node[last_key].is_a?(Array) }
               .map { |node| node[last_key].select { |member| member.is_a?(Hash) } }
      end

      # Registration checks the path against the values schema and the kind's other parts, so a part a
      # typo hides, or one whose members cannot hold a map, refuses before anything is stored.
      #
      # @rbs (Hash[String, untyped] values_schema, Array[String] declared_paths) -> Array[String]
      def declaration_problems(values_schema, declared_paths)
        unless path.is_a?(String) && /\A[a-z][a-z0-9_]*\[\](\.[a-z][a-z0-9_]*\[\])*\z/.match?(path)
          return ["part path must be dotted array fields, each ending in []"]
        end

        empty_parts = [] #: Array[String]
        parent = (path.split(".")[0...-1] || empty_parts).join(".")
        unless parent.empty? || declared_paths.include?(parent)
          return ["part #{path} needs its parent #{parent} declared as a part"]
        end

        empty_hash = {} #: Hash[String, untyped]
        shape = steps.reduce(values_schema) do |node, key|
          field = node.fetch("properties", empty_hash)[key]
          break nil unless field && Array(field["type"]).include?("array")

          field.fetch("items", empty_hash)
        end
        properties = shape && shape["properties"]
        return ["part #{path} must name an array of objects in the values schema"] unless properties && shape
        return ["part #{path} members must declare id and user_data"] unless properties.key?("id") &&
                                                                             properties.key?("user_data")

        member_problems(shape)
      end

      # A part is addressed by a string id every member has, and its map is an object a member may lack,
      # since a member starts without one and an older record has none.
      #
      # @rbs (Hash[String, untyped] shape) -> Array[String]
      def member_problems(shape)
        required = Array(shape["required"])
        problems = [] #: Array[String]
        unless Array(shape.dig("properties", "id", "type")) == ["string"] && required.include?("id")
          problems << "part #{path} members must require a string id"
        end
        unless Array(shape.dig("properties", "user_data", "type")) == ["object"] && !required.include?("user_data")
          problems << "part #{path} members must take user_data as an optional object"
        end
        problems
      end
    end
  end
end
