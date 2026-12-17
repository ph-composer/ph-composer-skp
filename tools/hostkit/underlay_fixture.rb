# frozen_string_literal: true

require_relative "versions_check"
require_relative "../examples/authoring/client"

# A few Zones and Spaces beside a large drawing: loose Edges in locked Groups at the Model root, as an imported
# CAD plan leaves them (#789). `measure` times a committed edit, Make Zone and a Spaces read, and runs on a build
# with or without Records::RecordFree, so the same calls compare two builds. `plant` puts a record into the
# drawing one way at a time and `compare` says whether every record read still agrees with the plain walk. Start
# in a new, empty, unsaved Model with the panel closed; see tools/hostkit/INTERACTION_PERFORMANCE.md, "Underlays".
#
#   uv run tools/hostkit/host_bridge.py eval \
#     "require \"$PWD/tools/hostkit/underlay_fixture.rb\"; PhComposerUnderlayFixture.build(100_000)"
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerUnderlayFixture.measure(5)'
module PhComposerUnderlayFixture
  ZONES = 4
  DRAWINGS = 4
  DRAWING = "Underlay drawing"
  EDIT_GROUP = "Underlay edit target"
  HOLDER = "Underlay holder"
  MM = 1 / 25.4
  ROOM = 3000 * MM
  PLANTED_ID = "zon_789789789789"
  ZONE_DICTIONARY = "ph_composer.zone"
  STAMP_DICTIONARY = "ph_composer.zone_stamp"

  # Takes the revision from discovery, so a timed request costs the operation and nothing else.
  class Client < AuthoringExample::Client
    def revision
      PhComposer::API.discover.fetch("sessions").find { |row| row.fetch("active") }.fetch("revision")
    end
  end

  module_function

  # Zones and Spaces through the shipping operations, then `edges` loose Edges shared out among locked Groups.
  # Zero edges gives the same Model without the drawing.
  def build(edges = 100_000)
    model = Sketchup.active_model
    unless model && model.path.empty? && model.entities.to_a.empty? && Array(model.active_path).empty?
      raise "Build the underlay fixture in a new, empty, unsaved Model."
    end
    raise "Close the PH-Composer panel before building the fixture." if PhComposer::Panel.open?

    client = Client.new
    boxes = operation("Underlay boxes") { Array.new(ZONES) { |index| box(model.entities, index, 0) } }
    boxes.each_with_index { |group, index| add_zone_and_space(client, group, index) }
    operation("Underlay drawing") do
      DRAWINGS.times { |index| drawing(model.entities, index, edges / DRAWINGS) } if edges.positive?
      target = model.entities.add_group
      target.name = EDIT_GROUP
      add_line(target.entities, [0, -20_000 * MM, 0], [1000 * MM, -20_000 * MM, 0])
    end
    readback
  end

  def readback
    client = Client.new
    { "build" => PhComposer::BuildIdentity.recorded,
      "zones" => value(client, "ph_composer.zones.all").fetch("zones").length,
      "spaces" => value(client, "ph_composer.spaces.all").fetch("spaces").length,
      "drawing_edges" => drawing_edges, "locked" => drawings.all?(&:locked?) }
  end

  # Medians over `runs`. The edit is a Line drawn in a Group of its own; what its commit leaves to timers (the
  # container watch and the sessions' deferred work) runs inside the timing. Each Make Zone takes a new box.
  def measure(runs = 5)
    model = Sketchup.active_model
    session = PhComposer::Sessions.for(model)
    client = Client.new
    boxes = operation("Underlay candidates") { Array.new(runs) { box(model.entities, next_column, 2) } }
    settle(session)
    { "build" => PhComposer::BuildIdentity.recorded,
      "drawing_edges" => drawing_edges,
      "committed_edit" => times(runs) { |index| edit(model, session, index) },
      "make_zone" => times(runs) { |index| make(client, boxes.fetch(index), "Timed #{boxes[index].persistent_id}") },
      "spaces_read" => times(runs) { value(client, "ph_composer.spaces.all") } }
  end

  # What the drawing costs a build with Records::RecordFree: the one reading after an Undo, the call that answers
  # from it, and `Entities#length`, which every answer checks.
  def test_cost(runs = 5)
    free = PhComposer::Records::RecordFree.for(Sketchup.active_model)
    { "first_reading" => times(runs) { free.clear.then { drawings.each { |group| free.skip?(group) } } },
      "kept_reading" => times(runs) { drawings.each { |group| free.skip?(group) } },
      "length" => times(runs) { drawings.each { |group| group.entities.length } },
      "passed_by" => drawings.map { |group| free.skip?(group) } }
  end

  # Puts one record inside the first drawing, in one operation and through no PH-Composer store, so only the
  # drawing's own state can show it. Read `compare` in a later bridge call, then again after `undo` and `redo`.
  def plant(way)
    group = drawings.first
    operation("Plant #{way}") do
      group.locked = false
      send("plant_#{way}", group.entities)
      group.locked = true
    end
    { "planted" => way, "drawing_length" => group.entities.length }
  end

  # Every record read over the whole file, as the build answers it and by the plain walk that enters every Group.
  def compare
    reads = record_reads
    return { "agree" => nil, "reads" => counts(reads) } unless defined?(PhComposer::Records::RecordFree)

    plain = without_record_free { record_reads }
    { "agree" => reads == plain, "planted" => without_record_free { planted }, "reads" => counts(reads),
      "plain" => counts(plain),
      "passed_by" => drawings.map { |group| PhComposer::Records::RecordFree.for(Sketchup.active_model).skip?(group) } }
  end

  # ------------------------------------------------------------------------------------------ the ways in

  # Every Group here is made empty and filled where it stands: `Entities#add_group` given entities outside the
  # active context does not put them in the new Group, so the record would land outside the drawing.

  # A Zone Group.
  def plant_zone(entities)
    zone_group(entities)
  end

  # A stamped Face in place of as many Edges as it adds entities, so the drawing's length stays as it was.
  def plant_face_at_the_same_length(entities)
    before = entities.length
    mark(face(entities), STAMP_DICTIONARY, stamp_record)
    entities.erase_entities(loose_edges(entities).first(entities.length - before))
  end

  # One Edge erased and a Zone Group added: the length stays as it was.
  def plant_grouped_edge(entities)
    entities.erase_entities(loose_edges(entities).first(1))
    zone_group(entities)
  end

  # The Group the drawing already held gets a Zone in place of its Edge and is exploded: one entity out and one in.
  def plant_explode(entities)
    holder = entities.grep(Sketchup::Group).find { |group| group.name == HOLDER }
    holder.entities.erase_entities(holder.entities.to_a)
    zone_group(holder.entities)
    holder.explode
  end

  # The component the drawing already held is given a definition that holds a Zone: nothing is added to the drawing.
  def plant_swapped_component(entities)
    holding = Sketchup.active_model.definitions.add("Underlay holding")
    zone_group(holding.entities)
    entities.grep(Sketchup::ComponentInstance).first.definition = holding
  end

  def zone_group(entities)
    group = entities.add_group
    face(group.entities)
    mark(group, ZONE_DICTIONARY, zone_record)
  end

  def mark(entity, dictionary, record)
    entity.set_attribute(dictionary, "record", JSON.generate(record))
    entity
  end

  def zone_record
    occurrence = PhComposer::Zones::Occurrences.zones(Sketchup.active_model).first
    occurrence.record.merge("id" => PLANTED_ID, "name" => "Planted")
  end

  def stamp_record
    PhComposer::Zones::Schema.stamp(zone_record)
  end

  # ------------------------------------------------------------------------------------------------ reads

  def record_reads
    scope = PhComposer::Scope.file(Sketchup.active_model)
    { "zones" => PhComposer::Zones::Occurrences.zones(scope).map(&:path),
      "zone_rows" => PhComposer::Zones::Options::Inventory.rows(scope).map { |row| row.fetch(:path) },
      "spaces" => PhComposer::Spaces::Occurrences.scan(scope).spaces.map(&:path),
      "faces" => PhComposer::Zones::Faces::ReferenceTargets.entries(scope).map(&:key) }
  end

  # Records naming the planted Zone, by the plain walk: 1 after `plant`, 0 after Undo and 1 again after Redo.
  def planted
    scope = PhComposer::Scope.file(Sketchup.active_model)
    rows = PhComposer::Zones::Options::Inventory.rows(scope).map { |row| row.fetch(:record) }
    rows.count { |record| [record["id"], record["zone_id"]].include?(PLANTED_ID) }
  end

  # Undo and Redo through Ruby, which SketchUp applies in the background; the Edit menu's actions do nothing there.
  # Read `compare` in a later call.
  def undo
    Sketchup.undo
    { "undone" => true }
  end

  def redo
    Sketchup.redo
    { "redone" => true }
  end

  def counts(reads)
    reads.transform_values(&:length)
  end

  def without_record_free
    PhComposer::Records::RecordFree.registry = nil
    yield
  ensure
    PhComposer::Records::RecordFree.registry = PhComposer::Sessions
  end

  def value(client, name)
    outcome = client.query(name)
    raise "#{name} failed: #{outcome['code']}" unless outcome["status"] == "completed"

    outcome.fetch("value")
  end

  # ------------------------------------------------------------------------------------------ the timed work

  def times(runs)
    PhComposerVersionsCheck.summary(Array.new(runs) do |index|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield index
      (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000.0
    end)
  end

  def edit(model, session, index)
    target = model.entities.grep(Sketchup::Group).find { |group| group.name == EDIT_GROUP }
    y = (-20_000 - (100 * (index + 1))) * MM
    operation("Underlay edit") { add_line(target.entities, [0, y, 0], [1000 * MM, y, 0]) }
    settle(session)
  end

  def settle(session)
    PhComposer::ContainerWatch.for(session).discover
    session.settle
  end

  def make(client, group, name)
    params = { "parent_path" => [], "entity_ids" => [group.persistent_id], "name" => name }
    checked(client.invoke("ph_composer.zones.make", params))
  end

  # ---------------------------------------------------------------------------------------------- geometry

  def add_zone_and_space(client, group, index)
    reference = make(client, group, "Underlay zone #{index + 1}").fetch("zone_id")
    outline = operation("Underlay Space outline") do
      corners = [[500, 500], [2500, 500], [2500, 2500], [500, 2500]]
      add_face(Sketchup.active_model.entities, corners.map { |x, y| [(x * MM) + (index * ROOM), y * MM, 500 * MM] })
    end
    zone = value(client, "ph_composer.zones.all").fetch("zones").map { |row| row.fetch("reference") }
                                                 .find { |row| row.fetch("zone_id") == reference }
    checked(client.invoke("ph_composer.spaces.create", "zone" => zone, "faces" => [[outline.persistent_id]],
                                                       "name" => "Underlay Space #{index + 1}"))
  end

  def checked(outcome)
    raise "#{outcome['code']}: #{outcome['message']}" unless outcome["effect"] == "committed"

    outcome.fetch("value")
  end

  # Never leaves an operation open: a failure aborts it before it is raised.
  def operation(name)
    model = Sketchup.active_model
    raise "SketchUp refused #{name}." unless model.start_operation(name, true)

    begin
      result = yield
    rescue StandardError
      model.abort_operation
      raise
    end
    raise "SketchUp did not commit #{name}." unless model.commit_operation

    result
  end

  # A closed 3 m box of six Faces, its corner at column and row.
  def box(entities, column, row)
    group = entities.add_group
    x, y = [column * ROOM, row * 2 * ROOM]
    low, high = [0, ROOM].map do |z|
      [[x, y, z], [x + ROOM, y, z], [x + ROOM, y + ROOM, z], [x, y + ROOM, z]]
    end
    add_face(group.entities, low.reverse)
    add_face(group.entities, high)
    4.times { |side| add_face(group.entities, [low[side], low[side - 3], high[side - 3], high[side]]) }
    group
  end

  # Candidate boxes stand in a row of their own, each in a column no earlier call used.
  def next_column
    @next_column = (@next_column || -1) + 1
    @next_column * 2
  end

  # Short parallel lines that never meet, 250 to a row, beside the building.
  def drawing(entities, index, count)
    group = entities.add_group
    group.name = "#{DRAWING} #{index + 1}"
    lines = Array.new(count) do |line|
      x = (-100_000 - (100 * (line % 250))) * MM
      y = ((index * 100_000) + (200 * (line / 250))) * MM
      [[x, y, 0], [x, y + (100 * MM), 0]]
    end
    add_lines(group.entities, lines)
    add_containers(group.entities) if index.zero?
    group.locked = true
  end

  # A plain Group and a placed component in the first drawing, as a CAD file's blocks are, for `plant` to change.
  def add_containers(entities)
    holder = entities.add_group
    holder.name = HOLDER
    add_line(holder.entities, [0, -30_000 * MM, 0], [100 * MM, -30_000 * MM, 0])
    plain = Sketchup.active_model.definitions.add("Underlay plain")
    add_line(plain.entities, [0, 0, 0], [100 * MM, 0, 0])
    entities.add_instance(plain, Geom::Transformation.new)
  end

  # The bulk builder takes 100,000 lines without testing each against the rest.
  def add_lines(entities, lines)
    return lines.each { |from, to| add_line(entities, from, to) } unless entities.respond_to?(:build)

    entities.build do |builder|
      lines.each { |from, to| builder.add_edge(Geom::Point3d.new(*from), Geom::Point3d.new(*to)) }
    end
  end

  def drawing_edges
    drawings.sum { |group| group.entities.grep(Sketchup::Edge).length }
  end

  def drawings
    Sketchup.active_model.entities.grep(Sketchup::Group).select { |group| group.name.start_with?(DRAWING) }
  end

  def face(entities)
    side = 100 * MM
    add_face(entities, [[0, 0, 0], [side, 0, 0], [side, side, 0], [0, side, 0]])
  end

  def add_face(entities, points)
    entities.add_face(points.map { |point| Geom::Point3d.new(*point) })
  end

  def add_line(entities, from, to)
    entities.add_line(Geom::Point3d.new(*from), Geom::Point3d.new(*to))
  end

  def loose_edges(entities)
    entities.grep(Sketchup::Edge).select { |edge| edge.faces.empty? }
  end
end
