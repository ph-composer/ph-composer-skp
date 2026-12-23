# frozen_string_literal: true

require "json"
require_relative "../test_helper"
require_relative "../support/assembly_record_fixtures"

# Populated cross-linked blast-radius and work-count guardrails (tracked in #898).
# Strict checks prevent regressions in fixed paths; ratchet bounds record the exact
# current baseline and must be tightened as follow-up PRs resolve each item.
class PanelBlastRadiusTest < PhComposerTestCase
  include AssemblyRecordFixtures

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @ctx = PhComposer::API.connect(
      :session_id => @session.id,
      :capabilities => %w[read view model_write setup export]
    )
    @seq = 0
    seed_populated_model
    @dialog = open_shipped_panel
  end

  def test_assembly_edit_keeps_zero_face_measures_and_skips_geometry_consumers
    asm = find_assembly(@asm_1)
    params = {
      "id" => @asm_1, "layer_id" => asm.dig("layers", 0, "id"),
      "segment_id" => asm.dig("layers", 0, "segments", 0, "id"),
      "material_id" => @mat_unused, "expected_values" => expected(asm)
    }
    counts = measure_action do
      invoke_panel_action("ph_composer.assemblies.assemblies.segments.set_material", params)
    end
    assert_equal 0, counts.fetch(:face_measures), "Assembly edit must not re-measure Face geometry"
    assert_equal 0, counts.fetch(:space_scans)
    assert_equal 1, counts.fetch(:thermal_previews), "Assembly edit must recompute only the edited Assembly"
    assert_equal 20, counts.fetch(:sections).size
    %w[ph_composer.windows.unit_areas ph_composer.programs.occupancy ph_composer.programs.common_areas
       ph_composer.mechanical.ventilators].each do |consumer|
      refute_includes counts.fetch(:sections), consumer
    end
  end

  def test_unused_material_rename_blast_radius_ratchet
    counts = measure_action do
      invoke_panel_action("ph_composer.assemblies.materials.update", {
        "id" => @mat_unused, "values" => { "name" => "Unused Renamed" },
        "expected_values" => { "name" => "Unused Mat" }
      })
    end
    assert_equal 0, counts.fetch(:face_measures)
    assert_equal 0, counts.fetch(:space_scans)
    assert_operator counts.fetch(:sections).size, :<=, 20
    assert_equal 0, counts.fetch(:thermal_previews)
  end

  def test_only_the_assembly_using_a_changed_material_rebuilds
    counts = measure_action do
      invoke_panel_action("ph_composer.assemblies.materials.update", {
        "id" => @mat_used, "values" => { "conductivity_w_mk" => 0.05 },
        "expected_values" => { "conductivity_w_mk" => 0.04 }
      })
    end
    assert_equal 1, counts.fetch(:thermal_previews)
    assert_section_matches_uncached("ph_composer.assemblies.assemblies")
  end

  def test_cold_and_warm_panel_share_geometric_reads_and_replay_occupancy_inputs
    @session.host_event(:transaction_undone)
    2.times do |pass|
      observed = {}
      counts = measure_action do
        result = PhComposer::Snapshot.build(@ctx, :record_kinds => observed)
        result.fetch("sections").each do |name, outcome|
          if name == "ph_composer.zones.faces.selected"
            assert_equal "selection.invalid", outcome.fetch("code"), "no selected Face"
          else
            assert_equal "completed", outcome.fetch("status"), name
          end
        end
      end
      assert_equal pass.zero? ? 2 : 0, counts.fetch(:face_measures), "one measurement per Face"
      assert_equal pass.zero? ? 2 : 0, counts.fetch(:line_group_walks), "one walk per line feature"
      assert_equal pass.zero? ? 1 : 0, counts.fetch(:tagged_walks)
      assert_equal 1, counts.fetch(:occupancy_reads)
      assert_equal 1, counts.fetch(:room_reads)
      %w[programs equipment_sets occupancy common_areas].each do |name|
        kinds = observed.fetch("ph_composer.programs.#{name}")
        assert_includes kinds, PhComposer::Programs::DWELLING_KIND, name
        assert_includes kinds, PhComposer::Programs::Occupancy::SEGMENT_KIND, name
      end
    end
  end

  def test_schedule_create_shares_occupancy_and_room_geometry
    counts = measure_action do
      invoke_panel_action("ph_composer.programs.schedules.create", { "values" => { "type" => "fractional" } })
    end
    assert_equal 1, counts.fetch(:occupancy_reads)
    assert_equal 1, counts.fetch(:room_reads)
    assert_includes counts.fetch(:sections), "ph_composer.programs.occupancy"
    assert_includes counts.fetch(:sections), "ph_composer.programs.common_areas"
  end

  def test_attached_zone_update_blast_radius_ratchet
    counts = measure_action do
      invoke_panel_action("ph_composer.zones.faces.attached_zone.save", {
        "id" => @az_id,
        "values" => { "name" => "Garage", "kind" => "garage", "temperature_reduction_factor" => 0.85 },
        "expected_values" => { "name" => "Garage", "kind" => "garage", "temperature_reduction_factor" => 0.9 }
      })
    end
    assert_equal 0, counts.fetch(:face_measures)
    assert_equal 0, counts.fetch(:volume_calculations)
    assert_equal 0, counts.fetch(:space_scans)
    assert_operator counts.fetch(:sections).size, :<=, 23
    %w[ph_composer.windows.unit_areas ph_composer.programs.occupancy ph_composer.programs.common_areas
       ph_composer.mechanical.ventilators].each do |consumer|
      refute_includes counts.fetch(:sections), consumer
    end
  end

  def test_mechanical_pump_rename_blast_radius_ratchet
    counts = measure_action do
      invoke_panel_action("ph_composer.mechanical.pumps.update", {
        "id" => @pump_id, "values" => { "name" => "Pump 1 Renamed" },
        "expected_values" => { "name" => "Pump 1" }
      })
    end
    assert_equal 0, counts.fetch(:space_readouts)
    assert_equal 0, counts.fetch(:space_scans)
    assert_equal 0, counts.fetch(:heat_pump_plans)
    assert_equal 0, counts.fetch(:face_measures)
    assert_operator counts.fetch(:sections).size, :<=, 18
    assert_equal %w[ph_composer.mechanical.pumps ph_composer.mechanical.serves],
                 counts.fetch(:sections).grep(/ph_composer\.mechanical\./).sort
  end

  def test_pv_edit_skips_serves_and_other_equipment
    id = invoke_api("ph_composer.mechanical.photovoltaics.create",
                    { "values" => { "name" => "South", "utilization_factor" => 0.75 } }).dig("value", "id")
    UI.run_timers
    counts = measure_action do
      invoke_panel_action("ph_composer.mechanical.photovoltaics.update", {
        "id" => id, "values" => { "utilization_factor" => 1.0 }, "expected_values" => { "utilization_factor" => 0.75 }
      })
    end
    assert_equal ["ph_composer.mechanical.photovoltaics"], counts.fetch(:sections).grep(/ph_composer\.mechanical\./)
    assert_equal 0, counts.fetch(:heat_pump_plans)
    assert_equal 0, counts.fetch(:space_scans)
  end

  def test_shared_plan_replays_its_catalog_inputs_for_every_inventory_and_defers_empty_ventilation
    sections = PhComposer::Registry.current.snapshot_sections.values.select do |section|
      section.name.start_with?("ph_composer.mechanical.", "ph_composer.windows.")
    end
    2.times do
      observed = {}
      counts = measure_action do
        result = PhComposer::Snapshot.build(@ctx, :sections => sections, :record_kinds => observed)
        result.fetch("sections").each_value { |outcome| assert_equal "completed", outcome.fetch("status") }
      end
      assert_equal 2, counts.fetch(:heat_pump_plans), "one catalog plan and one climate-dependent blend"
      assert_equal 0, counts.fetch(:space_scans)
      assert_equal 1, counts.fetch(:product_uses)
      observed.each do |name, kinds|
        if name.start_with?("ph_composer.mechanical.heat_pumps")
          assert_includes kinds, PhComposer::Mechanical::HP_OUTDOOR_EQUIPMENT_KIND, name
          assert_includes kinds, PhComposer::Mechanical::HeatPumps::IndoorUnits::KIND_ID, name
        elsif %w[ph_composer.windows.glazings ph_composer.windows.frames
                 ph_composer.windows.psi_install_types].include?(name)
          assert_includes kinds, PhComposer::Windows::TYPE_KIND, name
        end
      end
    end
  end

  def test_unused_frame_rename_blast_radius_ratchet
    counts = measure_action do
      invoke_panel_action("ph_composer.windows.frames.update", {
        "id" => @frame_unused, "values" => { "name" => "Frame Unused Renamed" },
        "expected_values" => { "name" => "Frame Unused" }
      })
    end
    assert_equal 0, counts.fetch(:space_scans)
    assert_operator counts.fetch(:sections).size, :<=, 18
    assert_equal 0, counts.fetch(:window_thermals)
    assert_equal 0, counts.fetch(:face_measures)
    assert_equal 0, counts.fetch(:window_unit_scans)
    assert_equal 1, counts.fetch(:product_uses)
    assert_includes counts.fetch(:sections), "ph_composer.windows.frames"
    refute_includes counts.fetch(:sections), "ph_composer.windows.unit_areas"
  end

  def test_referenced_product_change_only_recomputes_the_type_using_it
    values = PhComposer::API.query(:context => @ctx, :name => "ph_composer.windows.types.all")
                            .dig("value", "records", 0, "values")
    invoke_panel_action("ph_composer.windows.types.grid.set_element_frame", {
      "id" => @type_id, "element_id" => values.dig("elements", 0, "id"), "side" => "left",
      "frame_id" => @frame_unused, "expected_values" => values
    })
    invoke_panel_action("ph_composer.windows.types.create", { "values" => { "name" => "Type 2" } })
    counts = measure_action do
      invoke_panel_action("ph_composer.windows.frames.update", {
        "id" => @frame_unused, "values" => { "width_m" => 0.1 }, "expected_values" => {}
      })
    end
    assert_equal 1, counts.fetch(:window_thermals)
    assert_equal 0, counts.fetch(:window_unit_scans)
    assert_equal 0, counts.fetch(:face_measures)
    assert_section_matches_uncached("ph_composer.windows.types")
  end

  def test_site_zone_and_window_settings_skip_unrelated_sections
    climate = PhComposer::Climate
    site = settings_edit("climate.site", climate::Settings::SITE_DEFAULTS, climate::SiteRegistration::EXAMPLE)
    assert_includes site, "ph_composer.climate.summary"
    assert_includes site, "ph_composer.mechanical.heat_pumps_blended"
    zones = settings_edit("zones.settings", PhComposer::Zones::Faces::Settings::DEFAULTS, "roof_angle_deg" => 30.0)
    assert_includes zones, "ph_composer.zones.faces.faces"
    defaults = PhComposer::Windows::Settings::DEFAULTS
    windows = settings_edit("windows.settings", defaults, "default_psi_install_w_mk" => 0.06)
    assert_includes windows, "ph_composer.windows.types"
    refute_includes windows, "ph_composer.windows.unit_areas"
    assert_section_matches_uncached("ph_composer.windows.types")
  end

  def test_no_effect_action_after_undo_requires_the_full_model
    @session.host_event(:transaction_undone)
    counts = measure_action do
      invoke_panel_action("ph_composer.assemblies.assemblies.update", {
        "id" => @asm_1, "values" => { "name" => "Wall 1" }, "expected_values" => { "name" => "Wall 1" }
      }, :expected_effect => "none")
    end
    assert_equal PhComposer::Registry.current.panel_sections.size, counts.fetch(:sections).size
  end

  def test_pipe_and_duct_type_rename_blast_radius_ratchets
    pipe_counts = measure_action do
      invoke_panel_action("ph_composer.piping.pipe_types.update", {
        "id" => @pipe_id, "values" => { "name" => "PEX Renamed" },
        "expected_values" => { "name" => "PEX" }
      })
    end
    duct_counts = measure_action do
      invoke_panel_action("ph_composer.ducting.duct_types.update", {
        "id" => @duct_id, "values" => { "name" => "Duct Renamed" },
        "expected_values" => { "name" => "Duct 1" }
      })
    end
    thermal_counts = measure_action do
      invoke_panel_action("ph_composer.thermal_bridges.types.update", {
        "id" => @bridge_id, "values" => { "name" => "Sill Renamed" }, "expected_values" => { "name" => "Sill" }
      })
    end
    assert_equal 0, thermal_counts.fetch(:tagged_walks)
    assert_operator pipe_counts.fetch(:sections).size, :<=, 19
    assert_equal 0, pipe_counts.fetch(:line_group_walks)
    assert_operator duct_counts.fetch(:sections).size, :<=, 19
    assert_equal 0, duct_counts.fetch(:line_group_walks)
  end

  def test_project_details_noop_and_stale_assembly_blast_radius_ratchets
    details_counts = measure_action do
      invoke_panel_action("ph_composer.project.details.update", {
        "values" => { "project_name" => "Demo" }, "expected_values" => { "project_name" => nil }
      })
    end
    rev_before = @session.revision
    noop_counts = measure_action do
      invoke_panel_action("ph_composer.assemblies.assemblies.update", {
        "id" => @asm_1, "values" => { "name" => "Wall 1" }, "expected_values" => { "name" => "Wall 1" }
      }, :expected_effect => "none")
    end
    assert_equal rev_before, @session.revision, "unchanged Assembly edit must not advance revision"
    stale_counts = measure_action do
      invoke_panel_action("ph_composer.assemblies.assemblies.update", {
        "id" => @asm_1, "values" => { "name" => "Should Fail" }, "expected_values" => { "name" => "Stale Name" }
      }, :expected_status => "refused", :expected_code => "target.changed", :expected_effect => "none")
    end
    assert_equal rev_before, @session.revision, "refused stale edit must not advance revision"
    assert_operator details_counts.fetch(:sections).size, :<=, 17
    assert_includes details_counts.fetch(:sections), "ph_composer.project.details"
    [noop_counts, stale_counts].each do |counts|
      assert_operator counts.fetch(:sections).size, :<=, 16
      assert_equal 0, counts.fetch(:line_group_walks)
      assert_equal 0, counts.fetch(:heat_pump_plans)
      assert_equal 0, counts.fetch(:face_measures)
    end
  end

  private

  def settings_edit(name, before, changes)
    counts = measure_action do
      invoke_panel_action("ph_composer.#{name}.update", { "values" => before.merge(changes),
                                                          "expected_values" => before })
    end
    assert_operator counts.fetch(:sections).size, :<=, 21
    assert_equal 0, counts.fetch(:face_measures)
    assert_equal 0, counts.fetch(:window_unit_scans)
    assert_equal 0, counts.fetch(:line_group_walks)
    assert_includes counts.fetch(:sections), "ph_composer.#{name}"
    counts.fetch(:sections)
  end

  def assert_section_matches_uncached(name)
    section = PhComposer::Registry.current.snapshot_sections.fetch(name)
    uncached = PhComposer::API.query(:context => @ctx, :name => section.query)
    cached = PhComposer::Snapshot.build(@ctx, :sections => [section])
    assert_equal "completed", uncached.fetch("status")
    assert_equal uncached, cached.dig("sections", section.name)
  end

  def seed_populated_model
    seed_zones_and_assemblies
    seed_windows_and_catalogs
  end

  def seed_zones_and_assemblies
    z1 = add_zone_box(0, 0, 0)
    z2 = add_zone_box(2000, 0, 0)
    invoke_api("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [z1.persistent_id] })
    invoke_api("ph_composer.zones.make", { "parent_path" => [], "entity_ids" => [z2.persistent_id] })
    @mat_used = create_material("Wool", 0.04)
    @mat_unused = create_material("Unused Mat", 0.10)
    @asm_1 = create_assembly("Wall 1")
    @asm_2 = create_assembly("Wall 2")
    assign_material(@asm_1, 0, 0, @mat_used)
    assign_assigned_face_and_attached_zone
  end

  def assign_assigned_face_and_attached_zone
    faces = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all").dig("value", "faces")
    invoke_api("ph_composer.zones.faces.classify", {
      "faces" => [faces[0].fetch("reference")], "expected_values" => {},
      "intent" => { "face_type" => { "mode" => "set", "value" => "Wall" },
                    "boundary_condition" => { "mode" => "set", "value" => "Outdoors" } }
    })
    @outdoor_face_ref = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all")
                                       .dig("value", "faces")[0].fetch("reference")
    invoke_api("ph_composer.zones.faces.assign_assembly", {
      "targets" => [{ "reference" => @outdoor_face_ref, "expected_values" => {} }], "assembly_id" => @asm_1
    })
    @az_id = invoke_api("ph_composer.zones.faces.attached_zone.save", {
      "values" => { "name" => "Garage", "kind" => "garage", "temperature_reduction_factor" => 0.9 }
    }).dig("value", "id")
    ref1 = PhComposer::API.query(:context => @ctx, :name => "ph_composer.zones.faces.all")
                          .dig("value", "faces")[1].fetch("reference")
    invoke_api("ph_composer.zones.faces.classify", {
      "faces" => [ref1], "expected_values" => {},
      "intent" => { "boundary_condition" => { "mode" => "set", "value" => "AttachedZone" },
                    "attached_zone_id" => { "mode" => "set", "value" => @az_id } }
    })
  end

  def seed_windows_and_catalogs
    @frame_unused = invoke_api("ph_composer.windows.frames.create",
                               { "values" => { "name" => "Frame Unused" } }).dig("value", "id")
    @type_id = invoke_api("ph_composer.windows.types.create",
                          { "values" => { "name" => "Type 1" } }).dig("value", "id")
    invoke_api("ph_composer.windows.units.place", {
      "placements" => [{ "host" => @outdoor_face_ref, "type_id" => @type_id, "anchor" => "sill_center",
                         "offsets" => { "x_m" => 2.0, "y_m" => 3.0 } }]
    })
    placed = PhComposer::API.query(:context => @ctx, :name => "ph_composer.windows.units.all")
                            .dig("value", "units")
    refute_nil placed.first.fetch("host"), "seeded Window Unit must be hosted on the outdoor Face"
    @pump_id = invoke_api("ph_composer.mechanical.pumps.create",
                          { "values" => { "name" => "Pump 1" } }).dig("value", "id")
    @pipe_id = invoke_api("ph_composer.piping.pipe_types.create",
                          { "values" => { "name" => "PEX" } }).dig("value", "id")
    @duct_id = invoke_api("ph_composer.ducting.duct_types.create",
                          { "values" => { "name" => "Duct 1" } }).dig("value", "id")
    @bridge_id = invoke_api("ph_composer.thermal_bridges.types.create",
                            { "values" => { "name" => "Sill", "group" => "15-Ambient" } }).dig("value", "id")
  end

  def measure_action
    counts = { :sections => [], :face_measures => 0, :thermal_previews => 0,
               :space_scans => 0, :space_readouts => 0, :volume_calculations => 0,
               :product_uses => 0, :heat_pump_plans => 0, :window_thermals => 0, :window_unit_scans => 0,
               :line_group_walks => 0, :tagged_walks => 0, :occupancy_reads => 0, :room_reads => 0 }
    counters = [
      [PhComposer::Snapshot, :section_outcome, ->(_q, s) { counts[:sections] << s.name }],
      [PhComposer::Zones::Faces::Geometry, :measure, ->(*) { counts[:face_measures] += 1 }],
      [PhComposer::EnclosedVolume, :m3, ->(*) { counts[:volume_calculations] += 1 }],
      [PhComposer::Spaces::Occurrences, :scan, ->(*) { counts[:space_scans] += 1 }],
      [PhComposer::Spaces::Readouts, :show, ->(*) { counts[:space_readouts] += 1 }],
      [PhComposer::Assemblies::Thermal, :preview, ->(*) { counts[:thermal_previews] += 1 }],
      [PhComposer::Mechanical::HeatPumpPlan, :call, ->(*) { counts[:heat_pump_plans] += 1 }],
      [PhComposer::Windows::Graph, :uses, ->(*) { counts[:product_uses] += 1 }],
      [PhComposer::Windows::Thermal, :calculate, ->(*) { counts[:window_thermals] += 1 }],
      [PhComposer::Windows::Units::Occurrences, :all, ->(*) { counts[:window_unit_scans] += 1 }],
      [PhComposer::Programs::OccupancyState, :read, ->(*) { counts[:occupancy_reads] += 1 }],
      [PhComposer::Programs::RoomGeometry, :read, ->(*) { counts[:room_reads] += 1 }],
      [PhComposer::ThermalBridges::Assignment::Target, :each_tagged, ->(*) { counts[:tagged_walks] += 1 }],
      [PhComposer::LineGroups::Scan, :walk, ->(*) { counts[:line_group_walks] += 1 }]
    ]
    run_with_counters(counters) { yield }
    counts
  end

  def run_with_counters(counters, &block)
    return block.call if counters.empty?

    mod, method_name, observer = counters.first
    orig = mod.method(method_name)
    mod.stub(method_name, lambda { |*args, **kwargs, &nested|
      observer.call(*args)
      orig.call(*args, **kwargs, &nested)
    }) { run_with_counters(counters.drop(1), &block) }
  end

  def add_zone_box(x_off, y_off, z_off)
    group = @model.entities.add_group
    group.entities.add_face([
      Geom::Point3d.new(x_off, y_off, z_off), Geom::Point3d.new(x_off + 1000, y_off, z_off),
      Geom::Point3d.new(x_off + 1000, y_off + 1000, z_off), Geom::Point3d.new(x_off, y_off + 1000, z_off)
    ])
    group
  end

  def create_material(name, conductivity)
    invoke_api("ph_composer.assemblies.materials.create", {
      "values" => { "name" => name, "category" => "insulation",
                    "conductivity_w_mk" => conductivity, "density_kg_m3" => 40, "specific_heat_j_kgk" => 1000 }
    }).dig("value", "id")
  end

  def create_assembly(name)
    invoke_api("ph_composer.assemblies.assemblies.create", {
      "values" => { "name" => name, "type" => "Wall", "exterior_condition" => "Outdoors" }
    }).dig("value", "id")
  end

  def assign_material(asm_id, layer_index, seg_index, mat_id)
    asm = find_assembly(asm_id)
    invoke_api("ph_composer.assemblies.assemblies.segments.set_material", {
      "id" => asm_id, "layer_id" => asm.dig("layers", layer_index, "id"),
      "segment_id" => asm.dig("layers", layer_index, "segments", seg_index, "id"),
      "material_id" => mat_id, "expected_values" => expected(asm)
    })
  end

  def find_assembly(id)
    PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
                               .find(PhComposer::Assemblies::ASSEMBLY_KIND, id)
  end

  def expected(asm)
    { "layers" => asm["layers"], "orientation" => asm["orientation"], "air_barrier" => asm["air_barrier"] }
  end

  def invoke_api(name, params)
    @seq += 1
    res = PhComposer::API.invoke(:context => @ctx, :name => name, :params => params,
                                 :request => { "sequence" => @seq, "expected_revision" => @session.revision })
    assert_equal "completed", res["status"], "#{name} failed: #{res.inspect}"
    res
  end

  def open_shipped_panel
    PhComposer::Panel.reset_for_test
    dialog = PhComposer::Panel.show
    dialog.callbacks.fetch("ph_composer_message").call(dialog, JSON.generate("type" => "panel.ready", "payload" => {}))
    dialog
  end

  def invoke_panel_action(name, params, expected_status: "completed", expected_effect: "committed", expected_code: nil)
    @seq += 1
    payload = { "request_id" => "req:#{@seq}", "session" => @session.id,
                "expected_revision" => @session.revision, "name" => name, "params" => params }
    @dialog.callbacks.fetch("ph_composer_message")
           .call(@dialog, JSON.generate("type" => "action.invoke", "payload" => payload))
    UI.run_timers
    result = @dialog.scripts.map { |s| JSON.parse(s[/receive\((.*)\)\z/m, 1]) }.reverse.find do |m|
      m["type"] == "action.result" && m.dig("payload", "request_id") == "req:#{@seq}"
    end
    outcome = result.dig("payload", "outcome")
    assert_equal expected_status, outcome.fetch("status"), "#{name} unexpected status: #{outcome.inspect}"
    assert_equal expected_effect, outcome.fetch("effect"), "#{name} unexpected effect: #{outcome.inspect}"
    assert_equal expected_code, outcome.fetch("code"), "#{name} unexpected code: #{outcome.inspect}" if expected_code
    result
  end
end
