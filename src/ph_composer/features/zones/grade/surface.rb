# frozen_string_literal: true

module PhComposer
  module Zones
    # Split walls at grade. The grade is a height at each point in plan: one number, or a surface the user drew.
    # Every wall it crosses is cut, the part below set to Ground and the part above to Outdoors
    # (context/CONTRACTS.md, "Grade").
    #
    #   surface.rb           the grade as triangles in plan, pure
    #   wall_line.rb         the grade line on one wall, in the wall's own plane, pure
    #   pieces.rb            one wall's outline split by that line, pure
    #   selected_surface.rb  the SketchUp read of a selected surface into triangles
    #   plan.rb              which walls a grade cuts, and why any is left whole: the plan query
    #   settings.rb          the grade saved in the Model
    #   schema.rb            the operations' shapes
    module Grade
      # Two heights closer than this are one height, and a surface reaches a wall it stops within this of.
      HEIGHT_TOLERANCE_M = 0.001
      # A terrain can have a point every few centimetres; the line keeps a point only where it bends by more.
      SIMPLIFY_TOLERANCE_M = 0.01
      # A surface Face within this of upright is the riser of a step, which the line crosses as a step.
      SURFACE_UPRIGHT_DEGREES = 1.0
      # A wall within this of upright is cut by a drawn surface; one leaning more only by a height.
      WALL_UPRIGHT_DEGREES = 0.1
      # The most triangles a drawn surface may hold.
      TRIANGLE_LIMIT = 50_000
      # Captured world points agree to roundoff; this tells "on a triangle edge" from "beside it".
      ROUNDOFF_M = 1.0e-9

      # Items by their box in plan, so a lookup reads only the cells a box touches. Pure.
      class PlanGrid
        # `boxes` holds [item, [x_min, y_min, x_max, y_max]] pairs in metres.
        def initialize(boxes, cell_m:)
          @cell_m = cell_m
          @cells = Hash.new { |hash, key| hash[key] = [] }
          boxes.each do |item, box|
            each_cell(box) { |key| @cells[key] << [item, box] }
          end
        end

        # Every item whose box meets `box`, each once, in the order they were given.
        def near(box)
          found = {}.compare_by_identity
          each_cell(box) do |key|
            @cells.fetch(key, nil)&.each { |item, item_box| found[item] = true if PlanGrid.meet?(box, item_box) }
          end
          found.keys
        end

        def self.meet?(left, right)
          left[0] <= right[2] && right[0] <= left[2] && left[1] <= right[3] && right[1] <= left[3]
        end

        def self.box(points, margin = 0.0)
          xs = points.map { |point| point[0] }
          ys = points.map { |point| point[1] }
          [xs.min - margin, ys.min - margin, xs.max + margin, ys.max + margin]
        end

        private

        def each_cell(box)
          (cell(box[0])..cell(box[2])).each do |column|
            (cell(box[1])..cell(box[3])).each { |row| yield [column, row] }
          end
        end

        def cell(value_m)
          (value_m / @cell_m).floor
        end
      end

      # The grade as a height at each point in plan. Pure, in metres.
      #
      # A height has no bounds: it is the same everywhere. A drawn surface is its triangles, less those within
      # SURFACE_UPRIGHT_DEGREES of upright, indexed by their box in plan. Where triangles overlap in plan the
      # surface has two heights there, which `heights_at` returns both of.
      class Surface
        Triangle = Struct.new(:points, :normal, :box, keyword_init: true) do
          # The height of the triangle's plane above (x, y), inside the triangle or not.
          def z_at(x_m, y_m)
            origin = points.first
            origin[2] - ((normal[0] * (x_m - origin[0])) + (normal[1] * (y_m - origin[1]))) / normal[2]
          end

          # How far (x, y) is from the triangle in plan: 0 inside it or on its edge.
          def plan_distance(x_m, y_m)
            corners = points.map { |point| point.first(2) }
            return 0.0 if Surface.inside?(corners, x_m, y_m)

            corners.zip(corners.rotate).map { |from, to| Surface.segment_distance([x_m, y_m], from, to) }.min
          end
        end

        attr_reader :height_m, :triangles

        def self.flat(height_m)
          new(:height_m => height_m, :triangles => [])
        end

        # `triangles_m` holds three [x, y, z] world points in metres each, in either winding.
        def self.from_triangles(triangles_m)
          kept = triangles_m.filter_map { |points| triangle(points) }
          new(:height_m => nil, :triangles => kept)
        end

        def self.triangle(points)
          normal = Vector3.cross(Vector3.subtract(points[1], points[0]), Vector3.subtract(points[2], points[0]))
          length = Vector3.length(normal)
          return nil if length <= 0.0

          normal = normal.map { |value| value / length }
          normal = normal.map(&:-@) if normal[2].negative?
          return nil if normal[2] < Math.sin(SURFACE_UPRIGHT_DEGREES * Math::PI / 180.0)

          Triangle.new(:points => points, :normal => normal, :box => PlanGrid.box(points))
        end
        private_class_method :triangle

        def initialize(height_m:, triangles:)
          @height_m = height_m
          @triangles = triangles
          @grid = triangles.empty? ? nil : PlanGrid.new(triangles.map { |item| [item, item.box] }, :cell_m => cell_m)
        end

        def flat?
          !@height_m.nil?
        end

        def triangles_near(box)
          @grid ? @grid.near(box) : []
        end

        # The surface's heights above (x, y). A point inside a triangle or on its edge reads that triangle; a
        # point that is in none reads every triangle within HEIGHT_TOLERANCE_M of it in plan, which is where a
        # surface drawn with a hole exactly at the walls meets them. Empty where the surface does not reach.
        def heights_at(x_m, y_m)
          return [@height_m] if flat?

          near = triangles_near([x_m - HEIGHT_TOLERANCE_M, y_m - HEIGHT_TOLERANCE_M,
                                 x_m + HEIGHT_TOLERANCE_M, y_m + HEIGHT_TOLERANCE_M])
          distances = near.map { |triangle| [triangle, triangle.plan_distance(x_m, y_m)] }
          on = distances.select { |_triangle, distance| distance <= ROUNDOFF_M }
          on = distances.select { |_triangle, distance| distance <= HEIGHT_TOLERANCE_M } if on.empty?
          on.map { |triangle, _distance| triangle.z_at(x_m, y_m) }
        end

        # Whether (x, y) lies inside the plan triangle `corners` or on its edge.
        def self.inside?(corners, x_m, y_m)
          signs = corners.zip(corners.rotate).map do |from, to|
            ((to[0] - from[0]) * (y_m - from[1])) - ((to[1] - from[1]) * (x_m - from[0]))
          end
          signs.all? { |sign| sign >= 0.0 } || signs.all? { |sign| sign <= 0.0 }
        end

        def self.segment_distance(point, from, to)
          dx = to[0] - from[0]
          dy = to[1] - from[1]
          length2 = (dx * dx) + (dy * dy)
          t = length2.zero? ? 0.0 : (((point[0] - from[0]) * dx) + ((point[1] - from[1]) * dy)) / length2
          t = t.clamp(0.0, 1.0)
          Math.hypot(point[0] - (from[0] + (t * dx)), point[1] - (from[1] + (t * dy)))
        end

        private

        # About one triangle to a cell over the surface's extent.
        def cell_m
          box = PlanGrid.box(@triangles.flat_map(&:points))
          extent = [box[2] - box[0], box[3] - box[1], 0.01].max
          [extent / Math.sqrt(@triangles.length), 0.01].max
        end
      end
    end
  end
end
