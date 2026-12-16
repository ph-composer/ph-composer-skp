# frozen_string_literal: true

module PhComposer
  module Programs
    # Each live Zone's Floor Face area, m², as the export writes it on the Zone's honeybee Room. honeybee's
    # `Room.floor_area` sums those Faces, and every Program value per floor area multiplies that sum downstream, so
    # the Programs view and the export checks read it here (the export reads the same Faces from its snapshot,
    # `Zones::Faces::ExportProjection.floor_area_m2`). Spaces' floor area and iCFA are other areas.
    module RoomFloors
      FACES = "ph_composer.zones.faces.all"

      module_function

      # Areas by Zone path, 0 for a Zone with no Floor Face the export writes.
      def read(request)
        floors = Hash.new(0.0)
        request.query(FACES).fetch("faces").each do |row|
          next unless written?(row)

          floors[row.dig("reference", "zone_path")] += row.fetch("area_m2").to_f
        end
        floors
      end

      # Whether the Faces section writes this Floor, as its extraction decides (`written?`): it has a boundary
      # condition and, on a Surface, a current pair.
      def written?(row)
        values = row.fetch("values", {})
        return false unless values["face_type"] == "Floor" && values["boundary_condition"]

        values["boundary_condition"] != "Surface" || row["adjacency_state"] == "current"
      end
    end
  end
end
