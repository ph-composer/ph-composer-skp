# frozen_string_literal: true

require_relative "../test_helper"

# The underlay point tool (features/underlays/point_tool.rb): drawing points taken only on the underlay being
# placed, at the end nearest the pointer on screen, in its own coordinates however the Group is placed; Model points
# through inference; Escape taking point 1 back and then ending the tool; every other interruption dropping point 1;
# the run number and a stop for one run; refusals; and the menu item that opens the panel's dialog.
class UnderlayPointToolTest < PhComposerTestCase
  API = PhComposer::API
  STORE = PhComposer::Underlays::Schema::STORE
  PREFIX = "ph_composer.underlays"
  ID = "und_Ab12Cd34Ef56"
  OTHER = "und_Zz98Yy76Xx54"
  INCH = 0.0254

  def setup
    super
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = API.connect(:session_id => @session.id)
    @view = @model.active_view
    @notices = []
    PhComposer::Sessions.on_notice { |_session, message, tone| @notices << [message, tone] }
    # A placed drawing: turned a quarter, scaled by 2 and moved. Its line runs through a component placed 10 in
    # along, from 0 to 100 in, so its ends are at 10 and 110 in in the Group's own coordinates.
    @line = Sketchup::Edge.new(511, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(100, 0, 0))
    definition = Sketchup::ComponentDefinition.new(Sketchup::Entities.new([@line]))
    @block = Sketchup::ComponentInstance.new(510, definition)
    @block.transformation = Geom::Transformation.translation([10, 0, 0])
    turned = Geom::Transformation.new([0, 2, 0, 0, -2, 0, 0, 0, 0, 0, 2, 0, 1000, 500, 0, 1])
    @group = marked(500, ID, [@block], turned)
    @other_line = Sketchup::Edge.new(611, Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(50, 0, 0))
    @other = marked(600, OTHER, [@other_line], Geom::Transformation.new)
    @model.entities << @group << @other
  end

  def test_drawing_points_are_ends_of_lines_on_the_underlay_in_its_own_coordinates
    state = start("purpose" => "drawing", "id" => ID)
    assert_equal({ "active" => true, "run" => 1, "purpose" => "drawing", "id" => ID, "points_m" => [] }, state)
    assert_equal "Pick point 1 on First floor. Escape stops.", Sketchup.status_texts.last

    # The far end in the Model: 110 in along the turned, scaled line, at (1000, 720); the pointer a few pixels off.
    click_at([1003, 718], [@group, @block, @line])
    assert_equal "Pick point 2 on First floor. Escape takes point 1 back.", Sketchup.status_texts.last
    click_at([1000, 522], [@group, @block, @line])

    points = tool.state.fetch("points_m")
    assert_in_delta 110 * INCH, points[0][0], 1e-9
    assert_in_delta 0, points[0][1], 1e-9
    assert_in_delta 10 * INCH, points[1][0], 1e-9
    refute tool.active?, "the tool ends by itself at point 2"
    assert_empty @model.operations, "the tool writes nothing"
  end

  def test_a_line_on_another_drawing_or_none_is_not_taken
    start("purpose" => "drawing", "id" => ID)
    click_at([0, 0], [@other, @other_line])
    click_at([5, 5], nil)
    assert_empty tool.state.fetch("points_m")
    assert_equal "Pick an end of a line on First floor.", Sketchup.status_texts.last
    tool.onMouseMove(0, 0, 0, @view)
    assert_equal "Pick an end of a line on First floor.", @view.tooltip
  end

  # Measured on macOS: one pick at a drawing's origin found three of its lines, the first starting 3 in away.
  # The end taken is the one under the pointer, not the first line's.
  def test_of_several_lines_picked_the_end_nearest_the_pointer_is_taken_not_the_first_lines
    start("purpose" => "drawing", "id" => ID)
    # In the turned Group, its own (x, y) stands at (1000 - 2y, 500 + 2x): its origin at (1000, 500).
    first = edge(701, [3, 3], [3, 50])
    second = edge(702, [20, 0], [60, 0])
    third = edge(703, [0, 0], [0, 40])
    click_at([1000, 500], [[@group, first], [@group, second], [@group, third]])
    assert_equal [[0.0, 0.0]], tool.state.fetch("points_m")
  end

  def test_the_middle_of_a_long_line_takes_nothing
    start("purpose" => "drawing", "id" => ID)
    # 60 in along a line whose ends are at 10 and 110 in: 100 pixels from either.
    click_at([1000, 620], [@group, @block, @line])
    assert_empty tool.state.fetch("points_m")
    assert_equal "Pick an end of a line on First floor.", Sketchup.status_texts.last
  end

  def test_an_end_on_another_drawing_nearer_the_pointer_is_passed_by
    start("purpose" => "drawing", "id" => ID)
    nearer = Sketchup::Edge.new(612, Geom::Point3d.new(1002, 500, 0), Geom::Point3d.new(1100, 500, 0))
    click_at([1002, 500], [[@other, nearer], [@group, edge(703, [0, 0], [0, 40])]])
    assert_equal [[0.0, 0.0]], tool.state.fetch("points_m")
  end

  # A corner stands in blank paper: it is where the line of sight meets the drawing's plane, wherever that stands.
  def test_corners_are_taken_on_the_drawings_own_plane_and_the_box_follows_the_pointer
    look_down
    start("purpose" => "corners", "id" => ID)
    assert_equal "Pick one corner of a view on First floor. Escape stops.", Sketchup.status_texts.last
    # In the turned Group, its own (x, y) stands at (1000 - 2y, 500 + 2x).
    tool.onLButtonDown(0, 1000, 500, @view)
    assert_equal "Pick the opposite corner. Escape takes the first one back.", Sketchup.status_texts.last
    tool.onMouseMove(0, 940, 700, @view)
    tool.draw(@view)
    # Drawn on the screen, so a corner beyond the Model's bounds is not clipped; the stub's screen is seen from above.
    ring = @view.screen_draws.last[1].map { |point| [point.x.round, point.y.round] }.uniq
    assert_equal [[1000, 500], [1000, 700], [940, 700], [940, 500]].sort, ring.sort
    tool.onLButtonDown(0, 940, 700, @view)
    first, second = tool.state.fetch("points_m")
    [[0, 0], [100 * INCH, 30 * INCH]].zip([first, second]).each do |expected, actual|
      expected.zip(actual).each { |want, got| assert_in_delta want, got, 1e-9 }
    end
    refute tool.active?
    assert_empty @model.operations, "the tool writes nothing"
  end

  def test_a_corner_is_refused_along_the_drawings_plane_and_when_it_makes_no_box
    @view.define_singleton_method(:pickray) { |x, y| [Geom::Point3d.new(x, y, 5), Geom::Vector3d.new(1, 0, 0)] }
    start("purpose" => "corners", "id" => ID)
    tool.onLButtonDown(0, 1000, 500, @view)
    assert_empty tool.state.fetch("points_m")
    assert_equal "Turn the camera to look onto First floor.", Sketchup.status_texts.last
    look_down
    2.times { tool.onLButtonDown(0, 1000, 500, @view) }
    assert_equal 1, tool.state.fetch("points_m").length, "a double-click is one corner"
    assert_equal "Pick the opposite corner, across the view from the first.", Sketchup.status_texts.last
    tool.onCancel(0, @view)
    assert_empty tool.state.fetch("points_m"), "Escape takes the first corner back"
  end

  def test_the_state_gives_copies_of_its_points
    start("purpose" => "model")
    pick(:a, nil, [10, 0, 0])
    click(:a)
    tool.state.fetch("points_m").first[0] = 999
    assert_in_delta 0.254, tool.state.fetch("points_m").first[0], 1e-9
  end

  def test_model_points_come_from_inference_with_their_height
    start("purpose" => "model")
    pick(:a, nil, [0, 0, 3.2 / INCH])
    pick(:b, nil, [9.144 / INCH, 0, 3.2 / INCH])
    click(:a)
    click(:b)
    first, second = tool.state.fetch("points_m")
    [[0, 0, 3.2], [9.144, 0, 3.2]].zip([first, second]).each do |expected, actual|
      expected.zip(actual).each { |want, got| assert_in_delta want, got, 1e-9 }
    end
  end

  def test_escape_takes_point_one_back_then_ends_the_tool
    start("purpose" => "model")
    pick(:a, nil, [0, 0, 0])
    click(:a)
    tool.onCancel(0, @view)
    assert tool.active?
    assert_empty tool.state.fetch("points_m")
    tool.onCancel(0, @view)
    refute tool.active?
  end

  def test_every_other_interruption_drops_point_one_and_leaves_the_tool_picking
    start("purpose" => "model")
    pick(:a, nil, [0, 0, 0])
    pick(:b, nil, [100, 0, 0])
    { "Undo" => -> { tool.onCancel(2, @view) }, "the tool chosen again" => -> { tool.onCancel(1, @view) },
      "a suspension" => -> { tool.suspend(@view) } }.each do |interruption, call|
      click(:a)
      call.call
      assert tool.active?, interruption
      assert_empty tool.state.fetch("points_m"), interruption
    end
  end

  def test_a_callback_that_raised_drops_point_one
    start("purpose" => "drawing", "id" => ID)
    click_at([1000, 520], [@group, @block, @line])
    @view.define_singleton_method(:pick_helper) { raise "host failure" }
    tool.onMouseMove(0, 1000, 720, @view)
    assert_empty tool.state.fetch("points_m")
    assert tool.active?
  end

  def test_point_two_after_the_model_changed_is_refused_with_point_one
    start("purpose" => "model")
    pick(:a, nil, [0, 0, 0])
    pick(:b, nil, [100, 0, 0])
    click(:a)
    @session.send(:advance_revision_for, :transaction_redone)
    click(:b)
    assert_empty tool.state.fetch("points_m")
    assert tool.active?
    assert_equal ["The Model changed after point 1. Pick point 1 again.", :warning], @notices.last
    click(:a)
    click(:b)
    assert_equal 2, tool.state.fetch("points_m").length, "a new pair at the new revision is taken"
  end

  def test_a_stop_for_an_earlier_run_leaves_a_later_one_picking
    start("purpose" => "model")
    second = start("purpose" => "model").fetch("run")
    late = API.view(:context => @context, :name => "#{PREFIX}.point_tool.stop", :params => { "run" => second - 1 })
    assert_equal [true, second], [late.dig("value", "active"), late.dig("value", "run")]
    own = API.view(:context => @context, :name => "#{PREFIX}.point_tool.stop", :params => { "run" => second })
    refute own.dig("value", "active")
  end

  def test_each_start_is_a_new_run_and_stop_keeps_the_points
    start("purpose" => "model")
    pick(:a, nil, [0, 0, 0])
    click(:a)
    stopped = API.view(:context => @context, :name => "#{PREFIX}.point_tool.stop", :params => {})
    assert_equal [false, 1, 1], [stopped.dig("value", "active"), stopped.dig("value", "run"),
                                 stopped.dig("value", "points_m").length]
    assert_equal 2, start("purpose" => "drawing", "id" => ID).fetch("run")
    assert_empty tool.state.fetch("points_m")
  end

  def test_start_refuses_a_missing_drawing_an_open_group_and_a_drawing_run_without_an_id
    assert_equal "target.not_found", refused("purpose" => "drawing", "id" => "und_Missing00000")
    assert_equal "validation.failed", refused("purpose" => "drawing")
    @model.active_path = [@other]
    assert_equal "underlay.group_open", refused("purpose" => "model")
    refute tool.active?
  end

  def test_a_drawing_gone_while_picking_ends_the_run
    start("purpose" => "drawing", "id" => ID)
    @view.picks[[1000, 520]] = [@group, @block, @line]
    # Undo took the drawing away: no Group at the root carries its record now.
    STORE.write(@group, STORE.read(@group).merge("id" => "und_Gone00000000"))
    tool.onLButtonDown(0, 1000, 520, @view)
    refute tool.active?
    assert_equal ["That drawing is no longer in the Model.", :warning], @notices.last
  end

  def test_the_menu_item_opens_the_dialog_on_the_zones_page_and_only_from_the_extensions_menu
    item = PhComposer::Registry.current.menu_items.fetch("#{PREFIX}.open")
    opened = []
    @session.define_singleton_method(:open_in_panel) { |owner, intent| opened << [owner, intent] }
    item.handler.call(@session)
    assert_equal [[PREFIX, { "open" => "underlays" }]], opened
    assert_equal ["CAD Underlays…", true], [item.label, item.extensions_menu]
    refute item.available.call(nil), "not on the right-click menu"
  end

  private

  def marked(id, record_id, contents, transformation)
    name = record_id == ID ? "First floor" : "Other"
    group = Sketchup::Group.new(id, Sketchup::Entities.new(contents), :transformation => transformation, :name => name)
    STORE.write(group, { "schema_version" => 1, "id" => record_id, "kind" => "plan", "file_name" => "a.dxf",
                         "source_sha256" => nil, "fit" => nil, "tag_persistent_id" => nil })
    group
  end

  def tool
    PhComposer::Underlays.point_tool(@session)
  end

  # The camera straight above, one inch a pixel, as the stub's screen is.
  def look_down
    @view.define_singleton_method(:pickray) { |x, y| [Geom::Point3d.new(x, y, 900), Geom::Vector3d.new(0, 0, -1)] }
  end

  def start(params)
    outcome = API.view(:context => @context, :name => "#{PREFIX}.point_tool.start", :params => params)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome.fetch("value")
  end

  def refused(params)
    outcome = API.view(:context => @context, :name => "#{PREFIX}.point_tool.start", :params => params)
    refute_equal "completed", outcome.fetch("status")
    outcome.fetch("code")
  end

  # At a pixel of its own, `path` is what the pick finds and `position` (inches) what inference snaps to.
  def pick(name, path, position)
    @coordinates ||= {}
    @coordinates[name] ||= [100 + @coordinates.length, 100]
    @view.picks[@coordinates[name]] = path if path
    @view.inferences[@coordinates[name]] = { :position => Geom::Point3d.new(*position), :tooltip => "Endpoint" } if
      position
  end

  def click(name)
    tool.onLButtonDown(0, *@coordinates.fetch(name), @view)
  end

  # A click at `pixel`, where the pick finds `paths` (one path, several, or nil for none). The stub's screen is
  # the Model seen from above, one inch a pixel.
  def click_at(pixel, paths)
    @view.picks[pixel] = paths if paths
    tool.onLButtonDown(0, *pixel, @view)
  end

  # A line drawn straight in the turned Group, from and to its own [x, y] in inches.
  def edge(id, from, to)
    Sketchup::Edge.new(id, Geom::Point3d.new(*from, 0), Geom::Point3d.new(*to, 0))
  end
end
