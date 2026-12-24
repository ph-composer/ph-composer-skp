# frozen_string_literal: true

require_relative "export_opaque_installs"

module PhComposer
  module Windows
    # The four Window sections' rows, collected from each Unit the assessment found nothing against. An element that
    # exports as a window gives an Aperture and its construction, and an opaque one a Door and its sides' installation
    # psi-values.
    class ExportRows
      def initialize(products, settings)
        @products, @settings = products, settings
        @apertures, @doors, @opaque_sides = [], [], []
        @constructions_by_element = {}
        @constructions_by_id = {}
        @elements_by_type = {}
      end

      # `mapped` is the Unit's plan in world metres and `thermal` its Type's calculation. The Unit has no blocking
      # finding, so every product and value its rows need is there.
      def add_unit(record, type, face, thermal, mapped)
        elements = elements_for(type)
        normal = face.fetch("geometry").normal
        thermal.fetch("elements").each do |detail|
          cell = elements.fetch(detail["id"])
          corners = mapped.panes.find { |pane| pane.element_id == cell["id"] }.polygon_m
          sub_face = { "unit_id" => record["id"], "type_id" => type["id"], "element_id" => cell["id"],
                       "name" => "#{type.fetch('name')} / #{cell.fetch('name')}",
                       "host_face_id" => face.fetch("record").fetch("id"), "zone_id" => face.fetch("zone_id"),
                       "polygon_m" => opposite?(corners, normal) ? corners.reverse : corners }
          sub_face["user_data"] = record["user_data"] unless record.fetch("user_data", {}).empty?
          if ElementExport.opaque?(cell)
            emit_door(sub_face, type, cell, detail)
            @opaque_sides.concat(opaque_sides(sub_face, type, detail, corners))
          else
            emit_aperture(sub_face, type, cell, detail)
          end
        end
      end

      def apertures
        @apertures.sort_by { |row| row.fetch("id") }
      end

      # Elements with the same thermal inputs share one construction row.
      def constructions
        @constructions_by_id.values.sort_by { |row| row.fetch("id") }
      end

      def doors
        @doors.sort_by { |row| row.fetch("id") }
      end

      def opaque_installs
        OpaqueInstalls.rows(@opaque_sides)
      end

      private

      def elements_for(type)
        @elements_by_type[type["id"]] ||= type.fetch("elements").to_h { |cell| [cell["id"], cell] }
      end

      def cached_construction(type_id, cell, detail)
        @constructions_by_element[[type_id, cell["id"]]] ||= construction(cell, detail)
      end

      def emit_aperture(sub_face, type, cell, detail)
        row = cached_construction(type["id"], cell, detail)
        @constructions_by_id[row.fetch("id")] ||= row
        @apertures << sub_face.merge("id" => sub_face_id("wap", sub_face), "construction_id" => row["id"],
                                     "variant_type" => type.fetch("name"),
                                     "install_depth_m" => type.fetch("install_depth_m",
                                                                     @settings.fetch("default_install_depth_m")),
                                     "is_operable" => cell.fetch("operation").fetch("type") != "fixed")
      end

      # The exterior door flag always leaves: honeybee-ph takes a Door without one for an exterior door.
      def emit_door(sub_face, type, cell, detail)
        @doors << sub_face.merge("id" => sub_face_id("wdr", sub_face), "type_name" => type.fetch("name"),
                                 "u_w_m2k" => detail.fetch("uw_w_m2k"),
                                 "is_exterior_door" => ElementExport.exterior_door?(cell))
      end

      def sub_face_id(prefix, sub_face)
        "#{prefix}_#{CanonicalJson.digest(sub_face.values_at('unit_id', 'element_id'))}"
      end

      # `corners` are the element's as the Type draws them, before any turn to face with the host. An edge two
      # elements share has a psi-value of 0, so it leaves with no side of its own (OpaqueInstalls.rows).
      def opaque_sides(sub_face, type, detail, corners)
        detail.fetch("edges").map do |edge|
          install_id, install_name = install_identity(edge.fetch("install"))
          OpaqueInstalls::Side.new(
            :side_id => [*sub_face.values_at("unit_id", "element_id"), edge.fetch("side")],
            :zone_id => sub_face.fetch("zone_id"), :type_id => type.fetch("id"), :type_name => type.fetch("name"),
            :install_id => install_id, :install_name => install_name,
            :psi_w_mk => edge.fetch("install").fetch("psi_w_mk"), :length_m => edge.fetch("length_m"),
            :points_m => corners.values_at(*OpaqueInstalls::CORNERS.fetch(edge.fetch("side")))
          )
        end
      end

      def construction(cell, detail)
        glazing = @products.fetch("glazings").fetch(cell.fetch("glazing_id"))
        sides = Types::SIDES.to_h do |side|
          frame = @products.fetch("frames").fetch(cell.fetch("frames").fetch(side))
          edge = detail.fetch("edges").find { |item| item["side"] == side }
          install_id, install_name = install_identity(edge.fetch("install"))
          [side, { "frame" => frame.slice("id", "name", "width_m", "uf_w_m2k", "psi_g_w_mk"),
                   "install_id" => install_id, "install_name" => install_name,
                   "psi_install_w_mk" => edge.fetch("install").fetch("psi_w_mk") }]
        end
        row = { "name" => glazing.fetch("name"), "uw_w_m2k" => detail.fetch("uw_w_m2k"),
                "glazing" => glazing.slice("id", "name", "ug_w_m2k", "g_value"), "sides" => sides }
        # The id digests everything except display names, so renaming a product never renames a construction.
        signature = row.reject { |key, _| key == "name" }.merge(
          "glazing" => row.fetch("glazing").reject { |key, _| key == "name" },
          "sides" => sides.transform_values { |side|
                       side.reject { |k, _| k == "install_name" }.merge(
                         "frame" => side.fetch("frame").reject { |k, _| k == "name" }
                       )
                     }
        )
        row.merge("id" => "wwc_#{CanonicalJson.digest(signature)}")
      end

      # The Model's default value is no Psi-Install Type: it exports under the settings record that holds it.
      def install_identity(install)
        id = install["id"]
        return [Settings::SLOT_ID, Settings::DEFAULT_VALUE_NAME] if id.nil? && install.fetch("source") == "default"

        [id, @products.fetch("psi_install_types")[id]&.fetch("name")]
      end

      # Whether the pane polygon winds against the host Face's normal.
      def opposite?(polygon, normal)
        p0 = polygon[0]
        p1 = polygon[1]
        p2 = polygon[2]
        ax = p1[0] - p0[0]
        ay = p1[1] - p0[1]
        az = p1[2] - p0[2]
        bx = p2[0] - p0[0]
        by = p2[1] - p0[1]
        bz = p2[2] - p0[2]
        cx = ay * bz - az * by
        cy = az * bx - ax * bz
        cz = ax * by - ay * bx
        (cx * normal[0] + cy * normal[1] + cz * normal[2]).negative?
      end
    end
  end
end
