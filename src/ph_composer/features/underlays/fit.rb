# frozen_string_literal: true

module PhComposer
  module Underlays
    # The two-point fit, in metres, as plain numbers in and out (context/CONTRACTS.md, "Underlays"). `drawing_m`
    # holds two points [x, y] in the drawing Group's own coordinates, `model_m` the two points [x, y, z] they go to.
    # Every fit is one turn, one scale and one move, so a drawing is never stretched or mirrored.
    #
    # - **plan**: the drawing lies flat at the height of the first Model point. The scale is the plan distance
    #   between the Model points over the distance between the drawing points; the turn about the blue axis is the
    #   direction of the one less the direction of the other.
    # - **upright**: an elevation or section stands on the upright plane through the two Model points. The points
    #   are taken left to right in the drawing, whichever was picked first, so drawing X runs along `u`, the plan
    #   direction from the left point's target to the right one's, and drawing Y runs up. The drawing faces
    #   `u × Z`, towards whoever reads it: with `u` east it faces south. The scale uses the drawing's horizontal
    #   distance.
    #
    # A measured scale within 0.1% of 1 or of a unit slip is taken as exactly that (`settle`).
    module Fit
      # Two points closer than this, in the drawing or the Model, fix no scale or direction.
      MINIMUM_SPAN_M = 0.010
      # Allow for cancellation when subtracting coordinates at the boundary.
      EPSILON = 1e-12
      # How far a measured scale may sit from 1 or a slip, relative to it, and still be taken as exactly that.
      SCALE_TOLERANCE = 0.001
      # An upright drawing's two points rising more than these fractions of the run between them: amber, refused.
      LEVEL_AMBER = 0.005
      LEVEL_LIMIT = 0.05
      # Where point 2 lands further than this from its target, the row says how far (1/16 in).
      POINT_2_TOLERANCE_M = 0.0016
      # Exact, so a slip such as feet over inches is exactly 12.
      UNIT_M = { "mm" => 1r / 1000, "cm" => 1r / 100, "in" => 254r / 10_000, "ft" => 3048r / 10_000, "m" => 1r }.freeze
      # The unit mix-ups a scale is settled to, as [drawn in, read as]: the scale that undoes each is the size of
      # the unit drawn in over the unit read as, 12 for a drawing in feet read as inches. Each reversed is one too.
      SLIP_PAIRS = [%w[ft in], %w[in mm], %w[ft mm], %w[m mm], %w[m in], %w[m ft], %w[cm mm]].freeze
      SLIPS = (SLIP_PAIRS + SLIP_PAIRS.map(&:reverse)).map do |drawn, read|
        { "drawn" => drawn, "read" => read, "factor" => (UNIT_M.fetch(drawn) / UNIT_M.fetch(read)).to_f }.freeze
      end.freeze

      # A settled scale: `scale` is what is used, `slip` the units mixed up or nil, and `exact` whether the
      # measured scale was taken as 1 or a slip.
      Scale = Data.define(:measured, :scale, :slip, :exact)

      # One fit. `drawing_m` and `model_m` are in the order used, left to right for an upright drawing, with
      # `swapped` saying whether that is the reverse of the order given. `matrix` is the Group's transformation as
      # sixteen numbers, column by column as SketchUp's `Geom::Transformation#to_a` orders them, with its
      # translation in metres. `turn_deg` is the drawing's X direction from the red axis, anticlockwise in plan.
      # `normal` is the way the drawing faces. `rise` is the drawing points' rise over their run (0 for a plan).
      # `point_2_off_m` is how far point 2 lands from its target once the settled scale is used.
      Result = Data.define(:kind, :drawing_m, :model_m, :swapped, :scale, :turn_deg, :normal, :rise, :matrix,
                           :point_2_off_m) do
        # A drawing point [x, y] in the Group's own coordinates, at its place in the Model, in metres.
        def to_model(point)
          x = point.fetch(0).to_f
          y = point.fetch(1).to_f
          [0, 1, 2].map { |row| (matrix[row] * x) + (matrix[4 + row] * y) + matrix[12 + row] }
        end

        # The checks a user is shown in amber: a scale that is not 1 or a slip, an upright drawing whose points
        # are not quite level, and point 2 landing further than a hair from its target.
        def warnings
          found = []
          found << "scaled" unless scale.exact
          found << "not_level" if rise > LEVEL_AMBER + EPSILON
          found << "point_2_off" if point_2_off_m > POINT_2_TOLERANCE_M
          found
        end

        def to_h
          { "kind" => kind, "drawing_m" => drawing_m, "model_m" => model_m, "swapped" => swapped,
            "scale" => scale.scale, "measured_scale" => scale.measured, "exact" => scale.exact,
            "slip" => scale.slip&.dup, "turn_deg" => turn_deg, "normal" => normal, "rise" => rise,
            "point_2_off_m" => point_2_off_m, "matrix" => matrix, "warnings" => warnings }
        end
      end

      module_function

      # The fit of `kind` ("plan" or "upright") that takes the two drawing points to the two Model points. Refuses
      # underlay.points_coincide for points under 10 mm apart in the drawing or, in plan, in the Model, and
      # underlay.points_not_level for an upright drawing whose points rise more than 5% of their run.
      def solve(kind:, drawing_m:, model_m:)
        p1, p2 = drawing_m.map { |point| [point.fetch(0).to_f, point.fetch(1).to_f] }
        q1, q2 = model_m.map { |point| [point.fetch(0).to_f, point.fetch(1).to_f, point.fetch(2).to_f] }
        check_span!(p1, p2, q1, q2)
        case kind
        when "plan" then plan(p1, p2, q1, q2)
        when "upright" then upright(p1, p2, q1, q2)
        else raise CodedError.new("validation.failed", "An underlay's kind is plan or upright, not #{kind.inspect}.")
        end
      end

      # The scale used for a measured one: exactly 1, or exactly a slip, when within SCALE_TOLERANCE of it.
      def settle(measured)
        return Scale.new(measured, 1.0, nil, true) if near?(measured, 1.0)

        slip = SLIPS.find { |candidate| near?(measured, candidate.fetch("factor")) }
        return Scale.new(measured, slip.fetch("factor"), slip, true) if slip

        Scale.new(measured, measured, nil, false)
      end

      # The Model points a typed placement gives: point 1 at `point_1_m` [x, y, height], point 2 `distance_m`
      # from it in plan at `angle_deg` from the red axis, anticlockwise, or, for a plan with no angle, as drawn.
      # An upright drawing always needs the angle.
      def typed_model_m(kind:, drawing_m:, point_1_m:, distance_m:, angle_deg: nil)
        x, y, z = point_1_m.map(&:to_f)
        angle = if angle_deg
                  angle_deg.to_f * Math::PI / 180.0
                elsif kind == "plan"
                  p1, p2 = drawing_m
                  Math.atan2(p2[1] - p1[1], p2[0] - p1[0])
                else
                  raise CodedError.new("validation.failed", "An elevation or section needs the angle of its line.")
                end
        [[x, y, z], [x + (distance_m.to_f * Math.cos(angle)), y + (distance_m.to_f * Math.sin(angle)), z]]
      end

      def plan(p1, p2, q1, q2)
        drawn = Math.atan2(p2[1] - p1[1], p2[0] - p1[0])
        placed = Math.atan2(q2[1] - q1[1], q2[0] - q1[0])
        scale = settle(Math.hypot(q2[0] - q1[0], q2[1] - q1[1]) / Math.hypot(p2[0] - p1[0], p2[1] - p1[1]))
        turn = placed - drawn
        s = scale.scale
        x_axis = [Math.cos(turn), Math.sin(turn), 0.0]
        y_axis = [-Math.sin(turn), Math.cos(turn), 0.0]
        matrix = matrix(x_axis, y_axis, [0.0, 0.0, 1.0], s, p1, q1)
        build("plan", [p1, p2], [q1, q2], false, scale, turn, [0.0, 0.0, 1.0], 0.0, matrix, q2)
      end

      def upright(p1, p2, q1, q2)
        swapped = p2[0] < p1[0]
        p1, p2, q1, q2 = p2, p1, q2, q1 if swapped
        run = p2[0] - p1[0]
        rise = run.zero? ? Float::INFINITY : (p2[1] - p1[1]).abs / run
        if rise > LEVEL_LIMIT + EPSILON
          raise CodedError.new("underlay.points_not_level",
                               "The two drawing points rise more than 5% of the distance between them. Pick two " \
                               "points at one height, such as two grid lines on one floor line.")
        end

        span = Math.hypot(q2[0] - q1[0], q2[1] - q1[1])
        u = [(q2[0] - q1[0]) / span, (q2[1] - q1[1]) / span, 0.0]
        normal = [u[1], -u[0], 0.0] # u × Z
        scale = settle(span / run)
        matrix = matrix(u, [0.0, 0.0, 1.0], normal, scale.scale, p1, q1)
        build("upright", [p1, p2], [q1, q2], swapped, scale, Math.atan2(u[1], u[0]), normal, rise, matrix, q2)
      end

      # The columns are each axis times the scale; the translation takes p1 to q1.
      def matrix(x_axis, y_axis, z_axis, scale, p1, q1)
        columns = [x_axis, y_axis, z_axis].map { |axis| axis.map { |value| value * scale } }
        translation = (0..2).map { |row| q1[row] - (columns[0][row] * p1[0]) - (columns[1][row] * p1[1]) }
        check_determinant!(columns)
        columns.flat_map { |column| column + [0.0] } + translation + [1.0]
      end

      def build(kind, drawing, model, swapped, scale, turn, normal, rise, matrix, target)
        result = Result.new(:kind => kind, :drawing_m => drawing, :model_m => model, :swapped => swapped,
                            :scale => scale, :turn_deg => degrees(turn), :normal => normal, :rise => rise,
                            :matrix => matrix, :point_2_off_m => 0.0)
        landed = result.to_model(drawing[1])
        result.with(:point_2_off_m => Math.sqrt((0..2).sum { |row| (landed[row] - target[row])**2 }))
      end

      # A turn in degrees, in [0, 360).
      def degrees(radians)
        (radians * 180.0 / Math::PI) % 360.0
      end

      def check_span!(p1, p2, q1, q2)
        return if Math.hypot(p2[0] - p1[0], p2[1] - p1[1]) >= MINIMUM_SPAN_M - EPSILON &&
                  Math.hypot(q2[0] - q1[0], q2[1] - q1[1]) >= MINIMUM_SPAN_M - EPSILON

        raise CodedError.new("underlay.points_coincide",
                             "The two points are under 10 mm apart in the drawing or in the Model. Pick two points " \
                             "further apart, such as two grid crossings.")
      end

      # Every fit keeps the drawing's handedness: a negative determinant would be a mirror image.
      def check_determinant!(columns)
        x, y, z = columns
        determinant = (x[0] * ((y[1] * z[2]) - (y[2] * z[1]))) - (y[0] * ((x[1] * z[2]) - (x[2] * z[1]))) +
                      (z[0] * ((x[1] * y[2]) - (x[2] * y[1])))
        raise InternalError, "An underlay fit would mirror the drawing." unless determinant.positive?
      end

      def near?(measured, target)
        ((measured / target) - 1.0).abs <= SCALE_TOLERANCE + EPSILON
      end
    end
  end
end
