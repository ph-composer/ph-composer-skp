# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/agent_reads"
require "tmpdir"

# Importing, marking, placing, renaming and removing underlays through the public API (context/CONTRACTS.md,
# "Underlays"). The drawings are synthetic files the stub importer reads (tests/support/sketchup/catalogs.rb).
class UnderlayOperationsTest < PhComposerTestCase
  include AgentReads

  API = PhComposer::API
  STORE = PhComposer::Underlays::Schema::STORE
  PREFIX = "ph_composer.underlays"
  # A 360-inch line, a block, a solid hatch and a text label, on two of the file's layers.
  DRAWING = <<~CAD
    PHC-SYNTHETIC-CAD
    EDGE A-WALL 0 0 360 0
    EDGE A-GRID 0 0 0 240
    BLOCK A-WALL 10 10 20 10
    HATCH A-HATCH 0 0 10 10
    TEXT A-ANNO
  CAD

  def setup
    super
    @folder = Dir.mktmpdir("PRIVATE-SOURCE")
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    Sketchup::DefinitionList.reset_imports
  end

  def teardown
    FileUtils.rm_rf(@folder)
    super
  end

  def test_choosing_refuses_a_file_that_is_not_a_drawing_and_never_names_its_folder
    assert_equal "underlay.file_unsupported", choose(write("notes.txt", DRAWING)).fetch("code")
    outcome = choose(write("First Floor.DXF", DRAWING))
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    value = outcome.fetch("value")
    assert_equal ["First Floor.DXF", DRAWING.bytesize, Digest::SHA256.hexdigest(DRAWING)],
                 value.values_at("file_name", "size_bytes", "sha256")
    refute_includes JSON.generate(outcome), @folder
    assert_empty @model.operations
  end

  def test_an_agent_chooses_only_with_the_setup_grant_and_a_location_the_user_approved
    path = write("plan.dxf", DRAWING)
    filters = []
    user = API.connect(:session_id => @session.id, :capabilities => %w[read setup])
    approved = UI.stub(:openpanel, ->(_title, _folder, filter) { filters << filter && path }) do
      PhComposer::NativeApproval.setup(user, "ph_composer.locations.approve_file", {})
    end
    assert_equal "completed", approved.fetch("status"), approved.inspect
    assert_includes filters.first.split("|")[1].split(";"), "*.dxf", "the user's picker offers CAD drawings"
    assert_includes filters.first.split("|")[1].split(";"), "*.dwg"
    id = approved.dig("value", "id")
    reader = API.connect(:session_id => @session.id, :capabilities => %w[read])
    denied = API.setup(:context => reader, :name => "#{PREFIX}.files.choose",
                       :params => { "location" => { "id" => id } })
    assert_equal "request.capability_denied", denied.fetch("code")
    setup = API.connect(:session_id => @session.id, :capabilities => %w[read setup])
    assert_equal "access.user_required", API.setup(:context => setup, :name => "#{PREFIX}.files.choose").fetch("code")
    outcome = UI.stub(:openpanel, ->(*) { flunk "A location id must not open a picker." }) do
      API.setup(:context => setup, :name => "#{PREFIX}.files.choose", :params => { "location" => { "id" => id } })
    end
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    refute_includes JSON.generate(outcome), @folder
  end

  def test_import_adds_one_locked_tagged_group_of_edges_in_one_undo_step
    user_tag = @model.layers.add("A-WALL")
    file_id = chosen(write("first-floor.dxf", DRAWING))
    definitions = @model.definitions.length
    outcome = invoke("#{PREFIX}.import", "file_id" => file_id)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    id = outcome.dig("value", "id")
    assert_equal ["first-floor", "first-floor.dxf"], outcome.fetch("value").values_at("name", "file_name")
    assert_equal ["Import Underlay"], committed

    group = underlay_group
    record = STORE.read(group)
    assert_equal [id, "plan", "first-floor.dxf", Digest::SHA256.hexdigest(DRAWING), nil],
                 record.values_at("id", "kind", "file_name", "source_sha256", "fit")
    assert group.locked?
    assert_equal ["first-floor", "CAD Underlays"], [group.layer.name, group.layer.folder.name]
    assert_equal group.layer.persistent_id, record.fetch("tag_persistent_id")
    instance, = group.entities.to_a
    assert_equal 1, group.entities.length
    assert_kind_of Sketchup::ComponentInstance, instance
    contents = all_entities(instance.definition.entities)
    assert_equal 3, contents.grep(Sketchup::Edge).length
    assert_empty contents.grep(Sketchup::Face) + contents.grep(Sketchup::Text)
    assert(contents.all? { |entity| entity.layer.equal?(@model.layers[0]) })
    UI.run_timers
    assert_empty instance.definition.entities.instance_variable_get(:@observers), "the container watch never enters"
    assert_includes @model.layers.to_a, user_tag, "a tag the user already had is kept"
    assert_equal %w[Layer0 A-WALL first-floor], @model.layers.map(&:name)

    imported = Sketchup::DefinitionList.imports.last
    assert_equal({ :preserve_origin => true, :merge_coplanar_faces => false, :orient_faces => false,
                   :import_materials => false, :show_summary => false }, imported.fetch("options"))
    assert_equal "underlay.dxf", File.basename(imported.fetch("path"))
    refute File.exist?(File.dirname(imported.fetch("path"))), "the private copy and its side files are gone"
    assert_equal ["first-floor.dxf"], Dir.children(@folder), "no side file lands beside the source"
    refute_includes Marshal.dump(@model.entities), @folder
    refute_includes JSON.generate(outcome), @folder

    @model.undo
    assert_empty @model.entities.to_a
    assert_equal definitions, @model.definitions.length
    assert_equal %w[Layer0 A-WALL], @model.layers.map(&:name)
    assert_empty @model.layers.folders
  end

  def test_import_leaves_a_definition_already_in_the_model_as_it_was_and_uses_it_only_when_it_holds_edges
    existing = @model.definitions.add("Door")
    existing.entities << triangle
    file_id = chosen(write("plan.dxf", "#{DRAWING}USE A-DOOR Door\n"))
    assert_rolled_back "underlay.holds_other", "#{PREFIX}.import", "file_id" => file_id
    assert_equal 1, existing.entities.to_a.grep(Sketchup::Face).length
    assert_empty @model.entities.to_a

    swing = @model.definitions.add("Swing")
    swing.entities << edge([0, 0], [30, 0])
    door = chosen(write("door.dxf", "#{DRAWING}USE A-DOOR Swing\n"))
    assert_equal "completed", invoke("#{PREFIX}.import", "file_id" => door).fetch("status")
    instance, = underlay_group.entities.to_a
    assert instance.layer.equal?(@model.layers[0]), "the wrapper instance is Untagged, not the active tag"
    contents = all_entities(instance.definition.entities)
    assert_equal 4, contents.grep(Sketchup::Edge).length
    assert_empty contents.reject { |entity| [Sketchup::Edge, Sketchup::ComponentInstance].include?(entity.class) }
    assert_includes contents.grep(Sketchup::ComponentInstance).map(&:definition), swing
    assert_equal 1, swing.entities.length
  end

  # SketchUp 26.1 Mac can hand Ruby a wrong wrapper for a drawing's geometry; a copy of the definition reads right.
  def test_import_recovers_a_wrongly_wrapped_edge_from_a_copy_of_its_only_instance_definition
    file_id = chosen(write("wrapper.dxf", "#{DRAWING}MISWRAPPED A-WALL 0 0 5 5\n"))
    definitions = @model.definitions.length
    outcome = invoke("#{PREFIX}.import", "file_id" => file_id)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    instance, = underlay_group.entities.to_a
    assert_equal 1, underlay_group.entities.length, "the temporary instance is gone"
    assert_equal "underlay#1", instance.definition.name, "the drawing uses the copy"
    contents = all_entities(instance.definition.entities)
    assert_equal 4, contents.grep(Sketchup::Edge).length
    assert_empty contents.grep(Sketchup::Miswrapped)
    assert_equal [instance], instance.definition.instances
    refute @model.definitions["underlay"], "the unused original is removed"
    @model.undo
    assert_equal definitions, @model.definitions.length
  end

  def test_import_recovery_keeps_a_shared_block_shared_and_leaves_existing_components_alone
    swing = @model.definitions.add("Swing")
    swing.entities << edge([0, 0], [30, 0])
    door = @model.entities.add_instance(swing, Geom::Transformation.new)
    drawing = "#{DRAWING}MISBLOCK A-WALL 0 0 5 0\nUSE A-WALL MisBlock\nUSE A-DOOR Swing\n"
    outcome = invoke("#{PREFIX}.import", "file_id" => chosen(write("shared.dxf", drawing)))
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    instance, = underlay_group.entities.to_a
    placed = instance.definition.entities.to_a.grep(Sketchup::ComponentInstance)
    blocks = placed.select { |block| block.definition.name.start_with?("MisBlock") }
    assert_equal 2, blocks.length, "MISBLOCK and its USE"
    shared = blocks.first.definition
    assert blocks.last.definition.equal?(shared), "both placements share the copy"
    assert_equal "MisBlock#1", shared.name
    refute @model.definitions["MisBlock"], "the original MisBlock is removed once unused"
    assert_equal 2, shared.entities.length
    assert(shared.entities.all? { |entity| entity.is_a?(Sketchup::Edge) })
    assert door.definition.equal?(swing)
    assert_includes swing.instances, door
    assert_equal 1, swing.entities.length, "a component already in the Model is unchanged"
  end

  # Records what erase_entities is given, only while a test sets `erased`.
  module EraseSpy
    class << self
      attr_accessor :erased
    end

    def erase_entities(*entities)
      EraseSpy.erased&.concat(entities.flatten)
      super
    end
  end
  Sketchup::Entities.prepend(EraseSpy)

  def test_import_aborts_without_erasing_when_the_copy_is_wrongly_wrapped_too
    file_id = chosen(write("wrapper.dxf", "#{DRAWING}STUCK A-WALL 0 0 5 5\n"))
    definitions = @model.definitions.map(&:name)
    EraseSpy.erased = []
    assert_rolled_back "underlay.import_failed", "#{PREFIX}.import", "file_id" => file_id
    assert_empty EraseSpy.erased.grep(Sketchup::Miswrapped), "no wrongly wrapped entity is erased"
    assert_equal definitions, @model.definitions.map(&:name)
  ensure
    EraseSpy.erased = nil
  end

  def test_import_refuses_a_changed_unreadable_or_empty_drawing_and_adds_nothing
    path = write("plan.dxf", DRAWING)
    file_id = chosen(path)
    File.write(path, "#{DRAWING}EDGE A-WALL 0 0 1 1\n")
    assert_refused "underlay.file_changed", "#{PREFIX}.import", "file_id" => file_id
    assert_refused "underlay.file_changed", "#{PREFIX}.import", "file_id" => "ulf_AAAAAAAAAAAA"
    definitions = @model.definitions.length
    assert_rolled_back "underlay.import_failed", "#{PREFIX}.import", "file_id" => chosen(write("bad.dwg", "MALFORMED"))
    empty = chosen(write("empty.dxf", "PHC-SYNTHETIC-CAD\nHATCH A-HATCH 0 0 1 1\nTEXT A-ANNO\n"))
    assert_rolled_back "underlay.empty", "#{PREFIX}.import", "file_id" => empty
    assert_equal definitions, @model.definitions.length
    refute_includes JSON.generate(PhComposer::Diagnostics.tail), @folder, "no source folder in the log"
    assert_equal %w[Layer0], @model.layers.map(&:name)
    assert_empty @model.layers.folders
  end

  # The importer reads a private copy, checked against the bytes chosen just before it reads them, and the copy's
  # folder goes either way.
  def test_the_staged_copy_is_checked_and_removed_even_when_it_differs
    path = write("plan.dxf", DRAWING)
    chosen = PhComposer::Underlays::Files.choose(@session, path)
    staged = nil
    PhComposer::Underlays::Files.stage(chosen) { |copy| staged = copy }
    assert_equal "underlay.dxf", File.basename(staged)
    refute File.exist?(File.dirname(staged))
    File.write(path, "#{DRAWING}EDGE A-WALL 0 0 1 1\n")
    copies = -> { Dir.glob(File.join(Dir.tmpdir, "ph-composer-underlay*")) }
    before = copies.call
    error = assert_raises(PhComposer::CodedError) do
      PhComposer::Underlays::Files.stage(chosen) { flunk "A changed file must not be imported." }
    end
    assert_equal "underlay.file_changed", error.code
    assert_equal before, copies.call
  end

  def test_every_write_refuses_while_a_group_is_open
    id = import_drawing
    other = @model.entities.add_group
    @model.active_path = [other]
    assert_refused "underlay.group_open", "#{PREFIX}.import", "file_id" => chosen(write("b.dxf", DRAWING))
    assert_refused "underlay.group_open", "#{PREFIX}.place", fit("id" => id)
    assert_refused "underlay.group_open", "#{PREFIX}.remove", "id" => id
  end

  def test_place_writes_the_fit_and_transformation_in_one_step_and_place_again_starts_from_the_points
    id = import_drawing
    outcome = invoke("#{PREFIX}.place", fit("id" => id, "model_m" => [[1, 2, 3.2], [1, 11.144, 3.2]]))
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    assert_equal 90.0, outcome.dig("value", "fit", "turn_deg").round(6)
    group = underlay_group
    stored = STORE.read(group).fetch("fit")
    assert_equal [[[0.0, 0.0], [9.144, 0.0]], 1.0], stored.values_at("drawing_m", "scale")
    assert_in_delta 3.2 / 0.0254, group.transformation.to_a[14], 1e-9
    assert_in_delta 1.0 / 0.0254, group.transformation.to_a[12], 1e-9
    assert group.locked?
    assert_equal ["Import Underlay", "Place Underlay"], committed

    again = invoke("#{PREFIX}.place", { "id" => id, "kind" => "plan", "drawing_m" => stored.fetch("drawing_m"),
                                        "typed" => { "point_1_m" => [0, 0, 6.4], "distance_m" => 9.144 } })
    assert_equal "completed", again.fetch("status"), again.inspect
    assert_equal 6.4, STORE.read(group).dig("fit", "model_m", 0, 2)
    @model.undo
    assert_equal 3.2, STORE.read(underlay_group).dig("fit", "model_m", 0, 2)
  end

  def test_fit_reads_a_unit_slip_and_refuses_both_or_neither_target
    value = query("#{PREFIX}.fit", "kind" => "plan", "drawing_m" => [[0, 0], [0.762, 0]],
                                   "model_m" => [[0, 0, 0], [9.144, 0, 0]]).fetch("value")
    assert_equal [12.0, %w[ft in]], [value.fetch("scale"), value.fetch("slip").values_at("drawn", "read")]
    both = query("#{PREFIX}.fit", fit("typed" => { "point_1_m" => [0, 0, 0], "distance_m" => 1 }))
    assert_equal "validation.failed", both.fetch("code")
    upright = query("#{PREFIX}.fit", { "kind" => "upright", "drawing_m" => [[0, 0], [1, 0]],
                                       "typed" => { "point_1_m" => [0, 0, 0], "distance_m" => 1 } })
    assert_equal "validation.failed", upright.fetch("code")
  end

  def test_rename_and_remove_are_one_undo_step_each_and_keep_another_users_tag
    id = import_drawing
    group = underlay_group
    @model.layers.add("Ground floor")
    assert_equal "completed", invoke("#{PREFIX}.rename", "id" => id, "name" => "Ground floor").fetch("status")
    assert_equal ["Ground floor", "Ground floor (2)"], [underlay_group.name, underlay_group.layer.name]
    assert_equal "completed", invoke("#{PREFIX}.remove", "id" => id).fetch("status")
    assert_empty @model.entities.to_a
    assert_equal ["Layer0", "Ground floor"], @model.layers.map(&:name)
    assert_equal ["Import Underlay", "Rename Underlay", "Remove Underlay"], committed
    @model.undo
    assert_equal group.persistent_id, underlay_group.persistent_id
    assert underlay_group.locked?
    assert_includes @model.layers.map(&:name), "Ground floor (2)"
  end

  def test_remove_keeps_a_tag_something_else_uses_and_refuses_another_features_record_inside
    id = import_drawing
    other = @model.entities.add_group
    other.layer = underlay_group.layer
    assert_equal "completed", invoke("#{PREFIX}.remove", "id" => id).fetch("status")
    assert_includes @model.layers.map(&:name), "first-floor"

    id = import_drawing("second.dxf")
    underlay_group.entities.to_a.first.set_attribute("ph_composer.shading", "record", "{}")
    assert_refused "target.foreign_records", "#{PREFIX}.remove", "id" => id
  end

  def test_mark_locks_tags_and_marks_a_group_of_edges_and_refuses_faces_records_and_nesting
    edges = Sketchup::Entities.new([edge([0, 0], [100, 0])])
    group = Sketchup::Group.new(Sketchup::Entities.allocate_persistent_id, edges, {}, :name => "Survey")
    face = Sketchup::Group.new(Sketchup::Entities.allocate_persistent_id, Sketchup::Entities.new([triangle]))
    @model.entities << group
    @model.entities << face
    @model.selection.add([group, face])
    rows = query("#{PREFIX}.selection").dig("value", "groups")
    assert_equal [[true, nil], [false, "underlay.holds_other"]], rows.map { |row| row.values_at("markable", "code") }

    outcome = invoke("#{PREFIX}.mark", "entity_path" => [group.persistent_id])
    assert_equal ["completed", "Survey"], [outcome.fetch("status"), outcome.dig("value", "name")], outcome.inspect
    record = STORE.read(group)
    assert_equal [nil, nil, nil], record.values_at("file_name", "source_sha256", "fit")
    assert group.locked?
    assert_equal ["Survey", "CAD Underlays"], [group.layer.name, group.layer.folder.name]
    assert_equal ["Mark as Underlay"], committed
    assert_refused "underlay.holds_other", "#{PREFIX}.mark", "entity_path" => [face.persistent_id]
    assert_refused "target.wrong_kind", "#{PREFIX}.mark", "entity_path" => [group.persistent_id]
    assert_refused "params.invalid", "#{PREFIX}.mark", "entity_path" => [group.persistent_id, 1]
  end

  # Which drawing and version a Group marked by a script came from, as the caller gives them.
  def test_mark_keeps_the_source_it_is_given_and_list_returns_its_checksum
    group = edge_group("South elevation")
    source = { "file_name" => "A-201.dwg", "source_sha256" => "a" * 64 }
    params = { "entity_path" => [group.persistent_id], "source" => source }
    assert_changed_preview "#{PREFIX}.mark", params.merge("source" => source.merge("source_sha256" => "b" * 64)), params
    outcome = invoke("#{PREFIX}.mark", params)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    assert_equal source, STORE.read(group).slice("file_name", "source_sha256")
    row = query("#{PREFIX}.list").dig("value", "underlays", 0)
    assert_equal source, row.slice("file_name", "source_sha256")
  end

  def test_mark_refuses_half_a_source_a_folder_in_the_name_and_a_checksum_that_is_not_one
    group = edge_group("Survey")
    source = { "file_name" => "A-201.dwg", "source_sha256" => "a" * 64 }
    wrong = [source.except("source_sha256"), source.except("file_name"), source.merge("file_name" => " "),
             source.merge("file_name" => "/Users/someone/A-201.dwg"), source.merge("file_name" => "C:\\A-201.dwg"),
             source.merge("source_sha256" => "a" * 63), source.merge("source_sha256" => nil)]
    wrong.each do |given|
      assert_refused "params.invalid", "#{PREFIX}.mark", "entity_path" => [group.persistent_id], "source" => given
    end
    refute STORE.marks?(group)
  end

  def test_list_shows_each_underlay_and_the_view_commands_hide_and_locate_it
    id = import_drawing
    invoke("#{PREFIX}.place", fit("id" => id))
    row = query("#{PREFIX}.list").dig("value", "underlays", 0)
    assert_equal [id, "first-floor", "plan", true, true, 3.2], row.values_at("id", "name", "kind", "placed", "shown") +
                                                               [row.dig("placement", "height_m")]
    hidden = API.view(:context => @context, :name => "#{PREFIX}.set_visible",
                      :params => { "id" => id, "visible" => false })
    assert_equal false, hidden.dig("value", "shown"), hidden.inspect
    assert_equal false, query("#{PREFIX}.list").dig("value", "underlays", 0, "shown")
    located = API.view(:context => @context, :name => "#{PREFIX}.locate", :params => { "id" => id })
    assert_equal [underlay_group.persistent_id], located.dig("value", "entity_path")
    assert_equal [underlay_group], @model.selection.to_a
  end

  def test_edges_list_reads_the_drawing_in_its_own_coordinates_a_page_at_a_time
    id = import_drawing
    first = query("#{PREFIX}.edges.list", "id" => id, "limit" => 2).fetch("value")
    assert_equal 3, first.fetch("total")
    assert_equal [[0.0, 0.0], [9.144, 0.0]], first.fetch("edges_m").first.map { |point| point.map { |v| v.round(9) } }
    rest = query("#{PREFIX}.edges.list", "id" => id, "limit" => 2, "cursor" => first.fetch("next_cursor"))
           .fetch("value")
    assert_equal [1, nil], [rest.fetch("edges_m").length, rest.fetch("next_cursor")]
    boxed = query("#{PREFIX}.edges.list", "id" => id, "box_m" => [[-0.01, 6.0], [0.01, 7.0]]).fetch("value")
    assert_equal 1, boxed.fetch("total")
  end

  # Every page fits an agent's reply, and a cursor answers only the filter and revision it was read against.
  def test_an_agent_reads_a_large_drawing_in_bounded_pages_and_a_stale_cursor_is_refused
    lines = Array.new(1200) { |index| "EDGE A-WALL #{index} 0.123456789 #{index} 240.987654321" }
    id = import_drawing("large.dxf", "PHC-SYNTHETIC-CAD\n#{lines.join("\n")}\n")
    access = PhComposer::AgentAccess
    @executor = access::Executor.new(:tools => access::Tools::TABLE)
    issued = access::Tokens.issue(:capabilities => %w[read])
    @token = access::Tokens.snapshot.fetch(access::Tokens.digest(issued.fetch("token")))
    read = ->(params) { agent("query", "name" => "#{PREFIX}.edges.list", "params" => params) }
    page = completed(read.call("id" => id, "limit" => 500))
    assert_operator page.fetch("edges_m").length, :<, 500, "the page is cut to the byte budget"
    pages = [page]
    while (after = pages.last.fetch("next_cursor"))
      pages << completed(read.call("id" => id, "limit" => 500, "cursor" => after))
    end
    assert_operator pages.length, :>=, 3
    assert_equal 1200, pages.flat_map { |each| each.fetch("edges_m") }.uniq.length

    cursor = page.fetch("next_cursor")
    boxed = read.call("id" => id, "limit" => 500, "cursor" => cursor, "box_m" => [[0, 0], [1, 1]])
    assert_equal "params.invalid", boxed.fetch("code")
    assert_equal "completed", invoke("#{PREFIX}.rename", "id" => id, "name" => "Large").fetch("status")
    assert_equal "query.cursor_expired", read.call("id" => id, "limit" => 500, "cursor" => cursor).fetch("code")
  end

  # A stale tag id in the mark names a user's tag: rename, hide and remove leave that tag alone.
  def test_a_mark_naming_another_tag_never_renames_hides_or_removes_it
    id = import_drawing
    user_tag = @model.layers.add("Walls")
    group = underlay_group
    STORE.write(group, STORE.read(group).merge("tag_persistent_id" => user_tag.persistent_id))
    assert_equal "completed", invoke("#{PREFIX}.rename", "id" => id, "name" => "Level 1").fetch("status")
    assert_equal ["Level 1", "Walls", "first-floor"], [underlay_group.name, user_tag.name, underlay_group.layer.name]
    hidden = API.view(:context => @context, :name => "#{PREFIX}.set_visible",
                      :params => { "id" => id, "visible" => false })
    assert_equal "target.not_found", hidden.fetch("code")
    assert user_tag.visible?
    assert_nil query("#{PREFIX}.list").dig("value", "underlays", 0, "tag_name")
    assert_equal "completed", invoke("#{PREFIX}.remove", "id" => id).fetch("status")
    assert_equal %w[Layer0 first-floor Walls], @model.layers.map(&:name), "with no tag of its own, none is removed"
  end

  def test_remove_keeps_its_tag_while_another_drawing_an_unused_definition_or_the_user_is_on_it
    used_inside = lambda do |tag|
      inner = Sketchup::Entities.new([edge([0, 0], [10, 0]).tap { |line| line.layer = tag }])
      survey = Sketchup::Group.new(Sketchup::Entities.allocate_persistent_id, inner, {}, :name => "Survey")
      @model.entities << survey
      assert_equal "completed", invoke("#{PREFIX}.mark", "entity_path" => [survey.persistent_id]).fetch("status")
    end
    unused = ->(tag) { @model.definitions.add("Spare").entities << edge([0, 0], [1, 0]).tap { |e| e.layer = tag } }
    active = ->(tag) { @model.active_layer = tag }
    [used_inside, unused, active].each_with_index do |use, index|
      name = "drawing-#{index}"
      id = import_drawing("#{name}.dxf")
      tag = drawing(id).layer
      use.call(tag)
      assert_equal "completed", invoke("#{PREFIX}.remove", "id" => id).fetch("status")
      assert_includes @model.layers.map(&:name), name
    end
  end

  def test_the_rollback_check_sees_locks_tags_folders_assignments_and_unused_definitions
    id = import_drawing
    group = underlay_group
    scope = PhComposer::Underlays::MutationScope.new(:targets => [group.persistent_id])
    changes = [-> { group.locked = false }, -> { @model.layers.add("Extra") }, -> { @model.layers.add_folder("More") },
               -> { group.layer = @model.layers[0] }, -> { @model.definitions.add("Unused") },
               -> { @model.active_layer = group.layer }, -> { group.layer.visible = false }]
    changes.each do |change|
      before = scope.capture(@model)
      change.call
      refute scope.unchanged?(@model, before), "unchanged after #{change.source_location.inspect}"
    end
    root = PhComposer::Operations::EntityScope.new([], :members => [])
    before = root.capture(@model)
    group.locked = true
    assert root.unchanged?(@model, before), "the root scope alone does not read a lock"
    assert drawing(id)
  end

  # A host abort that leaves the unlocked Group in place: the outcome must not claim a rollback, and the cause
  # says nothing of one.
  def test_a_partial_abort_is_reported_unverified_with_no_assurance_in_the_cause
    id = import_drawing
    @model.define_singleton_method(:abort_operation) { true }
    @model.entities.define_singleton_method(:erase_entities) { |*| raise "erase failed" }
    outcome = invoke("#{PREFIX}.remove", "id" => id)
    assert_equal %w[failed operation.rollback_unverified unknown], outcome.values_at("status", "code", "effect")
    refute underlay_group.locked?
  end

  def test_an_import_whose_abort_is_unverified_says_nothing_of_what_was_added
    @model.define_singleton_method(:abort_operation) { true }
    empty = chosen(write("empty.dxf", "PHC-SYNTHETIC-CAD\nTEXT A-ANNO\n"))
    failed = invoke("#{PREFIX}.import", "file_id" => empty)
    assert_equal %w[operation.rollback_unverified underlay.empty], [failed.fetch("code"), failed.dig("detail", "cause")]
    refute_match(/Nothing was/, failed.fetch("message"))
  end

  def test_a_preview_differs_for_another_fit_with_the_same_matrix_or_another_mark_name
    id = import_drawing
    shifted = fit("id" => id, "drawing_m" => [[1, 0], [10.144, 0]], "model_m" => [[1, 0, 3.2], [10.144, 0, 3.2]])
    assert_equal query("#{PREFIX}.fit", fit({})).dig("value", "matrix"),
                 query("#{PREFIX}.fit", shifted.except("id")).dig("value", "matrix")
    assert_changed_preview "#{PREFIX}.place", fit("id" => id), shifted

    group = Sketchup::Group.new(Sketchup::Entities.allocate_persistent_id,
                                Sketchup::Entities.new([edge([0, 0], [100, 0])]), {}, :name => "Survey")
    @model.entities << group
    marked = { "entity_path" => [group.persistent_id] }
    assert_changed_preview "#{PREFIX}.mark", marked.merge("name" => "Level 1"), marked.merge("name" => "Level 2")
    assert_equal "completed", invoke("#{PREFIX}.mark", marked.merge("name" => "Level 2")).fetch("status")
    assert_equal ["Level 2", "Level 2"], [group.name, group.layer.name]
  end

  def test_mark_refuses_a_group_holding_anything_but_edges_groups_and_components
    # Stands for a construction point, an image or a section plane: no Face or Text, but not a drawing's either.
    other = Sketchup::Drawingelement.new(Sketchup::Entities.allocate_persistent_id)
    group = Sketchup::Group.new(Sketchup::Entities.allocate_persistent_id,
                                Sketchup::Entities.new([edge([0, 0], [100, 0]), other]))
    @model.entities << group
    assert_refused "underlay.holds_other", "#{PREFIX}.mark", "entity_path" => [group.persistent_id]
  end

  private

  def write(name, text)
    File.join(@folder, name).tap { |path| File.write(path, text) }
  end

  # The native picker answers `path`, as the panel's Import drawing… does.
  def choose(path)
    setup = API.connect(:session_id => @session.id, :capabilities => %w[read setup])
    UI.stub(:openpanel, ->(*) { path }) do
      PhComposer::NativeApproval.setup(setup, "#{PREFIX}.files.choose", {})
    end
  end

  def chosen(path)
    outcome = choose(path)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.dig("value", "file_id")
  end

  def import_drawing(name = "first-floor.dxf", text = DRAWING)
    outcome = invoke("#{PREFIX}.import", "file_id" => chosen(write(name, text)))
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.dig("value", "id")
  end

  def fit(params)
    { "kind" => "plan", "drawing_m" => [[0, 0], [9.144, 0]], "model_m" => [[0, 0, 3.2], [9.144, 0, 3.2]] }
      .merge(params)
  end

  # A root Group of one Edge, as a script leaves a drawing it drew itself.
  def edge_group(name)
    Sketchup::Group.new(Sketchup::Entities.allocate_persistent_id, Sketchup::Entities.new([edge([0, 0], [100, 0])]),
                        {}, :name => name).tap { |group| @model.entities << group }
  end

  def drawing(id)
    @model.entities.to_a.find { |entity| STORE.marks?(entity) && STORE.read(entity).fetch("id") == id }
  end

  def underlay_group
    groups = @model.entities.to_a.select { |entity| STORE.marks?(entity) }
    assert_equal 1, groups.length
    groups.first
  end

  def all_entities(entities)
    entities.to_a.flat_map do |entity|
      inside = entity.is_a?(Sketchup::ComponentInstance) ? all_entities(entity.definition.entities) : []
      [entity] + inside
    end
  end

  def triangle
    Sketchup::Face.new(Sketchup::Entities.allocate_persistent_id, {},
                       :points => [[0, 0, 0], [1, 0, 0], [1, 1, 0]].map { |point| Geom::Point3d.new(*point) })
  end

  def edge(from, to)
    Sketchup::Edge.new(Sketchup::Entities.allocate_persistent_id, Geom::Point3d.new(*from, 0),
                       Geom::Point3d.new(*to, 0))
  end

  def committed
    @model.operations.select { |operation| operation.last == :committed }.map(&:first)
  end

  def query(name, params = {})
    API.query(:context => @context, :name => name, :params => params)
  end

  def invoke(name, params)
    @sequence += 1
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end

  # Found only once the operation is open, as an import is: the operation is aborted and nothing kept, and the
  # outcome names the code as its cause.
  def assert_rolled_back(code, name, params)
    before = @model.entities.length
    outcome = invoke(name, params)
    found = [*outcome.values_at("status", "effect"), outcome.dig("detail", "cause")]
    assert_equal ["failed", "rolled_back", code], found, outcome.inspect
    assert_equal before, @model.entities.length
    refute_includes JSON.generate(outcome), @folder
  end

  # A preview of `planned` does not stand for `asked`: invoking `asked` with its digest refuses proposal.changed.
  def assert_changed_preview(name, planned, asked)
    preview = API.preview(:context => @context, :name => name, :params => planned)
    assert_equal "completed", preview.fetch("status"), preview.inspect
    @sequence += 1
    outcome = API.invoke(:context => @context, :name => name, :params => asked,
                         :request => { "sequence" => @sequence, "expected_revision" => @session.revision,
                                       "proposal_digest" => preview.fetch("proposal_digest") })
    assert_equal "proposal.changed", outcome.fetch("code"), outcome.inspect
  end

  def assert_refused(code, name, params)
    before = @model.entities.length
    outcome = invoke(name, params)
    assert_equal ["refused", code], outcome.values_at("status", "code"), outcome.inspect
    assert_equal before, @model.entities.length
  end
end
