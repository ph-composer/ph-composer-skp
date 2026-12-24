# frozen_string_literal: true

module PhComposer
  module Windows
    # Unrounded heat coefficients from the predecessor's independently characterized fixture.
    # Missing terms withhold the corresponding value; an incomplete element never contributes zero.
    module Thermal
      SIDES = Types::SIDES
      # The findings that withhold an element's `uw_w_m2k`, which leaves installation losses out.
      UW_FINDINGS = %w[window_type.frame_width_unresolved window_type.glazing_area_nonpositive
                       window_type.construction_unresolved].freeze
      Totals = Data.define(:area_m2, :h_construction_w_k, :h_install_w_k, :u_w_m2k, :u_effective_w_m2k)

      module_function

      # Top and bottom (even indexes in SIDES) run along the element's width; right and left along its height.
      def horizontal_edge?(index)
        index.even?
      end

      def number(value, positive: false, signed: false)
        return nil unless value.is_a?(Numeric) && value.finite? &&
                          (signed || (positive ? value > 0 : value >= 0))

        value.to_f
      end

      def dimensions_complete?(record)
        (record.fetch("rows_m") + record.fetch("columns_m")).all? { |size| number(size, :positive => true) }
      end

      # Each finding is coded where its condition is detected; a reworded message never changes its code.
      def finding(code, message, side: nil)
        row = { "code" => code, "message" => message }
        side ? row.merge("side" => side) : row
      end

      # `default_id` is the Model's default Psi-Install Type; `default_psi_w_mk` is what an edge inherits when
      # there is none. A default Type no longer in the Model resolves to nothing, never to that value.
      def calculate(record, products, default_id, default_psi_w_mk: nil)
        unless dimensions_complete?(record)
          return { "elements" => [],
                   "findings" => [finding("window_type.dimensions_incomplete", "Enter all grid dimensions.")],
                   "uw_w_m2k" => nil, "u_effective_w_m2k" => nil,
                   "u_opaque_w_m2k" => nil, "u_opaque_effective_w_m2k" => nil, "complete" => false }
        end
        layout = Grid.new(record)
        input = products.merge("default_install_id" => default_id, "default_psi_w_mk" => default_psi_w_mk)
        details = record.fetch("elements").reject { |cell| cell.fetch("kind") == "empty" }.map do |cell|
          width = layout.side_length(cell, 0)
          height = layout.side_length(cell, 1)
          classifications = layout.classify(cell)
          detail = element(input, cell, width, height, classifications.map { |edge| edge == :shared })
          complete_element(detail, cell, products, classifications)
        end
        findings = details.empty? ? [finding("window_type.no_glazed_elements", "No glazed elements.")] : []
        windows, opaque = details.partition { |detail| detail.fetch("export_as") == ElementExport::WINDOW }
                                 .map { |group| totals(group) }
        filled = details.sum { |detail| detail.fetch("area_m2") }
        { "elements" => details, "findings" => findings, "area_m2" => windows.area_m2,
          "opaque_area_m2" => opaque.area_m2,
          "empty_area_m2" => record.fetch("rows_m").sum * record.fetch("columns_m").sum - filled,
          "h_construction_w_k" => windows.h_construction_w_k, "h_install_w_k" => windows.h_install_w_k,
          "h_opaque_w_k" => opaque.h_construction_w_k, "h_opaque_install_w_k" => opaque.h_install_w_k,
          "uw_w_m2k" => windows.u_w_m2k, "u_effective_w_m2k" => windows.u_effective_w_m2k,
          "u_opaque_w_m2k" => opaque.u_w_m2k, "u_opaque_effective_w_m2k" => opaque.u_effective_w_m2k,
          "complete" => !details.empty? && details.all? { |detail| detail.fetch("complete") } }
      end

      # The elements that export as windows and the opaque ones are totalled apart: a window's performance checks
      # read Uw, which a door would distort. A total with no element, or with one that is incomplete, is nil.
      def totals(details)
        area = details.sum { |detail| detail.fetch("area_m2") }
        construction = total(details, "h_construction_w_k")
        installation = total(details, "h_install_w_k")
        Totals.new(:area_m2 => area, :h_construction_w_k => construction, :h_install_w_k => installation,
                   :u_w_m2k => construction && construction / area,
                   :u_effective_w_m2k => construction && installation && (construction + installation) / area)
      end

      def operation_complete?(cell)
        operation = cell["operation"]
        operation && (operation.fetch("type") == "fixed" || !operation.fetch("directions").empty?)
      end

      def complete_element(detail, cell, products, classifications)
        if classifications.include?(:partial)
          classifications.each_with_index do |classification, i|
            next unless classification == :partial

            detail.fetch("edges")[i]["install"] = { "source" => "unsupported_partial", "id" => nil, "psi_w_mk" => nil }
          end
          detail["h_install_w_k"] = nil
          detail.fetch("findings") << finding("window_type.partial_shared_edge",
                                              "Partially shared edges need a proved installation mapping.")
        end
        ready = ElementExport.rated?(cell) || products_ready?(detail, cell, products)
        construction, installation = detail.values_at("h_construction_w_k", "h_install_w_k")
        detail["complete"] = !construction.nil? && !installation.nil? && ready
        detail["uw_w_m2k"] ||= construction && construction / detail.fetch("area_m2")
        detail["u_effective_w_m2k"] = construction && installation &&
                                      (construction + installation) / detail.fetch("area_m2")
        detail
      end

      # Whether what an element with products needs beside its heat loss is there, adding a finding for each part
      # that is not. A rated element needs none of it.
      def products_ready?(detail, cell, products)
        glazing = products.fetch("glazings")[cell["glazing_id"]]
        g_value = detail["g_value"] = glazing && glazing["g_value"]
        findings = detail.fetch("findings")
        findings << finding("window_type.g_value_missing", "Missing g-value.") if g_value.nil?
        transmits = ElementExport.opaque?(cell) && !g_value.nil? && g_value.positive?
        if transmits
          findings << finding("window_type.opaque_panel_transmits",
                              "An opaque element's panel lets sun in. Choose a panel with a g-value of 0, or enter a " \
                              "rated U-value.")
        end
        unless operation_complete?(cell)
          findings << finding("window_type.operation_incomplete", "Choose operation and handedness.")
        end
        frame_mismatches(detail, cell, products.fetch("frames"))
        !g_value.nil? && !transmits && !!operation_complete?(cell)
      end

      def frame_mismatches(detail, cell, frames)
        return unless cell["operation"]

        cell.fetch("frames").each do |side, id|
          frame = frames[id]
          next unless frame

          operation = frame["operation"].to_s.downcase
          next unless %w[fixed swing slide].include?(operation) && operation != cell["operation"]["type"]

          detail.fetch("findings") << finding("window_type.frame_operation_mismatch",
                                              "#{side}: frame operation #{operation} differs from element operation.",
                                              :side => side)
        end
      end

      def total(details, field)
        return nil if details.empty? || details.any? { |detail| detail[field].nil? }

        details.sum { |detail| detail.fetch(field) }
      end

      def install(input, cell, side, shared)
        return { "source" => "shared", "id" => nil, "psi_w_mk" => 0.0 } if shared

        resolution = EdgeResolution.resolve(cell, side, :perimeter, input["default_install_id"])
        id = resolution.effective_id
        psi = id ? input.fetch("psi_install_types")[id]&.fetch("psi_w_mk", nil) : input["default_psi_w_mk"]
        { "source" => resolution.source.to_s, "id" => id, "psi_w_mk" => number(psi, :signed => true) }
      end

      def element(input, cell, width, height, shared)
        findings = []
        edges = SIDES.each_with_index.map do |side, i|
          resolved = install(input, cell, side, shared[i])
          if resolved["psi_w_mk"].nil?
            findings << finding("window_type.install_unresolved", "The #{side} edge has no Psi-Install Type.",
                                :side => side)
          end
          { "side" => side, "length_m" => horizontal_edge?(i) ? width : height, "install" => resolved }
        end
        result = { "id" => cell.fetch("id"), "export_as" => ElementExport.choice(cell),
                   "u_source" => ElementExport.u_source(cell), "area_m2" => width * height, "edges" => edges,
                   "findings" => findings, "g_value" => nil, "h_construction_w_k" => nil, "h_install_w_k" => nil }
        if edges.all? { |edge| !edge.fetch("install")["psi_w_mk"].nil? }
          result["h_install_w_k"] = edges.sum do |edge|
            edge.fetch("length_m") * edge.fetch("install").fetch("psi_w_mk")
          end
        end
        return rated(result, cell) if ElementExport.rated?(cell)

        frames = SIDES.map { |side| input.fetch("frames")[cell.fetch("frames").fetch(side)] }
        widths = frames.map { |frame| frame && number(frame["width_m"]) }
        if widths.any?(&:nil?)
          findings << finding("window_type.frame_width_unresolved", "A Frame width is missing.")
          return result
        end
        top, right, bottom, left = widths
        glazing_width, glazing_height = width - left - right, height - top - bottom
        if glazing_width <= 0 || glazing_height <= 0
          findings << finding("window_type.glazing_area_nonpositive", "Frame widths leave no glazing area.")
          return result
        end
        result["glazing_area_m2"] = glazing_width * glazing_height
        result["frame_area_m2"] = result.fetch("area_m2") - glazing_width * glazing_height
        coefficients(result, input, cell, frames, widths, glazing_width, glazing_height)
      end

      # One typed U-value for the whole element. It has no Frame, so its edges have a length and an install alone.
      def rated(result, cell)
        u_w_m2k = number(ElementExport.rated_u(cell), :positive => true)
        if u_w_m2k.nil?
          result.fetch("findings") << finding("window_type.opaque_u_missing", "Enter the rated U-value.")
          return result
        end
        if ElementExport.choice(cell) == ElementExport::EQUIPMENT && u_w_m2k < ElementExport::R2_U_W_M2K
          result.fetch("findings") << finding("window_type.equipment_u_low",
                                              "This U-value is better than R-2, the most Phius allows for " \
                                              "equipment through an opaque wall.")
        end
        # The typed value itself, which dividing the heat loss by the area again could change in its last digit.
        result.merge("uw_w_m2k" => u_w_m2k, "h_construction_w_k" => u_w_m2k * result.fetch("area_m2"))
      end

      def coefficients(result, input, cell, frames, widths, glazing_width, glazing_height)
        uf = frames.map { |frame| frame && number(frame["uf_w_m2k"]) }
        psi = frames.map { |frame| frame && number(frame["psi_g_w_mk"], :signed => true) }
        glazing = input.fetch("glazings")[cell["glazing_id"]]
        ug = glazing && number(glazing["ug_w_m2k"])
        top, right, bottom, left = widths
        result.fetch("edges").each_with_index do |edge, i|
          # Each corner square is split between its two frames, so a frame loses half of each neighbour's width.
          adjacent = horizontal_edge?(i) ? left + right : top + bottom
          edge["frame_area_m2"] = widths[i] * (edge.fetch("length_m") - adjacent / 2.0)
          edge["glass_edge_m"] = horizontal_edge?(i) ? glazing_width : glazing_height
          edge["h_frame_w_k"] = uf[i] && uf[i] * edge.fetch("frame_area_m2")
          edge["h_spacer_w_k"] = psi[i] && psi[i] * edge.fetch("glass_edge_m")
        end
        result["h_glazing_w_k"] = ug && ug * glazing_width * glazing_height
        if ug.nil? || uf.any?(&:nil?) || psi.any?(&:nil?)
          result.fetch("findings") << finding("window_type.construction_unresolved",
                                              "A Glazing Ug, Frame Uf or Frame psi-g value is missing.")
        else
          edges = result.fetch("edges").sum { |edge| edge.fetch("h_frame_w_k") + edge.fetch("h_spacer_w_k") }
          result["h_construction_w_k"] = result.fetch("h_glazing_w_k") + edges
        end
        result
      end
    end
  end
end
