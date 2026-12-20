# frozen_string_literal: true

require "tmpdir"
require "test_helper"
require_relative "../versions_fixture"

class VersionsFixtureTest < PhComposerTestCase
  FIXTURE = PhComposerVersionsFixture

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
  end

  def test_ducting_and_piping_reset_active_tool_before_context_open
    model = Sketchup.active_model
    model.tools.use_native_tool("RectangleTool")

    FIXTURE.start("small")
    FIXTURE.instance_variable_set(:@equipment, 1)
    steps = FIXTURE.instance_variable_get(:@steps)
    steps << [:equipment] << [:ducting, 0] << [:piping, 0]

    # Re-select RectangleTool right before ducting/piping to prove assign_in_group resets it too.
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

  def test_spaces_composes_building_and_zone_transformations
    FIXTURE.start("small")
    run_until_step([:spaces, 0])

    building = FIXTURE.active_building_entry.entity
    offset = [FIXTURE.metres(5), FIXTURE.metres(7), FIXTURE.metres(1)]
    building.transformation = Geom::Transformation.translation(offset) * building.transformation

    FIXTURE.spaces(0)

    counts = FIXTURE.counts
    assert_equal FIXTURE::SPACES_PER_ZONE, counts.fetch("spaces")
    assert_equal({}, counts.fetch("findings"))

    # Each created Space sits at the Building Group's offset plus the Zone's local coordinates.
    entry = FIXTURE.zone_entry(0)
    expected_z = Geom::Point3d.new(0, 0, FIXTURE.metres(0.5)).transform(entry.transform).z
    space_groups = building.entities.grep(Sketchup::Group).select { |group| FIXTURE.space_group?(group) }
    assert_equal FIXTURE::SPACES_PER_ZONE, space_groups.length
    space_groups.each do |space_group|
      volume = space_group.entities.grep(Sketchup::Group).first
      world = building.transformation * space_group.transformation * volume.transformation
      face = volume.entities.grep(Sketchup::Face).first
      xs = face.vertices.map { |vertex| vertex.position.transform(world).x }
      ys = face.vertices.map { |vertex| vertex.position.transform(world).y }
      zs = face.vertices.map { |vertex| vertex.position.transform(world).z }
      assert_in_delta expected_z, zs.min, 0.01
      assert_operator xs.min, :>=, offset[0]
      assert_operator ys.min, :>=, offset[1]
    end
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
    assert_equal [], PhComposerVersionsCheck.shared_group_definitions(model.definitions)
    Dir.mktmpdir do |dir|
      dest = File.join(dir, "small-v3.skp")
      writer = lambda do |path|
        File.write(path, "synthetic skp")
        true
      end
      saved = model.stub(:save, writer) { FIXTURE.save(dest) }
      assert_equal "small-v3.skp", saved.fetch("file")
      assert_operator saved.fetch("bytes"), :>, 0
    end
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
