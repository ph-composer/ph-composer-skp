# frozen_string_literal: true

module PhComposer
  module Zones
    module Faces
      # How thick a Zone's walls are, from the Assemblies on its Wall Faces: what a feature allows between
      # geometry drawn to one side of a wall and geometry drawn to the other. Zones owns the join, so another
      # feature asks here and never reads an Assembly.
      module WallThickness
        READ = "#{PREFIX}.assembly_choices"

        module_function

        # Metres by Assembly id, live, for the handler `request` of any feature that requires Zones.
        def by_assembly(request)
          request.query(READ).fetch("assemblies")
                 .to_h { |row| [row.fetch("id"), row.fetch("total_thickness_mm") / 1000.0] }
        end

        # The same as `thickest`, for live Face occurrences. A Face record that cannot be read gives no thickness;
        # the Faces preflight reports it.
        def of_faces(occurrences, thickness_by_assembly)
          records = occurrences.map do |face|
            FACE_STORE.read(face.entity)
          rescue CodedError
            nil
          end
          thickest(records, thickness_by_assembly)
        end

        # The thickest Assembly on the Wall Faces among `face_records`, in metres, or nil when none is known.
        def thickest(face_records, thickness_by_assembly)
          face_records.compact.select { |record| record["face_type"] == "Wall" }
                      .filter_map { |record| thickness_by_assembly[record["assembly_id"]] }
                      .select(&:positive?).max
        end
      end
    end
  end
end
