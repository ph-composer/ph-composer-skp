# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../src/ph_composer/features/zones/install"

# The grade as heights in plan, its line on one wall and the wall's outline split by that line. Pure: no
# SketchUp, only points in metres.
class ZoneGradeGeometryTest < PhComposerTestCase
  GRADE = PhComposer::Zones::Grade

  # An upright wall from (x0, y0) to (x1, y1) in plan, between two heights, facing right of its direction.
  def wall(x0, y0, x1, y1, bottom = 0.0, top = 3.0)
    length = Math.hypot(x1 - x0, y1 - y0)
    normal = [(y1 - y0) / length, -(x1 - x0) / length, 0.0]
    [[[[x0, y0, bottom], [x1, y1, bottom], [x1, y1, top], [x0, y0, top]]], normal]
  end

  def split(loops, normal, surface)
    line = GRADE::WallLine.call(:loops_m => loops, :normal => normal, :surface => surface)
    return line unless line.ok?

    [line, GRADE::Pieces.call(loops.map { |loop| loop.map { |point| line.basis.project(point) } }, line.points)]
  end

  # Two triangles per square of `step_m` over a plan box, each corner at the height `height` gives it.
  def terrain(x0, y0, x1, y1, step_m, &height)
    columns = ((x1 - x0) / step_m).round
    rows = ((y1 - y0) / step_m).round
    corner = ->(i, j) { [x0 + (i * step_m), y0 + (j * step_m)].then { |x, y| [x, y, height.call(x, y)] } }
    triangles = (0...columns).to_a.product((0...rows).to_a).flat_map do |i, j|
      [[corner.call(i, j), corner.call(i + 1, j), corner.call(i + 1, j + 1)],
       [corner.call(i, j), corner.call(i + 1, j + 1), corner.call(i, j + 1)]]
    end
    GRADE::Surface.from_triangles(triangles)
  end

  def quad(x0, y0, x1, y1, z)
    [[[x0, y0, z], [x1, y0, z], [x1, y1, z]], [[x0, y0, z], [x1, y1, z], [x0, y1, z]]]
  end

  def test_a_height_cuts_a_wall_into_a_ground_and_an_outdoors_piece
    loops, normal = wall(0, 0, 4, 0)
    line, pieces = split(loops, normal, GRADE::Surface.flat(1.2))

    assert_equal [[0.0, 1.2], [4.0, 1.2]], line.points.map { |point| point.map { |value| value.round(9) } }
    assert_equal :cut, pieces.kind
    assert_in_delta 4.8, pieces.below_area_m2
    assert_in_delta 7.2, pieces.above_area_m2
    assert_in_delta 4.0, pieces.line_m
    assert_equal [1, 1], [pieces.below.length, pieces.above.length]
    assert_equal 4, pieces.below.first.first.length
  end

  def test_a_height_below_or_above_the_whole_wall_leaves_it_on_one_side
    loops, normal = wall(0, 0, 4, 0, 1.0, 3.0)

    assert_equal :above, split(loops, normal, GRADE::Surface.flat(1.0)).last.kind
    assert_equal :above, split(loops, normal, GRADE::Surface.flat(-2.0)).last.kind
    assert_equal :below, split(loops, normal, GRADE::Surface.flat(3.0)).last.kind
  end

  def test_one_sloped_face_gives_a_sloped_line_meeting_the_foot_of_the_wall
    surface = GRADE::Surface.from_triangles([[[-1, -5, -0.1], [9, -5, 0.9], [9, 5, 0.9]],
                                             [[-1, -5, -0.1], [9, 5, 0.9], [-1, 5, -0.1]]])
    loops, normal = wall(0, 0, 8, 0)
    line, pieces = split(loops, normal, surface)

    assert_equal 2, line.points.length
    assert_in_delta 0.0, line.points.first[1], 1.0e-9
    assert_in_delta 0.8, line.points.last[1], 1.0e-9
    assert_equal :cut, pieces.kind
    assert_in_delta 3.2, pieces.below_area_m2, 1.0e-9
    assert_equal 3, pieces.below.first.first.length
  end

  def test_a_terrain_of_many_triangles_reads_a_smooth_line_simplified_to_a_few_points
    surface = terrain(-2, -2, 12, 4, 0.05) { |x, _y| 1.0 + (0.5 * Math.sin(x / 2.0)) }
    loops, normal = wall(0, 0, 10, 0)
    line, pieces = split(loops, normal, surface)

    assert_operator line.points.length, :<, 30
    assert_operator line.points.length, :>, 4
    line.points.each { |u, w| assert_in_delta 1.0 + (0.5 * Math.sin(u / 2.0)), w, 0.011 }
    assert_equal :cut, pieces.kind
    assert_in_delta 30.0, pieces.below_area_m2 + pieces.above_area_m2, 1.0e-6
  end

  def test_a_line_is_simplified_to_ten_millimetres_keeping_both_ends
    surface = terrain(-1, -1, 5, 1, 0.5) { |x, _y| x == 2.0 ? 1.004 : 1.0 }
    loops, normal = wall(0, 0, 4, 0)
    line, = split(loops, normal, surface)

    assert_equal [[0.0, 1.0], [4.0, 1.0]], line.points.map { |point| point.map { |value| value.round(6) } }
  end

  def test_a_step_in_the_surface_is_a_straight_rise_in_the_line_and_one_piece_below
    surface = GRADE::Surface.from_triangles(quad(-1, -1, 3, 1, 0.5) + quad(3, -1, 7, 1, 1.5))
    loops, normal = wall(0, 0, 6, 0)
    line, pieces = split(loops, normal, surface)

    assert_equal [[0.0, 0.5], [3.0, 0.5], [3.0, 1.5], [6.0, 1.5]],
                 line.points.map { |point| point.map { |value| value.round(9) } }
    assert_equal :cut, pieces.kind
    assert_equal 1, pieces.below.length
    assert_in_delta 6.0, pieces.below_area_m2, 1.0e-9
    assert_in_delta 7.0, pieces.line_m, 1.0e-9
    assert_equal 6, pieces.below.first.first.length
  end

  # A window well: the surface drops into a pit beside part of the wall, and the line runs down into it.
  def test_a_pit_at_part_of_a_wall_dips_the_line_there
    surface = GRADE::Surface.from_triangles(quad(-1, -2, 2, 1, 1.0) + quad(2, -2, 3, -1, 1.0) +
                                            quad(2, -1, 3, 1, 0.2) + quad(3, -2, 6, 1, 1.0))
    loops, normal = wall(0, 0, 5, 0)
    line, pieces = split(loops, normal, surface)

    assert_equal [[0.0, 1.0], [2.0, 1.0], [2.0, 0.2], [3.0, 0.2], [3.0, 1.0], [5.0, 1.0]],
                 line.points.map { |point| point.map { |value| value.round(9) } }
    assert_in_delta 4.2, pieces.below_area_m2, 1.0e-9
  end

  # Terrain drawn up to the building and stopping there: the wall's foot lies on triangle edges, never
  # inside a triangle.
  def test_a_surface_with_a_hole_exactly_at_the_walls_reaches_them
    ring = quad(-3, -3, 7, 0, 1.0) + quad(-3, 4, 7, 7, 1.0) + quad(-3, 0, 0, 4, 1.0) + quad(4, 0, 7, 4, 1.0)
    surface = GRADE::Surface.from_triangles(ring)
    [wall(0, 0, 4, 0), wall(4, 0, 4, 4), wall(4, 4, 0, 4), wall(0, 4, 0, 0)].each do |loops, normal|
      line, pieces = split(loops, normal, surface)
      assert line.ok?, line.status.inspect
      assert_equal :cut, pieces.kind
      assert_in_delta 4.0, pieces.below_area_m2, 1.0e-9
    end
  end

  def test_a_surface_that_stops_short_of_a_wall_does_not_reach_it
    surface = GRADE::Surface.from_triangles(quad(-1, -1, 2.5, 1, 1.0))
    loops, normal = wall(0, 0, 4, 0)

    assert_equal :surface_missing, split(loops, normal, surface).status
  end

  def test_two_surfaces_at_different_heights_over_one_wall_are_ambiguous
    surface = GRADE::Surface.from_triangles(quad(-1, -1, 5, 1, 1.0) + quad(1, -1, 2, 1, 1.5))
    loops, normal = wall(0, 0, 4, 0)

    assert_equal :surface_ambiguous, split(loops, normal, surface).status
  end

  # Two planes, each one triangle over the whole wall, that cross under its middle: they agree there and
  # nowhere else, so only the heights at the wall's ends tell them apart.
  def test_two_planes_crossing_under_a_wall_are_ambiguous_in_either_order
    level = [[[-10, -1, 1.0], [10, -1, 1.0], [0, 10, 1.0]]]
    sloped = level.map { |triangle| triangle.map { |x, y, _z| [x, y, x / 2.0] } }
    loops, normal = wall(0, 0, 4, 0)

    [level + sloped, sloped + level].each do |triangles|
      assert_equal :surface_ambiguous, split(loops, normal, GRADE::Surface.from_triangles(triangles)).status
    end
  end

  def test_upright_faces_of_a_surface_are_left_out_as_risers
    riser = [[[3, -1, 0.5], [3, 1, 0.5], [3, 1, 1.5]], [[3, -1, 0.5], [3, 1, 1.5], [3, -1, 1.5]]]
    surface = GRADE::Surface.from_triangles(quad(-1, -1, 3, 1, 0.5) + riser + quad(3, -1, 7, 1, 1.5))

    assert_equal 4, surface.triangles.length
  end

  def test_a_leaning_wall_is_cut_by_a_height_only
    loops = [[[0, 0, 0], [4, 0, 0], [4, 1, 3], [0, 1, 3]]]
    normal = PhComposer::Vector3.normalize([0, -3, 1])
    _line, pieces = split(loops, normal, GRADE::Surface.flat(1.5))

    assert_equal :cut, pieces.kind
    assert_in_delta 4.0 * Math.hypot(1, 3) / 2.0, pieces.below_area_m2, 1.0e-9
    assert_equal :wall_leans, split(loops, normal, GRADE::Surface.from_triangles(quad(-1, -1, 5, 2, 1.0))).status
  end

  def test_an_l_shaped_outline_is_cut_into_its_pieces
    loops = [[[0, 0, 0], [6, 0, 0], [6, 0, 1], [2, 0, 1], [2, 0, 3], [0, 0, 3]]]
    _line, pieces = split(loops, [0.0, -1.0, 0.0], GRADE::Surface.flat(2.0))

    assert_equal :cut, pieces.kind
    assert_in_delta 8.0, pieces.below_area_m2, 1.0e-9
    assert_in_delta 2.0, pieces.above_area_m2, 1.0e-9
    assert_equal 6, pieces.below.first.first.length
    assert_in_delta 2.0, pieces.line_m, 1.0e-9
  end

  # A line through the lower notch of an L leaves two pieces above it on one wall.
  def test_a_line_crossing_a_notch_leaves_two_pieces_on_one_side
    loops = [[[0, 0, 0], [2, 0, 0], [2, 0, 2], [4, 0, 2], [4, 0, 0], [6, 0, 0], [6, 0, 3], [0, 0, 3]]]
    _line, pieces = split(loops, [0.0, -1.0, 0.0], GRADE::Surface.flat(1.0))

    assert_equal [2, 1], [pieces.below.length, pieces.above.length]
    assert_in_delta 4.0, pieces.below_area_m2, 1.0e-9
  end

  def test_a_gable_wall_is_cut_below_its_slopes
    loops = [[[0, 0, 0], [6, 0, 0], [6, 0, 3], [3, 0, 5], [0, 0, 3]]]
    _line, pieces = split(loops, [0.0, -1.0, 0.0], GRADE::Surface.flat(4.0))

    assert_equal :cut, pieces.kind
    assert_in_delta 1.5, pieces.above_area_m2, 1.0e-9
    assert_in_delta 3.0, pieces.line_m, 1.0e-9
    assert_equal 3, pieces.above.first.first.length
  end

  # A curved wall drawn as 12 flat Faces: each takes its own line, and the lines of neighbours meet at their
  # shared corner because the surface is read there by both.
  def test_the_lines_of_a_curved_wall_of_twelve_faces_meet_at_their_corners
    surface = terrain(-8, -8, 8, 8, 0.25) { |x, y| 1.0 + (0.1 * x) + (0.05 * y * y) }
    corners = (0..12).map { |index| [5.0 * Math.cos(index * Math::PI / 12), 5.0 * Math.sin(index * Math::PI / 12)] }
    ends = corners.each_cons(2).map do |(x0, y0), (x1, y1)|
      loops, normal = wall(x0, y0, x1, y1)
      line, pieces = split(loops, normal, surface)
      assert_equal :cut, pieces.kind
      [line.basis.unproject(line.points.first), line.basis.unproject(line.points.last)]
    end
    ends.each_cons(2) do |(_left_start, left_end), (right_start, _right_end)|
      left_end.zip(right_start).each { |left, right| assert_in_delta left, right, 1.0e-9 }
    end
  end

  def test_a_hole_above_or_below_the_line_stays_in_its_piece_and_one_crossed_is_reported
    outer = [[0, 0, 0], [6, 0, 0], [6, 0, 3], [0, 0, 3]]
    hole = ->(bottom, top) { [[2, 0, bottom], [2, 0, top], [4, 0, top], [4, 0, bottom]] }
    normal = [0.0, -1.0, 0.0]

    _line, above = split([outer, hole.call(2.0, 2.5)], normal, GRADE::Surface.flat(1.0))
    assert_equal :cut, above.kind
    assert_equal 2, above.above.first.length
    assert_in_delta 18.0 - 6.0 - 1.0, above.above_area_m2, 1.0e-9
    assert_in_delta 6.0, above.line_m, 1.0e-9

    _line, below = split([outer, hole.call(0.5, 1.0)], normal, GRADE::Surface.flat(2.0))
    assert_equal 2, below.below.first.length
    assert_in_delta 12.0 - 1.0, below.below_area_m2, 1.0e-9

    _line, crossed = split([outer, hole.call(0.5, 2.0)], normal, GRADE::Surface.flat(1.0))
    assert_equal :hole_crossed, crossed.kind
  end

  def test_a_step_rising_through_a_hole_crosses_it
    outer = [[0, 0, 0], [4, 0, 0], [4, 0, 3], [0, 0, 3]]
    hole = [[1, 0, 1], [1, 0, 2], [3, 0, 2], [3, 0, 1]]
    pieces = GRADE::Pieces.call([outer, hole].map { |loop| loop.map { |x, _y, z| [x.to_f, z.to_f] } },
                                [[0.0, 0.5], [2.0, 0.5], [2.0, 2.5], [4.0, 2.5]])

    assert_equal :hole_crossed, pieces.kind
  end

  # A diamond-shaped hole with the step rising through its top and bottom corners.
  def test_a_step_rising_through_the_corners_of_a_hole_crosses_it
    outer = [[0.0, 0.0], [4.0, 0.0], [4.0, 3.0], [0.0, 3.0]]
    diamond = [[1.0, 1.5], [2.0, 2.0], [3.0, 1.5], [2.0, 1.0]]
    line = [[0.0, 0.5], [2.0, 0.5], [2.0, 2.5], [4.0, 2.5]]

    assert_equal :hole_crossed, GRADE::Pieces.call([outer, diamond], line).kind
    beside = [[0.0, 0.5], [1.0, 0.5], [1.0, 2.5], [4.0, 2.5]]
    assert_equal :cut, GRADE::Pieces.call([outer, [[1.0, 1.0], [3.0, 1.0], [3.0, 2.0], [1.0, 2.0]]], beside).kind
  end

  def test_a_piece_exactly_ten_millimetres_thick_is_cut_off
    loops, normal = wall(0, 0, 4, 0)

    assert_equal :cut, split(loops, normal, GRADE::Surface.flat(2.99)).last.kind
  end

  def test_a_sliver_at_the_top_or_bottom_stays_with_its_neighbour
    loops, normal = wall(0, 0, 4, 0)

    assert_equal :below, split(loops, normal, GRADE::Surface.flat(2.995)).last.kind
    assert_equal :above, split(loops, normal, GRADE::Surface.flat(0.004)).last.kind
    assert_equal :cut, split(loops, normal, GRADE::Surface.flat(0.02)).last.kind
  end

  # The line dips below the foot of the wall over all but a corner: the corner's scrap stays Outdoors.
  def test_a_sliver_at_a_corner_stays_with_its_neighbour
    surface = GRADE::Surface.from_triangles(quad(-1, -1, 3.95, 1, -0.5) + quad(3.95, -1, 5, 1, 0.05))
    loops, normal = wall(0, 0, 4, 0)
    _line, pieces = split(loops, normal, surface)

    assert_equal :above, pieces.kind
    assert_in_delta 12.0, pieces.above_area_m2, 1.0e-9
  end
end
