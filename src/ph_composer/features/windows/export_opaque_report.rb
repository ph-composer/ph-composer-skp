# frozen_string_literal: true

module PhComposer
  module Windows
    # The export report's Opaque elements section: what left as an opaque Door, the installation losses round them,
    # and what each host Face keeps. It reads the two opaque sections' result rows (python/ph_composer_translation/
    # door_sections.py).
    module OpaqueReport
      ELEMENT_HEADINGS = ["Window Type", "Zone", "Elements", "Exterior door"].freeze
      INSTALL_HEADINGS = ["Window Type", "Zone", "Psi-Install Type", "Quantity"].freeze
      FACE_AREAS = { "gross_area_m2" => "Gross area", "glazed_area_m2" => "Glazed area",
                     "opaque_element_area_m2" => "Opaque elements", "net_area_m2" => "Net opaque area" }.freeze

      module_function

      # `view` is the Doors section's ResultView.
      def call(view, display_units)
        elements = view.fetch("opaque_elements", [])
        return [] if elements.empty?

        figures = Figures.new(display_units)
        installs = view.section(ExportProjection::OPAQUE_INSTALLS).fetch("opaque_install_runs", [])
        body = element_table(elements, figures) + install_table(installs, figures) +
               face_table(view.fetch("opaque_face_areas", []), figures)
        [Export::ReportHtml.section("Opaque elements", body)]
      end

      # Equal elements of one Type and Zone are one row.
      def element_table(elements, figures)
        groups = elements.group_by { |row| row.values_at("type_id", "zone_id", "is_exterior_door", "u_w_m2k") }
        rows = groups.values.map do |equal|
          row = equal.first
          [row.fetch("type_name"), row.fetch("zone_id"), equal.length, row.fetch("is_exterior_door") ? "Yes" : "No",
           figures.value(row.fetch("u_w_m2k"), "u_value"),
           figures.value(equal.sum { |element| element.fetch("area_m2") }, "area")]
        end
        Export::ReportHtml.table(ELEMENT_HEADINGS + [figures.heading("U-value", "u_value"),
                                                     figures.heading("Area", "area")], rows)
      end

      def install_table(installs, figures)
        if installs.empty?
          return Export::ReportHtml.paragraph("These elements have no installation loss: every side has a psi-value " \
                                              "of 0.")
        end

        rows = installs.map do |row|
          [row.fetch("type_name"), row.fetch("zone_id"), row.fetch("install_name"), row.fetch("quantity"),
           figures.value(row.fetch("length_m"), "length"), figures.value(row.fetch("psi_w_mk"), "linear_psi"),
           figures.value(row.fetch("heat_loss_w_k"), "heat_loss_rate")]
        end
        Export::ReportHtml.table(INSTALL_HEADINGS + [figures.heading("Length of one", "length"),
                                                     figures.heading("Psi-value", "linear_psi"),
                                                     figures.heading("Heat loss", "heat_loss_rate")], rows)
      end

      def face_table(faces, figures)
        rows = faces.map do |row|
          [row.fetch("face_id"), *FACE_AREAS.keys.map { |key| figures.value(row.fetch(key), "area") }]
        end
        Export::ReportHtml.table(["Host Face"] + FACE_AREAS.values.map { |label| figures.heading(label, "area") }, rows)
      end
      private_class_method :element_table, :install_table, :face_table

      # SI values and column headings in the display units.
      class Figures
        def initialize(system)
          @system = system
        end

        def value(value, quantity)
          PhComposer::Units.format(value, :quantity => quantity, :system => @system, :show_unit => false)
        end

        def heading(label, quantity)
          "#{label} (#{PhComposer::Units.label(:quantity => quantity, :system => @system)})"
        end
      end
    end
  end
end
