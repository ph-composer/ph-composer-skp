# frozen_string_literal: true

require "digest"

module PhComposer
  module Windows
    # The `window_types` library kind (docs/LIBRARY_FILE_FORMAT.md), through the neutral library coordinator as
    # Programs are. A wire row holds the Window Type's authored values, less its product photos. Its elements carry
    # the library's own ids, and each names its Glazing, Frames and Psi-Install Types by record id in the
    # `glazings`, `frames` and `psi_install_types` kinds of the same library, declared as its dependencies, so a
    # copy brings them (context/CONTRACTS.md, "Library dependencies"). Mapping gives each element a local id: one
    # already in the local form is kept, any other becomes `wel_` and the first 12 hex digits of its SHA-256. A row
    # with no `install_depth_m` maps without one, and a replacement leaves the local depth as it is. A copy and a
    # replacement go through the Window Type actions' operations, so placed Windows follow (Authoring).
    module TypeLibrary
      NAME = "#{FEATURE_ID}.library_window_types"
      FIELDS = %w[name rows_m columns_m elements install_depth_m notes datasheet_links].freeze
      # Each element slot that names a product, by the wire kind it names.
      PRODUCT_KINDS = { "glazing_id" => "glazings", "frames" => "frames", "installs" => "psi_install_types" }.freeze

      module_function

      # A library element's id as a local one: kept when already in the local form, otherwise worked out from it.
      def local_element_id(id)
        Records::Identity.pattern("wel").match?(id) ? id : "wel_#{Digest::SHA256.hexdigest(id)[0, 12]}"
      end

      def map(row)
        values = { "notes" => "", "datasheet_links" => [] }.merge(DeepCopy.call(row.slice(*FIELDS)))
        values["name"] = values.fetch("name", "").strip
        %w[rows_m columns_m].each { |key| values[key] = Array(values[key]).map { |band| float(band) } }
        values["install_depth_m"] = float(values["install_depth_m"]) if values.key?("install_depth_m")
        values["elements"] = Array(values["elements"]).map do |element|
          next element unless element.is_a?(Hash)

          id = element["id"]
          exported_as(element.except("user_data"))
            .merge("id" => id.is_a?(String) && !id.empty? ? local_element_id(id) : id)
        end
        problems = JsonSchema.validate(values, schema)
        problems = semantic_problems(values) if problems.empty?
        unless problems.empty?
          raise CodedError.new("library.row_semantic_invalid", "The library row violates the Window Type value " \
                                                               "contract: #{problems.first}")
        end

        values
      end

      # An element's Export as and opaque U-values, its numbers as floats and its defaults left out
      # (ElementExport.canonical), so a row written before elements had them, or one that spells the defaults out,
      # compares and fingerprints as it always did.
      def exported_as(element)
        opaque = element["opaque"]
        element = element.merge("opaque" => opaque.transform_values { |value| float(value) }) if opaque.is_a?(Hash)
        ElementExport.canonical(element)
      end

      def float(value)
        value.is_a?(Numeric) ? value.to_f : value
      end

      # The Window Type kind's own rules: a layout that tiles its grid once, with unique element ids. Edge
      # installations are not checked: `map` also reads local Types and exports them, and a stored Type may hold a
      # partly shared edge, which its export preflight reports (window_type.partial_shared_edge).
      def semantic_problems(values)
        found = Fields.problems(values) + Types.layout_problems(values)
        ids = values.fetch("elements").map { |element| element.fetch("id") }
        found << "Element ids must be unique." unless ids.uniq.length == ids.length
        found
      end

      def reverse(record)
        map(record).merge("id" => record.fetch("id"))
      end

      def fingerprint(values)
        normalized = map(values)
        CanonicalJson.digest(FIELDS.map { |field| [field, normalized[field]] })
      end

      def schema
        properties = Types::KIND.values_schema.fetch("properties").slice(*FIELDS)
        properties["elements"] = elements
        SchemaShapes.object(properties, :optional => ["install_depth_m"])
      end

      def wire_schema
        shape = schema
        shape.fetch("properties")["id"] = { "type" => "string", "minLength" => 1 }
        shape["required"] = %w[id name rows_m columns_m elements]
        shape
      end

      # Elements as a row writes them: every field of a stored element but its user_data, each product id null or
      # nonblank, as a dependency needs it. `export_as` and `opaque` are optional.
      def elements
        element = DeepCopy.call(Types::ELEMENT)
        properties = element.fetch("properties")
        properties.delete("user_data")
        element["required"] = element.fetch("required", []) - ["user_data"]
        product = SchemaShapes::LIBRARY_ID
        properties["glazing_id"] = product
        %w[frames installs].each do |slot|
          properties[slot] = SchemaShapes.object(Types::SIDES.to_h { |side| [side, product] })
        end
        { "type" => "array", "minItems" => 1, "items" => element }
      end

      # The products the Type's elements name, once each.
      def products(mapped)
        mapped.fetch("elements").flat_map do |element|
          PRODUCT_KINDS.flat_map do |slot, kind|
            value = element[slot]
            ids = value.is_a?(Hash) ? value.values : [value]
            ids.compact.map { |id| { "kind" => kind, "id" => id } }
          end
        end.uniq
      end

      def remap(mapped, ids)
        mapped.fetch("elements").each do |element|
          PRODUCT_KINDS.each do |slot, kind|
            table = ids.fetch(kind, {})
            value = element[slot]
            if value.is_a?(Hash)
              value.transform_values! { |id| table.fetch(id, id) }
            elsif table.key?(value)
              element[slot] = table.fetch(value)
            end
          end
        end
        mapped
      end

      def callback(params, result, refuses:, &handler)
        Declarations::LibraryCallback.new(:params => params, :result => result, :refuses => refuses,
                                          :handler => handler)
      end

      def local_read
        expected = Types::KIND.descriptor.patch_schema
        expected["properties"] = expected.fetch("properties").slice(*FIELDS)
        row = Shapes.object({ "id" => Shapes::TEXT, "mapped" => schema, "expected_values" => expected,
                              "source" => Types::KIND.values_schema.fetch("properties").fetch("source") },
                            :optional => ["source"])
        callback(Shapes::NONE, Shapes.list(row),
                 :refuses => %w[record.unreadable library.row_semantic_invalid]) do |request, _proposal|
          Definitions.records(request, Types::KIND).map do |record|
            projection = { "id" => record.fetch("id"), "mapped" => map(record),
                           "expected_values" => DeepCopy.call(record.slice(*FIELDS)) }
            projection["source"] = DeepCopy.call(record["source"]) if record.key?("source")
            projection
          end
        end
      end

      def create
        callback(Shapes.create(Types::KIND), Shapes::RESULT, :refuses => Refuses::WRITE) do |request, proposal|
          Authoring.create_type(request, proposal, :values => request.params.fetch("values"),
                                                   :user_data => request.params["user_data"])
        end
      end

      # The Type edit the Builder makes, so its placed Windows follow; a field the row leaves out stays (supplied).
      def replace
        params = Shapes.update(Types::KIND)
        params.fetch("properties").fetch("values").fetch("properties")["source"] =
          Types::KIND.values_schema.fetch("properties").fetch("source")
        callback(params, Shapes::TYPE_RESULT, :refuses => Refuses::TYPE_EDIT) do |request, proposal|
          value = Authoring.update_type(request, proposal, :id => request.params.fetch("id"),
                                                           :values => supplied(request.params.fetch("values")),
                                                           :expected_values => request.params.fetch("expected_values"))
          one_redrawn_type!(proposal)
          value
        end
      end

      # One proposal cannot yet redraw the placed Windows of two Types when either is resized or exports an element
      # as something else: each change guards every placed Window, so the first trips the second. An import with two
      # such changes is refused here.
      def one_redrawn_type!(proposal)
        changes = proposal.steps.grep(Units::TypeChangeStep).select(&:needed?)
        return unless changes.length > 1 && changes.any?(&:redraws?)

        raise CodedError.new("validation.failed", "Import one Window Type with a new size or Export as at a time.")
      end

      # The mapped `values` the library row itself gave, as its copied snapshot holds them, with that `source`: a
      # default `map` filled in for a missing field never replaces the local value.
      def supplied(values)
        values.slice(*values.fetch("source").fetch("snapshot").keys, "source")
      end

      def install(feature)
        adapter = Declarations::LibraryAdapter.new(
          :wire_kind => "window_types", :wire_version => 1, :fingerprint_version => 1, :wire_schema => wire_schema,
          :mapped_schema => schema, :fingerprint_fields => FIELDS, :map => method(:map), :reverse => method(:reverse),
          :fingerprint => method(:fingerprint), :display_label => ->(mapped) { mapped.fetch("name") },
          :local_read => local_read, :create => create, :replace => replace, :assign => nil,
          :dependencies => Declarations::LibraryDependencies.new(:kinds => PRODUCT_KINDS.values,
                                                                 :list => method(:products), :remap => method(:remap))
        )
        feature.library_kind(NAME, :contract_version => 1, :record_kind => TYPE_KIND, :adapter => adapter)
      end
    end
  end
end
