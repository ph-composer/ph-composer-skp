# frozen_string_literal: true

require_relative "library_assignment"
require_relative "library_imports"
require_relative "type_library"

module PhComposer
  module Windows
    # The three product kinds use their authored SI fields only. Provider transport, metadata and
    # attribution are excluded from semantic mapping; the shared coordinator owns copy provenance.
    module LibraryKinds
      module_function

      def install(feature)
        Products::KINDS.each_key do |collection|
          adapter = ProductAdapter.new(collection)
          feature.library_kind("#{FEATURE_ID}.library_#{collection}",
                               :contract_version => 1,
                               :record_kind => adapter.kind.id, :adapter => adapter.declaration)
        end
        TypeLibrary.install(feature)
      end

      class ProductAdapter
        attr_reader :kind, :fields

        def initialize(collection)
          @collection = collection
          @kind = Products::KINDS.fetch(collection)
          @fields = kind.values_schema.fetch("properties").keys - ["source"]
          @numbers = Products.number_keys(collection)
        end

        def map(row)
          values = Products.defaults(@collection, DeepCopy.call(row.slice(*fields))).slice(*fields)
          @numbers.each { |key| values[key] = values[key].nil? ? nil : values[key].to_f }
          values["color"] = values.fetch("color").downcase if values.key?("color")
          unless Fields.problems(values).empty? && JsonSchema.validate(values, schema).empty?
            raise CodedError.new("library.row_semantic_invalid",
                                 "The library row violates the Window product contract.")
          end
          values
        end

        # A Psi-Install Type row says whether it is its library's default installation; an export says it is not.
        def reverse(record)
          row = map(record).merge("id" => record.fetch("id"))
          @collection == "psi_install_types" ? row.merge("is_default" => false) : row
        end

        # A blank optional number is left out, so a product copied before the field existed keeps its fingerprint.
        def fingerprint(values)
          normalized = map(values)
          given = fields.reject { |key| normalized.fetch(key).nil? && Products.optional_number?(@collection, key) }
          CanonicalJson.digest(given.map { |key| [key, normalized.fetch(key)] })
        end

        def schema
          kind.values_schema.tap do |shape|
            shape["properties"] = shape.fetch("properties").slice(*fields)
            shape["required"] = fields
          end
        end

        # A Psi-Install Type row may say it is its library's default installation: `is_default`, read beside the
        # mapped values and never part of them or the fingerprint.
        def wire_schema
          schema.tap do |shape|
            shape.fetch("properties")["id"] = { "type" => "string", "minLength" => 1 }
            shape.fetch("properties")["is_default"] = { "type" => "boolean" } if @collection == "psi_install_types"
            shape["required"] = %w[id name]
          end
        end

        def callback(params, result, refuses:, &handler)
          Declarations::LibraryCallback.new(:params => params, :result => result, :refuses => refuses,
                                            :handler => handler)
        end

        def local_read
          expected = kind.descriptor.patch_schema
          expected["properties"] = expected.fetch("properties").slice(*fields)
          row = Shapes.object({ "id" => Shapes::TEXT, "mapped" => schema, "expected_values" => expected,
                                "source" => kind.values_schema.fetch("properties").fetch("source") },
                              :optional => ["source"])
          callback(Shapes::NONE, Shapes.list(row),
                   :refuses => %w[record.unreadable library.row_semantic_invalid]) do |request, _proposal|
            Definitions.records(request, kind).map do |record|
              projection = { "id" => record.fetch("id"), "mapped" => map(record),
                             "expected_values" => DeepCopy.call(record.slice(*fields)) }
              projection["source"] = DeepCopy.call(record["source"]) if record.key?("source")
              projection
            end
          end
        end

        # Only the fields the library row gave are written, with the copy's `source`: a default `map` fills in for a
        # missing field never replaces the local value.
        def replace
          params = Shapes.update(kind)
          params.fetch("properties").fetch("values").fetch("properties")["source"] =
            kind.values_schema.fetch("properties").fetch("source")
          callback(params, Shapes::RESULT, :refuses => Refuses::EDIT) do |request, proposal|
            values = request.params.fetch("values")
            Authoring.update_product(request, proposal, @collection,
                                     :id => request.params.fetch("id"),
                                     :values => supplied(values),
                                     :expected_values => request.params.fetch("expected_values"))
          end
        end

        # The values a library row gave, as its copied snapshot holds them, with that `source`; values without one
        # are written whole.
        def supplied(values)
          snapshot = values.dig("source", "snapshot")
          snapshot.is_a?(Hash) ? values.slice(*snapshot.keys, "source") : values
        end

        def declaration
          Declarations::LibraryAdapter.new(
            :wire_kind => @collection, :wire_version => 1, :fingerprint_version => 1, :wire_schema => wire_schema,
            :mapped_schema => schema, :fingerprint_fields => fields, :map => method(:map), :reverse => method(:reverse),
            :fingerprint => method(:fingerprint), :display_label => ->(mapped) { mapped.fetch("name") },
            :local_read => local_read,
            :create => callback(Shapes.create(kind), Shapes::RESULT, :refuses => Refuses::WRITE) do |request, proposal|
              Authoring.create_product(request, proposal, @collection, :values => request.params.fetch("values"),
                                                                       :user_data => request.params["user_data"])
            end,
            :replace => replace, :assign => LibraryAssignment.callback(@collection)
          )
        end
      end
    end
  end
end
