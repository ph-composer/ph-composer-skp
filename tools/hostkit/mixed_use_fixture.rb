# frozen_string_literal: true

require "fileutils"

# Builds a synthetic two-Segment overhanging mixed-use Model (residential Apartments cantilevered 2 m south over
# non-residential Retail) solely through public PhComposer::API calls, with zero client or licensed data.
# Safe to load inside SketchUp via host_bridge.py or against the offline SketchUp stub.
module PhComposerMixedUseFixture
  API = PhComposer::API
  SIDES = %w[top right bottom left].freeze
  DEFAULT_SEG = "Apartments"
  RETAIL_SEG = "Retail"

  RETAIL_CERTIFICATION = {
    "certified" => true,
    "category" => "non_residential",
    "program" => "phius_2024_core",
    "use" => "office_administrative",
    "status" => "in_planning",
    "type" => "new_construction",
    "number_of_floors" => 1,
    "electricity_source_energy" => nil,
    "electricity_co2e_g_kwh" => nil,
    "natural_gas_source_energy" => nil,
    "natural_gas_co2e_g_kwh" => nil,
    "lpg_source_energy" => nil,
    "lpg_co2e_g_kwh" => nil,
    "energy_factor_source" => nil,
    "limits_from" => "entered",
    "heating_demand_kwh_m2" => 22.0,
    "cooling_demand_kwh_m2" => 14.0,
    "heating_load_w_m2" => 18.0,
    "cooling_load_w_m2" => 11.0,
    "source_energy_kwh_person" => nil,
    "source_energy_kwh_m2" => 115.0,
    "heating_demand_note" => "Synthetic mixed-use target",
    "cooling_demand_note" => "Synthetic mixed-use target",
    "heating_load_note" => "Synthetic mixed-use target",
    "cooling_load_note" => "Synthetic mixed-use target",
    "source_energy_per_person_note" => nil,
    "source_energy_per_floor_area_note" => "Synthetic mixed-use target"
  }.freeze

  APARTMENTS_CERTIFICATION = RETAIL_CERTIFICATION.merge(
    "category" => "residential",
    "use" => "residential",
    "heating_demand_kwh_m2" => 18.0,
    "cooling_demand_kwh_m2" => 12.0,
    "heating_load_w_m2" => 15.0,
    "cooling_load_w_m2" => 9.0,
    "source_energy_kwh_person" => 4200.0,
    "source_energy_kwh_m2" => nil,
    "source_energy_per_person_note" => "Synthetic mixed-use target",
    "source_energy_per_floor_area_note" => nil
  ).freeze

  RETAIL_AIRTIGHTNESS = {
    "basis" => "q50", "value" => 0.6, "wind_exposure" => "several_sides_high_screening"
  }.freeze
  APARTMENTS_AIRTIGHTNESS = {
    "basis" => "n50", "value" => 1.0, "wind_exposure" => "several_sides_moderate_screening"
  }.freeze
  MECHANICAL_COOLING_SETTINGS = {
    "mechanical_cooling" => true,
    "mech_room_temp_c" => 20.0,
    "summer_bypass_mode" => "always",
    "ventilation_system_ach" => nil,
    "daytime_window_ach" => 0.0,
    "nighttime_window_ach" => 0.0
  }.freeze
  NON_SINGLE_DWELLING = {
    "single_dwelling" => false, "default_program_id" => nil, "bedrooms" => nil, "occupants" => nil,
    "equipment_set_id" => nil
  }.freeze
  RETAIL_MONTHLY_CLIMATE = {
    "air_c" => [0.5, 1.8, 5.6, 11.2, 16.9, 21.8, 24.7, 23.9, 19.9, 13.8, 8.5, 3.1],
    "dewpoint_c" => [-5.2, -4.3, -1.0, 3.8, 10.0, 15.2, 18.0, 17.6, 13.8, 7.6, 2.5, -2.5],
    "sky_c" => [-14.0, -12.5, -8.0, -2.0, 4.0, 9.0, 12.0, 11.0, 7.0, 1.0, -4.5, -10.0],
    "rad_north_kwh_m2" => [20.0, 24.0, 35.0, 45.0, 58.0, 62.0, 60.0, 50.0, 38.0, 27.0, 20.0, 17.0],
    "rad_east_kwh_m2" => [32.0, 42.0, 65.0, 82.0, 98.0, 102.0, 100.0, 88.0, 70.0, 52.0, 34.0, 27.0],
    "rad_south_kwh_m2" => [65.0, 74.0, 90.0, 85.0, 78.0, 72.0, 75.0, 82.0, 92.0, 88.0, 68.0, 58.0],
    "rad_west_kwh_m2" => [32.0, 42.0, 65.0, 82.0, 98.0, 102.0, 100.0, 88.0, 70.0, 52.0, 34.0, 27.0],
    "rad_global_kwh_m2" => [55.0, 72.0, 112.0, 145.0, 175.0, 186.0, 188.0, 165.0, 128.0, 92.0, 58.0, 45.0]
  }.freeze
  MIXED_USE_CLIMATE = {
    "name" => "Synthetic Mixed-Use Climate",
    "station_latitude_deg" => 40.78, "station_longitude_deg" => -73.97, "station_elevation_m" => 10.0,
    "daily_temp_swing_k" => 7.8, "wind_speed_m_s" => 5.35,
    "monthly" => RETAIL_MONTHLY_CLIMATE,
    "peak_loads" => {
      "heat_1" => { "air_c" => -12.0, "dewpoint_c" => -16.0, "sky_c" => -25.0,
                    "rad_north_w_m2" => 30.0, "rad_east_w_m2" => 50.0, "rad_south_w_m2" => 120.0,
                    "rad_west_w_m2" => 50.0, "rad_global_w_m2" => 90.0 },
      "heat_2" => { "air_c" => -9.0, "dewpoint_c" => -13.0, "sky_c" => -22.0,
                    "rad_north_w_m2" => 35.0, "rad_east_w_m2" => 60.0, "rad_south_w_m2" => 140.0,
                    "rad_west_w_m2" => 60.0, "rad_global_w_m2" => 110.0 },
      "cool_1" => { "air_c" => 33.0, "dewpoint_c" => 22.0, "sky_c" => 18.0,
                    "rad_north_w_m2" => 80.0, "rad_east_w_m2" => 220.0, "rad_south_w_m2" => 260.0,
                    "rad_west_w_m2" => 220.0, "rad_global_w_m2" => 520.0 }
    }
  }.freeze

  BLANK_SLAB_ON_GRADE = {
    "interfaces" => [{
      "type" => "slab_on_grade",
      "values" => { "floor_area_m2" => nil, "floor_u_w_m2k" => nil, "exposed_perimeter_m" => nil }
    }]
  }.freeze

  module_function

  def build!(context: nil)
    model = Sketchup.active_model
    unless model && model.entities.to_a.empty? && Array(model.active_path).empty?
      raise "Build the mixed-use fixture in an empty Model with no open edit path."
    end

    ctx = context || connect
    @seq = 0
    next_seq = method(:next_sequence)

    draw_zones!(ctx, next_seq)
    apt_seg_id, retail_seg_id = configure_segments!(ctx, next_seq)
    solve_and_classify!(ctx, next_seq)
    place_windows!(ctx, next_seq)
    draw_spaces!(ctx, next_seq)
    save_segment_extensions!(ctx, next_seq, apt_seg_id, retail_seg_id)
    configure_programs_and_occupancy!(ctx, next_seq)
    configure_mechanical!(ctx, next_seq)
    configure_climate!(ctx, next_seq)

    preflight = API.export_preflight(:context => ctx)
    raise "export_preflight failed: #{preflight.inspect}" unless preflight["status"] == "completed"

    findings = preflight.fetch("value").fetch("findings")
    blocking = findings.select { |row| row["blocks_export"] }
    raise "Blocking preflight findings: #{blocking.inspect}" unless blocking.empty?

    {
      "session_id" => ctx.session_id,
      "apartments_segment_id" => apt_seg_id,
      "retail_segment_id" => retail_seg_id,
      "blocking_count" => blocking.size,
      "findings_count" => findings.size,
      "finding_codes" => findings.map { |row| row["code"] }.tally
    }
  end

  def set_retail_certified!(certified, context: nil)
    ctx = context || connect
    options = query!(ctx, "ph_composer.zones.options.all", {})
    default_id = options.fetch("default_segment_id")
    retail = options.fetch("building_segments").find { |row| row.dig("values", "name") == RETAIL_SEG }
    raise "Missing #{RETAIL_SEG} Building Segment" unless retail

    cert = query!(ctx, "ph_composer.certification.segment.get", { "id" => retail.fetch("id") }).fetch("values")
    values = retail.fetch("values").slice("name", "colour")
    invoke!(ctx, next_sequence, "ph_composer.zones.save_segment_settings", {
      "id" => retail.fetch("id"),
      "values" => values,
      "expected_values" => values,
      "default" => retail.fetch("id") == default_id,
      "expected_default_segment_id" => default_id,
      "extension_payloads" => {
        "ph_composer.certification.segment" => cert.merge("certified" => certified)
      },
      "expected_extension_data" => retail.fetch("extension_data", {})
    })
  end

  def start_metr_export!(dest_path, context: nil)
    FileUtils.mkdir_p(File.dirname(dest_path))
    ctx = context || connect
    res = PhComposer::Dispatch.new.export_task(
      ctx, :start,
      :exporter => "metr",
      :approval => PhComposer::NativeApproval::Granted.new(:path => dest_path, :replace => true)
    )
    task_id = res.dig("value", "task_id") || res["task_id"]
    if task_id
      @last_task_id = task_id
      (@export_tasks ||= {})[task_id] = ctx
    end
    { "res" => res, "task_id" => task_id }
  end

  def export_status(context: nil, task_id: nil)
    id = task_id || @last_task_id
    ctx = context || @export_tasks&.[](id) || connect
    API.export_status(:context => ctx, :task_id => id)
  end

  def connect
    session = API.discover.fetch("sessions").find { |row| row["active"] }
    raise "No active PH-Composer session" unless session

    API.connect(:session_id => session.fetch("id"), :capabilities => %w[read view model_write export])
  end

  def next_sequence
    @seq = (@seq || 0) + 1
  end

  def invoke!(ctx, seq, name, params)
    rev = API.discover.fetch("sessions").find { |row| row["id"] == ctx.session_id }.fetch("revision")
    prev = API.preview(:context => ctx, :name => name, :params => params)
    raise "preview #{name} failed: #{prev.inspect}" unless prev["status"] == "completed"

    req = {
      "sequence" => seq,
      "expected_revision" => prev["revision"] || rev,
      "proposal_digest" => prev.fetch("proposal_digest")
    }
    res = API.invoke(:context => ctx, :name => name, :params => params, :request => req)
    raise "invoke #{name} failed: #{res.inspect}" unless res["status"] == "completed"

    res
  end

  def query!(ctx, name, params = {})
    res = API.query(:context => ctx, :name => name, :params => params)
    raise "query #{name} failed: #{res.inspect}" unless res["status"] == "completed"

    res.fetch("value")
  end

  def draw_zones!(ctx, next_seq)
    invoke!(ctx, next_seq.call, "ph_composer.zones.draw", {
      "zones" => [
        { "outline_m" => [[0.0, 0.0], [6.0, 0.0], [6.0, 6.0], [0.0, 6.0]],
          "base_height_m" => 0.0, "top_height_m" => 3.0, "name" => "Retail Shop" },
        { "outline_m" => [[0.0, -2.0], [3.0, -2.0], [3.0, 6.0], [0.0, 6.0]],
          "base_height_m" => 3.0, "top_height_m" => 6.0, "name" => "Apt 1" },
        { "outline_m" => [[3.0, -2.0], [6.0, -2.0], [6.0, 6.0], [3.0, 6.0]],
          "base_height_m" => 3.0, "top_height_m" => 6.0, "name" => "Apt 2" }
      ]
    })
  end

  def configure_segments!(ctx, next_seq)
    options = query!(ctx, "ph_composer.zones.options.all", {})
    default_id = options.fetch("default_segment_id")
    apt_seg = options.fetch("building_segments").find { |row| row["id"] == default_id }
    apt_vals = apt_seg.fetch("values").slice("name", "colour")
    invoke!(ctx, next_seq.call, "ph_composer.zones.save_segment_settings", {
      "id" => default_id,
      "values" => apt_vals.merge("name" => DEFAULT_SEG),
      "expected_values" => apt_vals,
      "default" => true,
      "expected_default_segment_id" => default_id,
      "extension_payloads" => {},
      "expected_extension_data" => apt_seg.fetch("extension_data", {})
    })

    retail_zone = find_zone(ctx, "Retail Shop")
    invoke!(ctx, next_seq.call, "ph_composer.zones.create_segment", {
      "colour" => "#1F7478",
      "targets" => [{
        "reference" => zone_ref(retail_zone),
        "expected_values" => retail_zone.fetch("values").slice("name", "building_segment_id", "level_id",
                                                               "ground_depth_mm")
      }]
    })
    options = query!(ctx, "ph_composer.zones.options.all", {})
    retail_seg = options.fetch("building_segments").find { |row| row["id"] != default_id }
    raise "Missing #{RETAIL_SEG} Building Segment" unless retail_seg

    retail_vals = retail_seg.fetch("values").slice("name", "colour")
    invoke!(ctx, next_seq.call, "ph_composer.zones.save_segment_settings", {
      "id" => retail_seg.fetch("id"),
      "values" => retail_vals.merge("name" => RETAIL_SEG),
      "expected_values" => retail_vals,
      "default" => false,
      "expected_default_segment_id" => default_id,
      "extension_payloads" => {},
      "expected_extension_data" => retail_seg.fetch("extension_data", {})
    })
    [default_id, retail_seg.fetch("id")]
  end

  def create_assemblies!(ctx, next_seq)
    mat_id = invoke!(ctx, next_seq.call, "ph_composer.assemblies.materials.create", {
      "values" => {
        "name" => "Synthetic Insulation",
        "conductivity_w_mk" => 0.04,
        "density_kg_m3" => 100.0,
        "specific_heat_j_kgk" => 1000.0
      }
    }).fetch("value").fetch("id")

    specs = {
      :wall => ["Exterior Wall 300mm", "Wall", "Outdoors", 300.0, "01"],
      :roof => ["Roof 350mm", "RoofCeiling", "Outdoors", 350.0, "02"],
      :ground => ["Ground Slab 300mm", "Floor", "Ground", 300.0, "03"],
      :soffit => ["Exposed Floor 300mm", "Floor", "Outdoors", 300.0, "04"],
      :int_floor => ["Interior Separation 250mm", "Floor", "Surface", 250.0, "05"],
      :int_wall => ["Interior Party Wall 250mm", "Wall", "Surface", 250.0, "06"]
    }
    specs.transform_values do |name, type, condition, thickness, suffix|
      invoke!(ctx, next_seq.call, "ph_composer.assemblies.assemblies.create", {
        "values" => {
          "name" => name,
          "type" => type,
          "exterior_condition" => condition,
          "layers" => [{
            "id" => "lyr_MixedUse00#{suffix}",
            "thickness_mm" => thickness,
            "segments" => [{
              "id" => "seg_MixedUse00#{suffix}",
              "width_mm" => 1000.0,
              "material_id" => mat_id,
              "is_continuous_insulation" => false,
              "steel_stud_spacing_mm" => nil
            }]
          }]
        }
      }).fetch("value").fetch("id")
    end
  end

  def solve_and_classify!(ctx, next_seq)
    zones = query!(ctx, "ph_composer.zones.all", {}).fetch("zones")
    invoke!(ctx, next_seq.call, "ph_composer.zones.solve_adjacency", {
      "zones" => zones.map { |row| zone_ref(row) }
    })
    assemblies = create_assemblies!(ctx, next_seq)
    face_by_pid = index_faces_by_pid
    faces = query!(ctx, "ph_composer.zones.faces.all", {}).fetch("faces")
    buckets = bucket_faces(faces, face_by_pid)

    classify_bucket!(ctx, next_seq, buckets.fetch(:ground), "Floor", "Ground", assemblies.fetch(:ground))
    classify_bucket!(ctx, next_seq, buckets.fetch(:soffit), "Floor", "Outdoors", assemblies.fetch(:soffit))
    classify_bucket!(ctx, next_seq, buckets.fetch(:walls), "Wall", "Outdoors", assemblies.fetch(:wall))
    classify_bucket!(ctx, next_seq, buckets.fetch(:roofs), "RoofCeiling", "Outdoors", assemblies.fetch(:roof))
    assign_surface_pairs!(ctx, next_seq, buckets.fetch(:surface), assemblies)
  end

  def bucket_faces(faces, face_by_pid)
    buckets = { :ground => [], :soffit => [], :walls => [], :roofs => [], :surface => [] }
    faces.each do |face|
      vals = face.fetch("values")
      if vals["boundary_condition"] == "Surface"
        buckets[:surface] << face
        next
      end
      avg_z = average_world_z_m(face_by_pid.fetch(Array(face.fetch("reference")["entity_path"]).last))
      case vals["face_type"]
      when "Floor" then buckets[avg_z < 0.5 ? :ground : :soffit] << face.fetch("reference")
      when "RoofCeiling" then buckets[:roofs] << face.fetch("reference")
      else buckets[:walls] << face.fetch("reference")
      end
    end
    buckets
  end

  def classify_bucket!(ctx, next_seq, refs, type, boundary, assembly_id)
    return if refs.empty?

    invoke!(ctx, next_seq.call, "ph_composer.zones.faces.classify", {
      "faces" => refs,
      "intent" => {
        "face_type" => { "mode" => "set", "value" => type },
        "boundary_condition" => { "mode" => "set", "value" => boundary },
        "assembly_id" => { "mode" => "set", "value" => assembly_id }
      }
    })
  end

  def assign_surface_pairs!(ctx, next_seq, surface_faces, assemblies)
    pairs = surface_faces.group_by do |row|
      [row.dig("reference", "entity_id"), row.dig("values", "adjacency", "counterpart", "entity_id")].sort
    end
    pairs.each_value do |sides|
      horizontal = sides.any? { |row| row.dig("values", "face_type") == "Floor" }
      side = if horizontal
               sides.find { |row| row.dig("values", "face_type") == "Floor" }
             else
               sides.min_by { |row| Array(row.dig("reference", "zone_path")) }
             end
      assembly_id = horizontal ? assemblies.fetch(:int_floor) : assemblies.fetch(:int_wall)
      invoke!(ctx, next_seq.call, "ph_composer.zones.faces.classify", {
        "faces" => [side.fetch("reference")],
        "intent" => { "assembly_id" => { "mode" => "set", "value" => assembly_id } }
      })
    end
  end

  def place_windows!(ctx, next_seq)
    glazing = invoke!(ctx, next_seq.call, "ph_composer.windows.glazings.create", {
      "values" => { "name" => "Synthetic glass", "ug_w_m2k" => 0.6, "g_value" => 0.5 }
    }).fetch("value").fetch("id")
    frame = invoke!(ctx, next_seq.call, "ph_composer.windows.frames.create", {
      "values" => { "name" => "Synthetic frame", "width_m" => 0.08, "uf_w_m2k" => 1.0,
                    "psi_g_w_mk" => 0.03, "operation" => "fixed" }
    }).fetch("value").fetch("id")
    install = invoke!(ctx, next_seq.call, "ph_composer.windows.psi_install_types.create", {
      "values" => { "name" => "Synthetic junction", "psi_w_mk" => 0.04 }
    }).fetch("value").fetch("id")

    retail_win = create_window_type!(ctx, next_seq, "Retail South 2x1.5", 2.0, 1.5, glazing, frame, install)
    apt_win = create_window_type!(ctx, next_seq, "Apt South 1.5x1.5", 1.5, 1.5, glazing, frame, install)

    faces = query!(ctx, "ph_composer.zones.faces.all", {}).fetch("faces")
    retail_south = find_south_wall(faces, "Retail Shop", 0.0, 3.0)
    apt_south = find_south_wall(faces, "Apt 1", -2.0, 6.0)
    invoke!(ctx, next_seq.call, "ph_composer.windows.units.place", {
      "placements" => [
        { "host" => retail_south.fetch("reference"), "type_id" => retail_win,
          "anchor" => "sill_center", "offsets" => { "x_m" => 3.0, "y_m" => 0.8 } },
        { "host" => apt_south.fetch("reference"), "type_id" => apt_win,
          "anchor" => "sill_center", "offsets" => { "x_m" => 1.5, "y_m" => 0.9 } }
      ]
    })
  end

  def create_window_type!(ctx, next_seq, name, width_m, height_m, glazing, frame, install)
    type_id = invoke!(ctx, next_seq.call, "ph_composer.windows.types.create", {
      "values" => { "name" => name }
    }).fetch("value").fetch("id")
    rec = query!(ctx, "ph_composer.windows.types.list", { "ids" => [type_id] }).fetch("records").first
    before = rec.fetch("values")
    elements = before.fetch("elements").map do |el|
      el.merge("glazing_id" => glazing, "frames" => SIDES.to_h { |side| [side, frame] },
               "operation" => { "type" => "fixed", "directions" => [] })
    end
    invoke!(ctx, next_seq.call, "ph_composer.windows.types.update", {
      "id" => type_id,
      "values" => { "columns_m" => [width_m], "rows_m" => [height_m], "elements" => elements,
                    "install_depth_m" => 0.1 },
      "expected_values" => before
    })
    rec = query!(ctx, "ph_composer.windows.types.list", { "ids" => [type_id] }).fetch("records").first
    edges = rec.fetch("values").fetch("elements").map do |el|
      { "element_id" => el.fetch("id"), "sides" => SIDES.to_h { |side| [side, install] } }
    end
    settings = query!(ctx, "ph_composer.windows.settings.get", {})
    invoke!(ctx, next_seq.call, "ph_composer.windows.types.installs.save", {
      "types" => [{ "id" => type_id, "expected_values" => rec.fetch("values"), "installs" => edges }],
      "psi_install_types" => { "create" => [], "update" => [] },
      "expected_settings" => settings
    })
    type_id
  end

  def draw_spaces!(ctx, next_seq)
    retail = find_zone(ctx, "Retail Shop")
    apt1 = find_zone(ctx, "Apt 1")
    apt2 = find_zone(ctx, "Apt 2")
    invoke!(ctx, next_seq.call, "ph_composer.spaces.draw", {
      "spaces" => [
        { "outline_m" => [[0.3, 0.3], [5.7, 0.3], [5.7, 5.7], [0.3, 5.7]],
          "zone" => zone_ref(retail), "height_m" => 2.7, "name" => "101 Retail" },
        { "outline_m" => [[0.2, -1.8], [2.8, -1.8], [2.8, 5.8], [0.2, 5.8]],
          "zone" => zone_ref(apt1), "height_m" => 2.6, "name" => "201 Apt 1" },
        { "outline_m" => [[3.2, -1.8], [5.8, -1.8], [5.8, 5.8], [3.2, 5.8]],
          "zone" => zone_ref(apt2), "height_m" => 2.6, "name" => "202 Apt 2" }
      ]
    })
  end

  def retail_program_values(schedule_id)
    base = PhComposer::DeepCopy.call(PhComposer::Programs::DefaultProgram::PROGRAM)
    base.slice(*PhComposer::Programs::Program::NAMES).merge(
      "name" => "Retail Program",
      "people" => { "rule" => nil, "people_per_area" => 0.20, "occupancy_schedule_id" => schedule_id,
                    "activity_schedule_id" => "sch_PHCDEFAULT02", "radiant_fraction" => 0.3,
                    "latent_fraction" => nil },
      "lighting" => { "rule" => nil, "watts_per_area" => 8.0, "high_efficacy_fraction" => 1.0,
                      "schedule_id" => schedule_id, "return_air_fraction" => 0.0,
                      "radiant_fraction" => 0.32, "visible_fraction" => 0.25 },
      "electric_equipment" => { "watts_per_area" => 5.0, "schedule_id" => schedule_id,
                                "radiant_fraction" => 0.0, "latent_fraction" => 0.0, "lost_fraction" => 0.0 },
      "service_hot_water" => { "rule" => nil, "flow_per_area" => 0.0, "target_temperature_c" => 43.3,
                               "schedule_id" => "sch_PHCDEFAULT05", "sensible_fraction" => 0.2,
                               "latent_fraction" => 0.05 },
      "ventilation" => { "flow_per_person" => 0.0, "flow_per_area" => 0.0006, "flow_per_zone" => 0.0,
                         "air_changes_per_hour" => 0.0, "schedule_id" => "sch_PHCDEFAULT06" },
      "setpoint" => { "heating_c" => 20.0, "cooling_c" => 25.0, "heating_schedule_id" => nil,
                      "cooling_schedule_id" => nil, "dehumidify_rh" => 60.0, "humidify_rh" => nil }
    )
  end

  def configure_programs_and_occupancy!(ctx, next_seq)
    retail_sched = invoke!(ctx, next_seq.call, "ph_composer.programs.schedules.create", {
      "values" => {
        "name" => "Retail weekday", "type" => "fractional", "days_per_week" => 5, "weeks_per_year" => 52,
        "start_h" => 8, "end_h" => 18, "fraction_on" => 1.0, "fraction_off" => 0.0
      }
    }).fetch("value").fetch("id")
    retail_pgm = invoke!(ctx, next_seq.call, "ph_composer.programs.programs.create", {
      "values" => retail_program_values(retail_sched)
    }).fetch("value").fetch("id")

    disable_single_dwelling!(ctx, next_seq)

    retail_ref = zone_ref(find_zone(ctx, "Retail Shop"))
    apt1_ref = zone_ref(find_zone(ctx, "Apt 1"))
    apt2_ref = zone_ref(find_zone(ctx, "Apt 2"))
    invoke!(ctx, next_seq.call, "ph_composer.programs.assign_program", {
      "zones" => [retail_ref], "program_id" => retail_pgm
    })
    invoke!(ctx, next_seq.call, "ph_composer.programs.assign_dwelling", {
      "zones" => [retail_ref], "choice" => "none"
    })
    invoke!(ctx, next_seq.call, "ph_composer.programs.assign_dwelling", {
      "zones" => [apt1_ref, apt2_ref], "choice" => "each"
    })
    invoke!(ctx, next_seq.call, "ph_composer.programs.set_counts", {
      "zone" => apt1_ref, "bedrooms" => 1, "occupants" => nil
    })
    invoke!(ctx, next_seq.call, "ph_composer.programs.set_counts", {
      "zone" => apt2_ref, "bedrooms" => 2, "occupants" => nil
    })
  end

  def disable_single_dwelling!(ctx, next_seq)
    options = query!(ctx, "ph_composer.zones.options.all", {})
    default_id = options.fetch("default_segment_id")
    options.fetch("building_segments").each do |seg|
      invoke!(ctx, next_seq.call, "ph_composer.zones.save_segment_settings", {
        "id" => seg.fetch("id"),
        "values" => seg.fetch("values").slice("name", "colour"),
        "expected_values" => seg.fetch("values").slice("name", "colour"),
        "default" => seg.fetch("id") == default_id,
        "expected_default_segment_id" => default_id,
        "extension_payloads" => { "ph_composer.programs.segment" => NON_SINGLE_DWELLING },
        "expected_extension_data" => seg.fetch("extension_data", {})
      })
    end
  end

  def configure_mechanical!(ctx, next_seq)
    retail_ref = zone_ref(find_zone(ctx, "Retail Shop"))
    apt_refs = [zone_ref(find_zone(ctx, "Apt 1")), zone_ref(find_zone(ctx, "Apt 2"))]

    configure_segment_mechanical!(ctx, next_seq, "Retail", [retail_ref], {
      "erv" => "Retail ERV", "odu_model" => "Retail ODU", "idu_model" => "Retail IDU",
      "odu" => "Retail HP-1", "idu" => "Retail HP-1.1", "hws" => "Retail DHW", "heater" => "Retail H-1"
    })
    configure_segment_mechanical!(ctx, next_seq, "Apt", apt_refs, {
      "erv" => "Apt ERV", "odu_model" => "Apt ODU", "idu_model" => "Apt IDU",
      "odu" => "Apt HP-1", "idu" => "Apt HP-1.1", "hws" => "Apt DHW", "heater" => "Apt H-1"
    })
  end

  def configure_segment_mechanical!(ctx, next_seq, _label, refs, names)
    prefix = "ph_composer.mechanical"
    erv_id = invoke!(ctx, next_seq.call, "#{prefix}.ventilators.create", {
      "values" => { "name" => names.fetch("erv"), "sensible_heat_recovery" => 0.75,
                    "latent_heat_recovery" => 0.65, "electric_efficiency_wh_m3" => 0.45 }
    }).fetch("value").fetch("id")
    serve!(ctx, next_seq, refs, "ventilator_id", erv_id)

    odu_eq = invoke!(ctx, next_seq.call, "#{prefix}.heat_pumps.outdoor_equipment.create", {
      "values" => {
        "name" => names.fetch("odu_model"), "heating_cap_17f_kw" => 6.0, "heating_cap_47f_kw" => 7.0,
        "cop_17f" => 2.3, "cop_47f" => 3.8, "cooling_rating_mode" => "eer_seer",
        "cooling_cap_95f_kw" => 6.0, "eer" => 12.5, "seer" => 20.0
      }
    }).fetch("value").fetch("id")
    idu_eq = invoke!(ctx, next_seq.call, "#{prefix}.heat_pumps.indoor_equipment.create", {
      "values" => { "name" => names.fetch("idu_model") }
    }).fetch("value").fetch("id")
    odu_id = invoke!(ctx, next_seq.call, "#{prefix}.heat_pumps.outdoor_units.create", {
      "values" => { "name" => names.fetch("odu"), "outdoor_equipment_id" => odu_eq }
    }).fetch("value").fetch("id")
    idu_id = invoke!(ctx, next_seq.call, "#{prefix}.heat_pumps.indoor_units.create", {
      "values" => { "name" => names.fetch("idu"), "indoor_equipment_id" => idu_eq, "outdoor_unit_id" => odu_id }
    }).fetch("value").fetch("id")
    serve!(ctx, next_seq, refs, "hp_indoor_unit_ids", idu_id)

    hws_id = invoke!(ctx, next_seq.call, "#{prefix}.hot_water_systems.create", {
      "values" => { "name" => names.fetch("hws") }
    }).fetch("value").fetch("id")
    invoke!(ctx, next_seq.call, "#{prefix}.hot_water_heaters.create", {
      "values" => { "name" => names.fetch("heater"), "hot_water_system_id" => hws_id, "percent_coverage" => 1.0 }
    })
    serve!(ctx, next_seq, refs, "hot_water_system_id", hws_id)
  end

  def serve!(ctx, next_seq, refs, slot, item_id)
    empty = slot == "hp_indoor_unit_ids" ? [] : nil
    invoke!(ctx, next_seq.call, "ph_composer.mechanical.serves.assign", {
      "zones" => refs.map { |ref| { "reference" => ref, "expected_values" => { slot => empty } } },
      "slot" => slot,
      "item_id" => item_id
    })
  end

  def save_segment_extensions!(ctx, next_seq, apt_seg_id, retail_seg_id)
    options = query!(ctx, "ph_composer.zones.options.all", {})
    default_id = options.fetch("default_segment_id")
    apt_seg = options.fetch("building_segments").find { |row| row["id"] == apt_seg_id }
    retail_seg = options.fetch("building_segments").find { |row| row["id"] == retail_seg_id }

    invoke!(ctx, next_seq.call, "ph_composer.zones.save_segment_settings", {
      "id" => apt_seg_id,
      "values" => apt_seg.fetch("values").slice("name", "colour"),
      "expected_values" => apt_seg.fetch("values").slice("name", "colour"),
      "default" => apt_seg_id == default_id,
      "expected_default_segment_id" => default_id,
      "extension_payloads" => {
        "ph_composer.certification.segment" => APARTMENTS_CERTIFICATION,
        "ph_composer.programs.airtightness" => APARTMENTS_AIRTIGHTNESS,
        "ph_composer.mechanical.segment" => MECHANICAL_COOLING_SETTINGS
      },
      "expected_extension_data" => apt_seg.fetch("extension_data", {})
    })
    invoke!(ctx, next_seq.call, "ph_composer.zones.save_segment_settings", {
      "id" => retail_seg_id,
      "values" => retail_seg.fetch("values").slice("name", "colour"),
      "expected_values" => retail_seg.fetch("values").slice("name", "colour"),
      "default" => retail_seg_id == default_id,
      "expected_default_segment_id" => default_id,
      "extension_payloads" => {
        "ph_composer.certification.segment" => RETAIL_CERTIFICATION,
        "ph_composer.programs.airtightness" => RETAIL_AIRTIGHTNESS,
        "ph_composer.mechanical.segment" => MECHANICAL_COOLING_SETTINGS,
        "ph_composer.foundation_interface.segment" => BLANK_SLAB_ON_GRADE
      },
      "expected_extension_data" => retail_seg.fetch("extension_data", {})
    })
  end

  def configure_climate!(ctx, next_seq)
    site = query!(ctx, "ph_composer.climate.site.get", {})
    invoke!(ctx, next_seq.call, "ph_composer.climate.site.update", {
      "values" => {
        "latitude_deg" => 40.78, "longitude_deg" => -73.97, "elevation_m" => 10.0,
        "climate_zone" => 14, "hours_from_utc" => -5
      },
      "expected_values" => site.slice("latitude_deg", "longitude_deg", "elevation_m",
                                      "climate_zone", "hours_from_utc")
    })
    invoke!(ctx, next_seq.call, "ph_composer.climate.climate.enter_values", {
      "values" => PhComposer::DeepCopy.call(MIXED_USE_CLIMATE)
    })
    invoke!(ctx, next_seq.call, "ph_composer.climate.design_temperatures.update", {
      "values" => { "heating_99_c" => -10.0, "cooling_1_c" => 35.0 },
      "expected_values" => { "heating_99_c" => nil, "cooling_1_c" => nil }
    })
  end

  def find_zone(ctx, name)
    query!(ctx, "ph_composer.zones.all", {}).fetch("zones").find { |row| row.dig("values", "name") == name } ||
      raise("Missing zone #{name}")
  end

  def zone_ref(row)
    row.fetch("reference").slice("zone_id", "zone_path")
  end

  def walk_groups(entities, parent_tx = Geom::Transformation.new, &block)
    entities.grep(Sketchup::Group).each do |group|
      tx = parent_tx * group.transformation
      yield group, tx
      walk_groups(group.entities, tx, &block)
    end
  end

  def index_faces_by_pid
    found = {}
    walk_groups(Sketchup.active_model.entities) do |group, tx|
      group.entities.grep(Sketchup::Face).each { |face| found[face.persistent_id] = [tx, face] }
    end
    found
  end

  def average_world_z_m((tx, face))
    face.vertices.sum { |vertex| vertex.position.transform(tx).z * PhComposer::FaceGeometry::INCH_TO_M } /
      face.vertices.size
  end

  def find_south_wall(faces, zone_name, y_m, max_z_m)
    zone_group = nil
    zone_tx = nil
    walk_groups(Sketchup.active_model.entities) do |group, tx|
      if group.name == zone_name
        zone_group = group
        zone_tx = tx
      end
    end
    raise "Missing zone group #{zone_name}" unless zone_group

    south = zone_group.entities.grep(Sketchup::Face).find do |face|
      pts = face.vertices.map { |vertex| vertex.position.transform(zone_tx) }
      pts.all? do |pt|
        ((pt.y * PhComposer::FaceGeometry::INCH_TO_M) - y_m).abs < 0.01 &&
          (pt.z * PhComposer::FaceGeometry::INCH_TO_M) <= max_z_m + 0.01
      end
    end
    raise "Missing south wall Face on #{zone_name}" unless south

    faces.find { |face| Array(face.fetch("reference")["entity_path"]).last == south.persistent_id } ||
      raise("No API face matched south wall persistent_id=#{south.persistent_id}")
  end
end
