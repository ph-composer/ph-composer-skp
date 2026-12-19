# frozen_string_literal: true

require_relative "test_helper"

class PlanOutlineTest < Minitest::Test
  PO = PhComposer::PlanOutline

  def test_normalizes_convex_concave_cw_ccw_and_closed_ring_outlines
    rect_cw = PO.normalize!([[0, 0], [0, 4], [5, 4], [5, 0], [0, 0]])
    assert_equal [[5.0, 0.0], [5.0, 4.0], [0.0, 4.0], [0.0, 0.0]], rect_cw.points_m
    assert_in_delta 20.0, rect_cw.area_m2, 1.0e-9

    l_shape = PO.normalize!([[0, 0], [6, 0], [6, 2], [2, 2], [2, 5], [0, 5]])
    assert_equal 6, l_shape.points_m.length
    assert_in_delta 18.0, l_shape.area_m2, 1.0e-9

    u_shape = PO.normalize!([[0, 0], [6, 0], [6, 4], [4, 4], [4, 1], [2, 1], [2, 4], [0, 4]])
    assert_equal 8, u_shape.points_m.length
    assert_in_delta 18.0, u_shape.area_m2, 1.0e-9

    t_shape = PO.normalize!([[2, 0], [4, 0], [4, 3], [6, 3], [6, 5], [0, 5], [0, 3], [2, 3]])
    assert_equal 8, t_shape.points_m.length
    assert_in_delta 18.0, t_shape.area_m2, 1.0e-9
  end

  def test_simplifies_collinear_vertices_and_handles_large_coordinates
    with_mid = PO.normalize!([[0, 0], [2.5, 0], [5, 0], [5, 4], [0, 4]])
    assert_equal [[0.0, 0.0], [5.0, 0.0], [5.0, 4.0], [0.0, 4.0]], with_mid.points_m

    offset = 1.0e6
    shifted = PO.normalize!([[offset, offset], [offset + 10.0, offset],
                             [offset + 10.0, offset + 5.0], [offset, offset + 5.0]])
    assert_in_delta 50.0, shifted.area_m2, 1.0e-6
  end

  def test_rejects_invalid_outlines
    invalid_cases = {
      "non-array" => "bad",
      "too few points" => [[0, 0], [1, 0]],
      "wrong point length" => [[0, 0, 0], [1, 0], [1, 1]],
      "nan coordinate" => [[0, 0], [Float::NAN, 0], [1, 1]],
      "infinity coordinate" => [[0, 0], [Float::INFINITY, 0], [1, 1]],
      "string coordinate" => [["0", 0], [1, 0], [1, 1]],
      "short edge" => [[0, 0], [0.005, 0], [1, 1], [0, 1]],
      "duplicate vertex" => [[0, 0], [0, 0], [5, 0], [5, 4]],
      "tiny area" => [[0, 0], [0.1, 0], [0.1, 0.05], [0, 0.05]],
      "all collinear" => [[0, 0], [2, 0], [4, 0], [6, 0]],
      "foldback spike" => [[0, 0], [4, 0], [2, 0], [4, 0], [4, 4], [0, 4]],
      "bowtie crossing" => [[0, 0], [4, 4], [4, 0], [0, 4]],
      "touching non-adjacent vertex" => [[0, 0], [4, 0], [4, 4], [2, 0], [0, 4]]
    }
    invalid_cases.each do |label, points|
      error = assert_raises(PhComposer::CodedError, label) { PO.normalize!(points) }
      assert_equal "geometry.invalid", error.code, label
    end
  end

  def test_check_heights_validates_finite_clearance
    assert_equal [-3.0, 0.0], PO.check_heights!(-3, 0)
    assert_equal [0.0, 3.2], PO.check_heights!(0.0, 3.2)

    [[3.0, 3.0], [3.0, 2.0], [0.0, 0.005], [Float::NAN, 3.0], [0.0, Float::INFINITY]].each do |base, top|
      error = assert_raises(PhComposer::CodedError) { PO.check_heights!(base, top) }
      assert_equal "geometry.invalid", error.code
    end
  end
end
