# frozen_string_literal: true

require_relative "read_context"

module PhComposer
  module Windows
    module Units
      # One row per lite, a glazed element of one placed Unit: where it is in the world and the thermal values its
      # Type gives it, for a feature that judges each lite on its own. An Empty element and one that exports as opaque
      # are not lites, and a Unit whose Type is gone has none, since only the Type says which panes are glazed
      # (`units.list` reports it).
      # A Unit whose definition no longer holds its Type's panes keeps its lites, with no outline and a finding. One
      # made unique that still holds them is placed as any other. Writes nothing.
      module Lites
        LIST = "#{FEATURE_ID}.units.lites.list"
        ALL = "#{FEATURE_ID}.units.lites.all"
        # One lite before its geometry is measured; `index` is its place in the Type's elements.
        Lite = Data.define(:item, :type, :element, :index) do
          def key
            [item.path, index]
          end
        end

        module_function

        # A bad limit or cursor refuses before the Model is walked, and at most `limit` rows are measured. A Type name
        # too long for a page is cut, as every name in a bounded row is.
        def list(request)
          Pages.limit(request.params)
          Pages.position(request, LIST)
          reader = Reader.new(request)
          lites = reader.lites
          measure = lambda do |rows|
            rows.map do |lite|
              row = reader.row(lite)
              row.merge(OccurrencePath.bounded_names(row.slice("type_name")))
            end
          end
          page, next_cursor = Pages.bounded(request, LIST, lites, :key => :key.to_proc, :prepare => measure)
          { "lites" => page, "next_cursor" => next_cursor, "total" => lites.length }
        end

        # The lites, and every placed Unit beside them, so a check that needs what is stored on the Window or its Zone
        # makes no second walk. A Unit is there whether it has lites or not.
        def all(request)
          reader = Reader.new(request)
          { "lites" => reader.lites.map { |lite| reader.row(lite) }, "units" => reader.units }
        end

        # One read's walk, products and per-Type results, so repeated Units of one Type measure it once.
        class Reader
          def initialize(request)
            @catalog = request.registry.catalog
            @reads = ReadContext.new(request)
            @products = Snapshot.products_by_collection(request)
            @thermal = {}
            @panes = {}
          end

          # Every lite, by Unit path and then in its Type's element order.
          def lites
            @reads.occurrences.sort_by(&:path).flat_map do |item|
              type = @reads.type(item)
              next [] unless type

              type.fetch("elements").each_with_index.filter_map do |element, index|
                next if element.fetch("kind") == "empty" || ElementExport.opaque?(element)

                Lite.new(:item => item, :type => type, :element => element, :index => index)
              end
            end
          end

          # Every Unit in path order, as stored: nothing here depends on its Type being whole or its geometry current.
          def units
            @reads.occurrences.sort_by(&:path).map do |item|
              host = @reads.glued_reference(item)
              { "reference" => item.reference, "name" => item.entity.name,
                "window_type_id" => item.record.fetch("window_type_id"), "type_found" => !@reads.type(item).nil?,
                "zone_path" => host && host.fetch("zone_path"),
                "extension_data" => item.record.fetch("extension_data", {}),
                "extension_status" => Records::Metadata.status_map(item.record, @catalog) }
            end
          end

          def row(lite)
            values = thermal(lite.type).fetch(lite.element.fetch("id"), {})
            outline, geometry_findings = place(lite)
            glazing = @products.fetch("glazings")[lite.element["glazing_id"]]
            host = @reads.glued_reference(lite.item)
            { "unit" => lite.item.reference, "element_id" => lite.element.fetch("id"),
              "zone_id" => host && host.fetch("zone_id"), "type_name" => lite.type.fetch("name"),
              "outline_m" => outline, "area_m2" => values["area_m2"], "uw_w_m2k" => values["uw_w_m2k"],
              "ug_w_m2k" => glazing && glazing["ug_w_m2k"], "frames" => frames(lite.element),
              "findings" => geometry_findings + thermal_findings(lite.type, values) }
          end

          private

          # The lite's pane in the world, or nil when it cannot be placed, and the conditions that say why or that
          # the pane is not the Type's size.
          def place(lite)
            panes = panes(lite.type)
            return [nil, []] unless panes

            transform = @reads.transform(lite.item)
            findings = []
            findings << "window.scaled" if transform.scaled
            findings << "window.sheared" if transform.sheared
            unless @reads.definition_matches?(lite.item.entity.definition, lite.type)
              return [nil, findings + ["window.geometry_differs"]]
            end

            [WorldGeometry.polygon_parsed(panes.fetch(lite.element.fetch("id")), transform), findings]
          end

          # A Type's pane outlines by element id, in the Type's own metres; nil while a dimension is missing.
          def panes(type)
            id = type.fetch("id")
            return @panes[id] if @panes.key?(id)

            @panes[id] = if Thermal.dimensions_complete?(type)
                           @reads.plan(type).panes.to_h { |pane| [pane.element_id, pane.polygon_m] }
                         end
          end

          # The Type's thermal detail by element id. The default installation is not passed: a lite's Uw leaves
          # installation losses out.
          def thermal(type)
            @thermal[type.fetch("id")] ||=
              Thermal.calculate(type, @products, nil).fetch("elements").to_h { |row| [row.fetch("id"), row] }
          end

          # Why the lite has no Uw; its other thermal findings do not bear on it.
          def thermal_findings(type, values)
            return ["window_type.dimensions_incomplete"] unless panes(type)

            values.fetch("findings").map { |finding| finding.fetch("code") } & Thermal::UW_FINDINGS
          end

          def frames(element)
            element.fetch("frames").to_h do |side, id|
              frame = @products.fetch("frames")[id] || {}
              [side, { "uf_w_m2k" => frame["uf_w_m2k"], "frsi" => frame["frsi"] }]
            end
          end
        end
        private_constant :Lite, :Reader
      end
    end
  end
end
