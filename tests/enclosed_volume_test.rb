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
      "wall split beside an unsplit floor" => [split, 60.0],
      "split wall, turned inside out" => [inside_out(split), nil],
      "split wall, one Face turned in" => [turned(split, 1), nil],
      "no roof" => [plain.reject.with_index { |_face, index| index == 1 }, nil],
      "open at both ends" => [plain.first(2) + plain.last(2), nil],
      "a partition inside" => [plain + [[[[10, 22, 3], [14, 22, 3], [14, 22, 6], [10, 22, 6]]]], nil],
      "L-shaped in plan" => [prism([[10, 20], [14, 20], [14, 22], [12, 22], [12, 25], [10, 25]]), 42.0],
      "two boxes" => [plain + box(:x0 => 20.0), 120.0],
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
    nudged = box.each_with_index.map do |loops, index|
      index.zero? ? loops.map { |loop| loop.map { |x, y, z| [x + 1e-12, y - 1e-12, z] } } : loops
    end
    assert_in_delta 60.0, PhComposer::EnclosedVolume.m3(nudged), 1e-6
    assert_nil PhComposer::EnclosedVolume.m3(inside_out(nudged)), "honeybee would not turn these"
  end

  private

  # A 4 × 5 × 3 m box away from the origin, as Faces of loops: floor, roof, west, east, south and north.
  def box(x0: 10.0, split_west: false)
    ring = [[x0, 20.0], [x0 + 4, 20.0], [x0 + 4, 25.0], [x0, 25.0]]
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
