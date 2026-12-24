# frozen_string_literal: true

require "digest"
require_relative "../test_helper"
require_relative "../support/library_provider_fixtures"
require_relative "../support/assembly_assignment_fixtures"

# Comparing a whole library with the Model and importing the chosen rows in one Undo step: each state and its
# choices, dependencies compared and copied in local terms, the Model's default installation, stale reviews,
# all-or-nothing refusals that name their row, and a large import.
class LibraryImportTest < PhComposerTestCase
  include LibraryProviderFixtures
  include AssemblyAssignmentFixtures

  L = "ph_composer.library"
  W = PhComposer::Windows
  A = PhComposer::Assemblies
  PROVIDER = "synthetic.import"
  LIBRARY = "synthetic.one"
  KINDS = %w[materials frames glazings psi_install_types assemblies window_types].freeze
  SIDES = W::Types::SIDES

  def setup
    super
    assignment_setup
    @context = API.connect(:session_id => @session.id, :capabilities => %w[read view model_write setup])
    @directory = Dir.mktmpdir("library-import")
    @path = File.join(@directory, "library.json")
    @library = rows
    write_rows
    PhComposer::Library::Setup.add_file(:id => PROVIDER, :label => "Synthetic import", :path => @path)
    load_all
  end

  def teardown
    FileUtils.rm_rf(@directory)
    super
  end

  def segment(id, material)
    { "id" => id, "width_mm" => 1000, "material_id" => material, "is_continuous_insulation" => false,
      "steel_stud_spacing_mm" => nil }
  end

  def wall(id = "wall-a", name = "Synthetic wall", material = "wool")
    { "id" => id, "name" => name, "type" => "Wall", "orientation" => "first_layer_outside",
      "layers" => [{ "id" => "layer-board", "thickness_mm" => 12.5, "segments" => [segment("seg-board", "board")] },
                   { "id" => "layer-wool", "thickness_mm" => 200, "segments" => [segment("seg-wool", material)] }],
      "air_barrier" => { "layer_id" => "layer-board", "face" => "interior" } }
  end

  def element(id = "el-1", frame = "frame-a")
    { "id" => id, "name" => "Pane", "kind" => "glazed", "row_span" => [0, 0], "column_span" => [0, 0],
      "glazing_id" => "glass-a", "frames" => SIDES.to_h { |side| [side, frame] },
      "installs" => SIDES.to_h { |side|
        [side, "install-a"]
      }, "operation" => { "type" => "fixed", "directions" => [] } }
  end

  def window(id = "win-a", name = "Synthetic window", rows_m = [1.5])
    { "id" => id, "name" => name, "rows_m" => rows_m, "columns_m" => [1], "elements" => [element] }
  end

  def material(id, name, conductivity)
    { "id" => id, "name" => name, "conductivity_w_mk" => conductivity }
  end

  def rows
    { "materials" => [material("wool", "Synthetic wool", 0.035), material("board", "Synthetic board", 0.2)],
      "frames" => [{ "id" => "frame-a", "name" => "Synthetic frame", "width_m" => 0.1, "uf_w_m2k" => 1.0,
                     "psi_g_w_mk" => 0.03 }],
      "glazings" => [{ "id" => "glass-a", "name" => "Synthetic glazing", "ug_w_m2k" => 0.6, "g_value" => 0.5 }],
      "psi_install_types" => [{ "id" => "install-a", "name" => "Synthetic install", "psi_w_mk" => 0.04,
                                "is_default" => true },
                              { "id" => "install-b", "name" => "Other install", "psi_w_mk" => 0.02 }],
      "assemblies" => [wall], "window_types" => [window] }
  end

  def write_rows
    write_library(@path, envelope(:kinds => @library).merge("kind_schema_versions" => KINDS.to_h { |kind| [kind, 1] }))
  end

  def load_all
    @generations = KINDS.to_h do |kind|
      loaded = API.setup(:context => @context, :name => "#{L}.load", :params => { "provider_id" => PROVIDER,
                                                                                  "kind" => kind })
      assert_equal "completed", loaded["status"], loaded.inspect
      [kind, loaded.dig("value", "generation")]
    end
  end

  # The library rewritten and loaded again.
  def change_library
    yield @library
    write_rows
    load_all
  end

  def compare(**extra)
    params = { "provider_id" => PROVIDER, "generations" => @generations, "limit" => 500 }
    assignment_query("#{L}.compare", params.merge(extra.transform_keys(&:to_s)))
  end

  # Every row, page by page.
  def all_rows
    page = compare
    rows = page.fetch("rows")
    while page.fetch("next_cursor")
      page = compare(:cursor => page.fetch("next_cursor"))
      rows += page.fetch("rows")
    end
    rows
  end

  def compared
    all_rows.to_h { |row| [row.values_at("kind", "record_id"), row] }
  end

  def states
    compared.transform_values { |row| row.fetch("state") }
  end

  def item(row, choice = row.fetch("default_choice"), **extra)
    row.slice("kind", "library_id", "record_id", "expected_digest").merge("choice" => choice)
       .merge(extra.transform_keys(&:to_s))
  end

  def import(items, generations: @generations)
    assignment_invoke("#{L}.import", "provider_id" => PROVIDER, "generations" => generations, "items" => items)
  end

  def imported(items)
    result = import(items)
    assert_equal "committed", result["effect"], result.inspect
    result.fetch("value")
  end

  # Every row with a default choice, imported with it.
  def import_defaults
    imported(all_rows.select { |row| row.fetch("default_choice") }.map { |row| item(row) })
  end

  def engine
    PhComposer::Records::Engine.new(@model, PhComposer::Registry.current.catalog)
  end

  def records(kind)
    engine.ids(kind).map { |id| engine.find(kind, id) }
  end

  def named(kind, name)
    records(kind).find { |record| record.fetch("name") == name }
  end

  def update_material(id, values)
    current = engine.find(A::Materials::Schema::KIND.id, id)
    result = assignment_invoke("ph_composer.assemblies.materials.update",
                               "id" => id, "values" => values, "expected_values" => current.slice(*values.keys))
    assert_equal "committed", result["effect"], result.inspect
  end

  def test_a_first_import_adds_every_row_and_a_second_compare_finds_them_the_same
    first = states
    assert_equal ["new"], first.values.uniq
    assert_equal KINDS.sort, first.keys.map(&:first).uniq.sort
    window = compared.fetch(%w[window_types win-a])
    assert_equal %w[create], window.fetch("choices")
    assert_equal [{ "kind" => "window_types", "library_id" => LIBRARY, "record_id" => "win-a" }],
                 compared.fetch(%w[frames frame-a]).fetch("needed_by")
    result = import_defaults
    assert_equal [8, 0, 0, 0], result.values_at("created", "updated", "linked", "kept")
    assert_equal ["same"], states.values.uniq
    assert_equal [["Synthetic wool"]], [records(A::Materials::Schema::KIND.id).map { |row|
      row.fetch("name")
    }.grep(/wool/)]
    @model.undo
    assert_empty records(A::Materials::Schema::KIND.id)
    assert_empty records(W::TYPE_KIND)
  end

  MATERIAL = A::Materials::Schema::KIND.id

  # Two records named alike, the second given the first's library source by hand, as a copy pasted in from
  # another Model would be.
  def twin_source(name)
    first = named(MATERIAL, name)
    twin = assignment_invoke("ph_composer.assemblies.materials.create", "values" => { "name" => "#{name} twin" })
    id = twin.dig("value", "id")
    stored = A::Materials::Schema::KIND.store.read(@model, id)
    A::Materials::Schema::KIND.store.write(@model, stored.merge("source" => first.fetch("source")))
  end

  # A Model and a library that between them give every state: edits here and in the library, records made here
  # under library names, a twin of one copy, a removed row, a row naming a Material the library lacks and a row
  # the catalog left out.
  def every_state
    import_defaults
    board = named(MATERIAL, "Synthetic board").fetch("id")
    update_material(board, "conductivity_w_mk" => 0.25, "notes" => "Edited here")
    frame = named(W::FRAME_KIND, "Synthetic frame").fetch("id")
    edit = assignment_invoke("ph_composer.windows.frames.update", "id" => frame, "values" => { "uf_w_m2k" => 0.8 },
                                                                  "expected_values" => { "uf_w_m2k" => 1.0 })
    assert_equal "committed", edit["effect"], edit.inspect
    ["Synthetic cork", "Synthetic felt"].each do |name|
      assignment_invoke("ph_composer.assemblies.materials.create", "values" => { "name" => name,
                                                                                 "conductivity_w_mk" => 0.05 })
    end
    twin_source("Synthetic wool")
    change_library do |library|
      library.fetch("materials")[0]["conductivity_w_mk"] = 0.033
      library.fetch("materials") << material("cork", "synthetic CORK", 0.04) << material("felt", "Synthetic felt", 0.05)
      library.fetch("materials") << material("stone", "Synthetic stone", 2.0)
      library.fetch("frames")[0]["uf_w_m2k"] = 0.9
      library.fetch("psi_install_types").pop
      library.fetch("assemblies") << wall("wall-b", "Second wall", "missing")
      library.fetch("window_types") << window("win-bad", "Bad layout").merge("columns_m" => [1, 1])
    end
    compared
  end

  def test_each_state_offers_its_choices
    found = every_state
    expected = {
      %w[materials wool] => "ambiguous", %w[materials board] => "local_changed", %w[materials cork] => "same_name",
      %w[materials felt] => "link", %w[materials stone] => "new", %w[frames frame-a] => "both_changed",
      %w[glazings glass-a] => "same", %w[psi_install_types install-a] => "same",
      %w[psi_install_types install-b] => "gone", %w[assemblies wall-a] => "same",
      %w[assemblies wall-b] => "blocked", %w[window_types win-a] => "same", %w[window_types win-bad] => "blocked"
    }
    assert_equal expected, found.transform_values { |row| row.fetch("state") }
    choices = %w[wool board cork felt stone].to_h do |id|
      row = found.fetch(["materials", id])
      [id, [row.fetch("choices"), row.fetch("default_choice")]]
    end
    assert_equal({ "wool" => [%w[keep_local use_library], nil], "board" => [%w[keep_local use_library], "keep_local"],
                   "cork" => [%w[keep_local use_library], nil], "felt" => [["use_library"], "use_library"],
                   "stone" => [["create"], "create"] }, choices)
    # Notes the row does not give are neither compared nor written.
    assert_equal [["conductivity_w_mk", 0.25, 0.2]],
                 found.fetch(%w[materials board]).fetch("differences").map { |row|
                   row.values_at("field", "local", "incoming")
                 }
    blocked = found.fetch(%w[assemblies wall-b])
    assert_equal ["library.dependency_missing", [{ "kind" => "materials", "id" => "missing" }]],
                 blocked.values_at("reason", "missing")
    assert_equal [named(W::PSI_INSTALL_KIND, "Other install").fetch("id")],
                 found.fetch(%w[psi_install_types install-b]).fetch("candidates").map { |row| row.fetch("id") }
    assert_equal "library.row_semantic_invalid", found.fetch(%w[window_types win-bad]).fetch("reason")
    assert_equal({ "new" => 1, "same" => 4, "link" => 1, "local_changed" => 1, "both_changed" => 1,
                   "same_name" => 1, "ambiguous" => 1, "gone" => 1, "blocked" => 2 }, compare.fetch("states"))
  end

  def test_each_choice_writes_and_keep_mine_shows_the_same_difference_again
    found = every_state
    board = named(MATERIAL, "Synthetic board").fetch("id")
    wool = named(MATERIAL, "Synthetic wool").fetch("id")
    result = imported([item(found.fetch(%w[materials board])), item(found.fetch(%w[materials felt])),
                       item(found.fetch(%w[materials stone])), item(found.fetch(%w[materials cork]), "use_library"),
                       item(found.fetch(%w[materials wool]), "use_library", :local_id => wool),
                       item(found.fetch(%w[frames frame-a]), "use_library")])
    assert_equal [1, 3, 1, 1], result.values_at("created", "updated", "linked", "kept")
    after = states
    assert_equal "local_changed", after.fetch(%w[materials board])
    assert_equal %w[same same same same same],
                 [%w[materials felt], %w[materials stone], %w[materials cork], %w[frames frame-a],
                  %w[assemblies wall-a]].map { |key| after.fetch(key) }
    assert_equal "ambiguous", after.fetch(%w[materials wool])
    assert_equal 0.033, engine.find(MATERIAL, wool).fetch("conductivity_w_mk")
    assert_equal [0.25, "Edited here"], engine.find(MATERIAL, board).values_at("conductivity_w_mk", "notes")
  end

  def test_a_rename_on_either_side_keeps_the_match_by_source
    import_defaults
    wool = named(MATERIAL, "Synthetic wool").fetch("id")
    change_library { |library| library.fetch("materials")[0]["name"] = "Mineral wool" }
    compact = compare(:compact => true).fetch("rows").find { |each| each.fetch("record_id") == "wool" }
    assert_equal [["name"], false], [compact.fetch("difference_fields"), compact.key?("differences")]
    row = compared.fetch(%w[materials wool])
    assert_equal ["library_changed", [wool], ["name"]],
                 [row.fetch("state"), row.fetch("candidates").map { |each| each.fetch("id") },
                  row.fetch("differences").map { |each| each.fetch("field") }]
    update_material(wool, "notes" => "Kept here")
    imported([item(compared.fetch(%w[materials wool]))])
    # The row gives no notes, so the import neither compares nor writes them.
    assert_equal ["Mineral wool", "Kept here"], engine.find(MATERIAL, wool).values_at("name", "notes")
    update_material(wool, "name" => "Wool, as built")
    row = compared.fetch(%w[materials wool])
    assert_equal ["local_changed", "keep_local"], row.values_at("state", "default_choice")
  end

  def test_a_changed_material_alone_then_with_its_assembly
    import_defaults
    change_library { |library| library.fetch("materials")[0]["conductivity_w_mk"] = 0.031 }
    found = compared
    assert_equal %w[library_changed same], [found.fetch(%w[materials wool]), found.fetch(%w[assemblies wall-a])]
      .map { |row| row.fetch("state") }
    imported([item(found.fetch(%w[materials wool]))])
    change_library do |library|
      library.fetch("materials")[0]["conductivity_w_mk"] = 0.03
      library.fetch("assemblies")[0]["layers"][1]["thickness_mm"] = 240
    end
    found = compared
    assert_equal %w[library_changed library_changed],
                 [%w[materials wool], %w[assemblies wall-a]].map { |key| found.fetch(key).fetch("state") }
    before = @model.operations.length
    result = imported([item(found.fetch(%w[assemblies wall-a])), item(found.fetch(%w[materials wool]))])
    assert_equal 2, result.fetch("updated")
    assert_equal before + 1, @model.operations.length
    assert_equal ["same"], states.values.uniq
    @model.undo
    assert_equal 0.031, named(MATERIAL, "Synthetic wool").fetch("conductivity_w_mk")
  end

  # One Zone with a 3 m Outdoors wall, for Windows to be placed on.
  def wall_zone
    points = [[0, 0, 0], [3000, 0, 0], [3000, 3000, 0], [0, 3000, 0]].map { |point| Geom::Point3d.new(*point) }
    @model.entities << Sketchup::Group.new(2000, Sketchup::Entities.new([Sketchup::Face.new(2001, {},
                                                                                            :points => points)]))
    assignment_invoke("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [2000])
    assignment_classify(assignment_faces, "face_type" => { "mode" => "set", "value" => "Wall" },
                                          "boundary_condition" => { "mode" => "set", "value" => "Outdoors" })
  end

  def place(type_id, x_m)
    placed = assignment_invoke("#{W::FEATURE_ID}.units.place", "placements" => [
      { "host" => assignment_faces.first.fetch("reference"), "type_id" => type_id, "anchor" => "sill_center",
        "offsets" => { "x_m" => x_m, "y_m" => 20.0 } }
    ])
    assert_equal "completed", placed.fetch("status"), placed.inspect
  end

  def heights
    assignment_query("#{W::FEATURE_ID}.units.outlines").fetch("units").map do |unit|
      unit.fetch("outline_m").transpose.map { |axis| (axis.max - axis.min).round(6) }.max
    end.sort
  end

  def two_placed_types
    change_library { |library| library.fetch("window_types") << window("win-b", "Second window") }
    import_defaults
    wall_zone
    place(named(W::TYPE_KIND, "Synthetic window").fetch("id"), 15.0)
    place(named(W::TYPE_KIND, "Second window").fetch("id"), 50.0)
  end

  # Two placed Types change in one import when neither is resized; with a resize, one at a time.
  def test_placed_types_change_together_unless_one_is_resized
    two_placed_types
    change_library do |library|
      library.fetch("window_types")[0]["name"] = "First, renamed"
      library.fetch("window_types")[1]["name"] = "Second, renamed"
    end
    found = compared
    imported([item(found.fetch(%w[window_types win-a])), item(found.fetch(%w[window_types win-b]))])
    assert_equal ["First, renamed", "Second, renamed"], records(W::TYPE_KIND).map { |row| row.fetch("name") }.sort
    change_library do |library|
      library.fetch("window_types")[0]["rows_m"] = [1.8]
      library.fetch("window_types")[1]["name"] = "Second, renamed again"
    end
    found = compared
    items = [item(found.fetch(%w[window_types win-a])), item(found.fetch(%w[window_types win-b]))]
    revision = @session.revision
    refused = import(items)
    assert_equal %w[validation.failed none], refused.values_at("code", "effect"), refused.inspect
    assert refused.fetch("message").start_with?("Import one Window Type with a new size or Export as at a time.")
    assert_equal({ "kind" => "window_types", "library_id" => LIBRARY, "record_id" => "win-b" },
                 refused.dig("detail", "item"))
    assert_equal [revision, [1.5, 1.5]], [@session.revision, heights]
    imported([items.first])
    assert_equal [1.5, 1.8], heights
  end

  def pane_materials
    @model.definitions.to_a.select { |definition| definition.name.start_with?("PhComposer_Window_") }
          .to_h { |definition| [definition.name, definition.entities.grep(Sketchup::Face).first.material.name] }
  end

  # A change of what an element exports as redraws the placed Windows at the same size, and counts as a resize does.
  def test_a_placed_type_that_exports_as_something_else_is_imported_alone
    two_placed_types
    before = pane_materials
    change_library do |library|
      library.fetch("window_types")[0]["elements"][0].merge!("export_as" => "through_wall_equipment")
      library.fetch("window_types")[1]["name"] = "Second, renamed"
    end
    found = compared
    items = [item(found.fetch(%w[window_types win-a])), item(found.fetch(%w[window_types win-b]))]
    state = [@session.revision, records(W::TYPE_KIND)]
    refused = import(items)
    assert_equal %w[validation.failed none], refused.values_at("code", "effect"), refused.inspect
    assert_equal state, [@session.revision, records(W::TYPE_KIND)]
    assert_equal before, pane_materials
    imported([items.first])
    assert_equal "PhComposer_Window_Opaque", pane_materials.fetch("PhComposer_Window_Synthetic window")
    assert_equal "PhComposer_Window_Glass", pane_materials.fetch("PhComposer_Window_Second window")
    assert_equal [1.5, 1.5], heights
  end

  # A row whose elements say nothing of Export as is a row of windows, and Use library's takes its elements whole. The
  # comparison shows it as edited here, so keeping it is the default.
  def test_a_row_without_export_as_compares_as_a_window
    import_defaults
    type = named(W::TYPE_KIND, "Synthetic window")
    edit = assignment_invoke("ph_composer.windows.types.grid.set_element_export",
                             "id" => type.fetch("id"), "expected_values" => type.slice("elements"),
                             "element_id" => type.dig("elements", 0, "id"), "export_as" => "opaque_door")
    assert_equal "committed", edit["effect"], edit.inspect
    row = compared.fetch(%w[window_types win-a])
    fields = row.fetch("differences").map { |each| each.fetch("field") }
    assert_equal ["local_changed", "keep_local", ["elements"]], [*row.values_at("state", "default_choice"), fields]
    imported([item(row, "use_library")])
    refute named(W::TYPE_KIND, "Synthetic window").dig("elements", 0).key?("export_as")
  end

  def settings
    W::Settings.read(@model)
  end

  # Keep mine on a Material makes a new Assembly use the one here, and two Assemblies naming one new Material bring
  # it once.
  def test_dependencies_follow_their_own_rows_choice_and_come_once
    import_defaults
    assignment_invoke("ph_composer.assemblies.materials.create", "values" => { "name" => "Synthetic gypsum",
                                                                               "conductivity_w_mk" => 0.3 })
    change_library do |library|
      library.fetch("materials") << material("gypsum", "Synthetic gypsum", 0.25) << material("stone", "Stone", 2.0)
      library.fetch("assemblies") << wall("wall-b", "Second wall", "gypsum") << wall("wall-c", "Third wall", "stone")
      library.fetch("assemblies") << wall("wall-d", "Fourth wall", "stone")
    end
    found = compared
    assert_equal "same_name", found.fetch(%w[materials gypsum]).fetch("state")
    assert_equal %w[wall-b], found.fetch(%w[materials gypsum]).fetch("needed_by").map { |row| row.fetch("record_id") }
    gypsum = named(MATERIAL, "Synthetic gypsum").fetch("id")
    result = imported([item(found.fetch(%w[assemblies wall-b])), item(found.fetch(%w[materials gypsum]), "keep_local"),
                       item(found.fetch(%w[assemblies wall-c])), item(found.fetch(%w[assemblies wall-d]))])
    assert_equal [4, 1], result.values_at("created", "kept")
    second = named(A::Assembly::Schema::KIND.id, "Second wall")
    assert_equal gypsum, second.dig("layers", 1, "segments", 0, "material_id")
    assert_equal [0.3], records(MATERIAL).select { |row| row.fetch("name") == "Synthetic gypsum" }
                                         .map { |row| row.fetch("conductivity_w_mk") }
    stones = records(MATERIAL).select { |row| row.fetch("name") == "Stone" }
    assert_equal 1, stones.length
    assert_equal [stones.first.fetch("id")] * 2, ["Third wall", "Fourth wall"].map { |name|
      named(A::Assembly::Schema::KIND.id, name).dig("layers", 1, "segments", 0, "material_id")
    }
  end

  # The project's default installation becomes the Model's with a create or a keep_local, and a change to the
  # settings since they were read refuses the import.
  def test_the_model_default_installation_with_create_keep_local_and_changed_settings
    found = compared
    default = { "mode" => "model_default", "expected_settings" => settings }
    imported([item(found.fetch(%w[psi_install_types install-a]), :assignment => default)])
    first = named(W::PSI_INSTALL_KIND, "Synthetic install").fetch("id")
    assert_equal first, settings.fetch("default_psi_install_id")

    edit = assignment_invoke("ph_composer.windows.psi_install_types.update",
                             "id" => first, "values" => { "psi_w_mk" => 0.05 },
                             "expected_values" => { "psi_w_mk" => 0.04 })
    assert_equal "committed", edit["effect"], edit.inspect
    stale = settings
    reset = assignment_invoke("ph_composer.windows.settings.update",
                              "values" => settings.merge("default_psi_install_id" => nil),
                              "expected_values" => stale)
    assert_equal "committed", reset["effect"], reset.inspect
    row = compared.fetch(%w[psi_install_types install-a])
    assert_equal "local_changed", row.fetch("state")
    refused = import([item(row, "keep_local", :assignment => default.merge("expected_settings" => stale))])
    assert_equal "none", refused.fetch("effect"), refused.inspect
    assert_equal "install-a", refused.dig("detail", "item", "record_id")
    assert_nil settings.fetch("default_psi_install_id")
    imported([item(row, "keep_local", :assignment => default.merge("expected_settings" => settings))])
    assert_equal [first, 0.05], [settings.fetch("default_psi_install_id"),
                                 engine.find(W::PSI_INSTALL_KIND, first).fetch("psi_w_mk")]
  end

  # A second import's default installation is already here and the same, so its row offers no choice; an item that
  # only assigns it keeps the record as it is, and without an assignment the row still refuses.
  def test_a_matching_row_takes_an_assignment_and_nothing_else
    import_defaults
    row = compared.fetch(%w[psi_install_types install-a])
    assert_equal ["same", []], row.values_at("state", "choices")
    before = named(W::PSI_INSTALL_KIND, "Synthetic install")
    refused = import([item(row, "keep_local")])
    assert_equal ["params.invalid", "none"], refused.values_at("code", "effect"), refused.inspect

    default = { "mode" => "model_default", "expected_settings" => settings }
    written = import([item(row, "use_library", :assignment => default)])
    assert_equal ["params.invalid", "none"], written.values_at("code", "effect"), written.inspect
    value = imported([item(row, "keep_local", :assignment => default)])
    assert_equal ["kept", true], value.fetch("items").first.values_at("outcome", "assigned")
    assert_equal before.fetch("id"), settings.fetch("default_psi_install_id")
    assert_equal before, named(W::PSI_INSTALL_KIND, "Synthetic install")
  end

  # A record made here under the library's name and values is only assigned: it is kept, and not linked.
  def test_a_record_that_would_be_linked_can_be_assigned_without_its_source
    made = assignment_invoke("ph_composer.windows.psi_install_types.create",
                             "values" => { "name" => "Synthetic install", "psi_w_mk" => 0.04 })
    assert_equal "committed", made["effect"], made.inspect
    row = compared.fetch(%w[psi_install_types install-a])
    assert_equal "link", row.fetch("state")
    default = { "mode" => "model_default", "expected_settings" => settings }
    value = imported([item(row, "keep_local", :assignment => default)])
    assert_equal ["kept", 0, 1], [value.fetch("items").first.fetch("outcome"), *value.values_at("linked", "kept")]
    record = named(W::PSI_INSTALL_KIND, "Synthetic install")
    assert_equal [record.fetch("id"), "manual"],
                 [settings.fetch("default_psi_install_id"), record.dig("source", "kind")]
    assert_equal "link", compared.fetch(%w[psi_install_types install-a]).fetch("state")
  end

  # The Windows a refusal names are references `units.locate` takes, which is how the import dialog shows them.
  def test_a_type_that_no_longer_fits_names_windows_that_can_be_located
    two_placed_types
    change_library { |library| library.fetch("window_types")[0]["rows_m"] = [500.0] }
    refused = import([item(compared.fetch(%w[window_types win-a]))])
    assert_equal "none", refused.fetch("effect"), refused.inspect
    assert_equal "win-a", refused.dig("detail", "item", "record_id")
    units = refused.fetch("detail").fetch("blocked_units").map { |blocked| blocked.fetch("reference") }
    located = API.view(:context => @context, :name => "ph_composer.windows.units.locate",
                       :params => { "units" => units })
    assert_equal "completed", located.fetch("status"), located.inspect
  end

  def test_a_stale_review_or_generation_refuses_and_a_refusal_in_the_last_item_writes_nothing
    import_defaults
    change_library do |library|
      library.fetch("materials")[0]["conductivity_w_mk"] = 0.031
      library.fetch("materials")[1]["conductivity_w_mk"] = 0.21
      library.fetch("frames")[0]["uf_w_m2k"] = 0.9
    end
    found = compared
    board = named(MATERIAL, "Synthetic board").fetch("id")
    update_material(board, "conductivity_w_mk" => 0.22)
    items = [item(found.fetch(%w[materials wool])), item(found.fetch(%w[frames frame-a])),
             item(found.fetch(%w[materials board]))]
    revision = @session.revision
    refused = import(items)
    assert_equal ["library.comparison_changed", "none"], refused.values_at("code", "effect"), refused.inspect
    assert_equal({ "kind" => "materials", "library_id" => LIBRARY, "record_id" => "board" },
                 refused.dig("detail", "item"))
    assert_equal [revision, 0.035], [@session.revision, named(MATERIAL, "Synthetic wool").fetch("conductivity_w_mk")]

    generations = @generations
    load_all
    stale = import(items.first(2), :generations => generations)
    assert_equal ["library.catalog_stale", "none"], stale.values_at("code", "effect"), stale.inspect

    found = compared
    assert_equal "both_changed", found.fetch(%w[materials board]).fetch("state")
    again = import([item(found.fetch(%w[materials wool])), item(found.fetch(%w[materials board]), "create")])
    assert_equal ["params.invalid", "none"], again.values_at("code", "effect"), again.inspect
    assert_equal "board", again.dig("detail", "item", "record_id")
    assert_equal 0.035, named(MATERIAL, "Synthetic wool").fetch("conductivity_w_mk")
  end

  # A first import of 300 rows, then 300 changed rows replaced in one call, each compare paged whole. Timed, with
  # PHC_TIMINGS set; the bound only catches a runaway.
  def test_three_hundred_rows_compare_and_import_in_one_call
    timings = []
    timed = lambda do |label, &work|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      value = work.call
      timings << format("%s %.2f s", label, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started)
      value
    end
    [[0.04, "created"], [0.05, "updated"]].each do |conductivity, outcome|
      change_library do |library|
        library["materials"] = (1..300).map { |index| material("m-#{index}", "Material #{index}", conductivity) }
      end
      rows = timed.call("compare") { all_rows.select { |row| row.fetch("kind") == "materials" } }
      result = timed.call("import") { imported(rows.map { |row| item(row) }) }
      assert_equal 300, result.fetch(outcome)
    end
    assert_equal [300, [0.05]], [records(MATERIAL).length, records(MATERIAL).map { |row|
      row["conductivity_w_mk"]
    }.uniq]
    puts "\n300 rows: #{timings.join(', ')}" if ENV["PHC_TIMINGS"]
  end

  # An import's work grows with its row count, not with its square (#855): 30 rows, then 120, each created in one
  # call. The records it checks, the values it copies and the names it compares grow about four times, not sixteen.
  def test_import_work_grows_with_the_row_count
    watched = { PhComposer::DeepCopy.singleton_class => :call, PhComposer::Records::RecordKind => :problems,
                PhComposer::Records::Names.singleton_class => :key }
    counts = [30, 120].map do |count|
      change_library do |library|
        library["materials"] = (1..count).map { |index| material("m-#{count}-#{index}", "M #{count}-#{index}", 0.04) }
      end
      rows = all_rows.select { |row| row.fetch("kind") == "materials" && row.fetch("state") == "new" }
      calls = Hash.new(0)
      trace = TracePoint.new(:call) do |point|
        calls[point.method_id] += 1 if watched[point.defined_class] == point.method_id
      end
      trace.enable { assert_equal count, imported(rows.map { |row| item(row) }).fetch("created") }
      calls
    end
    puts "\nimport calls at 30 and 120 rows: #{counts.inspect}" if ENV["PHC_TIMINGS"]
    watched.each_value do |method|
      assert_operator counts.last.fetch(method), :<, counts.first.fetch(method) * 8, counts.inspect
    end
  end

  # A Type placed in two Building Versions counts its Windows in both, and one import that brings a new Frame and
  # resizes the Type to use it redraws the Windows of both versions.
  def test_a_type_used_in_two_building_versions
    import_defaults
    wall_zone
    place(named(W::TYPE_KIND, "Synthetic window").fetch("id"), 15.0)
    duplicated = assignment_invoke("ph_composer.building_versions.duplicate", "name" => "Option B")
    assert_equal "committed", duplicated["effect"], duplicated.inspect
    row = compared.fetch(%w[window_types win-a])
    assert_equal 2, row.fetch("use_count").values.sum, row.fetch("use_count").inspect
    change_library do |library|
      library.fetch("frames") << { "id" => "frame-b", "name" => "Second frame", "width_m" => 0.12, "uf_w_m2k" => 0.8,
                                   "psi_g_w_mk" => 0.03 }
      library.fetch("window_types")[0] = window("win-a", "Synthetic window", [1.8])
                                         .merge("elements" => [element("el-1", "frame-b")])
    end
    found = compared
    assert_equal %w[new library_changed], [found.fetch(%w[frames frame-b]), found.fetch(%w[window_types win-a])]
      .map { |each| each.fetch("state") }
    result = import([item(found.fetch(%w[window_types win-a]))])
    assert_equal "committed", result["effect"], result.inspect
    frame = named(W::FRAME_KIND, "Second frame").fetch("id")
    assert_equal [frame], named(W::TYPE_KIND, "Synthetic window").dig("elements", 0, "frames").values.uniq
    versions = assignment_query("ph_composer.building_versions.list").fetch("versions").map { |each| each.fetch("id") }
    sizes = versions.map do |version|
      assignment_invoke("ph_composer.building_versions.switch", "version_id" => version)
      heights
    end
    assert_equal [[1.8], [1.8]], sizes
  end

  ASSEMBLY = A::Assembly::Schema::KIND.id

  # A link writes only the source: an Assembly matched by name keeps the copy of a Material it uses, though the
  # import keeps the other copy for that Material's own row.
  def test_a_link_changes_nothing_but_the_source
    import_defaults
    twin_source("Synthetic wool")
    wall = named(ASSEMBLY, "Synthetic wall")
    A::Assembly::Schema::KIND.store.write(@model, A::Assembly::Schema::KIND.store.read(@model, wall.fetch("id"))
                                                     .except("source"))
    found = compared
    assert_equal %w[ambiguous link], [found.fetch(%w[materials wool]), found.fetch(%w[assemblies wall-a])]
      .map { |row| row.fetch("state") }
    twin = named(MATERIAL, "Synthetic wool twin").fetch("id")
    imported([item(found.fetch(%w[materials wool]), "keep_local", :local_id => twin),
              item(found.fetch(%w[assemblies wall-a]))])
    after = engine.find(ASSEMBLY, wall.fetch("id"))
    assert_equal wall.fetch("layers"), after.fetch("layers")
    assert_equal "wall-a", after.dig("source", "record_id")
  end

  # Each candidate of an ambiguous row lists the parts with user_data that its replacement would drop.
  def test_each_candidate_lists_the_user_data_its_replacement_drops
    import_defaults
    wall = A::Assembly::Schema::KIND.store.read(@model, named(ASSEMBLY, "Synthetic wall").fetch("id"))
    extra = wall.fetch("layers").last.merge("id" => "lyr_Ab12Cd34Ef56", "user_data" => { "firm.note" => "kept" })
    extra["segments"] = extra.fetch("segments").map { |segment| segment.merge("id" => "seg_Ab12Cd34Ef56") }
    A::Assembly::Schema::KIND.store.write(@model, wall.merge("id" => "asm_Ab12Cd34Ef56", "name" => "Wall twin",
                                                             "layers" => wall.fetch("layers") + [extra]))
    row = compared.fetch(%w[assemblies wall-a])
    assert_equal "ambiguous", row.fetch("state")
    assert_equal({ wall.fetch("id") => [], "asm_Ab12Cd34Ef56" => ["lyr_Ab12Cd34Ef56"] },
                 row.fetch("candidates").to_h { |each| [each.fetch("id"), each.fetch("removed_user_data")] })
  end

  # An edit here to a field the row no longer gives is no conflict: the import does not write it.
  def test_an_edit_to_a_field_the_row_stopped_giving_is_no_conflict
    @library.fetch("materials")[0]["notes"] = "From the library"
    write_rows
    load_all
    import_defaults
    wool = named(MATERIAL, "Synthetic wool").fetch("id")
    update_material(wool, "notes" => "Edited here")
    change_library do |library|
      library.fetch("materials")[0].delete("notes")
      library.fetch("materials")[0]["conductivity_w_mk"] = 0.032
    end
    row = compared.fetch(%w[materials wool])
    assert_equal %w[library_changed use_library], row.values_at("state", "default_choice")
  end

  # A kind the catalog withheld for a library says nothing about the records copied from it.
  def test_a_withheld_kind_lists_nothing_as_gone
    import_defaults
    @library.fetch("frames") << @library.fetch("frames").first
    write_rows
    load_all
    found = compared
    assert_empty(found.values.select { |row| row.fetch("state") == "gone" })
    refute(found.key?(%w[frames frame-a]))
  end

  # The import a preview reviewed is the one invoked.
  def test_a_preview_and_its_invoke_agree
    found = compared
    params = { "provider_id" => PROVIDER, "generations" => @generations,
               "items" => [item(found.fetch(%w[window_types win-a])), item(found.fetch(%w[materials wool]))] }
    preview = API.preview(:context => @context, :name => "#{L}.import", :params => params)
    assert_equal "completed", preview.fetch("status"), preview.inspect
    result = assignment_invoke("#{L}.import", params, preview.fetch("proposal_digest"))
    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal 5, result.dig("value", "created")
  end

  PROGRAM_KINDS = %w[schedules programs equipment_sets].freeze

  def program_generations
    PROGRAM_KINDS.to_h do |kind|
      loaded = API.setup(:context => @context, :name => "#{L}.load", :params => { "provider_id" => "programs",
                                                                                  "kind" => kind })
      [kind, loaded.dig("value", "generation")]
    end
  end

  # The Programs kinds compare and import the same way: the example library imports, then compares the same, and a
  # replacement from a row that stopped giving a Schedule's notes keeps the notes typed here.
  def test_the_programs_example_imports_and_then_compares_the_same
    example = JSON.parse(File.read(File.expand_path("../../tools/examples/library/programs.json", __dir__)))
    path = File.join(@directory, "programs.json")
    File.write(path, JSON.generate(example))
    PhComposer::Library::Setup.add_file(:id => "programs", :label => "Programs", :path => path)
    params = { "provider_id" => "programs", "generations" => program_generations }
    rows = assignment_query("#{L}.compare", params).fetch("rows")
    assert_equal ["new"], rows.map { |row| row.fetch("state") }.uniq
    result = assignment_invoke("#{L}.import", params.merge("items" => rows.map { |row| item(row) }))
    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal ["same"], assignment_query("#{L}.compare", params).fetch("rows").map { |row| row.fetch("state") }.uniq

    kind = PhComposer::Programs::SCHEDULE_KIND
    schedule = records(kind).find { |record| record.dig("source", "record_id") == "example-office-hours" }
    edit = assignment_invoke("ph_composer.programs.schedules.update",
                             "id" => schedule.fetch("id"), "values" => { "notes" => "Typed here" },
                             "expected_values" => { "notes" => schedule.fetch("notes") })
    assert_equal "committed", edit["effect"], edit.inspect
    row = example.dig("kinds", "schedules").find { |each| each.fetch("id") == "example-office-hours" }
    row.delete("notes")
    row["start_h"] = row.fetch("start_h") + 1
    File.write(path, JSON.generate(example))
    params = params.merge("generations" => program_generations)
    changed = assignment_query("#{L}.compare", params).fetch("rows").find do |each|
      each.fetch("record_id") == "example-office-hours"
    end
    assert_equal "library_changed", changed.fetch("state")
    result = assignment_invoke("#{L}.import", params.merge("items" => [item(changed)]))
    assert_equal "committed", result.fetch("effect"), result.inspect
    assert_equal "Typed here", engine.find(kind, schedule.fetch("id")).fetch("notes")
  end
end
