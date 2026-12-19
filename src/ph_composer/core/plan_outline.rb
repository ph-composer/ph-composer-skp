# frozen_string_literal: true

require_relative "errors"
require_relative "face_geometry"

module PhComposer
  # Pure 2D plan-outline validation and batch-refusal formatting shared by geometry-authoring actions.
  # Outlines are simple polygons (convex or concave, CW or CCW, with or without a repeated closing
  # vertex, no holes) in metres, oriented counter-clockwise on return.
  module PlanOutline
    MINIMUM_EDGE_M = 0.01
    MINIMUM_AREA_M2 = 0.01
    MINIMUM_HEIGHT_M = 0.01
    LENGTH_TOLERANCE_M = 1.0e-9
    COINCIDENT_M = 1.0e-6
    MAX_VERTICES = 256
    MAX_COORDINATE_M = 1.0e8
    MAX_ROW_MESSAGE = 140

    POINT_SCHEMA = {
      "type" => "array", "items" => { "type" => "number" }, "minItems" => 2, "maxItems" => 2,
      "description" => "Plan point [x, y] in metres."
    }.freeze
    OUTLINE_SCHEMA = {
      "type" => "array", "items" => POINT_SCHEMA, "minItems" => 3, "maxItems" => MAX_VERTICES,
      "description" => "Simple 2D outline corners in metres (3 to #{MAX_VERTICES} points, convex or concave, " \
                       "CW or CCW, optional closing point, no holes)."
    }.freeze

    Polygon = Data.define(:points_m, :area_m2)

    module_function

    # Validates `raw_points` as a simple 2D polygon in metres and returns a frozen CCW `Polygon`.
    def normalize!(raw_points)
      points = parse_points!(raw_points)
      points.pop if points.length >= 4 && distance(points.first, points.last) <= COINCIDENT_M
      refuse!("An outline needs at least 3 distinct corners.") if points.length < 3

      check_edges!(points)
      check_foldbacks!(points)
      check_non_adjacent_edges!(points)

      simplified = FaceGeometry.outline_corners(points.map { |x, y| [x, y, 0.0] }).map { |x, y, _z| [x, y] }
      refuse!("An outline needs at least 3 corners after removing collinear points.") if simplified.length < 3

      check_edges!(simplified)
      area = signed_area(simplified)
      if !area.finite? || area.abs < MINIMUM_AREA_M2 - LENGTH_TOLERANCE_M
        refuse!("The outline area must be at least #{MINIMUM_AREA_M2} m2.")
      end

      ccw = area.negative? ? simplified.reverse : simplified
      Polygon.new(:points_m => ccw.map(&:freeze).freeze, :area_m2 => area.abs)
    end

    # Validates finite elevation bounds in metres with at least MINIMUM_HEIGHT_M clearance.
    def check_heights!(base_height_m, top_height_m)
      base = finite_number!(base_height_m, "base_height_m")
      top = finite_number!(top_height_m, "top_height_m")
      check_host_coordinate!(base, "base_height_m")
      check_host_coordinate!(top, "top_height_m")
      refuse!("top_height_m must be greater than base_height_m.") unless top > base
      if top - base < MINIMUM_HEIGHT_M - LENGTH_TOLERANCE_M
        refuse!("The height must be at least #{MINIMUM_HEIGHT_M} m.")
      end

      [base, top]
    end

    # Validates a single finite numeric value and ensures float conversion stays finite.
    def finite_number!(value, label)
      unless value.is_a?(Numeric) && !value.is_a?(Complex) && value.finite?
        refuse!("#{label} must be a finite number.")
      end

      converted = value.to_f
      refuse!("#{label} must be a finite number.") unless converted.finite?

      converted
    end

    # Ensures a metre coordinate stays within safe bounds and remains finite in SketchUp inches.
    def check_host_coordinate!(value, label)
      if !value.finite? || value.abs > MAX_COORDINATE_M
        refuse!("#{label} exceeds finite host bounds.")
      end

      scaled = value / FaceGeometry::INCH_TO_M
      refuse!("#{label} exceeds finite host bounds.") unless scaled.finite?

      scaled
    end

    # Ensures transforming a metre point by a 4x4 column-major matrix yields finite inch coordinates.
    def check_transformed_point!(x_m, y_m, z_m, matrix)
      x_in = check_host_coordinate!(x_m, "Outline x")
      y_in = check_host_coordinate!(y_m, "Outline y")
      z_in = check_host_coordinate!(z_m, "Elevation z")
      tx = matrix[0] * x_in + matrix[4] * y_in + matrix[8] * z_in + matrix[12]
      ty = matrix[1] * x_in + matrix[5] * y_in + matrix[9] * z_in + matrix[13]
      tz = matrix[2] * x_in + matrix[6] * y_in + matrix[10] * z_in + matrix[14]
      return [tx, ty, tz] if tx.finite? && ty.finite? && tz.finite?

      refuse!("Transformed outline coordinates exceed finite host bounds.")
    end

    # Combines per-row CodedErrors into one refusal matching Windows::Units::Batch.
    def batch_refusal(rows, refused, noun, nothing_written: "Nothing was written.")
      sorted = refused.sort_by(&:first)
      first_error = sorted.first.last
      nothing = " #{nothing_written}"
      message = if rows.length == 1
                  first_error.message.end_with?(nothing_written) ?
                    first_error.message : "#{first_error.message}#{nothing}"
                else
                  first_clean = bound_message(first_error.message.delete_suffix(nothing).delete_suffix("."))
                  "#{refused.length} of #{rows.length} #{noun} were refused, so none was written. " \
                    "The first: #{first_clean}.#{nothing}"
                end
      detail = {
        "refused" => sorted.map do |index, error|
          { "index" => index, "code" => error.code,
            "message" => bound_message(error.message.delete_suffix(nothing)) }
        end
      }
      CodedError.new(first_error.code, message, detail)
    end

    def bound_message(text)
      text.length > MAX_ROW_MESSAGE ? "#{text[0, MAX_ROW_MESSAGE - 3]}..." : text
    end

    def parse_points!(raw_points)
      refuse!("An outline must be an array of [x, y] points.") unless raw_points.is_a?(Array)
      if raw_points.length > MAX_VERTICES
        refuse!("An outline can have at most #{MAX_VERTICES} points.")
      end

      raw_points.map do |point|
        unless point.is_a?(Array) && point.length == 2
          refuse!("Each outline point must be a [x, y] pair in metres.")
        end

        x = finite_number!(point[0], "Outline x")
        y = finite_number!(point[1], "Outline y")
        check_host_coordinate!(x, "Outline x")
        check_host_coordinate!(y, "Outline y")
        [x, y]
      end
    end

    def check_edges!(points)
      points.each_with_index do |point, index|
        nxt = points[(index + 1) % points.length]
        if distance(point, nxt) < MINIMUM_EDGE_M - LENGTH_TOLERANCE_M
          refuse!("Every outline edge must be at least #{MINIMUM_EDGE_M} m long.")
        end
      end
    end

    # Rejects 180-degree foldbacks / spikes where consecutive edges double back along the same line.
    def check_foldbacks!(points)
      count = points.length
      points.each_with_index do |current, index|
        previous = points[index - 1]
        following = points[(index + 1) % count]
        in_x = current[0] - previous[0]
        in_y = current[1] - previous[1]
        out_x = following[0] - current[0]
        out_y = following[1] - current[1]
        dot = in_x * out_x + in_y * out_y
        next unless dot.negative?

        cross = (in_x * out_y - in_y * out_x).abs
        longer = [Math.hypot(in_x, in_y), Math.hypot(out_x, out_y)].max
        refuse!("The outline folds back on itself.") if cross <= longer * COINCIDENT_M
      end
    end

    def check_non_adjacent_edges!(points)
      count = points.length
      (0...count).each do |i|
        a = points[i]
        b = points[(i + 1) % count]
        ((i + 2)...count).each do |j|
          next if i.zero? && j == count - 1

          c = points[j]
          d = points[(j + 1) % count]
          next unless boxes_near?(a, b, c, d)
          next unless segments_touch_or_cross?(a, b, c, d)

          refuse!("The outline crosses or touches itself.")
        end
      end
    end

    def boxes_near?(a, b, c, d)
      min_ax, max_ax = a[0] < b[0] ? [a[0], b[0]] : [b[0], a[0]]
      min_cx, max_cx = c[0] < d[0] ? [c[0], d[0]] : [d[0], c[0]]
      return false if max_ax + COINCIDENT_M < min_cx || max_cx + COINCIDENT_M < min_ax

      min_ay, max_ay = a[1] < b[1] ? [a[1], b[1]] : [b[1], a[1]]
      min_cy, max_cy = c[1] < d[1] ? [c[1], d[1]] : [d[1], c[1]]
      !(max_ay + COINCIDENT_M < min_cy || max_cy + COINCIDENT_M < min_ay)
    end

    # Shift to `a` so large absolute coordinates do not cancel out in cross products.
    def segments_touch_or_cross?(a, b, c, d)
      ox = a[0]
      oy = a[1]
      sa = [0.0, 0.0]
      sb = [b[0] - ox, b[1] - oy]
      sc = [c[0] - ox, c[1] - oy]
      sd = [d[0] - ox, d[1] - oy]
      return true if strict_cross?(sa, sb, sc, sd)

      point_to_segment_distance(sa, sc, sd) <= COINCIDENT_M ||
        point_to_segment_distance(sb, sc, sd) <= COINCIDENT_M ||
        point_to_segment_distance(sc, sa, sb) <= COINCIDENT_M ||
        point_to_segment_distance(sd, sa, sb) <= COINCIDENT_M
    end

    def strict_cross?(a, b, c, d)
      o1 = cross2(a, b, c)
      o2 = cross2(a, b, d)
      o3 = cross2(c, d, a)
      o4 = cross2(c, d, b)
      ((o1.positive? && o2.negative?) || (o1.negative? && o2.positive?)) &&
        ((o3.positive? && o4.negative?) || (o3.negative? && o4.positive?))
    end

    def cross2(origin, first, second)
      (first[0] - origin[0]) * (second[1] - origin[1]) - (first[1] - origin[1]) * (second[0] - origin[0])
    end

    def point_to_segment_distance(point, start, finish)
      dx = finish[0] - start[0]
      dy = finish[1] - start[1]
      length_sq = dx * dx + dy * dy
      return distance(point, start) if length_sq.zero?

      t = ((point[0] - start[0]) * dx + (point[1] - start[1]) * dy) / length_sq
      t = 0.0 if t.negative?
      t = 1.0 if t > 1.0
      proj_x = start[0] + t * dx
      proj_y = start[1] + t * dy
      Math.hypot(point[0] - proj_x, point[1] - proj_y)
    end

    def signed_area(points)
      ox, oy = points.first
      sum = 0.0
      points.each_with_index do |point, index|
        nxt = points[(index + 1) % points.length]
        x1 = point[0] - ox
        y1 = point[1] - oy
        x2 = nxt[0] - ox
        y2 = nxt[1] - oy
        sum += x1 * y2 - x2 * y1
      end
      sum / 2.0
    end

    def distance(first, second)
      Math.hypot(second[0] - first[0], second[1] - first[1])
    end

    def refuse!(message)
      raise CodedError.new("geometry.invalid", message)
    end

    private_class_method :bound_message, :parse_points!, :check_edges!, :check_foldbacks!,
                         :check_non_adjacent_edges!, :boxes_near?, :segments_touch_or_cross?, :strict_cross?,
                         :cross2, :point_to_segment_distance, :signed_area, :distance, :refuse!
  end
end
