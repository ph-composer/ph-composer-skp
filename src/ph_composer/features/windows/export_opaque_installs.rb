# frozen_string_literal: true

module PhComposer
  module Windows
    # The installation psi-values round the elements that export as opaque, whose Honeybee Door has no place for
    # them. Equal sides leave as one record with a quantity, per Zone, Window Type, Psi-Install Type and length, so 60
    # equal sleeves give one record per side length and not 240 (python/ph_composer_translation/door_sections.py).
    module OpaqueInstalls
      LENGTH_DIGITS = 6
      # One perimeter side of one placed element. `side_id` orders the sides the same way on every export.
      Side = Data.define(:side_id, :zone_id, :type_id, :type_name, :install_id, :install_name, :psi_w_mk, :length_m,
                         :points_m) do
        # Two lengths closer than the geometry stamp's own step are one, and so are 1 and 1.0.
        def group
          [zone_id, type_id, install_id, length_m.to_f.round(LENGTH_DIGITS)]
        end
      end
      # The two corners each side runs between in a pane's polygon, which starts at the bottom left and goes round
      # by the bottom right (Grid#rectangle).
      CORNERS = { "top" => [2, 3], "right" => [1, 2], "bottom" => [0, 1], "left" => [3, 0] }.freeze

      module_function

      # A side with a psi-value of 0 exports nothing, as a side two elements share does.
      def rows(sides)
        sides.reject { |side| side.psi_w_mk.zero? }.group_by(&:group).map { |group, equal| row(group, equal) }
             .sort_by { |record| record.fetch("id") }
      end

      def row(group, equal)
        side = equal.min_by(&:side_id)
        { "id" => "wit_#{CanonicalJson.digest(group)}",
          "display_name" => format("%s: %s, %.3f m", side.type_name, side.install_name, side.length_m),
          "zone_id" => side.zone_id, "type_id" => side.type_id, "type_name" => side.type_name,
          "install_id" => side.install_id, "install_name" => side.install_name, "psi_w_mk" => side.psi_w_mk,
          "quantity" => equal.length, "points_m" => side.points_m }
      end
      private_class_method :row
    end
  end
end
