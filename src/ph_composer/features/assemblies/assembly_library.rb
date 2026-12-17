# frozen_string_literal: true

require "digest"

module PhComposer
  module Assemblies
    # The `assemblies` library kind (docs/LIBRARY_FILE_FORMAT.md), through the neutral library coordinator as
    # Programs are. A wire row holds the Assembly's authored values, less its colour and photos. Its Layers and
    # Layer-Segments carry the library's own ids, and each Segment names its Material by record id in the
    # `materials` kind of the same library, declared as its dependencies, so a copy brings its Materials
    # (context/CONTRACTS.md, "Library dependencies"). Mapping gives each part a local id: one already in the
    # local form is kept, any other becomes the prefix and the first 12 hex digits of its SHA-256, so the same
    # library part maps to the same local part every time. Rows carry no user_data; a replacement keeps the map
    # of each part whose id stays (Records::Engine#propose_update).
    module AssemblyLibrary
      NAME = "#{FEATURE_ID}.library_assemblies"
      FIELDS = %w[name type orientation exterior_condition ventilated_cladding layers air_barrier notes
                  datasheet_links].freeze
      # The fields a row may leave out and a local record may not hold. Absent, they stay absent.
      OPTIONAL = %w[type exterior_condition].freeze

      module_function

      # A library part's id as a local one: kept when already in the local form, otherwise worked out from it.
      def local_part_id(prefix, id)
        Records::Identity.pattern(prefix).match?(id) ? id : "#{prefix}_#{Digest::SHA256.hexdigest(id)[0, 12]}"
      end

      def map(row)
        values = { "orientation" => "first_layer_outside", "ventilated_cladding" => false, "air_barrier" => nil,
                   "notes" => "", "datasheet_links" => [] }.merge(DeepCopy.call(row.slice(*FIELDS)))
        values["name"] = values.fetch("name", "").strip
        values["layers"] = Array(values["layers"]).map { |layer| mapped_layer(layer) }
        barrier = values["air_barrier"]
        if barrier.is_a?(Hash) && barrier["layer_id"].is_a?(String)
          values["air_barrier"] = barrier.merge("layer_id" => local_part_id("lyr", barrier["layer_id"]))
        end
        problems = JsonSchema.validate(values, schema)
        problems = semantic_problems(values) if problems.empty?
        unless problems.empty?
          raise CodedError.new("library.row_semantic_invalid", "The library row violates the Assembly value " \
                                                               "contract: #{problems.first}")
        end

        values
      end

      def mapped_layer(layer)
        return layer unless layer.is_a?(Hash)

        segments = Array(layer["segments"]).map do |segment|
          next segment unless segment.is_a?(Hash)

          segment.except("user_data").merge("id" => part_id("seg", segment["id"]),
                                            "width_mm" => float(segment["width_mm"]),
                                            "steel_stud_spacing_mm" => float(segment["steel_stud_spacing_mm"]))
        end
        layer.except("user_data").merge("id" => part_id("lyr", layer["id"]),
                                        "thickness_mm" => float(layer["thickness_mm"]), "segments" => segments)
      end

      def part_id(prefix, id)
        id.is_a?(String) && !id.empty? ? local_part_id(prefix, id) : id
      end

      def float(value)
        value.is_a?(Numeric) ? value.to_f : value
      end

      # The Assembly kind's own rules, with each Segment's Material set aside: a mapped row names Materials by
      # library record id until its copy names the local ones. A part id repeated within its list refuses too.
      def semantic_problems(values)
        layers = values.fetch("layers")
        detached = layers.map do |layer|
          layer.merge("segments" => layer.fetch("segments").map { |segment| segment.merge("material_id" => nil) })
        end
        found = Assembly::Schema.problems(values.merge("layers" => detached))
        found << "Layer ids must be unique." unless unique?(layers)
        found << "Layer-Segment ids must be unique within their Layer." unless layers.all? do |layer|
          unique?(layer.fetch("segments"))
        end
        found
      end

      def unique?(rows)
        ids = rows.map { |row| row.fetch("id") }
        ids.uniq.length == ids.length
      end

      def reverse(record)
        map(record).merge("id" => record.fetch("id"))
      end

      def fingerprint(values)
        normalized = map(values)
        CanonicalJson.digest(FIELDS.map { |field| [field, normalized[field]] })
      end

      # The mapped values: the Assembly's fields, with Layers in the local form and each Segment's Material any
      # record id, the library's or a local one.
      def schema
        properties = Assembly::Schema::KIND.values_schema.fetch("properties").slice(*FIELDS)
        properties["layers"] = Assembly::Schema.library_layers(:local => true)
        SchemaShapes.object(properties, :optional => OPTIONAL)
      end

      def wire_schema
        properties = Assembly::Schema::KIND.values_schema.fetch("properties").slice(*FIELDS)
        properties["layers"] = Assembly::Schema.library_layers
        properties["air_barrier"] = Assembly::Schema::LIBRARY_AIR_BARRIER
        properties["id"] = { "type" => "string", "minLength" => 1 }
        SchemaShapes.object(properties, :optional => FIELDS - %w[name layers])
      end

      # The Materials the Assembly's Segments name, once each.
      def materials(mapped)
        mapped.fetch("layers").flat_map { |layer| layer.fetch("segments").map { |row| row["material_id"] } }
              .compact.uniq.map { |id| { "kind" => "materials", "id" => id } }
      end

      def remap(mapped, ids)
        table = ids.fetch("materials", {})
        mapped.fetch("layers").each do |layer|
          layer.fetch("segments").each do |segment|
            segment["material_id"] = table.fetch(segment["material_id"]) if table.key?(segment["material_id"])
          end
        end
        mapped
      end

      def callback(params, result, refuses:, &handler)
        Declarations::LibraryCallback.new(:params => params, :result => result, :refuses => refuses,
                                          :handler => handler)
      end

      def local_read
        expected = Assembly::Schema::KIND.descriptor.patch_schema
        expected["properties"] = expected.fetch("properties").slice(*FIELDS)
        row = Shapes.object({ "id" => Shapes::TEXT, "mapped" => schema, "expected_values" => expected,
                              "source" => Assembly::Schema::KIND.values_schema.fetch("properties").fetch("source") },
                            :optional => ["source"])
        callback(Shapes::NONE, Shapes.list(row),
                 :refuses => %w[record.unreadable library.row_semantic_invalid]) do |request, _proposal|
          Definitions.records(request, ASSEMBLY_KIND).map do |record|
            projection = { "id" => record.fetch("id"), "mapped" => map(record),
                           "expected_values" => DeepCopy.call(record.slice(*FIELDS)) }
            projection["source"] = DeepCopy.call(record["source"]) if record.key?("source")
            projection
          end
        end
      end

      def create
        params = Shapes.create(Assembly::Schema::KIND)
        callback(params, Shapes::RESULT, :refuses => Refuses::CREATE) do |request, proposal|
          Assembly::Operations.create(request, proposal, :values => request.params.fetch("values"),
                                                         :user_data => request.params["user_data"])
        end
      end

      # Whole Layers replace the stored ones; a field the row leaves out stays as it is (supplied).
      def replace
        params = Shapes.update(Assembly::Schema::KIND, FIELDS + ["source"])
        callback(params, Shapes::RESULT, :refuses => Refuses::EDIT) do |request, proposal|
          Assembly::Operations.replace(request, proposal, :id => request.params.fetch("id"),
                                                          :values => supplied(request.params.fetch("values")),
                                                          :expected_values => request.params.fetch("expected_values"))
        end
      end

      # The mapped `values` the library row itself gave, as its copied snapshot holds them, with that `source`: a
      # default `map` filled in for a missing field never replaces the local value.
      def supplied(values)
        values.slice(*values.fetch("source").fetch("snapshot").keys, "source")
      end

      def install(feature)
        adapter = Declarations::LibraryAdapter.new(
          :wire_kind => "assemblies", :wire_version => 1, :fingerprint_version => 1, :wire_schema => wire_schema,
          :mapped_schema => schema, :fingerprint_fields => FIELDS, :map => method(:map), :reverse => method(:reverse),
          :fingerprint => method(:fingerprint), :display_label => ->(mapped) { mapped.fetch("name") },
          :local_read => local_read, :create => create, :replace => replace, :assign => nil,
          :dependencies => Declarations::LibraryDependencies.new(:kinds => ["materials"], :list => method(:materials),
                                                                 :remap => method(:remap))
        )
        feature.library_kind(NAME, :contract_version => 1, :record_kind => ASSEMBLY_KIND, :adapter => adapter)
      end
    end
  end
end
