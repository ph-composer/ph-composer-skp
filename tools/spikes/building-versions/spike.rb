# frozen_string_literal: true

require "json"
require "digest"

# Development only; never shipped (tools/ is outside the RBZ). Host spikes SP-1 to SP-4 for
# planning/features/unscheduled/building-versions/SPIKES.md. Load it through the bridge:
#
#   eval 'load "<repo>/tools/spikes/building-versions/spike.rb"'
#   eval 'BuildingVersionsSpike.install("sp2-native")'   # record host events to a JSONL file
#   ... one action ...
#   eval 'BuildingVersionsSpike.report'                   # events since the last report
#   eval 'BuildingVersionsSpike.snapshot("after-x")'     # ids, dictionaries, glue, pairs, product reads
#   eval 'BuildingVersionsSpike.compare("baseline", "after-x")'
#
# Every event and snapshot is written under _private/host/building-versions/ as it happens, so a crash
# keeps what was recorded before it. Callbacks only read. The fixture and prototype steps are spike setup
# and throwaway prototypes; they name no shipping module they would change.
module BuildingVersionsSpike
  REPO = File.expand_path("../../..", __dir__)
  # Gitignored fixtures live in the main checkout; a worktree under .claude/worktrees/ has none of its own.
  PRIVATE_ROOT = REPO.split("/.claude/worktrees/").first
  OUT = File.join(PRIVATE_ROOT, "_private", "host", "building-versions")
  SEGMENT_KIND = "ph_composer.zones.building_segment"
  EQUIPMENT_KIND = "ph_composer.mechanical.ventilator"
  MARK = "ph_composer.spike_building_version"
  BUILDING_NAME = "Building Version A"
  STOREY_NAME = "Storey 1"
  HWS_NAME = "Spike HWS"

  # One flat module so each bridge call in the evidence reads BuildingVersionsSpike.<step>; a throwaway
  # recorder, not split for size.
  class << self # rubocop:disable Metrics/ClassLength
    attr_reader :building, :events

    # ------------------------------------------------------------------ recorder

    def install(label, model = Sketchup.active_model, building = find_building(model))
      uninstall if @installed
      @label = label
      @log = File.join(OUT, "events-#{label}.jsonl")
      @events = []
      @sequence = 0
      @model = model
      @building = building
      @kept = building ? dictionaries_of(building) : nil
      @model_watch = ModelWatch.new
      @root_watch = EntitiesWatch.new("root")
      @inner_watch = EntitiesWatch.new("building_entities")
      @entity_watch = EntityWatch.new
      @instance_watch = InstanceWatch.new
      model.add_observer(@model_watch)
      model.entities.add_observer(@root_watch)
      if building
        @inner_entities = contents(building)
        @inner_entities.add_observer(@inner_watch)
        building.add_observer(@entity_watch)
        building.add_observer(@instance_watch)
      end
      @installed = true
      record("installed", "building_pid" => building&.persistent_id)
      { "label" => label, "building" => building&.persistent_id, "log" => File.basename(@log) }
    end

    def uninstall
      return false unless @installed

      [[@model, @model_watch], [@model&.entities, @root_watch], [@inner_entities, @inner_watch],
       [@building, @entity_watch], [@building, @instance_watch]].each do |target, observer|
        target&.remove_observer(observer)
      rescue StandardError
        nil
      end
      @installed = false
      true
    end

    # One event, with what the Building Group reads as at that moment. Never writes the Model.
    def record(kind, detail = {})
      @sequence += 1
      row = { "n" => @sequence, "t" => Time.now.strftime("%H:%M:%S.%L"), "event" => kind }.merge(detail)
      row["building"] = probe(@building) if @building
      @events << row
      if @log
        File.open(@log, "a") do |file|
          file.puts(JSON.generate(row))
          file.flush
        end
      end
      row
    rescue StandardError => error
      return unless @log

      File.open(@log, "a") { |file| file.puts(JSON.generate("event" => "record_error", "error" => error.class.name)) }
    end

    def report
      taken = @events.dup
      @events.clear
      { "events" => taken }
    end

    # Validity and readability of a Group, each read rescued to the exception class.
    def probe(group)
      row = {}
      row["valid"] = attempt { group.valid? }
      row["pid"] = attempt { group.persistent_id }
      row["dictionaries"] = attempt { (group.attribute_dictionaries || []).map(&:name).sort }
      row["segments"] = attempt { PhComposer::Records::DictionaryStore.new(SEGMENT_KIND).ids(group).length }
      row["children"] = attempt { contents(group).length }
      row
    end

    def attempt
      yield
    rescue Exception => error # rubocop:disable Lint/RescueException
      "raised #{error.class}: #{error.message[0, 80]}"
    end

    def describe(entity)
      row = { "class" => entity.class.name.split("::").last }
      row["valid"] = attempt { entity.valid? }
      row["pid"] = attempt { entity.persistent_id }
      if entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
        row["name"] = attempt { entity.name }
        row["dictionaries"] = attempt { (entity.attribute_dictionaries || []).map(&:name).sort }
      end
      row
    end

    # ------------------------------------------------------------------ snapshot and compare

    def find_building(model = Sketchup.active_model)
      walk_groups(model.entities, []).map(&:first).find do |group|
        group.valid? && group.attribute_dictionary(MARK)
      end
    end

    def walk_groups(entities, path, found = [])
      entities.each do |entity|
        next unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)

        here = path + [entity.persistent_id]
        found << [entity, here]
        walk_groups(contents(entity), here, found)
      end
      found
    end

    # A Group's entities, or a ComponentInstance's definition's: Make Component and a native copy can leave
    # the Building Group as an instance.
    def contents(entity)
      entity.is_a?(Sketchup::Group) ? entity.entities : entity.definition.entities
    end

    def dictionaries_of(entity)
      (entity.attribute_dictionaries || []).to_h do |dictionary|
        [dictionary.name, dictionary.to_a.to_h { |key, value| [key.to_s, value] }]
      end
    end

    def digest_dictionaries(entity)
      dictionaries_of(entity).transform_values do |pairs|
        pairs.to_h { |key, value| [key, Digest::SHA1.hexdigest(value.to_s)[0, 10]] }
      end
    end

    # `native: true` reads only the Model: no product read and no shipping resolver, for a file holding two
    # versions whose ids repeat, where today's product would refuse or repair for reasons of its own.
    def snapshot(label, model = Sketchup.active_model, native: false)
      building = find_building(model)
      tree = walk_groups(model.entities, []).map do |entity, path|
        row = { "path" => path, "class" => entity.class.name.split("::").last, "name" => entity.name,
                "definition" => entity.definition.persistent_id, "locked" => entity.locked?,
                "hidden" => entity.hidden?, "dictionaries" => digest_dictionaries(entity) }
        if PhComposer::Zones::ZONE_STORE.marks?(entity)
          row["faces"] = entity.entities.grep(Sketchup::Face).map do |face|
            [face.persistent_id, digest_dictionaries(face)]
          end.sort_by(&:first)
        end
        if (unit = attempt { PhComposer::Windows::Units::STORE.read(entity) }).is_a?(Hash)
          host = entity.glued_to
          row["unit"] = { "id" => unit["id"], "glued_to" => host&.persistent_id, "glued_valid" => host&.valid?,
                          "coplanar" => host.is_a?(Sketchup::Face) ? coplanar?(entity, host) : nil }
        end
        row
      end
      root = model.entities.to_a
      result = {
        "label" => label, "at" => Time.now.strftime("%H:%M:%S"), "file" => File.basename(model.path.to_s),
        "active_path" => Array(model.active_path).map(&:persistent_id), "selection" => model.selection.length,
        "building" => building && { "pid" => building.persistent_id, "name" => building.name,
                                    "locked" => building.locked?, "hidden" => building.hidden?,
                                    "children" => contents(building).map(&:persistent_id),
                                    "record_counts" => record_counts(building),
                                    "dictionaries" => digest_dictionaries(building) },
        "root" => { "groups" => root.count { |e| e.is_a?(Sketchup::Group) },
                    "instances" => root.count { |e| e.is_a?(Sketchup::ComponentInstance) },
                    "faces" => root.count { |e| e.is_a?(Sketchup::Face) },
                    "edges" => root.count { |e| e.is_a?(Sketchup::Edge) },
                    "cpoints" => root.count { |e| e.is_a?(Sketchup::ConstructionPoint) },
                    "group_pids" => root.select { |e| e.is_a?(Sketchup::Group) }.map(&:persistent_id) },
        "model_record_counts" => record_counts(model),
        "tree" => tree,
        "pairs" => native ? native_pairs(model) : pairs(model),
        "product" => native ? "not read (native)" : product_reads
      }
      File.write(File.join(OUT, "snap-#{label}.json"), JSON.pretty_generate(result))
      summary(result)
    end

    def summary(result)
      { "label" => result["label"], "building" => result["building"]&.slice("pid", "locked", "hidden", "record_counts"),
        "active_path" => result["active_path"], "root" => result["root"].reject { |k, _| k == "group_pids" },
        "groups_in_tree" => result["tree"].length,
        "zones" => result["tree"].count { |row| row["faces"] }, "units" => result["tree"].map { |r| r["unit"] }.compact,
        "pairs" => result["pairs"], "product" => result["product"] }
    end

    def record_counts(holder)
      [SEGMENT_KIND, EQUIPMENT_KIND].to_h do |kind|
        [kind, attempt { PhComposer::Records::DictionaryStore.new(kind).ids(holder).length }]
      end
    end

    def coplanar?(unit, face)
      origin = unit.transformation.origin
      plane = face.plane
      # Both in their own parent's coordinates: a Unit glued in a Zone sits in the Zone's entities with the Face.
      origin.distance_to_plane(plane) < 0.01
    end

    # Every Face record with an adjacency counterpart, resolved through the shipping resolver.
    def pairs(model)
      rows = []
      walk_groups(model.entities, []).each do |entity, path|
        next unless PhComposer::Zones::ZONE_STORE.marks?(entity)

        entity.entities.grep(Sketchup::Face).each do |face|
          record = attempt { PhComposer::Zones::Faces::FACE_STORE.read(face) }
          next unless record.is_a?(Hash) && (counterpart = record.dig("adjacency", "counterpart"))

          resolved = attempt { PhComposer::Zones::Occurrences.resolve_face(model, counterpart) }
          rows << { "face" => path + [face.persistent_id],
                    "counterpart" => counterpart.slice("zone_path", "entity_path"),
                    "resolves" => resolved.is_a?(String) ? resolved : "ok" }
        end
      end
      rows
    end

    # Every Face record with an adjacency pair, each endpoint's stored path walked from the root by persistent
    # id without the shipping resolver: whether it reaches one Face carrying the endpoint's record id.
    def native_pairs(model)
      rows = []
      walk_groups(model.entities, []).each do |entity, path|
        next unless PhComposer::Zones::ZONE_STORE.marks?(entity)

        entity.entities.grep(Sketchup::Face).each do |face|
          record = attempt { PhComposer::Zones::Faces::FACE_STORE.read(face) }
          next unless record.is_a?(Hash) && (adjacency = record["adjacency"])

          rows << { "face" => path + [face.persistent_id], "id" => record["id"],
                    "self" => walk_endpoint(model, adjacency["self"]),
                    "counterpart" => walk_endpoint(model, adjacency["counterpart"]),
                    "self_is_this_face" => adjacency.dig("self", "zone_path") == path &&
                                           adjacency.dig("self", "entity_path") == [face.persistent_id] }
        end
      end
      rows
    end

    def walk_endpoint(model, endpoint)
      return "no endpoint" unless endpoint

      found = walk_pids(model, endpoint["zone_path"] + endpoint["entity_path"])
      return found if found.is_a?(String)

      record = attempt { PhComposer::Zones::Faces::FACE_STORE.read(found) }
      { "path" => endpoint["zone_path"] + endpoint["entity_path"],
        "face_record" => record.is_a?(Hash) && record["id"] == endpoint["entity_id"] ? "matches" : "differs" }
    end

    # The entity at a path of persistent ids from the Model root, or why there is none: each id must name
    # exactly one entity in the container the previous one opens.
    def walk_pids(model, pids)
      entities = model.entities
      found = nil
      pids.each_with_index do |pid, index|
        matches = entities.select { |entity| entity.persistent_id == pid }
        return "#{matches.length} entities with id #{pid} at depth #{index}" unless matches.length == 1

        found = matches.first
        entities = contents(found) if found.is_a?(Sketchup::Group) || found.is_a?(Sketchup::ComponentInstance)
      end
      found
    end

    def product_reads
      require_fixture_helpers
      client = AuthoringExample::Client.new
      faces = page(client, "ph_composer.zones.faces.all", "faces")
      states = faces.group_by { |f| [f.dig("values", "boundary_condition"), f["adjacency_state"]] }
                    .transform_values(&:length).map { |k, v| "#{k.join('/')}=#{v}" }
      units = attempt { client.query("ph_composer.windows.units.all").dig("value", "units") }
      {
        "zones" => attempt do
          client.query("ph_composer.zones.all").dig("value", "zones").map { |z| z.dig("reference", "zone_path") }
        end,
        "faces" => faces.length, "face_states" => states.sort,
        "units" => units.is_a?(Array) ? units.map { |u| [u.dig("host", "zone_path"), finding_codes(u)] } : units,
        "spaces" => attempt { client.query("ph_composer.spaces.all").dig("value", "spaces").length },
        "piping_groups" => attempt do
          client.query("ph_composer.piping.groups.all").dig("value", "groups").map { |g| g["path"] }
        end,
        "revision" => attempt { client.query("ph_composer.zones.all")["revision"] }
      }
    rescue StandardError => error
      { "error" => "#{error.class}: #{error.message[0, 120]}" }
    end

    def finding_codes(unit)
      unit["findings"]&.map { |f| f["code"] }
    end

    def page(client, name, key)
      rows = []
      params = {}
      loop do
        value = client.query(name, params)["value"] || {}
        rows.concat(value.fetch(key, []))
        break unless value["next_cursor"]

        params = { "cursor" => value["next_cursor"] }
      end
      rows
    end

    # Differences between two snapshot files: Groups by path, each with its dictionaries and Faces.
    def compare(before_label, after_label)
      before = JSON.parse(File.read(File.join(OUT, "snap-#{before_label}.json")))
      after = JSON.parse(File.read(File.join(OUT, "snap-#{after_label}.json")))
      index = ->(snap) { snap["tree"].to_h { |row| [row["path"], row] } }
      a = index.call(before)
      b = index.call(after)
      name_of = ->(row) { row["name"].to_s.empty? ? row["path"].last.to_s : row["name"] }
      without_revision = lambda do |snap|
        snap["product"].is_a?(Hash) ? snap["product"].reject { |k, _| k == "revision" } : nil
      end
      by_name = ->(rows) { rows.values.to_h { |row| [name_of.call(row), row] } }
      changed = (a.keys & b.keys).filter_map do |path|
        diff = %w[class name definition locked hidden dictionaries faces unit].reject { |k| a[path][k] == b[path][k] }
        [path, diff] unless diff.empty?
      end
      {
        "building" => [before, after].map { |snap| snap["building"]&.slice("pid", "record_counts") },
        "building_dictionaries_equal" =>
          before.dig("building", "dictionaries") == after.dig("building", "dictionaries"),
        "paths_gone" => (a.keys - b.keys).map { |p| [p, a[p]["name"]] },
        "paths_new" => (b.keys - a.keys).map { |p| [p, b[p]["name"]] },
        "changed" => changed,
        "by_name_pid" => by_name.call(a).map do |name, row|
          other = by_name.call(b)[name]
          [name, row["path"].last, other && other["path"].last,
           other && row["dictionaries"] == other["dictionaries"], other && row["faces"] == other["faces"]]
        end,
        "pairs" => [before["pairs"].map { |p| p["resolves"] }, after["pairs"].map { |p| p["resolves"] }],
        "product_equal" => without_revision.call(before) == without_revision.call(after),
        "root" => [before["root"], after["root"]].map { |r| r.reject { |k, _| k == "group_pids" } }
      }
    end

    # ------------------------------------------------------------------ fixture (development-eval setup)

    def require_fixture_helpers
      require File.join(REPO, "tools/hostkit/interaction_fixture.rb")
      require File.join(REPO, "tools/examples/authoring/piping_assignment_walkthrough.rb")
    end

    # Step 1: two flush box Zones at the root, classified and solved (GestureCostWalkthrough, product ops).
    def fixture_zones
      require_fixture_helpers
      model = Sketchup.active_model
      template = model.entities.grep(Sketchup::ComponentInstance)
      unless template.empty?
        model.start_operation("Spike clear template", true)
        model.entities.erase_entities(template)
        model.commit_operation
      end
      GestureCostWalkthrough.build(2)
    end

    def zone_groups
      require_fixture_helpers
      GestureCostWalkthrough.zone_groups.sort_by(&:name)
    end

    # Step 2: one Window Unit on each Zone's south wall (shipping units.place).
    def fixture_windows
      require_fixture_helpers
      PhComposerInteractionFixture.place_windows(zone_groups)
      :placed
    end

    # Step 3: one Space in the first Zone, and one Ventilator serving it (shipping operations).
    def fixture_space
      require_fixture_helpers
      PhComposerInteractionFixture.add_spaces_and_ventilators(Sketchup.active_model, [zone_groups.first])
      :space
    end

    # Step 4a: a Hot Water System and three loose lines at the root, clear of the boxes, selected.
    def fixture_lines
      require_fixture_helpers
      client = AuthoringExample::Client.new
      outcome = client.invoke("ph_composer.mechanical.hot_water_systems.create", "values" => { "name" => HWS_NAME })
      raise "HWS create: #{outcome['code']} #{outcome['message']}" unless outcome["effect"] == "committed"

      model = Sketchup.active_model
      model.start_operation("Spike draw lines", true)
      points = [[-2000, -2000, 0], [-2000, -2000, 3000], [-2000, -2000, 6000], [-2000, -2000, 9000]]
               .map { |p| Geom::Point3d.new(*p.map { |mm| mm / 25.4 }) }
      lines = points.each_cons(2).map { |a, b| model.entities.add_line(a, b) }
      model.commit_operation
      model.selection.clear
      model.selection.add(lines)
      lines.map(&:persistent_id)
    end

    # Step 4b: the selected lines wrapped in a Piping group (shipping piping.groups.make).
    def fixture_piping
      require_fixture_helpers
      PipingAssignmentWalkthrough.make(HWS_NAME)
    end

    def piping_group(model = Sketchup.active_model)
      walk_groups(model.entities, []).map(&:first).find { |g| PhComposer::Piping::Group::STORE.marks?(g) }
    rescue NameError
      walk_groups(model.entities, []).map(&:first).find do |g|
        (g.attribute_dictionaries || []).any? { |d| d.name.include?("piping") }
      end
    end

    # Step 5 (also the SP-4 add_group row): storey Group over the Zones, Building Group over the storey and
    # the Piping group, in one operation; nothing is ever an empty Group.
    def wrap(model = Sketchup.active_model)
      require_fixture_helpers
      zones = zone_groups
      spaces = model.entities.grep(Sketchup::Group).select { |g| PhComposer::Spaces::SPACE_STORE.marks?(g) }
      piping = piping_group(model)
      model.start_operation("Spike wrap in Building Group", true)
      storey = model.entities.add_group(zones + spaces)
      storey.name = STOREY_NAME
      building = model.entities.add_group([storey, piping].compact)
      building.name = BUILDING_NAME
      building.set_attribute(MARK, "id", "bv_spike_a")
      ok = model.commit_operation
      { "commit" => ok, "building" => building.persistent_id, "storey" => storey.persistent_id,
        "piping" => piping&.persistent_id }
    end

    def resolve
      require_fixture_helpers
      GestureCostWalkthrough.solve
    end

    def segment(index)
      { "id" => format("bseg_%02d", index), "name" => "Segment #{index}",
        "values" => { "num_floor_levels" => 2, "occupancy" => "residential", "note" => "x" * 120 } }
    end

    def equipment(index)
      { "id" => format("vent_%02d", index), "name" => "ERV #{index}",
        "values" => { "sensible_heat_recovery" => 0.84, "latent_heat_recovery" => 0.6,
                      "electric_efficiency_wh_m3" => 0.45, "frost_protection" => true, "note" => "y" * 200 } }
    end

    # Step 6: 20 Building Segment-shaped and 60 equipment-shaped records on the Building Group, one operation.
    def write_records(holder = find_building, name: "Spike write records")
      model = Sketchup.active_model
      segments = PhComposer::Records::DictionaryStore.new(SEGMENT_KIND)
      gear = PhComposer::Records::DictionaryStore.new(EQUIPMENT_KIND)
      model.start_operation(name, true)
      20.times { |i| segments.write(holder, segment(i)) }
      60.times { |i| gear.write(holder, equipment(i)) }
      ok = model.commit_operation
      { "commit" => ok, "segments" => segments.ids(holder).length, "equipment" => gear.ids(holder).length,
        "dictionaries" => [segments.dictionary, gear.dictionary] }
    end

    # ------------------------------------------------------------------ helpers for the rows

    def store(kind = SEGMENT_KIND)
      PhComposer::Records::DictionaryStore.new(kind)
    end

    def select_only(entities, model = Sketchup.active_model)
      model.selection.clear
      model.selection.add(Array(entities))
      { "selection" => model.selection.length, "active_path" => Array(model.active_path).map(&:persistent_id) }
    end

    def timed
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      value = yield
      [((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).round(2), value]
    end

    def session(model = Sketchup.active_model)
      PhComposer::Sessions.for(model)
    end

    # Records every host event the session hears, by kind, without changing what it does.
    def tap_session(model = Sketchup.active_model)
      target = session(model)
      spike = self
      unless target.singleton_class.include?(SessionTap)
        target.singleton_class.prepend(SessionTap)
      end
      target.instance_variable_set(:@spike_tap, spike)
      { "session" => target.id, "revision" => target.revision }
    end
  end

  module SessionTap
    def host_event(kind, *arguments)
      # Records only while the recorder is installed, and never raises into the session's own handling.
      if (spike = instance_variable_get(:@spike_tap)) && spike.instance_variable_get(:@installed)
        spike.record("session_host_event", "kind" => kind.to_s,
                                           "argument" => arguments.first && spike.describe(arguments.first),
                                           "revision_before" => revision)
      end
      super
    end
  end

  class ModelWatch < Sketchup::ModelObserver
    def onExplode(_model)
      BuildingVersionsSpike.record("model.onExplode")
    end

    %w[onTransactionStart onTransactionCommit onTransactionUndo onTransactionRedo onTransactionAbort
       onTransactionEmpty onActivePathChanged onPreSaveModel onSaveModel onPlaceComponent onEraseAll
       onDeleteModel].each do |name|
      define_method(name) do |*_args|
        BuildingVersionsSpike.record("model.#{name}")
      end
    end
  end

  class EntitiesWatch < Sketchup::EntitiesObserver
    def initialize(where)
      super()
      @where = where
    end

    def onElementAdded(_entities, entity)
      BuildingVersionsSpike.record("#{@where}.onElementAdded", "entity" => BuildingVersionsSpike.describe(entity))
    end

    # The host passes the removed entity's id (an Integer), not the entity.
    def onElementRemoved(_entities, entity_id)
      BuildingVersionsSpike.record("#{@where}.onElementRemoved", "entity_id" => entity_id.inspect)
    end

    def onEraseEntities(_entities)
      BuildingVersionsSpike.record("#{@where}.onEraseEntities")
    end

    def onElementModified(_entities, entity)
      return unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)

      BuildingVersionsSpike.record("#{@where}.onElementModified", "entity" => BuildingVersionsSpike.describe(entity))
    end
  end

  class EntityWatch < Sketchup::EntityObserver
    def onEraseEntity(entity)
      BuildingVersionsSpike.record("group.onEraseEntity", "entity" => BuildingVersionsSpike.describe(entity))
    end

    def onChangeEntity(entity)
      BuildingVersionsSpike.record("group.onChangeEntity", "entity" => BuildingVersionsSpike.describe(entity))
    end
  end

  class InstanceWatch < Sketchup::InstanceObserver
    def onOpen(instance)
      BuildingVersionsSpike.record("group.onOpen", "entity" => BuildingVersionsSpike.describe(instance))
    end

    def onClose(instance)
      BuildingVersionsSpike.record("group.onClose", "entity" => BuildingVersionsSpike.describe(instance))
    end
  end
end
