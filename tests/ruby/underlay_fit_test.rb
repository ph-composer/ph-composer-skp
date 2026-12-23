# frozen_string_literal: true

require_relative "../test_helper"

# The two-point fit that places a drawing: one turn, one scale and one move, never a mirror
# (context/CONTRACTS.md, "Underlays").
class UnderlayFitTest < PhComposerTestCase
  Fit = PhComposer::Underlays::Fit

  def test_exact_boundaries_after_subtracting_translated_points
    assert_equal 1.0, Fit.settle(0.999).scale
    result = Fit.solve(:kind => "plan", :drawing_m => [[2, 0], [2.01, 0]], :model_m => [[0, 0, 0], [0.01, 0, 0]])
    assert_equal 1.0, result.scale.scale
  end

  def test_a_turned_plan_lands_both_points_and_lies_at_the_first_points_height
    fit = Fit.solve(:kind => "plan", :drawing_m => [[0, 0], [10, 0]], :model_m => [[5, 5, 3.2], [5, 15, 3.2]])

    assert_in_delta 90.0, fit.turn_deg, 1e-9
    assert_equal [1.0, true, nil], [fit.scale.scale, fit.scale.exact, fit.scale.slip]
    assert_points [5, 15, 3.2], fit.to_model([10, 0])
    assert_points [4, 5, 3.2], fit.to_model([0, 1])
    assert_empty fit.warnings
    assert_equal [0.0, 0.0, 1.0], fit.normal
  end

  def test_each_unit_slip_and_its_inverse_is_taken_exactly_and_named
    assert_equal 14, Fit::SLIPS.length
    Fit::SLIPS.each do |slip|
      factor = slip.fetch("factor")
      fit = Fit.solve(:kind => "plan", :drawing_m => [[1, 1], [11, 1]], :model_m => [[0, 0, 0], [10 * factor, 0, 0]])
      assert_equal factor, fit.scale.scale, slip.inspect
      assert_equal slip, fit.scale.slip
      assert_empty fit.warnings, slip.inspect
    end
    assert_equal({ "drawn" => "ft", "read" => "in", "factor" => 12.0 }, Fit.settle(12.0).slip)
    assert_equal %w[in ft], Fit.settle(1 / 12.0).slip.values_at("drawn", "read")
  end

  def test_a_scale_within_a_tenth_of_a_percent_is_settled_and_one_just_outside_is_not
    assert_equal [1.0, true], Fit.settle(1.0009).to_h.values_at(:scale, :exact)
    assert_equal [1.0, true], Fit.settle(0.9991).to_h.values_at(:scale, :exact)
    assert_equal [1.0011, false], Fit.settle(1.0011).to_h.values_at(:scale, :exact)
    assert_equal 12.0, Fit.settle(12 * 1.0009).scale
    refute Fit.settle(12 * 1.0011).exact
    assert_equal 1 / 25.4, Fit.settle(1.0009 / 25.4).scale
  end

  def test_a_scale_of_1_013_is_used_as_measured_in_amber
    fit = Fit.solve(:kind => "plan", :drawing_m => [[0, 0], [10, 0]], :model_m => [[0, 0, 0], [10.13, 0, 0]])

    assert_in_delta 1.013, fit.scale.scale, 1e-12
    assert_equal ["scaled"], fit.warnings
    assert_in_delta 0.0, fit.point_2_off_m, 1e-12
  end

  def test_a_settled_scale_reports_how_far_point_2_lands_off
    fit = Fit.solve(:kind => "plan", :drawing_m => [[0, 0], [10, 0]], :model_m => [[0, 0, 0], [10.005, 0, 0]])

    assert_in_delta 0.005, fit.point_2_off_m, 1e-12
    assert_equal ["point_2_off"], fit.warnings
  end

  def test_a_placed_rows_placement_gives_point_2s_miss_only_over_the_tolerance
    reads = PhComposer::Underlays::Reads
    off = { "kind" => "plan", "fit" => { "drawing_m" => [[0, 0], [10, 0]], "model_m" => [[0, 0, 3], [10.002, 0, 3]],
                                         "scale" => 1.0 } }
    within = { "kind" => "upright", "fit" => { "drawing_m" => [[0, 0], [10, 0]],
                                               "model_m" => [[0, 0, 0], [10.001, 0, 0]], "scale" => 1.0 } }

    assert_in_delta 0.002, reads.placement(off).fetch("point_2_off_m"), 1e-12
    assert_nil reads.placement(within).fetch("point_2_off_m")
  end

  def test_an_upright_drawing_reads_left_to_right_whichever_point_comes_first
    forward = Fit.solve(:kind => "upright", :drawing_m => [[0, 0], [10, 0]],
                        :model_m => [[0, 0, 3], [10, 0, 3]])
    reverse = Fit.solve(:kind => "upright", :drawing_m => [[10, 0], [0, 0]],
                        :model_m => [[10, 0, 3], [0, 0, 3]])

    refute forward.swapped
    assert reverse.swapped
    assert_equal forward.matrix, reverse.matrix
    assert_equal [0.0, -1.0, 0.0], forward.normal.map { |value| value + 0.0 }
    assert_points [0, 0, 4], forward.to_model([0, 1])
    assert_points [10, 0, 3], forward.to_model([10, 0])
  end

  def test_matching_an_upright_drawings_points_the_wrong_way_turns_it_round_rather_than_mirroring_it
    fit = Fit.solve(:kind => "upright", :drawing_m => [[0, 0], [10, 0]], :model_m => [[10, 0, 3], [0, 0, 3]])

    assert_equal [0.0, 1.0, 0.0], fit.normal.map { |value| value + 0.0 }
    assert_points [10, 0, 4], fit.to_model([0, 1])
    assert_operator determinant(fit.matrix), :>, 0
  end

  def test_an_upright_drawing_not_quite_level_is_amber_and_one_far_off_is_refused
    amber = Fit.solve(:kind => "upright", :drawing_m => [[0, 0], [10, 0.06]], :model_m => [[0, 0, 0], [10, 0, 0]])
    assert_equal ["not_level", "point_2_off"], amber.warnings
    assert_in_delta 0.006, amber.rise, 1e-12

    level = Fit.solve(:kind => "upright", :drawing_m => [[0, 0], [10, 0.04]], :model_m => [[0, 0, 0], [10, 0, 0]])
    refute_includes level.warnings, "not_level"

    error = assert_raises(PhComposer::CodedError) do
      Fit.solve(:kind => "upright", :drawing_m => [[0, 0], [10, 0.6]], :model_m => [[0, 0, 0], [10, 0, 0]])
    end
    assert_equal "underlay.points_not_level", error.code
  end

  def test_the_same_point_twice_in_the_drawing_or_the_model_is_refused
    [[[[1, 1], [1.005, 1]], [[0, 0, 0], [5, 0, 0]]],
     [[[0, 0], [5, 0]], [[2, 2, 0], [2, 2.009, 1]]]].each do |drawing, model|
      %w[plan upright].each do |kind|
        error = assert_raises(PhComposer::CodedError) do
          Fit.solve(:kind => kind, :drawing_m => drawing, :model_m => model)
        end
        assert_equal "underlay.points_coincide", error.code
      end
    end
  end

  def test_every_fit_lands_point_1_and_keeps_its_handedness
    random = Random.new(798)
    200.times do |index|
      kind = index.even? ? "plan" : "upright"
      p1 = [random.rand(-50.0..50.0), random.rand(-50.0..50.0)]
      p2 = [p1[0] + random.rand(0.5..30.0) * [-1, 1].sample(:random => random), p1[1] + random.rand(-0.01..0.01)]
      p2[1] = random.rand(-50.0..50.0) if kind == "plan"
      q1 = [random.rand(-50.0..50.0), random.rand(-50.0..50.0), random.rand(0.0..30.0)]
      q2 = [random.rand(-50.0..50.0), random.rand(-50.0..50.0), q1[2]]
      fit = Fit.solve(:kind => kind, :drawing_m => [p1, p2], :model_m => [q1, q2])

      assert_operator determinant(fit.matrix), :>, 0, "fit #{index}"
      assert_points fit.model_m.first, fit.to_model(fit.drawing_m.first)
      assert_in_delta fit.scale.scale**3, determinant(fit.matrix), 1e-6 * (fit.scale.scale**3)
    end
  end

  def test_typed_points_go_as_drawn_or_at_an_angle_and_an_upright_drawing_needs_the_angle
    drawing = [[0, 0], [3, 4]]
    as_drawn = Fit.typed_model_m(:kind => "plan", :drawing_m => drawing, :point_1_m => [1, 1, 3], :distance_m => 10)
    assert_points [7, 9, 3], as_drawn.last
    angled = Fit.typed_model_m(:kind => "upright", :drawing_m => drawing, :point_1_m => [0, 0, 0], :distance_m => 2,
                               :angle_deg => 90)
    assert_points [0, 2, 0], angled.last
    error = assert_raises(PhComposer::CodedError) do
      Fit.typed_model_m(:kind => "upright", :drawing_m => drawing, :point_1_m => [0, 0, 0], :distance_m => 2)
    end
    assert_equal "validation.failed", error.code
  end

  private

  def assert_points(expected, actual)
    expected.zip(actual).each { |want, got| assert_in_delta want, got, 1e-9, actual.inspect }
  end

  def determinant(matrix)
    x = matrix[0, 3]
    y = matrix[4, 3]
    z = matrix[8, 3]
    (x[0] * ((y[1] * z[2]) - (y[2] * z[1]))) - (y[0] * ((x[1] * z[2]) - (x[2] * z[1]))) +
      (z[0] * ((x[1] * y[2]) - (x[2] * y[1])))
  end
end
