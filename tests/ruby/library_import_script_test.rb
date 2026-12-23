# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/ph_navigator_project"
require_relative "../../tools/examples/authoring/ph_navigator_catalog_handoff"

# A Model made with the one-time handoff script, compared with the same project read as a library: every record the
# script wrote matches its row by name and is linked by the import, Assemblies and Window Types included, so the next
# compare finds each one by source and the same.
class LibraryImportScriptTest < PhComposerTestCase
  include PhNavigatorProject

  API = PhComposer::API
  L = "ph_composer.library"
  KINDS = %w[materials frames glazings psi_install_types assemblies window_types].freeze
  HANDOFF = PhComposerPhNavigatorCatalogHandoff

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id, :capabilities => %w[read view model_write setup])
    @directory = Dir.mktmpdir("library-import-script")
  end

  def teardown
    FileUtils.rm_rf(@directory)
    super
  end

  def query(name, params)
    result = API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", result.fetch("status"), result.inspect
    result.fetch("value")
  end

  def test_records_the_script_wrote_are_linked_and_then_matched_by_source
    path = File.join(@directory, "project.json")
    File.write(path, JSON.generate(project))
    receipt = HANDOFF.import(path, :expected_digest => HANDOFF.plan(path).fetch("digest"))
    assert_equal "completed", receipt.fetch("status"), receipt.inspect
    PhComposer::Library::Setup.add_file(:id => "navigator", :label => "Project", :path => path)
    generations = KINDS.to_h do |kind|
      loaded = API.setup(:context => @context, :name => "#{L}.load", :params => { "provider_id" => "navigator",
                                                                                  "kind" => kind })
      [kind, loaded.dig("value", "generation")]
    end
    params = { "provider_id" => "navigator", "generations" => generations }
    rows = query("#{L}.compare", params).fetch("rows")
    assert_equal({ "link" => 9 }, rows.map { |row| row.fetch("state") }.tally)
    assert(rows.all? { |row| row.fetch("removed_user_data").empty? })
    items = rows.map do |row|
      row.slice("kind", "library_id", "record_id", "expected_digest").merge("choice" => row.fetch("default_choice"))
    end
    result = API.invoke(:context => @context, :name => "#{L}.import",
                        :params => params.merge("items" => items),
                        :request => { "sequence" => 1, "expected_revision" => @session.revision })
    assert_equal "committed", result["effect"], result.inspect
    assert_equal 9, result.dig("value", "linked")
    assert_equal ["same"], query("#{L}.compare", params).fetch("rows").map { |row| row.fetch("state") }.uniq
    reply = API.query(:context => @context, :name => "ph_composer.assemblies.assemblies.all")
    wall = reply.dig("value", "records").first
    assert_equal "asm_wall", wall.dig("values", "source", "record_id")
    assert_equal "seg_insulation", wall.dig("values", "layers", 1, "segments", 0, "user_data", "ph_navigator",
                                            "source_id")
  end
end
