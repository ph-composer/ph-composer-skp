# frozen_string_literal: true

require_relative "../test_helper"

# The grid's operations through the public API (context/CONTRACTS.md, "Underlays"): grid.get and grid.update, the
# check over placed drawings with each result and the worst of them, and Locate drawing a line of the result and
# clearing it. Synthetic drawings only.
class UnderlayGridTest < PhComposerTestCase
  API = PhComposer::API
  U = PhComposer::Underlays
  STORE = U::Schema::STORE
  OVERLAY = PhComposer::Zones::Faces::LocateHighlight::Overlay
  PREFIX = "ph_composer.underlays.grid"
  PLAN = "und_Plan00000001"
  SOUTH = "und_South0000001"
  LOOSE = "und_Loose0000001"
  INCHES = 1 / 0.0254
  EMPTY = { "lines" => [], "heights" => [] }.freeze
  # A on the wall drawn on it, B 24 mm off its wall, C where nothing is drawn.
  GRID = { "lines" => [{ "label" => "A", "points_m" => [[0, 0], [0, 9]] },
                       { "label" => "B", "points_m" => [[6, 0], [6, 9]] },
                       { "label" => "C", "points_m" => [[20, 0], [20, 9]] }],
           "heights" => [{ "label" => "First floor", "height_m" => 3.2 }] }.freeze

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @sequence = 0
    @next_id = 7000
  end

  def test_the_grid_reads_empty_then_is_written_whole_in_one_undo_step_with_its_labels_trimmed
    assert_equal EMPTY, query("#{PREFIX}.get")
    asked = { "lines" => [{ "label" => "  A ", "points_m" => [[0, 0], [0, 9]] }],
              "heights" => [{ "label" => "First floor ", "height_m" => 3.2 }] }

    outcome = invoke("#{PREFIX}.update", "grid" => asked, "expected_grid" => EMPTY)

    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    written = query("#{PREFIX}.get")
    assert_equal %w[A First\ floor], [written["lines"][0]["label"], written["heights"][0]["label"]]
    assert_equal ["Change Grid"], committed
  end

  def test_the_grid_refuses_a_label_used_twice_points_too_close_and_a_grid_read_before_a_change
    twice = { "lines" => [{ "label" => "A", "points_m" => [[0, 0], [0, 9]] },
                          { "label" => "A ", "points_m" => [[1, 0], [1, 9]] }], "heights" => [] }
    close = { "lines" => [{ "label" => "A", "points_m" => [[0, 0], [0, 0.005]] }], "heights" => [] }
    [twice, close].each do |grid|
      outcome = invoke("#{PREFIX}.update", "grid" => grid, "expected_grid" => EMPTY)
      assert_equal %w[refused validation.failed], outcome.values_at("status", "code"), outcome.inspect
    end
    invoke("#{PREFIX}.update", "grid" => GRID, "expected_grid" => EMPTY)

    stale = invoke("#{PREFIX}.update", "grid" => EMPTY, "expected_grid" => EMPTY)

    assert_equal %w[refused target.changed], stale.values_at("status", "code"), stale.inspect
    assert_equal GRID, query("#{PREFIX}.get")
  end

  def test_a_plan_reports_each_line_and_its_worst_an_unplaced_drawing_is_listed_and_never_read
    write_grid(GRID)
    plan_drawing
    loose = drawing(LOOSE, "plan", nil, Geom::Transformation.new, [edge([0, 0], [0, 9])])
    def loose.entities = raise("an unplaced drawing was read")

    result = query("#{PREFIX}.check")

    assert_equal GRID, result.fetch("grid")
    plan, unplaced = result.fetch("underlays")
    assert_equal [PLAN, "off"], plan.values_at("id", "result")
    assert_equal %w[agrees off none], plan.fetch("lines").map { |row| row.fetch("result") }
    assert_equal({ "kind" => "grid", "label" => "B" }, plan.fetch("worst").slice("kind", "label"))
    assert_in_delta(-0.024, plan.dig("worst", "offset_m"), 1e-9)
    off = plan.fetch("lines")[1]
    assert_in_delta 6.024, off.fetch("run_m")[0][0], 1e-9
    assert_in_delta 6.0, off.fetch("line_m")[0][0], 1e-9
    assert_in_delta 3.2, off.fetch("line_m")[0][2], 1e-9
    assert_nil plan.fetch("lines")[2]["line_m"]
    assert_equal plan_fit, plan.fetch("fit")
    assert_equal [LOOSE, "not_placed", []], unplaced.values_at("id", "result", "lines")
  end

  def test_a_drawing_agrees_with_every_line_or_has_none_to_check
    write_grid("lines" => [GRID["lines"][0]], "heights" => GRID["heights"])
    plan_drawing
    found = query("#{PREFIX}.check").fetch("underlays")
    assert_equal [["agrees", nil]], found.map { |row| row.values_at("result", "worst") }

    write_grid("lines" => [], "heights" => GRID["heights"])
    assert_equal ["no_lines"], query("#{PREFIX}.check").fetch("underlays").map { |row| row.fetch("result") }
  end

  def test_an_elevation_takes_the_grid_lines_crossing_it_upright_and_every_height_line_level
    write_grid("lines" => [{ "label" => "A", "points_m" => [[0, -5], [0, 5]] },
                           { "label" => "Along", "points_m" => [[0, 0], [9, 0.1]] }],
               "heights" => GRID["heights"])
    fit = { "drawing_m" => [[0, 0], [9, 0]], "model_m" => [[0, 0, 0], [9, 0, 0]], "scale" => 1.0 }
    solved = U::Fit.solve(:kind => "upright", :drawing_m => fit["drawing_m"], :model_m => fit["model_m"])
    drawing(SOUTH, "upright", fit, U::Drawing.transformation(solved.matrix),
            [edge([0, 0], [0, 6]), edge([0, 3.2], [9, 3.2])])

    found = query("#{PREFIX}.check", "ids" => [SOUTH]).fetch("underlays").first

    assert_equal [%w[grid A agrees], ["height", "First floor", "agrees"]],
                 found.fetch("lines").map { |row| row.values_at("kind", "label", "result") }
    assert_equal "agrees", found.fetch("result")
  end

  # An import leaves every Edge inside one component instance: the check reads it through the instance's own move.
  def test_edges_inside_a_component_are_checked_where_the_component_puts_them
    write_grid("lines" => [GRID["lines"][1]], "heights" => [])
    definition = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([edge([0, 0], [0, 9])]))
    block = Sketchup::ComponentInstance.new(@next_id += 1, definition)
    block.transformation = Geom::Transformation.translation([6.024 * INCHES, 0, 0])
    drawing(PLAN, "plan", plan_fit, at_height, [block])

    row = query("#{PREFIX}.check").fetch("underlays").first.fetch("lines").first

    assert_equal "off", row.fetch("result")
    assert_in_delta(-0.024, row.fetch("offset_m"), 1e-9)
    assert_in_delta 6.024, row.fetch("run_m")[0][0], 1e-9
    assert_in_delta 3.2, row.fetch("run_m")[0][2], 1e-9
  end

  def test_the_check_refuses_an_underlay_that_is_not_in_the_model
    outcome = API.query(:context => @context, :name => "#{PREFIX}.check", :params => { "ids" => [SOUTH] })

    assert_equal %w[refused target.not_found], outcome.values_at("status", "code")
  end

  def test_locate_draws_the_line_and_the_run_until_the_selection_or_the_model_changes_and_never_selects
    line = [[6, 0, 3.2], [6, 9, 3.2]]
    run = [[6.024, 0, 3.2], [6.024, 9, 3.2]]
    show = -> { view("#{PREFIX}.locate", "line_m" => line, "run_m" => run) }

    assert_equal({ "lines" => 2 }, show.call)
    highlight = U::GridLocate.highlight(@session)
    assert_in_delta 6.024, highlight.dashed.first.x / INCHES, 1e-9
    assert_in_delta 6.0, highlight.segments.first.x / INCHES, 1e-9
    assert_equal 1, @model.overlays.count { |overlay| overlay.is_a?(OVERLAY) }
    assert_empty @model.selection.to_a
    refute PhComposer::Zones::Faces.locate_highlight(@session).active?, "Zones' own Locate is left alone"

    view("#{PREFIX}.clear_locate", {})
    refute highlight.active?
    assert_equal 0, @model.overlays.count { |overlay| overlay.is_a?(OVERLAY) }
    %i[selection_changed transaction_committed transaction_undone transaction_redone model_activated].each do |kind|
      show.call
      @session.host_event(kind)
      refute highlight.active?, kind
    end
    show.call
    @session.detach
    assert_equal 0, @model.overlays.count { |overlay| overlay.is_a?(OVERLAY) }, "it goes with the session"
  end

  # The check streams a drawing's Edges into the sums once. 100,000 Edges against 8 lines through the stub host;
  # SketchUp's own reading time is a native measurement.
  def test_a_drawing_of_100000_edges_is_checked_against_8_lines_in_one_pass
    lines = Array.new(8) { |index| { "label" => "G#{index}", "points_m" => [[index * 3.0, 0], [index * 3.0, 30]] } }
    write_grid("lines" => lines, "heights" => [])
    edges = Array.new(100_000) do |index|
      x = (index % 1000) * 0.03
      y = (index / 1000) * 0.3
      edge([x, y], [x, y + 0.25])
    end
    drawing(PLAN, "plan", plan_fit, at_height, edges)

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    found = query("#{PREFIX}.check").fetch("underlays").first
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

    assert_equal ["agrees"] * 8, found.fetch("lines").map { |row| row.fetch("result") }
    warn format("grid.check, 100,000 Edges x 8 lines, stub host: %.2f s", elapsed) if ENV["UNDERLAY_TIMING"]
    assert_operator elapsed, :<, 20.0
  end

  def test_a_stored_null_grid_is_unreadable_and_no_write_replaces_it
    @model.set_attribute(U::Grid::SETTINGS.store.dictionary, U::Grid::SETTINGS.store.key, "null")

    read = API.query(:context => @context, :name => "#{PREFIX}.get", :params => {})
    write = invoke("#{PREFIX}.update", "grid" => GRID, "expected_grid" => EMPTY)

    assert_equal %w[refused record.unreadable], read.values_at("status", "code"), read.inspect
    assert_equal %w[refused record.unreadable], write.values_at("status", "code"), write.inspect
    assert_equal "null", @model.get_attribute(U::Grid::SETTINGS.store.dictionary, U::Grid::SETTINGS.store.key)
    assert_empty committed
  end

  def test_grid_writes_advance_the_revision_but_leave_the_model_generation_and_geometry_caches
    generations = @session.panel_generations
    before = [generations.model_generation, @session.revision]
    grids = [EMPTY, { "lines" => [GRID["lines"][0]], "heights" => [] }, GRID, EMPTY]
    grids.each_cons(2) do |expected, grid|
      outcome = invoke("#{PREFIX}.update", "grid" => grid, "expected_grid" => expected)
      assert_equal "completed", outcome.fetch("status"), outcome.inspect
    end

    assert_equal before.first, generations.model_generation, "no Model projection is invalidated"
    assert_equal before.last + 3, @session.revision
  end

  def test_the_unrestricted_check_refuses_two_groups_carrying_one_id_as_the_named_check_does
    write_grid(GRID)
    plan_drawing
    plan_drawing

    outcomes = [{}, { "ids" => [PLAN] }].map do |params|
      API.query(:context => @context, :name => "#{PREFIX}.check", :params => params)
    end

    assert_equal [%w[refused target.ambiguous]] * 2, outcomes.map { |outcome| outcome.values_at("status", "code") }
  end

  # A Group moved by any means, its record unchanged, and any change made outside PH-Composer give a new drawing
  # state; a rename, a tag shown or hidden and PH-Composer's own grid write do not.
  def test_the_drawing_state_follows_the_actual_placement_and_outside_edits_and_matches_the_list
    write_grid(GRID)
    group = plan_drawing
    state = -> { query("ph_composer.underlays.list").fetch("underlays").first.fetch("drawing_state") }
    checked = query("#{PREFIX}.check").fetch("underlays").first
    first = state.call
    assert_equal first, checked.fetch("drawing_state")
    assert_equal "agrees", checked.dig("lines", 0, "result")

    group.name = "Renamed"
    group.hidden = true
    invoke("#{PREFIX}.update", "grid" => EMPTY, "expected_grid" => GRID)
    # SketchUp may report PH-Composer's own commit while its operation is still open: that is never outside.
    @session.mutate do
      @session.host_event(:transaction_committed)
      true
    end
    assert_equal first, state.call, "a rename, Hide and a grid write leave the drawing state"

    group.transformation = Geom::Transformation.translation([0.024 * INCHES, 0, 0]) * group.transformation
    moved = state.call
    refute_equal first, moved, "a 24 mm move with the record unchanged is a new state"
    @session.host_event(:transaction_committed)
    refute_equal moved, state.call, "a commit outside PH-Composer may have changed the drawing"
  end

  private

  def plan_fit
    { "drawing_m" => [[0, 0], [9, 0]], "model_m" => [[0, 0, 3.2], [9, 0, 3.2]], "scale" => 1.0 }
  end

  def at_height
    Geom::Transformation.new([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 3.2 * INCHES, 1])
  end

  # A plan at 3.2 m: a wall on A, one 24 mm to the side of B, and nothing near C.
  def plan_drawing
    drawing(PLAN, "plan", plan_fit, at_height, [edge([0, 0], [0, 9]), edge([6.024, 0], [6.024, 9])])
  end

  def drawing(id, kind, fit, transformation, contents)
    group = Sketchup::Group.new(@next_id += 1, Sketchup::Entities.new(contents), :transformation => transformation,
                                                                                 :name => id)
    STORE.write(group, { "schema_version" => 1, "id" => id, "kind" => kind, "file_name" => "#{id}.dxf",
                         "source_sha256" => nil, "fit" => fit, "tag_persistent_id" => nil })
    @model.entities << group
    group
  end

  def edge(from, to)
    Sketchup::Edge.new(@next_id += 1, Geom::Point3d.new(*from.map { |value| value * INCHES }, 0),
                       Geom::Point3d.new(*to.map { |value| value * INCHES }, 0))
  end

  def write_grid(grid)
    U::Grid::SETTINGS.store.write(@model, grid)
  end

  def committed
    @model.operations.select { |operation| operation.last == :committed }.map(&:first)
  end

  def query(name, params = {})
    outcome = API.query(:context => @context, :name => name, :params => params)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.fetch("value")
  end

  def view(name, params)
    outcome = API.view(:context => @context, :name => name, :params => params)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.fetch("value")
  end

  def invoke(name, params)
    @sequence += 1
    API.invoke(:context => @context, :name => name, :params => params,
               :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end
end
