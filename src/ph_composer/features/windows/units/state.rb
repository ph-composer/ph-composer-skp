# frozen_string_literal: true

require_relative "world_geometry"
require_relative "definition_geometry"
require_relative "../placement/fit"
require_relative "../placement/host"
require_relative "../placement/host_frame"

module PhComposer
  module Windows
    module Units
      # Findings are computed from the current occurrence and explicit public host geometry.
      # A read never re-glues, rewrites geometry or normalizes copied identities.
      module State
        # The action that repairs each condition. A host Zone that is not unique has no Windows repair: the
        # Zone's identity is repaired first, and rehost refuses such a Face.
        REPAIRS = { "window.unhosted" => "rehost", "window.off_host" => "rehost", "window.overhang" => "rehost",
                    "window.overlap" => "rehost", "window.surface_host" => "rehost",
                    "window.scaled" => "reset_to_type", "window.sheared" => "reset_to_type",
                    "window.geometry_differs" => "reset_to_type", "window.definition_detached" => "reset_to_type",
                    "window.mirrored" => "new_flipped_type", "window.unknown_type" => "swap_type",
                    "window.copy_id_pending" => "repair_copied_identities" }.freeze
        # These actions name one occurrence; the others take a list.
        SINGLE_UNIT_REPAIRS = %w[rehost new_flipped_type].freeze
        # Reset to Type refuses a mirrored Window and one glued to a Surface Face or a Face outside one
        # unique Zone, so it is not offered beside those conditions.
        RESET_REFUSED = %w[window.mirrored window.surface_host window.host_zone_unresolved].freeze

        module_function

        NO_NEIGHBOURS = ->(_outline_m) { [] }

        # `neighbour_outlines` answers, for the outline being tested, the other Unit outlines (metres) it must
        # not overlap; by default there are none.
        def findings(occurrence, type:, canonical_definition:, host_geometry: nil,
                     neighbour_outlines: NO_NEIGHBOURS, shared_id: false, host_values: {}, host_state: "found",
                     plan: nil, definition_matches: nil, host_frame: nil, outline_m: nil, transform: nil)
          codes = []
          codes << "window.copy_id_pending" if shared_id
          # A host read is a Face in a Zone, so its Zone state is reported below rather than as unclassified.
          codes.concat(Placement::Hosts.conditions(host_values, :zoned => true)) if host_geometry
          codes << "window.host_zone_unresolved" if host_geometry && host_state != "found"
          parsed = transform || WorldGeometry.parse_transform(occurrence.transform.to_a)
          codes << "window.scaled" if parsed.scaled
          codes << "window.sheared" if parsed.sheared
          codes << "window.mirrored" if parsed.mirrored
          codes << "window.unknown_type" unless type
          if type
            resolved_plan = plan || DefinitionPlan.build(type)
            definition = occurrence.entity.definition
            codes << "window.definition_detached" unless canonical_definition &&
                                                         definition.persistent_id == canonical_definition.persistent_id
            matches = if definition_matches.nil?
                        DefinitionGeometry.matches?(definition, :type_id => type.fetch("id"), :plan => resolved_plan)
                      else
                        definition_matches
                      end
            codes << "window.geometry_differs" unless matches
            hosted(codes, occurrence, resolved_plan, host_geometry, neighbour_outlines,
                   :host_frame => host_frame, :outline_m => outline_m, :transform => parsed)
          elsif !occurrence.entity.glued_to || !host_geometry
            codes << "window.unhosted"
          end
          codes.uniq!
          codes.map { |code| { "code" => code, "repair" => repair(code, occurrence.reference, codes) } }
        end

        # The operation that repairs a condition, as `{ name, params }`, or nil. A rehost still needs its
        # `host` and a swap its `type_id`; the caller adds them.
        def repair(code, reference, codes)
          action = REPAIRS[code]
          return nil unless action
          # Every action but swap needs the Window's Type.
          return nil if codes.include?("window.unknown_type") && action != "swap_type"
          return nil if action == "reset_to_type" && (codes & RESET_REFUSED).any?

          unit = DeepCopy.call(reference)
          { "name" => "#{FEATURE_ID}.units.#{action}",
            "params" => SINGLE_UNIT_REPAIRS.include?(action) ? { "unit" => unit } : { "units" => [unit] } }
        end

        def hosted(codes, occurrence, plan, host_geometry, neighbour_outlines,
                   host_frame: nil, outline_m: nil, transform: nil)
          unless occurrence.entity.glued_to && host_geometry
            codes << "window.unhosted"
            return
          end
          polygon = if outline_m
                      outline_m
                    elsif transform
                      WorldGeometry.polygon_parsed(plan.outer_polygon_m, transform)
                    else
                      WorldGeometry.polygon(plan.outer_polygon_m, occurrence.transform.to_a)
                    end
          frame = host_frame || Placement::HostFrame.new(host_geometry)
          plane = frame.plane
          if polygon.any? { |point| plane.signed_distance_m(point).abs > FaceGeometry::QUANTUM_M }
            codes << "window.off_host"
            return
          end
          Placement::Fit.check!(frame, polygon, :existing_polygons_m => neighbour_outlines.call(polygon),
                                                :on_plane_checked => true)
        rescue CodedError => error
          raise unless %w[window.overhang window.overlap].include?(error.code)

          codes << error.code
        end

        private_class_method :hosted
      end
    end
  end
end
