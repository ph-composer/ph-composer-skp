# frozen_string_literal: true

require "tmpdir"
require "test_helper"
require_relative "../versions_fixture"
require_relative "../versions_measure"

class VersionsFixtureTest < PhComposerTestCase
  FIXTURE = PhComposerVersionsFixture
  GroupDef = Struct.new(:name, :instances) do
    def group?
      true
    end
  end

  def test_small_build_wrap_add_versions_and_save_complete_under_building_group
    model = Sketchup.active_model
    model.tools.use_native_tool("RectangleTool")

    started = FIXTURE.start("small")
    assert_equal "small", started.fetch("size")
    assert_equal "SelectionTool", model.tools.active_tool_name

    done = run_all_steps
    assert_equal true, done.fetch("done")
    counts = assert_small_counts(done.fetch("counts"))

    entry = FIXTURE.zone_entry(0)
    assert_equal 2, entry.path.length
    assert_equal 6, FIXTURE.zone_faces(entry.path).length
    assert_equal 6, FIXTURE.zone_faces(entry.group).length

    wrapped = FIXTURE.wrap
    assert_equal counts, wrapped.fetch("counts")
    assert_equal "Building Version 1", FIXTURE.buildings.first.name
    wrapped_entry = FIXTURE.zone_entry(0)
    assert_equal 3, wrapped_entry.path.length
    assert_equal 6, FIXTURE.zone_faces(wrapped_entry.path).length
    assert_equal 6, FIXTURE.zone_faces(wrapped_entry.group).length

    added = FIXTURE.add_versions(3)
    assert_equal 3, added.fetch("versions")
    assert_equal 2, added.fetch("made").length
    assert_equal ["Building Version 1", "Building Version 2", "Building Version 3"], FIXTURE.buildings.map(&:name)
    assert_equal [false, true, true], FIXTURE.buildings.map(&:hidden?)
    assert_equal [false, true, true], FIXTURE.buildings.map(&:locked?)
    assert_equal counts, FIXTURE.counts
    assert_saved_without_shared_definitions(model)
    assert_orbit_lock_comparison_restores_saved_state
  end

  def test_add_versions_restores_first_version_when_no_new_copies_are_needed
    FIXTURE.start("small")
    run_all_steps
    FIXTURE.wrap
    FIXTURE.add_versions(3)

    client = FIXTURE::Client.new
    versions = FIXTURE.checked(client, "ph_composer.building_versions.list").fetch("versions")
    second_id = versions[1].fetch("id")
    FIXTURE.committed!(client.invoke("ph_composer.building_versions.switch", "version_id" => second_id), "switch")
    assert_equal [true, false, true], FIXTURE.buildings.map(&:hidden?)

    result = FIXTURE.add_versions(3)
    assert_equal 3, result.fetch("versions")
    assert_equal [], result.fetch("made")
    assert_equal [false, true, true], FIXTURE.buildings.map(&:hidden?)
    assert_equal [false, true, true], FIXTURE.buildings.map(&:locked?)
  end

  def test_wrap_raises_on_duplicate_version_name_without_mutating_zone_paths
    FIXTURE.start("small")
    run_until_step([:window_type])
    before_paths = FIXTURE.zone_entries.map(&:path)

    client = FIXTURE::Client.new
    first_id = FIXTURE.active_building_entry.id
    FIXTURE.committed!(client.invoke("ph_composer.building_versions.duplicate",
                                     "source_id" => first_id, "name" => "Building Version 1"),
                       "duplicate")
    FIXTURE.committed!(client.invoke("ph_composer.building_versions.switch", "version_id" => first_id), "switch")

    err = assert_raises(RuntimeError) { FIXTURE.wrap }
    assert_match(/building_versions\.rename failed/, err.message)
    assert_equal before_paths, FIXTURE.zone_entries.map(&:path)
  end

  def test_save_refuses_shared_group_definition_before_writing
    model = Sketchup.active_model
    FIXTURE.start("small")
    run_until_step([:window_type])
    first = FIXTURE.active_building_entry.entity
    first.copy
    all_defs = collect_definitions(model)
    refute_empty PhComposerVersionsCheck.shared_group_definitions(all_defs)

    save_called = false
    writer = lambda do |_path|
      save_called = true
      true
    end
    Dir.mktmpdir do |dir|
      dest = File.join(dir, "shared.skp")
      model.stub(:definitions, all_defs) do
        model.stub(:save, writer) do
          err = assert_raises(RuntimeError) { FIXTURE.save(dest) }
          assert_match(/Group definitions are shared/, err.message)
        end
      end
    end
    refute save_called
  end

  def test_ducting_and_piping_reset_active_tool_before_context_open
    model = Sketchup.active_model
    model.tools.use_native_tool("RectangleTool")

    FIXTURE.start("small")
    FIXTURE.instance_variable_set(:@equipment, 1)
    steps = FIXTURE.instance_variable_get(:@steps)
    steps << [:equipment] << [:ducting, 0] << [:piping, 0]

    until steps.empty?
      model.tools.use_native_tool("RectangleTool") if %i[ducting piping].include?(steps.first.first)
      run_next_step
    end

    counts = FIXTURE.counts
    assert_equal 1, counts.fetch("ventilators")
    assert_equal 1, counts.fetch("ducting_groups")
    assert_equal 1, counts.fetch("piping_groups")
    assert_equal({}, counts.fetch("findings"))
    assert_equal "SelectionTool", model.tools.active_tool_name
  end

  def test_windows_batches_placements_per_zone
    FIXTURE.start("small")
    run_until_step([:windows, 0])

    place_calls = []
    original = WindowAuthoringWalkthrough.method(:invoke_checked)
    spy = lambda do |client, name, params|
      place_calls << params.fetch("placements").length if name == "units.place"
      original.call(client, name, params)
    end
    WindowAuthoringWalkthrough.stub(:invoke_checked, spy) { FIXTURE.windows(0) }

    assert_equal [FIXTURE::WINDOWS_PER_ZONE], place_calls
  end

  def test_spaces_composes_nonidentity_building_and_zone_transformations
    FIXTURE.start("small")
    run_until_step([:spaces, 0])

    building = FIXTURE.active_building_entry.entity
    offset = [FIXTURE.metres(5), FIXTURE.metres(7), FIXTURE.metres(1)]
    building.transformation = Geom::Transformation.translation(offset) * building.transformation

    # Zone 1 sits at local x = 12 m, so both Building and Zone transforms are non-identity.
    FIXTURE.spaces(1)

    counts = FIXTURE.counts
    assert_equal FIXTURE::SPACES_PER_ZONE, counts.fetch("spaces")
    assert_equal({}, counts.fetch("findings"))

    expected_x_min = FIXTURE.metres(5 + 12 + 0.3)
    expected_x_max = FIXTURE.metres(5 + 12 + 8.3 + 3.6)
    expected_y_min = FIXTURE.metres(7 + 0.3)
    expected_y_max = FIXTURE.metres(7 + 3.3 + 2.6)
    expected_z = FIXTURE.metres(1 + 0.5)
    space_groups = building.entities.grep(Sketchup::Group).select { |group| FIXTURE.space_group?(group) }
    assert_equal FIXTURE::SPACES_PER_ZONE, space_groups.length
    xs, ys, zs = space_world_bounds(building, space_groups)
    assert_in_delta expected_x_min, xs.min, 0.01
    assert_in_delta expected_x_max, xs.max, 0.01
    assert_in_delta expected_y_min, ys.min, 0.01
    assert_in_delta expected_y_max, ys.max, 0.01
    assert_in_delta expected_z, zs.min, 0.01
  end

  def test_assign_in_group_raises_when_context_open_refuses
    fake_walk = Object.new
    fake_walk.define_singleton_method(:open_group) do |_group_id|
      { "status" => "busy", "code" => "session.busy", "message" => "Rectangle tool is in use." }
    end

    err = assert_raises(RuntimeError) do
      FIXTURE.assign_in_group(fake_walk, { "value" => { "group_id" => "grp_1" } }, [1]) { flunk("should not yield") }
    end
    assert_match(/context\.open failed: session\.busy/, err.message)
  end

  private

  def assert_small_counts(counts)
    assert_equal 3, counts.fetch("zones")
    assert_equal 18, counts.fetch("faces")
    assert_equal 4, counts.fetch("surface_faces")
    assert_equal 36, counts.fetch("window_units")
    assert_equal 18, counts.fetch("spaces")
    assert_equal({ "zones" => 0, "window_units" => 0, "spaces" => 0 }, counts.fetch("repeated_ids"))
    assert_equal({}, counts.fetch("findings"))
    counts
  end

  def assert_saved_without_shared_definitions(model)
    all_defs = collect_definitions(model)
    assert all_defs.any?(&:group?), "expected reachable Group definitions"
    assert_equal [], PhComposerVersionsCheck.shared_group_definitions(all_defs)
    Dir.mktmpdir do |dir|
      dest = File.join(dir, "small-v3.skp")
      writer = lambda do |path|
        File.write(path, "synthetic skp")
        true
      end
      saved = model.stub(:definitions, all_defs) { model.stub(:save, writer) { FIXTURE.save(dest) } }
      assert_equal "small-v3.skp", saved.fetch("file")
      assert_operator saved.fetch("bytes"), :>, 0
    end
  end

  def assert_orbit_lock_comparison_restores_saved_state
    assert_equal [true, true], FIXTURE.buildings.select(&:hidden?).map(&:locked?)
    unlocked_states = nil
    locked_states = nil
    PhComposerVersionsMeasure.with_hidden_lock_state(false) do
      unlocked_states = FIXTURE.buildings.select(&:hidden?).map(&:locked?)
    end
    PhComposerVersionsMeasure.with_hidden_lock_state(true) do
      locked_states = FIXTURE.buildings.select(&:hidden?).map(&:locked?)
    end
    assert_equal [false, false], unlocked_states
    assert_equal [true, true], locked_states
    assert_equal [true, true], FIXTURE.buildings.select(&:hidden?).map(&:locked?)
  end

  def collect_definitions(model)
    seen = {}
    walk = lambda do |entities|
      entities.each do |entity|
        next unless entity.is_a?(Sketchup::Group)

        seen[entity.definition.persistent_id] ||= GroupDef.new(entity.name, entity.definition.instances)
        walk.call(entity.entities)
      end
    end
    walk.call(model.entities)
    model.definitions.to_a + seen.values
  end

  def space_world_bounds(building, space_groups)
    points = space_groups.flat_map do |space_group|
      volume = space_group.entities.grep(Sketchup::Group).first
      world = building.transformation * space_group.transformation * volume.transformation
      volume.entities.grep(Sketchup::Face).first.vertices.map { |vertex| vertex.position.transform(world) }
    end
    [points.map(&:x), points.map(&:y), points.map(&:z)]
  end

  def run_all_steps
    result = nil
    loop do
      result = FIXTURE.advance(60)
      break if result.fetch("done")
    end
    result
  end

  def run_next_step
    steps = FIXTURE.instance_variable_get(:@steps)
    step, *args = steps.first
    FIXTURE.send(step, *args)
    steps.shift
  end

  def run_until_step(target)
    steps = FIXTURE.instance_variable_get(:@steps)
    run_next_step until steps.empty? || steps.first == target
  end
end
