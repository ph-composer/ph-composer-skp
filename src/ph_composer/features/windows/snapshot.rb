# frozen_string_literal: true

module PhComposer
  module Windows
    # One detached inventory projection, with authored storage kept distinct from effective defaults.
    module Snapshot
      module_function

      # Every readable record of `kind`, in id order; an unreadable one is skipped, so a context menu
      # or Colour-by mode built from them keeps working around it.
      def readable(engine, kind)
        DefinitionLists.read(engine, kind.id, engine.ids(kind.id).sort).first
      end

      # The list query's page or the all query's whole inventory, each row as the block builds it.
      def rows(request, query, kind, paged, &row)
        paged ? DefinitionLists.list(request, query, kind.id, &row) : DefinitionLists.all(request.engine, kind.id, &row)
      end

      # Every product by collection, then id: what a Type's thermal values and findings read.
      def products_by_collection(request)
        Products::KINDS.to_h do |collection, kind|
          rows = DefinitionLists.read(request.engine, kind.id, request.engine.ids(kind.id)).first
          [collection, rows.to_h { |row| [row.fetch("id"), row] }]
        end
      end

      def types(request, paged: true)
        settings = Settings::SERVICE.read_for(request)
        products = products_by_collection(request)
        generation = request.snapshot_reads&.model_generation
        cache = request.session.feature_state(:window_type_rows) { {} } if generation && !paged
        key = [generation, request.scope.cache_key] if cache
        previous = cache && cache[:key] == key ? cache.fetch(:entries) : {}
        entries = {}
        result = rows(request, "#{FEATURE_ID}.types.list", Types::KIND, paged) do |record|
          view = request.engine.view(TYPE_KIND, record)
          next type(view, record, products, settings) unless cache

          id = record.fetch("id")
          entry = type_projection(previous[id], record, products, settings)
          entries[id] = entry
          view.merge(entry.fetch(:projection))
        end
        cache.replace(:key => key, :entries => entries) if cache
        result
      end

      # Leave the record view live, including extension status. Only the derived
      # findings and display can be carried over from the last complete inventory.
      def type_projection(previous, record, products, settings)
        inputs = [record, settings, assigned_products(record, products, settings)]
        return previous if previous && previous.fetch(:inputs) == inputs

        DeepCopy.frozen(:inputs => inputs, :projection => type({}, record, products, settings))
      end

      # Keep missing slots (nil) and the default, even for a Type whose only finding
      # is a dangling default. Reading the catalogs above still records every kind.
      def assigned_products(record, products, settings)
        assigned = record.fetch("elements").flat_map do |element|
          product_slots(element).map { |collection, _side, id| products.fetch(collection)[id] }
        end
        assigned << products.fetch("psi_install_types")[settings.fetch("default_psi_install_id")]
        assigned.uniq
      end

      def products(request, collection, paged: true)
        kind = Products::KINDS.fetch(collection)
        settings = Settings::SERVICE.read_for(request)
        uses = product_uses(request, settings.fetch("default_psi_install_id"))
        rows(request, "#{FEATURE_ID}.#{collection}.list", kind, paged) do |record|
          product(request.engine.view(kind.id, record), record, kind, uses, settings)
        end
      end

      def product_uses(request, default_id)
        build = lambda do
          types = DefinitionLists.read(request.engine, TYPE_KIND, request.engine.ids(TYPE_KIND)).first
          Graph.uses(types, default_id)
        end
        return build.call unless request.snapshot_reads&.model_generation

        request.snapshot_reads.read(request.query_stack, [self, :uses, request.scope.cache_key, default_id], &build)
      end

      def type(view, record, products, settings)
        thermal = Thermal.calculate(record, products, settings.fetch("default_psi_install_id"),
                                    :default_psi_w_mk => settings.fetch("default_psi_install_w_mk"))
        findings = product_findings(record, products)
        findings.concat(thermal.fetch("findings"))
        thermal.fetch("elements").each do |element|
          element_id = element.fetch("id")
          findings.concat(element.fetch("findings").map { |finding| finding.merge("element_id" => element_id) })
        end
        default_id = settings.fetch("default_psi_install_id")
        if default_id && !products.fetch("psi_install_types").key?(default_id)
          findings << { "code" => "window_type.default_install_dangling",
                        "message" => "The Model default Psi-Install Type is missing." }
        end
        view.merge("findings" => findings, "display" => {
          "thermal" => thermal, "width_m" => dimensions(record.fetch("columns_m")),
          "height_m" => dimensions(record.fetch("rows_m")),
          "install_depth_m" => record.fetch("install_depth_m", settings.fetch("default_install_depth_m")),
          "complete" => thermal.fetch("complete"), "install_topology" => Installs.topology_facts(record)
        })
      end

      def dimensions(bands)
        bands.any?(&:nil?) ? nil : bands.sum
      end

      # Each slot an element assigns: the product collection it names, the side, and the product id.
      def product_slots(element)
        [["glazings", "glazing", element["glazing_id"]]] +
          element.fetch("frames").map { |side, id| ["frames", side, id] } +
          element.fetch("installs").map { |side, id| ["psi_install_types", side, id] }
      end

      # The slots the calculation reads: a rated element keeps its Glazing and Frames but does not use them.
      def used_slots(element)
        slots = product_slots(element)
        return slots unless ElementExport.rated?(element)

        slots.select { |collection, _side, _id| collection == "psi_install_types" }
      end

      def product_findings(record, products)
        record.fetch("elements").flat_map do |element|
          used_slots(element).filter_map do |collection, side, id|
            next unless id && !products.fetch(collection).key?(id)

            { "code" => "window_type.product_dangling", "message" => "#{side}: the assigned product is missing.",
              "element_id" => element.fetch("id"), "side" => side, "product_id" => id }
          end
        end
      end

      def product(view, record, kind, uses, settings)
        rows = DeepCopy.call(uses.fetch([kind.id, record.fetch("id")], []))
        if kind.id == PSI_INSTALL_KIND && settings.fetch("default_psi_install_id") == record.fetch("id")
          rows << { "kind" => "model_default", "name" => "Model default" }
        end
        view.merge("findings" => [], "uses" => rows, "use_count" => rows.length,
                   "element_use_count" => rows.filter_map { |row|
                                            [row["type_id"], row["element_id"]] if row["element_id"]
                                          }.uniq.length)
      end
    end
  end
end
