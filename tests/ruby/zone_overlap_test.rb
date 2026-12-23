# frozen_string_literal: true

require_relative "../test_helper"

# The pure SI overlap geometry the adjacency solver decides with. No SketchUp here, so every
# candidate, sliver and modelling-error case is settled before any geometry could move.
class ZoneOverlapTest < PhComposerTestCase
  OVERLAP = PhComposer::Zones::Overlap
  TOLERANCES = {
    :plane_tolerance_m => PhComposer::Zones::Adjacency::PLANE_TOLERANCE_M,
    :angle_tolerance_degrees => PhComposer::Zones::Adjacency::NORMAL_ANGLE_TOLERANCE_DEGREES,
    :point_tolerance_m => PhComposer::Zones::Adjacency::POINT_TOLERANCE_M
  }.freeze
  L_SHAPE = [[0, 0], [8, 0], [8, 4], [3, 4], [3, 8], [0, 8]].freeze
  U_SHAPE = [[0, 0], [10, 0], [10, 8], [7, 8], [7, 3], [3, 3], [3, 8], [0, 8]].freeze
  COURTYARD = [[4, 3], [6, 3], [6, 7], [4, 7]].freeze

  def test_identical_facing_outlines_are_a_full_match_with_no_split
    result = between(wall(0, 4, 0, 3), wall(0, 4, 0, 3, :facing => :west))

    assert_equal :full, result.kind
    assert result.paired?
    assert_in_delta 12.0, result.area_m2
  end

  def test_a_half_shared_wall_is_a_partial_match_carrying_the_shared_outline
    result = between(wall(0, 4, 0, 3), wall(2, 6, 0, 3, :facing => :west))

    assert_equal :partial, result.kind
    assert result.paired?
    assert_in_delta 6.0, result.area_m2
    assert_equal 4, result.polygon_m.length
    assert(result.polygon_m.all? { |point| point[0].abs < 1.0e-9 })
    assert_in_delta 2.0, result.polygon_m.map { |point| point[1] }.min
    assert_in_delta 4.0, result.polygon_m.map { |point| point[1] }.max
  end

  def test_a_wall_wholly_inside_a_larger_one_is_partial_on_the_smaller_outline
    result = between(wall(0, 4, 0, 3), wall(1, 3, 0.5, 2.5, :facing => :west))

    assert_equal :partial, result.kind
    assert_in_delta 4.0, result.area_m2
  end

  def test_outlines_that_do_not_meet_are_no_match_at_all
    result = between(wall(0, 4, 0, 3), wall(9, 12, 0, 3, :facing => :west))

    assert_equal :none, result.kind
    refute result.paired?
  end

  def test_faces_on_different_planes_are_no_match
    far = wall(0, 4, 0, 3, :facing => :west, :offset => 1.0)

    assert_equal :none, between(wall(0, 4, 0, 3), far).kind
  end

  def test_an_overlap_under_the_area_threshold_is_a_reported_sliver
    result = between(wall(0, 4, 0, 3), wall(3.999, 8, 0, 3, :facing => :west))

    assert_equal :sliver, result.kind
    refute result.paired?
    assert_includes result.reason, "0.01"
    assert_operator result.area_m2, :<, OVERLAP::MINIMUM_AREA_M2
  end

  # Wide enough to clear the area threshold, too narrow to cut: the width rule is independent.
  def test_an_overlap_wider_than_the_area_threshold_but_narrower_than_the_width_is_still_a_sliver
    result = between(wall(0, 40, 0, 3), wall(39.995, 80, 0, 3, :facing => :west))

    assert_operator result.area_m2, :>, OVERLAP::MINIMUM_AREA_M2
    assert_equal :sliver, result.kind
  end

  def test_the_point_tolerance_is_inclusive_even_with_staggered_corners_and_a_world_offset
    tolerance = TOLERANCES.fetch(:point_tolerance_m)
    [-10_000.0, 0.0, 4.0, 123_456.0, 2_000_000.0].each do |x|
      left = box(x - 4, 0, x, 3)
      assert_contact false, left, box(x - 0.00002, 0.00002, x + 4, 3)
      assert_contact false, left, box(x - tolerance, 0.00002, x + 4, 3)
      assert_contact true, left, box(x - tolerance - 1.0e-9, 0.00002, x + 4, 3)
    end
  end

  def test_a_large_translation_along_the_edge_does_not_change_the_measured_depth
    y = 2_000_000.0
    assert_contact true, box(-4, y, 0, y + 3), box(-0.000025401, y, 4, y + 3)
  end

  def test_nearly_parallel_faces_use_the_same_depth_plane_in_either_order
    level = capture(box(-4, 0, 0, 3).map { |x, y| [x, y, 0] }, [0, 0, 1])
    slope = 0.000003
    normal = PhComposer::Vector3.normalize([slope, 0, 1])
    points = box(-0.0000254, 0, 4, 3).map { |x, y| [x, y, 0.00001 - (slope * x)] }
    [capture(points, normal), capture(points.reverse, normal.map(&:-@))].each do |tilted|
      assert_equal between(level, tilted).kind, between(tilted, level).kind
    end
  end

  def test_straight_subdivisions_do_not_add_depth_checks
    subdivided = L_SHAPE.dup.insert(3, *(1..96).map { |i| [8 - (i / 20.0), 4] })
    neighbour = box(3, 3.99999, 8, 8)
    depth = PhComposer::Zones::ContactDepth
    original = depth.method(:shallow?)
    sizes = []
    measure = lambda do |left, right, *limits, &roundoff|
      sizes << [left.first.size, right.first.size]
      original.call(left, right, *limits, &roundoff)
    end
    vertical = lambda do |plan|
      capture(plan.map { |x, z| [1_000 + (0.6 * x), 0.8 * x, z] }, [0.8, -0.6, 0])
    end
    depth.stub(:shallow?, measure) do
      assert_equal :none, between(flat(subdivided), flat(neighbour)).kind
      assert_equal :none, between(flat(rotate_plan(subdivided)), flat(rotate_plan(neighbour))).kind
      assert_equal :none, between(vertical.call(subdivided), vertical.call(neighbour)).kind
    end
    assert_equal [[6, 4], [6, 4], [6, 4]], sizes
  end

  def test_a_local_peak_counts_even_when_the_rest_of_the_strip_is_shallow
    left = box(0, 0, 10, 10)
    assert_contact true, left, [[9.99996, 0], [20, 0], [20, 10], [10, 10]]
    assert_contact true, left, [[9.99999, 0], [20, 0], [20, 10], [9.99999, 10],
                                [9.99999, 5.01], [9.99, 5.01], [9.99, 5], [9.99999, 5]]
  end

  def test_an_angled_tip_is_measured_to_the_edge_it_crosses
    left = box(-4, -4, 0, 4)
    assert_contact false, left, [[-0.00002, 0], [2, -3], [2, 3]]
    assert_contact true, left, [[-0.000033, 0], [2, -3], [2, 3]]
  end

  def test_depth_at_a_reentrant_corner_is_the_distance_to_the_corner
    assert_contact false, L_SHAPE, box(2.99999, 3.99999, 8, 8)
    assert_contact true, L_SHAPE, box(2.99998, 3.99998, 8, 8)
    assert_contact false, box(0, 0, 10, 10), box(3.99999, 2.99999, 6.00001, 7.00001), :hole => COURTYARD
    assert_contact true, box(0, 0, 10, 10), box(3.99997, 3, 6, 7), :hole => COURTYARD
  end

  def test_a_tip_just_beside_a_distant_corner_is_still_over_the_limit
    y = 5_000_000.0
    left = L_SHAPE.map { |x, height| [x, height + y] }
    assert_contact true, left, [[2.9999745975, y + 4.0000001], [6, y + 5], [4, y + 7]]
  end

  def test_diagonal_penetration_at_a_translated_inside_corner
    y = 2_000_000.0
    left = L_SHAPE.map { |x, height| [x, height + y] }
    tolerance = TOLERANCES.fetch(:point_tolerance_m)
    [0.0, 2.5e-9].each do |excess|
      reach = (tolerance + excess) / Math.sqrt(2)
      assert_contact excess.positive?, left, box(3 - reach, y + 4 - reach, 8, y + 8)
    end
  end

  def test_bends_smaller_than_overlay_roundoff_can_together_exceed_point_tolerance
    [[0, 0], [0, 2_000_000.0], [1_500_000.0, 0]].each do |x, y|
      left = box(x - 4, y, x, y + 3).insert(2, [x + 0.9e-9, y + 1.5])
      right = box(x - 0.0000254, y, x + 4, y + 3) + [[x - 0.0000254009, y + 1.5]]
      assert_contact true, left, right
    end
  end

  def test_one_deeper_region_keeps_the_finding_for_the_pair
    assert_contact false, U_SHAPE, box(0, 7.99999, 10, 11)
    assert_contact true, U_SHAPE, [[0, 7.99999], [10, 7.99997], [10, 11], [0, 11]]
  end

  def test_the_cutoff_follows_a_rotated_edge
    left = rotate_plan(box(-4, 0, 0, 3))
    assert_contact false, left, rotate_plan(box(-TOLERANCES.fetch(:point_tolerance_m), 0, 4, 3))
    assert_contact true, left, rotate_plan(box(-0.00002541, 0, 4, 3))
  end

  def test_a_touch_at_overlay_roundoff_is_quiet_even_when_the_overlay_cannot_join_the_loops
    beside = [[2.9999999991, 3.9999999991], [7.9999999992, 3.9999999993],
              [8.0000000001, 7.9999999998], [2.9999999991, 8.0]]
    assert_nil PhComposer::Zones::PolygonOverlay.call([L_SHAPE], [beside], OVERLAP::ROUNDOFF_M)
    assert_contact false, L_SHAPE, beside
  end

  def test_an_indeterminate_overlay_with_a_deep_tip_still_refuses
    beside = [[2.9999999991, 3.9999999991], [7.9999999992, 3.9999999993],
              [8.0000000001, 7.9999999998], [2.999967, 8.0]]
    assert_nil PhComposer::Zones::PolygonOverlay.call([L_SHAPE], [beside], OVERLAP::ROUNDOFF_M)
    [:up, :down].each do |facing|
      [flat(L_SHAPE), flat(beside, :facing => facing)].permutation.each do |a, b|
        assert_equal :unsupported, between(a, b).kind
      end
    end
  end

  # Every edge is near the other outline, but the middle of the common area is metres deep.
  def test_the_interior_counts_even_when_both_boundaries_are_close
    assert_contact true, box(0, 0, 4, 3), [[0, 0], [2, 0.00001], [4, 0], [4, 3], [0, 3]]
  end

  def test_coplanar_overlapping_faces_pointing_the_same_way_are_overlapping_zones
    result = between(wall(0, 4, 0, 3), wall(2, 6, 0, 3))

    assert_equal :same_normal, result.kind
    refute result.paired?
    assert_in_delta 6.0, result.area_m2
  end

  def test_identical_faces_pointing_the_same_way_are_overlapping_zones
    result = between(wall(0, 4, 0, 3), wall(0, 4, 0, 3))

    assert_equal :same_normal, result.kind
    refute result.paired?
    assert_in_delta 12.0, result.area_m2
  end

  def test_identical_holed_faces_with_the_same_normal_are_overlapping_zones
    hole = [[0, 1, 1], [0, 3, 1], [0, 3, 2], [0, 1, 2]]
    result = between(wall(0, 4, 0, 3, :hole => hole), wall(0, 4, 0, 3, :hole => hole))

    assert_equal :same_normal, result.kind
    refute result.paired?
    assert_in_delta 10.0, result.area_m2
  end

  def test_identical_concave_faces_with_the_same_normal_are_overlapping_zones
    result = between(chevron, chevron)

    assert_equal :same_normal, result.kind
    refute result.paired?
    assert_in_delta 18.0, result.area_m2
  end

  # U over the space between and beyond its legs: one pair of Faces, two separate regions.
  def test_a_u_shape_shares_two_separate_regions_with_one_rectangle
    result = between(flat(U_SHAPE), flat(box(0, 4, 10, 10), :facing => :down))

    assert_equal :partial, result.kind
    assert_equal 2, result.regions_m.length
    assert_equal [1, 1], result.regions_m.map(&:length)
    assert_in_delta 2 * 3.0 * 4.0, result.area_m2
    assert_equal 1, result.left_remainders_m.length
    assert_equal 1, result.right_remainders_m.length
  end

  def test_an_l_shape_is_cut_against_a_rectangle_over_part_of_it
    result = between(flat(L_SHAPE), flat(box(0, 0, 6, 8), :facing => :down))

    assert_equal :partial, result.kind
    assert_in_delta 36.0, result.area_m2
    assert_equal sorted([[0, 0], [6, 0], [6, 4], [3, 4], [3, 8], [0, 8]]), sorted(flat_points(result.polygon_m))
    assert_in_delta 44.0 - 36.0, area_of_plan(result.left_remainders_m.first)
    assert_in_delta 48.0 - 36.0, area_of_plan(result.right_remainders_m.first)
  end

  def test_two_l_shapes_are_cut_against_each_other
    other = [[4, 0], [8, 0], [8, 8], [2, 8], [2, 6], [4, 6]]
    result = between(flat(L_SHAPE), flat(other, :facing => :down))

    assert_equal :partial, result.kind
    assert_equal 2, result.regions_m.length
    assert_in_delta 16.0 + 2.0, result.area_m2
  end

  def test_a_hole_stays_a_hole_in_the_shared_region
    result = between(flat(box(0, 0, 10, 10), :hole => COURTYARD), flat(box(0, 0, 10, 10), :facing => :down))

    assert_equal :partial, result.kind
    assert_equal [2], result.regions_m.map(&:length)
    assert_in_delta 100.0 - 8.0, result.area_m2
    assert_empty result.left_remainders_m
    assert_in_delta 8.0, area_of_plan(result.right_remainders_m.fetch(0))
  end

  # The cut would be a closed line round the smaller courtyard, inside the Face that has it.
  def test_a_cut_that_would_run_round_an_existing_hole_is_reported
    larger = box(2, 2, 8, 8)
    result = between(flat(box(0, 0, 10, 10), :hole => COURTYARD),
                     flat(box(0, 0, 10, 10), :facing => :down, :hole => larger))

    assert_equal :unsupported, result.kind
    assert_includes result.reason, "hole"
    assert_in_delta 64.0, result.area_m2
  end

  def test_a_shared_region_pinched_at_a_point_is_reported
    diamond = [[5, 0], [7, 3], [5, 6], [3, 3]]
    result = between(flat(box(0, 0, 10, 10), :hole => diamond), flat(box(0, 0, 10, 10), :facing => :down))

    assert_equal :unsupported, result.kind
    assert_includes result.reason, "point"
  end

  def test_a_shared_region_touching_the_outline_at_a_point_is_cut
    diamond = [[0, 4], [1, 2], [2, 4], [1, 6]]
    result = between(flat(L_SHAPE), flat(diamond, :facing => :down))

    assert_equal :partial, result.kind
    assert_in_delta 4.0, result.area_m2
    assert_empty result.right_remainders_m
  end

  # The notch of the L is exactly where the rectangle starts, so they share an edge and no area.
  def test_concave_outlines_that_only_share_an_edge_or_a_corner_do_not_meet
    assert_equal :none, between(flat(L_SHAPE), flat(box(3, 4, 8, 8), :facing => :down)).kind
    assert_equal :none, between(flat(L_SHAPE), flat(box(8, 4, 12, 9), :facing => :down)).kind
  end

  def test_concave_outlines_apart_on_one_plane_do_not_meet
    assert_equal :none, between(flat(L_SHAPE), flat(box(20, 0, 24, 4), :facing => :down)).kind
  end

  def test_collinear_vertices_do_not_change_a_concave_cut
    split_edges = [[0, 0], [2, 0], [5, 0], [8, 0], [8, 4], [6, 4], [3, 4], [3, 8], [0, 8], [0, 3]]
    plain = between(flat(L_SHAPE), flat(box(0, 0, 6, 8), :facing => :down))
    subdivided = between(flat(split_edges), flat(box(0, 0, 6, 8), :facing => :down))

    assert_equal :partial, subdivided.kind
    assert_equal sorted(flat_points(plain.polygon_m)), sorted(flat_points(subdivided.polygon_m))
  end

  def test_a_concave_cut_that_leaves_a_sliver_is_skipped_whole
    [box(0, 0, 7.995, 8), box(0, 0, 3.005, 8), box(2.995, 2, 8, 8)].each do |outline|
      result = between(flat(L_SHAPE), flat(outline, :facing => :down))

      assert_equal :sliver, result.kind, outline.inspect
    end
  end

  # The rectangle's side is 5 mm from the line of the notch, but nowhere near the notch itself.
  def test_width_is_judged_across_the_part_and_not_between_unrelated_lines
    result = between(flat(L_SHAPE), flat(box(3.005, 0, 8, 2), :facing => :down))

    assert_equal :partial, result.kind
  end

  def test_concave_faces_with_the_same_normal_report_overlapping_zones
    assert_equal :same_normal, between(flat(L_SHAPE), flat(box(0, 0, 6, 8))).kind
    assert_equal :none, between(flat(L_SHAPE), flat(box(3, 4, 8, 8))).kind
  end

  # The same L on rectangle, with the plane tilted and turned.
  def test_a_concave_cut_on_a_sloped_plane_matches_the_flat_one
    u = [0.6, 0.8, 0.0]
    v = [-0.8 * 0.8, 0.6 * 0.8, 0.6]
    normal = [0.8 * 0.6, -0.6 * 0.6, 0.8]
    lift = lambda do |outline|
      outline.map { |a, b| [0, 1, 2].map { |axis| 30.0 + (u[axis] * a) + (v[axis] * b) } }
    end
    result = between(capture(lift.call(L_SHAPE), normal),
                     capture(lift.call(box(0, 0, 6, 8)).reverse, normal.map(&:-@)))

    assert_equal :partial, result.kind
    assert_in_delta 36.0, result.area_m2
    notch = lift.call([[3, 4]]).first
    distances = result.polygon_m.map { |point| PhComposer::FaceGeometry.send(:distance, point, notch) }
    assert_operator distances.min, :<, 1.0e-9
  end

  def test_a_concave_outline_still_pairs_on_a_full_match
    assert_equal :full, between(chevron, chevron(:facing => :west)).kind
  end

  def test_a_concave_outline_pairs_across_collinear_subdivisions
    left = chevron
    outline = left.outer_loop.dup.insert(1, [0, 0.005, 0], [0, 2, 0])
    right = capture(outline.rotate(1).reverse, [-1, 0, 0])

    result = between(left, right)

    assert_equal :full, result.kind
    assert_equal left.outer_loop, result.polygon_m
    refute_equal left.digest, capture(outline, left.normal).digest
  end

  def test_a_shallow_bend_in_a_concave_outline_is_kept
    left = chevron
    outline = left.outer_loop.dup.insert(1, [0, 2, TOLERANCES.fetch(:point_tolerance_m) / 2])
    right = capture(outline.reverse, [-1, 0, 0])

    assert_equal :sliver, between(left, right).kind
  end

  def test_a_run_of_almost_collinear_vertices_does_not_erase_a_bend
    left = chevron
    # Each inserted vertex is almost on the chord between its immediate neighbors, but
    # the peak is outside the full edge's point tolerance.
    peak = 0.00003
    shoulder = peak * 2.99995 / 3
    outline = left.outer_loop.dup.insert(1, [0, 2.99995, shoulder], [0, 3, peak], [0, 3.00005, shoulder])
    right = capture(outline.reverse, [-1, 0, 0])

    assert_equal :sliver, between(left, right).kind
  end

  def test_a_holed_outline_pairs_across_a_subdivided_hole_boundary
    hole = [[0, 1, 1], [0, 3, 1], [0, 3, 2], [0, 1, 2]]
    left = wall(0, 4, 0, 3, :hole => hole)
    right = wall(0, 4, 0, 3, :facing => :west, :hole => hole.dup.insert(1, [0, 2, 1]))

    assert_equal :full, between(left, right).kind
  end

  def test_a_partial_match_reports_what_each_face_would_be_left_holding
    result = between(wall(0, 4, 0, 3), wall(2, 6, 0, 3, :facing => :west))

    assert_equal 1, result.left_remainders_m.length
    assert_equal 1, result.right_remainders_m.length
    assert_in_delta 6.0, area_of(result.left_remainders_m.first)
    assert_in_delta 6.0, area_of(result.right_remainders_m.first)
  end

  def test_a_wall_inside_a_larger_one_leaves_the_larger_one_in_pieces
    result = between(wall(0, 4, 0, 3), wall(1, 3, 0.5, 2.5, :facing => :west))

    assert_in_delta 4.0, result.area_m2
    assert_empty result.right_remainders_m
    assert_equal 12.0 - 4.0, result.left_remainders_m.sum { |piece| area_of(piece) }.round(6)
  end

  # The thresholds govern everything the cut creates. A shared region well over both thresholds is
  # still refused when it would leave a sliver behind.
  def test_a_split_that_would_leave_a_sliver_behind_is_skipped_whole
    result = between(wall(0, 4, 0, 3), wall(0, 3.999, 0, 3, :facing => :west))

    assert_operator result.area_m2, :>, OVERLAP::MINIMUM_AREA_M2
    assert_equal :sliver, result.kind
  end

  # The area floor is per Face the host will make, not per convex piece and not on the sum. A cut
  # clean across a Face leaves pieces that touch nothing, so each is its own Face and each has to
  # clear the floor on its own; here two 0.0075 m2 strips sum to 0.015 and must still be refused.
  def test_a_cut_leaving_two_disjoint_under_floor_pieces_is_refused
    result = between(wall(0, 10, 0, 0.15), wall(0.05, 9.95, 0, 0.15, :facing => :west))

    assert_equal :sliver, result.kind
  end

  # The same floor must not refuse a ring, which the host makes as one Face with a hole. Four
  # pieces of 0.54 m2 each, none of which would clear the floor alone if they were separate Faces
  # at this size, but which together are one Face of 2.16 m2.
  def test_a_cut_leaving_a_ring_is_allowed_because_the_host_makes_one_face_of_it
    result = between(wall(0, 10, 0, 1), wall(0.1, 9.9, 0.1, 0.9, :facing => :west))

    assert_equal :partial, result.kind
    assert_equal 4, result.left_remainders_m.length
    assert_in_delta 7.84, result.area_m2
  end

  # Overlapping Zones is about which way the Faces point, not how much they share. Reporting a
  # same-normal overlap as a skip would call a modelling error an ordinary width or area problem.
  def test_a_same_normal_overlap_too_small_to_cut_is_still_overlapping_zones
    result = between(wall(0, 4, 0, 3), wall(3.999, 8, 0, 3))

    assert_equal :same_normal, result.kind
  end

  def test_the_clip_is_independent_of_which_way_each_outline_is_wound
    forward = between(wall(0, 4, 0, 3), wall(2, 6, 0, 3, :facing => :west))
    reversed = between(wall(2, 6, 0, 3, :facing => :west), wall(0, 4, 0, 3))

    assert_equal forward.kind, reversed.kind
    assert_in_delta forward.area_m2, reversed.area_m2
  end

  def test_convexity_rejects_a_degenerate_outline
    refute OVERLAP.convex?([[0.0, 0.0], [1.0, 0.0]])
    refute OVERLAP.convex?([[0.0, 0.0], [1.0, 0.0], [2.0, 0.0]])
    assert OVERLAP.convex?([[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]])
  end

  private

  def rotate_plan(loop)
    loop.map { |x, y| [1_000 + (0.6 * x) - (0.8 * y), (0.8 * x) + (0.6 * y)] }
  end

  def assert_contact(deep, left, right, hole: nil)
    { :down => :sliver, :up => :same_normal }.each do |facing, finding|
      faces = [flat(left, :hole => hole), flat(right, :facing => facing)]
      faces.permutation.each do |first, second|
        assert_equal(deep ? finding : :none, between(first, second).kind, [left, right, facing].inspect)
      end
    end
  end

  def between(left, right)
    OVERLAP.between(left, right, **TOLERANCES)
  end

  def capture(points, normal, holes: [])
    face = Sketchup::Face.new(1, {}, :points => points.map { |point| metres(point) },
                                     :holes => holes.map { |loop| loop.map { |point| metres(point) } },
                                     :normal => Geom::Vector3d.new(*normal))
    PhComposer::FaceCapture.call(face, Geom::Transformation.new)
  end

  # One vertical wall in the y-z plane at x = offset, facing east or west.
  def wall(low, high, bottom, top, facing: :east, offset: 0.0, hole: nil)
    points = [[offset, low, bottom], [offset, high, bottom], [offset, high, top], [offset, low, top]]
    points = points.reverse if facing == :west
    capture(points, facing == :east ? [1, 0, 0] : [-1, 0, 0], :holes => hole ? [hole] : [])
  end

  def box(west, south, east, north)
    [[west, south], [east, south], [east, north], [west, north]]
  end

  # One level Face at z = 3, drawn from a counter-clockwise plan.
  def flat(plan, facing: :up, hole: nil)
    points, hole = [plan, hole].map { |loop| loop&.map { |x, y| [x, y, 3] } }
    points = points.reverse if facing == :down
    capture(points, [0, 0, facing == :up ? 1 : -1], :holes => hole ? [hole] : [])
  end

  def flat_points(polygon)
    polygon.map { |x, y, _z| [x.round(9) + 0.0, y.round(9) + 0.0] }
  end

  def sorted(points)
    points.map { |point| point.map(&:to_f) }.sort
  end

  def area_of_plan(polygon)
    polygon.zip(polygon.rotate).sum { |from, to| (from[0] * to[1]) - (to[0] * from[1]) }.abs / 2.0
  end

  # An L-shaped outline.
  def chevron(facing: :east, shift: 0.0)
    points = [[0, shift, 0], [0, shift + 6, 0], [0, shift + 6, 2], [0, shift + 3, 2],
              [0, shift + 3, 4], [0, shift, 4]]
    points = points.reverse if facing == :west
    capture(points, facing == :east ? [1, 0, 0] : [-1, 0, 0])
  end

  # Shoelace on the world points, which all sit in the x = 0 plane here.
  def area_of(polygon)
    doubled = polygon.each_index.sum do |index|
      following = polygon[(index + 1) % polygon.length]
      (polygon[index][1] * following[2]) - (following[1] * polygon[index][2])
    end
    doubled.abs / 2.0
  end

  def metres(point)
    Geom::Point3d.new(*point.map { |value| value / 0.0254 })
  end
end
