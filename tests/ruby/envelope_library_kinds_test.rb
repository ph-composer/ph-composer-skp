# frozen_string_literal: true

require "digest"
require_relative "../test_helper"
require_relative "../support/library_provider_fixtures"
require_relative "../support/assembly_assignment_fixtures"

# The assemblies and window_types library kinds: each maps with local part ids worked out from the library's,
# copies with the products it names and reuses them, replaces in place keeping ids, references and part maps,
# moves the placed Windows of a resized Type, loses only a row with a bad layout, and reads back from its own
# export with every row matching.
class EnvelopeLibraryKindsTest < PhComposerTestCase
  include LibraryProviderFixtures
  include AssemblyAssignmentFixtures

  L = "ph_composer.library"
  W = PhComposer::Windows
  A = PhComposer::Assemblies
  PROVIDER = "synthetic.envelope"
  KINDS = %w[materials frames glazings psi_install_types assemblies window_types].freeze
  SIDES = W::Types::SIDES

  def setup
    super
    assignment_setup
    @context = API.connect(:session_id => @session.id, :capabilities => %w[read view model_write setup])
    @directory = Dir.mktmpdir("envelope-libraries")
    @path = File.join(@directory, "envelope.json")
    write_rows(rows)
    PhComposer::Library::Setup.add_file(:id => PROVIDER, :label => "Synthetic envelope", :path => @path)
    @generations = {}
    KINDS.each { |kind| load_kind(kind) }
    wall_zone
  end

  # One Zone with a 3 m Outdoors wall, for Assemblies and Windows to be used on.
  def wall_zone
    points = [[0, 0, 0], [3000, 0, 0], [3000, 3000, 0], [0, 3000, 0]].map { |point| Geom::Point3d.new(*point) }
    @model.entities << Sketchup::Group.new(2000, Sketchup::Entities.new([Sketchup::Face.new(2001, {},
                                                                                            :points => points)]))
    assignment_invoke("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [2000])
    assignment_classify(assignment_faces, "face_type" => { "mode" => "set", "value" => "Wall" },
                                          "boundary_condition" => { "mode" => "set", "value" => "Outdoors" })
  end

  def teardown
    FileUtils.rm_rf(@directory)
    super
  end

  def segment(id, material)
    { "id" => id, "width_mm" => 1000, "material_id" => material, "is_continuous_insulation" => false,
      "steel_stud_spacing_mm" => nil }
  end

  def wall
    { "id" => "wall-a", "name" => "Synthetic wall", "type" => "Wall", "orientation" => "first_layer_outside",
      "layers" => [{ "id" => "layer-board", "thickness_mm" => 12.5, "segments" => [segment("seg-board", "board")] },
                   { "id" => "layer-wool", "thickness_mm" => 200, "segments" => [segment("seg-wool", "wool")] }],
      "air_barrier" => { "layer_id" => "layer-board", "face" => "interior" } }
  end

  def element(id = "el-1", columns = [0, 0])
    { "id" => id, "name" => "Pane", "kind" => "glazed", "row_span" => [0, 0], "column_span" => columns,
      "glazing_id" => "glass-a", "frames" => SIDES.to_h { |side| [side, "frame-a"] },
      "installs" => SIDES.to_h { |side|
        [side, "install-a"]
      }, "operation" => { "type" => "fixed", "directions" => [] } }
  end

  def window
    { "id" => "win-a", "name" => "Synthetic window", "rows_m" => [1.5], "columns_m" => [1], "elements" => [element] }
  end

  def rows
    { "materials" => [{ "id" => "wool", "name" => "Synthetic wool", "conductivity_w_mk" => 0.035 },
                      { "id" => "board", "name" => "Synthetic board", "conductivity_w_mk" => 0.2 }],
      "frames" => [{ "id" => "frame-a", "name" => "Synthetic frame", "width_m" => 0.1, "uf_w_m2k" => 1.0,
                     "psi_g_w_mk" => 0.03 }],
      "glazings" => [{ "id" => "glass-a", "name" => "Synthetic glazing", "ug_w_m2k" => 0.6, "g_value" => 0.5 }],
      "psi_install_types" => [{ "id" => "install-a", "name" => "Synthetic install", "psi_w_mk" => 0.04,
                                "is_default" => true },
                              { "id" => "install-b", "name" => "Synthetic install, no default", "psi_w_mk" => 0.02 }],
      "assemblies" => [wall],
      "window_types" => [window, window.merge("id" => "win-bad", "name" => "Bad layout",
                                              "elements" => [element("el-1", [0, 1])])] }
  end

  def write_rows(kinds)
    write_library(@path, envelope(:kinds => kinds).merge("kind_schema_versions" => KINDS.to_h { |kind| [kind, 1] }))
  end

  def load_kind(kind, provider = PROVIDER)
    loaded = API.setup(:context => @context, :name => "#{L}.load", :params => { "provider_id" => provider,
                                                                                "kind" => kind })
    assert_equal "completed", loaded["status"], loaded.inspect
    @generations[kind] = loaded.dig("value", "generation")
    loaded.fetch("value")
  end

  def copy_params(kind, record_id, choice = "create")
    { "provider_id" => PROVIDER, "kind" => kind, "generation" => @generations.fetch(kind),
      "library_id" => "synthetic.one", "record_id" => record_id, "choice" => choice }
  end

  def copy(kind, record_id, choice = "create", **extra)
    result = assignment_invoke("#{L}.copy", copy_params(kind, record_id, choice).merge(extra.transform_keys(&:to_s)))
    assert_equal "committed", result["effect"], result.inspect
    result.fetch("value")
  end

  def rows_in(kind, provider = PROVIDER)
    assignment_query("#{L}.in_file", "provider_id" => provider, "kind" => kind,
                                     "generation" => @generations.fetch(kind)).fetch("rows")
  end

  def resolution(kind, record_id)
    rows_in(kind).find { |row| row.fetch("record_id") == record_id }.fetch("resolution")
  end

  # Replaces the local copy of a library row from the library, as reviewed; the copy then names the row as it is.
  def use_library(kind, record_id, local_id)
    candidate = resolution(kind, record_id).fetch("candidates").first
    assert candidate.fetch("source_changed"), candidate.inspect
    result = copy(kind, record_id, "use_library", :local_id => local_id,
                                                  :expected_values => candidate.fetch("expected_values"))
    after = resolution(kind, record_id)
    assert_equal ["reuse", [false]], [after.fetch("outcome"), after.fetch("candidates").map { |row|
      row.fetch("source_changed")
    }]
    result
  end

  def adapter(kind)
    PhComposer::Library::State.kind(kind, PhComposer::Registry.current).adapter
  end

  def engine
    PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
  end

  def records(kind)
    engine.ids(kind).map { |id| engine.find(kind, id) }
  end

  def worked_out(prefix, id)
    "#{prefix}_#{Digest::SHA256.hexdigest(id)[0, 12]}"
  end

  def test_each_kind_maps_with_local_part_ids_reverses_and_fingerprints_canonically
    assembly = adapter("assemblies").map.call(wall)
    assert_equal [worked_out("lyr", "layer-board"), worked_out("lyr", "layer-wool")],
                 assembly.fetch("layers").map { |layer| layer.fetch("id") }
    board = assembly.dig("layers", 0, "segments", 0)
    assert_equal [worked_out("seg", "seg-board"), "board", 200.0],
                 [board.fetch("id"), board.fetch("material_id"), assembly.dig("layers", 1, "thickness_mm")]
    assert_equal worked_out("lyr", "layer-board"), assembly.dig("air_barrier", "layer_id"), "the air barrier follows"
    assert_equal [false, "", []], assembly.values_at("ventilated_cladding", "notes", "datasheet_links")
    local = wall.merge("layers" => [wall.fetch("layers").first.merge("id" => "lyr_Ab12Cd34Ef56")],
                       "air_barrier" => { "layer_id" => "lyr_Ab12Cd34Ef56", "face" => "interior" })
    assert_equal "lyr_Ab12Cd34Ef56", adapter("assemblies").map.call(local).dig("layers", 0, "id"), "a local id stays"

    type = adapter("window_types").map.call(window)
    assert_equal [worked_out("wel", "el-1"), "glass-a", [1.0]],
                 [type.dig("elements", 0, "id"), type.dig("elements", 0, "glazing_id"), type.fetch("columns_m")]
    refute type.key?("install_depth_m"), "a depth the row leaves out stays out"
    assert_equal 0.1, adapter("window_types").map.call(window.merge("install_depth_m" => 0.1))["install_depth_m"]

    { "assemblies" => [wall, assembly], "window_types" => [window, type] }.each do |kind, (row, mapped)|
      assert_empty PhComposer::JsonSchema.validate(mapped, adapter(kind).mapped_schema), kind
      wire = adapter(kind).reverse.call(mapped.merge("id" => row.fetch("id")))
      assert_empty PhComposer::JsonSchema.validate(wire, adapter(kind).wire_schema), kind
      assert_equal mapped, adapter(kind).map.call(wire), kind
      assert_equal adapter(kind).fingerprint.call(row), adapter(kind).fingerprint.call(mapped), kind
    end
    thicker = wall.merge("layers" => [wall.fetch("layers").first.merge("thickness_mm" => 13)])
    refute_equal adapter("assemblies").fingerprint.call(wall), adapter("assemblies").fingerprint.call(thicker)

    install = adapter("psi_install_types")
    first, second = rows.fetch("psi_install_types")
    assert_equal install.map.call(first.except("is_default")), install.map.call(first)
    assert_equal install.fingerprint.call(first.except("is_default")), install.fingerprint.call(first)
    assert_equal false, install.reverse.call(install.map.call(second).merge("id" => "x")).fetch("is_default")
  end

  def test_a_bad_layout_or_a_blank_product_id_loses_its_row_and_a_product_row_needs_no_is_default
    blank = window.merge("id" => "win-blank", "name" => "Blank glazing",
                         "elements" => [element.merge("glazing_id" => "")])
    spaces = window.merge("id" => "win-spaces", "name" => "Blank frame",
                          "elements" => [element.merge("frames" => element.fetch("frames").merge("top" => "  "))])
    write_rows(rows.merge("window_types" => rows.fetch("window_types") + [blank, spaces]))
    loaded = load_kind("window_types")
    notes = loaded.fetch("warnings").map { |row| row.values_at("code", "record_id") }
    assert_includes notes, %w[library.row_semantic_invalid win-bad]
    assert_includes notes.map(&:first), "library.row_required_invalid", "the file reader names a row by index"
    assert_equal ["win-a"], rows_in("window_types").map { |row| row.fetch("record_id") }
    installs = load_kind("psi_install_types")
    assert_equal %w[install-a install-b], rows_in("psi_install_types").map { |row| row.fetch("record_id") }.sort
    assert_equal ["library.row_optional_absent"],
                 installs.fetch("warnings").select { |row| row["record_id"] == "install-b" }.map { |row| row["code"] }
  end

  def test_a_copy_brings_the_products_it_names_once_and_reuses_a_copied_one
    wool = copy("materials", "wool").fetch("local_id")
    copied = copy("assemblies", "wall-a")
    assert_equal [%w[board created], %w[wool reused]],
                 copied.fetch("dependencies").map { |row| row.values_at("record_id", "outcome") }
    board = copied.fetch("dependencies").first.fetch("local_id")
    assembly = engine.find(A::ASSEMBLY_KIND, copied.fetch("local_id"))
    assert_equal [board, wool], assembly.fetch("layers").map { |layer| layer.dig("segments", 0, "material_id") }
    assert_equal "board", assembly.dig("source", "snapshot", "layers", 0, "segments", 0, "material_id"),
                 "the attribution keeps the library row as it was"
    assert_empty A::Assembly::Schema::KIND.problems(assembly)

    type = copy("window_types", "win-a")
    assert_equal [%w[glazings created], %w[frames created], %w[psi_install_types created]],
                 type.fetch("dependencies").map { |row| row.values_at("kind", "outcome") }
    stored = engine.find(W::TYPE_KIND, type.fetch("local_id"))
    ids = type.fetch("dependencies").to_h { |row| [row.fetch("kind"), row.fetch("local_id")] }
    assert_equal [ids.fetch("glazings"), [ids.fetch("frames")], [ids.fetch("psi_install_types")]],
                 [stored.dig("elements", 0, "glazing_id"), stored.dig("elements", 0, "frames").values.uniq,
                  stored.dig("elements", 0, "installs").values.uniq]
    assert_empty W::Types::KIND.problems(stored)
    assert_equal %w[reuse reuse], [resolution("assemblies", "wall-a"), resolution("window_types", "win-a")]
      .map { |row| row.fetch("outcome") }
  end

  def test_a_replacement_keeps_the_id_the_faces_using_it_and_each_kept_layers_user_data
    local = copy("assemblies", "wall-a").fetch("local_id")
    assignment_classify(assignment_faces, assembly_intent(local))
    record = engine.find(A::ASSEMBLY_KIND, local)
    wool = record.fetch("layers").last
    layers = record.fetch("layers").map do |layer|
      layer.fetch("id") == wool.fetch("id") ? layer.merge("user_data" => { "firm.note" => "keep" }) : layer
    end
    A::Assembly::Schema::KIND.store.write(@model, record.merge("layers" => layers))
    plaster = { "id" => "layer-plaster", "thickness_mm" => 15, "segments" => [segment("seg-plaster", "board")] }
    changed = wall.merge("layers" => [wall.fetch("layers").first,
                                      wall.fetch("layers").last.merge("thickness_mm" => 250), plaster])
    write_rows(rows.merge("assemblies" => [changed]))
    load_kind("assemblies")

    assert_equal local, use_library("assemblies", "wall-a", local).fetch("local_id")
    after = engine.find(A::ASSEMBLY_KIND, local)
    assert_equal [record.dig("layers", 0, "id"), wool.fetch("id"), worked_out("lyr", "layer-plaster")],
                 after.fetch("layers").map { |layer| layer.fetch("id") }
    assert_equal [250.0, { "firm.note" => "keep" }], after.fetch("layers")[1].values_at("thickness_mm", "user_data")
    assert_equal [local], assignment_faces.map { |face| face.dig("values", "assembly_id") }.uniq
    assert_equal 1, records(A::ASSEMBLY_KIND).length
  end

  # A field the row leaves out keeps its local value, though a copy of the same row would take its default.
  def test_a_replacement_from_a_sparse_row_keeps_each_local_field_the_row_leaves_out
    assembly = copy("assemblies", "wall-a").fetch("local_id")
    type = copy("window_types", "win-a").fetch("local_id")
    local = { "orientation" => "last_layer_outside", "ventilated_cladding" => true, "notes" => "Ours",
              "datasheet_links" => ["https://example.com/wall"] }
    A::Assembly::Schema::KIND.store.write(@model, engine.find(A::ASSEMBLY_KIND, assembly).merge(local))
    W::Types::KIND.store.write(@model, engine.find(W::TYPE_KIND, type).merge("notes" => "Ours"))
    sparse = wall.slice("id", "name", "layers").merge("layers" => [wall.fetch("layers").first])
    write_rows(rows.merge("assemblies" => [sparse], "window_types" => [window.merge("rows_m" => [1.6])]))
    %w[assemblies window_types].each { |kind| load_kind(kind) }

    use_library("assemblies", "wall-a", assembly)
    use_library("window_types", "win-a", type)
    after = engine.find(A::ASSEMBLY_KIND, assembly)
    assert_equal local.merge("type" => "Wall", "air_barrier" => wall.fetch("air_barrier").merge(
      "layer_id" => worked_out("lyr", "layer-board")
    )), after.slice(*local.keys, "type", "air_barrier")
    assert_equal 1, after.fetch("layers").length
    assert_equal [[1.6], "Ours"], engine.find(W::TYPE_KIND, type).values_at("rows_m", "notes")
  end

  def test_a_resized_type_moves_its_placed_windows_and_keeps_its_own_install_depth
    local = copy("window_types", "win-a").fetch("local_id")
    placed = assignment_invoke("#{W::FEATURE_ID}.units.place", "placements" => [
      { "host" => assignment_faces.first.fetch("reference"), "type_id" => local, "anchor" => "sill_center",
        "offsets" => { "x_m" => 20.0, "y_m" => 20.0 } }
    ])
    assert_equal "completed", placed.fetch("status"), placed.inspect
    stored = engine.find(W::TYPE_KIND, local)
    elements = stored.fetch("elements").map { |element| element.merge("user_data" => { "firm.note" => "keep" }) }
    W::Types::KIND.store.write(@model, stored.merge("install_depth_m" => 0.15, "elements" => elements))
    width = lambda do
      outline = assignment_query("#{W::FEATURE_ID}.units.outlines").fetch("units").first.fetch("outline_m")
      extents = outline.transpose.map { |axis| axis.max - axis.min }
      extents.max.round(6)
    end
    assert_equal 1.5, width.call
    write_rows(rows.merge("window_types" => [window.merge("rows_m" => [2.0])]))
    load_kind("window_types")

    use_library("window_types", "win-a", local)
    assert_equal 2.0, width.call
    after = engine.find(W::TYPE_KIND, local)
    assert_equal [[2.0], 0.15], after.values_at("rows_m", "install_depth_m")
    assert_equal [[worked_out("wel", "el-1"), { "firm.note" => "keep" }]],
                 after.fetch("elements").map { |element| element.values_at("id", "user_data") }
  end

  # A replacement whose Window no longer fits its wall refuses as the Builder's edit does, and writes nothing: not
  # the Type, not the Window, not the Glazing it would have brought.
  def test_a_replacement_that_no_longer_fits_its_wall_refuses_and_writes_nothing
    local = copy("window_types", "win-a").fetch("local_id")
    placed = assignment_invoke("#{W::FEATURE_ID}.units.place", "placements" => [
      { "host" => assignment_faces.first.fetch("reference"), "type_id" => local, "anchor" => "sill_center",
        "offsets" => { "x_m" => 20.0, "y_m" => 20.0 } }
    ])
    assert_equal "completed", placed.fetch("status"), placed.inspect
    outlines = assignment_query("#{W::FEATURE_ID}.units.outlines")
    glass = { "id" => "glass-b", "name" => "Second glazing", "ug_w_m2k" => 0.5, "g_value" => 0.4 }
    tall = window.merge("rows_m" => [60.0], "elements" => [element.merge("glazing_id" => "glass-b")])
    write_rows(rows.merge("glazings" => rows.fetch("glazings") + [glass], "window_types" => [tall]))
    %w[glazings window_types].each { |kind| load_kind(kind) }
    before = [engine.find(W::TYPE_KIND, local), records(W::GLAZING_KIND).length, @session.revision]

    candidate = resolution("window_types", "win-a").fetch("candidates").first
    refused = assignment_invoke("#{L}.copy", copy_params("window_types", "win-a", "use_library")
      .merge("local_id" => local, "expected_values" => candidate.fetch("expected_values")))
    assert_equal %w[window.overhang none], refused.values_at("code", "effect"), refused.inspect
    assert_equal before, [engine.find(W::TYPE_KIND, local), records(W::GLAZING_KIND).length, @session.revision]
    assert_equal outlines, assignment_query("#{W::FEATURE_ID}.units.outlines")
  end

  # A stored Type may hold a partly shared edge, which only its export preflight reports: it still reads as a local
  # record, so other Types copy, and it exports.
  def test_a_local_type_with_a_partly_shared_edge_reads_copies_beside_and_exports
    empty = SIDES.to_h { |side| [side, nil] }
    cells = [[[0, 1], [0, 0], "glazed"], [[0, 0], [1, 1], "glazed"], [[1, 1], [1, 1], "empty"]]
    elements = cells.each_with_index.map do |(row_span, column_span, kind), index|
      { "id" => "wel_AAAAAAAAAAA#{index}", "name" => "Cell", "kind" => kind, "row_span" => row_span,
        "column_span" => column_span, "glazing_id" => nil, "frames" => empty, "installs" => empty, "operation" => nil }
    end
    values = { "name" => "Partly shared", "rows_m" => [1.0, 1.0], "columns_m" => [1.0, 1.0], "elements" => elements }
    created = assignment_invoke("#{W::FEATURE_ID}.types.create", "values" => values)
    assert_equal "completed", created.fetch("status"), created.inspect
    stored = engine.find(W::TYPE_KIND, created.dig("value", "id"))
    assert_raises(PhComposer::CodedError) { W::Installs.validate(stored) }

    assert_equal "create", resolution("window_types", "win-a").fetch("outcome")
    copy("window_types", "win-a")
    path = File.join(@directory, "partly.json")
    context = API.connect(:session_id => @session.id, :capabilities => %w[read export model_write view])
    approval = PhComposer::NativeApproval::Granted.new(:path => path, :replace => false)
    result = PhComposer::Dispatch.new.file_export(context, "#{L}.export_file", { "kinds" => ["window_types"] },
                                                  :approval => approval)
    assert_equal "completed", result["status"], result.inspect
    assert_equal ["Partly shared", "Synthetic window"],
                 JSON.parse(File.read(path)).dig("kinds", "window_types").map { |row| row.fetch("name") }.sort
  end

  # Every row of an export of copied records reads back as the record it came from.
  def test_an_export_reads_back_with_every_row_matching_its_local_record
    copy("assemblies", "wall-a")
    copy("window_types", "win-a")
    path = File.join(@directory, "export.json")
    context = API.connect(:session_id => @session.id, :capabilities => %w[read export model_write view])
    approval = PhComposer::NativeApproval::Granted.new(:path => path, :replace => false)
    result = PhComposer::Dispatch.new.file_export(context, "#{L}.export_file", { "kinds" => KINDS },
                                                  :approval => approval)
    assert_equal "completed", result["status"], result.inspect
    exported = JSON.parse(File.read(path))
    assert_equal [2, 1, 1, 1, 1, 1], KINDS.map { |kind| exported.dig("kinds", kind).length }
    assert_equal [false], exported.dig("kinds", "psi_install_types").map { |row| row.fetch("is_default") }
    PhComposer::Library::Setup.add_file(:id => "synthetic.export", :label => "Exported", :path => path)
    KINDS.each do |kind|
      load_kind(kind, "synthetic.export")
      rows_in(kind, "synthetic.export").each do |row|
        resolved = row.fetch("resolution")
        assert_equal ["reuse", [[]]], [resolved.fetch("outcome"), resolved.fetch("candidates").map { |candidate|
          candidate.fetch("differences")
        }], "#{kind} #{row.fetch('record_id')}"
      end
    end
  end

  def test_describe_names_each_kinds_dependencies
    assemblies = API.describe(:name => A::AssemblyLibrary::NAME)
    types = API.describe(:name => W::TypeLibrary::NAME)
    assert_equal [["materials"], false], [assemblies.dig("dependencies", "kinds"),
                                          assemblies.dig("assignment", "supported")]
    assert_equal [%w[frames glazings psi_install_types], false], [types.dig("dependencies", "kinds").sort,
                                                                  types.dig("assignment", "supported")]
  end
end
