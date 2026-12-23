# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../src/ph_composer/features/windows/placement/fit"
require_relative "../../src/ph_composer/features/windows/placement/host_frame"
require_relative "../../src/ph_composer/features/windows/placement/offsets"
require "open3"
require "rbconfig"

class WindowPlacementHostFrameTest < PhComposerTestCase
  P = PhComposer::Windows::Placement
  QUANTUM_M = PhComposer::FaceGeometry::QUANTUM_M
  TOLERANCE_M = P::Polygons::TOLERANCE_M

  def rectangle(x0, y0, x1, y1, z = 0.0)
    [[x0, y0, z], [x1, y0, z], [x1, y1, z], [x0, y1, z]]
  end

  def face_on(plane, outer_2d, holes_2d = [])
    loops = ([outer_2d] + holes_2d).map do |loop|
      loop.map { |x, y| plane.world(x, y) }
    end
    PhComposer::FaceGeometry::Snapshot.new(:loops_m => loops, :normal => plane.normal)
  end

  def test_host_frame_loads_without_sketchup_in_a_fresh_process
    path = File.expand_path("../../src/ph_composer/features/windows/placement/host_frame.rb", __dir__)
    code = "require ARGV.fetch(0); abort 'Host leaked' if defined?(Sketchup) || defined?(Geom); puts 'pure'"
    out, err, status = Open3.capture3(RbConfig.ruby, "-e", code, path)
    assert status.success?, err
    assert_equal "pure\n", out
  end

  def test_holes_stay_lazy_until_containment_is_checked
    nonplanar_hole = rectangle(1.0, 1.0, 2.0, 2.0, 0.25)
    snapshot = PhComposer::FaceGeometry::Snapshot.new(
      :loops_m => [rectangle(0.0, 0.0, 6.0, 4.0), nonplanar_hole],
      :normal => [0.0, 0.0, 1.0]
    )
    frame = P::HostFrame.new(snapshot)
    off_plane = rectangle(3.0, 1.0, 4.0, 2.0, 0.1)
    assert_equal "geometry.invalid",
                 assert_raises(PhComposer::CodedError) { P::Fit.check!(frame, off_plane) }.code
    assert_equal "geometry.invalid",
                 assert_raises(PhComposer::CodedError) { P::Fit.check!(frame, rectangle(3.0, 1.0, 4.0, 2.0)) }.code
    overhang = rectangle(5.5, 1.0, 6.5, 2.0)
    assert_equal "geometry.invalid",
                 assert_raises(PhComposer::CodedError) { P::Fit.check!(frame, overhang) }.code
    assert_equal "geometry.invalid", fit_outcome(snapshot, overhang)
  end

  def test_contains_fit_and_offsets_match_exact_checks_across_seeded_orientations_and_boundaries
    random = Random.new(42_071)
    deltas = [-2.0e-5, -4.0e-6, -3.0e-6, -2.0e-6, -1.0e-6, -0.5e-6, 0.0, 0.5e-6, 1.0e-6, 2.0e-6, 3.0e-6, 4.0e-6, 0.25]
    checked = orientation_bases.each_with_index.sum do |base, idx|
      plane = P::Plane.new(base)
      candidates = boundary_candidates(deltas) + random_candidates(random, 120)
      shapes_for(plane, :include_hole => idx.zero?).sum do |snapshot|
        assert_shape_parity(plane, snapshot, candidates)
      end
    end
    assert_operator checked, :>=, 2000
    assert_in_delta 1.0e-6, QUANTUM_M, 1e-12
    assert_equal QUANTUM_M, TOLERANCE_M
  end

  def test_rotated_vertical_wall_matches_axis_rect_and_rejects_near_edge_from_fast_path
    angle = 37.0 * Math::PI / 180.0
    snapshot = PhComposer::FaceGeometry::Snapshot.new(
      :loops_m => [[[0.0, 0.0, 0.0], [Math.cos(angle) * 6.0, Math.sin(angle) * 6.0, 0.0],
                    [Math.cos(angle) * 6.0, Math.sin(angle) * 6.0, 3.0], [0.0, 0.0, 3.0]]],
      :normal => [Math.sin(angle), -Math.cos(angle), 0.0]
    )
    frame = P::HostFrame.new(snapshot)
    interior = [[1.0, 0.5], [2.0, 0.5], [2.0, 2.0], [1.0, 2.0]].map { |x, y| frame.plane.world(x, y) }
    assert P::Fit.check!(frame, interior, :on_plane_checked => true)
    edge = [[0.0, 0.5], [1.0, 0.5], [1.0, 2.0], [0.0, 2.0]].map { |x, y| frame.plane.world(x, y) }
    assert P::Fit.check!(frame, edge)
    assert_equal P::Offsets.from_point(snapshot, edge.first),
                 P::Offsets.from_point(frame, edge.first, :on_plane_checked => true)
  end

  private

  def orientation_bases
    [
      PhComposer::FaceGeometry::Snapshot.new(:loops_m => [rectangle(0.0, 0.0, 8.0, 4.0)], :normal => [0.0, 0.0, 1.0]),
      PhComposer::FaceGeometry::Snapshot.new(
        :loops_m => [[[0.0, 0.0, 0.0], [8.0, 0.0, 0.0], [8.0, 0.0, 4.0], [0.0, 0.0, 4.0]]],
        :normal => [0.0, -1.0, 0.0]
      ),
      PhComposer::FaceGeometry::Snapshot.new(
        :loops_m => [[[0.0, 0.0, 0.0], [Math.cos(0.65) * 8.0, Math.sin(0.65) * 8.0, 0.0],
                      [Math.cos(0.65) * 8.0, Math.sin(0.65) * 8.0, 4.0], [0.0, 0.0, 4.0]]],
        :normal => [Math.sin(0.65), -Math.cos(0.65), 0.0]
      ),
      PhComposer::FaceGeometry::Snapshot.new(
        :loops_m => [[[0.0, 0.0, 0.0], [8.0, 0.0, 0.0], [8.0, 3.0, 3.0], [0.0, 3.0, 3.0]]],
        :normal => [0.0, -1.0, 1.0]
      )
    ]
  end

  def shapes_for(plane, include_hole:)
    rect = [[0.0, 0.0], [8.0, 0.0], [8.0, 4.0], [0.0, 4.0]]
    concave = [[0.0, 0.0], [8.0, 0.0], [8.0, 4.0], [6.0, 4.0], [6.0, 1.5], [2.0, 1.5], [2.0, 4.0], [0.0, 4.0]]
    hole = [[3.0, 1.0], [5.0, 1.0], [5.0, 2.5], [3.0, 2.5]]
    shapes = [face_on(plane, rect), face_on(plane, rect.reverse), face_on(plane, concave)]
    shapes << face_on(plane, rect, [hole]) if include_hole
    shapes
  end

  def boundary_candidates(deltas)
    deltas.flat_map do |d|
      [
        [[d, 1.0], [d + 1.0, 1.0], [d + 1.0, 2.0], [d, 2.0]],
        [[1.0, d], [2.0, d], [2.0, d + 1.0], [1.0, d + 1.0]],
        [[7.0 - d, 1.0], [8.0 - d, 1.0], [8.0 - d, 2.0], [7.0 - d, 2.0]],
        [[1.0, 3.0 - d], [2.0, 3.0 - d], [2.0, 4.0 - d], [1.0, 4.0 - d]]
      ]
    end
  end

  def random_candidates(random, count)
    Array.new(count) do
      x0 = random.rand(-0.5..7.5)
      y0 = random.rand(-0.5..3.5)
      w = random.rand(0.2..2.5)
      h = random.rand(0.2..2.0)
      [[x0, y0], [x0 + w, y0], [x0 + w, y0 + h], [x0, y0 + h]]
    end
  end

  def assert_shape_parity(plane, snapshot, candidates)
    frame = P::HostFrame.new(snapshot)
    candidates.each do |poly_2d|
      projected = poly_2d.map { |x, y| plane.project(plane.world(x, y)) }
      assert_equal P::Polygons.contained?(projected, frame.boundary), frame.contains?(projected)

      world = poly_2d.map { |x, y| plane.world(x, y) }
      assert_equal fit_outcome(snapshot, world), fit_outcome(frame, world)
      assert_equal P::Offsets.from_point(snapshot, world.first), P::Offsets.from_point(frame, world.first)
    end
    candidates.length
  end

  def fit_outcome(host, world_polygon)
    P::Fit.check!(host, world_polygon)
    :ok
  rescue PhComposer::CodedError => error
    error.code
  end
end
