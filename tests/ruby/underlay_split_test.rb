# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/underlay_drawings"

# Splitting one sheet into an underlay per view (context/CONTRACTS.md, "Underlays"). The sheet is a synthetic
# file the stub importer reads: two elevations side by side, one drawn partly in a block, and a border round both.
class UnderlaySplitTest < PhComposerTestCase
  include UnderlayDrawings

  INCH = 0.0254
  SHEET = <<~CAD
    PHC-SYNTHETIC-CAD
    EDGE A-WALL 0 0 100 0
    BLOCK A-WALL 0 0 0 90
    EDGE A-WALL 300 0 400 0
    EDGE A-GRID 390 -10 390 500
    EDGE A-BORDER -50 -50 900 -50
  CAD
  SOUTH = { "name" => "South elevation", "box_m" => [[-10 * INCH, -10 * INCH], [150 * INCH, 100 * INCH]] }.freeze
  # The same rule whichever two opposite corners are given, in either order.
  NORTH = { "name" => "North elevation", "box_m" => [[410 * INCH, -20 * INCH], [250 * INCH, 100 * INCH]] }.freeze

  def setup
    super
    connect_underlays
  end

  def teardown
    FileUtils.rm_rf(@folder)
    super
  end

  def test_one_sheet_becomes_one_locked_tagged_underlay_a_view_in_one_undo_step
    id = import_drawing("A-201.dxf", SHEET)
    @model.active_layer = @model.layers.add("Walls")
    outcome = split(id, SOUTH, NORTH)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    views = outcome.dig("value", "views")
    assert_equal [["South elevation", 2], ["North elevation", 2]], views.map { |view| view.values_at("name", "edges") }
    assert_equal 1, outcome.dig("value", "edges_left"), "the border has no end in either view"
    assert_equal ["Import Underlay", "Split Underlay"], committed

    assert_nil drawing(id), "the sheet is replaced"
    views.each do |view|
      group = drawing(view.fetch("id"))
      assert_equal [view.fetch("name")] * 2, [group.name, group.layer.name]
      assert_equal "CAD Underlays", group.layer.folder.name
      assert group.locked?
      assert(group.entities.to_a.all? { |edge| edge.is_a?(Sketchup::Edge) && edge.layer.equal?(@model.layers[0]) })
      assert_equal ["A-201.dxf", Digest::SHA256.hexdigest(SHEET), nil],
                   STORE.read(group).values_at("file_name", "source_sha256", "fit")
    end
    refute_includes @model.layers.map(&:name), "A-201"
    @model.undo
    assert_equal id, STORE.read(underlay_group).fetch("id")
    assert_equal ["Layer0", "A-201", "Walls"], @model.layers.map(&:name)
  end

  # Points read from the sheet before the split still place the view.
  def test_a_view_keeps_the_sheets_coordinates_and_place_and_takes_what_edges_list_reads
    id = import_drawing("A-201.dxf", SHEET)
    box = NORTH.fetch("box_m").reverse
    before = edges_of(id, "box_m" => [[250 * INCH, -20 * INCH], [410 * INCH, 100 * INCH]])
    assert_equal 2, before.length, box.inspect
    moved = Geom::Transformation.new([10, 20, 30])
    underlay_group.transformation = moved
    view = split(id, NORTH).dig("value", "views", 0, "id")
    assert_equal before.sort, edges_of(view).sort
    assert_equal moved.to_a, drawing(view).transformation.to_a
  end

  def test_an_edge_with_an_end_in_two_views_goes_whole_to_both
    id = import_drawing("A-201.dxf", SHEET)
    halves = [[[-1 * INCH, -1 * INCH], [50 * INCH, 1 * INCH]], [[60 * INCH, -1 * INCH], [101 * INCH, 1 * INCH]]]
    outcome = split(id, *halves.each_with_index.map { |box, index| { "name" => "Half #{index}", "box_m" => box } })
    views = outcome.dig("value", "views")
    whole = [[0.0, 0.0], [100 * INCH, 0.0]]
    views.each do |view|
      assert_includes edges_of(view.fetch("id")).map { |edge| edge.map { |end_m| end_m.map { |v| v.round(6) } } }, whole
    end
    assert_equal 3, outcome.dig("value", "edges_left")
  end

  def test_a_component_already_in_the_model_is_read_and_left_as_it_was
    swing = @model.definitions.add("Swing")
    swing.entities << edge([0, 0], [30, 0])
    door = @model.entities.add_instance(swing, Geom::Transformation.new)
    id = import_drawing("A-101.dxf", "#{SHEET}USE A-DOOR Swing\n")
    assert_equal 3, split(id, SOUTH).dig("value", "views", 0, "edges")
    assert_equal 1, swing.entities.length
    assert_includes @model.entities.to_a, door
  end

  # A block scaled down can hold lines SketchUp takes as a point, which its builder refuses to draw.
  def test_a_line_too_short_to_draw_is_left_out
    id = import_drawing("A-201.dxf", "#{SHEET}EDGE A-WALL 5 5 5 5.0004\n")
    outcome = split(id, SOUTH)
    assert_equal [2, 4], [outcome.dig("value", "views", 0, "edges"), outcome.dig("value", "edges_left")]
  end

  def test_a_view_that_holds_no_edge_or_an_unusable_sheet_changes_nothing
    id = import_drawing("A-201.dxf", SHEET)
    empty = { "name" => "Empty", "box_m" => [[50, 50], [51, 51]] }
    refused = assert_refused("underlay.empty", id, SOUTH, empty)
    assert_includes refused.fetch("message"), "Empty"
    assert_refused "target.not_found", "und_AAAAAAAAAAAA", SOUTH
    assert_refused "params.invalid", id
    assert_refused "params.invalid", id, SOUTH.merge("name" => " ")

    other = @model.entities.add_group
    @model.active_path = [other]
    assert_refused "underlay.group_open", id, SOUTH
    @model.active_path = nil
    underlay_group.entities << Sketchup::Text.new(Sketchup::Entities.allocate_persistent_id)
    assert_refused "underlay.holds_other", id, SOUTH
    underlay_group.entities.to_a.first.set_attribute("ph_composer.shading", "record", "{}")
    assert_refused "target.foreign_records", id, SOUTH
  end

  def test_a_preview_of_another_view_does_not_match
    id = import_drawing("A-201.dxf", SHEET)
    assert_changed_preview "#{PREFIX}.split", { "id" => id, "views" => [SOUTH] }, { "id" => id, "views" => [NORTH] }
  end

  # The sheet is erased and the first view drawn before the second fails.
  def test_a_failure_at_the_second_view_brings_the_sheet_back_and_leaves_nothing_of_the_first
    id = import_drawing("A-201.dxf", SHEET)
    whole = ->(model) { [model.layers.map(&:name), model.definitions.map(&:name), model.entities.length] }
    before = whole.call(@model)
    edges = edges_of(id)
    add_tag = PhComposer::Underlays::Drawing.method(:add_tag)
    seen = []
    failing = lambda do |model, name|
      seen << [drawing(id).nil?, name]
      name == NORTH.fetch("name") ? raise("draw failed") : add_tag.call(model, name)
    end
    outcome = PhComposer::Underlays::Drawing.stub(:add_tag, failing) { split(id, SOUTH, NORTH) }
    assert_equal %w[failed rolled_back], outcome.values_at("status", "effect"), outcome.inspect
    assert_equal [[true, "South elevation"], [true, "North elevation"]], seen
    assert_equal before, whole.call(@model)
    assert underlay_group.locked?
    assert_equal [id, "A-201"], [STORE.read(underlay_group).fetch("id"), underlay_group.layer.name]
    assert_equal edges, edges_of(id)
  end

  private

  def split(id, *views)
    invoke("#{PREFIX}.split", "id" => id, "views" => views)
  end

  def edges_of(id, params = {})
    query("#{PREFIX}.edges.list", params.merge("id" => id)).dig("value", "edges_m")
  end

  def assert_refused(code, id, *views)
    before = [@model.entities.length, @model.layers.map(&:name)]
    outcome = split(id, *views)
    assert_equal ["refused", code], outcome.values_at("status", "code"), outcome.inspect
    assert_equal before, [@model.entities.length, @model.layers.map(&:name)]
    outcome
  end
end
