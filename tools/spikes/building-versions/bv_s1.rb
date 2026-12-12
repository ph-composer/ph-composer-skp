# frozen_string_literal: true

require "json"
require "digest"

# Development only; never shipped (tools/ is outside the RBZ). Throwaway prototypes for the building-versions
# BV-S1 host checks (planning/features/unscheduled/building-versions/HOST-CHECKS.md), loaded after spike.rb:
#
#   eval 'load "<repo>/tools/spikes/building-versions/spike.rb"; load "<repo>/tools/spikes/building-versions/bv_s1.rb"'
#   eval 'BuildingVersionsS1.arm_copy_patch'              # the watchers never hear a version's copy
#   eval 'BuildingVersionsS1.duplicate'                   # Duplicate's five steps in one operation, timed
#   eval 'BuildingVersionsSpike.snapshot("after", native: true)'
#
# Each prototype names no shipping module it would change. The copy-watcher patch is method, not product:
# it keeps today's per-file identity repair off a file that holds a version and its copy (BV-S2 narrows the
# watchers to one version instead).
module BuildingVersionsS1
  S = BuildingVersionsSpike
  ACTIVE = "ph_composer.spike_versions"
  # Keys whose values are persistent-id paths or revisions; the copy-alone comparison leaves them out, since
  # Make Unique gives the copy's Groups and Faces new persistent ids by design.
  PATH_KEYS = /(\A|_)(path|paths|revision|persistent_id|pid)\z/.freeze

  class << self # rubocop:disable Metrics/ClassLength
    attr_reader :dropped, :frames, :finished

    def clock
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def ms
      started = clock
      value = yield
      [((clock - started) * 1000).round(2), value]
    end

    def require_versions_fixture
      require File.join(S::REPO, "tools/hostkit/versions_fixture.rb")
    end

    # ---------------------------------------------------------------- versions in the file

    def version?(entity)
      (entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)) && entity.valid? &&
        !entity.attribute_dictionary(S::MARK).nil?
    end

    def versions(model = Sketchup.active_model)
      S.walk_groups(model.entities, []).map(&:first).select { |entity| version?(entity) }
    end

    def version_id(group)
      group.get_attribute(S::MARK, "id")
    end

    # Spike setup for a BV-S0 file, whose Building Groups carry no mark: marks each root Group named
    # "Building Version <n>" as a version, the first active, in one operation.
    def mark_bv_s0(model = Sketchup.active_model)
      groups = model.entities.grep(Sketchup::Group).select { |group| group.name.start_with?("Building Version") }
      model.start_operation("Spike mark versions", true)
      groups.each_with_index { |group, index| group.set_attribute(S::MARK, "id", "bv_s0_#{index + 1}") }
      model.set_attribute(ACTIVE, "active", "bv_s0_1")
      model.commit_operation
      state(model)
    end

    # Each version's id, name, visibility and lock, the active mark, and whether they agree: the marked version
    # shown and unlocked, every other hidden and locked.
    def state(model = Sketchup.active_model)
      active = model.get_attribute(ACTIVE, "active")
      rows = versions(model).map do |group|
        { "pid" => group.persistent_id, "id" => version_id(group), "name" => group.name,
          "hidden" => group.hidden?, "locked" => group.locked? }
      end
      shown, others = rows.partition { |row| row["id"] == active }
      agree = shown.length == 1 && !shown.first["hidden"] && !shown.first["locked"] &&
              others.all? { |row| row["hidden"] && row["locked"] }
      { "active" => active, "versions" => rows, "agree" => agree,
        "active_path" => Array(model.active_path).map(&:persistent_id) }
    end

    # ---------------------------------------------------------------- Duplicate (PLAN, "Duplicate")

    # Duplicate's five steps in one operation, each timed, the commit separately. `close_first` closes an open
    # source before the operation, as its own step. Answers the times, counts and the copy's id.
    def duplicate(source = versions.find { |group| !group.hidden? }, name: nil, close_first: false)
      require_versions_fixture
      model = Sketchup.active_model
      closed = close_first ? close_all(model) : nil
      new_id = "bv_spike_#{(Time.now.to_f * 1000).to_i.to_s(36)}"
      name ||= "#{source.name} copy"
      times = {}
      counts = { "open_path_before" => Array(model.active_path).map(&:persistent_id) }
      copy = nil
      started = clock
      model.start_operation("Spike Duplicate version", true)
      begin
        times["copy"], copy = ms { source.copy }
        times["make_unique"], counts["groups_made_unique"] = ms { PhComposerVersionsFixture.make_unique_deep(copy) }
        times["dictionaries"], counts["records"] = ms { write_dictionaries(source, copy, new_id, name) }
        times["paths"], rewritten = ms { rewrite_pairs(copy) }
        counts.merge!(rewritten)
        times["activate"], = ms { activate(model, copy, new_id) }
      rescue StandardError => error
        model.abort_operation
        return { "error" => "#{error.class}: #{error.message[0, 200]}", "times" => times, "counts" => counts }
      end
      times["commit"], committed = ms { model.commit_operation }
      times["total"] = ((clock - started) * 1000).round(2)
      { "committed" => committed, "closed_first" => closed, "copy" => copy.persistent_id, "id" => new_id,
        "name" => name, "times" => times, "counts" => counts, "state" => state(model) }
    end

    def close_all(model)
      closed = Array(model.active_path).length
      model.close_active until Array(model.active_path).empty?
      closed
    end

    # Step 3: every dictionary on the source, as it stands, written on the copy, then the version's own mark:
    # a new id and name, the source it was copied from. Answers the records written per dictionary.
    def write_dictionaries(source, copy, new_id, name)
      written = {}
      S.dictionaries_of(source).each do |dictionary, pairs|
        next if dictionary.start_with?("SU_")

        pairs.each { |key, value| copy.set_attribute(dictionary, key, value) }
        written[dictionary] = pairs.length
      end
      copy.set_attribute(S::MARK, "id", new_id)
      copy.set_attribute(S::MARK, "copied_from", version_id(source))
      copy.name = name
      written
    end

    # Step 4: each adjacency endpoint stored on a Face in the copy is pointed at the copy's own Zone and Face,
    # found by the Zone and Face record ids, never by enumeration order. Answers the counts.
    def rewrite_pairs(copy)
      zones, faces = id_index(copy)
      counts = { "pair_faces" => 0, "endpoints_rewritten" => 0, "endpoints_unchanged" => 0,
                 "endpoints_missing" => 0 }
      faces.each_value do |(face, _zone_path, _entity_path)|
        record = PhComposer::Zones::Faces::FACE_STORE.read(face)
        next unless (adjacency = record["adjacency"])

        counts["pair_faces"] += 1
        changed = false
        %w[self counterpart].each do |side|
          endpoint = adjacency[side]
          zone_path = zones[endpoint["zone_id"]]
          target = faces[endpoint["entity_id"]]
          if zone_path.nil? || target.nil?
            counts["endpoints_missing"] += 1
          elsif endpoint["zone_path"] == zone_path && endpoint["entity_path"] == target[2]
            counts["endpoints_unchanged"] += 1
          else
            endpoint["zone_path"] = zone_path
            endpoint["entity_path"] = target[2]
            counts["endpoints_rewritten"] += 1
            changed = true
          end
        end
        PhComposer::Zones::Faces::FACE_STORE.write(face, record) if changed
      end
      counts
    end

    # Zone record id => its path from the root, and Face record id => [Face, Zone path, path in the Zone], for
    # the Zones inside `group` (a version at the Model root).
    def id_index(group)
      zones = {}
      faces = {}
      S.walk_groups(S.contents(group), [group.persistent_id]).each do |entity, path|
        next unless PhComposer::Zones::ZONE_STORE.marks?(entity)

        zones[PhComposer::Zones::ZONE_STORE.read(entity)["id"]] = path
        entity.entities.grep(Sketchup::Face).each do |face|
          record = PhComposer::Zones::Faces::FACE_STORE.read(face)
          faces[record["id"]] = [face, path, [face.persistent_id]] if record
        end
      end
      [zones, faces]
    end

    # Step 5: hide and lock every other version, show and unlock `group`, and write the active mark.
    def activate(model, group, id)
      versions(model).each do |other|
        next if other == group

        other.hidden = true
        other.locked = true
      end
      group.hidden = false
      group.locked = false
      model.set_attribute(ACTIVE, "active", id)
    end

    # The source erased in one operation, for the copy-alone reads in a fresh process. A locked Group is
    # unlocked first: `erase_entities` on a locked Group is a silent no-op (host spikes, SP-3).
    def erase_version(group)
      model = Sketchup.active_model
      model.start_operation("Spike erase version", true)
      group.locked = false
      group.erase!
      model.commit_operation
      { "erased" => !group.valid?, "state" => state(model) }
    end

    # The native readings after a Duplicate, on the file holding both versions: every Group below the copy
    # against the Group below the source at the same place in the tree, by dictionaries (digests), Faces and
    # their dictionaries, lock and visibility; each Window Unit's glue and plane inside the copy; each Space
    # Volume's lock; each pair endpoint walked by persistent id.
    def copy_readings(source, copy)
      rows = ->(group) { S.walk_groups(S.contents(group), []).map { |entity, path| [path.length, reading(entity)] } }
      before = rows.call(source).sort_by { |row| JSON.generate(row) }
      after = rows.call(copy).sort_by { |row| JSON.generate(row) }
      units = S.walk_groups(S.contents(copy), [copy.persistent_id]).filter_map do |entity, path|
        next unless (unit = S.attempt { PhComposer::Windows::Units::STORE.read(entity) }).is_a?(Hash)

        host = entity.glued_to
        { "id" => unit["id"], "glued" => host.is_a?(Sketchup::Face) && host.valid?,
          "host_in_copy" => host.is_a?(Sketchup::Face) && host.parent == entity.parent,
          "coplanar" => host.is_a?(Sketchup::Face) && S.coplanar?(entity, host), "path" => path }
      end
      volumes = S.walk_groups(S.contents(copy), []).filter_map do |entity, _path|
        next unless PhComposer::Spaces::VOLUME_STORE.marks?(entity)

        { "pid" => entity.persistent_id, "locked" => entity.locked? }
      end
      pairs = S.native_pairs(Sketchup.active_model).select { |pair| pair["face"].first == copy.persistent_id }
      { "groups" => [before.length, after.length], "groups_equal" => before == after,
        "groups_differing" => (before - after).first(3),
        "copy_dictionaries_equal" => digests_without_mark(copy) == digests_without_mark(source),
        "units" => units, "volumes" => volumes,
        "pairs" => pairs.map { |pair| pair.reject { |key, _| key == "face" } },
        "pairs_inside_copy" => pairs.all? do |pair|
          %w[self counterpart].all? { |side| pair[side].is_a?(Hash) && pair[side]["path"].first == copy.persistent_id }
        end }
    end

    # Face and Zone records of the copy against the source's, matched by record id: how many differ at all, and
    # how many differ once the pairs' stored paths are set aside (Duplicate's step 4 rewrites those).
    def record_differences(source, copy)
      zones_before, faces_before = id_index(source)
      zones_after, faces_after = id_index(copy)
      store = PhComposer::Zones::Faces::FACE_STORE
      without_paths = lambda do |record|
        copied = JSON.parse(JSON.generate(record))
        (copied["adjacency"] || {}).each_value do |endpoint|
          endpoint.delete("zone_path") && endpoint.delete("entity_path") if endpoint.is_a?(Hash)
        end
        copied
      end
      shared = faces_before.keys & faces_after.keys
      differing = shared.reject { |id| store.read(faces_before[id][0]) == store.read(faces_after[id][0]) }
      { "zone_ids_equal" => zones_before.keys.sort == zones_after.keys.sort,
        "face_ids_equal" => faces_before.keys.sort == faces_after.keys.sort, "faces" => shared.length,
        "faces_differing" => differing.length,
        "faces_differing_beyond_paths" => differing.count do |id|
          without_paths.call(store.read(faces_before[id][0])) != without_paths.call(store.read(faces_after[id][0]))
        end }
    end

    def reading(entity)
      row = { "class" => entity.class.name, "name" => entity.name, "locked" => entity.locked?,
              "hidden" => entity.hidden?, "dictionaries" => S.digest_dictionaries(entity) }
      if entity.is_a?(Sketchup::Group)
        row["faces"] = entity.entities.grep(Sketchup::Face).map { |face| S.digest_dictionaries(face) }
                             .sort_by { |digest| JSON.generate(digest) }
      end
      row
    end

    def digests_without_mark(group)
      S.digest_dictionaries(group).reject { |name, _| name == S::MARK }
    end

    # ---------------------------------------------------------------- Switch and Delete (PLAN, "Switch")

    def switch(to)
      model = Sketchup.active_model
      close_all(model)
      model.start_operation("Spike Switch version", true)
      activate(model, to, version_id(to))
      committed = model.commit_operation
      { "committed" => committed, "state" => state(model) }
    end

    # The open after a Switch, its own entry: a Group is never opened in the operation that changed it.
    def open_active(model = Sketchup.active_model)
      group = versions(model).find { |version| version_id(version) == model.get_attribute(ACTIVE, "active") }
      model.active_path = [group]
      state(model)
    end

    def delete_version(group)
      model = Sketchup.active_model
      others = versions(model) - [group]
      return { "refused" => "the last version" } if others.empty?

      close_all(model) if Array(model.active_path).include?(group)
      model.start_operation("Spike Delete version", true)
      group.locked = false
      group.erase!
      activate(model, others.first, version_id(others.first))
      committed = model.commit_operation
      { "committed" => committed, "state" => state(model) }
    end

    # ---------------------------------------------------------------- the copy-watcher patch

    # The session's `container_added` for a version Group, for a root Group sharing a version's definition (a
    # native copy that arrived without its dictionaries), or for anything inside one, is dropped, so the copy
    # watchers never repair a version's copy. Every other host event passes.
    module DropVersionCopies
      def host_event(kind, *arguments)
        return super unless kind == :container_added && (reason = BuildingVersionsS1.drop?(arguments.first))

        BuildingVersionsS1.dropped << BuildingVersionsSpike.describe(arguments.first).merge("reason" => reason)
        nil
      end
    end

    def arm_copy_patch
      @dropped ||= []
      @armed = true
      PhComposer::ModelSession.prepend(DropVersionCopies) unless PhComposer::ModelSession < DropVersionCopies
      require_versions_fixture
      PhComposerVersionsFixture.install_repair_timer
      { "armed" => true }
    end

    def disarm_copy_patch
      @armed = false
      { "armed" => false, "dropped" => @dropped&.length }
    end

    # Why `entity` is a version's copy or inside one, or false.
    def drop?(entity)
      return false unless @armed && entity.respond_to?(:valid?) && entity.valid?
      return "version mark" if version?(entity)
      return "shares a version's definition" if shares_version_definition?(entity)
      return "inside a version" if inside_version?(entity)

      false
    end

    def shares_version_definition?(entity)
      (entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)) &&
        entity.definition.instances.any? { |instance| instance != entity && version?(instance) }
    end

    def inside_version?(entity)
      current = entity
      10.times do
        parent = current.parent
        return false unless parent.is_a?(Sketchup::ComponentDefinition)

        return true if parent.instances.any? { |instance| version?(instance) }

        current = parent.instances.first
        return false unless current
      end
      false
    end

    # What the patch dropped and what the copy watchers ran since the last read.
    def patch_report
      require_versions_fixture
      taken = (@dropped || []).dup
      @dropped&.clear
      { "dropped" => taken.length, "dropped_first" => taken.first(5),
        "repairs" => PhComposerVersionsFixture.repair_timings }
    end

    # ---------------------------------------------------------------- the native-copy finisher (BV-37)

    # Hears a Group added at the Model root. A version Group whose id another version already carries is a
    # native copy: it is finished in deferred work with Duplicate's steps 2 to 4, named as a copy, then hidden
    # and locked. Every arrival is logged with what it carried.
    class CopyFinisher < Sketchup::EntitiesObserver
      def onElementAdded(_entities, entity)
        BuildingVersionsS1.arrived(entity)
      end
    end

    # `transparent: true` joins the finish to the copy's own Undo entry instead of making one of its own.
    def arm_finisher(model = Sketchup.active_model, transparent: false)
      @finish_transparent = transparent
      @finished ||= []
      @finisher ||= CopyFinisher.new
      model.entities.remove_observer(@finisher)
      model.entities.add_observer(@finisher)
      { "armed" => true, "transparent" => transparent }
    end

    def disarm_finisher(model = Sketchup.active_model)
      model.entities.remove_observer(@finisher) if @finisher
      { "armed" => false }
    end

    def arrived(entity)
      return unless entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)

      row = { "at" => Time.now.strftime("%H:%M:%S.%L"), "arrived" => S.describe(entity),
              "id" => S.attempt { version_id(entity) },
              "shares_version_definition" => S.attempt { shares_version_definition?(entity) } }
      @finished << row
      UI.start_timer(0, false) { finish_copy(entity, row) }
    rescue StandardError => error
      @finished << { "arrival_error" => "#{error.class}: #{error.message[0, 120]}" }
    end

    def finish_copy(entity, row)
      require_versions_fixture
      return row["finish"] = "gone before the deferred pass" unless entity.valid?

      id = version_id(entity)
      same = versions.select { |group| version_id(group) == id }
      row["versions_with_id"] = same.length
      row["dictionaries_on_arrival"] = S.attempt { (entity.attribute_dictionaries || []).map(&:name).sort }
      unless id && same.length > 1
        reason = shares_version_definition?(entity) ? "shares a version's definition but carries no mark" : nil
        return row["finish"] = reason ? "not recognised by id: #{reason}" : "not a version copy"
      end

      source = (same - [entity]).first
      model = Sketchup.active_model
      new_id = "bv_spike_#{(Time.now.to_f * 1000).to_i.to_s(36)}"
      model.start_operation("Spike finish copied version", true, false, @finish_transparent == true)
      made = PhComposerVersionsFixture.make_unique_deep(entity)
      records = write_dictionaries(source, entity, new_id, "#{source.name} copy")
      pairs = rewrite_pairs(entity)
      entity.hidden = true
      entity.locked = true
      row["finish"] = { "committed" => model.commit_operation, "id" => new_id, "groups_made_unique" => made,
                        "records" => records, "pairs" => pairs, "pid" => entity.persistent_id }
    rescue StandardError => error
      model&.abort_operation
      row["finish"] = "raised #{error.class}: #{error.message[0, 160]}"
    end

    def finisher_report
      taken = (@finished || []).dup
      @finished&.clear
      taken
    end

    # ---------------------------------------------------------------- Scenes (BV-24)

    class FrameWatch
      def frameChange(from_page, to_page, percent_done)
        BuildingVersionsS1.frame_changed(from_page, to_page, percent_done)
      end
    end

    class PagesWatch < Sketchup::PagesObserver
      %w[onContentsModified onElementAdded onElementRemoved].each do |name|
        define_method(name) do |*args|
          BuildingVersionsS1.scene_log << { "event" => "pages.#{name}", "at" => Time.now.strftime("%H:%M:%S.%L"),
                                            "selected" => BuildingVersionsS1.selected_page_name(args.first) }
        end
      end
    end

    def scene_log
      @scene_log ||= []
    end

    def selected_page_name(pages)
      pages.respond_to?(:selected_page) ? pages.selected_page&.name : nil
    rescue StandardError
      nil
    end

    # Records every frameChange and PagesObserver call; with `correct`, the last frame queues a correction.
    # `transparent: false` makes the correction its own Undo entry instead of folding it into the previous one.
    def arm_scenes(correct: true, transparent: true, model: Sketchup.active_model)
      @correct = correct
      @transparent = transparent
      @frame_watch ||= FrameWatch.new
      Sketchup::Pages.remove_frame_change_observer(@frame_id) if @frame_id
      @frame_id = Sketchup::Pages.add_frame_change_observer(@frame_watch)
      @pages_watch ||= PagesWatch.new
      model.pages.remove_observer(@pages_watch)
      model.pages.add_observer(@pages_watch)
      { "frame_observer" => @frame_id, "correct" => correct, "transparent" => transparent }
    end

    def disarm_scenes(model = Sketchup.active_model)
      Sketchup::Pages.remove_frame_change_observer(@frame_id) if @frame_id
      @frame_id = nil
      model.pages.remove_observer(@pages_watch) if @pages_watch
      { "armed" => false }
    end

    def frame_changed(from_page, to_page, percent_done)
      scene_log << { "event" => "frameChange", "at" => Time.now.strftime("%H:%M:%S.%L"),
                     "from" => from_page&.name, "to" => to_page&.name, "percent_done" => percent_done }
      return unless @correct && percent_done.to_f >= 1.0

      UI.start_timer(0, false) { correct_visibility }
    rescue StandardError => error
      scene_log << { "event" => "frame_error", "error" => "#{error.class}: #{error.message[0, 120]}" }
    end

    # Version visibility applied again from the active mark, in a transparent operation unless armed otherwise,
    # only if a Scene changed it.
    def correct_visibility(model = Sketchup.active_model)
      before = state(model)
      return scene_log << { "event" => "correction", "needed" => false } if before["agree"]

      active = model.get_attribute(ACTIVE, "active")
      group = versions(model).find { |version| version_id(version) == active }
      model.start_operation("Spike Scene correction", true, false, @transparent != false)
      activate(model, group, active)
      committed = model.commit_operation
      scene_log << { "event" => "correction", "needed" => true, "committed" => committed,
                     "before" => before["versions"], "agree_after" => state(model)["agree"] }
    end

    def scene_report
      taken = scene_log.dup
      scene_log.clear
      taken
    end

    # Spike setup: one Scene per version with that version shown, and one saved without hidden objects.
    def add_scenes(model = Sketchup.active_model)
      made = versions(model).map do |group|
        switch(group)
        page = model.pages.add("Show #{group.name}")
        page.use_hidden_objects = true
        page.name
      end
      plain = model.pages.add("No hidden objects")
      plain.use_hidden_objects = false
      plain.use_hidden_geometry = false
      { "scenes" => made + [plain.name], "state" => state(model) }
    end

    # ---------------------------------------------------------------- lock-while-closed by the native open

    # Hears the native open and close of every version (double-click in, Escape out). With `relock`, a close
    # queues a transparent operation that locks the closed version again. Every call is logged.
    class OpenWatch < Sketchup::InstanceObserver
      def onOpen(instance)
        BuildingVersionsS1.opened(instance, :open)
      end

      def onClose(instance)
        BuildingVersionsS1.opened(instance, :close)
      end
    end

    def open_log
      @open_log ||= []
    end

    def arm_open_watch(relock: true, model: Sketchup.active_model)
      @relock = relock
      @open_watch ||= OpenWatch.new
      versions(model).each do |group|
        group.remove_observer(@open_watch)
        group.add_observer(@open_watch)
      end
      { "watching" => versions(model).length, "relock" => relock }
    end

    def opened(instance, what)
      row = { "event" => what.to_s, "at" => Time.now.strftime("%H:%M:%S.%L"),
              "pid" => S.attempt { instance.persistent_id }, "locked" => S.attempt { instance.locked? } }
      open_log << row
      return unless what == :close && @relock

      UI.start_timer(0, false) do
        model = Sketchup.active_model
        model.start_operation("Spike re-lock on close", true, false, true)
        instance.locked = true
        row["relocked"] = model.commit_operation
      end
    end

    def open_report
      taken = open_log.dup
      open_log.clear
      taken
    end

    # ---------------------------------------------------------------- the corner ticks (BV-43)

    class Ticks < Sketchup::Overlay
      attr_reader :draw_ms, :stamps
      attr_accessor :group

      def initialize
        super("phc.spike.version_ticks", "Version ticks spike", :description => "BV-S1 corner-tick prototype")
        @draw_ms = []
        @stamps = []
      end

      # Reads the Group's bounds each frame, as the overlay would, and draws three ticks at each corner of a
      # box 3% larger, with the version's name beside one corner.
      def draw(view)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @stamps << started
        return unless @group&.valid?

        bounds = @group.bounds
        margin = bounds.diagonal * 0.03
        min = bounds.min.offset([-margin, -margin, -margin])
        max = bounds.max.offset([margin, margin, margin])
        tick = bounds.diagonal * 0.04
        lines = []
        [min.x, max.x].product([min.y, max.y], [min.z, max.z]).each do |x, y, z|
          corner = Geom::Point3d.new(x, y, z)
          [[x == min.x ? tick : -tick, 0, 0], [0, y == min.y ? tick : -tick, 0],
           [0, 0, z == min.z ? tick : -tick]].each { |vector| lines << corner << corner.offset(vector) }
        end
        view.line_width = 2
        view.drawing_color = Sketchup::Color.new(0, 90, 200)
        view.draw(GL_LINES, lines)
        view.draw_text(view.screen_coords(Geom::Point3d.new(min.x, min.y, max.z)), @group.name.to_s,
                       :size => 12, :color => Sketchup::Color.new(0, 90, 200))
        @draw_ms << (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000.0
      end
    end

    def ticks(model = Sketchup.active_model)
      @ticks ||= Ticks.new.tap { |overlay| model.overlays.add(overlay) }
    end

    def show_ticks(on = true, model = Sketchup.active_model)
      overlay = ticks(model)
      overlay.group = versions(model).find { |group| !group.hidden? }
      overlay.enabled = on
      model.active_view.invalidate
      { "enabled" => overlay.enabled?, "group" => overlay.group&.name }
    end

    # Frame time with the ticks off, on, off, on over the same orbit, each frame forced by `view.refresh`.
    def measure_ticks(frames: 60, rounds: 2, model: Sketchup.active_model)
      overlay = ticks(model)
      overlay.group = versions(model).find { |group| !group.hidden? }
      view = model.active_view
      start_camera = view.camera
      results = { "off" => [], "on" => [] }
      overlay.draw_ms.clear
      rounds.times do
        %w[off on].each do |mode|
          overlay.enabled = mode == "on"
          results[mode].concat(orbit(view, overlay.group.bounds, frames))
        end
      end
      view.camera = start_camera
      overlay.enabled = false
      summary = results.transform_values do |values|
        { "frames" => values.length, "median_ms" => percentile(values, 50), "p95_ms" => percentile(values, 95) }
      end
      summary.merge("ruby_draw_median_ms" => percentile(overlay.draw_ms, 50),
                    "ruby_draw_p95_ms" => percentile(overlay.draw_ms, 95))
    end

    def orbit(view, bounds, frames)
      target = bounds.center
      radius = bounds.diagonal
      Array.new(frames) do |frame|
        angle = 2 * Math::PI * frame / frames
        eye = target.offset(Geom::Vector3d.new(Math.cos(angle) * radius, Math.sin(angle) * radius, radius * 0.6))
        view.camera = Sketchup::Camera.new(eye, target, Z_AXIS)
        started = clock
        view.refresh
        (clock - started) * 1000.0
      end
    end

    def percentile(values, rank)
      return nil if values.empty?

      sorted = values.sort
      sorted[((rank / 100.0) * (sorted.length - 1)).round].round(2)
    end

    # ---------------------------------------------------------------- hidden versions and snapping (check 5)

    # Points on the hidden versions' edges projected to the screen, then `View#inputpoint` and
    # `View#pick_helper` at each: what inference and selection return there.
    def probe_hidden(samples: 12, model: Sketchup.active_model)
      view = model.active_view
      hidden = versions(model).select(&:hidden?)
      return { "error" => "no hidden version" } if hidden.empty?

      group = hidden.first
      view.zoom(group)
      edges = []
      S.walk_groups(S.contents(group), []).each do |entity, _path|
        transform = world_transform(entity)
        S.contents(entity).grep(Sketchup::Edge).first(2).each do |edge|
          edges << edge.start.position.offset(edge.end.position - edge.start.position, edge.length / 2)
                       .transform(transform)
        end
        break if edges.length >= samples
      end
      rows = edges.first(samples).map do |point|
        screen = view.screen_coords(point)
        input = view.inputpoint(screen.x, screen.y)
        picker = view.pick_helper
        picked = picker.do_pick(screen.x, screen.y)
        best = picker.best_picked
        { "screen" => [screen.x.round, screen.y.round],
          "input" => { "edge" => input.edge&.persistent_id, "vertex" => input.vertex&.persistent_id,
                       "face" => input.face&.persistent_id, "dof" => input.degrees_of_freedom,
                       "instance_path" => input.instance_path&.to_a&.map(&:persistent_id) },
          "picked" => picked, "best" => best && S.describe(best),
          "best_in_hidden" => best && (best == group || inside_version?(best)) }
      end
      { "hidden_version" => group.persistent_id, "locked" => group.locked?, "points" => rows }
    end

    def world_transform(entity)
      transform = entity.transformation
      current = entity
      loop do
        parent = current.parent
        break unless parent.is_a?(Sketchup::ComponentDefinition) && (current = parent.instances.first)

        transform = current.transformation * transform
      end
      transform
    end

    # ---------------------------------------------------------------- the copy alone (reading 2)

    # The product reads a copy-alone comparison hashes: zones, faces with their pairs, spaces and units, each
    # row with every path and revision key removed, rows sorted. Written to snap-<label>-product.json.
    def product_projection(label)
      S.require_fixture_helpers
      client = AuthoringExample::Client.new
      reads = {
        "zones" => S.page(client, "ph_composer.zones.all", "zones"),
        "faces" => S.page(client, "ph_composer.zones.faces.all", "faces"),
        "spaces" => S.page(client, "ph_composer.spaces.all", "spaces"),
        "units" => S.page(client, "ph_composer.windows.units.all", "units")
      }.transform_values { |rows| rows.map { |row| strip_paths(row) }.sort_by { |row| JSON.generate(row) } }
      File.write(File.join(S::OUT, "snap-#{label}-product.json"), JSON.pretty_generate(reads))
      reads.transform_values { |rows| [rows.length, Digest::SHA256.hexdigest(JSON.generate(rows))[0, 16]] }
    end

    def strip_paths(value)
      case value
      when Hash then value.reject { |key, _| key.to_s.match?(PATH_KEYS) }.transform_values { |v| strip_paths(v) }
      when Array then value.map { |v| strip_paths(v) }
      else value
      end
    end

    # ---------------------------------------------------------------- the first Zone (check 14)

    # Wraps ModelOperation.perform: when armed, the operation named like Make Zone also groups the new Zone
    # in a Building Group before it commits.
    module FirstZoneWrapper
      def perform(model, name, transparent: false, &block)
        return super unless BuildingVersionsS1.wrap_first_zone? && name.to_s.match?(/zone/i)

        super(model, name, :transparent => transparent) do
          result = block.call
          BuildingVersionsS1.wrap_new_zones(model)
          result
        end
      end
    end

    def arm_first_zone_wrapper
      @wrap_first_zone = true
      PhComposer::ModelOperation.singleton_class.prepend(FirstZoneWrapper) unless
        PhComposer::ModelOperation.singleton_class < FirstZoneWrapper
      { "armed" => true }
    end

    def disarm_first_zone_wrapper
      @wrap_first_zone = false
      { "armed" => false }
    end

    def wrap_first_zone?
      @wrap_first_zone
    end

    def wrap_new_zones(model)
      zones = model.entities.grep(Sketchup::Group).select { |group| PhComposer::Zones::ZONE_STORE.marks?(group) }
      return if zones.empty?

      group = model.entities.add_group(zones)
      group.name = "Building"
      group.set_attribute(S::MARK, "id", "bv_first")
      model.set_attribute(ACTIVE, "active", "bv_first")
      @wrapped = group.persistent_id
    end

    # The same, as a transparent operation right after Make Zone.
    def wrap_root_zones_transparent(model = Sketchup.active_model)
      model.start_operation("Spike group first Zone", true, false, true)
      wrap_new_zones(model)
      { "committed" => model.commit_operation, "building" => @wrapped }
    end

    # ---------------------------------------------------------------- a line group into the Group (check 10)

    # BV-17's add_instance route for a line group linked at the root: place its definition in the Building
    # Group, write the instance dictionaries, erase the original, then write the name, in one operation.
    def adopt_line_group(line_group, building = versions.find { |group| !group.hidden? })
      model = Sketchup.active_model
      dictionaries = S.dictionaries_of(line_group)
      name = line_group.name
      before = { "pid" => line_group.persistent_id, "definition" => line_group.definition.persistent_id,
                 "children" => line_group.entities.map(&:persistent_id) }
      local = building.transformation.inverse * line_group.transformation
      model.start_operation("Spike adopt line group", true)
      placed = building.entities.add_instance(line_group.definition, local)
      dictionaries.each { |dictionary, pairs| pairs.each { |key, value| placed.set_attribute(dictionary, key, value) } }
      line_group.erase!
      placed.name = name
      committed = model.commit_operation
      { "committed" => committed, "before" => before,
        "after" => { "pid" => placed.persistent_id, "definition" => placed.definition.persistent_id,
                     "children" => placed.entities.map(&:persistent_id),
                     "dictionaries_equal" => S.dictionaries_of(placed) == dictionaries } }
    end
  end
end
