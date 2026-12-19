# frozen_string_literal: true

require_relative "host_frame"
require_relative "plane"
require_relative "polygons"

module PhComposer
  module Windows
    module Placement
      # Host glue alone proves neither containment nor availability. This pure check uses detached
      # world polygons, including actual host holes and other unit outlines on the same plane.
      module Fit
        module_function

        def check!(host, outer_polygon_m, existing_polygons_m: [], on_plane_checked: false)
          unless outer_polygon_m.is_a?(Array) && outer_polygon_m.length == 4
            raise CodedError.new("geometry.invalid", "A four-corner Window outline is required.")
          end

          frame = host.is_a?(HostFrame) ? host : HostFrame.new(host)
          plane = frame.plane
          candidate = outer_polygon_m.map do |point|
            plane.assert_on_plane!(point) unless on_plane_checked
            plane.project(point)
          end
          holes = frame.holes
          unless frame.contains?(candidate) && holes.none? { |hole| Polygons.overlap?(candidate, hole) }
            raise CodedError.new("window.overhang", "The Window outline leaves its host Face or crosses a hole.")
          end
          if existing_polygons_m.any? { |polygon| conflict?(plane, candidate, polygon) }
            raise CodedError.new("window.overlap", "The Window outline overlaps another unit on this host plane.")
          end

          true
        end

        # Whether two outlines on `host`'s plane cover some of the same area. Sharing an edge is not an overlap.
        def overlap?(host, outline_m, other_m)
          plane = host.is_a?(HostFrame) ? host.plane : Plane.new(host)
          conflict?(plane, outline_m.map { |point| plane.project(point) }, other_m)
        end

        def conflict?(plane, candidate, polygon)
          return false unless polygon.all? { |point| plane.signed_distance_m(point).abs <= FaceGeometry::QUANTUM_M }

          Polygons.overlap?(candidate, polygon.map { |point| plane.project(point) })
        end
        private_class_method :conflict?
      end
    end
  end
end
