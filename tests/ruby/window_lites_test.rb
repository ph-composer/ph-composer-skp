# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/window_record_fixtures"
require_relative "../support/assembly_assignment_fixtures"

# The lites read: one row per glazed element of each placed Window, with its world outline and the thermal values its
# Type gives it. The Type here is 2 m wide and 2 m high: a glazed element over an Empty one on the left, and over an
# opaque door on the right.
class WindowLitesTest < PhComposerTestCase
  include WindowRecordFixtures
  include AssemblyAssignmentFixtures

  U = PhComposer::Windows::Units
  PREFIX = "ph_composer.windows"
  SIDES = W::Types::SIDES

  def setup
    super
    assignment_setup
    PhComposer::Registry.install([W]) unless PhComposer::Registry.installed?(W::FEATURE_ID)
    points = [[0, 0, 0], [1000, 0, 0], [1000, 1000, 0], [0, 1000, 0]].map { |point| Geom::Point3d.new(*point) }
    @group = Sketchup::Group.new(1000, Sketchup::Entities.new([Sketchup::Face.new(1001, {}, :points => points)]))
    @model.entities << @group
    done("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [1000])
    assignment_classify(assignment_faces, "face_type" => { "mode" => "set", "value" => "Wall" },
                                          "boundary_condition" => { "mode" => "set", "value" => "Outdoors" })
    @host = assignment_faces.first.fetch("reference")
    @frame = create("frames", "name" => "Frame", "width_m" => 0.1, "uf_w_m2k" => 1.0, "psi_g_w_mk" => 0.0,
                              "frsi" => 0.8)
    @bare = create("frames", "name" => "Frame without Uf", "width_m" => 0.1, "psi_g_w_mk" => 0.0)
    @glazing = create("glazings", "name" => "Glazing", "ug_w_m2k" => 0.5, "g_value" => 0.5)
    @type_id = create("types", mulled_type)
  end

  def done(name, params)
    result = assignment_invoke(name, params)
    assert_equal "completed", result.fetch("status"), result.inspect
    result.fetch("value")
  end

  def create(collection, values)
    done("#{PREFIX}.#{collection}.create", "values" => values).fetch("id")
  end

  def mulled_type
    cells = [[0, 0, "glazed", {}], [0, 1, "glazed", {}], [1, 0, "empty", {}],
             [1, 1, "glazed", { "export_as" => "opaque_door" }]].map do |row, column, kind, extra|
      cell = W::Types.blank(row, column, :identity => window_allocator).merge("kind" => kind)
      next cell if kind == "empty"

      cell.merge("glazing_id" => @glazing, "frames" => SIDES.to_h { |side| [side, @frame] }).merge(extra)
    end
    { "name" => "Mulled", "rows_m" => [1.0, 1.0], "columns_m" => [0.8, 1.2], "elements" => cells }
  end

  def place(*positions)
    placements = positions.map do |x|
      { "host" => @host, "type_id" => @type_id, "anchor" => "sill_left", "offsets" => { "x_m" => x, "y_m" => 3.0 } }
    end
    done("#{PREFIX}.units.place", "placements" => placements)
  end

  def lites
    assignment_query("#{PREFIX}.units.lites.all").fetch("lites")
  end

  def type_values
    assignment_query("#{PREFIX}.types.list", "ids" => [@type_id]).fetch("records").first.fetch("values")
  end

  def assert_points(expected, actual)
    assert_equal expected.length, actual.length
    expected.flatten.zip(actual.flatten).each { |left, right| assert_in_delta left, right, 1e-9 }
  end

  def units
    U::Occurrences.all(PhComposer::Scope.active(@model))
  end

  def test_each_glazed_element_is_a_lite_and_an_empty_or_opaque_one_is_not
    place(2.0)
    rows = lites
    elements = type_values.fetch("elements")
    assert_equal elements.first(2).map { |cell| cell.fetch("id") }, rows.map { |row| row.fetch("element_id") }
    assert_equal [units.first.reference], rows.map { |row| row.fetch("unit") }.uniq
    assert_equal [[@host.fetch("zone_id"), "Mulled"]], rows.map { |row| row.values_at("zone_id", "type_name") }.uniq
    assert_points [[2.0, 4.0, 0], [2.8, 4.0, 0], [2.8, 5.0, 0], [2.0, 5.0, 0]], rows.first.fetch("outline_m")
    assert_points [[2.8, 4.0, 0], [4.0, 4.0, 0], [4.0, 5.0, 0], [2.8, 5.0, 0]], rows.last.fetch("outline_m")
    # 0.6 × 0.8 m of glass at 0.5 in a 0.8 × 1.0 m element whose Frames are at 1.0.
    assert_in_delta ((0.48 * 0.5) + 0.32) / 0.8, rows.first.fetch("uw_w_m2k"), 1e-9
    assert_in_delta 0.8, rows.first.fetch("area_m2"), 1e-9
    assert_equal 0.5, rows.first.fetch("ug_w_m2k")
    assert_equal SIDES.to_h { |side| [side, { "uf_w_m2k" => 1.0, "frsi" => 0.8 }] }, rows.first.fetch("frames")
    assert_equal [[], []], rows.map { |row| row.fetch("findings") }, "an unset installation does not bear on Uw"
  end

  def test_a_missing_uf_withholds_uw_and_says_why
    place(2.0)
    values = type_values
    changed = PhComposer::DeepCopy.call(values.fetch("elements"))
    changed.first.fetch("frames")["left"] = @bare
    done("#{PREFIX}.types.update", "id" => @type_id, "values" => { "elements" => changed },
                                   "expected_values" => { "elements" => values.fetch("elements") })
    first, second = lites
    assert_nil first.fetch("uw_w_m2k")
    assert_equal ["window_type.construction_unresolved"], first.fetch("findings")
    assert_equal({ "uf_w_m2k" => nil, "frsi" => nil }, first.dig("frames", "left"))
    refute_nil first.fetch("outline_m")
    refute_nil second.fetch("uw_w_m2k")
  end

  def test_a_rotated_and_mirrored_zone_and_a_copy_of_it_place_each_lite_through_every_transform
    place(2.0)
    before = lites
    # A quarter turn about z, mirrored, moved 10 m along x and 1 m up.
    metre = 1.0 / 0.0254
    turned = Geom::Transformation.new([0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 10 * metre, 0, metre, 1])
    zone = PhComposer::OccurrencePath.entity_at(@model, @host.fetch("zone_path"))
    zone.transformation = turned
    after = lites
    before.zip(after).each do |old, new|
      assert_points old.fetch("outline_m").map { |x, y, z| [y + 10, x, z + 1] }, new.fetch("outline_m")
      assert_equal old.except("outline_m"), new.except("outline_m")
    end
    # A native copy of the Zone shares its definition and moves by its own transform.
    lift = Geom::Transformation.translation([0, 0, 3 * metre])
    copy = Sketchup::Group.new(7000, zone.entities, :transformation => lift * turned)
    assignment_building.entities << copy
    rows = lites
    assert_equal 4, rows.length
    lifted = rows.select { |row| row.dig("unit", "entity_path").include?(7000) }
    after.zip(lifted).each do |old, new|
      assert_points old.fetch("outline_m").map { |x, y, z| [x, y, z + 3] }, new.fetch("outline_m")
    end
  end

  def test_a_unit_made_unique_keeps_its_outline_until_its_type_changes_without_it
    place(2.0, 8.0)
    values = type_values
    units.first.entity.definition =
      U::DefinitionWriter.create(:model => @model, :type => values.merge("id" => @type_id),
                                 :plan => U::DefinitionPlan.build(values))
    assert(lites.all? { |row| row.fetch("outline_m") && row.fetch("findings").empty? })
    done("#{PREFIX}.types.update", "id" => @type_id, "values" => { "columns_m" => [1.0, 1.2] },
                                   "expected_values" => { "columns_m" => values.fetch("columns_m") })
    left_behind, current = lites.partition { |row| row.fetch("unit") == units.first.reference }
    assert_equal [[nil, ["window.geometry_differs"]]] * 2,
                 left_behind.map { |row| row.values_at("outline_m", "findings") }
    assert(current.all? { |row| row.fetch("outline_m") && row.fetch("findings").empty? })
  end

  def test_a_scaled_unit_says_its_outline_is_not_the_types_size_and_an_unglued_one_has_no_zone
    place(2.0)
    entity = units.first.entity
    entity.transformation = entity.transformation * Geom::Transformation.scaling(2, 1, 1)
    entity.glued_to = nil
    row = lites.first
    assert_equal ["window.scaled"], row.fetch("findings")
    assert_in_delta 1.6, row.fetch("outline_m")[1][0] - row.fetch("outline_m")[0][0], 1e-9
    assert_nil row.fetch("zone_id")
    assert_nil assignment_query("#{PREFIX}.units.lites.all").fetch("units").first.fetch("zone_path")
  end

  def test_a_unit_whose_type_is_missing_has_no_lites_and_does_not_refuse_the_read
    place(2.0, 8.0)
    unit = units.first
    U::STORE.write(unit.entity, unit.record.merge("window_type_id" => "wnt_Unknown00000"))
    read = assignment_query("#{PREFIX}.units.lites.all")
    assert_equal [units.last.reference], read.fetch("lites").map { |row| row.fetch("unit") }.uniq
    assert_equal [[units.first.reference, false], [units.last.reference, true]],
                 read.fetch("units").map { |row| row.values_at("reference", "type_found") }
  end

  def test_a_type_with_a_blank_dimension_keeps_its_lites_without_an_outline
    place(2.0)
    W::Types::KIND.store.write(@model, W::Types::KIND.store.read(@model, @type_id).merge("rows_m" => [1.0, nil]))
    rows = lites
    assert_equal 2, rows.length
    assert_equal [[nil, nil, nil, ["window_type.dimensions_incomplete"]]] * 2,
                 rows.map { |row| row.values_at("outline_m", "area_m2", "uw_w_m2k", "findings") }
    assert_equal 0.5, rows.first.fetch("ug_w_m2k")
  end

  def test_the_pages_joined_are_the_whole_read
    place(2.0, 8.0, 14.0)
    rows = []
    cursor = nil
    loop do
      page = assignment_query("#{PREFIX}.units.lites.list", { "limit" => 2, "cursor" => cursor }.compact)
      assert_equal 6, page.fetch("total")
      rows.concat(page.fetch("lites"))
      break unless (cursor = page.fetch("next_cursor"))
    end
    assert_equal lites, rows
  end

  def test_a_bad_limit_or_cursor_refuses_before_any_unit_is_read
    place(2.0, 8.0)
    cursor = assignment_query("#{PREFIX}.units.lites.list", "limit" => 1).fetch("next_cursor")
    other = assignment_query("#{PREFIX}.units.outlines", "limit" => 1).fetch("next_cursor")
    place(14.0)
    # An unreadable record makes any walk refuse with its own code.
    entity = units.first.entity
    entity.set_attribute(U::STORE.dictionary, U::STORE.key, "{")
    codes = [{ "limit" => 0 }, { "cursor" => "x" }, { "cursor" => other }, { "cursor" => cursor }, {}].map do |params|
      API.query(:context => @context, :name => "#{PREFIX}.units.lites.list", :params => params).fetch("code")
    end
    assert_equal %w[query.limit_invalid params.invalid params.invalid query.cursor_expired record.unreadable], codes
  end

  def test_a_negative_psi_g_can_take_uw_below_zero_and_both_reads_answer_it
    place(2.0)
    done("#{PREFIX}.frames.update", "id" => @frame, "values" => { "psi_g_w_mk" => -0.25 }, "expected_values" => {})
    listed = assignment_query("#{PREFIX}.units.lites.list").fetch("lites")
    assert_operator listed.first.fetch("uw_w_m2k"), :<, 0
    assert_equal lites, listed
  end

  def test_a_page_cuts_a_very_long_type_name_and_the_whole_read_does_not
    place(2.0)
    name = "N" * 25_000
    done("#{PREFIX}.types.update", "id" => @type_id, "values" => { "name" => name }, "expected_values" => {})
    row = assignment_query("#{PREFIX}.units.lites.list", "limit" => 1).fetch("lites").first
    assert_equal [name[0, 256], ["type_name"]], row.values_at("type_name", "truncated")
    assert_equal name, lites.first.fetch("type_name")
  end

  def test_only_the_active_building_versions_lites_are_read_and_a_locked_one_reads_the_same
    place(2.0)
    version = done("ph_composer.building_versions.duplicate", "name" => "Option B").fetch("id")
    active = PhComposer::Scope.active(@model).group
    rows = lites
    assert_equal 2, rows.length
    assert_equal [active.persistent_id], rows.map { |row| row.dig("unit", "entity_path", 0) }.uniq
    done("ph_composer.building_versions.set_locked", "version_id" => version, "locked" => true)
    assert active.locked?
    assert_equal rows, lites
  end
end
