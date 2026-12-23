# frozen_string_literal: true

require "minitest/mock"
require_relative "../test_helper"
require_relative "../support/ph_navigator_project"
require_relative "../../tools/examples/authoring/ph_navigator_catalog_handoff"

# A saved PH-Navigator project read as a library file: the same values the handoff script wrote, one library id for
# every download of one project, each row it cannot translate left out, drafts and older schemas refused, and a
# newer file of the same project taking the place of the old one. No public answer carries the project number.
class PhNavigatorProjectFileTest < PhComposerTestCase
  include PhNavigatorProject

  API = PhComposer::API
  L = "ph_composer.library"
  PROVIDERS = "#{L}.providers"
  ProjectFile = PhComposer::NavigatorProject::ProjectFile
  KINDS = ProjectFile::TABLES.keys

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id, :capabilities => %w[read view model_write setup])
    @directory = Dir.mktmpdir("ph-navigator-project")
  end

  def teardown
    FileUtils.rm_rf(@directory)
    super
  end

  def write(name, document)
    path = File.join(@directory, name)
    File.write(path, JSON.generate(document))
    path
  end

  def registry
    PhComposer::Registry.current
  end

  def adapter(kind)
    PhComposer::Library::State.kind(kind, registry).adapter
  end

  def read(document, text: JSON.generate(document), max_rows: nil)
    PhComposer::Library::LibraryFile.read(text, :adapters => ->(kind) { adapter(kind) },
                                                :formats => registry.library_file_formats.values,
                                                :modified_at => "2026-12-17T10:00:00Z", :max_rows => max_rows)
  end

  def mapped(parsed, kind)
    parsed.dig("rows", kind).to_h do |row|
      [row.fetch("record_id"), PhComposer::Library::Coordinator.map(adapter(kind), row.fetch("snapshot"))]
    end
  end

  def without_user_data(value)
    case value
    when Hash then value.except("user_data").transform_values { |child| without_user_data(child) }
    when Array then value.map { |child| without_user_data(child) }
    else value
    end
  end

  def left_out(parsed)
    parsed.fetch("warnings").select { |note| note["code"] == "library.row_semantic_invalid" }
          .map { |note| note.values_at("kind", "record_id") }
  end

  def add(path)
    PhComposer::Library::SetupCommands.add_path(path, :kinds => KINDS, :adapters => ->(kind) { adapter(kind) },
                                                      :formats => registry.library_file_formats.values)
                                      .find { |row| row.fetch("label") == "Synthetic project" }.fetch("id")
  end

  def choose_newer(provider_id, path)
    UI.stub(:openpanel, path) do
      PhComposer::NativeApproval.setup(API.connect(:session_id => @session.id, :capabilities => %w[read setup]),
                                       "#{PROVIDERS}.replace_file", "provider_id" => provider_id)
    end
  end

  # A project id already in a local id's form is worked out like any other, as the script did.
  def test_reads_the_scripts_project_as_the_values_the_script_wrote
    document = JSON.parse(JSON.generate(project).gsub("lyr_stud", "lyr_Ab12Cd34Ef56"))
    path = write("project.json", document)
    script = PhComposerPhNavigatorCatalogHandoff::Plan.new(JSON.parse(File.read(path)), "project.json").records
    parsed = read(document)
    assert_equal ["library.row_optional_absent"], parsed.fetch("warnings").map { |note| note.fetch("code") }.uniq
    KINDS.each do |kind|
      ours = mapped(parsed, kind)
      script.fetch(kind).each do |id, values|
        assert_equal without_user_data(values), ours.fetch(id).slice(*values.keys), "#{kind} #{id}"
      end
    end
    assert_equal [true, false], %w[apit_default apit_sill].map { |id|
      parsed.dig("rows", "psi_install_types").find { |row| row.fetch("record_id") == id }.dig("snapshot", "is_default")
    }
    refute(parsed.dig("rows", "window_types", 0, "snapshot").key?("install_depth_m"))
  end

  def test_every_download_of_one_project_gives_one_library_id_and_another_project_another
    plain = read(project).fetch("library")
    assert_match(/\Aph-navigator\.[0-9a-f]{16}\z/, plain.fetch("id"))
    assert_equal "Synthetic project", plain.fetch("name")
    later = project
    later.dig("tables", "project_materials").first["conductivity_w_mk"] = 0.13
    assert_equal [plain, plain], [read(full_result).fetch("library"), read(full_result(later)).fetch("library")]
    refute_equal plain.fetch("id"), read(project(:number => "SYN-4418")).dig("library", "id")
  end

  def test_each_row_it_cannot_translate_is_left_out_and_the_rest_load
    document = project
    tables = document.fetch("tables")
    tables.fetch("project_materials") << { "id" => "pmat_unused", "name" => "Unused", "conductivity_w_mk" => 0.2 }
    tables.fetch("assemblies") << assembly.merge("id" => "asm_unnamed", "name" => " ")
    tables.dig("aperture_install_types", "rows") << { "id" => "apit_blank", "custom_values" => { "name" => "Blank" } }
    tables.fetch("apertures") << aperture.merge("id" => "apt_blank", "elements" => aperture.fetch("elements").map do
      |element| element.merge("installs" => { "top" => "apit_blank" })
    end)
    partial = aperture.merge("id" => "apt_partial", "row_heights_mm" => [800, 600])
    partial.fetch("elements")[0] = partial.fetch("elements")[0].merge("row_span" => [0, 1])
    partial.fetch("elements") << { "id" => "aptel_void", "name" => "Empty", "kind" => "void",
                                   "row_span" => [1, 1], "column_span" => [1, 1] }
    tables.fetch("apertures") << partial
    missing = assembly.merge("id" => "asm_missing", "name" => "Missing")
    missing.dig("layers", 0, "segments", 0)["project_material_id"] = "pmat_missing"
    tables.fetch("assemblies") << missing
    tables.fetch("project_materials") << { "id" => "pmat_huge", "name" => "Huge", "conductivity_w_mk" => 0.5 }
    text = JSON.generate(document).sub('"conductivity_w_mk":0.5', '"conductivity_w_mk":1e400')
    parsed = read(document, :text => text)
    assert_equal [%w[materials pmat_huge], %w[psi_install_types apit_blank], %w[assemblies asm_unnamed],
                  %w[window_types apt_blank], %w[window_types apt_partial]], left_out(parsed)
    assert_equal({ "materials" => %w[pmat_timber pmat_unused pmat_wool], "assemblies" => %w[asm_missing asm_wall],
                   "window_types" => ["apt_window"] },
                 %w[materials assemblies window_types].to_h { |kind|
                   [kind, parsed.dig("rows", kind).map { |row| row.fetch("record_id") }]
                 })
    # Left-out rows count toward the row limit: 11 written and 5 left out.
    assert_equal 16, parsed.fetch("raw_row_count")
    error = assert_raises(PhComposer::Library::Error) { read(document, :text => text, :max_rows => 15) }
    assert_equal "library.catalog_too_many_rows", error.code
  end

  # Only a row left out counts toward the limit, once however many notes name it; a note on a kept row does not.
  def test_a_formats_left_out_rows_count_toward_the_row_limit_once_each
    note = lambda do |code, id|
      { "code" => code, "kind" => "materials", "library_id" => "synthetic.one", "record_id" => id }
    end
    notes = [note.call("library.row_fields_omitted", "m-1"), note.call("library.row_semantic_invalid", "m-9"),
             note.call("library.unit_invalid", "m-9")]
    materials = [{ "id" => "m-1", "name" => "Cork" }, { "id" => "m-2", "name" => "Felt" }]
    envelope = { "format" => "ph-composer.library", "schema_version" => 1,
                 "kind_schema_versions" => { "materials" => 1 },
                 "library" => { "id" => "synthetic.one", "name" => "Synthetic library" },
                 "exported_at" => "2026-12-01T12:00:00Z", "kinds" => { "materials" => materials } }
    format = PhComposer::Declarations::LibraryFileFormat.new(
      :label => "Synthetic format", :detect => ->(document) { document.key?("synthetic") },
      :read => ->(_document, **) { { "envelope" => envelope, "notes" => notes } }
    )
    read = lambda do |max_rows|
      PhComposer::Library::LibraryFile.read('{"synthetic": true}',
                                            :adapters => ->(kind) { adapter(kind) }, :formats => [format],
                                            :max_rows => max_rows, :modified_at => "2026-12-17T10:00:00Z")
    end
    assert_equal 3, read.call(3).fetch("raw_row_count")
    assert_equal "library.catalog_too_many_rows", assert_raises(PhComposer::Library::Error) { read.call(2) }.code
  end

  def test_a_draft_an_older_schema_and_no_project_number_refuse_the_file
    old = project.merge("schema_version" => 10)
    unnumbered = project.merge("project" => { "name" => "Synthetic project" })
    { full_result(project, :source => "draft") => "library.format_invalid", old => "library.schema_unsupported",
      full_result(old) => "library.schema_unsupported", unnumbered => "library.format_invalid" }.each do |doc, code|
      error = assert_raises(PhComposer::Library::Error) { read(doc) }
      assert_equal code, error.code
    end
  end

  def test_a_folder_holds_a_project_beside_a_library_file
    write("project.json", project)
    write("library.json", "format" => "ph-composer.library", "schema_version" => 1,
                          "kind_schema_versions" => { "materials" => 1 },
                          "library" => { "id" => "synthetic.one", "name" => "Synthetic library" },
                          "exported_at" => "2026-12-01T12:00:00Z",
                          "kinds" => { "materials" => [{ "id" => "m-1", "name" => "Cork" }] })
    provider = PhComposer::Library::FileProvider.new(:id => "folder", :label => "Folder", :path => @directory,
                                                     :kinds => KINDS, :adapters => ->(kind) { adapter(kind) },
                                                     :formats => registry.library_file_formats.values)
    batch = provider.list("materials")
    assert_equal ["synthetic.one", read(project).dig("library", "id")], batch.rows.map { |row|
      row.fetch("library_id")
    }.uniq.sort_by { |id| id.start_with?("synthetic") ? 0 : 1 }
    assert_equal ["library.row_optional_absent"], batch.warnings.map { |note| note.fetch("code") }.uniq
    assert_equal 1, provider.list("window_types").rows.length
  end

  def test_a_newer_file_of_the_same_project_takes_the_old_ones_place_and_another_project_is_refused
    id = add(write("first.json", project))
    later = project
    later.dig("tables", "project_materials").first["conductivity_w_mk"] = 0.13
    newer = write("newer.json", full_result(later))
    other = write("other.json", project(:number => "SYN-4418"))
    assert_equal "library.identity_conflict", choose_newer(id, other).fetch("code")
    assert_equal File.join(@directory, "first.json"), PhComposer::Library::Setup.load.first.fetch("path")
    outcome = choose_newer(id, newer)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    assert_equal [[id, "Synthetic project", newer]], PhComposer::Library::Setup.load.map { |row|
      row.values_at("id", "label", "path")
    }
    File.delete(newer)
    assert_equal "library.file_unreadable", choose_newer(id, write("again.json", project)).fetch("code")
    assert_equal newer, PhComposer::Library::Setup.load.first.fetch("path")
    folder = PhComposer::Library::Setup.add_file(:id => "folder", :label => "Folder", :path => @directory)
    refute_nil folder
    UI.stub(:openpanel, ->(*) { flunk "A folder library must not open the picker." }) do
      assert_equal "library.provider_unavailable",
                   PhComposer::NativeApproval.setup(@context, "#{PROVIDERS}.replace_file",
                                                    "provider_id" => "folder").fetch("code")
    end
  end

  def test_no_public_answer_carries_the_project_number
    id = add(write("project.json", full_result))
    answers = [API.query(:context => @context, :name => PROVIDERS)]
    KINDS.each do |kind|
      params = { "provider_id" => id, "kind" => kind }
      answers << API.setup(:context => @context, :name => "#{L}.load", :params => params)
      %w[catalog in_file].each do |read|
        answers << API.query(:context => @context, :name => "#{L}.#{read}", :params => params)
      end
    end
    answers << choose_newer(id, write("newer.json", project))
    assert(answers.all? { |answer| answer.fetch("status") == "completed" }, answers.inspect)
    pages = answers.map { |answer| answer.fetch("value") }.grep(Hash).select { |value| value["rows"] }
    assert_equal 18, pages.sum { |page| page.fetch("rows").length }
    text = JSON.generate(answers)
    refute_includes text, PROJECT_NUMBER
    refute_includes text, @directory
  end
end
