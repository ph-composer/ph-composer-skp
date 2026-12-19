# frozen_string_literal: true

require_relative "host_frame"
require_relative "plane"

module PhComposer
  module Windows
    module Placement
      # Script offsets locate the chosen anchor from the host's minimum right/up extents. The
      # origin therefore survives harmless loop rotation and agrees with sill/edge measurements.
      module Offsets
        module_function

        def point(host_geometry, x_m:, y_m:)
          unless [x_m, y_m].all? { |value| (value.is_a?(Integer) || value.is_a?(Float)) && value.to_f.finite? }
            raise CodedError.new("params.invalid", "Placement offsets must be finite metre coordinates.")
          end

          frame = host_geometry.is_a?(HostFrame) ? host_geometry : HostFrame.new(host_geometry)
          x = frame.min_x_m + x_m
          y = frame.min_y_m + y_m
          result = frame.plane.world(x, y)
          frame.plane.assert_on_plane!(result)
          result
        end

        def from_point(host_geometry, point_m, on_plane_checked: false)
          frame = host_geometry.is_a?(HostFrame) ? host_geometry : HostFrame.new(host_geometry)
          frame.plane.assert_on_plane!(point_m) unless on_plane_checked
          x, y = frame.plane.project(point_m)
          { "x_m" => x - frame.min_x_m, "y_m" => y - frame.min_y_m }
        end
      end
    end
  end
end
