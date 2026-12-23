# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../src/ph_composer/features/windows/placement/fit"
require_relative "../../src/ph_composer/features/windows/placement/outline_index"

class WindowPlacementOutlineIndexTest < PhComposerTestCase
  P = PhComposer::Windows::Placement
  V = PhComposer::Vector3
  QUANTUM_M = PhComposer::FaceGeometry::QUANTUM_M

  # A rectangle in a plane's own coordinates (metres along `right` and `up`), lifted `offset_m` off it.
  Plane = Struct.new(:origin, :right, :up, :normal, :keyword_init => true) do
    def rectangle(s0, t0, s1, t1, offset_m = 0.0)
      [[s0, t0], [s1, t0], [s1, t1], [s0, t1]].map do |s, t|
        3.times.map { |axis| origin[axis] + right[axis] * s + up[axis] * t + normal[axis] * offset_m }
      end
    end

    def host
      PhComposer::FaceGeometry::Snapshot.new(:loops_m => [rectangle(-10, -10, 10, 10)], :normal => normal)
    end
  end

  def plane(normal, origin)
    normal = V.normalize(normal)
    helper = normal[2].abs < 0.9 ? [0.0, 0.0, 1.0] : [1.0, 0.0, 0.0]
    right = V.normalize(V.cross(helper, normal))
    Plane.new(:origin => origin, :right => right, :up => V.cross(normal, right), :normal => normal)
  end

  def overlap?(plane, unit, other)
    P::Fit.check!(plane.host, unit, :existing_polygons_m => [other])
    false
  rescue PhComposer::CodedError => error
    raise unless error.code == "window.overlap"

    true
  end

  # Every pair Fit finds overlapping is a pair the index returns, so filtering by it cannot change a finding.
  # The pairs cover tilted, vertical and horizontal planes; other outlines on the plane, just inside and just
  # outside its tolerance and well off it; and overlap, containment, coincidence, crossing and edge contact.
  def test_every_overlapping_pair_is_returned
    random = Random.new(742)
    normals = [[0, -1, 0], [1, 0, 0], [0, 0, 1], [1, 1, 0], [0.3, -0.8, 0.5], [-0.2, 0.1, 0.97]]
    offsets = [0.0, 0.9 * QUANTUM_M, -0.9 * QUANTUM_M, 1.1 * QUANTUM_M, 0.5]
    overlapping = 0
    normals.each do |normal|
      plane = plane(normal.map(&:to_f), 3.times.map { random.rand(-50.0..50.0) })
      unit = plane.rectangle(0.0, 0.0, 1.5, 1.2)
      others = [
        plane.rectangle(0.7, 0.4, 2.2, 1.6), plane.rectangle(0.3, 0.3, 0.9, 0.9), plane.rectangle(0.0, 0.0, 1.5, 1.2),
        plane.rectangle(-0.5, 0.5, 2.0, 0.7), plane.rectangle(1.5, 0.0, 3.0, 1.2), plane.rectangle(1.5, 1.2, 3.0, 2.0),
        plane.rectangle(1.502, 0.0, 3.0, 1.2), plane.rectangle(4.0, 4.0, 5.0, 5.0)
      ]
      200.times do
        s0 = random.rand(-1.0..2.0)
        t0 = random.rand(-1.0..2.0)
        others << plane.rectangle(s0, t0, s0 + random.rand(0.05..1.5), t0 + random.rand(0.05..1.5))
      end
      outlines = others.product(offsets).map do |outline, offset_m|
        outline.map { |point| lift(point, plane, offset_m) }
      end
      index = P::OutlineIndex.new(outlines.each_with_index.to_h { |outline, key| [key, outline] })
      near = index.near(unit)
      outlines.each do |outline|
        next unless overlap?(plane, unit, outline)

        overlapping += 1
        assert_includes near, outline
      end
    end
    assert_operator overlapping, :>, 500
  end

  def test_near_leaves_out_far_outlines_and_the_excepted_key
    plane = plane([0.0, -1.0, 0.0], [0.0, 0.0, 0.0])
    unit = plane.rectangle(0.25, 0.65, 1.75, 2.15)
    beside = plane.rectangle(1.75, 0.65, 3.25, 2.15)
    along = plane.rectangle(12.25, 0.65, 13.75, 2.15)
    opposite = plane.rectangle(0.25, 0.65, 1.75, 2.15, 6.0)
    index = P::OutlineIndex.new(:unit => unit, :beside => beside, :along => along, :opposite => opposite)

    assert_equal [beside], index.near(unit, :except => :unit)
    assert_equal [unit, beside], index.near(unit)
  end

  def test_an_outline_too_large_for_the_grid_is_still_found
    plane = plane([0.0, 0.0, 1.0], [0.0, 0.0, 0.0])
    huge = plane.rectangle(-500.0, -500.0, 500.0, 500.0)
    index = P::OutlineIndex.new(:huge => huge, :small => plane.rectangle(0.0, 0.0, 1.0, 1.0))

    assert_equal [huge], index.near(plane.rectangle(300.0, 300.0, 301.0, 301.0))
    assert_equal [huge], index.near(plane.rectangle(300.0, 300.0, 301.0, 301.0, 0.0005))
    assert_empty index.near(plane.rectangle(300.0, 300.0, 301.0, 301.0, 1.0))
    assert_equal [huge, plane.rectangle(0.0, 0.0, 1.0, 1.0)], index.near(huge)
  end

  def test_negative_large_coordinates_preserve_insertion_order_and_empty_queries
    plane = plane([0.0, -1.0, 0.0], [0.0, 0.0, 0.0])
    a = plane.rectangle(-1000.5, -20.5, -998.0, -18.0)
    b = plane.rectangle(-999.0, -19.5, -996.5, -17.0)
    c = plane.rectangle(-998.5, -19.0, -996.0, -16.5)
    far = plane.rectangle(1000.0, 50.0, 1001.0, 51.0)
    index = P::OutlineIndex.new(:first => a, :second => b, :third => c, :far => far)

    assert_equal [a, b, c], index.near(b)
    assert_equal [a, c], index.near(b, :except => :second)
    assert_equal %i[first third], index.keys_near(b, :except => :second)
    assert_empty index.near(plane.rectangle(500.0, 500.0, 501.0, 501.0))
  end

  def test_dense_multicell_candidates_test_each_rejected_box_once
    plane = plane([0.0, 0.0, 1.0], [0.0, 0.0, 0.0])
    outlines = (0...72).to_h do |idx|
      [idx, plane.rectangle(0.0, 0.0, 2.0, 2.0, 0.01 + idx * 0.025)]
    end
    index = P::OutlineIndex.new(outlines)
    checks = 0
    original = P::OutlineIndex::Box.instance_method(:meets?)
    P::OutlineIndex::Box.define_method(:meets?) do |other|
      checks += 1
      original.bind_call(self, other)
    end
    begin
      outlines.each { |key, outline| assert_empty index.near(outline, :except => key) }
    ensure
      P::OutlineIndex::Box.define_method(:meets?, original)
    end
    assert_equal 72 * 71, checks
  end

  def test_an_outline_without_finite_points_refuses
    error = assert_raises(PhComposer::CodedError) do
      P::OutlineIndex.new(:bad => [[0.0, Float::NAN, 0.0], [1.0, 0.0, 0.0], [1.0, 1.0, 0.0]])
    end
    assert_equal "geometry.invalid", error.code
    error = assert_raises(PhComposer::CodedError) do
      P::OutlineIndex.new(:bad => [[0.0, 10**400, 0.0], [1.0, 0.0, 0.0], [1.0, 1.0, 0.0]])
    end
    assert_equal "geometry.invalid", error.code
  end

  private

  def lift(point, plane, offset_m)
    3.times.map { |axis| point[axis] + plane.normal[axis] * offset_m }
  end
end
