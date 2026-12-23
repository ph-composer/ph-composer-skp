# frozen_string_literal: true

require_relative "../test_helper"

# The flat overlay that cuts concave and holed Faces, on its own: against shapes worked out by hand,
# and against FloorOverlap, which measures a shared area by slicing and shares no code with it.
class ZonePolygonOverlayTest < PhComposerTestCase
  OVERLAY = PhComposer::Zones::PolygonOverlay
  SLICED = PhComposer::Spaces::FloorOverlap
  ROUNDOFF_M = PhComposer::Zones::Overlap::ROUNDOFF_M

  def test_a_hole_inside_the_other_shape_stays_a_hole
    parts = overlay([box(0, 0, 10, 10), box(4, 4, 6, 6)], [box(2, 2, 8, 8)])

    assert_equal [2], parts.shared.map(&:length)
    assert_in_delta 32.0, OVERLAY.area(parts.shared.first)
    assert_equal [2], parts.left_rest.map(&:length)
    assert_in_delta 64.0, OVERLAY.area(parts.left_rest.first)
    assert_equal [4.0], areas(parts.right_rest)
  end

  def test_matching_holes_need_no_cut
    shape = [box(0, 0, 10, 10), box(4, 4, 6, 6)]
    parts = overlay(shape, shape.map(&:reverse))

    assert_equal [2], parts.shared.map(&:length)
    assert_empty parts.left_rest + parts.right_rest
  end

  def test_two_parts_that_touch_at_a_point_stay_two_parts
    without_northwest = [[0, 0], [4, 0], [4, 4], [2, 4], [2, 2], [0, 2]]
    without_southeast = [[0, 0], [2, 0], [2, 2], [4, 2], [4, 4], [0, 4]]
    parts = overlay([without_northwest], [without_southeast])

    assert_equal [4.0, 4.0], areas(parts.shared)
    assert_equal [[4.0], [4.0]], [areas(parts.left_rest), areas(parts.right_rest)]
  end

  def test_an_outline_that_crosses_itself_is_not_compared
    bow = [[0, 0], [4, 4], [4, 0], [0, 4]]

    assert_nil overlay([box(0, 0, 4, 4)], [bow])
  end

  def test_a_hole_touching_the_outline_at_a_corner_is_pinched
    parts = overlay([box(0, 0, 10, 10)], [[[5, 0], [7, 3], [5, 6], [3, 3]]])

    assert_equal 1, parts.left_rest.length
    assert OVERLAY.pinched?(parts.left_rest.first, ROUNDOFF_M)
    refute OVERLAY.pinched?(parts.shared.first, ROUNDOFF_M)
  end

  def test_corners_within_roundoff_make_no_parts_of_their_own
    noisy = [[1.0e-13, 0.0], [8.0, -1.0e-13], [8.0, 4.0 + 1.0e-12], [3.0, 4.0], [3.0 - 1.0e-12, 8.0], [0.0, 8.0]]
    parts = overlay([noisy], [box(0, 0, 8, 8)])

    assert_equal 1, parts.shared.length
    assert_empty parts.left_rest
    assert_equal [20.0], areas(parts.right_rest)
  end

  def test_a_notch_outside_the_shape_is_not_a_narrow_place_but_a_neck_is
    notch = [[0, 0], [4, 0], [4, 4], [2.002, 4], [2.002, 1], [1.998, 1], [1.998, 4], [0, 4]]
    neck = [[0, 0], [4, 0], [4, 1.998], [2, 1.998], [2, 2.002], [4, 2.002], [4, 4], [0, 4]]
    bridge = [[0, 0], [2, 0], [2, 1.998], [3, 1.998], [3, 0], [5, 0],
              [5, 4], [3, 4], [3, 2.002], [2, 2.002], [2, 4], [0, 4]]

    assert OVERLAY.narrower_than?([notch], 0.01), "its 4 mm edge is under the limit"
    refute OVERLAY.narrower_than?([notch], 0.003)
    refute OVERLAY.narrower_than?([neck], 0.003)
    assert OVERLAY.narrower_than?([bridge], 0.01)
  end

  # Grid outlines make edges run together, corners land on edges and shapes touch at points.
  def test_random_shapes_agree_with_the_sliced_area_and_conserve_both_originals
    random = Random.new(787)
    400.times do |round|
      left, right = Array.new(2) { random_shape(random, round.even? ? 1.0 : 0.618) }
      parts = overlay(left, right)

      refute_nil parts, [left, right].inspect
      shared = areas(parts.shared).sum
      expected = SLICED.send(:shared_area_m2, *[left, right].map { |shape| SLICED.send(:plan_edges, shape) })

      assert_in_delta expected, shared, 1.0e-7, [left, right].inspect
      assert_in_delta OVERLAY.area(left) - expected, areas(parts.left_rest).sum, 1.0e-7
      assert_in_delta OVERLAY.area(right) - expected, areas(parts.right_rest).sum, 1.0e-7
    end
  end

  private

  def overlay(left, right)
    OVERLAY.call(*[left, right].map { |shape| shape.map { |loop| loop.map { |point| point.map(&:to_f) } } }, ROUNDOFF_M)
  end

  def areas(parts)
    parts.map { |part| OVERLAY.area(part).round(9) }
  end

  def box(west, south, east, north)
    [[west, south], [east, south], [east, north], [west, north]].map { |point| point.map(&:to_f) }
  end

  # A skyline over a straight base, sheared so that edges also cross at odd angles, sometimes with a
  # hole in its base strip.
  def random_shape(random, shear)
    west = random.rand(4)
    south = random.rand(4)
    heights = Array.new(2 + random.rand(4)) { 3 + random.rand(5) }
    top = heights.each_with_index.flat_map { |height, step| [[step * 2, height], [(step + 1) * 2, height]] }
    outline = [[0, 0]] + top + [[heights.length * 2, 0]]
    outline = outline.each_with_index.reject { |point, index| point == outline[index - 1] }.map(&:first)
    loops = [outline]
    loops << [[1, 1], [2, 1], [2, 2], [1, 2]] if random.rand(3).zero?
    slope = shear == 1.0 ? 0.0 : shear * random.rand(3)
    loops.map { |loop| loop.map { |x, y| [west + x + (slope * y), (south + y).to_f] } }
  end
end
