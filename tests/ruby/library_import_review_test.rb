# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/assembly_assignment_fixtures"
require_relative "../support/fixture_files"
require_relative "../support/library_provider_fixtures"

# Owns tests/fixtures/library/import_review.json: one library compared with one Model, as the panel's import dialog
# reads it, with every state in it. The dialog's JavaScript tests and the UI preview show these answers, so what they
# draw is what Ruby sends. The items the dialog sends back for one set of answers are in
# tests/support/library_import_items.json: its JavaScript test asserts them and this one imports them, so neither side
# can drift from the other. Every value is synthetic.
class LibraryImportReviewTest < PhComposerTestCase
  include AssemblyAssignmentFixtures
  include FixtureFiles
  include LibraryProviderFixtures

  L = "ph_composer.library"
  W = PhComposer::Windows
  A = PhComposer::Assemblies
  SIDES = W::Types::SIDES
  PROVIDER = "synthetic.project"
  ITEMS = File.expand_path("../support/library_import_items.json", __dir__)
  GOLDEN = File.expand_path("../fixtures/library/import_review.json", __dir__)
  KINDS = %w[materials frames glazings psi_install_types assemblies window_types].freeze
  # A record id minted for this run: its kind's prefix and twelve letters or digits.
  MINTED = /\b(asm|mat|frm|glz|psi|wnt)_[A-Za-z0-9]{12}\b/.freeze

  def setup
    super
    assignment_setup
    @context = API.connect(:session_id => @session.id, :capabilities => %w[read view model_write setup])
    @directory = Dir.mktmpdir("library-import-review")
    @path = File.join(@directory, "library.json")
  end

  def teardown
    FileUtils.rm_rf(@directory)
    super
  end

  def material(id, name, conductivity, extra = {})
    { "id" => id, "name" => name, "category" => "insulation", "conductivity_w_mk" => conductivity }.merge(extra)
  end

  def layer(id, thickness, material, extra = [])
    segments = [[material, 1000]] + extra
    { "id" => id, "thickness_mm" => thickness, "segments" => segments.each_with_index.map do |(name, width), index|
      { "id" => "#{id}-#{index}", "width_mm" => width, "material_id" => name, "is_continuous_insulation" => false,
        "steel_stud_spacing_mm" => nil }
    end }
  end

  def assembly(id, name, layers, extra = {})
    { "id" => id, "name" => name, "type" => "Wall", "orientation" => "first_layer_outside",
      "exterior_condition" => "Outdoors", "layers" => layers }.merge(extra)
  end

  def window(id, name, rows_m, glazing = "glass-double")
    element = { "id" => "#{id}-pane", "name" => "Pane", "kind" => "glazed", "row_span" => [0, 0],
                "column_span" => [0, 0], "glazing_id" => glazing,
                "frames" => SIDES.to_h { |side| [side, "frame-wood"] },
                "installs" => SIDES.to_h { |side| [side, "install-default"] },
                "operation" => { "type" => "fixed", "directions" => [] } }
    { "id" => id, "name" => name, "rows_m" => rows_m, "columns_m" => [1.0], "elements" => [element] }
  end

  # The library as it was first imported.
  def first_version
    { "materials" => [material("gypsum", "Gypsum board", 0.2, "category" => "finishes"),
                      material("mineral-wool", "Mineral wool", 0.036), material("cellulose", "Cellulose", 0.039),
                      material("plywood", "Plywood", 0.12, "category" => "woods"),
                      material("fiberboard", "Wood fiberboard", 0.045)],
      "frames" => [{ "id" => "frame-wood", "name" => "Wood frame", "width_m" => 0.11, "uf_w_m2k" => 1.1,
                     "psi_g_w_mk" => 0.035 }],
      "glazings" => [{ "id" => "glass-double", "name" => "Double glazing", "ug_w_m2k" => 1.1, "g_value" => 0.55 }],
      "psi_install_types" => [{ "id" => "install-default", "name" => "Default", "psi_w_mk" => 0.04,
                                "is_default" => true }],
      "assemblies" => [assembly("wall", "Exterior wall", [layer("board", 12.5, "plywood"),
                                                          layer("cavity", 140, "cellulose"),
                                                          layer("lining", 12.5, "gypsum")]),
                       assembly("floor", "Ground floor", [layer("slab", 100, "fiberboard")], "type" => "Floor")],
      "window_types" => [window("window-a", "Window A", [1.5]), window("window-b", "Window B", [1.2])] }
  end

  # The same library later: a changed wall, Material, Glazing and Window Type, new rows, one no Assembly names, a
  # row naming a Material the library lacks, a row that cannot be read, and one row fewer.
  def second_version
    library = first_version
    materials = library.fetch("materials")
    materials.reject! { |row| row.fetch("id") == "fiberboard" }
    materials.find { |row| row.fetch("id") == "mineral-wool" }["conductivity_w_mk"] = 0.034
    materials.find { |row| row.fetch("id") == "plywood" }["conductivity_w_mk"] = 0.13
    materials << material("cork", "Cork board", 0.04) << material("felt", "Roofing felt", 0.17)
    materials << material("brick", "Brick", 0.77, "category" => "masonry") << material("slate", "Slate", 2.2)
    library["glazings"] = [{ "id" => "glass-double", "name" => "Double glazing", "ug_w_m2k" => 1.0,
                             "g_value" => 0.5 },
                           { "id" => "glass-triple", "name" => "Triple glazing", "ug_w_m2k" => 0.6,
                             "g_value" => 0.5 }]
    library["assemblies"] = [
      assembly("wall", "Exterior wall",
               [layer("board", 12.5, "plywood"), layer("outer", 60, "mineral-wool"),
                layer("cavity", 140, "cellulose", [["plywood", 38]])], "notes" => "Service cavity left out."),
      assembly("roof", "Roof", [layer("felt", 5, "felt"), layer("cork", 200, "cork")], "type" => "RoofCeiling"),
      assembly("facade", "Brick facade", [layer("brick", 102, "brick")]),
      assembly("lost", "Party wall", [layer("lost", 100, "missing")])
    ]
    library["window_types"] = [window("window-a", "Window A", [1.8], "glass-triple"),
                               window("window-b", "Window B", [1.2]), window("window-c", "Window C", [0.6]),
                               window("window-bad", "Bad layout", [1.0]).merge("columns_m" => [1, 1])]
    library
  end

  def load_library(kinds)
    write_library(@path, envelope(:kinds => kinds)
                           .merge("kind_schema_versions" => KINDS.to_h { |kind| [kind, 1] },
                                  "library" => { "id" => "synthetic.project", "name" => "Synthetic project" }))
    @generations = KINDS.to_h do |kind|
      loaded = API.setup(:context => @context, :name => "#{L}.load",
                         :params => { "provider_id" => PROVIDER, "kind" => kind })
      assert_equal "completed", loaded["status"], loaded.inspect
      [kind, loaded.dig("value", "generation")]
    end
  end

  def compare
    assignment_query("#{L}.compare", "provider_id" => PROVIDER, "generations" => @generations, "limit" => 500)
  end

  def write(name, params)
    result = assignment_invoke(name, params)
    assert_equal "committed", result["effect"], result.inspect
    result.fetch("value")
  end

  def import_everything
    items = compare.fetch("rows").map do |row|
      row.slice("kind", "library_id", "record_id", "expected_digest").merge("choice" => row.fetch("default_choice"))
    end
    write("#{L}.import", "provider_id" => PROVIDER, "generations" => @generations, "items" => items)
  end

  def record(kind, name)
    engine = PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
    engine.ids(kind).map { |id| engine.find(kind, id) }.find { |row| row.fetch("name") == name }
  end

  def edit_material(name, values)
    current = record(A::MATERIAL_KIND, name)
    write("ph_composer.assemblies.materials.update", "id" => current.fetch("id"), "values" => values,
                                                     "expected_values" => current.slice(*values.keys))
  end

  # A Zone whose four walls use the Exterior wall, with one Window A in the first.
  def place_building
    points = [[0, 0, 0], [3000, 0, 0], [3000, 3000, 0], [0, 3000, 0]].map { |point| Geom::Point3d.new(*point) }
    face = Sketchup::Face.new(2001, {}, :points => points)
    @model.entities << Sketchup::Group.new(2000, Sketchup::Entities.new([face]))
    write("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [2000])
    set = ->(value) { { "mode" => "set", "value" => value } }
    assignment_classify(assignment_faces, "face_type" => set.call("Wall"), "boundary_condition" => set.call("Outdoors"),
                                          "assembly_id" => set.call(record(A::ASSEMBLY_KIND, "Exterior wall")["id"]))
    [15.0, 50.0].each do |x_m|
      write("#{W::FEATURE_ID}.units.place",
            "placements" => [{ "host" => assignment_faces.first.fetch("reference"),
                               "type_id" => record(W::TYPE_KIND, "Window A").fetch("id"), "anchor" => "sill_center",
                               "offsets" => { "x_m" => x_m, "y_m" => 20.0 } }])
    end
  end

  # The edits made here since the first import, and the records made under names the library uses later.
  def edit_here
    edit_material("Cellulose", "conductivity_w_mk" => 0.042, "notes" => "Dense-packed, as built.")
    edit_material("Plywood", "conductivity_w_mk" => 0.14)
    write("ph_composer.assemblies.materials.create", "values" => { "name" => "Cork board",
                                                                   "conductivity_w_mk" => 0.05 })
    write("ph_composer.assemblies.materials.create", "values" => { "name" => "Roofing felt",
                                                                   "category" => "insulation",
                                                                   "conductivity_w_mk" => 0.17 })
    wall = record(A::ASSEMBLY_KIND, "Exterior wall")
    kept = wall.merge("layers" => wall.fetch("layers")[0..1] +
                                  [wall.fetch("layers")[2].merge("user_data" => { "firm.note" => "Fire rated" })])
    A::Assembly::Schema::KIND.store.write(@model, kept)
    twin = record(A::MATERIAL_KIND, "Mineral wool")
    copy = write("ph_composer.assemblies.materials.create", "values" => { "name" => "Mineral wool, north wing",
                                                                          "conductivity_w_mk" => 0.04 })
    stored = A::Materials::Schema::KIND.store.read(@model, copy.fetch("id"))
    A::Materials::Schema::KIND.store.write(@model, stored.merge("source" => twin.fetch("source")))
  end

  # The same bytes every run: a minted record id by its first appearance, and a digest by its row.
  def stable(value, ids)
    case value
    when Hash then value.to_h { |key, child| [key, stable(child, ids)] }
    when Array then value.map { |child| stable(child, ids) }
    when String
      value.gsub(MINTED) do |id|
        ids[id] ||= "#{Regexp.last_match(1)}_#{format('%012d', ids.length + 1)}"
      end
    else value
    end
  end

  # An item the dialog sends, for this run's row and its record here of the label the item gives.
  def item(row, sent)
    found = row.slice("kind", "library_id", "record_id", "expected_digest").merge("choice" => sent.fetch("choice"))
    if sent["record_here"]
      here = row.fetch("candidates").find { |each| each.fetch("display_label") == sent.fetch("record_here") }
      found["local_id"] = here.fetch("id")
    end
    return found unless sent["default_installation"]

    found.merge("assignment" => { "mode" => "model_default", "expected_settings" => W::Settings.read(@model) })
  end

  def test_the_items_the_dialog_sends_import_in_one_step
    review_later_version
    rows = compare.fetch("rows").to_h { |row| [row.values_at("kind", "record_id"), row] }
    items = JSON.parse(File.read(ITEMS)).map { |sent| item(rows.fetch(sent.values_at("kind", "record_id")), sent) }
    before = @model.operations.length
    value = write("#{L}.import", "provider_id" => PROVIDER, "generations" => @generations, "items" => items)
    assert_equal before + 1, @model.operations.length
    assert_equal items.length, value.values_at("created", "updated", "linked", "kept").sum
    assert_equal record(W::PSI_INSTALL_KIND, "Default").fetch("id"),
                 W::Settings.read(@model).fetch("default_psi_install_id")
    states = compare.fetch("states")
    assert_equal [nil, nil, nil], states.values_at("library_changed", "both_changed", "same_name"), states.inspect
  end

  # The Model and the library as the review finds them.
  def review_later_version
    import_first_version
    place_building
    edit_here
    load_library(second_version)
  end

  def test_the_review_the_dialog_reads
    review_later_version
    page = compare
    assert_equal PhComposer::Library::ImportPlan::STATES.sort, page.fetch("states").keys.sort
    page.fetch("rows").each_with_index do |row, index|
      row["expected_digest"] = format("%064d", index + 1) if row["expected_digest"]
      # Two local copies are listed in the order of their minted ids, so by label here.
      row["candidates"] = row.fetch("candidates").sort_by { |candidate| candidate.fetch("display_label") }
    end
    catalog = assignment_query("#{L}.catalog", "provider_id" => PROVIDER, "kind" => "psi_install_types",
                                               "generation" => @generations.fetch("psi_install_types"))
    provider = assignment_query("#{L}.providers").find { |row| row.fetch("id") == PROVIDER }
    provider["kinds"] = KINDS
    value = { "provider" => provider.reject { |key, _value| key == "catalogs" },
              "comparison" => page.slice("rows", "states", "total"),
              "installations" => catalog.fetch("rows"), "settings" => W::Settings.read(@model) }
    write_or_compare(GOLDEN, stable(value, {}))
  end

  # The library added and imported whole, before anything here or in it changed.
  def import_first_version
    write_library(@path, envelope)
    PhComposer::Library::Setup.add_file(:id => PROVIDER, :label => "Synthetic project", :path => @path)
    load_library(first_version)
    import_everything
  end
end
