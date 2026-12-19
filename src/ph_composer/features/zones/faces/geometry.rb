# frozen_string_literal: true

module PhComposer
  module Zones
    module Faces
      module Geometry
        # Allows float roundoff from m -> in -> mm conversion (e.g. 0.1 m -> 100.00000000000001 mm).
        GROUND_DEPTH_TOLERANCE_MM = 1.0e-6

        module_function

        def measure(occurrence)
          FaceCapture.measure(occurrence.entity, occurrence.transform)
        end

        def area_m2(occurrence)
          measure(occurrence).area_m2
        end

        def suggested_values(occurrence, settings: Settings::DEFAULTS, measurements: measure(occurrence))
          suggestion(suggestion_facts(occurrence, measurements), settings)
        end

        SuggestionFacts = Data.define(:angle_deg, :boundary_condition)

        # A threshold edit only needs the tilt and the ground test from the measured Face.
        def suggestion_facts(occurrence, measurements)
          normal = measurements.normal
          angle = Math.acos([[normal[2], -1.0].max, 1.0].min) * 180.0 / Math::PI
          # Ground only when the whole Face is at or below the Zone's ground depth, which is
          # honeybee's own rule: `get_bc_from_position` returns Outdoors as soon as one vertex is
          # above it. Asking whether the lowest vertex is at or below instead made every wall
          # standing on grade read as Ground, since such a wall starts exactly at the depth.
          boundary = if measurements.highest_mm <=
                        occurrence.zone.record.fetch("ground_depth_mm") + GROUND_DEPTH_TOLERANCE_MM
                       "Ground"
                     else
                       "Outdoors"
                     end
          SuggestionFacts.new(angle, boundary)
        end

        def suggestion(facts, settings)
          face_type = if facts.angle_deg <= settings.fetch("roof_angle_deg")
                        "RoofCeiling"
                      elsif facts.angle_deg >= settings.fetch("floor_angle_deg")
                        "Floor"
                      else
                        "Wall"
                      end
          { "face_type" => face_type, "boundary_condition" => facts.boundary_condition }
        end
      end
    end
  end
end
