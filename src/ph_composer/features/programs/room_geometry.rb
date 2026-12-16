# frozen_string_literal: true

module PhComposer
  module Programs
    # Each live Zone's Floor Face area and enclosed volume, as the Faces the export writes give them on the Zone's
    # honeybee Room. honeybee's `Room.floor_area` sums the Floor Faces and every Program value per floor area
    # multiplies it downstream; its `Room.volume` is what the Faces enclose and the Program's air changes multiply
    # it. The Programs view and the export checks read both here (the export reads the same Faces from its snapshot,
    # `Zones::Faces::ExportProjection.floor_area_m2` and `volume_m3`). Spaces' floor area, iCFA and net volume are
    # other quantities.
    module RoomGeometry
      FACES = "ph_composer.zones.faces.all"
      # `volume_m3` is nil where the written Faces do not enclose a volume honeybee can measure.
      Room = Struct.new(:floor_area_m2, :volume_m3, keyword_init: true)

      module_function

      # Rooms by Zone path; a Zone with no Face the export writes has no area and no volume.
      def read(request)
        faces = request.query(FACES)
        rooms = Hash.new { |_hash, _path| Room.new(:floor_area_m2 => 0.0, :volume_m3 => nil) }
        faces.fetch("zone_volumes").each do |row|
          rooms[row.fetch("zone_path")] = Room.new(:floor_area_m2 => 0.0, :volume_m3 => row.fetch("volume_m3"))
        end
        faces.fetch("faces").each do |row|
          next unless row.dig("values", "face_type") == "Floor" && Zones::Faces.written?(row)

          rooms.fetch(row.dig("reference", "zone_path")).floor_area_m2 += row.fetch("area_m2").to_f
        end
        rooms
      end
    end
  end
end
