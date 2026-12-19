# frozen_string_literal: true

module PhComposer
  module Underlays
    # Pure: the fit a request asks for, the fit as stored, and what a list row says of a stored record.
    module Reads
      module_function

      # The fit for `params`: `kind`, `drawing_m` and either `model_m`, the two Model points, or `typed`, point 1
      # with the true distance and, for an upright drawing, the angle (Fit.typed_model_m). The caller gives
      # numbers; Ruby does every sum.
      def fit(params)
        kind = params.fetch("kind")
        drawing = params.fetch("drawing_m")
        model_m = params["model_m"]
        typed = params["typed"]
        if model_m.nil? == typed.nil?
          raise CodedError.new("validation.failed", "Give either model_m or typed, not both or neither.")
        end

        model_m ||= Fit.typed_model_m(:kind => kind, :drawing_m => drawing, :point_1_m => typed.fetch("point_1_m"),
                                      :distance_m => typed.fetch("distance_m"), :angle_deg => typed["angle_deg"])
        Fit.solve(:kind => kind, :drawing_m => drawing, :model_m => model_m)
      end

      # The record's `fit`: the points in the order used and the scale used.
      def stored_fit(result)
        { "drawing_m" => result.drawing_m, "model_m" => result.model_m, "scale" => result.scale.scale }
      end

      # Where a stored fit stands: a plan's height, or an upright drawing's line in plan and the way it faces.
      # Null for a drawing not yet placed.
      def placement(record)
        fit = record["fit"]
        return nil unless fit

        q1, q2 = fit.fetch("model_m")
        if record.fetch("kind") == "plan"
          { "height_m" => q1[2], "line_m" => nil, "normal" => nil }
        else
          solved = Fit.solve(:kind => "upright", :drawing_m => fit.fetch("drawing_m"), :model_m => fit.fetch("model_m"))
          { "height_m" => q1[2], "line_m" => [q1.first(2), q2.first(2)], "normal" => solved.normal }
        end
      rescue CodedError
        nil
      end
    end
  end
end
