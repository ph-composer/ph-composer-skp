# frozen_string_literal: true

# A synthetic saved PH-Navigator project, schema 11: one wall Assembly over two Materials, and one two-element Window
# Type over two Frames, a Glazing and two installation products, one of them the project's default. An early version
# of PH-Composer copied such a project with a one-time script. What the script wrote for `scripted_project` is kept
# in ph_navigator_script_records.json, by collection and project id, so the library can be compared with it.
module PhNavigatorProject
  SCRIPT_RECORDS = File.join(__dir__, "ph_navigator_script_records.json")
  # Each collection's authoring operations, in the order the script created the records.
  SCRIPT_CREATES = {
    "materials" => "ph_composer.assemblies.materials", "frames" => "ph_composer.windows.frames",
    "glazings" => "ph_composer.windows.glazings", "psi_install_types" => "ph_composer.windows.psi_install_types",
    "assemblies" => "ph_composer.assemblies.assemblies", "window_types" => "ph_composer.windows.types"
  }.freeze
  PROJECT_NUMBER = "SYN-4417"
  SIDES = %w[top right bottom left].freeze

  def project(number: PROJECT_NUMBER, name: "Synthetic project")
    { "schema_version" => 11, "project" => { "name" => name, "bt_number" => number },
      "tables" => { "assemblies" => [assembly], "apertures" => [aperture], "project_materials" => materials,
                    "project_frames" => frames, "project_glazings" => [glazing],
                    "aperture_install_types" => { "field_defs" => [], "rows" => psi_types } } }
  end

  # The project the script's kept records came from. One Layer's id is already in a local id's form.
  def scripted_project
    JSON.parse(JSON.generate(project).gsub("lyr_stud", "lyr_Ab12Cd34Ef56"))
  end

  def script_records
    JSON.parse(File.read(SCRIPT_RECORDS))
  end

  # Creates the script's records in the open Model as the script did: one authoring action for each, products first,
  # with where each came from in `user_data`.
  def author_script_records(session)
    context = PhComposer::API.connect(:session_id => session.id, :capabilities => %w[read model_write])
    kept = script_records
    sequence = 0
    created = {}
    kept.fetch("records").each do |collection, rows|
      rows.each do |id, values|
        user_data = { "ph_navigator" => kept.fetch("source").merge("source_id" => id) }
        outcome = PhComposer::API.invoke(
          :context => context, :name => "#{SCRIPT_CREATES.fetch(collection)}.create",
          :params => { "values" => with_local_products(values, created), "user_data" => user_data },
          :request => { "sequence" => sequence += 1, "expected_revision" => session.revision }
        )
        assert_equal "committed", outcome["effect"], outcome.inspect
        created[id] = outcome.fetch("value").fetch("id")
      end
    end
  end

  # `value` with each project product id it holds replaced by the local record created for it. The provenance in
  # `user_data` keeps the project's own ids.
  def with_local_products(value, created)
    case value
    when Hash
      value.to_h { |key, child| [key, key == "user_data" ? child : with_local_products(child, created)] }
    when Array then value.map { |child| with_local_products(child, created) }
    when String then created.fetch(value, value)
    else value
    end
  end

  # The download of a full result: the saved version under `body`.
  def full_result(body = project, source: "version")
    { "source" => source, "project_id" => "synthetic-project", "version_id" => "synthetic-version", "body" => body }
  end

  def assembly
    stud = [segment("a", 0, 40, "pmat_timber"), segment("b", 1, 360, "pmat_wool"),
            segment("c", 2, 40, "pmat_timber")]
    continuous = segment("insulation", 0, 440, "pmat_wool").merge("is_continuous_insulation" => true)
    { "id" => "asm_wall", "name" => "Wall", "type" => "wall", "orientation" => "last_layer_outside",
      "exterior_condition" => "ventilated", "air_barrier" => { "layer_id" => "lyr_stud", "face" => "interior" },
      "layers" => [{ "id" => "lyr_continuous", "order" => 1, "thickness_mm" => 64, "segments" => [continuous] },
                   { "id" => "lyr_stud", "order" => 0, "thickness_mm" => 144, "segments" => stud.reverse }] }
  end

  def segment(key, order, width, material)
    { "id" => "seg_#{key}", "order" => order, "width_mm" => width, "project_material_id" => material }
  end

  def aperture
    { "id" => "apt_window", "name" => "Window", "row_heights_mm" => [1400], "column_widths_mm" => [620, 780],
      "sill_height_mm" => 900, "elements" => [element("left", 0, "right"), element("right", 1, "left")] }
  end

  def element(side, column, shared)
    slots = SIDES.to_h { |edge| [edge, "pfrm_edge"] }.merge(shared => "pfrm_mull")
    row = { "id" => "aptel_#{side}", "name" => side.capitalize, "row_span" => [0, 0],
            "column_span" => [column, column], "frames" => slots, "glazing_id" => "pglz_clear",
            "installs" => { "bottom" => "apit_sill" } }
    if column.zero?
      row.fetch("installs")["right"] = "apit_sill"
      row.merge!("operation" => { "type" => "swing", "directions" => %w[left down] },
                 "nfrc_whole_window_u_w_m2k" => 0.97)
    end
    row
  end

  def materials
    [{ "id" => "pmat_timber", "name" => "Timber", "category" => "wood", "conductivity_w_mk" => 0.12 },
     { "id" => "pmat_wool", "name" => "Wool", "category" => "insulation", "conductivity_w_mk" => 0.037,
       "vapor_diffusion_resistance_mu" => 2 }]
  end

  def frames
    [{ "id" => "pfrm_edge", "name" => "Edge", "width_mm" => 65, "u_value_w_m2k" => 0.9, "psi_g_w_mk" => 0.03 },
     { "id" => "pfrm_mull", "name" => "Mull", "width_mm" => 72, "u_value_w_m2k" => 0.95, "psi_g_w_mk" => 0.031 }]
  end

  def glazing
    { "id" => "pglz_clear", "name" => "Clear", "u_value_w_m2k" => 0.6, "g_value" => 0.52 }
  end

  def psi_types
    [{ "id" => "apit_default", "custom_values" => { "name" => "Default", "psi_w_mk" => 0.031 } },
     { "id" => "apit_sill", "custom_values" => { "name" => "Sill", "psi_w_mk" => 0.056 } }]
  end
end
