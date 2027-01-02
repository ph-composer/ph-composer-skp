# frozen_string_literal: true

require "json"
require_relative "../test_helper"
require_relative "../support/managed_zone_fixtures"

# Model-scoped SketchUp tag and tag-folder exclusion: storage, persistent-id identity across
# rename/delete/Undo, nested folder coverage, upward record-holder safety, outside-Zone scope,
# zero-read verification on excluded Groups, HBJSON extraction parity, export preflight warnings,
# Locate, and the Export suggestion scan.
class ExcludedTagsTest < PhComposerTestCase
  include ManagedZoneFixtures

  API = PhComposer::API
  ET = PhComposer::ExcludedTags

  class CountedEntities < Sketchup::Entities
    attr_reader :reads

    def self.allocate_persistent_id
      Sketchup::Entities.allocate_persistent_id
    end

    def each(&block)
      @reads = @reads.to_i + 1
      super
    end

    def to_a
      @reads = @reads.to_i + 1
      super
    end
  end

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @seq = 0
  end

  def query(name, params = {})
    outcome = API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", outcome.fetch("status"), "#{name} failed: #{outcome.inspect}"
    outcome.fetch("value")
  end

  def invoke(name, params = {})
    @seq += 1
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @seq, "expected_revision" => @session.revision })
  end

  def invoke!(name, params = {})
    outcome = invoke(name, params)
    assert_equal "completed", outcome.fetch("status"), "#{name} failed: #{outcome.inspect}"
    outcome.fetch("value")
  end

  def view(name, params = {})
    API.view(:context => @context, :name => name, :params => params)
  end

  def add_box(entities, x: 0.0, name: "Box")
    group = entities.add_group
    group.name = name
    low = [[x, 0, 0], [x + 100, 0, 0], [x + 100, 100, 0], [x, 100, 0]].map { |pt| Geom::Point3d.new(*pt) }
    high = low.map { |pt| Geom::Point3d.new(pt.x, pt.y, 100) }
    group.entities.add_face(low.reverse)
    group.entities.add_face(high)
    4.times { |i| group.entities.add_face([low[i], low[(i + 1) % 4], high[(i + 1) % 4], high[i]]) }
    group
  end

  def make_zone(group, name: "Living")
    invoke!("ph_composer.zones.make",
            { "parent_path" => [], "entity_ids" => [group.persistent_id], "name" => name })
  end

  def add_cad_group(entities, tag:, edges: 10, name: "First floor plan")
    group = entities.add_group
    group.name = name
    group.layer = tag
    edges.times do |i|
      group.entities.add_line(Geom::Point3d.new(i * 10, 0, 0), Geom::Point3d.new(i * 10, 5, 0))
    end
    group
  end

  # ------------------------------------------------------------------ defaults & tree

  def test_default_state_has_no_exclusions_and_excludes_untagged_from_tree
    folder = @model.layers.add_folder("00_CAD")
    plans = @model.layers.add("PLANS")
    folder.add_layer(plans)
    top_tag = @model.layers.add("BUILDING")
    add_cad_group(@model.entities, :tag => plans, :name => "Plan 1")
    add_cad_group(@model.entities, :tag => plans, :name => "Plan 2")
    add_cad_group(@model.entities, :tag => top_tag, :name => "Shell")

    summary = query("ph_composer.excluded_tags.get")
    assert_equal [], summary.fetch("entries")
    assert_equal({ "excluded_groups" => 0, "kept_groups" => 0 }, summary.fetch("totals"))
    assert_equal [], summary.fetch("kept")
    assert_equal false, summary.fetch("suggestion_dismissed")

    tree = query("ph_composer.excluded_tags.tags").fetch("tree")
    names = tree.map { |node| node.fetch("name") }
    assert_equal %w[00_CAD BUILDING], names
    refute_includes names, "Layer0"
    assert_equal 2, tree.first.fetch("group_count")
    assert_equal [{ "kind" => "tag", "persistent_id" => plans.persistent_id, "name" => "PLANS", "group_count" => 2 }],
                 tree.first.fetch("tags")
    assert_equal 1, tree.last.fetch("group_count")
  end

  def test_refuses_excluding_untagged_and_unknown_ids_and_duplicates
    untagged_id = @model.layers[0].persistent_id
    outcome = invoke("ph_composer.excluded_tags.set",
                     { "entries" => [{ "kind" => "tag", "persistent_id" => untagged_id }] })
    assert_equal "refused", outcome.fetch("status")
    assert_equal "validation.failed", outcome.fetch("code")

    unknown = invoke("ph_composer.excluded_tags.set",
                     { "entries" => [{ "kind" => "folder", "persistent_id" => 999_999_999 }] })
    assert_equal "refused", unknown.fetch("status")
    assert_equal "target.not_found", unknown.fetch("code")

    tag = @model.layers.add("PLANS")
    dup = invoke("ph_composer.excluded_tags.set",
                 { "entries" => [{ "kind" => "tag", "persistent_id" => tag.persistent_id },
                                 { "kind" => "tag", "persistent_id" => tag.persistent_id }] })
    assert_equal "refused", dup.fetch("status")
    assert_equal "validation.failed", dup.fetch("code")
  end

  # ------------------------------------------------------------------ folder coverage, rename, delete, Undo

  def test_folder_covers_nested_folders_and_tags_added_later_and_survives_rename_delete_and_undo
    folder = @model.layers.add_folder("00_CAD")
    sub = folder.add_folder("SUB")
    plans = @model.layers.add("PLANS")
    folder.add_layer(plans)
    details = @model.layers.add("DETAILS")
    sub.add_layer(details)

    g_plans = add_cad_group(@model.entities, :tag => plans, :name => "Plan 1")
    g_details = add_cad_group(@model.entities, :tag => details, :name => "Detail 1")

    # Setting both folder and a tag inside it normalizes down to just the folder.
    result = invoke!("ph_composer.excluded_tags.set",
                     { "entries" => [{ "kind" => "folder", "persistent_id" => folder.persistent_id },
                                     { "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    assert_equal 1, result.fetch("entries").length
    assert_equal "folder", result.fetch("entries").first.fetch("kind")
    assert_equal %w[PLANS DETAILS], result.fetch("entries").first.fetch("covered_tags")
    assert_equal({ "excluded_groups" => 2, "kept_groups" => 0 }, result.fetch("totals"))
    assert ET.skip?(@model, g_plans)
    assert ET.skip?(@model, g_details)

    # Tag added to the folder later is covered automatically.
    sections = @model.layers.add("SECTIONS")
    folder.add_layer(sections)
    g_sec = add_cad_group(@model.entities, :tag => sections, :name => "Section 1")
    assert ET.skip?(@model, g_sec)
    assert_equal %w[PLANS SECTIONS DETAILS],
                 query("ph_composer.excluded_tags.get").fetch("entries").first.fetch("covered_tags")

    # Renaming the folder changes nothing stored; live read reflects the new name and keeps skipping.
    folder.name = "DRAWINGS"
    renamed = query("ph_composer.excluded_tags.get").fetch("entries").first
    assert_equal ["DRAWINGS", "00_CAD", false], [renamed["name"], renamed["stored_name"], renamed["missing"]]
    assert ET.skip?(@model, g_plans)

    # Deleting the folder makes the row Missing (with stored_name) and stops excluding its tags.
    @model.layers.remove_folder(folder)
    after_delete = query("ph_composer.excluded_tags.get")
    deleted = after_delete.fetch("entries").first
    assert_equal [true, "00_CAD"], [deleted["missing"], deleted["name"]]
    assert_equal({ "excluded_groups" => 0, "kept_groups" => 0 }, after_delete.fetch("totals"))
    refute ET.skip?(@model, g_plans)

    # Removing the missing entry clears the list in one Undo step; Undo brings it back.
    invoke!("ph_composer.excluded_tags.set", { "entries" => [] })
    assert_empty query("ph_composer.excluded_tags.get").fetch("entries")
    assert @model.undo
    assert_equal 1, query("ph_composer.excluded_tags.get").fetch("entries").length
    assert @model.redo
    assert_empty query("ph_composer.excluded_tags.get").fetch("entries")
  end

  def test_set_preserves_kept_missing_entries_and_checks_expected_entries
    folder = @model.layers.add_folder("OLD_CAD")
    other = @model.layers.add("SECTIONS")
    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "folder", "persistent_id" => folder.persistent_id }] })
    @model.layers.remove_folder(folder)

    # Keeping the missing entry while adding a live tag works and preserves the stored name.
    res = invoke!("ph_composer.excluded_tags.set",
                  { "entries" => [{ "kind" => "folder", "persistent_id" => folder.persistent_id },
                                  { "kind" => "tag", "persistent_id" => other.persistent_id }] })
    assert_equal ["OLD_CAD", "SECTIONS"], res.fetch("entries").map { |row| row.fetch("name") }
    assert_equal [true, false], res.fetch("entries").map { |row| row.fetch("missing") }

    # Wrong expected_entries refuses target.changed.
    stale = invoke("ph_composer.excluded_tags.set",
                   { "entries" => [],
                     "expected_entries" => [{ "kind" => "tag", "persistent_id" => other.persistent_id }] })
    assert_equal "refused", stale.fetch("status")
    assert_equal "target.changed", stale.fetch("code")
  end

  # ------------------------------------------------------------------ safety, Zone scope, Shading, Underlays

  def seed_kept_holders_fixture
    folder = @model.layers.add_folder("00_CAD")
    plans = @model.layers.add("PLANS")
    sections = @model.layers.add("SECTIONS")
    folder.add_layer(plans)
    folder.add_layer(sections)

    clean_cad = add_cad_group(@model.entities, :tag => plans, :edges => 20, :name => "Clean plan")

    wrapper = @model.entities.add_group
    wrapper.name = "First floor plan"
    wrapper.layer = plans
    zone_group = add_box(wrapper.entities, :x => 0.0, :name => "Living")
    PhComposer::Zones::ZONE_STORE.write(
      zone_group,
      managed_zone_record(:model => @model, :id => "zon_111111111111", :name => "Living", :level => "Level 1")
    )

    shade_group = @model.entities.add_group
    shade_group.name = "Neighbor house"
    shade_group.layer = sections
    pts = [[0, 0, 0], [50, 0, 0], [50, 50, 0], [0, 50, 0]].map { |p| Geom::Point3d.new(*p) }
    shade_group.entities.add_face(pts)
    PhComposer::Shading::Mark::STORE.write(shade_group, { "schema_version" => 1 })

    underlay = add_cad_group(@model.entities, :tag => plans, :edges => 5, :name => "Marked plan")
    PhComposer::Underlays::Schema::STORE.write(underlay, {
      "schema_version" => 1, "id" => "und_111111111111", "kind" => "plan",
      "file_name" => nil, "source_sha256" => nil, "fit" => nil, "tag_persistent_id" => plans.persistent_id
    })

    [folder, clean_cad, wrapper, shade_group, underlay]
  end

  def test_recorded_holder_direct_and_nested_stays_read_exported_and_warned_with_locate
    folder, clean_cad, wrapper, shade_group, underlay = seed_kept_holders_fixture
    summary = invoke!("ph_composer.excluded_tags.set",
                      { "entries" => [{ "kind" => "folder", "persistent_id" => folder.persistent_id }] })

    assert ET.skip?(@model, clean_cad), "clean CAD drawing is excluded"
    refute ET.skip?(@model, wrapper), "Group holding a Zone stays read"
    refute ET.skip?(@model, shade_group), "marked Shading Group stays read"
    assert PhComposer::Records::EntityStore.skips_walk?(underlay)
    assert_equal({ "excluded_groups" => 1, "kept_groups" => 2 }, summary.fetch("totals"))
    assert_equal [
      "Zone Living is inside the Group First floor plan, on PLANS.",
      "Shading Neighbor house is on SECTIONS."
    ], summary.fetch("kept").map { |row| row.fetch("message") }
    assert_equal ["Living"], PhComposer::Zones::Occurrences.zones(@model).map { |z| z.record.fetch("name") }
    assert_equal 1, query("ph_composer.shading.list").fetch("components").length

    preflight = API.export_preflight(:context => @context).fetch("value").fetch("findings")
    et_findings = preflight.select { |row| row.fetch("code") == "excluded_tags.holder_kept" }
    assert_equal 2, et_findings.length
    assert(et_findings.all? { |row|
      row["blocks_export"] == false && row["section"] == "ph_composer.excluded_tags.preflight"
    })
    assert_equal [
      "Zone Living is inside the Group First floor plan, on PLANS. The tag is excluded, but this is still exported.",
      "Shading Neighbor house is on SECTIONS. The tag is excluded, but this is still exported."
    ], et_findings.map { |row| row.fetch("message") }

    loc_shade = view(et_findings.last["locate"]["name"], et_findings.last["locate"]["params"])
    assert_equal ["completed", true], [loc_shade["status"], loc_shade["value"]["selected"]]
    assert_includes @model.selection.to_a, shade_group
    loc_zone = view(et_findings.first["locate"]["name"], et_findings.first["locate"]["params"])
    assert_equal ["completed", false], [loc_zone["status"], loc_zone["value"]["selected"]]
    assert_equal "target.not_found", view("ph_composer.excluded_tags.locate", { "path" => [999_999] })["code"]

    sections = PhComposer::Snapshot.build(@context).fetch("sections")
    snap = sections.fetch("ph_composer.excluded_tags.summary").fetch("value")
    assert_equal({ "excluded_groups" => 1, "kept_groups" => 2 }, snap.fetch("totals"))
  end

  def test_container_watch_skips_excluded_group_and_rediscovers_when_tag_moves_out_of_folder
    folder = @model.layers.add_folder("00_CAD")
    plans = @model.layers.add("PLANS")
    folder.add_layer(plans)
    cad = add_cad_group(@model.entities, :tag => plans, :edges => 10, :name => "Plan")
    watch = PhComposer::ContainerWatch.for(@session)

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "folder", "persistent_id" => folder.persistent_id }] })
    watch.discover
    assert_empty cad.entities.instance_variable_get(:@observers), "excluded Group should not be observed"

    # Move PLANS out of 00_CAD: tag-tree change re-discovers and starts watching the Group.
    folder.remove_layer(plans)
    @session.host_event(:tags_changed)
    UI.run_timers
    refute_empty cad.entities.instance_variable_get(:@observers), "Group moved out of folder should be observed"
  end

  def test_nothing_inside_a_zone_is_ever_excluded_and_hbjson_matches_with_and_without_cad
    plans = @model.layers.add("PLANS")
    box = add_box(@model.entities, :x => 0.0, :name => "Room")
    # Put a plain nested Group on excluded tag PLANS INSIDE the Zone before making it a Zone.
    inner = box.entities.add_group
    inner.name = "Alcove"
    inner.layer = plans
    inner.entities.add_face([[200, 0, 0], [250, 0, 0], [250, 50, 0], [200, 50, 0]].map { |p| Geom::Point3d.new(*p) })
    make_zone(box, :name => "Room")

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })

    # The plain Group inside the Zone is NOT counted as excluded, NOT warned, and its Face IS read & exported.
    summary = query("ph_composer.excluded_tags.get")
    assert_equal({ "excluded_groups" => 0, "kept_groups" => 0 }, summary.fetch("totals"))
    assert_empty summary.fetch("kept")

    zone = PhComposer::Zones::Occurrences.zones(@model).first
    assert_equal 7, PhComposer::Zones::Occurrences.faces(zone).length

    doc_without_cad = JSON.generate(PhComposer::Export::Collection.build(@model, :run_id => "parity").document)

    # Now add a CAD drawing on PLANS beside the building and re-export: byte-for-byte identical.
    add_cad_group(@model.entities, :tag => plans, :edges => 50, :name => "Floor plan")
    doc_with_cad = JSON.generate(PhComposer::Export::Collection.build(@model, :run_id => "parity").document)
    assert_equal doc_without_cad, doc_with_cad
  end

  def test_upward_path_with_group_definitions_never_enumerates_excluded_group_entities
    plans = @model.layers.add("PLANS")
    box = add_box(@model.entities, :x => 0.0, :name => "Room")
    make_zone(box, :name => "Room")
    cad_entities = CountedEntities.new
    10.times { |i| cad_entities.add_line(Geom::Point3d.new(i * 10, 0, 0), Geom::Point3d.new(i * 10, 5, 0)) }
    cad = Sketchup::Group.new(995_001, cad_entities, {}, :name => "Huge plan")
    cad.layer = plans
    @model.entities << cad

    building = PhComposer::BuildingVersions.index(@model).first.entity
    bv_cad_entities = CountedEntities.new
    10.times { |i| bv_cad_entities.add_line(Geom::Point3d.new(i * 10, 10, 0), Geom::Point3d.new(i * 10, 15, 0)) }
    cad_in_bv = Sketchup::Group.new(995_002, bv_cad_entities, {}, :name => "BV plan")
    cad_in_bv.layer = plans
    building.entities << cad_in_bv

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })

    # Exercise the REAL Safety.each_definition_instance iterator using DefinitionList#group_definitions
    # (no stubbing of Safety), plus full public building_versions.duplicate.
    @model.definitions.group_definitions = [
      @model.entities.grep(Sketchup::Group).map(&:definition),
      building.entities.grep(Sketchup::Group).map(&:definition)
    ].flatten
    before_cad = cad_entities.reads.to_i
    before_bv = bv_cad_entities.reads.to_i

    ET.invalidate(@model)
    PhComposer::ContainerWatch.for(@session).discover
    assert ET.skip?(@model, cad)
    assert ET.skip?(@model, cad_in_bv)
    PhComposer::Zones::Occurrences.zones(@model)
    PhComposer::Export::Collection.build(@model, :run_id => "zero-read")
    invoke!("ph_composer.building_versions.duplicate", { "name" => "Copy B" })
    assert_equal before_cad, cad_entities.reads.to_i, "root excluded Group must never be enumerated"
    assert_equal before_bv, bv_cad_entities.reads.to_i, "BV excluded Group must never be enumerated"

    # Positive control: direct enumeration increments reads.
    cad_entities.each { |_| break }
    cad_entities.to_a
    assert_equal before_cad + 2, cad_entities.reads.to_i
  end

  def test_component_only_model_never_enumerates_excluded_component_entities
    plans = @model.layers.add("PLANS")
    comp_entities = CountedEntities.new
    10.times { |i| comp_entities.add_line(Geom::Point3d.new(i * 10, 0, 0), Geom::Point3d.new(i * 10, 5, 0)) }
    defn = Sketchup::ComponentDefinition.new(comp_entities, :name => "CadBlock")
    @model.definitions.instance_variable_get(:@values) << defn
    inst = Sketchup::ComponentInstance.new(995_100, defn, {}, :name => "CadBlock#1")
    inst.layer = plans
    @model.entities << inst

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    before = comp_entities.reads.to_i
    ET.invalidate(@model)
    assert ET.skip?(@model, inst)
    query("ph_composer.excluded_tags.get")
    PhComposer::Export::Collection.build(@model, :run_id => "comp-zero-read")
    assert_equal before, comp_entities.reads.to_i, "excluded ComponentInstance must not be enumerated"
  end

  # ------------------------------------------------------------------ Building Versions sharing

  def test_setting_is_shared_across_building_versions_and_does_not_copy_with_geometry
    plans = @model.layers.add("PLANS")
    box = add_box(@model.entities, :x => 0.0, :name => "Room")
    make_zone(box, :name => "Room")
    cad = add_cad_group(@model.entities, :tag => plans, :edges => 10, :name => "Plan")

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    assert ET.skip?(@model, cad)

    # Duplicate Building Version: setting remains shared across versions.
    invoke!("ph_composer.building_versions.duplicate", { "name" => "Option B" })
    assert_equal 1, query("ph_composer.excluded_tags.get").fetch("entries").length
    assert ET.skip?(@model, cad)
    # Neither Building Group holds the excluded_tags dictionary.
    PhComposer::BuildingVersions.index(@model).each do |entry|
      assert_nil entry.entity.get_attribute(ET::DICTIONARY, "record")
    end
  end

  # ------------------------------------------------------------------ suggestion & dismissal

  def test_suggestion_names_heavy_unexcluded_tags_and_dismissal_is_undoable
    plans = @model.layers.add("PLANS")
    small = @model.layers.add("FURNITURE")
    add_cad_group(@model.entities, :tag => plans, :edges => 120, :name => "Plan")
    add_cad_group(@model.entities, :tag => small, :edges => 20, :name => "Chair")

    # Test with a small threshold so offline unit tests stay instant.
    suggested = ET.suggest(@model, :threshold => 50)
    assert_equal false, suggested.fetch("dismissed")
    assert_equal 1, suggested.fetch("tags").length
    assert_equal "PLANS", suggested.fetch("tags").first.fetch("name")
    assert_equal 120, suggested.fetch("tags").first.fetch("edge_count")

    # Public query returns the 50,000 threshold shape cleanly.
    public_suggest = query("ph_composer.excluded_tags.suggest")
    assert_equal 50_000, public_suggest.fetch("threshold_edges")
    assert_equal false, public_suggest.fetch("dismissed")
    assert_equal [], public_suggest.fetch("tags")

    # Dismissing is its own Undo step; Undo brings suggestions back.
    dismiss = invoke!("ph_composer.excluded_tags.dismiss_suggestion", { "dismissed" => true })
    assert_equal true, dismiss.fetch("suggestion_dismissed")
    assert_equal true, query("ph_composer.excluded_tags.suggest").fetch("dismissed")
    assert_equal [], ET.suggest(@model, :threshold => 50).fetch("tags")

    assert @model.undo
    assert_equal false, query("ph_composer.excluded_tags.get").fetch("suggestion_dismissed")
    assert_equal 1, ET.suggest(@model, :threshold => 50).fetch("tags").length
  end

  def test_corrupted_stored_setting_refuses_record_unreadable_and_skips_nothing
    plans = @model.layers.add("PLANS")
    cad = add_cad_group(@model.entities, :tag => plans, :edges => 10, :name => "Plan")
    @model.set_attribute(ET::DICTIONARY, "record", "null")
    ET.invalidate(@model)

    refute ET.skip?(@model, cad), "corrupted setting skips nothing"
    outcome = API.query(:context => @context, :name => "ph_composer.excluded_tags.get", :params => {})
    assert_equal "refused", outcome.fetch("status")
    assert_equal "record.unreadable", outcome.fetch("code")

    findings = API.export_preflight(:context => @context).fetch("value").fetch("findings")
    bad = findings.find { |row| row.fetch("section") == "ph_composer.excluded_tags.preflight" }
    assert bad
    assert_equal "record.unreadable", bad.fetch("code")
    assert_equal true, bad.fetch("blocks_export")

    # Both write actions also refuse record.unreadable and preserve the corrupted value.
    assert_equal "record.unreadable", invoke("ph_composer.excluded_tags.set", { "entries" => [] }).fetch("code")
    assert_equal "record.unreadable",
                 invoke("ph_composer.excluded_tags.dismiss_suggestion", { "dismissed" => true }).fetch("code")
    assert_equal "null", @model.get_attribute(ET::DICTIONARY, "record")
  end

  # ------------------------------------------------------------------ review regression coverage

  def test_face_only_shading_mark_stays_kept_exported_and_clears_when_removed
    sections = @model.layers.add("SECTIONS")
    shade_group = @model.entities.add_group
    shade_group.name = "Porch roof"
    shade_group.layer = sections
    pts = [[0, 0, 0], [40, 0, 0], [40, 40, 0], [0, 40, 0]].map { |p| Geom::Point3d.new(*p) }
    face = shade_group.entities.add_face(pts)
    face.set_attribute("ph_composer.shading", "record", '{"schema_version":1}')

    summary = invoke!("ph_composer.excluded_tags.set",
                      { "entries" => [{ "kind" => "tag", "persistent_id" => sections.persistent_id }] })
    refute ET.skip?(@model, shade_group), "Group holding a Face Shading mark must stay read"
    assert_equal 1, summary.fetch("totals").fetch("kept_groups")
    assert_equal ["Shading Porch roof is on SECTIONS."], summary.fetch("kept").map { |r| r.fetch("message") }
    assert_equal 1, query("ph_composer.shading.list").fetch("components").length

    # Clearing the Face mark stops keeping the Group.
    PhComposer::Shading::Mark::STORE.delete(face)
    ET.invalidate(@model)
    assert ET.skip?(@model, shade_group)
    assert_empty query("ph_composer.excluded_tags.get").fetch("kept")

    # Marking a Face after exclusion keeps the Group immediately.
    PhComposer::Shading::Mark::STORE.write(face, { "schema_version" => 1 })
    refute ET.skip?(@model, shade_group)
    assert_equal 1, query("ph_composer.shading.list").fetch("components").length
  end

  def test_deeply_nested_holder_beyond_64_levels_is_still_kept
    plans = @model.layers.add("PLANS")
    outer = @model.entities.add_group
    outer.name = "Deep root"
    outer.layer = plans
    current = outer
    70.times do |i|
      child = current.entities.add_group
      child.name = "Level #{i}"
      current = child
    end
    PhComposer::Shading::Mark::STORE.write(current, { "schema_version" => 1 })

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    refute ET.skip?(@model, outer), "holder 70 levels deep must still keep its excluded ancestor"
  end

  def test_zone_ancestry_preserved_in_duplicate_entity_scope_and_context_children
    plans = @model.layers.add("PLANS")
    box = add_box(@model.entities, :x => 0.0, :name => "Room")
    inner = add_box(box.entities, :x => 10.0, :name => "Alcove")
    inner.solid_volume = 1000.0
    edge = inner.entities.add_line(Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(10, 0, 0))
    inner.layer = plans
    make_zone(box, :name => "Room")
    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })

    # ContextChildren reports solid: true inside a Zone even on an excluded tag.
    zone_path = PhComposer::Zones::Occurrences.zones(@model).first.path
    children = query("ph_composer.context.children", { "path" => zone_path }).fetch("children")
    alcove_row = children.find { |row| row.fetch("name") == "Alcove" }
    assert_equal true, alcove_row.fetch("solid")

    # EntityScope detects same-count geometry edits inside the plain Group inside the Zone.
    scope = PhComposer::Operations::EntityScope.new(zone_path)
    before = scope.capture(@model)
    edge.start.instance_variable_set(:@position, Geom::Point3d.new(5.0, 0, 0))
    refute scope.unchanged?(@model, before), "same-count geometry move inside Zone must invalidate EntityScope"

    # BuildingVersions.make_unique_deep separates a shared nested Group inside a Zone on an excluded tag.
    shared_copy = Sketchup::Group.new(999_001, inner.entities, {}, :name => "Shared")
    shared_copy.layer = plans
    assert_equal 2, inner.definition.instances.length
    PhComposer::BuildingVersions.make_unique_deep(PhComposer::BuildingVersions.index(@model).first.entity)
    assert_equal 1, inner.definition.instances.length
  end

  def test_shading_inventory_and_export_agree_for_unmarked_child_under_marked_group
    plans = @model.layers.add("PLANS")
    outer = @model.entities.add_group
    outer.name = "Canopy"
    PhComposer::Shading::Mark::STORE.write(outer, { "schema_version" => 1 })
    inner = outer.entities.add_group
    inner.name = "Blade"
    inner.layer = plans
    pts = [[0, 0, 0], [30, 0, 0], [30, 30, 0], [0, 30, 0]].map { |p| Geom::Point3d.new(*p) }
    inner.entities.add_face(pts)

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    assert_equal 1, query("ph_composer.shading.list").fetch("components").length
    doc = PhComposer::Export::Collection.build(@model, :run_id => "shade-parity").document
    assert_equal 1, doc.fetch("sections").fetch("ph_composer.shading.export.shades").fetch("records").length
  end

  def test_container_watch_observes_shared_child_when_second_placement_is_inside_zone
    plans = @model.layers.add("PLANS")
    box = add_box(@model.entities, :x => 0.0, :name => "Room")
    make_zone(box, :name => "Room")
    zone_entity = PhComposer::Zones::Occurrences.zones(@model).first.entity

    child = Sketchup::Group.new(998_002, Sketchup::Entities.new, {}, :name => "ExcludedChild")
    child.layer = plans
    shared_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([child]), :name => "SharedBlock")
    outside = Sketchup::ComponentInstance.new(998_003, shared_def)
    inside = Sketchup::ComponentInstance.new(998_004, shared_def)
    @model.entities << outside
    zone_entity.entities << inside

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    PhComposer::ContainerWatch.for(@session).discover
    refute_empty child.entities.instance_variable_get(:@observers)
  end

  def test_preflight_attributes_kept_holder_findings_to_excluded_tags_owner
    _, _, _, _shade, _underlay = seed_kept_holders_fixture
    folder = @model.layers.folders.first
    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "folder", "persistent_id" => folder.persistent_id }] })

    compact = API.export_preflight(:context => @context, :compact => true).fetch("value")
    et_owner = compact.fetch("by_owner").find { |row| row.fetch("owner") == "ph_composer.excluded_tags" }
    assert et_owner
    assert_equal [2, 0], [et_owner.fetch("findings"), et_owner.fetch("blocking")]

    filtered = API.export_preflight(:context => @context, :part => "findings",
                                    :owner => "ph_composer.excluded_tags").fetch("value")
    assert_equal 2, filtered.fetch("findings").length
  end

  def test_suggestion_skips_excluded_children_and_respects_shading_protection
    excluded = @model.layers.add("EXCLUDED")
    parent_tag = @model.layers.add("PARENT_TAG")
    child_tag = @model.layers.add("CHILD_TAG")
    shaded_child_tag = @model.layers.add("SHADED_CHILD")

    # Unexcluded parent whose only Edges live inside an already-excluded child.
    parent = @model.entities.add_group
    parent.layer = parent_tag
    add_cad_group(parent.entities, :tag => excluded, :edges => 80, :name => "SkippedChild")

    # Excluded plain wrapper kept for a nested Zone, beside an eligible unexcluded CAD sibling.
    kept_wrapper = @model.entities.add_group
    kept_wrapper.layer = excluded
    z_group = add_box(kept_wrapper.entities, :x => 0.0, :name => "SiblingZone")
    PhComposer::Zones::ZONE_STORE.write(
      z_group, managed_zone_record(:model => @model, :id => "zon_222222222222", :name => "SiblingZone")
    )
    add_cad_group(kept_wrapper.entities, :tag => child_tag, :edges => 80, :name => "HeavyChild")

    # Marked Shading Group protects its plain child, so its child is neither suggested nor counted excluded.
    shade = @model.entities.add_group
    PhComposer::Shading::Mark::STORE.write(shade, { "schema_version" => 1 })
    add_cad_group(shade.entities, :tag => shaded_child_tag, :edges => 80, :name => "ShadedBlade")

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => excluded.persistent_id }] })
    names = ET.suggest(@model, :threshold => 50).fetch("tags").map { |row| row.fetch("name") }
    assert_equal ["CHILD_TAG"], names

    # Excluding SHADED_CHILD still counts 0 excluded_groups for the child inside the marked Shading Group.
    res = invoke!("ph_composer.excluded_tags.set",
                  { "entries" => [{ "kind" => "tag", "persistent_id" => shaded_child_tag.persistent_id }] })
    assert_equal 0, res.fetch("totals").fetch("excluded_groups")
  end

  def test_empty_exclusions_skip_definition_scans_nested_kept_and_preserve_chosen_name
    # Empty exclusions never call Safety.analyze during summary.
    ET::Safety.stub(:analyze, ->(*_) { flunk("Safety.analyze should not run when nothing is excluded") }) do
      assert_equal({ "excluded_groups" => 0, "kept_groups" => 0 },
                   query("ph_composer.excluded_tags.get").fetch("totals"))
    end

    # Nested marked Shading Groups on excluded tags are both reported and counted.
    t1 = @model.layers.add("CAD_1")
    t2 = @model.layers.add("CAD_2")
    outer = @model.entities.add_group
    outer.name = "OuterShade"
    outer.layer = t1
    PhComposer::Shading::Mark::STORE.write(outer, { "schema_version" => 1 })
    inner = outer.entities.add_group
    inner.name = "InnerShade"
    inner.layer = t2
    PhComposer::Shading::Mark::STORE.write(inner, { "schema_version" => 1 })

    res = invoke!("ph_composer.excluded_tags.set",
                  { "entries" => [{ "kind" => "tag", "persistent_id" => t1.persistent_id },
                                  { "kind" => "tag", "persistent_id" => t2.persistent_id }] })
    assert_equal 2, res.fetch("totals").fetch("kept_groups")
    assert_equal ["Shading OuterShade is on CAD_1.", "Shading InnerShade is on CAD_2."],
                 res.fetch("kept").map { |row| row.fetch("message") }

    # Retained entry preserves its chosen name across rename and does not create a no-op Undo step.
    t1.name = "CAD_RENAMED"
    same = invoke!("ph_composer.excluded_tags.set",
                   { "entries" => [{ "kind" => "tag", "persistent_id" => t1.persistent_id },
                                   { "kind" => "tag", "persistent_id" => t2.persistent_id }] })
    assert_equal "CAD_1", same.fetch("entries").first.fetch("stored_name")
    assert_equal "CAD_RENAMED", same.fetch("entries").first.fetch("name")

    # Deleting a live excluded tag inside a SketchUp operation and Undoing restores it cleanly.
    @model.start_operation("Delete tag", true)
    @model.layers.remove(t1)
    @model.commit_operation
    assert_equal true, query("ph_composer.excluded_tags.get").fetch("entries").first.fetch("missing")
    assert @model.undo
    assert_equal false, query("ph_composer.excluded_tags.get").fetch("entries").first.fetch("missing")
  end

  def test_face_shading_survives_make_unique_folder_move_and_malformed_clean_index
    folder = @model.layers.add_folder("00_CAD")
    plans = @model.layers.add("PLANS")
    later = @model.layers.add("LATER")
    folder.add_layer(plans)
    pts = [[0, 0, 0], [30, 0, 0], [30, 30, 0], [0, 30, 0]].map { |p| Geom::Point3d.new(*p) }

    # Exclude 00_CAD first, then move a tag carrying a Face-only Shading Group into 00_CAD.
    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "folder", "persistent_id" => folder.persistent_id }] })
    g_later = @model.entities.add_group
    g_later.name = "MovedShade"
    g_later.layer = later
    face_later = g_later.entities.add_face(pts)
    face_later.set_attribute("ph_composer.shading", "record", '{"schema_version":1}')
    folder.add_layer(later)
    ET.clear_session_clean(@model)

    doc = PhComposer::Export::Collection.build(@model, :run_id => "folder-move").document
    assert_equal 1, doc.fetch("sections").fetch("ph_composer.shading.export.shades").fetch("records").length

    # Native Make Unique creates a new definition id; Shading Face still exports after session clear.
    copy = Sketchup::Group.new(996_001, g_later.entities, {}, :name => "CopiedShade")
    copy.layer = later
    @model.entities << copy
    copy.make_unique
    ET.clear_session_clean(@model)
    doc2 = PhComposer::Export::Collection.build(@model, :run_id => "make-unique").document
    assert_equal 2, doc2.fetch("sections").fetch("ph_composer.shading.export.shades").fetch("records").length

    # Malformed persisted clean index degrades conservatively and never drops Shades.
    @model.set_attribute(ET::DICTIONARY, ET::CLEAN_KEY, "not-json{")
    ET.clear_session_clean(@model)
    doc3 = PhComposer::Export::Collection.build(@model, :run_id => "bad-clean-key").document
    assert_equal 2, doc3.fetch("sections").fetch("ph_composer.shading.export.shades").fetch("records").length
  end

  def test_duplicate_separates_marked_shading_child_inside_excluded_wrapper_and_refuses_nested_underlay
    plans = @model.layers.add("PLANS")
    box = add_box(@model.entities, :x => 0.0, :name => "Room")
    make_zone(box, :name => "Room")
    building = PhComposer::BuildingVersions.index(@model).first.entity

    wrapper = building.entities.add_group
    wrapper.name = "Wrapper"
    wrapper.layer = plans
    shade = wrapper.entities.add_group
    shade.name = "InnerShade"
    shade.layer = plans
    pts = [[0, 0, 0], [20, 0, 0], [20, 20, 0], [0, 20, 0]].map { |p| Geom::Point3d.new(*p) }
    shade.entities.add_face(pts)
    PhComposer::Shading::Mark::STORE.write(shade, { "schema_version" => 1 })

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    invoke!("ph_composer.building_versions.duplicate", { "name" => "Option B" })

    # Both versions have distinct definitions for the nested marked Shading Group.
    assert_equal 1, shade.definition.instances.length

    # An Underlay nested beneath an excluded wrapper inside a Building Group still refuses Duplicate.
    underlay = wrapper.entities.add_group
    underlay.name = "NestedUnderlay"
    PhComposer::Underlays::Schema::STORE.write(underlay, {
      "schema_version" => 1, "id" => "und_222222222222", "kind" => "plan",
      "file_name" => nil, "source_sha256" => nil, "fit" => nil, "tag_persistent_id" => plans.persistent_id
    })
    source_id = PhComposer::BuildingVersions.index(@model).find { |entry| entry.entity.equal?(building) }.id
    refused = invoke("ph_composer.building_versions.duplicate", { "name" => "Option C", "source_id" => source_id })
    assert_equal "refused", refused.fetch("status")
    assert_equal "validation.failed", refused.fetch("code")
  end

  def test_deleted_face_mark_retires_scanning_and_preview_apply_does_not_rescan
    plans = @model.layers.add("PLANS")
    pts = [[0, 0, 0], [20, 0, 0], [20, 20, 0], [0, 20, 0]].map { |p| Geom::Point3d.new(*p) }
    counted = CountedEntities.new
    face = counted.add_face(pts)
    PhComposer::Shading::Mark::STORE.write(face, { "schema_version" => 1 })
    grp = Sketchup::Group.new(996_100, counted, {}, :name => "OnceMarked")
    grp.layer = plans
    @model.entities << grp
    @model.definitions.group_definitions = [grp.definition]

    # Preview followed by apply verifies a clean group at most once.
    clean_counted = CountedEntities.new
    clean_counted.add_line(Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(10, 0, 0))
    clean_grp = Sketchup::Group.new(996_101, clean_counted, {}, :name => "CleanPreview")
    clean_grp.layer = plans
    @model.entities << clean_grp
    @model.definitions.group_definitions = [grp.definition, clean_grp.definition]

    preview_before = clean_counted.reads.to_i
    API.preview(:context => @context, :name => "ph_composer.excluded_tags.set",
                :params => { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    after_preview = clean_counted.reads.to_i
    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    assert_equal after_preview, clean_counted.reads.to_i, "apply must reuse preview verified-clean cache"
    assert_operator after_preview, :<=, preview_before + 1

    # Delete the Face mark, verify once, then repeated summaries and exports perform 0 further scans.
    PhComposer::Shading::Mark::STORE.delete(face)
    ET.invalidate(@model)
    query("ph_composer.excluded_tags.get")
    after_retire = counted.reads.to_i
    3.times { query("ph_composer.excluded_tags.get") }
    2.times { PhComposer::Export::Collection.build(@model, :run_id => "post-delete") }
    assert_equal after_retire, counted.reads.to_i, "now-clean Group must not be rescanned"
  end

  def test_missing_child_id_in_clean_signature_rechecks_and_keeps_nested_face_shade
    plans = @model.layers.add("PLANS")
    outer = @model.entities.add_group
    outer.name = "Outer"
    outer.layer = plans
    inner = outer.entities.add_group
    inner.name = "InnerShade"
    pts = [[0, 0, 0], [20, 0, 0], [20, 20, 0], [0, 20, 0]].map { |p| Geom::Point3d.new(*p) }
    face = inner.entities.add_face(pts)
    face.set_attribute("ph_composer.shading", "record", '{"schema_version":1}')

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    # Corrupt the persisted signature with an unresolved child definition id while keeping count/guid valid.
    bad_sig = { outer.definition.persistent_id.to_s => [outer.entities.length, outer.definition.guid, [999_888_777]] }
    @model.set_attribute(ET::DICTIONARY, ET::CLEAN_KEY, JSON.generate(bad_sig))
    ET.clear_session_clean(@model)

    doc = PhComposer::Export::Collection.build(@model, :run_id => "stale-child-id").document
    assert_equal 1, doc.fetch("sections").fetch("ph_composer.shading.export.shades").fetch("records").length
  end

  def test_duplicate_separates_only_excluded_wrapper_child_when_element_added_is_deferred
    plans = @model.layers.add("PLANS")
    box = add_box(@model.entities, :x => 0.0, :name => "Room")
    make_zone(box, :name => "Room")
    building = PhComposer::BuildingVersions.index(@model).first.entity
    zone_group = building.entities.grep(Sketchup::Group).first

    wrapper = building.entities.add_group
    wrapper.name = "OnlyWrapper"
    wrapper.layer = plans
    building.entities.delete(zone_group)
    wrapper.entities << zone_group
    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    # Warm the excluded-tags cache before Duplicate.
    refute ET.skip?(@model, wrapper)

    # Simulate delayed native onElementAdded during Group#copy.
    watch = PhComposer::ContainerWatch.for(@session)
    watch.stub(:element_added, ->(_entity) {}) do
      invoke!("ph_composer.building_versions.duplicate", { "name" => "Deferred Copy" })
    end
    assert_equal 1, wrapper.definition.instances.length, "copied excluded wrapper must be unique"
  end

  def test_interleaved_previews_keep_stable_proposal_digest_and_verify_shared_def_once
    tag_a = @model.layers.add("TAG_A")
    tag_b = @model.layers.add("TAG_B")
    add_cad_group(@model.entities, :tag => tag_a, :edges => 5, :name => "A")
    add_cad_group(@model.entities, :tag => tag_b, :edges => 5, :name => "B")

    params_a = { "entries" => [{ "kind" => "tag", "persistent_id" => tag_a.persistent_id }] }
    params_b = { "entries" => [{ "kind" => "tag", "persistent_id" => tag_b.persistent_id }] }
    d1 = API.preview(:context => @context, :name => "ph_composer.excluded_tags.set",
                     :params => params_a).fetch("proposal_digest")
    API.preview(:context => @context, :name => "ph_composer.excluded_tags.set", :params => params_b)
    d2 = API.preview(:context => @context, :name => "ph_composer.excluded_tags.set",
                     :params => params_a).fetch("proposal_digest")
    assert_equal d1, d2

    @seq += 1
    applied = API.invoke(:context => @context, :name => "ph_composer.excluded_tags.set", :params => params_a,
                         :request => { "sequence" => @seq, "expected_revision" => @session.revision,
                                       "proposal_digest" => d1 })
    assert_equal "completed", applied.fetch("status")

    # Shared component with a marked Face placed 6 times is verified once in verify_clean_definitions.
    tag_c = @model.layers.add("TAG_C")
    counted = CountedEntities.new
    pts = [[0, 0, 0], [10, 0, 0], [10, 10, 0], [0, 10, 0]].map { |p| Geom::Point3d.new(*p) }
    face = counted.add_face(pts)
    face.set_attribute("ph_composer.shading", "record", '{"schema_version":1}')
    defn = Sketchup::ComponentDefinition.new(counted, :name => "SharedShade")
    @model.definitions.instance_variable_get(:@values) << defn
    6.times do |i|
      inst = Sketchup::ComponentInstance.new(997_000 + i, defn, {}, :name => "S#{i}")
      inst.layer = tag_c
      @model.entities << inst
    end
    before = counted.reads.to_i
    ET::Safety.verify_clean_definitions(@model, ET::Tree.index(@model), { tag_c.persistent_id => true })
    assert_equal before + 1, counted.reads.to_i
  end

  def test_suggestion_excludes_loose_face_shading_group_and_duplicate_skips_kept_rebuild_for_untagged
    heavy = @model.layers.add("HEAVY_SHADE")
    grp = add_cad_group(@model.entities, :tag => heavy, :edges => 80, :name => "ShadedCad")
    pts = [[0, 0, 0], [20, 0, 0], [20, 20, 0], [0, 20, 0]].map { |p| Geom::Point3d.new(*p) }
    face = grp.entities.add_face(pts)
    PhComposer::Shading::Mark::STORE.write(face, { "schema_version" => 1 })
    assert_empty ET.suggest(@model, :threshold => 50).fetch("tags")

    # Untagged siblings inside make_unique_deep never rebuild kept_object_ids when an unrelated tag is excluded.
    plans = @model.layers.add("PLANS")
    box = add_box(@model.entities, :x => 0.0, :name => "Room")
    make_zone(box, :name => "Room")
    building = PhComposer::BuildingVersions.index(@model).first.entity
    5.times { |i| add_box(building.entities, :x => (i + 1) * 200.0, :name => "Plain #{i}") }
    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })

    kept_calls = 0
    orig = ET::Safety.method(:kept_object_ids)
    spy = lambda do |*args, **kwargs|
      kept_calls += 1
      orig.call(*args, **kwargs)
    end
    tree_calls = 0
    orig_tree = ET::Tree.method(:index)
    tree_spy = lambda do |*args, **kwargs|
      tree_calls += 1
      orig_tree.call(*args, **kwargs)
    end
    copied_building = building.copy
    ET::Safety.stub(:kept_object_ids, spy) do
      ET::Tree.stub(:index, tree_spy) do
        PhComposer::BuildingVersions.make_unique_deep(copied_building)
      end
    end
    assert_equal 0, kept_calls
    assert_operator tree_calls, :<=, 1, "Tree.index must not rebuild on every shared child"
  end

  def test_replaced_child_definition_still_live_elsewhere_keeps_marked_face_shade
    plans = @model.layers.add("PLANS")
    outer = @model.entities.add_group
    outer.name = "Outer"
    outer.layer = plans
    pts = [[0, 0, 0], [20, 0, 0], [20, 20, 0], [0, 20, 0]].map { |p| Geom::Point3d.new(*p) }
    shared_child = outer.entities.add_group
    shared_child.name = "SharedChild"
    shared_child.entities.add_face(pts)
    # Keep another placement of the original child definition alive at root.
    other = Sketchup::Group.new(997_500, shared_child.entities, {}, :name => "OtherPlacement")
    @model.entities << other

    invoke!("ph_composer.excluded_tags.set",
            { "entries" => [{ "kind" => "tag", "persistent_id" => plans.persistent_id }] })
    assert ET.skip?(@model, outer)

    # Make the nested child unique while the old definition stays alive elsewhere, then mark its Face.
    shared_child.make_unique
    face = shared_child.entities.grep(Sketchup::Face).first
    PhComposer::Shading::Mark::STORE.write(face, { "schema_version" => 1 })
    @session.reread_containers

    refute ET.skip?(@model, outer), "parent must detect replaced child definition and keep the Shade"
    doc = PhComposer::Export::Collection.build(@model, :run_id => "replaced-live-child").document
    assert_equal 1, doc.fetch("sections").fetch("ph_composer.shading.export.shades").fetch("records").length
  end

  def test_suggestion_retains_same_tag_cad_child_under_loose_face_holder_and_memoizes_shared_subtrees
    cad_tag = @model.layers.add("CAD_MIXED")
    parent = @model.entities.add_group
    parent.name = "HolderParent"
    parent.layer = cad_tag
    pts = [[0, 0, 0], [20, 0, 0], [20, 20, 0], [0, 20, 0]].map { |p| Geom::Point3d.new(*p) }
    face = parent.entities.add_face(pts)
    PhComposer::Shading::Mark::STORE.write(face, { "schema_version" => 1 })
    add_cad_group(parent.entities, :tag => cad_tag, :edges => 80, :name => "EligibleChild")

    suggested = ET.suggest(@model, :threshold => 50).fetch("tags")
    assert_equal 1, suggested.length
    assert_equal ["CAD_MIXED", 1, 80],
                 [suggested.first["name"], suggested.first["group_count"], suggested.first["edge_count"]]
  end

  def test_suggestion_memoizes_shared_component_subtrees_across_placements
    rep_tag = @model.layers.add("REPEATED")
    comp_entities = Sketchup::Entities.new
    10.times do |i|
      sub = Sketchup::Group.new(998_100 + i, Sketchup::Entities.new, {}, :name => "Sub#{i}")
      10.times { |j| sub.entities.add_line(Geom::Point3d.new(j, 0, 0), Geom::Point3d.new(j, 1, 0)) }
      comp_entities << sub
    end
    comp_def = Sketchup::ComponentDefinition.new(comp_entities, :name => "RepeatedCad")
    @model.definitions.instance_variable_get(:@values) << comp_def
    15.times do |i|
      inst = Sketchup::ComponentInstance.new(998_200 + i, comp_def, {}, :name => "Rep#{i}")
      inst.layer = rep_tag
      @model.entities << inst
    end
    calls = 0
    orig = ET::Safety.method(:excluded_and_skipped?)
    spy = lambda do |*args|
      calls += 1
      orig.call(*args)
    end
    ET::Safety.stub(:excluded_and_skipped?, spy) do
      rows = ET.suggest(@model, :threshold => 50).fetch("tags")
      rep_row = rows.find { |r| r["name"] == "REPEATED" }
      assert_equal [15, 100], [rep_row["group_count"], rep_row["edge_count"]]
    end
    assert_operator calls, :<, 50, "memoized subtree must not revisit 10 children x 15 placements"
  end

  def test_shared_child_protected_through_another_placement_is_neither_suggested_nor_counted_excluded
    cad_tag = @model.layers.add("SHARED_CAD")
    box = add_box(@model.entities, :x => 0.0, :name => "Room")
    make_zone(box, :name => "Room")
    zone_entity = PhComposer::Zones::Occurrences.zones(@model).first.entity

    comp_entities = Sketchup::Entities.new
    pts = [[0, 0, 0], [10, 0, 0], [10, 10, 0], [0, 10, 0]].map { |p| Geom::Point3d.new(*p) }
    face = comp_entities.add_face(pts)
    face.set_attribute("ph_composer.shading", "record", '{"schema_version":1}')
    child_entities = Sketchup::Entities.new
    80.times { |i| child_entities.add_line(Geom::Point3d.new(i, 0, 0), Geom::Point3d.new(i, 1, 0)) }
    child = Sketchup::Group.new(998_500, child_entities, {}, :name => "SharedChild")
    child.layer = cad_tag
    comp_entities << child
    defn = Sketchup::ComponentDefinition.new(comp_entities, :name => "MixedShared")
    @model.definitions.instance_variable_get(:@values) << defn

    outside = Sketchup::ComponentInstance.new(998_501, defn, {}, :name => "Outside")
    outside.layer = cad_tag
    inside = Sketchup::ComponentInstance.new(998_502, defn, {}, :name => "Inside")
    @model.entities << outside
    zone_entity.entities << inside

    assert_empty ET.suggest(@model, :threshold => 50).fetch("tags")
    res = invoke!("ph_composer.excluded_tags.set",
                  { "entries" => [{ "kind" => "tag", "persistent_id" => cad_tag.persistent_id }] })
    assert_equal 0, res.fetch("totals").fetch("excluded_groups")
  end
end
