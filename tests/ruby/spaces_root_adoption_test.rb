# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/space_fixtures"

# Create Space in a file with a Building Version: a Space made outside the Building Group joins the active
# version, and a Space an earlier build left outside is named and can be moved in (#790).
class SpacesRootAdoptionTest < PhComposerTestCase
  include SpaceFixtures

  API = PhComposer::API
  BV = PhComposer::BuildingVersions
  VERSION_ID = "bvr_AAAAAAAAAAAA"

  def setup
    super
    @model = Sketchup.active_model
    @zone = zone_group(1000, "A", [])
    @building = version_group(900, VERSION_ID, "Building", [@zone])
    @building.transformation = Geom::Transformation.translation([50.0, 20.0, 0.0])
    @model.entities << @building
    BV.write_state(@model, :active_id => VERSION_ID, :order => [VERSION_ID])
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_a_space_made_at_the_root_joins_the_active_version_where_it_was_drawn_in_one_undo_step
    face = floor_face(3000, rectangle(1, 1, 2, 3))
    @model.entities << face
    drawn = world_points(face, Geom::Transformation.new)
    steps = @model.operations.length

    result = create([[3000]])

    assert_equal %w[completed committed], result.values_at("status", "effect"), result.inspect
    assert_equal [true, VERSION_ID, "Building"],
                 result.fetch("value").values_at("adopted_into_version", "version_id", "version_name")
    row = listed.fetch(0)
    assert_equal [900], row.dig("reference", "entity_path")[0...-1]
    created = result.fetch("affected").find { |entry| entry["kind"] == SPACES::SPACE_KIND }
    assert_equal row.fetch("reference"), created.fetch("reference")
    assert_equal [900, created.dig("reference", "entity_path", 1)],
                 all.dig("spaces", 0, "volumes", 0, "reference", "entity_path")[0, 2]
    assert_equal [false, true], all.dig("spaces", 0, "volumes", 0).values_at("moved", "protected")
    space = @building.entities.grep(Sketchup::Group).find { |group| SPACES::SPACE_STORE.read(group) }
    volume = space.entities.grep(Sketchup::Group).first
    assert_equal drawn, world_points(volume.entities.grep(Sketchup::Face).first,
                                     @building.transformation * space.transformation * volume.transformation)
    assert_nil @model.active_path, "the user stays at the root"
    assert_equal steps + 1, @model.operations.length

    @model.undo
    assert_empty listed
    assert_includes @model.entities.to_a.map(&:persistent_id), 3000
  end

  def test_a_space_drawn_in_an_open_plain_group_outside_the_building_joins_it_too
    face = floor_face(3010, rectangle(1, 1, 2, 3))
    wrapper = Sketchup::Group.new(3001, Sketchup::Entities.new([face]))
    @model.entities << wrapper
    @model.active_path = [wrapper]

    result = create([[3001, 3010]], "zone" => { "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [900, 1000] })

    assert result.dig("value", "adopted_into_version"), result.inspect
    assert_equal "zon_AAAAAAAAAAAA", listed.dig(0, "zone", "zone_id")
    assert_equal [3001], @model.active_path.map(&:persistent_id)
  end

  def test_a_space_drawn_in_the_open_building_stays_there
    @building.entities << floor_face(3000, rectangle(1, 1, 2, 3))
    @model.active_path = [@building]

    result = create([[900, 3000]])

    assert_equal [false, VERSION_ID], result.fetch("value").values_at("adopted_into_version", "version_id")
    assert_equal 1, listed.length
  end

  def test_a_file_with_no_building_version_keeps_its_space_at_the_root
    @model.entities.erase_entities(@building)
    BV.delete_state(@model)
    @model.entities << floor_face(3000, rectangle(1, 1, 2, 3))

    result = create([[3000]])

    value = result.fetch("value")
    assert_equal [false, false], [value.fetch("adopted_into_version"), value.key?("version_id")]
    assert_equal 1, listed.dig(0, "reference", "entity_path").length
    assert_empty all.fetch("findings")
    assert_empty BV.index(@model)
  end

  def test_the_menu_review_and_create_place_a_space_drawn_at_the_root_in_the_building
    face = floor_face(3000, rectangle(1, 1, 2, 3))
    @model.entities << face
    @model.selection.add(face)

    panel = Struct.new(:proc).new(-> {})

    review = PhComposer::Commands.stub(:open_panel, -> { panel }) do
      SPACES::CreateRoute.client(@session).run.fetch("value")
    end
    assert_equal [[[3000]], []], review.values_at("accepted", "left_out")
    result = create(review.fetch("accepted"))

    assert result.dig("value", "adopted_into_version"), result.inspect
    assert_equal 1, listed.length
  end

  def test_create_and_its_preview_refuse_at_the_root_when_the_active_version_cannot_take_a_space
    @model.entities << floor_face(3000, rectangle(1, 1, 2, 3))
    record = BV.build_record(:id => VERSION_ID, :name => "Building", :locked => true)
    BV.write_record(@building, record)
    assert_create_refused("target.locked", [[3000]])
    BV.write_record(@building, record.merge("locked" => false))

    twin = Sketchup::Group.new(901, @building.entities)
    @model.entities << twin
    assert_create_refused("target.shared_definition", [[3000]])
    @model.entities.erase_entities(twin)

    BV.write_state(@model, :active_id => nil, :order => [VERSION_ID])
    assert_create_refused("target.not_found", [[3000]])
  end

  def test_create_refuses_inside_an_inactive_version_and_in_a_zone_outside_the_building
    inactive = version_group(950, "bvr_BBBBBBBBBBBB", "Option B", [floor_face(3100, rectangle(1, 1, 2, 3))])
    outside = zone_group(960, "O", [floor_face(3200, rectangle(1, 1, 2, 3))])
    @model.entities << inactive << outside
    BV.write_state(@model, :active_id => VERSION_ID, :order => [VERSION_ID, "bvr_BBBBBBBBBBBB"])

    @model.active_path = [inactive]
    assert_create_refused("target.not_found", [[950, 3100]])
    @model.active_path = [outside]
    assert_create_refused("target.wrong_hierarchy", [[960, 3200]])
  end

  def test_a_space_left_outside_is_named_located_and_moved_in_where_it_stands_in_one_undo_step
    face, reference = strand_space
    drawn = world_points(face, @stranded.transformation)

    assert_empty listed, "it is in no version, so no list shows it"
    finding = all.fetch("findings").fetch(0)
    assert_equal ["space.outside_version", false, "adopt_outside", reference],
                 finding.values_at("code", "blocks_export", "repair", "reference")
    assert_includes finding.fetch("message"), "Space 101 Kitchen"
    assert_equal ["space.outside_version"],
                 query("ph_composer.spaces.findings.list").fetch("findings").map { |row| row.fetch("code") }
    assert_equal 1, query("ph_composer.spaces.list").fetch("stray_finding_count")

    check = query("ph_composer.spaces.export_preflight")
    row = check.fetch("findings").find { |entry| entry["code"] == "space.outside_version" }
    locate = row.fetch("locate")
    located = API.view(:context => @context, :name => locate.fetch("name"), :params => locate.fetch("params"))
    assert_equal "completed", located["status"], located.inspect
    assert_equal [@stranded], @model.selection.to_a

    repair = check.fetch("repairs").find { |entry| entry["action"] == "ph_composer.spaces.adopt_outside" }
    whole = API.export_preflight(:context => @context)
    assert_equal "completed", whole["status"], whole.inspect
    assert_includes whole.dig("value", "repairs"), repair
    result = invoke(repair.fetch("action"), repair.fetch("params"))
    assert_equal %w[completed committed], result.values_at("status", "effect"), result.inspect
    assert_equal [["spc_KKKKKKKKKKKK", "zon_AAAAAAAAAAAA"]],
                 listed.map { |space| [space.fetch("id"), space.dig("zone", "zone_id")] }
    assert_empty all.fetch("findings")
    volume = all.dig("spaces", 0, "volumes", 0)
    assert_equal [false, true], volume.values_at("moved", "protected")
    placed = @building.entities.grep(Sketchup::Group).find { |group| SPACES::SPACE_STORE.read(group) }
    moved = placed.entities.grep(Sketchup::Group).first.entities.grep(Sketchup::Face).first
    assert_equal drawn, world_points(moved, @building.transformation * placed.transformation)

    @model.undo
    assert_empty listed
    assert_equal ["space.outside_version"], all.fetch("findings").map { |entry| entry.fetch("code") }
  end

  def test_adopting_all_outside_geometry_takes_a_stranded_space
    strand_space
    result = invoke("ph_composer.building_versions.adopt_outside", {})
    assert_equal 1, result.dig("value", "adopted_count"), result.inspect
    assert_equal ["spc_KKKKKKKKKKKK"], listed.map { |space| space.fetch("id") }
    assert_empty all.fetch("findings")
  end

  def test_moving_a_stranded_space_in_closes_the_open_group_first
    _face, reference = strand_space
    [900, 4000].each do |open_id|
      @model.active_path = [@model.entities.to_a.find { |entity| entity.persistent_id == open_id }]
      result = invoke("ph_composer.spaces.adopt_outside", "space" => reference)
      assert_equal "completed", result["status"], result.inspect
      assert_empty Array(@model.active_path), "an open Building Group would place it in other coordinates"
      @model.undo
    end
  end

  def test_moving_a_stranded_space_in_refuses_with_a_group_open_in_a_model_sketchup_does_not_show
    _face, reference = strand_space
    @model.active_path = [@building]
    Sketchup.active_model = Sketchup::Model.new
    assert_refused("session.inactive", "ph_composer.spaces.adopt_outside", "space" => reference)
    assert_equal [@building], @model.active_path
    assert_includes @model.entities.to_a, @stranded
  ensure
    Sketchup.active_model = @model
  end

  def test_a_stranded_space_is_named_though_an_unmarked_copy_of_its_group_comes_first
    _face, = strand_space
    @model.entities.erase_entities(@stranded)
    @model.entities << Sketchup::Group.new(3999, @stranded.entities) << @stranded
    assert_equal ["space.outside_version"], all.fetch("findings").map { |entry| entry.fetch("code") }
  end

  def test_moving_a_stranded_space_in_refuses_while_it_is_locked_or_shared_and_once_it_is_inside
    _face, reference = strand_space
    params = { "space" => reference }

    @stranded.locked = true
    assert_refused("target.locked", "ph_composer.spaces.adopt_outside", params)
    @stranded.locked = false
    twin = Sketchup::Group.new(4001, @stranded.entities)
    @model.entities << twin
    assert_refused("target.shared_definition", "ph_composer.spaces.adopt_outside", params)
    @model.entities.erase_entities(twin)

    assert_equal "completed", invoke("ph_composer.spaces.adopt_outside", params).fetch("status")
    assert_refused("target.not_found", "ph_composer.spaces.adopt_outside",
                   "space" => listed.dig(0, "reference"))
  end

  def test_a_space_of_an_inactive_version_is_not_called_outside
    space = space_group(4100, space_record("K", :number => "101"), [])
    @model.entities << version_group(950, "bvr_BBBBBBBBBBBB", "Option B", [space])
    BV.write_state(@model, :active_id => VERSION_ID, :order => [VERSION_ID, "bvr_BBBBBBBBBBBB"])
    assert_empty all.fetch("findings")
  end

  private

  # A Space hosted in the building's Zone whose Group an earlier build left at the root.
  def strand_space
    face = floor_face(4020, rectangle(1, 1, 2, 3), segment_record("K"))
    record = volume_record("K").merge("home_transform" => Geom::Transformation.new.to_a)
    @stranded = space_group(4000, space_record("K", :number => "101", :name => "Kitchen")
                                    .merge("zone_id" => "zon_AAAAAAAAAAAA"),
                            [volume_group(4010, record, [face])],
                            :transformation => Geom::Transformation.translation([5.0, 6.0, 0.0]))
    @model.entities << @stranded
    [face, { "space_id" => "spc_KKKKKKKKKKKK", "entity_path" => [4000] }]
  end

  def assert_create_refused(code, paths)
    preview = query("ph_composer.spaces.create_preview", "faces" => paths)
    assert_equal [[], [code]], [preview.fetch("accepted"), preview.fetch("left_out").map { |row| row.fetch("reason") }]
    assert_refused(code, "ph_composer.spaces.create", "faces" => paths)
  end

  def assert_refused(code, name, params)
    steps = @model.operations.length
    result = invoke(name, params)
    assert_equal ["refused", code, "none"], result.values_at("status", "code", "effect"), result.inspect
    assert_equal steps, @model.operations.length
  end

  def version_group(persistent_id, id, name, children, locked: false)
    group = Sketchup::Group.new(persistent_id, Sketchup::Entities.new(children), :name => name, :locked => locked)
    BV.write_record(group, BV.build_record(:id => id, :name => name, :locked => locked))
    group
  end

  def world_points(face, transform)
    face.outer_loop.vertices.map do |vertex|
      point = vertex.position.transform(transform)
      [point.x, point.y, point.z].map { |value| value.round(6) }
    end
  end

  def create(paths, **extra)
    invoke("ph_composer.spaces.create", { "faces" => paths }.merge(extra))
  end

  def invoke(name, params)
    @sequence += 1
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  def query(name, params = {})
    result = API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", result["status"], result.inspect
    result.fetch("value")
  end

  def all
    query("ph_composer.spaces.all")
  end

  def listed
    query("ph_composer.spaces.list").fetch("spaces")
  end
end
