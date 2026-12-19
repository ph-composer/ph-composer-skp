# frozen_string_literal: true

require_relative "plane"
require_relative "polygons"

module PhComposer
  module Windows
    module Placement
      # Detached plane basis and projected outer loop for one captured Face, shared across checks on
      # that Face within a read or export assessment. Holes are validated and projected lazily so an
      # off-plane Unit reports `window.off_host` before holes are inspected.
      class HostFrame
        RECT_TOLERANCE_M = 1.0e-9

        attr_reader :host, :plane, :boundary, :min_x_m, :min_y_m

        def initialize(host)
          @host = host
          @plane = Plane.new(host)
          @boundary = host.outer_loop.map { |point| @plane.project(point) }.freeze
          min_x = @boundary[0][0]
          max_x = min_x
          min_y = @boundary[0][1]
          max_y = min_y
          i = 1
          while i < @boundary.length
            x = @boundary[i][0]
            y = @boundary[i][1]
            min_x = x if x < min_x
            max_x = x if x > max_x
            min_y = y if y < min_y
            max_y = y if y > max_y
            i += 1
          end
          @min_x_m = min_x
          @min_y_m = min_y
          @axis_rect = axis_aligned_rect(@boundary, min_x, max_x, min_y, max_y)
          @holes = nil
        end

        def holes
          @holes ||= @host.holes.map do |loop|
            loop.map do |point|
              @plane.assert_on_plane!(point)
              @plane.project(point)
            end.freeze
          end.freeze
        end

        # Fast-path strictly interior candidates on axis-aligned rectangles with at least 3 * TOLERANCE_M
        # clearance from every edge; everything near an edge, overhanging, or on a general loop falls
        # through to the exact polygon containment test.
        def contains?(candidate)
          if @axis_rect && !candidate.empty?
            margin = Polygons::TOLERANCE_M * 3.0
            x0 = @axis_rect[0] + margin
            x1 = @axis_rect[1] - margin
            y0 = @axis_rect[2] + margin
            y1 = @axis_rect[3] - margin
            inside = true
            i = 0
            while i < candidate.length
              x = candidate[i][0]
              y = candidate[i][1]
              unless x > x0 && x < x1 && y > y0 && y < y1
                inside = false
                break
              end
              i += 1
            end
            return true if inside
          end

          Polygons.contained?(candidate, @boundary)
        end

        private

        def axis_aligned_rect(boundary, x0, x1, y0, y1)
          return nil unless boundary.length == 4

          min_span = Polygons::TOLERANCE_M * 6.0
          return nil unless x1 - x0 > min_span && y1 - y0 > min_span

          corners = [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]
          return [x0, x1, y0, y1].freeze if cyclic_rect?(boundary, corners) || cyclic_rect?(boundary, corners.reverse)

          nil
        end

        def cyclic_rect?(boundary, corners)
          4.times.any? do |offset|
            matched = true
            k = 0
            while k < 4
              point = boundary[(offset + k) % 4]
              corner = corners[k]
              unless (point[0] - corner[0]).abs <= RECT_TOLERANCE_M &&
                     (point[1] - corner[1]).abs <= RECT_TOLERANCE_M
                matched = false
                break
              end
              k += 1
            end
            matched
          end
        end
      end
    end
  end
end
