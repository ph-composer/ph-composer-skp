# frozen_string_literal: true

require "digest"
require "json"
require_relative "underlay_fixture"

# Times successive Make Zones beside CAD drawings, with the live Ruby objects and garbage collection of every call.
# `make_zone_timing.py` launches one process per run, opens a seed and calls `measure`; see
# tools/hostkit/INTERACTION_PERFORMANCE.md, "Make Zone beside large drawings". Nothing here changes a collector
# setting. Seeds are synthetic and saved under `_private/host/`.
module PhComposerMakeZoneTiming
  FIXTURE = PhComposerUnderlayFixture

  module_function

  # ------------------------------------------------------------------------------------------------ seeds

  # `zones` Zones with a Space each and the edit target, in a new Model that holds nothing else. Zero Zones leaves the
  # Model without a Building Version, so the first Make Zone creates one.
  def seed(path, zones)
    model = Sketchup.active_model
    raise "Start the seed in an empty unsaved Model or a file under _private/host/." unless disposable?(model)
    raise "Start the seed in a Model with no Zones." unless PhComposer::BuildingVersions.index(model).empty?

    FIXTURE.operation("Empty the template") { model.entities.clear! }
    add_zones(model, zones)
    FIXTURE.operation("Edit target") do
      target = model.entities.add_group
      target.name = FIXTURE::EDIT_GROUP
      FIXTURE.add_line(target.entities, [0, -20_000 * FIXTURE::MM, 0], [1000 * FIXTURE::MM, -20_000 * FIXTURE::MM, 0])
    end
    save(path)
  end

  # `seed` erases what the Model holds, so it takes only a Model nobody can be working in.
  def disposable?(model)
    model.path.empty? ? model.entities.to_a.empty? : model.path.include?("/_private/host/")
  end

  # Adds `count` drawings of `edges` loose Edges each to the open seed and saves it as `path`. A marked drawing goes
  # through the shipping action; without the mark it is only locked, as an import by hand leaves it.
  def draw(path, edges, count: 1, marked: true, hidden: false)
    model = Sketchup.active_model
    FIXTURE.operation("Drawings") { count.times { |index| FIXTURE.drawing(model.entities, index + 1, edges) } }
    FIXTURE.drawings.each { |group| mark(group) } if marked
    FIXTURE.operation("Hide drawings") { FIXTURE.drawings.each { |group| group.hidden = true } } if hidden
    save(path)
  end

  def mark(group)
    FIXTURE.operation("Unlock drawing") { group.locked = false }
    params = { "entity_path" => [group.persistent_id] }
    FIXTURE.checked(FIXTURE::Client.new.invoke("ph_composer.underlays.mark", params))
  end

  def add_zones(model, zones)
    client = FIXTURE::Client.new
    boxes = FIXTURE.operation("Seed boxes") { Array.new(zones) { |index| FIXTURE.box(model.entities, index, 0) } }
    boxes.each_with_index { |group, index| FIXTURE.add_zone_and_space(client, group, index) }
  end

  def save(path)
    raise "SketchUp did not save the seed." unless Sketchup.active_model.save(path)

    state
  end

  # ------------------------------------------------------------------------------------------------ state

  # The live Edges are counted before anything else is read: PH-Composer's Zone walk enumerates a drawing that carries
  # no mark, and would create the objects being counted.
  def state
    live = live_edges
    drawings = FIXTURE.drawings
    { "model" => File.basename(Sketchup.active_model.path), "live_edges" => live, "heap" => heap,
      "drawings" => drawings.length, "drawing_members" => drawings.sum { |group| members(group.entities) },
      "marked" => drawings.count { |group| PhComposer::Records::EntityStore.skips_walk?(group) },
      "zones" => zone_count }
  end

  # What a drawing holds, each placed block counted once whatever is inside it. An imported drawing's one placed
  # definition is looked through. Only a collection of one member is enumerated.
  def members(entities)
    only = entities.first if entities.length == 1
    only.respond_to?(:definition) ? members(only.definition.entities) : entities.length
  end

  def zone_count
    PhComposer::Zones::Occurrences.zones(Sketchup.active_model).length
  end

  def live_edges
    ObjectSpace.each_object(Sketchup::Edge).count
  end

  def heap
    stat = GC.stat
    { "live_slots" => stat[:heap_live_slots], "old_objects" => stat[:old_objects], "major" => stat[:major_gc_count],
      "minor" => stat[:minor_gc_count], "rss_mb" => `ps -o rss= -p #{Process.pid}`.to_i / 1024 }
  end

  # ------------------------------------------------------------------------------------------------ measure

  # `hold` puts live objects in the process before the timing: "walk" reads every member of each drawing once, as any
  # script that enumerates it does, and "objects:N" keeps N plain Ruby objects that touch no drawing. `settle` runs
  # the deferred work between the timed calls, outside them. `instrument` false reads the clock and nothing else.
  # `exports` extractions of the opened Model come first; `document` is the file the last one is written to.
  def measure(calls: 21, hold: nil, settle: false, instrument: true, edits: 0, exports: 0, document: nil)
    model = Sketchup.active_model
    session = PhComposer::Sessions.for(model)
    client = FIXTURE::Client.new
    before = state
    hold_objects(hold)
    extracted = Array.new(exports) { extraction(model, instrument) }
    File.write(document, extracted.last.fetch(:text)) if document && !extracted.empty?
    boxes = FIXTURE.operation("Candidates") { Array.new(calls) { |index| FIXTURE.box(model.entities, index * 2, 2) } }
    FIXTURE.settle(session)
    ready = state
    edited = Array.new(edits) { |index| sample(instrument) { FIXTURE.edit(model, session, index) } }
    made = boxes.each_with_index.map do |box, index|
      row = sample(instrument) { FIXTURE.make(client, box, "Timed #{index + 1}") }
      FIXTURE.settle(session) if settle
      row
    end
    { "build" => PhComposer::BuildIdentity.recorded, "sketchup" => Sketchup.version, "ruby" => RUBY_VERSION,
      "hold" => hold, "opened" => before, "ready" => ready, "exports" => extracted.map { |row| row.fetch(:row) },
      "documents" => extracted.map { |row| Digest::SHA256.hexdigest(row.fetch(:text)) }.uniq, "edits" => edited,
      "makes" => made, "after" => state }
  end

  # The native half of an export: what the translator is handed, collected under a fixed run id so two reads of the
  # same content give the same bytes.
  def extraction(model, instrument)
    read = nil
    row = sample(instrument) { read = PhComposer::Export::Collection.build(model, :run_id => "make-zone-timing") }
    { :row => row, :text => JSON.generate(read.document) }
  end

  def hold_objects(hold)
    return [] if hold.nil?
    return FIXTURE.drawings.flat_map { |group| walk(group.entities) } if hold == "walk"

    kind, count = hold.split(":")
    raise ArgumentError, "Unknown hold #{hold}." unless kind == "objects"

    @kept = Array.new(Integer(count)) { Object.new }
  end

  # The members are not kept here: the objects stay live without a reference from this script.
  def walk(entities)
    entities.each { |entity| walk(entity.definition.entities) if entity.respond_to?(:definition) }
    []
  end

  def sample(instrument)
    return { "ms" => clocked { yield } } unless instrument

    major, minor, time, allocated = counters
    elapsed = clocked { yield }
    after = counters
    { "ms" => elapsed, "gc_ms" => ((after[2] - time) / 1_000_000.0).round(4), "major" => after[0] - major,
      "minor" => after[1] - minor, "allocated" => after[3] - allocated }
  end

  def counters
    [GC.stat(:major_gc_count), GC.stat(:minor_gc_count), GC.total_time, GC.stat(:total_allocated_objects)]
  end

  def clocked
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000.0).round(4)
  end
end
