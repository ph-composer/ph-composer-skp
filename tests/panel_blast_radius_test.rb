# frozen_string_literal: true

require "json"
require_relative "test_helper"
require_relative "support/assembly_record_fixtures"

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
    # Ratchet (#898): tighten thermal_previews to 0 once Material invalidation is per-Assembly.
    assert_operator counts.fetch(:sections).size, :<=, 20
    assert_operator counts.fetch(:thermal_previews), :<=, 2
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
    # Ratchet (#898): tighten once Mechanical opts out of same-owner fallback and shares HP plans.
    assert_equal 0, counts.fetch(:space_readouts)
    assert_operator counts.fetch(:space_scans), :<=, 1, "only the ventilator's spaces.all query remains"
    assert_operator counts.fetch(:sections).size, :<=, 29
    assert_operator counts.fetch(:heat_pump_plans), :<=, 5
  end

  def test_unused_frame_rename_blast_radius_ratchet
    counts = measure_action do
      invoke_panel_action("ph_composer.windows.frames.update", {
        "id" => @frame_unused, "values" => { "name" => "Frame Unused Renamed" },
        "expected_values" => { "name" => "Frame Unused" }
      })
    end
    # Ratchet (#898): tighten window_thermals, face_measures, and unit scans once Windows caches per-Type.
    assert_equal 0, counts.fetch(:space_scans)
    assert_operator counts.fetch(:sections).size, :<=, 23
    assert_operator counts.fetch(:window_thermals), :<=, 1
    assert_operator counts.fetch(:face_measures), :<=, 2
    assert_operator counts.fetch(:window_unit_scans), :<=, 2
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
    # Ratchet (#898): tighten line_group_walks to 0 once detached edge facts are cached.
    assert_operator pipe_counts.fetch(:sections).size, :<=, 18
    assert_operator pipe_counts.fetch(:line_group_walks), :<=, 2
    assert_operator duct_counts.fetch(:sections).size, :<=, 18
    assert_operator duct_counts.fetch(:line_group_walks), :<=, 2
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
    # Ratchet (#898): tighten all three well below 67 once settings/no-op/refused actions scope cleanly.
    assert_operator details_counts.fetch(:sections).size, :<=, 67
    assert_operator noop_counts.fetch(:sections).size, :<=, 67
    assert_operator stale_counts.fetch(:sections).size, :<=, 67
  end

  private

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
    type_id = invoke_api("ph_composer.windows.types.create",
                         { "values" => { "name" => "Type 1" } }).dig("value", "id")
    invoke_api("ph_composer.windows.units.place", {
      "placements" => [{ "host" => @outdoor_face_ref, "type_id" => type_id, "anchor" => "sill_center",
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
    invoke_api("ph_composer.thermal_bridges.types.create",
               { "values" => { "name" => "Sill", "group" => "15-Ambient" } })
  end

  def measure_action
    counts = { :sections => [], :face_measures => 0, :thermal_previews => 0,
               :space_scans => 0, :space_readouts => 0, :volume_calculations => 0,
               :heat_pump_plans => 0, :window_thermals => 0, :window_unit_scans => 0, :line_group_walks => 0 }
    counters = [
      [PhComposer::Snapshot, :section_outcome, ->(_q, s) { counts[:sections] << s.name }],
      [PhComposer::Zones::Faces::Geometry, :measure, ->(*) { counts[:face_measures] += 1 }],
      [PhComposer::EnclosedVolume, :m3, ->(*) { counts[:volume_calculations] += 1 }],
      [PhComposer::Spaces::Occurrences, :scan, ->(*) { counts[:space_scans] += 1 }],
      [PhComposer::Spaces::Readouts, :show, ->(*) { counts[:space_readouts] += 1 }],
      [PhComposer::Assemblies::Thermal, :preview, ->(*) { counts[:thermal_previews] += 1 }],
      [PhComposer::Mechanical::HeatPumpPlan, :call, ->(*) { counts[:heat_pump_plans] += 1 }],
      [PhComposer::Windows::Thermal, :calculate, ->(*) { counts[:window_thermals] += 1 }],
      [PhComposer::Windows::Units::Occurrences, :all, ->(*) { counts[:window_unit_scans] += 1 }],
      [PhComposer::LineGroups::Scan, :walk, ->(*) { counts[:line_group_walks] += 1 }]
    ]
    run_with_counters(counters) { yield }
    counts
  end

  def run_with_counters(counters, &block)
    return block.call if counters.empty?

    mod, method_name, observer = counters.first
    orig = mod.method(method_name)
    mod.stub(method_name, lambda { |*args, **kwargs|
      observer.call(*args)
      orig.call(*args, **kwargs)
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
