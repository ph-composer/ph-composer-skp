# frozen_string_literal: true

require_relative "../test_helper"

# The values a foundation interface takes from the Model, worked out in pure Ruby over detached Faces. Each Zone is
# an upright prism over a plan outline given anticlockwise; its floor loop runs the way SketchUp gives a floor whose
# normal points down (clockwise from above), and each Wall stands on one outline edge. Floor Assemblies have a
# construction resistance of 3.0 m²K/W and Wall Assemblies 4.0 m²K/W and 0.3 m, unless a test says otherwise.
# Expected numbers are worked by hand in each test.
class FoundationInterfaceSuggestionTest < PhComposerTestCase
  S = PhComposer::FoundationInterface::Suggestion
  SEGMENT = "bsg_AAAAAAAAAAAA"
  BASEMENT = "heated_basement"
  SLAB = "slab_on_grade"
  RECTANGLE = [[0, 0], [10, 0], [10, 8], [0, 8]].freeze
  # 1 / (3.0 + 0.17) and 1 / (4.0 + 0.13).
  FLOOR_U = 0.3155
  WALL_U = 0.2421

  def test_a_heated_basement_is_measured_inside_its_walls_and_a_slab_on_grade_outside
    faces = zone("zon_B", RECTANGLE, -2.5, 0)
    basement = only(faces, BASEMENT)
    # Inside: 9.4 by 7.4 m. Depth: 36 m of 2.5 m Ground Wall over the 36 m outside perimeter.
    assert_equal({ "floor_area_m2" => 69.56, "floor_u_w_m2k" => FLOOR_U, "exposed_perimeter_m" => 33.6,
                   "depth_below_grade_m" => 2.5, "wall_u_w_m2k" => WALL_U }, basement.values)
    assert_equal [{}, ["zon_B"], 1, [0.3]], [basement.reasons, basement.zone_ids, basement.floor_count,
                                             basement.wall_thicknesses_m]
    slab = only(faces, SLAB)
    assert_equal({ "floor_area_m2" => 80.0, "floor_u_w_m2k" => FLOOR_U, "exposed_perimeter_m" => 36.0 }, slab.values)
    assert_empty slab.wall_thicknesses_m
  end

  # The inside outline is (0.3, 0.3) (9.7, 0.3) (9.7, 3.7) (3.7, 3.7) (3.7, 7.7) (0.3, 7.7): the inside corner
  # lengthens the two edges that meet there.
  def test_an_l_shape_moves_its_inside_corner_out
    faces = zone("zon_L", [[0, 0], [10, 0], [10, 4], [4, 4], [4, 8], [0, 8]], -2.5, 0)
    assert_values({ "floor_area_m2" => 45.56, "exposed_perimeter_m" => 33.6 }, only(faces, BASEMENT))
    assert_values({ "floor_area_m2" => 56.0, "exposed_perimeter_m" => 36.0 }, only(faces, SLAB))
  end

  # The party line is dropped, and the two edges either side of it are in line, so nothing is cut back there.
  def test_two_zones_with_a_party_wall_read_as_one_floor
    faces = zone("zon_A", [[0, 0], [5, 0], [5, 8], [0, 8]], -2.5, 0, :walls => %w[Ground Surface Ground Ground]) +
            zone("zon_C", [[5, 0], [10, 0], [10, 8], [5, 8]], -2.5, 0, :walls => %w[Ground Ground Ground Surface])
    basement = only(faces, BASEMENT)
    assert_values({ "floor_area_m2" => 69.56, "exposed_perimeter_m" => 33.6, "depth_below_grade_m" => 2.5 }, basement)
    assert_equal [%w[zon_A zon_C], 2], [basement.zone_ids, basement.floor_count]
  end

  # A 2 m square pit 1 m deep in the middle of the floor: the floor's hole and the pit floor run opposite ways in
  # plan, so neither is exposed. Its Ground Walls add 8 m² to the depth.
  def test_the_edges_of_a_pit_are_not_exposed
    hole = [[4, 3], [6, 3], [6, 5], [4, 5]]
    main = floor("zon_B", [RECTANGLE.reverse, hole], -2.5)
    pit = floor("zon_B", [hole.reverse], -3.5)
    faces = [main, pit] + walls("zon_B", RECTANGLE, -2.5, 0) + walls("zon_B", hole.reverse, -3.5, -2.5)
    assert_values({ "floor_area_m2" => 69.56, "exposed_perimeter_m" => 33.6, "depth_below_grade_m" => 2.7222 },
                  only(faces, BASEMENT))
    assert_values({ "floor_area_m2" => 80.0, "exposed_perimeter_m" => 36.0 }, only(faces, SLAB))
  end

  # The open south side adds perimeter and no Ground Wall: 65 m² of Ground Wall over 36 m.
  def test_a_walk_out_counts_its_open_side_in_the_perimeter_and_not_the_depth
    faces = zone("zon_B", RECTANGLE, -2.5, 0, :walls => %w[Outdoors Ground Ground Ground])
    assert_values({ "exposed_perimeter_m" => 33.6, "depth_below_grade_m" => 1.8056 }, only(faces, BASEMENT))
  end

  # The upper level's floor is over the lower level, not on the ground, so only the lower floor is covered; both
  # levels' Ground Walls count: 216 m² over 36 m.
  def test_a_two_level_basement_reads_its_full_depth
    faces = zone("zon_L", RECTANGLE, -6, -3) + zone("zon_U", RECTANGLE, -3, 0, :floor => "Surface")
    basement = only(faces, BASEMENT)
    assert_values({ "floor_area_m2" => 69.56, "depth_below_grade_m" => 6.0 }, basement)
    assert_equal ["zon_L"], basement.zone_ids
  end

  # A 0.4 m south Wall: the inside is 9.4 m by 7.3 m.
  def test_each_edge_moves_in_by_its_own_walls_thickness
    faces = zone("zon_B", RECTANGLE, -2.5, 0, :thickness => [0.4, 0.3, 0.3, 0.3])
    basement = only(faces, BASEMENT)
    assert_values({ "floor_area_m2" => 68.62, "exposed_perimeter_m" => 33.4 }, basement)
    assert_equal [0.3, 0.4], basement.wall_thicknesses_m
  end

  # The east side is against a neighbour, so it is not exposed, and the south and north edges are not cut back at
  # their east ends: the inside is 9.7 m by 7.4 m.
  def test_a_side_to_a_neighbour_is_not_exposed
    faces = zone("zon_B", RECTANGLE, -2.5, 0, :walls => %w[Ground Adiabatic Ground Ground])
    assert_values({ "floor_area_m2" => 71.78, "exposed_perimeter_m" => 26.8 }, only(faces, BASEMENT))
    assert_values({ "exposed_perimeter_m" => 28.0 }, only(faces, SLAB))
  end

  def test_a_side_to_an_attached_zone_is_exposed
    faces = zone("zon_B", RECTANGLE, 0, 3, :walls => %w[Outdoors AttachedZone Outdoors Outdoors])
    assert_values({ "floor_area_m2" => 80.0, "exposed_perimeter_m" => 36.0 }, only(faces, SLAB))
  end

  def test_an_air_boundary_or_unclassified_wall_on_an_edge
    air = zone("zon_B", RECTANGLE, 0, 3, :walls => %w[Outdoors AirBoundary Outdoors Outdoors])
    assert_values({ "exposed_perimeter_m" => 28.0 }, only(air, SLAB))
    [nil, :unassigned].each do |side|
      slab = only(zone("zon_B", RECTANGLE, 0, 3, :walls => ["Outdoors", side, "Outdoors", "Outdoors"]), SLAB)
      assert_nil slab.values.fetch("exposed_perimeter_m"), side.inspect
      assert_equal "Zone zon_B has a Ground floor edge with no classified Wall on it, so the exposed perimeter is " \
                   "unknown.", slab.reasons.fetch("exposed_perimeter_m")
    end
  end

  # A floor edge that rises 1 m over 10 m, and its reverse on the next floor: the whole length is a joint.
  def test_a_sloped_edge_run_along_the_other_way_is_dropped_whole
    edges = PhComposer::FoundationInterface::PlanEdges
    edge = edges::Piece.new(:from => [0.0, 0.0, 0.0], :to => [10.0, 0.0, 1.0])
    reverse = edges::Piece.new(:from => [10.0, 0.0, 1.0], :to => [0.0, 0.0, 0.0])
    assert_empty edges.unopposed(edge, edges::Grid.new([reverse]))
    half = edges::Piece.new(:from => [5.0, 0.0, 0.5], :to => [0.0, 0.0, 0.0])
    left = edges.unopposed(edge, edges::Grid.new([half]))
    assert_equal [[[5.0, 0.0, 0.5], [10.0, 0.0, 1.0]]], left.map { |part| [part.from, part.to] }
  end

  # A 0.5 m wide floor inside 0.3 m Walls has no floor left once moved in, and a bump-out 0.4 m or 0.6 m wide off
  # the north side has no inside, so nothing is exported for any of them. At 1 m wide the bump-out's inside is 0.4 m
  # by 3 m: the rectangle's 33.6 m, less the 0.4 m opening, plus 6.4 m round the bump-out.
  def test_walls_thicker_than_the_floor_leave_its_inside_unknown
    narrow = [[0, 0], [0.5, 0], [0.5, 8], [0, 8]]
    bump = ->(width) { [[0, 0], [10, 0], [10, 8], [5 + width, 8], [5 + width, 11], [5, 11], [5, 8], [0, 8]] }
    [narrow, bump.call(0.4), bump.call(0.6)].each do |outline|
      basement = only(zone("zon_B", outline, -2.5, 0), BASEMENT)
      assert_equal [nil, nil], basement.values.values_at("floor_area_m2", "exposed_perimeter_m"), outline.inspect
      assert_equal "Moved in by its Walls' thickness, part of the floor is narrower than its Walls, so its inside " \
                   "area and perimeter are unknown.", basement.reasons.fetch("floor_area_m2")
    end
    assert_values({ "floor_area_m2" => 70.76, "exposed_perimeter_m" => 39.6 },
                  only(zone("zon_B", bump.call(1.0), -2.5, 0), BASEMENT))
  end

  # The south Wall is two Faces, Ground to x = 4 m and Outdoors beyond: each part of the floor edge is exposed, and
  # the two parts are in line. Split 0.2 m from the corner, the first part is shorter than the corner cuts back,
  # and the part in line with it makes up the difference.
  def test_a_wall_split_in_two_above_one_floor_edge
    [[4, 2.0833], [0.2, 1.8194]].each do |split, depth|
      faces = zone("zon_B", RECTANGLE, -2.5, 0).reject { |face| face.face_type == "Wall" && south?(face) } +
              [wall("zon_B", [0, 0], [split, 0], -2.5, 0, "Ground"),
               wall("zon_B", [split, 0], [10, 0], -2.5, 0, "Outdoors")]
      assert_values({ "floor_area_m2" => 69.56, "exposed_perimeter_m" => 33.6, "depth_below_grade_m" => depth },
                    only(faces, BASEMENT))
    end
  end

  # A basement and a slab on grade at grade beside it share a line in plan, which neither counts. The basement
  # covers the floor in a Zone with a Ground Wall and the slab the rest. Depth: 90 m² over 28 m.
  def test_a_basement_beside_a_slab_on_grade_shares_the_floors_out
    faces = zone("zon_B", RECTANGLE, -2.5, 0) +
            zone("zon_S", [[10, 0], [16, 0], [16, 8], [10, 8]], 0, 3, :walls => "Outdoors")
    basement, slab = S.call(faces, SEGMENT, [BASEMENT, SLAB])
    assert_values({ "floor_area_m2" => 71.78, "exposed_perimeter_m" => 26.8, "depth_below_grade_m" => 3.2143 },
                  basement)
    assert_values({ "floor_area_m2" => 48.0, "exposed_perimeter_m" => 20.0 }, slab)
    assert_equal [["zon_B"], ["zon_S"]], [basement.zone_ids, slab.zone_ids]
  end

  INNER = %w[Adiabatic Surface Adiabatic Surface].freeze

  # Middle has no Ground Wall of its own, but its floor joins the two basement Zones either side at one level, so
  # it goes with the basement around it rather than the slab.
  def test_an_inner_basement_zone_with_no_outside_wall_goes_with_the_basement
    faces = zone("zon_W", [[0, 0], [4, 0], [4, 4], [0, 4]], -2.5, 0, :walls => %w[Ground Surface Ground Ground]) +
            zone("zon_M", [[4, 0], [8, 0], [8, 4], [4, 4]], -2.5, 0, :walls => INNER) +
            zone("zon_E", [[8, 0], [12, 0], [12, 4], [8, 4]], -2.5, 0, :walls => %w[Ground Ground Ground Surface]) +
            zone("zon_S", [[20, 0], [26, 0], [26, 4], [20, 4]], 0, 3, :walls => "Outdoors")
    basement, slab = S.call(faces, SEGMENT, [SLAB, BASEMENT]).reverse
    assert_equal [%w[zon_E zon_M zon_W], 3], [basement.zone_ids, basement.floor_count]
    assert_equal ["zon_S"], slab.zone_ids
  end

  def test_two_slabs_on_grade_find_nothing
    found = S.call(zone("zon_B", RECTANGLE, 0, 3, :walls => "Outdoors"), SEGMENT, [SLAB, SLAB])
    reason = "Two interfaces could cover these floors, so none is worked out."
    found.each do |slab|
      assert_equal(slab.values.transform_values { nil }, slab.values)
      assert_equal(slab.values.transform_values { reason }, slab.reasons)
    end
  end

  # A basement cannot be moved in by a Wall of unknown thickness, and that Wall has no U-value; a slab on grade is
  # measured at the outside and needs neither.
  def test_a_wall_with_no_assembly
    faces = zone("zon_B", RECTANGLE, -2.5, 0, :thickness => [nil, 0.3, 0.3, 0.3])
    basement = only(faces, BASEMENT)
    assert_equal [nil, nil, nil], basement.values.values_at("floor_area_m2", "exposed_perimeter_m", "wall_u_w_m2k")
    assert_equal "A Wall on the exposed perimeter in Zone zon_B has no Assembly, so its thickness is unknown.",
                 basement.reasons.fetch("floor_area_m2")
    assert_equal "A Ground Wall in Zone zon_B has no Assembly with a thermal resistance, so the basement wall " \
                 "U-value is unknown.", basement.reasons.fetch("wall_u_w_m2k")
    assert_values({ "floor_area_m2" => 80.0, "exposed_perimeter_m" => 36.0 }, only(faces, SLAB))
  end

  def test_no_ground_wall_leaves_the_depth_unknown_and_no_ground_floor_leaves_everything
    faces = zone("zon_B", RECTANGLE, 0, 3, :walls => "Outdoors")
    basement = only(faces, BASEMENT)
    assert_equal [nil, nil], basement.values.values_at("depth_below_grade_m", "wall_u_w_m2k")
    assert_equal "No Wall in these Zones is Ground, so the depth is unknown.",
                 basement.reasons.fetch("depth_below_grade_m")

    crawlspace = only(zone("zon_B", RECTANGLE, 0, 3, :floor => "Outdoors"), "suspended_floor")
    assert_equal "No Face in this Segment is a Ground floor.", crawlspace.reasons.fetch("floor_area_m2")
    assert_equal "PH-Composer does not read the crawlspace vent openings from the Model.",
                 crawlspace.reasons.fetch("vent_opening_m2")
  end

  # What the Segment has against the ground, whatever its interfaces: a walk-out's three Ground Walls and its floor,
  # and nothing for another Segment's Zone.
  def test_ground_counts_the_segments_ground_faces_and_its_floor_area
    faces = zone("zon_B", RECTANGLE, -2.5, 0, :walls => %w[Outdoors Ground Ground Ground])
    other = zone("zon_C", [[20, 0], [24, 0], [24, 4], [20, 4]], 0, 3).map do |face|
      face.dup.tap { |copy| copy.segment_id = "bsg_BBBBBBBBBBBB" }
    end
    assert_equal({ "face_count" => 4, "floor_count" => 1, "floor_area_m2" => 80.0, "wall_count" => 3 },
                 S.ground(faces + other, SEGMENT))
    assert_equal({ "face_count" => 0, "floor_count" => 0, "floor_area_m2" => 0.0, "wall_count" => 0 },
                 S.ground(zone("zon_B", RECTANGLE, 0, 3, :floor => "Outdoors", :walls => "Outdoors"), SEGMENT))
  end

  private

  def only(faces, type)
    S.call(faces, SEGMENT, [type]).first
  end

  def assert_values(expected, found)
    assert_equal expected, found.values.slice(*expected.keys), found.reasons.inspect
  end

  # A Zone over `outline` from `bottom` to `top`: its floor, its roof and a Wall on each outline edge. `walls` is
  # one boundary condition for every Wall or one per edge ("AirBoundary" is an air boundary, nil a Wall with no
  # boundary, :unassigned a Face with no valid record);
  # `thickness` the same for the Walls' Assemblies, nil for none.
  def zone(id, outline, bottom, top, floor: "Ground", walls: "Ground", thickness: 0.3)
    [floor(id, [outline.reverse], bottom, :boundary => floor),
     face(id, "RoofCeiling", "Outdoors", [outline.map { |x, y| [x, y, top] }], 2.0, 0.3)] +
      walls(id, outline, bottom, top, :walls => walls, :thickness => thickness)
  end

  def floor(id, loops, height, boundary: "Ground")
    face(id, "Floor", boundary, loops.map { |loop| loop.map { |x, y| [x, y, height] } }, 3.0, 0.3)
  end

  def walls(id, outline, bottom, top, walls: "Ground", thickness: 0.3)
    outline.each_with_index.map do |point, index|
      boundary = walls.is_a?(Array) ? walls[index] : walls
      width = thickness.is_a?(Array) ? thickness[index] : thickness
      wall(id, point, outline[(index + 1) % outline.length], bottom, top, boundary, width)
    end
  end

  def wall(id, from, to, bottom, top, boundary, thickness = 0.3)
    loop = [[*from, bottom], [*to, bottom], [*to, top], [*from, top]]
    type = { "AirBoundary" => "AirBoundary", :unassigned => nil }.fetch(boundary, "Wall")
    boundary = { "AirBoundary" => "Surface", :unassigned => nil }.fetch(boundary, boundary)
    face(id, type, boundary, [loop], thickness && 4.0, thickness)
  end

  def face(id, type, boundary, loops, resistance, thickness)
    S::Face.new(:zone_id => id, :zone_name => id, :segment_id => SEGMENT, :face_type => type,
                :boundary_condition => boundary, :loops_m => loops.map { |loop| loop.map { |xyz| xyz.map(&:to_f) } },
                :area_m2 => PhComposer::FaceGeometry.area_m2(loops), :r_construction_m2k_w => resistance,
                :thickness_m => thickness)
  end

  def south?(face)
    face.loops_m.first.all? { |_x, y, _z| y.zero? }
  end
end
