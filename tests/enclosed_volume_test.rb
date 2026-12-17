# frozen_string_literal: true

require_relative "test_helper"

# The volume a Zone's Faces enclose, over the ways a Zone can be drawn. The cases go to a golden with the volume Ruby
# gives each, so tests/python/test_enclosed_volume.py can hold honeybee's own Room volume to them.
class EnclosedVolumeTest < PhComposerTestCase
  include FixtureFiles

  FIXTURE = File.join(TESTS_ROOT, "fixtures", "zones", "enclosed_volumes.json")

  def test_every_case_gives_the_volume_or_none_and_writes_the_golden
    plain = box
    split = box(:split_west => true)
    cases = {
      "box" => [plain, 60.0],
      "box turned inside out" => [inside_out(plain), 60.0],
      "box with one Face turned in" => [turned(plain, 1), 60.0],
      "cube about the origin, three Faces turned in" => [cube_turned_in, 64.0],
      "wall split beside an unsplit floor" => [split, 60.0],
      "split wall, turned inside out" => [inside_out(split), nil],
      "split wall, one Face turned in" => [turned(split, 1), nil],
      "no roof" => [plain.reject.with_index { |_face, index| index == 1 }, nil],
      "open at both ends" => [plain.first(2) + plain.last(2), nil],
      "a partition inside" => [plain + [[[[10, 22, 3], [14, 22, 3], [14, 22, 6], [10, 22, 6]]]], nil],
      "L-shaped in plan" => [l_shape, 42.0],
      "only the three far Faces" => [[plain[1], plain[3], plain[5]], nil],
      "two boxes" => [plain + box(:x0 => 20.0), 120.0],
      "two boxes, one turned inside out" => [plain + inside_out(box(:x0 => 20.0)), 120.0],
      "two boxes, one split, the other turned inside out" => [split + inside_out(box(:x0 => 20.0)), nil],
      "two boxes that overlap" => [plain + box(:x0 => 12.0, :y0 => 22.0), nil],
      "two boxes that overlap in line" => [plain + box(:x0 => 12.0), nil],
      "a box in the corner of an L" => [l_shape + box(:x0 => 12.5, :y0 => 22.5, :width => 1.0, :depth => 1.0), 45.0],
      "a void inside" => [plain + inside_out(void), 59.0],
      "a void drawn as a solid" => [plain + void, 59.0],
      "a void beside a split wall" => [split + inside_out(void), 59.0],
      "a void drawn as a solid beside a split wall" => [split + void, nil],
      "a courtyard" => [courtyard, 48.0],
      "no Faces" => [[], nil]
    }
    rows = cases.map do |name, (faces, volume)|
      found = PhComposer::EnclosedVolume.m3(faces)
      volume ? assert_in_delta(volume, found, 1e-9, name) : assert_nil(found, name)
      { "name" => name, "faces" => faces, "volume_m3" => found&.round(9) }
    end
    write_or_compare(FIXTURE, { "cases" => rows })
  end

  # Corners that differ in the last digit, as a floor inside a Space Group gives beside its Zone's walls, still close.
  def test_corners_that_do_not_meet_exactly_close_while_the_faces_are_drawn_outward
    nudged = lambda do |by|
      box.each_with_index.map do |loops, index|
        index.zero? ? loops.map { |loop| loop.map { |x, y, z| [x + by, y - by, z] } } : loops
      end
    end
    assert_in_delta 60.0, PhComposer::EnclosedVolume.m3(nudged.call(1e-12)), 1e-6
    assert_in_delta 60.0, PhComposer::EnclosedVolume.m3(nudged.call(5e-5)), 1e-2
    assert_nil PhComposer::EnclosedVolume.m3(nudged.call(1e-3)), "a gap of a millimetre"
    assert_nil PhComposer::EnclosedVolume.m3(inside_out(nudged.call(1e-12))), "honeybee would not turn these"
  end

  private

  # A 4 × 5 × 3 m box away from the origin, as Faces of loops: floor, roof, west, east, south and north.
  def box(x0: 10.0, y0: 20.0, width: 4.0, depth: 5.0, split_west: false)
    ring = [[x0, y0], [x0 + width, y0], [x0 + width, y0 + depth], [x0, y0 + depth]]
    floor, roof, south, east, north, west = prism(ring)
    wests = if split_west
              [[20.0, 22.0], [22.0, 25.0]].map do |near, far|
                [[[x0, far, 3.0], [x0, near, 3.0], [x0, near, 6.0], [x0, far, 6.0]]]
              end
            else
              [west]
            end
    [floor, roof, *wests, east, south, north]
  end

  def l_shape
    prism([[10, 20], [14, 20], [14, 22], [12, 22], [12, 25], [10, 25]])
  end

  # The floor, the roof and a wall per side of a plan given counterclockwise, 3 m high from z = 3.
  def prism(plan)
    ring = plan.map { |x, y| [x.to_f, y.to_f, 3.0] }
    top = ring.map { |x, y, _z| [x, y, 6.0] }
    walls = ring.each_index.map do |at|
      following = (at + 1) % ring.length
      [[ring[at], ring[following], top[following], top[at]]]
    end
    [[ring.reverse], [top], *walls]
  end

  # A 1 m cube within the box, touching nothing.
  def void
    prism([[11, 21], [12, 21], [12, 22], [11, 22]]).map do |loops|
      loops.map { |loop| loop.map { |x, y, z| [x, y, z == 3.0 ? 4.0 : 5.0] } }
    end
  end

  # Its sums along x, y and z agree as drawn, though they are not the volume.
  def cube_turned_in
    faces = prism([[-1, -1], [3, -1], [3, 3], [-1, 3]]).map do |loops|
      loops.map { |loop| loop.map { |x, y, z| [x, y, z == 3.0 ? -1.0 : 3.0] } }
    end
    [0, 2, 5].reduce(faces) { |found, at| turned(found, at) }
  end

  # The box around a 2 × 2 m courtyard: its floor and roof have a hole, wound as their outlines are.
  def courtyard
    inner = prism([[11, 21], [13, 21], [13, 23], [11, 23]])
    outer = box
    floor, roof = [0, 1].map { |index| outer[index] + inner[index] }
    [floor, roof, *outer.drop(2), *inside_out(inner.drop(2))]
  end

  def inside_out(faces)
    faces.map { |loops| loops.map(&:reverse) }
  end

  def turned(faces, at)
    faces.each_with_index.map { |loops, index| index == at ? loops.map(&:reverse) : loops }
  end
end
