# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require_relative "support/construction_export_fixtures"
require_relative "support/managed_zone_fixtures"
require_relative "support/space_fixtures"
require_relative "support/window_record_fixtures"

# Two-version identical-identity parity and one-version vs. root HBJSON export parity.
class BuildingVersionsParityTest < PhComposerTestCase
  include ConstructionExportFixtures
  include ManagedZoneFixtures
  include SpaceFixtures
  include WindowRecordFixtures

  BV = PhComposer::BuildingVersions
  Scope = PhComposer::Scope
  INCHES = 1.0 / 0.0254
  UUID_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
  PATH_ID_PATTERN = /\A(?:duct|duct_seg|pipe|pipe_seg|tb)_[0-9a-f]+\z/
  PYTHON_EXPORT = <<~PY
    import sys
    from ph_composer_translation.entry import export_json
    print(export_json(sys.stdin.read()))
  PY

  def setup
    super
    PhComposer.compose
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = PhComposer::API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_two_version_identical_ids_are_isolated_across_reads_and_preflight
    fixture = seed_two_version_identical_building

    assert_active_tables_isolated
    assert_preflight_isolated(fixture)
    assert_named_version_reads(fixture)
  end

  def test_two_version_identical_ids_isolate_references_watches_type_edits_and_wrappers
    fixture = seed_two_version_identical_building

    assert_reference_homes(fixture)
    assert_watches_and_segment_uniqueness(fixture)
    assert_model_window_type_update_reaches_both_versions(fixture)
    assert_wrapper_and_component_version_resolution(fixture)
  end

  def test_one_version_model_exports_exact_hbjson_of_same_building_at_root
    seed_root_building_for_parity
    root_extraction = PhComposer::Export::Collection.build(@model, :run_id => "parity-root")
    assert_empty root_extraction.findings.select { |row| row["blocks_export"] }
    root_result = translate_hbjson(root_extraction.document)
    assert root_result.dig("summary", "publishable"), root_result.inspect
    root_hbjson = JSON.parse(root_result.dig("canonical_model", "hbjson"))

    wrap_root_building_into_one_version!("bvr_111111111111", "Base Version")

    ver_extraction = PhComposer::Export::Collection.build(Scope.active(@model), :run_id => "parity-version")
    assert_empty ver_extraction.findings.select { |row| row["blocks_export"] }
    ver_result = translate_hbjson(ver_extraction.document)
    assert ver_result.dig("summary", "publishable"), ver_result.inspect
    ver_hbjson = JSON.parse(ver_result.dig("canonical_model", "hbjson"))

    assert_equal strip_path_ids(root_extraction.document.fetch("sections")),
                 strip_path_ids(ver_extraction.document.fetch("sections"))
    assert_equal canonicalize_hbjson(root_hbjson), canonicalize_hbjson(ver_hbjson)
  end

  private

  def assert_active_tables_isolated
    v1_queries = query_all_tables
    assert_equal %w[zon_AAAAAAAAAAAA], v1_queries[:zones].map { |row| row.fetch("id") }
    assert_equal ["Zone v1"], v1_queries[:zones].map { |row| row.dig("values", "name") }
    assert v1_queries[:zones].none? { |row| row.fetch("copied", false) }
    assert_equal %w[SegA], v1_queries[:segments].map { |row| row.dig("values", "name") }
    assert_equal %w[spc_AAAAAAAAAAAA], v1_queries[:spaces].map { |row| row.fetch("id") }
    assert v1_queries[:spaces].none? { |row| row.fetch("copied", false) }
    assert_equal %w[wun_AAAAAAAAAAAA], v1_queries[:units].map { |row| row.fetch("id") }
    assert v1_queries[:units].none? { |row| row.fetch("copied", false) }
    assert_equal %w[vnt_AAAAAAAAAAAA], v1_queries[:ventilators].map { |row| row.fetch("id") }
    assert_equal %w[hws_AAAAAAAAAAAA], v1_queries[:hws].map { |row| row.fetch("id") }
    assert_equal %w[hou_AAAAAAAAAAAA], v1_queries[:hous].map { |row| row.fetch("id") }
    assert_equal 1, v1_queries[:tb_runs].length
    assert_equal 1, v1_queries[:pipe_systems].length
    assert_equal 1, v1_queries[:duct_vents].length
    assert_equal ["Neighbor Shade", "V1 Shade"], v1_queries[:shading_components].sort
  end

  def assert_preflight_isolated(fixture)
    findings = PhComposer::Export.preflight_findings(@session)
    blocking = findings.select { |row|
      row.fetch("blocks_export") && row.fetch("section") != "ph_composer.certification"
    }
    assert_empty blocking, "Expected no blocking duplicate-ID findings in active version: #{blocking.inspect}"

    v2_scope = Scope.version(@model, fixture.fetch(:v2_id))
    assert v2_scope.writable?
    v2_findings = PhComposer::Export.preflight_findings(@session, :scope => v2_scope)
    v2_blocking = v2_findings.select do |row|
      row.fetch("blocks_export") && row.fetch("section") != "ph_composer.certification"
    end
    assert_empty v2_blocking, "Expected no blocking findings in v2: #{v2_blocking.inspect}"
  end

  def assert_named_version_reads(fixture)
    v2_scope = Scope.version(@model, fixture.fetch(:v2_id))
    v2_req = PhComposer::HandlerRequest.for(@session, :owner => "ph_composer.zones", :name => "probe.v2",
                                                      :scope => v2_scope)
    assert_equal ["Zone v2"],
                 PhComposer::Zones.list(v2_req).fetch("zones").map { |row| row.dig("values", "name") }
    v2_shading = PhComposer::Shading::Inventory.list(v2_req.with(:owner => "ph_composer.shading"))
                                               .fetch("components")
                                               .map { |row| row.fetch("display_name") }.sort
    assert_equal ["Neighbor Shade", "V2 Shade"], v2_shading
    exp_findings = PhComposer::Export::Collection.build(v2_scope, :run_id => "v2-check").findings
    assert_empty exp_findings.select { |f| f["blocks_export"] && f.fetch("section") != "ph_composer.certification" }
  end

  def assert_reference_homes(fixture)
    engine_v1 = PhComposer::Records::Engine.new(Scope.active(@model), PhComposer::Registry.current.catalog)
    wnt_refs = engine_v1.incoming_references(PhComposer::Windows::Types::KIND.id, fixture.fetch(:wnt_id))
    assert_equal 2, wnt_refs.count { |ref| ref.kind == PhComposer::Windows::Units::TARGET.id }
    assert_equal %w[bvr_111111111111 bvr_222222222222], wnt_refs.map(&:version_id).sort

    seg_refs = engine_v1.incoming_references(PhComposer::Zones::Options::SEGMENT_KIND, fixture.fetch(:seg_id))
    assert_equal [[fixture.fetch(:v1_group).persistent_id, fixture.fetch(:v1_zone).persistent_id]],
                 seg_refs.select { |ref| ref.kind == PhComposer::Zones::REFERENCE_KIND }.map(&:key)
  end

  def assert_watches_and_segment_uniqueness(fixture)
    zone_copy_watch = @session.feature_state(:zones_copy_watch)
    assert_empty zone_copy_watch.send(:copies, [fixture.fetch(:v1_zone).persistent_id])
    space_copy_watch = @session.feature_state(:spaces_copy_watch)
    assert_empty space_copy_watch.send(:copies, [fixture.fetch(:v1_space).persistent_id])

    dup_seg = invoke("ph_composer.zones.options.create",
                     "collection" => "building_segment",
                     "values" => { "name" => "SegA", "colour" => "#654321" })
    assert_equal "refused", dup_seg.fetch("status")
    assert_equal "zone.option_duplicate", dup_seg.fetch("code")
  end

  def assert_model_window_type_update_reaches_both_versions(fixture)
    type_update = invoke("ph_composer.windows.types.update",
                         "id" => fixture.fetch(:wnt_id),
                         "values" => { "name" => "Updated Triple" },
                         "expected_values" => { "name" => fixture.fetch(:wnt_record).fetch("name") })
    assert_equal "completed", type_update.fetch("status"), type_update.inspect
    assert_equal 2, PhComposer::Windows::Units::Occurrences.all(Scope.file(@model)).length
  end

  def assert_wrapper_and_component_version_resolution(fixture)
    wrapper = Sketchup::Group.new(95_001, Sketchup::Entities.new([fixture.fetch(:v1_group)]), {}, :name => "Wrapper")
    @model.entities.delete(fixture.fetch(:v1_group))
    @model.entities << wrapper
    wrapped_scope = Scope.active(@model)
    assert_equal :group, wrapped_scope.state
    assert_equal [95_001, fixture.fetch(:v1_group).persistent_id, fixture.fetch(:v1_zone).persistent_id],
                 PhComposer::Zones::Occurrences.zones(wrapped_scope).first.path

    comp_def = Sketchup::ComponentDefinition.new(Sketchup::Entities.new, :name => "AsComp")
    comp_ver = Sketchup::ComponentInstance.new(96_001, comp_def, version_dicts("bvr_333333333333", "AsComp"))
    @model.entities << comp_ver
    write_model_state(fixture.fetch(:v1_id), [fixture.fetch(:v1_id), fixture.fetch(:v2_id), "bvr_333333333333"])
    comp_scope = Scope.version(@model, "bvr_333333333333")
    assert_equal :component, comp_scope.state
    refute comp_scope.writable?
  end

  def query_all_tables
    zones = query_value("ph_composer.zones.list").fetch("zones")
    options = query_value("ph_composer.zones.options.all")
    spaces = query_value("ph_composer.spaces.list").fetch("spaces")
    units = query_value("ph_composer.windows.units.list").fetch("units")
    vnts = query_value("ph_composer.mechanical.ventilators.all").fetch("records")
    hws = query_value("ph_composer.mechanical.hot_water_systems.all").fetch("records")
    hous = query_value("ph_composer.mechanical.heat_pumps.outdoor_units.all").fetch("records")
    tb_runs = query_value("ph_composer.thermal_bridges.schedule.list").fetch("runs")
    pipe_systems = query_value("ph_composer.piping.systems").fetch("systems")
    duct_vents = query_value("ph_composer.ducting.ventilators").fetch("ventilators")
    shading = query_value("ph_composer.shading.list").fetch("components").map { |row| row.fetch("display_name") }
    { :zones => zones, :segments => options.fetch("building_segments"), :spaces => spaces, :units => units,
      :ventilators => vnts, :hws => hws, :hous => hous, :tb_runs => tb_runs,
      :pipe_systems => pipe_systems, :duct_vents => duct_vents, :shading_components => shading }
  end

  def query_value(name)
    res = PhComposer::API.query(:context => @context, :name => name)
    assert_equal "completed", res["status"], "#{name}: #{res.inspect}"
    res.fetch("value")
  end

  def seed_shared_catalog_for_parity
    asm_id = seed_export_construction
    seed_line_and_tb_types
    hpo_id = seed_heat_pump_outdoor_model
    wnt_record, defn = seed_window_type_and_products
    { :asm_id => asm_id, :tbt_id => "tbt_PARITY000001", :ppt_id => "ppt_PARITY000001", :dct_id => "dct_PARITY000001",
      :hpo_id => hpo_id, :wnt_id => wnt_record.fetch("id"), :wnt_record => wnt_record, :wnt_defn => defn }
  end

  def seed_line_and_tb_types
    PhComposer::ThermalBridges::Type::KIND.store.write(
      @model, "id" => "tbt_PARITY000001", "schema_version" => 1, "name" => "TB Parity", "notes" => "",
              "datasheet_links" => [], "source" => { "kind" => "manual" }, "psi_w_mk" => 0.05, "group" => "15-Ambient"
    )
    ppt = PhComposer::Piping::PipeType.defaults("name" => "Pipe Parity").merge("id" => "ppt_PARITY000001",
                                                                               "schema_version" => 1)
    PhComposer::Piping::PipeType::KIND.store.write(@model, ppt)
    dct = PhComposer::Ducting::DuctType.defaults("name" => "Duct Parity").merge("id" => "dct_PARITY000001",
                                                                                "schema_version" => 1)
    PhComposer::Ducting::DuctType::KIND.store.write(@model, dct)
  end

  def seed_heat_pump_outdoor_model
    hpo_res = invoke("ph_composer.mechanical.heat_pumps.outdoor_equipment.create",
                     "values" => { "name" => "ODU Parity", "heating_cap_17f_kw" => 6.4, "heating_cap_47f_kw" => 7.3,
                                   "cop_17f" => 2.4, "cop_47f" => 3.9, "cooling_rating_mode" => "eer_seer",
                                   "cooling_cap_95f_kw" => 6.4, "eer" => 12.5, "seer" => 20.0 })
    assert_equal "completed", hpo_res.fetch("status"), hpo_res.inspect
    hpo_res.dig("value", "id")
  end

  def seed_window_type_and_products
    frm = { "id" => "frm_AAAAAAAAAAAA", "schema_version" => 1, "name" => "Frame", "width_m" => 0.1,
            "uf_w_m2k" => 1.0, "psi_g_w_mk" => 0.03 }
    glz = { "id" => "glz_AAAAAAAAAAAA", "schema_version" => 1, "name" => "Glazing", "ug_w_m2k" => 0.6,
            "g_value" => 0.5 }
    psi = { "id" => "psi_AAAAAAAAAAAA", "schema_version" => 1, "name" => "Standard", "psi_w_mk" => 0.04 }
    PhComposer::Windows::Products::KINDS.fetch("frames").store.write(@model, frm)
    PhComposer::Windows::Products::KINDS.fetch("glazings").store.write(@model, glz)
    PhComposer::Windows::Products::KINDS.fetch("psi_install_types").store.write(@model, psi)
    PhComposer::Windows::Settings::SERVICE.store.write(
      @model, PhComposer::Windows::Settings::DEFAULTS.merge("default_psi_install_id" => "psi_AAAAAAAAAAAA")
    )
    wnt_record = window_record("name" => "Parity Window")
    wnt_record["elements"].first.merge!(
      "glazing_id" => "glz_AAAAAAAAAAAA",
      "frames" => PhComposer::Windows::Types::SIDES.to_h { |side| [side, "frm_AAAAAAAAAAAA"] },
      "operation" => { "type" => "fixed", "directions" => [] }
    )
    PhComposer::Windows::Types::KIND.store.write(@model, wnt_record)
    plan = PhComposer::Windows::Units::DefinitionPlan.build(wnt_record)
    defn = PhComposer::Windows::Units::DefinitionWriter.create(:model => @model, :type => wnt_record, :plan => plan)
    PhComposer::Windows::Units::DefinitionIndex.write(@model, { wnt_record.fetch("id") => defn.persistent_id },
                                                      :expected => {})
    [wnt_record, defn]
  end

  def build_version_entities(base_pid, shared:, zone_name:, shade_name:, holder:)
    seg = seed_version_records(holder, shared)
    faces = build_box_faces(base_pid, shared.fetch(:asm_id))
    win_inst = build_window_instance(base_pid, faces[4], shared)
    tb_edge = build_tb_edge(base_pid, shared.fetch(:tbt_id))
    spc_grp = build_space_group(base_pid, faces.first)
    zone_group = build_zone_group(base_pid, faces, [win_inst, tb_edge, spc_grp], :name => zone_name, :seg => seg)
    pipe_grp = build_pipe_group(base_pid, shared.fetch(:ppt_id))
    duct_grp = build_duct_group(base_pid, shared.fetch(:dct_id))
    vshade_grp = build_shade_group(base_pid + 400, shade_name, -2.0, -1.0)
    { :entities => [zone_group, pipe_grp, duct_grp, vshade_grp],
      :zone => zone_group, :space => spc_grp, :seg_id => seg.fetch("id") }
  end

  def seed_version_records(holder, shared)
    seg = { "id" => "bsg_AAAAAAAAAAAA", "schema_version" => 1, "name" => "SegA", "colour" => "#1F7478",
            "export_identifier" => "bseg_parity_shared_001" }
    PhComposer::Zones::Options::SEGMENTS.store.write(holder, seg)
    PhComposer::Zones::Options::LEVELS.store.write(
      holder, "id" => "lvl_AAAAAAAAAAAA", "schema_version" => 1, "name" => "L1", "colour" => "#225588"
    )
    PhComposer::Zones::Options::SETTINGS.store.write(
      holder, "id" => PhComposer::Zones::Options::SETTINGS_ID, "schema_version" => 1,
              "default_segment_id" => seg.fetch("id"), "source_model_id" => "zmo_AAAAAAAAAAAA"
    )
    store(PhComposer::Mechanical::VENTILATOR_KIND).write(
      holder, "id" => "vnt_AAAAAAAAAAAA", "schema_version" => 1, "name" => "ERV Parity",
              "sensible_heat_recovery" => 0.85, "latent_heat_recovery" => 0.0, "electric_efficiency_wh_m3" => 0.45,
              "frost_protection_reqd" => true, "temperature_below_defrost_used_c" => -5.0,
              "in_conditioned_space" => true, "quantity" => 1, "notes" => "", "datasheet_links" => [],
              "source" => { "kind" => "manual" }
    )
    store(PhComposer::Mechanical::HOT_WATER_SYSTEM_KIND).write(
      holder, "id" => "hws_AAAAAAAAAAAA", "schema_version" => 1, "name" => "HWS Parity", "notes" => "",
              "datasheet_links" => [], "source" => { "kind" => "manual" }
    )
    store(PhComposer::Mechanical::HeatPumps::OutdoorUnits::KIND).write(
      holder, PhComposer::Mechanical::HeatPumps::OutdoorUnits.defaults(
        "name" => "HOU Parity", "outdoor_equipment_id" => shared.fetch(:hpo_id)
      ).merge("id" => "hou_AAAAAAAAAAAA", "schema_version" => 1)
    )
    seg
  end

  def build_box_faces(base_pid, asm_id)
    x0, x1, y0, y1, z0, z1 = [0, 5, 0, 4, 0, 3].map { |val| val * INCHES }
    face_specs = [
      ["Floor", "Ground", [0, 0, -1], [[x0, y0, z0], [x0, y1, z0], [x1, y1, z0], [x1, y0, z0]]],
      ["RoofCeiling", "Outdoors", [0, 0, 1], [[x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]]],
      ["Wall", "Outdoors", [-1, 0, 0], [[x0, y0, z0], [x0, y0, z1], [x0, y1, z1], [x0, y1, z0]]],
      ["Wall", "Outdoors", [1, 0, 0], [[x1, y0, z0], [x1, y1, z0], [x1, y1, z1], [x1, y0, z1]]],
      ["Wall", "Outdoors", [0, -1, 0], [[x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1]]],
      ["Wall", "Outdoors", [0, 1, 0], [[x0, y1, z0], [x0, y1, z1], [x1, y1, z1], [x1, y1, z0]]]
    ]
    face_specs.each_with_index.map do |(ft, bc, norm, pts), idx|
      face = Sketchup::Face.new(base_pid + idx + 1, {}, :points => pts.map { |p| Geom::Point3d.new(*p) },
                                                        :normal => Geom::Vector3d.new(*norm))
      PhComposer::Zones::Faces::FACE_STORE.write(
        face, "id" => "fac_#{(idx + 1).to_s.rjust(12, '0')}", "schema_version" => 1,
              "face_type" => ft, "boundary_condition" => bc, "assembly_id" => asm_id,
              "user_data" => {}, "extension_data" => {}
      )
      face
    end
  end

  def build_window_instance(base_pid, south_face, shared)
    plane = PhComposer::Windows::Placement::Plane.new(
      PhComposer::FaceCapture.call(south_face, Geom::Transformation.new)
    )
    axes = [plane.x_axis, plane.y_axis, plane.normal]
    win_inst = Sketchup::ComponentInstance.new(
      base_pid + 20, shared.fetch(:wnt_defn), {},
      :transformation => Geom::Transformation.new(axes.flat_map { |a| a + [0] } + [1.5 * INCHES, 0, 2.5 * INCHES, 1]),
      :glued_to => south_face
    )
    PhComposer::Windows::Units::STORE.write(
      win_inst, "id" => "wun_AAAAAAAAAAAA", "schema_version" => 1,
                "window_type_id" => shared.fetch(:wnt_id), "anchor" => "sill_center", "user_data" => {}
    )
    win_inst
  end

  def build_tb_edge(base_pid, tbt_id)
    tb_edge = Sketchup::Edge.new(base_pid + 30, Geom::Point3d.new(0, 0, 3 * INCHES),
                                 Geom::Point3d.new(5 * INCHES, 0, 3 * INCHES))
    PhComposer::ThermalBridges::Assignment::STORE.write(
      tb_edge, "id" => "tbe_AAAAAAAAAAAA", "schema_version" => 1, "thermal_bridge_type_id" => tbt_id,
               "quantity" => 1.0, "user_data" => {}, "extension_data" => {}
    )
    tb_edge
  end

  def build_space_group(base_pid, floor_face)
    PhComposer::Spaces::FLOOR_SEGMENT_STORE.write(floor_face, segment_record("A"))
    vol_grp = volume_group(base_pid + 42, volume_record("A"), [floor_face])
    space_group(base_pid + 43, space_record("A", :number => "101", :name => "Room A")
                                 .merge("zone_id" => "zon_AAAAAAAAAAAA"), [vol_grp])
  end

  def build_zone_group(base_pid, faces, extra_children, name:, seg:)
    zone_group = Sketchup::Group.new(base_pid + 100, Sketchup::Entities.new(faces[1..] + extra_children),
                                     {}, :name => name)
    zrec = {
      "id" => "zon_AAAAAAAAAAAA", "schema_version" => PhComposer::Zones::ZONE_SCHEMA_VERSION,
      "name" => name, "building_segment_id" => "bsg_AAAAAAAAAAAA", "level_id" => "lvl_AAAAAAAAAAAA",
      "ground_depth_mm" => 0.0,
      "choice_evidence" => {
        "source_model_id" => "zmo_AAAAAAAAAAAA",
        "building_segment" => seg.slice(*PhComposer::Zones::Options::SEGMENT_EVIDENCE),
        "level" => { "id" => "lvl_AAAAAAAAAAAA", "schema_version" => 1, "name" => "L1", "colour" => "#225588" }
      },
      "user_data" => {}, "extension_data" => {}
    }
    PhComposer::Zones::ZONE_STORE.write(zone_group, zrec)
    stamp = PhComposer::Zones::Schema.stamp(zrec)
    faces.each { |face| PhComposer::Zones::STAMP_STORE.write(face, stamp) }
    zone_group
  end

  def build_pipe_group(base_pid, ppt_id)
    p0 = Geom::Point3d.new(1 * INCHES, 1 * INCHES, 0)
    p1 = Geom::Point3d.new(1 * INCHES, 1 * INCHES, 3 * INCHES)
    pipe_edge = Sketchup::Edge.new(base_pid + 201, p0, p1)
    PhComposer::Piping::Assignment::STORE.write(
      pipe_edge, "id" => "ppe_AAAAAAAAAAAA", "schema_version" => 1, "pipe_type_id" => ppt_id,
                 "role" => "trunk", "multiplier" => 1, "demand_recirculation" => false, "user_data" => {}
    )
    pipe_grp = Sketchup::Group.new(base_pid + 200, Sketchup::Entities.new([pipe_edge]), {}, :name => "Pipe Group")
    PhComposer::Piping::Group::STORE.write(
      pipe_grp, "id" => "ppg_AAAAAAAAAAAA", "schema_version" => 1,
                "hot_water_system_id" => "hws_AAAAAAAAAAAA", "user_data" => {}
    )
    pipe_grp
  end

  def build_duct_group(base_pid, dct_id)
    p0 = Geom::Point3d.new(2 * INCHES, 1 * INCHES, 1 * INCHES)
    p1 = Geom::Point3d.new(2 * INCHES, 4 * INCHES, 1 * INCHES)
    duct_edge = Sketchup::Edge.new(base_pid + 301, p0, p1)
    PhComposer::Ducting::Assignment::STORE.write(
      duct_edge, "id" => "dce_AAAAAAAAAAAA", "schema_version" => 1, "duct_type_id" => dct_id,
                 "direction" => "outdoor_air", "quantity" => 1, "user_data" => {}
    )
    duct_grp = Sketchup::Group.new(base_pid + 300, Sketchup::Entities.new([duct_edge]), {}, :name => "Duct Group")
    PhComposer::Ducting::Group::STORE.write(
      duct_grp, "id" => "dcg_AAAAAAAAAAAA", "schema_version" => 1,
                "ventilator_id" => "vnt_AAAAAAAAAAAA", "user_data" => {}
    )
    duct_grp
  end

  def build_shade_group(pid, name, y_min, y_max)
    pts = [[0, y_max, 2], [2, y_max, 2], [2, y_min, 2], [0, y_min, 2]].map do |x, y, z|
      Geom::Point3d.new(x * INCHES, y * INCHES, z * INCHES)
    end
    face = Sketchup::Face.new(pid + 1, {}, :points => pts, :normal => Geom::Vector3d.new(0, 0, 1))
    grp = Sketchup::Group.new(pid, Sketchup::Entities.new([face]), {}, :name => name)
    PhComposer::Shading::Mark::STORE.write(grp, "schema_version" => 1, "user_data" => {}, "extension_data" => {})
    grp
  end

  def build_neighbor_shade
    pts = [[-5, 0, 0], [-5, 4, 0], [-5, 4, 3], [-5, 0, 3]].map do |x, y, z|
      Geom::Point3d.new(x * INCHES, y * INCHES, z * INCHES)
    end
    face = Sketchup::Face.new(80_001, {}, :points => pts, :normal => Geom::Vector3d.new(1, 0, 0))
    grp = Sketchup::Group.new(80_000, Sketchup::Entities.new([face]), {}, :name => "Neighbor Shade")
    PhComposer::Shading::Mark::STORE.write(grp, "schema_version" => 1, "user_data" => {}, "extension_data" => {})
    grp
  end

  def seed_two_version_identical_building
    shared = seed_shared_catalog_for_parity
    v1_id = "bvr_111111111111"
    v2_id = "bvr_222222222222"
    v1_group = Sketchup::Group.new(10_000, Sketchup::Entities.new, version_dicts(v1_id, "V1"), :name => "V1")
    v2_group = Sketchup::Group.new(20_000, Sketchup::Entities.new, version_dicts(v2_id, "V2"),
                                   :name => "V2", :locked => true)
    v2_group.hidden = true
    v1_built = build_version_entities(10_000, :shared => shared, :zone_name => "Zone v1",
                                              :shade_name => "V1 Shade", :holder => v1_group)
    v2_built = build_version_entities(20_000, :shared => shared, :zone_name => "Zone v2",
                                              :shade_name => "V2 Shade", :holder => v2_group)
    v1_built.fetch(:entities).each { |entity| v1_group.entities << entity }
    v2_built.fetch(:entities).each { |entity| v2_group.entities << entity }

    @model.entities << v1_group << v2_group << build_neighbor_shade
    write_model_state(v1_id, [v1_id, v2_id])

    shared.merge(:v1_id => v1_id, :v2_id => v2_id, :v1_group => v1_group, :v2_group => v2_group,
                 :v1_zone => v1_built.fetch(:zone), :v1_space => v1_built.fetch(:space),
                 :seg_id => v1_built.fetch(:seg_id))
  end

  def seed_root_building_for_parity
    shared = seed_shared_catalog_for_parity
    root_built = build_version_entities(10_000, :shared => shared, :zone_name => "Parity Zone",
                                                :shade_name => "Root Shade", :holder => @model)
    root_built.fetch(:entities).each do |entity|
      next if entity.persistent_id == 10_400

      @model.entities << entity
    end
    @model.entities << build_neighbor_shade
  end

  def wrap_root_building_into_one_version!(id, name)
    site_shade = @model.entities.to_a.select { |entity| PhComposer::Shading::Mark.marked?(entity) }
    building_entities = @model.entities.to_a - site_shade
    building_entities.each { |entity| @model.entities.delete(entity) }

    ver_group = Sketchup::Group.new(90_000, Sketchup::Entities.new(building_entities), version_dicts(id, name),
                                    :name => name)
    PhComposer::Registry.current.record_kinds.values.select { |kind| kind.home == :version }.each do |kind|
      dict = kind.store.dictionary
      source = @model.attribute_dictionary(dict)
      next unless source

      source.each { |k, v| ver_group.set_attribute(dict, k, v) }
      @model.delete_attribute(dict)
    end
    @model.entities << ver_group
    write_model_state(id, [id])
  end

  def translate_hbjson(document)
    repo_root = File.expand_path("..", __dir__)
    env = { "PYTHONPATH" => File.join(repo_root, "src", "ph_composer", "python") }
    stdout, stderr, status = Open3.capture3(env, "uv", "run", "python", "-c", PYTHON_EXPORT,
                                            :stdin_data => JSON.generate(document), :chdir => repo_root)
    assert status.success?, "Python export failed (#{status}):\n#{stderr}"
    JSON.parse(stdout)
  end

  def strip_path_ids(value)
    case value
    when Hash then value.transform_values { |v| strip_path_ids(v) }
    when Array then value.map { |v| strip_path_ids(v) }
    when String then PATH_ID_PATTERN.match?(value) ? "<path_id>" : value
    else value
    end
  end

  def canonicalize_hbjson(value)
    case value
    when Hash
      value.each_with_object({}) do |(key, entry), out|
        norm_key = PATH_ID_PATTERN.match?(key) ? key.sub(/_[0-9a-f]+\z/, "_<path_id>") : key
        out[norm_key] = canonicalize_hbjson(entry)
      end
    when Array
      mapped = value.map { |entry| canonicalize_hbjson(entry) }
      if mapped.all? { |entry| entry.is_a?(Hash) && entry["identifier"].is_a?(String) }
        mapped.sort_by { |entry| entry.fetch("identifier") }
      else
        mapped
      end
    when String
      if UUID_PATTERN.match?(value) then "<uuid>"
      elsif PATH_ID_PATTERN.match?(value) then value.sub(/_[0-9a-f]+\z/, "_<path_id>")
      else value
      end
    else
      value
    end
  end

  def store(kind_or_id)
    kind_or_id.is_a?(String) ? PhComposer::Registry.current.record_kinds.fetch(kind_or_id).store : kind_or_id.store
  end

  def version_dicts(id, name)
    {
      BV::VERSION_DICTIONARY => {
        "record" => JSON.generate("id" => id, "schema_version" => 1, "name" => name,
                                  "existing" => false, "locked" => false, "copied_from_id" => nil)
      }
    }
  end

  def write_model_state(active_id, order)
    @model.set_attribute(BV::MODEL_DICTIONARY, BV::MODEL_KEY,
                         JSON.generate("schema_version" => 1, "active_id" => active_id, "order" => order))
  end

  def invoke(name, params)
    PhComposer::API.invoke(
      :context => @context, :name => name, :params => params,
      :request => { "sequence" => @sequence += 1, "expected_revision" => @session.revision }
    )
  end
end
