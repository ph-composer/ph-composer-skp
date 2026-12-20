# frozen_string_literal: true

require "digest"
require_relative "versions_check"
require_relative "../examples/authoring/client"

# Times one open building-versions measurement file: its identity, each table read, the export walk and
# preflight, the viewport, Solve on the visible set, and the panel refresh after an edit. `identity` refuses
# a file whose Group definitions are shared, so call it first. Every call answers JSON-ready values; only
# `solve` and the panel trial write to the Model, so run them last and close the file without saving.
# See tools/hostkit/INTERACTION_PERFORMANCE.md, "Building versions".
#
#   uv run tools/hostkit/host_bridge.py eval \
#     "require \"$PWD/tools/hostkit/versions_measure.rb\"; PhComposerVersionsMeasure.identity"
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsMeasure.read("windows", 3)'
module PhComposerVersionsMeasure
  # The tables a user opens, each by its whole-Model read, with the list in its value that holds the rows.
  READS = {
    "zones" => %w[ph_composer.zones.all zones], "faces" => %w[ph_composer.zones.faces.all faces],
    "spaces" => %w[ph_composer.spaces.all spaces], "windows" => %w[ph_composer.windows.units.all units],
    "thermal_bridges" => %w[ph_composer.thermal_bridges.schedule.all runs],
    "shading" => %w[ph_composer.shading.list marked], "piping" => %w[ph_composer.piping.schedule.all runs],
    "ducting" => %w[ph_composer.ducting.schedule.all runs]
  }.freeze
  BUILDING = "Building Version"
  EDIT_GROUP = "Interaction edit target"

  module_function

  # The file and host being measured, and the check that no Group definition is shared.
  def identity
    model = Sketchup.active_model
    path = model.path
    raise "Open a saved measurement file first." if path.empty?

    shared = PhComposerVersionsCheck.shared_group_definitions(model.definitions)
    raise "Group definitions are shared, so this file understates a full copy: #{shared.first(5)}" if shared.any?

    {
      "file" => File.basename(path), "bytes" => File.size(path), "sha256" => Digest::SHA256.file(path).hexdigest,
      "sketchup" => Sketchup.version, "extension" => PhComposer::VERSION,
      "build" => PhComposer::BuildIdentity.recorded,
      "versions" => buildings.map do |group|
        { "name" => group.name, "hidden" => group.hidden?, "locked" => group.locked? }
      end,
      "definitions" => { "groups" => model.definitions.count(&:group?),
                         "components" => model.definitions.count { |definition| !definition.group? } },
      "faces" => face_count(model),
      "resident_kb" => resident_kb
    }
  end

  # Faces placed in the Model: each definition's Faces once per placement, and the root's.
  def face_count(model)
    placed = model.definitions.sum do |definition|
      definition.entities.grep(Sketchup::Face).length * definition.instances.length
    end
    placed + model.entities.grep(Sketchup::Face).length
  end

  def resident_kb
    `ps -o rss= -p #{Process.pid}`.to_i
  end

  # One table's whole-Model read, `runs` times, with the row count it answered. One table per bridge call,
  # so a large file's slowest read cannot take the others past the call's timeout.
  def read(label, runs = 3)
    name, key = READS.fetch(label)
    client = AuthoringExample::Client.new
    outcome = nil
    times = Array.new(runs) { timed { outcome = client.query(name) } }
    raise "#{name} failed: #{outcome['code']}" unless outcome["status"] == "completed"

    PhComposerVersionsCheck.summary(times).merge("rows" => outcome.fetch("value").fetch(key).length)
  end

  # The export walk: the extraction every contributor reads, without the translation, `runs` times. A walk
  # export refuses answers its refusal code, and its time is the time to that refusal.
  def export_walk(runs = 3)
    model = Sketchup.active_model
    document = nil
    refused = nil
    walk = Array.new(runs) do |index|
      timed do
        document = PhComposer::Export::Collection.build(model, :run_id => "versions-measure-#{index}").document
      rescue PhComposer::Export::Blocked => error
        refused = error.respond_to?(:code) ? error.code : error.message
      end
    end
    sections = document ? document.fetch("sections").transform_values { |section| section.fetch("records").length } : {}
    PhComposerVersionsCheck.summary(walk).merge("completed" => refused.nil?, "refused" => refused,
                                                "records" => sections)
  end

  # Every export contributor's preflight, `runs` times, with its findings counted by code.
  def preflight(runs = 3)
    session = PhComposer::Sessions.for(Sketchup.active_model)
    findings = nil
    times = Array.new(runs) { timed { findings = PhComposer::Export.preflight_findings(session) } }
    PhComposerVersionsCheck.summary(times).merge(
      "findings" => findings.length, "blocking" => findings.count { |row| row.fetch("blocks_export") },
      "codes" => findings.map { |row| row["code"] }.tally.sort.to_h
    )
  end

  # Solve on the visible set alone: the Zones under the visible Building Group, or every Zone in a file
  # with none. Before each run, outside the timing, the set's pairs are retired by classifying their Faces
  # To outdoors, so each apply pairs them again rather than finding nothing to change. Preview and apply
  # are timed apart. It writes the pairs, so measure it after everything else.
  def solve(runs = 3)
    client = AuthoringExample::Client.new
    zones = visible_zones(client)
    preview_ms = []
    apply_ms = []
    effects = []
    runs.times do
      retired = retire_pairs(client, zones)
      params = { "zones" => zones }
      preview = nil
      preview_ms << timed { preview = client.preview("ph_composer.zones.solve_adjacency", params) }
      outcome = nil
      apply_ms << timed do
        outcome = client.invoke("ph_composer.zones.solve_adjacency", params, preview.fetch("proposal_digest"))
      end
      raise "solve_adjacency failed: #{outcome['code']}" unless %w[committed none].include?(outcome["effect"])

      effects << { "retired_faces" => retired, "effect" => outcome["effect"] }
    end
    { "zones" => zones.length, "runs" => effects, "preview" => PhComposerVersionsCheck.summary(preview_ms),
      "apply" => PhComposerVersionsCheck.summary(apply_ms) }
  end

  # Classifies the set's current Surface Faces To outdoors, a gesture's worth at a time; answers how many.
  def retire_pairs(client, zones)
    paths = zones.map { |zone| zone.fetch("zone_path") }
    faces = client.query("ph_composer.zones.faces.all").dig("value", "faces").select do |row|
      paths.include?(row.dig("reference", "zone_path")) && row.dig("values", "boundary_condition") == "Surface"
    end
    # A gesture's ceiling counts the counterparts it retires, so half a gesture of Faces at a time.
    limit = [PhComposer::Zones::Faces.gesture_face_limit / 2, 1].max
    faces.each_slice(limit) do |slice|
      params = { "faces" => slice.map { |row| row.fetch("reference") },
                 "intent" => { "boundary_condition" => { "mode" => "set", "value" => "Outdoors" } },
                 "expected_values" => {} }
      outcome = client.invoke("ph_composer.zones.faces.classify", params)
      raise "classify failed: #{outcome['code']}: #{outcome['message']}" unless outcome["effect"] == "committed"
    end
    faces.length
  end

  def visible_zones(client)
    rows = client.query("ph_composer.zones.all").dig("value", "zones")
    visible = buildings.reject(&:hidden?).map(&:persistent_id)
    rows = rows.select { |row| visible.include?(row.dig("reference", "zone_path").first) } unless buildings.empty?
    rows.map { |row| row.fetch("reference") }
  end

  # Redraw time of the viewport: the camera moved round the visible building `frames` times, each a forced
  # redraw. Runs once with hidden versions unlocked and once with them locked, each inside an aborted
  # operation so the saved lock state is restored at the end, outside the timing.
  def orbit(frames = 36)
    visible = buildings.reject(&:hidden?).first&.bounds || Sketchup.active_model.bounds
    { "hidden" => with_hidden_lock_state(false) { orbit_frames(frames, visible) },
      "hidden_and_locked" => with_hidden_lock_state(true) { orbit_frames(frames, visible) },
      "all_versions_framed" => orbit_frames(frames, Sketchup.active_model.bounds), "selection" => selection_frames }
  end

  def orbit_frames(frames, bounds)
    view = Sketchup.active_model.active_view
    centre = bounds.center
    radius = bounds.diagonal
    saved = view.camera
    times = Array.new(frames) do |index|
      angle = 2 * Math::PI * index / frames
      eye = Geom::Point3d.new(centre.x + (radius * Math.cos(angle)), centre.y + (radius * Math.sin(angle)),
                              centre.z + (radius * 0.6))
      timed do
        view.camera = Sketchup::Camera.new(eye, centre, Z_AXIS)
        view.refresh
      end
    end
    view.camera = saved
    PhComposerVersionsCheck.summary(times)
  end

  # Selecting and clearing the first visible Zone Group, each with a forced redraw.
  def selection_frames(times = 10)
    model = Sketchup.active_model
    zone = first_visible_zone(model.entities)
    return { "skipped" => "no Zone" } unless zone

    elapsed = Array.new(times) do |index|
      timed do
        index.even? ? model.selection.add(zone) : model.selection.clear
        model.active_view.refresh
      end
    end
    model.selection.clear
    PhComposerVersionsCheck.summary(elapsed)
  end

  def first_visible_zone(entities)
    entities.grep(Sketchup::Group).each do |group|
      next if group.hidden?
      return group if group.name.start_with?("bv_zone_")

      found = first_visible_zone(group.entities)
      return found if found
    end
    nil
  end

  # Sets hidden versions' lock state to `locked` inside an operation that is aborted afterwards, so the saved
  # lock state is restored with no Undo step left behind. When there are no hidden versions, `locked: false`
  # runs directly and `locked: true` reports skipped.
  def with_hidden_lock_state(locked)
    hidden = buildings.select(&:hidden?)
    if hidden.empty?
      return locked ? { "skipped" => "no hidden version" } : yield
    end

    model = Sketchup.active_model
    model.start_operation("Versions measure lock", true)
    begin
      hidden.each { |group| group.locked = locked }
      yield
    ensure
      model.abort_operation
    end
  end

  # Opens the panel with the interaction probe attached. Load interaction_probe.rb first, with the panel closed.
  def panel_open
    PhComposerInteractionProbe.install
    PhComposer::Panel.show
    { "session" => PhComposer::Sessions.current.id }
  end

  # Starts a capture and moves the edit target 1 mm in its own operation, as a native Move would, outside the
  # building. Stop it with panel_stop in a later call, once the session has settled.
  def panel_start
    model = Sketchup.active_model
    target = model.entities.grep(Sketchup::Group).find { |group| group.name == EDIT_GROUP }
    raise "The edit target is absent." unless target

    started = PhComposerInteractionProbe.start
    begin
      raise "Reopen the panel: its page is not attached." if started[:web_needs_reopen]

      @edit_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
      model.start_operation("Versions measure edit", true)
      target.transform!(Geom::Transformation.translation([0, 0, 1.mm]))
      raise "The edit did not commit." unless model.commit_operation
    rescue StandardError
      PhComposerInteractionProbe.stop
      raise
    end
    { "capture" => started[:capture] }
  end

  # The capture's edit-to-last-frame time: from the start of the edit's operation to the last panel frame in
  # the capture, with the Ruby and page work inside it and the whole-inventory handlers it ran. It starts at
  # a Ruby edit, not a pointer-up. No frame, or a snapshot still incomplete at stop, is not an observation.
  def panel_stop
    result = PhComposerInteractionProbe.stop
    events = result.fetch(:events)
    after = events.select { |event| event[:at_ms] >= @edit_ms }
    frames = after.select { |event| event[:name] == "web.frame" }
    sum = ->(name) { after.select { |event| event[:name] == name }.sum { |event| event[:ms] }.round(1) }
    # A frame's at_ms is when its report reached Ruby, after the frame; ms is the page time before it.
    last_frame = frames.map { |event| event[:at_ms] }.max
    {
      "edit_to_last_frame_ms" => last_frame && (last_frame - @edit_ms).round(1),
      "frames" => frames.length, "ruby_turns_ms" => sum.call("panel.snapshot.turn"),
      "snapshot_ms" => sum.call("panel.snapshot"), "web_receive_ms" => sum.call("web.receive"),
      "inventory_handlers" => after.count { |event| event[:name] == "query.handler" && event[:inventory] },
      "incomplete_snapshots" => after.count { |event| event[:name] == "snapshot.incomplete" },
      "dropped" => result.fetch(:dropped)
    }
  end

  def buildings
    Sketchup.active_model.entities.grep(Sketchup::Group).select { |group| group.name.start_with?(BUILDING) }
  end

  def timed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000.0
  end
end
