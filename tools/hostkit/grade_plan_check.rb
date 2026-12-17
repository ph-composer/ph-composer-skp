# frozen_string_literal: true

# Host checks for the grade plan read (`ph_composer.zones.grade.plan`), on the building-versions files
# (versions_fixture.rb). Development setup: the terrain is drawn by Ruby at the Model root in one operation, and
# every PH-Composer read goes through the public API. Only `time_split` writes, through the public split.
#
#   uv run tools/hostkit/host_bridge.py eval "require \"$PWD/tools/hostkit/grade_plan_check.rb\""
#   # On the small file (3 Zones): a sloped terrain Face with a hole exactly round the building, which the host
#   # triangulates (the offline stub cannot). Every exterior wall is cut at the plane's height.
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerGradePlanCheck.holed_plane'
#   # On the large file (200 Zones): a 5,000-triangle terrain, then three timed plans of each grade kind.
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerGradePlanCheck.terrain'
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerGradePlanCheck.time'
#   # Then the split itself at a height, timed (host row GS04). It writes: close without saving.
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerGradePlanCheck.time_split'
#
# Close the file without saving afterwards; the terrain is not part of the fixture.
module PhComposerGradePlanCheck
  API = PhComposer::API
  # The building-versions buildings: Zones 12 m by 6 m, ten to a row along red, rows 12 m apart along green.
  ROW_LENGTH_M = 120.0
  ROW_PITCH_M = 12.0
  ZONE_DEPTH_M = 6.0
  # The plane the holed terrain lies in: z = A + B * x, in metres.
  PLANE_A_M = 0.8
  PLANE_B = 0.01

  module_function

  # Draws one Face at the root sloping along red, with a hole exactly round the small file's building, and reads
  # the plan of it. A wall whose Window reaches below the plane is left whole (`grade.component_below`); every
  # other exterior wall is cut, its area below the line as the plane gives it.
  def holed_plane
    zones = query("ph_composer.zones.list").fetch("zones")
    rows = (zones.length.to_f / 10).ceil
    footprint = [0.0, 0.0, [zones.length, 10].min * 12.0, ((rows - 1) * ROW_PITCH_M) + ZONE_DEPTH_M]
    path = draw("Grade check: holed plane") do |entities|
      outer = entities.add_face(rectangle(footprint, 10.0))
      hole = entities.add_face(rectangle(footprint, 0.0))
      hole.erase!
      outer
    end
    value = query("ph_composer.zones.grade.plan", "grade" => { "surface" => [path] }, "limit" => 500)
    walls = value.fetch("walls").map do |row|
      expected = row.fetch("result") == "cut" ? expected_below_m2(row.fetch("reference")) : nil
      { "entity_id" => row.dig("reference", "entity_id"), "result" => row.fetch("result"),
        "reason" => row.dig("reason", "code"), "below_area_m2" => row.fetch("below_area_m2")&.round(4),
        "expected_below_area_m2" => expected&.round(4) }
    end
    cut = walls.select { |wall| wall["result"] == "cut" }
    others = walls - cut
    { "surface_path" => path, "summary" => value.fetch("summary"), "walls" => walls,
      "cut_walls_match_the_plane" => !cut.empty? && cut.all? do |wall|
        (wall["below_area_m2"] - wall["expected_below_area_m2"]).abs < 0.01
      end,
      "only_windows_left_whole" => others.all? { |wall| wall["reason"] == "grade.component_below" } }
  end

  # Draws a terrain of `squares` by `squares` squares, two triangles each, over the large file's building and
  # 5 m beyond it, rising 2 m along red with a gentle wave along green. Returns its root path.
  def terrain(squares: 50)
    low = [-5.0, -5.0]
    size = [ROW_LENGTH_M + 10.0, (19 * ROW_PITCH_M) + ZONE_DEPTH_M + 10.0]
    corner = lambda do |i, j|
      x = low[0] + (size[0] * i / squares)
      y = low[1] + (size[1] * j / squares)
      Geom::Point3d.new(x.m, y.m, (0.5 + (2.0 * (x - low[0]) / size[0]) + (0.1 * Math.sin(y / 7.0))).m)
    end
    draw("Grade check: terrain") do |entities|
      squares.times do |i|
        squares.times do |j|
          entities.add_face(corner.call(i, j), corner.call(i + 1, j), corner.call(i + 1, j + 1))
          entities.add_face(corner.call(i, j), corner.call(i + 1, j + 1), corner.call(i, j + 1))
        end
      end
    end
  end

  # Three plans of a height and three of the terrain at `path`, each timed, with the wall counts and reasons.
  def time(path = nil, runs: 3)
    terrain = Sketchup.active_model.entities.to_a.find { |entity| entity.name == "Grade check: terrain" }
    path ||= [terrain.persistent_id]
    [["height", { "height_m" => 1.0 }], ["surface", { "surface" => [path] }]].to_h do |label, grade|
      results = Array.new(runs) do
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        value = query("ph_composer.zones.grade.plan", "grade" => grade, "limit" => 500)
        [Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, value]
      end
      value = results.last.last
      [label, { "seconds" => results.map { |seconds, _value| seconds.round(3) }, "total" => value.fetch("total"),
                "summary" => value.fetch("summary").except("floors_below") }]
    end
  end

  # One split of every wall at `height_m`, timed from invoke to its answer, with what it did.
  def time_split(height_m = 1.0)
    model = Sketchup.active_model
    context = API.connect(:session_id => PhComposer::Sessions.for(model).id)
    revision = query("ph_composer.zones.all").fetch("revision")
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = API.invoke(:context => context, :name => "ph_composer.zones.grade.split",
                        :params => { "grade" => { "height_m" => height_m } },
                        :request => { "sequence" => 1, "expected_revision" => revision })
    seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    { "seconds" => seconds.round(3), "split" => result.values_at("status", "code", "effect"),
      "summary" => result.dig("value", "summary")&.except("floors_below"),
      "left_total" => result.dig("value", "left_total") }
  end

  # The area below the plane on one upright wall standing on z = 0: its length times the plane's height at its
  # middle, the plane being level across.
  def expected_below_m2(reference)
    occurrence = PhComposer::Zones::Occurrences.resolve_face(Sketchup.active_model, reference)
    points = PhComposer::FaceCapture.measure(occurrence.entity, occurrence.transform).loops_m.first
    foot = points.select { |point| point[2].abs < 1.0e-6 }
    xs = foot.map(&:first)
    length = Math.hypot(xs.max - xs.min, foot.map { |point| point[1] }.minmax.reduce(:-))
    length * (PLANE_A_M + (PLANE_B * (xs.min + xs.max) / 2.0))
  end

  def rectangle((x0, y0, x1, y1), margin_m)
    [[x0 - margin_m, y0 - margin_m], [x1 + margin_m, y0 - margin_m], [x1 + margin_m, y1 + margin_m],
     [x0 - margin_m, y1 + margin_m]].map { |x, y| Geom::Point3d.new(x.m, y.m, (PLANE_A_M + (PLANE_B * x)).m) }
  end

  # Draws into a new Group at the Model root in one operation and returns the Group's root path.
  def draw(name)
    model = Sketchup.active_model
    model.start_operation(name, true)
    group = model.entities.add_group
    group.name = name
    yield group.entities
    model.commit_operation
    [group.persistent_id]
  end

  def query(name, params = {})
    model = Sketchup.active_model
    context = API.connect(:session_id => PhComposer::Sessions.for(model).id)
    result = API.query(:context => context, :name => name, :params => params)
    raise "#{name}: #{result.inspect}" unless result.fetch("status") == "completed"

    result.fetch("value")
  end
end
