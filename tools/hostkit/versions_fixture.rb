# frozen_string_literal: true

require_relative "interaction_fixture"
require_relative "versions_check"
require_relative "../examples/authoring/ducting_assignment_walkthrough"
require_relative "../examples/authoring/piping_assignment_walkthrough"

# Disposable building-versions measurement files, built through the operations a user can invoke.
#
# One building per size, built at the Model root and saved as the root-level control, then wrapped in
# a storey Group and a Building Group, solved again and saved as the one-version file. Each further
# version is a Ruby copy of the Building Group made unique at every nested level, carrying the version's
# own records and hidden. The build is long at the large size, so it runs as a queue of steps that one
# bridge call after another advances within a time budget:
#
#   uv run tools/hostkit/host_bridge.py eval \
#     "require \"$PWD/tools/hostkit/versions_fixture.rb\"; PhComposerVersionsFixture.start(\"small\")"
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.advance(60)'   # until "done"
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.save("<abs>/small-root.skp")'
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.wrap'
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.save("<abs>/small-v1.skp")'
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.add_versions(2)'
#   uv run tools/hostkit/host_bridge.py wait-for session_settled --param session=<uuid> --deadline 600
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.repair_timings'
#   uv run tools/hostkit/host_bridge.py eval 'PhComposerVersionsFixture.save("<abs>/small-v2.skp")'
#
# Geometry and the outlines, lines and copies are labelled development setup; every product record is
# written by a shipping operation, except the version records on the Building Group, which today's build
# keeps on the Model and the fixture copies onto the Group through the record store.
module PhComposerVersionsFixture
  Client = AuthoringExample::Client
  # Zones, and the Ventilators, Ducting groups and Piping groups each size adds.
  SIZES = { "small" => [3, 0], "medium" => [30, 10], "large" => [200, 60] }.freeze
  WINDOWS_PER_ZONE = 12
  SPACES_PER_ZONE = 6
  # A Zone is a 12 m by 6 m by 3 m box, ten to a row, flush along the row so neighbours pair.
  ZONE_WIDTH_M = 12.0
  ZONE_DEPTH_M = 6.0
  ZONE_HEIGHT_M = 3.0
  ROW_LENGTH = 10
  ROW_PITCH_M = 12.0
  PREFIX = "bv_zone_"
  STOREY = "Storey 1"
  BUILDING = "Building Version"
  EDIT_GROUP = PhComposerInteractionFixture::EDIT_GROUP
  # Record kinds a version owns, by dictionary name: Building Segments and their settings, Levels,
  # Attached zones, Dwellings and equipment. Types, Programs, Schedules and site stay on the Model.
  VERSION_KINDS = /\Aph_composer\.records\.(ph_composer\.zones\.(building_segment|level|option_settings)|
                    ph_composer\.face_assignment\.attached_zone|ph_composer\.programs\.dwelling|
                    ph_composer\.mechanical\.)/x.freeze
  REPAIRS = { "zones" => "PhComposer::Zones::CopyWatch::State", "spaces" => "PhComposer::Spaces::CopyWatch::State",
              "windows" => "PhComposer::Windows::Units::HostWatch::State" }.freeze

  module_function

  # Queues the build of one size in an empty Model, such as a fresh copy of a blank template with its scale
  # figure erased, with the panel closed.
  def start(size)
    zones, equipment = SIZES.fetch(size) { raise ArgumentError, "Use one of #{SIZES.keys.join(', ')}." }
    model = Sketchup.active_model
    unless model && model.entities.to_a.empty? && Array(model.active_path).empty?
      raise "Build the versions fixture in an empty Model."
    end
    raise "Close the PH-Composer panel before building the fixture." if PhComposer::Panel.open?

    @size = size
    @zone_count = zones
    @equipment = equipment
    @steps = [[:geometry]]
    @steps << [:make_zones] << [:classify] << [:solve] << [:window_type]
    zones.times { |index| @steps << [:windows, index] }
    zones.times { |index| @steps << [:spaces, index] }
    @steps << [:equipment] if equipment.positive?
    equipment.times { |index| @steps << [:ducting, index] << [:piping, index] }
    @timings = Hash.new(0.0)
    { "size" => size, "steps" => @steps.length }
  end

  # Runs queued steps until the queue is empty or `budget_s` has passed, so no bridge call outlives its
  # timeout. Each step is whole: a step begun is finished.
  def advance(budget_s = 60)
    raise "Start a build first." unless @steps

    started = clock
    until @steps.empty? || clock - started > budget_s
      step, *args = @steps.first
      began = clock
      send(step, *args)
      @timings[step.to_s] += clock - began
      @steps.shift
    end
    return { "done" => false, "remaining" => @steps.length } unless @steps.empty?

    { "done" => true, "build_s" => @timings.transform_values { |seconds| seconds.round(1) }, "counts" => counts }
  end

  def geometry
    model = Sketchup.active_model
    model.start_operation("Versions fixture geometry", true)
    @zone_count.times do |index|
      AuthoringExample.box(model.entities, "#{PREFIX}#{index}", origin(index), ZONE_WIDTH_M.m, ZONE_DEPTH_M.m,
                           ZONE_HEIGHT_M.m)
    end
    AuthoringExample.box(model.entities, EDIT_GROUP, [-6.m, -6.m, 0], 3.m, 3.m)
    raise "The fixture geometry did not commit." unless model.commit_operation
  end

  def origin(index)
    [(index % ROW_LENGTH) * ZONE_WIDTH_M.m, (index / ROW_LENGTH) * ROW_PITCH_M.m, 0]
  end

  def make_zones
    client = Client.new
    zone_groups.each do |group|
      target = { "parent_path" => [], "entity_ids" => [group.persistent_id], "name" => group.name }
      preview = client.preview("ph_composer.zones.make", target)
      committed!(client.invoke("ph_composer.zones.make", target, preview.fetch("proposal_digest")), "zones.make")
    end
  end

  def classify
    client = Client.new
    zone_refs(client).each_value do |zone|
      # Make Zone may already have classified every Face, which answers "nothing to change".
      committed!(client.invoke("ph_composer.zones.faces.auto_classify", "zone" => zone), "auto_classify",
                 :unchanged => true)
    end
  end

  def solve
    client = Client.new
    params = { "zones" => zone_refs(client).values }
    preview = client.preview("ph_composer.zones.solve_adjacency", params)
    committed!(client.invoke("ph_composer.zones.solve_adjacency", params, preview.fetch("proposal_digest")),
               "solve_adjacency")
  end

  # One complete single-element Window Type, 1.0 m by 1.5 m, through the shipping Windows operations, as
  # WindowAuthoringWalkthrough builds its two-element one.
  def window_type
    walk = WindowAuthoringWalkthrough
    client = PhComposerInteractionFixture.window_client
    glazing = walk.create(client, "glazings", "name" => "BV glass", "ug_w_m2k" => 0.6, "g_value" => 0.5)
    frame = walk.create(client, "frames", "name" => "BV frame", "width_m" => 0.08,
                                          "uf_w_m2k" => 1.0, "psi_g_w_mk" => 0.03, "operation" => "fixed")
    install = walk.create(client, "psi_install_types", "name" => "BV junction", "psi_w_mk" => 0.04)
    @type_id = walk.create(client, "types", "name" => "BV window")
    type = walk.read_type(client, @type_id)
    elements = type.dig("values", "elements").map do |element|
      element.merge("glazing_id" => glazing, "frames" => walk::SIDES.to_h { |side| [side, frame] },
                    "operation" => { "type" => "fixed", "directions" => [] })
    end
    walk.invoke_checked(client, "types.update", "id" => @type_id, "values" => { "elements" => elements },
                                                "expected_values" => type.fetch("values"))
    type = walk.read_type(client, @type_id)
    installs = type.dig("values", "elements").map do |element|
      { "element_id" => element.fetch("id"), "sides" => walk::SIDES.to_h { |side| [side, install] } }
    end
    settings = walk.query(client, "settings.get", {}).fetch("value")
    walk.invoke_checked(client, "types.installs.save",
                        "types" => [{ "id" => @type_id, "expected_values" => type.fetch("values"),
                                      "installs" => installs }],
                        "psi_install_types" => { "create" => [], "update" => [] }, "expected_settings" => settings)
    width = walk.read_type(client, @type_id).dig("values", "columns_m").sum
    return if width < (ZONE_WIDTH_M / (WINDOWS_PER_ZONE / 2)) - 0.2

    raise "The Window Type is #{width} m wide; six do not fit on a #{ZONE_WIDTH_M} m wall."
  end

  # Six Windows on the south wall and six on the north wall of one Zone.
  def windows(index)
    zone = zone_group(index)
    faces = zone_faces(zone)
    client = PhComposerInteractionFixture.window_client
    pitch = ZONE_WIDTH_M / (WINDOWS_PER_ZONE / 2)
    [0, ZONE_DEPTH_M].each do |y|
      host = faces.fetch(wall(zone, y).persistent_id)
      (WINDOWS_PER_ZONE / 2).times do |slot|
        WindowAuthoringWalkthrough.invoke_checked(client, "units.place",
                                                  "host" => host, "type_id" => @type_id, "anchor" => "sill_center",
                                                  "offsets" => { "x_m" => pitch * (slot + 0.5), "y_m" => 0.65 })
      end
    end
  end

  # The Face references of one Zone, by Face persistent id.
  def zone_faces(zone)
    rows = checked(Client.new, "ph_composer.zones.faces.list", "zone_paths" => [[zone.persistent_id]])
    raise "Zone #{zone.name} has more Faces than one page." if rows["next_cursor"]

    rows.fetch("faces").to_h do |row|
      reference = row.fetch("reference")
      [reference.fetch("entity_path").last, reference]
    end
  end

  def wall(zone, y)
    zone.entities.grep(Sketchup::Face).find do |face|
      face.vertices.all? { |vertex| (vertex.position.y - y.m).abs < 0.001 }
    end || raise("Zone #{zone.name} has no wall at y = #{y} m.")
  end

  # Six separate floor outlines in one Zone's footprint, half a metre up, each made a Space of that Zone.
  # The outlines do not touch, so each Space has one Volume.
  def spaces(index)
    zone = zone_group(index)
    model = Sketchup.active_model
    model.start_operation("Versions fixture Space outlines", true)
    paths = 3.times.flat_map do |column|
      2.times.map do |row|
        x = 0.3 + (column * 4.0)
        y = 0.3 + (row * 3.0)
        corners = [[x, y], [x + 3.6, y], [x + 3.6, y + 2.6], [x, y + 2.6]].map do |px, py|
          Geom::Point3d.new(px.m, py.m, 0.5.m).transform(zone.transformation)
        end
        [model.entities.add_face(corners).persistent_id]
      end
    end
    raise "The Space outline operation did not commit." unless model.commit_operation

    client = Client.new
    reference = zone_refs(client).fetch([zone.persistent_id])
    paths.each_with_index do |path, slot|
      committed!(client.invoke("ph_composer.spaces.create",
                               "zone" => reference, "faces" => [path], "name" => "Space #{index + 1}.#{slot + 1}"),
                 "spaces.create")
    end
  end

  # The Ventilators, each serving its share of the Zones, the Duct Type, the Hot Water System and the
  # Pipe Type that the Ducting and Piping groups use.
  def equipment
    client = Client.new
    refs = zone_refs(client).values
    share = (refs.length.to_f / @equipment).ceil
    @equipment.times do |index|
      created = committed!(client.invoke("ph_composer.mechanical.ventilators.create",
                                         "values" => { "name" => ventilator_name(index) }), "ventilators.create")
      served = refs.slice(index * share, share).to_a
      next if served.empty?

      committed!(client.invoke("ph_composer.mechanical.serves.assign",
                               "zones" => served.map { |zone| { "reference" => zone } },
                               "item_id" => created.dig("value", "id"), "slot" => "ventilator_id"), "serves.assign")
    end
    committed!(client.invoke("ph_composer.ducting.duct_types.create", "values" => { "name" => "BV duct" }),
               "duct_types.create")
    committed!(client.invoke("ph_composer.piping.pipe_types.create", "values" => { "name" => "BV pipe" }),
               "pipe_types.create")
    committed!(client.invoke("ph_composer.mechanical.hot_water_systems.create",
                             "values" => { "name" => "BV hot water" }), "hot_water_systems.create")
  end

  def ventilator_name(index)
    "BV ERV #{index + 1}"
  end

  # Two lines above the Zone the Ventilator serves first, made a Ducting group and assigned.
  def ducting(index)
    base = Geom::Point3d.new(*origin(index * (@zone_count / @equipment)))
    lines = loose_lines(base, [[1, 1, 3.5], [3, 1, 3.5], [3, 1, 4.0]])
    group = committed!(DuctingAssignmentWalkthrough.make(ventilator_name(index)), "ducting.groups.make")
    assign_in_group(DuctingAssignmentWalkthrough, group, lines) do
      DuctingAssignmentWalkthrough.assign("BV duct", index.even? ? "outdoor_air" : "exhaust_air")
    end
  end

  # A three-line riser south of the Zone row, made a Piping group and assigned.
  def piping(index)
    base = Geom::Point3d.new(*origin(index * (@zone_count / @equipment)))
    lines = loose_lines(base, [[1, -1, 0], [1, -1, 1], [1, -1, 2], [1, -1, 3]])
    group = committed!(PipingAssignmentWalkthrough.make("BV hot water"), "piping.groups.make")
    assign_in_group(PipingAssignmentWalkthrough, group, lines) do
      PipingAssignmentWalkthrough.assign("BV pipe", "trunk")
    end
  end

  # Loose connected lines at the root, in metres from `base`, selected; their persistent ids.
  def loose_lines(base, points)
    model = Sketchup.active_model
    model.start_operation("Versions fixture lines", true)
    points = points.map { |x, y, z| base.offset(Geom::Vector3d.new(x.m, y.m, z.m)) }
    lines = points.each_cons(2).map { |first, last| model.entities.add_line(first, last) }
    raise "The fixture lines did not commit." unless model.commit_operation

    model.selection.clear
    model.selection.add(lines)
    lines.map(&:persistent_id)
  end

  def assign_in_group(walkthrough, outcome, line_ids)
    group_id = outcome.dig("value", "group_id") || outcome.dig("value", "reference", "group_id")
    raise "The group operation answered no group id: #{outcome['value'].inspect}" unless group_id

    walkthrough.open_group(group_id)
    walkthrough.reselect(line_ids)
    committed!(yield, "assign")
  ensure
    model = Sketchup.active_model
    model.close_active until Array(model.active_path).empty?
    model.selection.clear
  end

  # Wraps the root-level building, as the Building Group will hold it: the Zones and the Spaces in a storey
  # Group, the storey and the Ducting and Piping groups in the Building Group. Solves the pairs again, since
  # their stored paths now pass through two more Groups, and writes the version's records on the Group.
  def wrap
    model = Sketchup.active_model
    before = counts
    roots = model.entities.grep(Sketchup::Group).reject { |group| group.name == EDIT_GROUP }
    storey_members = roots.select { |group| zone_group?(group) || space_group?(group) }
    model.start_operation("Versions fixture Building Group", true)
    storey = model.entities.add_group(storey_members)
    storey.name = STOREY
    building = model.entities.add_group([storey] + (roots - storey_members))
    building.name = "#{BUILDING} 1"
    raise "The Building Group did not commit." unless model.commit_operation

    solve
    records = write_version_records(building)
    after = counts
    raise "Wrapping changed the building: #{before} became #{after}." unless before == after

    { "building" => building.persistent_id, "storey" => storey.persistent_id, "records" => records, "counts" => after }
  end

  # Copies every record of a version-owned kind from the Model onto `group`, through the record store, in
  # one operation, and answers how many of each kind.
  def write_version_records(group)
    model = Sketchup.active_model
    kinds = Array(model.attribute_dictionaries).map(&:name).grep(VERSION_KINDS)
    model.start_operation("Versions fixture version records", true)
    written = kinds.to_h do |dictionary|
      store = PhComposer::Records::DictionaryStore.new(dictionary.delete_prefix("ph_composer.records."))
      ids = store.ids(model)
      ids.each { |id| store.write(group, store.read(model, id)) }
      [dictionary, ids.length]
    end
    raise "The version records did not commit." unless model.commit_operation

    written
  end

  # Adds versions until there are `total`, each a Ruby copy of the first Building Group made unique at every
  # level, with the version's records written on it, hidden, in one operation per copy. Today's build repairs
  # each copy after its operation commits; time that with repair_timings once the session settles.
  #
  # Each copy stands beside the last rather than on the original. Today's build reads every set, and Windows
  # on top of each other read window.overlap, which blocks export, so the export walk would stop at the first
  # copy. Size and read cost depend on what is in the file, not where it stands.
  def add_versions(total)
    model = Sketchup.active_model
    install_repair_timer
    first = buildings.first || raise("Wrap the building first.")
    made = []
    (buildings.length...total).each do |index|
      started = clock
      model.start_operation("Versions fixture copy", true)
      copy = first.copy
      copy.transform!(Geom::Transformation.translation([index * (first.bounds.width + 10.m), 0, 0]))
      unique = make_unique_deep(copy)
      copy.name = "#{BUILDING} #{index + 1}"
      copy.hidden = true
      records = write_version_records_in_operation(model, copy)
      raise "The version copy did not commit." unless model.commit_operation

      made << { "version" => index + 1, "groups_made_unique" => unique, "records" => records,
                "operation_ms" => ((clock - started) * 1000).round(1) }
    end
    { "versions" => buildings.length, "made" => made, "session" => PhComposer::Sessions.current.id }
  end

  def write_version_records_in_operation(model, group)
    Array(model.attribute_dictionaries).map(&:name).grep(VERSION_KINDS).sum do |dictionary|
      store = PhComposer::Records::DictionaryStore.new(dictionary.delete_prefix("ph_composer.records."))
      store.ids(model).each { |id| store.write(group, store.read(model, id)) }.length
    end
  end

  # Makes `group` and every Group nested in it unique, top down, since a nested Group gets a new
  # definition only when its parent's is already its own. Answers how many were made unique.
  def make_unique_deep(group)
    made = 0
    if group.definition.instances.length > 1
      group.make_unique
      made += 1
    end
    group.entities.grep(Sketchup::Group).sum(made) { |child| make_unique_deep(child) }
  end

  # Saves the active Model to an absolute path, refusing while any Group definition is shared.
  def save(path)
    raise ArgumentError, "Save to an absolute path." unless File.absolute_path?(path)

    shared = PhComposerVersionsCheck.shared_group_definitions(Sketchup.active_model.definitions)
    raise "Group definitions are shared: #{shared.first(5)}" unless shared.empty?

    started = clock
    raise "SketchUp did not save #{File.basename(path)}." unless Sketchup.active_model.save(path)

    { "file" => File.basename(path), "bytes" => File.size(path), "save_ms" => ((clock - started) * 1000).round(1) }
  end

  # Times each copy-repair pass today's build runs after a copy commits: Zones, Spaces and Window Units.
  def install_repair_timer
    @repairs ||= []
    return if @repair_timer_installed

    REPAIRS.each do |label, name|
      log = @repairs
      timer = Module.new do
        define_method(:run) do |*args|
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          begin
            super(*args)
          ensure
            log << [label, (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000]
          end
        end
      end
      Object.const_get(name).prepend(timer)
    end
    @repair_timer_installed = true
  end

  # The repair passes timed since the last read, summed by kind, and cleared.
  def repair_timings
    passes = (@repairs || []).dup
    @repairs&.clear
    passes.group_by(&:first).transform_values do |rows|
      { "passes" => rows.length, "total_ms" => rows.sum(&:last).round(1) }
    end
  end

  # What today's reads find: every set, since nothing filters by version yet. Ids repeated across the file
  # and findings by code are counted too, so a copy today's build has not finished repairing shows. Window
  # Units are counted from their records, not the Windows read, whose findings compare every Unit with
  # every other one in the file and take minutes once a file holds a few thousand.
  def counts
    client = Client.new
    zones = checked(client, "ph_composer.zones.all")
    faces = checked(client, "ph_composer.zones.faces.all").fetch("faces")
    units = unit_ids(Sketchup.active_model.entities)
    spaces = checked(client, "ph_composer.spaces.all")
    {
      "zones" => zones.fetch("zones").length, "faces" => faces.length,
      "surface_faces" => faces.count do |row|
        row.dig("values", "boundary_condition") == "Surface" && row["adjacency_state"] == "current"
      end,
      "window_units" => units.length, "spaces" => spaces.fetch("spaces").length,
      "ventilators" => checked(client, "ph_composer.mechanical.ventilators.all").fetch("records").length,
      "ducting_groups" => checked(client, "ph_composer.ducting.groups.all").fetch("groups").length,
      "piping_groups" => checked(client, "ph_composer.piping.groups.all").fetch("groups").length,
      "repeated_ids" => {
        "zones" => repeated(zones.fetch("zones").map { |row| row.dig("reference", "zone_id") }),
        "window_units" => repeated(units),
        "spaces" => repeated(spaces.fetch("spaces").map { |row| row["id"] })
      },
      "findings" => finding_codes([zones, spaces] + zones.fetch("zones") + faces + spaces.fetch("spaces"))
    }
  end

  # The record id of every placed Window Unit under `entities`, one per placement.
  def unit_ids(entities)
    entities.flat_map do |entity|
      if entity.is_a?(Sketchup::Group)
        unit_ids(entity.entities)
      elsif entity.is_a?(Sketchup::ComponentInstance) && PhComposer::Windows::Units::STORE.marks?(entity)
        [PhComposer::Windows::Units::STORE.read(entity).fetch("id")]
      else
        []
      end
    end
  end

  def repeated(ids)
    ids.length - ids.uniq.length
  end

  # Every finding code on these reads and rows, counted.
  def finding_codes(rows)
    rows.flat_map { |row| Array(row["findings"]) }
        .map { |finding| finding.is_a?(Hash) ? finding["code"] : finding.to_s }.tally.sort.to_h
  end

  def buildings
    Sketchup.active_model.entities.grep(Sketchup::Group).select { |group| group.name.start_with?(BUILDING) }
            .sort_by(&:name)
  end

  def zone_groups
    Sketchup.active_model.entities.grep(Sketchup::Group).select { |group| group.name.start_with?(PREFIX) }
            .sort_by { |group| group.name.delete_prefix(PREFIX).to_i }
  end

  def zone_group(index)
    zone_groups.fetch(index)
  end

  def zone_refs(client)
    checked(client, "ph_composer.zones.all").fetch("zones").to_h do |row|
      [row.dig("reference", "zone_path"), row.fetch("reference")]
    end
  end

  def zone_group?(group)
    group.name.start_with?(PREFIX)
  end

  def space_group?(group)
    PhComposer::Spaces::SPACE_STORE.marks?(group)
  end

  def checked(client, name, params = {})
    outcome = client.query(name, params)
    raise "#{name} failed: #{outcome['code']}" unless outcome["status"] == "completed"

    outcome.fetch("value")
  end

  def committed!(outcome, label, unchanged: false)
    return outcome if outcome["effect"] == "committed" || (unchanged && outcome["effect"] == "none")

    raise "#{label} failed: #{outcome['code']}: #{outcome['message']}"
  end

  def clock
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
