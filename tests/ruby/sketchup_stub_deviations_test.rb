# frozen_string_literal: true

require_relative "../test_helper"

# The stub deliberately deviates from the host API in a handful of places, each because a measured
# host fact, or a piece of host machinery an offline suite cannot have, makes the naive behaviour
# a lie. Every deviation is pinned here beside the evidence, so a
# later edit to the stub cannot quietly restore the naive behaviour and take a regression with it.
class SketchupStubDeviationsTest < Minitest::Test
  def setup
    Sketchup.reset
  end

  def teardown
    Sketchup.reset
  end

  # context/SKETCHUP_HOST_BEHAVIOR.md: `write_default` accepts a string containing a double
  # quote and returns true, but `read_default` returns nil for it. Measured on 26.1.188,
  # 2026-09-15, when the Spaces table layout first stored raw JSON.
  def test_read_default_returns_nil_for_a_string_containing_a_double_quote
    assert Sketchup.write_default("ph_composer_test", "raw", '{"version":1}')

    assert_nil Sketchup.read_default("ph_composer_test", "raw")
  end

  def test_read_default_returns_every_other_shape_intact
    Sketchup.write_default("ph_composer_test", "plain", "text")
    Sketchup.write_default("ph_composer_test", "base64", "eyJ2ZXJzaW9uIjoxfQ==")
    Sketchup.write_default("ph_composer_test", "list", [1, 2])
    Sketchup.write_default("ph_composer_test", "map", { "a" => 1 })

    assert_equal "text", Sketchup.read_default("ph_composer_test", "plain")
    assert_equal "eyJ2ZXJzaW9uIjoxfQ==", Sketchup.read_default("ph_composer_test", "base64")
    assert_equal [1, 2], Sketchup.read_default("ph_composer_test", "list")
    assert_equal({ "a" => 1 }, Sketchup.read_default("ph_composer_test", "map"))
    assert_equal "fallback", Sketchup.read_default("ph_composer_test", "absent", "fallback")
  end

  # context/SKETCHUP_HOST_BEHAVIOR.md: `Sketchup.open_file` on an already open path activates
  # the existing document rather than reloading the file. The stub models both routes because a
  # real reopen needs a fresh process, which the offline suite does not have.
  def test_open_file_can_reload_into_a_fresh_model_or_reuse_the_active_one
    model = Sketchup::Model.new
    Sketchup.active_model = model
    model.set_attribute("ph_composer_test", "value", "saved")
    Sketchup.store_model("/tmp/ph-composer-stub.skp", model)

    Sketchup.open_file("/tmp/ph-composer-stub.skp")
    reloaded = Sketchup.active_model
    refute_same model, reloaded, "the default route opens a fresh document"
    assert_equal "/tmp/ph-composer-stub.skp", reloaded.path

    Sketchup.active_model = model
    Sketchup.reuse_active_model_on_open = true
    Sketchup.open_file("/tmp/ph-composer-stub.skp")

    assert_same model, Sketchup.active_model, "the reuse route activates the open document"
  end

  def test_open_file_refuses_a_path_the_process_never_stored
    refute Sketchup.open_file("/tmp/ph-composer-never-saved.skp")
  end

  # Geom::Transformation#inverse goes through Matrix, which SketchUp's own implementation does
  # not. Round-tripping must hold to the tolerance the Space transforms compare at.
  def test_transformation_inverse_round_trips_within_the_comparison_tolerance
    move = Geom::Transformation.translation([10.0, -4.5, 3.25])
    scale = Geom::Transformation.scaling(2.0)
    composed = move * scale

    identity = (composed * composed.inverse).to_a

    expected = Geom::Transformation.new.to_a
    identity.each_with_index do |value, index|
      assert_in_delta expected[index], value, 1.0e-9
    end
  end

  # The default host is the support floor, not the version the stub was first written against.
  def test_the_default_host_version_is_the_support_floor
    assert_equal "26.0.0", Sketchup.version
    assert_operator Sketchup.version.to_i, :>=, 23, "the overlay is available by default"
  end

  # SketchUp has no `Sketchup::Model#undo`: native Undo is a menu action, and an extension reaches
  # it with `Sketchup.send_action("editUndo:")`, which runs on the UI queue. The stub provides
  # `undo`/`redo` because an offline test has no UI queue to run an action on and has to step the
  # Model itself. Measured on 26.1.188, 2026-09-20, when a walkthrough written against the stub's
  # method raised `NoMethodError` on the host.
  #
  # Anything that runs on the host uses `send_action` and reads the result in a later call. The
  # walkthroughs under `tools/examples/authoring/` are the worked examples.
  def test_the_stub_steps_undo_itself_because_the_host_has_no_model_undo
    model = Sketchup.active_model
    model.start_operation("deviation", true)
    model.entities << Sketchup::Face.new(9_001)
    model.commit_operation

    assert_equal 1, model.entities.to_a.length
    assert model.respond_to?(:undo), "the stub keeps Model#undo; the host does not have it"

    model.undo

    assert_empty model.entities.to_a
  end

  # SketchUp's `Face#mesh` triangulates the Face itself, holes and concavity included. The stub fans
  # the outer loop, which is right only for a convex outline: it exists so the Colour-by cache can be
  # tested for what it batches and counts, and it is never evidence about how SketchUp tessellates.
  # What the host does with a holed or concave Face is a host-gate item.
  def test_the_stub_mesh_fans_the_outer_loop_and_ignores_holes
    square = [Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(4, 0, 0), Geom::Point3d.new(4, 4, 0),
              Geom::Point3d.new(0, 4, 0)]
    hole = [Geom::Point3d.new(1, 1, 0), Geom::Point3d.new(2, 1, 0), Geom::Point3d.new(2, 2, 0)]
    face = Sketchup::Face.new(9_101, {}, :points => square, :holes => [hole])

    assert_equal 2, face.mesh(0).count_polygons, "a fan of the four-point outline, the hole ignored"
    assert_equal [0.0, 0.0, 0.0], [face.mesh(0).point_at(1).x, face.mesh(0).point_at(1).y,
                                   face.mesh(0).point_at(1).z]
  end

  # SketchUp's `PickHelper` ray-casts the Model from screen coordinates and orders what it hits by how
  # good a pick each is. The stub answers from a table a fixture filled in, because an offline suite
  # has no camera to cast through: it is how a test says "the pointer is over this Face", and it is
  # never evidence about what the host picks. What `path_at` returns while an edit context is open is
  # a host-gate item (tools/examples/authoring/classify_tool_walkthrough.rb).
  def test_the_stub_picks_what_a_fixture_put_at_those_coordinates_in_the_order_it_listed
    view = Sketchup.active_model.active_view
    face = Sketchup::Face.new(9_201, {})
    edge = Sketchup::Edge.new(9_202, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(1, 0, 0))
    view.picks[[4, 5]] = [[edge], [face]]

    assert_equal 2, view.pick_helper.do_pick(4, 5)
    assert_equal edge, view.pick_helper.leaf_at(0)
    assert_equal [face], PhComposer::Pick.face_path(view, 4, 5), "the first path ending in a Face wins"
    assert_equal 0, view.pick_helper.do_pick(9, 9)
  end

  # The host's `volume` (context/SKETCHUP_HOST_BEHAVIOR.md, "Solid volume"): a container that is not a solid
  # answers a negative volume, and a solid's volume is scaled by its own transform and no parent's.
  def test_volume_is_negative_for_a_non_solid_and_scaled_by_the_placements_own_transform
    open = Sketchup::Group.new(1)
    assert_operator open.volume, :<, 0
    scaled = Sketchup::Group.new(2, Sketchup::Entities.new, {}, :transformation => Geom::Transformation.scaling(2))
    scaled.solid_volume = 10.0
    assert_in_delta 80.0, scaled.volume, 1e-9
  end

  # The host's Ruby `Group#copy` (context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit contexts"), unlike a
  # native copy: no dictionaries, no name, no lock and a definition of its own, while a nested Group in the copy
  # still shares the original nested definition until it is made unique.
  def test_a_ruby_group_copy_has_its_own_definition_and_no_dictionaries_and_shares_nested_groups
    nested = Sketchup::Group.new(11, Sketchup::Entities.new([Sketchup::Face.new(12, { "zone" => { "id" => "z" } })]))
    original = Sketchup::Group.new(10, Sketchup::Entities.new([nested]), { "version" => { "id" => "v" } },
                                   :name => "Building", :locked => true)
    Sketchup.active_model.entities << original

    copy = original.copy

    assert_includes Sketchup.active_model.entities.to_a, copy
    assert_nil copy.attribute_dictionaries
    assert_equal "", copy.name
    refute copy.locked?
    refute_same original.entities, copy.entities
    assert_equal 1, original.definition.instances.length
    copied_nested = copy.entities.to_a.first
    refute_equal nested.persistent_id, copied_nested.persistent_id
    assert_equal "z", copied_nested.entities.to_a.first.get_attribute("zone", "id")
    assert_same nested.entities, copied_nested.entities, "the nested Group still shares its definition"

    copied_nested.make_unique

    refute_same nested.entities, copied_nested.entities
    assert_equal 1, nested.definition.instances.length
  end

  # A copy's Edges are new Edges, still meeting where the originals met, and the source keeps its own; a hidden
  # nested Group stays hidden (context/SKETCHUP_HOST_BEHAVIOR.md, "Observers and edit contexts").
  def test_a_ruby_group_copy_leaves_the_source_edges_and_keeps_nested_groups_hidden
    corner = Sketchup::Vertex.new(Geom::Point3d.new(0, 0, 0))
    lines = [Sketchup::Edge.new(31, corner, Geom::Point3d.new(1, 0, 0)),
             Sketchup::Edge.new(32, corner, Geom::Point3d.new(0, 1, 0))]
    hidden = Sketchup::Group.new(33)
    hidden.instance_variable_set(:@hidden, true)
    original = Sketchup::Group.new(30, Sketchup::Entities.new(lines + [hidden]))
    Sketchup.active_model.entities << original

    copy = original.copy

    assert_equal [31, 32, 33], original.entities.to_a.map(&:persistent_id)
    copied_lines = copy.entities.grep(Sketchup::Edge)
    assert_equal 2, copied_lines.length
    assert copied_lines.none? { |edge| lines.include?(edge) }
    assert_same copied_lines.first.start, copied_lines.last.start
    assert copy.entities.grep(Sketchup::Group).first.hidden?
  end

  # The host makes a Group unique when it is named while its definition has more than one instance
  # (context/SKETCHUP_HOST_BEHAVIOR.md, "Re-placing a Group's definition"); with one instance it stays.
  def test_naming_a_group_whose_definition_is_shared_makes_it_unique
    shared = Sketchup::Entities.new([Sketchup::Face.new(21)])
    first = Sketchup::Group.new(22, shared)
    second = Sketchup::Group.new(23, shared)

    second.name = "Renamed"

    refute_same shared, second.entities
    refute_equal 21, second.entities.to_a.first.persistent_id
    assert_same shared, first.entities

    first.name = "Alone"

    assert_same shared, first.entities, "a Group whose definition has one instance keeps it"
  end

  # What SketchUp makes of cuts that touch (context/SKETCHUP_HOST_BEHAVIOR.md, "Cutting one Face into
  # regions that touch"). These are its unwelcome answers; nothing in the plugin should ask for them.
  def test_an_outline_beside_an_earlier_cut_leaves_a_second_face_on_top_of_it
    entities = floor_entities
    entities.add_face(level([[0, 0], [4, 0], [4, 6], [0, 6]]))
    assert_in_delta 72.0, total_area(entities)

    entities.add_face(level([[4, 0], [8, 0], [8, 6], [4, 6]]))

    assert_equal [24.0] * 4, entities.grep(Sketchup::Face).map { |face| face.area.round(6) }
  end

  def test_a_line_over_part_of_an_edge_leaves_a_spike
    entities = floor_entities
    entities.add_line(*level([[4, 0], [4, 6]]))
    entities.add_line(*level([[4, 2], [12, 2]]))
    assert_equal [4, 5, 4], corner_counts(entities)

    entities.add_line(*level([[4, 6], [4, 0]]))

    assert_operator corner_counts(entities).sum, :>, 13
    assert_in_delta 72.0, total_area(entities)
  end

  def test_a_line_adds_a_corner_to_every_face_whose_edge_it_ends_on
    entities = floor_entities
    wall = Sketchup::Face.new(12, {}, :points => [[0, 0, 0], [12, 0, 0], [12, 0, 3], [0, 0, 3]].map { |xyz|
      Geom::Point3d.new(*xyz)
    })
    entities << wall

    entities.add_line(*level([[4, 0], [4, 6]]))

    assert_equal 5, wall.outer_loop.vertices.length
    assert_equal [24.0, 48.0], (entities.grep(Sketchup::Face) - [wall]).map(&:area).sort
  end

  def test_a_loop_of_lines_inside_a_face_is_cut_out_by_find_faces
    entities = floor_entities
    corners = level([[2, 2], [4, 2], [4, 4], [2, 4]])
    edges = corners.zip(corners.rotate).map { |from, to| entities.add_line(from, to) }
    assert_equal 1, entities.grep(Sketchup::Face).length
    assert(edges.all? { |edge| edge.faces.length < 2 })

    edges.first.find_faces

    assert_equal [4.0, 68.0], entities.grep(Sketchup::Face).map(&:area).sort
    assert(edges.all? { |edge| edge.faces.length == 2 })
  end

  # Erasing the line between two Faces in one plane merges them (context/SKETCHUP_HOST_BEHAVIOR.md, "Cutting one
  # Face into regions that touch"). Which Face survives is the stub's choice, not a measurement.
  def test_erasing_the_line_between_two_faces_in_one_plane_merges_them_into_the_first
    entities = floor_entities
    line = entities.add_line(*level([[4, 0], [4, 6]]))
    first = entities.grep(Sketchup::Face).first

    entities.erase_entities(line)

    assert_equal [first], entities.grep(Sketchup::Face)
    assert_in_delta 72.0, first.area
    assert_equal 4, first.outer_loop.vertices.length
  end

  private

  def floor_entities
    Sketchup::Entities.new([Sketchup::Face.new(11, {}, :points => level([[0, 0], [12, 0], [12, 6], [0, 6]]))])
  end

  def level(points)
    points.map { |x, y| Geom::Point3d.new(x, y, 0) }
  end

  def total_area(entities)
    entities.grep(Sketchup::Face).sum(&:area)
  end

  def corner_counts(entities)
    entities.grep(Sketchup::Face).map { |face| face.outer_loop.vertices.length }
  end
end
