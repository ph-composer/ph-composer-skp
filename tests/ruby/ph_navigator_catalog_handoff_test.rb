# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../tools/examples/authoring/ph_navigator_catalog_handoff"

class PhNavigatorCatalogHandoffTest < PhComposerTestCase
  HANDOFF = PhComposerPhNavigatorCatalogHandoff
  MATERIALS = "ph_composer.assemblies.materials"
  ASSEMBLIES = "ph_composer.assemblies.assemblies"
  WINDOWS = "ph_composer.windows.types"
  BT_NUMBER = "TEST624"

  def test_transfers_a_reviewed_saved_catalog_through_public_authoring
    with_source(project) do |path|
      review = HANDOFF.plan(path)
      assert_equal({ "materials" => 2, "frames" => 2, "glazings" => 1, "psi_install_types" => 2,
                     "assemblies" => 1, "window_types" => 1 }, review.fetch("counts"))
      assert_equal BT_NUMBER, review.dig("source", "project_bt_number")
      assert_omits(review, "pmat_wool", "vapor_diffusion_resistance_mu")
      refute(review.fetch("omissions").any? { |row| row["at"] == "pmat_timber" && row["fields"].include?("category") })
      assert_omits(review, "apt_window", "sill_height_mm")
      assert_omits(review, "aptel_left", "nfrc_whole_window_u_w_m2k")
      assert_omits(review, "aptel_left", "installs.right")
      receipt = HANDOFF.import(path, :expected_digest => review.fetch("digest"))
      assert_equal "completed", receipt.fetch("status"), receipt.inspect

      ids = receipt.fetch("created")
      assert_transferred_structure(ids, review)
      assert_transferred_opening(ids)
      error = assert_raises(ArgumentError) { HANDOFF.import(path, :expected_digest => review.fetch("digest")) }
      assert_match(/blank catalog/, error.message)
      assert_equal 2, inventory(MATERIALS).length
    end
  end

  def test_review_digest_binds_unchanged_json_to_version_provenance
    names = %w[project-aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa.json project-bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb.json]
    with_source(project, filename: names.first) do |first|
      reviewed = HANDOFF.plan(first)
      assert_equal "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", reviewed.dig("source", "version_id")
      second = File.join(File.dirname(first), names.last)
      File.write(second, File.read(first))
      current = HANDOFF.plan(second)
      assert_equal reviewed.dig("source", "document_sha256"), current.dig("source", "document_sha256")
      refute_equal reviewed.fetch("digest"), current.fetch("digest")
      assert_raises(ArgumentError) { HANDOFF.import(second, :expected_digest => reviewed.fetch("digest")) }
      assert_empty inventory(MATERIALS)
    end
  end

  def test_blocks_incomplete_references_and_geometry_during_review
    missing = project
    missing.dig("tables", "assemblies", 0, "layers", 1, "segments", 1)["project_material_id"] = "pmat_missing"
    with_source(missing) do |path|
      error = assert_raises(ArgumentError) { HANDOFF.plan(path) }
      assert_match(/missing materials record pmat_missing/, error.message)
    end

    partial = project
    window = partial.dig("tables", "apertures", 0)
    window["row_heights_mm"] = [800, 600]
    window["elements"][0]["row_span"] = [0, 1]
    window["elements"] << { "id" => "aptel_void", "name" => "Empty", "kind" => "void",
                            "row_span" => [1, 1], "column_span" => [1, 1] }
    with_source(partial) do |path|
      error = assert_raises(ArgumentError) { HANDOFF.plan(path) }
      assert_match(/partly shared/, error.message)
      assert_empty inventory(MATERIALS)
    end
  end

  def test_referenced_install_products_need_an_explicit_value
    %w[apit_default apit_sill].each do |id|
      source = project
      product = source.dig("tables", "aperture_install_types", "rows").find { |row| row.fetch("id") == id }
      product.fetch("custom_values").delete("psi_w_mk")
      with_source(source) do |path|
        error = assert_raises(ArgumentError) { HANDOFF.plan(path) }
        assert_match(/#{id} needs an explicit Ψ-install value/, error.message)
        assert_empty inventory(MATERIALS)
      end

      product.fetch("custom_values")["psi_w_mk"] = 0.0
      with_source(source) { |path| assert_equal 2, HANDOFF.plan(path).dig("counts", "psi_install_types") }
    end
  end

  def test_refuses_a_draft_envelope
    with_source({ "source" => "draft", "body" => project }) do |path|
      error = assert_raises(ArgumentError) { HANDOFF.plan(path) }
      assert_match(/saved PH-Navigator version/, error.message)
    end
  end

  # Simulate a real edit by another public client between two authoring operations.
  class CompetingClient < AuthoringExample::Client
    def send_invoke(name, params, request)
      outcome = super
      return outcome if @competed || outcome["effect"] != "committed"

      @competed = true
      other = AuthoringExample::Client.new
      changed = other.invoke("#{MATERIALS}.create", "values" => { "name" => "Concurrent record" })
      raise changed.inspect unless changed["effect"] == "committed"

      outcome
    end
  end

  def test_partial_receipt_reports_committed_ids_after_stale_revision
    with_source(project) do |path|
      digest = HANDOFF.plan(path).fetch("digest")
      result = HANDOFF.import(path, :expected_digest => digest, :client => CompetingClient.new)
      assert_equal "partial", result.fetch("status")
      assert_equal "revision.stale", result.dig("problem", "code")
      assert_equal "pmat_wool", result.fetch("source_id")
      assert_equal ["pmat_timber"], result.dig("created", "materials").keys
      assert_empty result.dig("created", "assemblies")
      assert_equal ["Concurrent record", "Timber"], inventory(MATERIALS).map { |row| row.dig("values", "name") }.sort
    end
  end

  private

  def assert_transferred_structure(ids, review)
    wall = inventory(ASSEMBLIES).first
    assert_equal ids.dig("assemblies", "asm_wall"), wall.fetch("id")
    assert_equal review.fetch("source").merge("source_id" => "asm_wall"), wall.dig("user_data", "ph_navigator")
    values = wall.fetch("values")
    assert_equal "last_layer_outside", values.fetch("orientation")
    stud, continuous = values.fetch("layers")
    assert_equal [144, 64], [stud, continuous].map { |layer| layer.fetch("thickness_mm") }
    assert_equal [40, 360, 40], stud.fetch("segments").map { |segment| segment.fetch("width_mm") }
    assert_equal %w[pmat_timber pmat_wool pmat_timber].map { |id| ids.dig("materials", id) },
                 stud.fetch("segments").map { |segment| segment.fetch("material_id") }
    segment = continuous.fetch("segments").first
    assert_equal ids.dig("materials", "pmat_wool"), segment.fetch("material_id")
    timber = inventory(MATERIALS).find { |row| row.fetch("id") == ids.dig("materials", "pmat_timber") }
    assert_equal "woods", timber.dig("values", "category")
    assert segment.fetch("is_continuous_insulation")
    assert_equal "seg_insulation", segment.dig("user_data", "ph_navigator", "source_id")
    assert_equal [stud.fetch("id"), "interior"], values.fetch("air_barrier").values_at("layer_id", "face")
  end

  def assert_transferred_opening(ids)
    row = inventory(WINDOWS).first
    assert_equal ids.dig("window_types", "apt_window"), row.fetch("id")
    values = row.fetch("values")
    assert_equal [[1.4], [0.62, 0.78]], values.values_at("rows_m", "columns_m")
    left, right = values.fetch("elements")
    assert_equal [[0, 0], [1, 1]], [left, right].map { |element| element.fetch("column_span") }
    assert_equal %w[aptel_left aptel_right], [left, right].map { |e| e.dig("user_data", "ph_navigator", "source_id") }
    assert_equal ids.dig("glazings", "pglz_clear"), left.fetch("glazing_id")
    assert_equal left.fetch("glazing_id"), right.fetch("glazing_id")
    assert_equal %w[pfrm_edge pfrm_mull pfrm_edge pfrm_edge].map { |id| ids.dig("frames", id) },
                 left.fetch("frames").values_at(*HANDOFF::SIDES)
    assert_equal %w[pfrm_edge pfrm_edge pfrm_edge pfrm_mull].map { |id| ids.dig("frames", id) },
                 right.fetch("frames").values_at(*HANDOFF::SIDES)
    assert_equal [ids.dig("psi_install_types", "apit_default"), nil,
                  ids.dig("psi_install_types", "apit_sill"), ids.dig("psi_install_types", "apit_default")],
                 left.fetch("installs").values_at(*HANDOFF::SIDES)
    assert_equal "fixed", right.dig("operation", "type")
    assert_equal "swing", left.dig("operation", "type")
  end

  def assert_omits(plan, id, field)
    assert(plan.fetch("omissions").any? { |row| row["at"] == id && Array(row["fields"]).include?(field) })
  end

  def with_source(document, filename: "fixture.json")
    Dir.mktmpdir do |directory|
      path = File.join(directory, filename)
      File.write(path, JSON.generate(document))
      yield path
    end
  end

  def inventory(prefix)
    reply = AuthoringExample::Client.new.query("#{prefix}.all")
    assert_equal "completed", reply.fetch("status"), reply.inspect
    reply.fetch("value").fetch("records")
  end

  def project
    { "schema_version" => 11, "project" => { "name" => "Synthetic", "bt_number" => BT_NUMBER },
      "tables" => { "assemblies" => [assembly], "apertures" => [aperture], "project_materials" => materials,
                    "project_frames" => frames, "project_glazings" => [glazing],
                    "aperture_install_types" => { "field_defs" => [], "rows" => psi_types } } }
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
    slots = HANDOFF::SIDES.to_h { |edge| [edge, "pfrm_edge"] }.merge(shared => "pfrm_mull")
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
