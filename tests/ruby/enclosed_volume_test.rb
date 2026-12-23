# frozen_string_literal: true

require_relative "../test_helper"

# The volume a Zone's Faces enclose, over the ways a Zone can be drawn. The cases go to a golden with the volume Ruby
# gives each, so tests/python/test_enclosed_volume.py can hold the Room PHX reads back to them, and
# tests/python/test_program_phx_round_trip.py its airflow in METr.
class EnclosedVolumeTest < PhComposerTestCase
  include FixtureFiles

  FIXTURE = File.join(TESTS_ROOT, "fixtures", "zones", "enclosed_volumes.json")

  def test_one_solid_has_a_volume_whichever_way_its_faces_are_drawn_and_writes_the_golden
    split = box(:split_west => true)
    cases = {
      "box" => [box, 60.0],
      "box turned inside out" => [inside_out(box), 60.0],
      "box with one Face turned in" => [turned(box, 1), 60.0],
      "cube about the origin, three Faces turned in" => [cube_turned_in, 64.0],
      "wall split beside an unsplit floor" => [split, 60.0],
      "split wall, turned inside out" => [inside_out(split), 60.0],
      "split wall, one Face turned in" => [turned(split, 1), 60.0],
      "a corner on one side of a straight Edge" => [corner_on_one_side, 60.0],
      "a Face 5 mm out of place" => [nudged(5e-3), 60.0],
      "corners 5 mm apart on a straight Edge" => [corner_on_one_side(13.995), 60.0],
      "L-shaped in plan" => [l_shape, 42.0],
      "a courtyard" => [courtyard, 48.0],
      "a courtyard turned inside out" => [inside_out(courtyard), 48.0],
      "a ring 2 cm wide around a 30 m courtyard" => [ring, (30**2 - 29.96**2) * 3.0]
    }
    rows = cases.map do |name, (faces, volume)|
      found = PhComposer::EnclosedVolume.m3(faces)
      assert_in_delta volume, found, name.include?("5 mm") ? 0.1 : 1e-9, name
      { "name" => name, "faces" => faces, "volume_m3" => found.round(9) }
    end
    write_or_compare(FIXTURE, { "cases" => rows })
  end

  def test_anything_but_one_closed_solid_has_none
    beside = box(:x0 => 20.0)
    over = box(:x0 => 12.0, :y0 => 22.0)
    {
      "no Faces" => [],
      "no roof" => box.reject.with_index { |_face, index| index == 1 },
      "open at both ends" => box.first(2) + box.last(2),
      "only the three far Faces" => box.values_at(1, 3, 5),
      "a Face 12 mm out of place" => nudged(1.2e-2),
      "a partition inside" => box + [[[[10, 22, 3], [14, 22, 3], [14, 22, 6], [10, 22, 6]]]],
      "one narrow Face that folds on itself" => [[[[0, 0, 0], [2, 0.004, 0], [4, 0, 0], [2, -0.004, 0]]]],
      "a Face laid on its copy" => [box[0], box[0]],
      "a Face 5 mm from its copy" => [box[0], box[0].map { |loop| loop.map { |x, y, z| [x, y, z + 0.005] } }],
      **thin_pairs,
      "a box and a loose Face under 1 cm" => box + [[[[30, 30, 0], [30.006, 30, 0], [30, 30.006, 0]]]],
      "a step of 6 mm in a wall" => prism([[10, 20], [14, 20], [14, 22], [14.006, 22], [14.006, 25], [10, 25]]),
      "two boxes" => box + beside,
      "two boxes, one turned inside out" => box + inside_out(beside),
      "two boxes that share a wall" => box + box(:x0 => 14.0),
      "two boxes that cross" => box + over,
      "two boxes that cross where both have corners" => by_the_metre(box) + by_the_metre(over),
      "a box in the corner of an L" => l_shape + box(:x0 => 12.5, :y0 => 22.5, :width => 1.0, :depth => 1.0),
      "a void inside" => box + inside_out(void),
      "a void drawn as a solid" => box + void
    }.each { |name, faces| assert_nil PhComposer::EnclosedVolume.m3(faces), name }
  end

  # honeybee's own sum is about the origin, so a gap within the tolerance moves it more the further off a Zone stands.
  def test_a_gap_within_the_tolerance_counts_the_same_wherever_the_zone_stands
    far = nudged(5e-3).map { |loops| loops.map { |loop| loop.map { |x, y, z| [x + 3000, y + 4000, z] } } }
    assert_in_delta PhComposer::EnclosedVolume.m3(nudged(5e-3)), PhComposer::EnclosedVolume.m3(far), 1e-6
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

  # A 4 × 5 m Face and a copy 5 mm above it with an extra corner, its loop started at each corner in turn.
  def thin_pairs
    under = [[0.0, 0.0, 0.0], [4.0, 0.0, 0.0], [4.0, 5.0, 0.0], [0.0, 5.0, 0.0]]
    over = [[2.0, 0.0, 0.005], *under.rotate.map { |x, y, _z| [x, y, 0.005] }]
    (0...over.length).to_h do |at|
      ["a Face 5 mm from a copy with an extra corner, from corner #{at}", [[under], [over.rotate(at)]]]
    end
  end

  # The box with its east wall moved out and up by as much.
  def nudged(by)
    box.each_with_index.map do |loops, index|
      index == 3 ? loops.map { |loop| loop.map { |x, y, z| [x + by, y, z + by] } } : loops
    end
  end

  # The box with a corner along its floor's south Edge, where the wall has none.
  def corner_on_one_side(along = 12.0)
    floor, *others = box
    [[floor[0].flat_map { |point| point == [14.0, 20.0, 3.0] ? [point, [along, 20.0, 3.0]] : [point] }], *others]
  end

  # The Faces with a corner at every metre of every Edge.
  def by_the_metre(faces)
    faces.map do |loops|
      loops.map do |loop|
        loop.each_index.flat_map do |at|
          from = loop[at - 1]
          steps = from.zip(loop[at]).map { |a, b| (b - a).abs }.max.round
          (0...steps).map { |step| from.zip(loop[at]).map { |a, b| a + ((b - a) * step / steps) } }
        end
      end
    end
  end

  # Floor and roof each a 30 m square less a hole 2 cm in from it, 3 m apart: thin, but far thicker than 1 cm over its
  # Faces less their holes.
  def ring
    outer = prism([[0, 0], [30, 0], [30, 30], [0, 30]])
    inner = prism([[0.02, 0.02], [29.98, 0.02], [29.98, 29.98], [0.02, 29.98]])
    [outer[0] + inner[0], outer[1] + inner[1], *outer.drop(2), *inside_out(inner.drop(2))]
  end

  def inside_out(faces)
    faces.map { |loops| loops.map(&:reverse) }
  end

  def turned(faces, at)
    faces.each_with_index.map { |loops, index| index == at ? loops.map(&:reverse) : loops }
  end
end
