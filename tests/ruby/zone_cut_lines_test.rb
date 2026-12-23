# frozen_string_literal: true

require_relative "../test_helper"

# The lines that cut one Face into regions, worked out without a host.
class ZoneCutLinesTest < PhComposerTestCase
  LINES = PhComposer::Zones::CutLines
  TOLERANCE_M = PhComposer::Zones::Adjacency::POINT_TOLERANCE_M

  def test_a_side_two_outlines_share_is_drawn_once
    assert_equal [[[4, 0], [4, 3]]], lines([box(0, 0, 4, 3), box(4, 0, 9, 3)], [box(0, 0, 9, 3)])
  end

  def test_a_side_shared_in_part_is_broken_where_the_other_outlines_turn
    assert_equal [[[4, 0], [4, 1]], [[4, 1], [4, 3]], [[4, 1], [9, 1]]],
                 lines([box(0, 0, 4, 3), box(4, 0, 9, 1)], [box(0, 0, 9, 3)])
  end

  def test_nothing_is_drawn_along_the_boundary_or_a_hole
    shape = [box(0, 0, 9, 3), box(4, 1, 5, 2)]

    assert_equal [[[4, 0], [4, 1]], [[4, 2], [4, 3]]], lines([box(0, 0, 4, 3)], shape)
  end

  def test_an_island_is_drawn_whole
    assert_equal 4, lines([box(1, 1, 2, 2)], [box(0, 0, 9, 3)]).length
  end

  # Two points SketchUp takes for one are one here, and the Face's own corner is the one kept.
  def test_points_within_the_tolerance_are_the_face_corner
    near = TOLERANCE_M / 2

    assert_equal [[[4, 0], [4, 3]]],
                 lines([[[0, 0], [4 + near, near], [4, 3], [0, 3]]], [[[0, 0], [4, 0], [9, 0], [9, 3], [4, 3], [0, 3]]])
  end

  private

  def box(west, south, east, north)
    [[west, south], [east, south], [east, north], [west, north]]
  end

  # In the z = 2 plane, as sorted [x, y] pairs.
  def lines(outlines, boundary)
    lifted = [outlines, boundary].map { |loops| loops.map { |loop| loop.map { |x, y| [x.to_f, y.to_f, 2.0] } } }
    LINES.call(*lifted, TOLERANCE_M).map { |line| line.map { |point| point.first(2) }.sort }.sort
  end
end
