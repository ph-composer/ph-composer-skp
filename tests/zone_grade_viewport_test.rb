# frozen_string_literal: true

require_relative "test_helper"
require_relative "support/grade_fixtures"

# What Split walls at grade's dialog asks of the viewport: the grade line drawn and cleared, SketchUp's selection read
# as a surface, and the Ground walls selected after a split.
class ZoneGradeViewportTest < PhComposerTestCase
  include GradeFixtures

  Z = PhComposer::Zones
  LINES = Z::Grade::Lines
  OVERLAY = Z::Faces::LocateHighlight::Overlay

  def setup
    super
    PhComposer.compose
    @model = Sketchup.active_model
    @session = PhComposer::Sessions.for(@model)
    @context = PhComposer::API.connect(:session_id => @session.id)
    @sequence = 0
  end

  def test_show_draws_the_line_solid_on_cut_walls_and_dashed_on_a_wall_left_whole
    group = box("A", 100, [0, 0, 4, 3])
    glue_window(group, group.entities.to_a.grep(Sketchup::Face)[2], [1, 0, 0.5], [2, 0, 1.5])

    outcome = view("ph_composer.zones.grade.show", "grade" => { "height_m" => 1.0 })

    assert_equal({ "cut" => 3, "left" => 1 }, outcome.fetch("value"))
    highlight = LINES.highlight(@session)
    heights = (highlight.segments + highlight.dashed).map { |point| (point.z * 0.0254).round(9) }.uniq
    assert_equal [1.0], heights
    assert_equal 4.0, (highlight.dashed.each_slice(2).sum { |from, to| (to - from).length * 0.0254 }).round(9)
    assert_equal 1, @model.overlays.count { |overlay| overlay.is_a?(OVERLAY) }
  end

  def test_the_line_is_cut_at_the_outline_and_its_holes_not_drawn_across_them
    group = box("H", 500, [0, 0, 4, 3])
    group.entities.erase_entities(group.entities.to_a.grep(Sketchup::Face)[2])
    group.entities << face(599, [[0, 0, 0], [4, 0, 0], [4, 0, 3], [0, 0, 3]], "H", 3, "Wall", "Outdoors",
                           :holes => [[[1, 0, 0.5], [1, 0, 1.0], [3, 0, 1.0], [3, 0, 0.5]]])

    view("ph_composer.zones.grade.show", "grade" => { "height_m" => 1.0 })

    south = LINES.highlight(@session).segments.each_slice(2).select { |from, to| [from.y, to.y].all?(&:zero?) }
    assert_equal [[0.0, 1.0], [3.0, 4.0]], south.map { |pair| pair.map { |point| (point.x * 0.0254).round(9) }.sort }
                                                .sort
  end

  def test_hide_a_change_to_the_model_and_an_undo_clear_the_line_and_leave_locate_alone
    box("A", 100, [0, 0, 4, 3])
    show = -> { view("ph_composer.zones.grade.show", "grade" => { "height_m" => 1.0 }) }
    show.call
    @session.host_event(:selection_changed)
    assert LINES.highlight(@session).active?, "a selection change leaves the grade line"

    view("ph_composer.zones.grade.hide", {})
    refute LINES.highlight(@session).active?
    %i[transaction_committed transaction_undone transaction_redone model_activated].each do |kind|
      show.call
      @session.host_event(kind)
      refute LINES.highlight(@session).active?, kind
    end
    refute Z::Faces.locate_highlight(@session).active?
  end

  def test_selection_answers_the_selected_surface_and_what_it_is
    terrain = terrain_group(900, [[-2, -2, 6, 5, 1.0]])
    terrain.name = "Terrain"
    @model.selection.add(terrain)

    assert_equal({ "surface" => [[900]], "label" => "Terrain" },
                 query("ph_composer.zones.grade.selection").fetch("value"))

    @model.selection.clear
    faces = [[-2, 2], [2, 6]].each_with_index.map do |(x0, x1), index|
      points = [[x0, -2], [x1, -2], [x1, 5], [x0, 5]].map { |x, y| metres([x, y, 1.0]) }
      Sketchup::Face.new(910 + index, {}, :points => points).tap { |loose| @model.entities << loose }
    end
    @model.selection.add(faces)
    assert_equal({ "surface" => [[910], [911]], "label" => "2 Faces" },
                 query("ph_composer.zones.grade.selection").fetch("value"))
  end

  def test_selection_refuses_nothing_selected
    result = query("ph_composer.zones.grade.selection")

    assert_equal %w[refused grade.surface_invalid], result.values_at("status", "code")
  end

  def test_select_ground_selects_every_ground_wall_after_a_split
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })

    outcome = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 1.0 })

    assert_equal({ "selected" => 4 }, outcome.fetch("value"))
    selected = @model.selection.to_a.map { |face| Z::Faces::FACE_STORE.read(face) }
    assert_equal [%w[Wall Ground]], selected.map { |record| record.values_at("face_type", "boundary_condition") }.uniq
    assert(@model.selection.to_a.all? { |face| group.entities.to_a.include?(face) })
  end

  private

  def view(name, params)
    outcome = PhComposer::API.view(:context => @context, :name => name, :params => params)
    assert_equal "completed", outcome.fetch("status"), outcome.inspect
    outcome
  end

  def query(name, params = {})
    PhComposer::API.query(:context => @context, :name => name, :params => params)
  end

  def split(params)
    @sequence += 1
    PhComposer::API.invoke(:context => @context, :name => "ph_composer.zones.grade.split", :params => params,
                           :request => { "sequence" => @sequence, "expected_revision" => @session.revision })
  end
end
