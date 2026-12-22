# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/grade_fixtures"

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

    at_root = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 1.0 })
    assert_equal({ "selected" => 0, "not_selected" => 4, "unresolved" => 0 }, at_root.fetch("value"))
    assert_empty @model.selection.to_a

    @model.active_path = [group]
    outcome = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 1.0 })

    assert_equal({ "selected" => 4, "not_selected" => 0, "unresolved" => 0 }, outcome.fetch("value"))
    selected = @model.selection.to_a.map { |face| Z::Faces::FACE_STORE.read(face) }
    assert_equal [%w[Wall Ground]], selected.map { |record| record.values_at("face_type", "boundary_condition") }.uniq
    assert(@model.selection.to_a.all? { |face| group.entities.to_a.include?(face) })
    read = query("ph_composer.zones.faces.selection")
    assert_equal "completed", read.fetch("status"), read.inspect
    assert_equal 4, read.dig("value", "faces").length
  end

  # Leaving out a wall that was cut joins its pieces, so the piece the split named is gone: the grade alone reads the
  # Ground walls, the one left out being marked.
  def test_select_ground_after_leaving_out_a_wall_that_was_cut_reads_the_grade_alone
    group = box("A", 100, [0, 0, 4, 3])
    split("grade" => { "height_m" => 1.0 })
    records = group.entities.to_a.grep(Sketchup::Face).to_h { |face| [face, Z::Faces::FACE_STORE.read(face)] }
    cut_id = records.find { |face, _record| face.persistent_id == 103 }.last.dig("grade", "cut_id")
    below, record = records.find { |_face, piece| piece["grade"] == { "cut_id" => cut_id, "side" => "below" } }
    params = { "grade" => { "height_m" => 1.0 },
               "exempt" => [{ "zone_id" => "zon_AAAAAAAAAAAA", "zone_path" => [100],
                              "entity_path" => [below.persistent_id], "entity_id" => record.fetch("id") }] }
    split(params)

    stale = PhComposer::API.view(:context => @context, :name => "ph_composer.zones.grade.select_ground",
                                 :params => params)
    at_root = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 1.0 })
    assert_equal %w[refused target.not_found], stale.values_at("status", "code")
    assert_equal({ "selected" => 0, "not_selected" => 3, "unresolved" => 0 }, at_root.fetch("value"))
    assert_empty @model.selection.to_a

    @model.active_path = [group]
    outcome = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 1.0 })
    assert_equal({ "selected" => 3, "not_selected" => 0, "unresolved" => 0 }, outcome.fetch("value"))
    read = query("ph_composer.zones.faces.selection")
    assert_equal "completed", read.fetch("status"), read.inspect
    assert_equal 3, read.dig("value", "faces").length
  end

  # Faces::Locate.select filters to the open edit context (context/SKETCHUP_HOST_BEHAVIOR.md): the Ground walls of
  # another Zone are not added to the selection and are counted as not selected.
  def test_select_ground_counts_the_ground_walls_outside_the_open_group_as_not_selected
    box("A", 100, [0, 0, 4, 3])
    other = box("B", 200, [10, 0, 14, 3])
    split("grade" => { "height_m" => 1.0 })
    @model.active_path = [other]

    outcome = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 1.0 })

    assert_equal({ "selected" => 4, "not_selected" => 4, "unresolved" => 0 }, outcome.fetch("value"))
    assert(@model.selection.to_a.all? { |face| other.entities.to_a.include?(face) })
    read = query("ph_composer.zones.faces.selection")
    assert_equal "completed", read.fetch("status"), read.inspect
    assert_equal 4, read.dig("value", "faces").length

    # Nested inside a Building Group, opening the Building itself selects no Zone Faces.
    building = Sketchup::Group.new(500, Sketchup::Entities.new)
    box("C", 300, [20, 0, 24, 3], :into => building.entities)
    box("D", 400, [30, 0, 34, 3], :into => building.entities)
    @model.entities << building
    building.entities.grep(Sketchup::Group).each do |zone|
      zone.entities.grep(Sketchup::Face).each do |entity|
        rewrite(entity, "boundary_condition" => "Ground") if Z::Faces::FACE_STORE.read(entity)["face_type"] == "Wall"
      end
    end
    @model.active_path = [building]
    refs = [{ "zone_id" => "zon_CCCCCCCCCCCC", "zone_path" => [500, 300] },
            { "zone_id" => "zon_DDDDDDDDDDDD", "zone_path" => [500, 400] }]
    in_building = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 0.0 }, "zones" => refs)
    assert_equal({ "selected" => 0, "not_selected" => 8, "unresolved" => 0 }, in_building.fetch("value"))
    assert_empty @model.selection.to_a
  end

  # A Ground wall whose Face reference does not resolve (for example, a Face id duplicated by a rectangle drawn inside
  # a wall: context/SKETCHUP_HOST_BEHAVIOR.md, target.ambiguous) is counted in `unresolved`, apart from `not_selected`.
  def test_select_ground_counts_unresolved_ground_walls_apart_from_not_selected
    zone_a = box("A", 100, [0, 0, 4, 3])
    other = box("B", 200, [10, 0, 14, 3])
    split("grade" => { "height_m" => 1.0 })
    target = zone_a.entities.to_a.grep(Sketchup::Face).find do |entity|
      Z::Faces::FACE_STORE.read(entity)&.values_at("face_type", "boundary_condition") == %w[Wall Ground]
    end
    points = [[1, 0, 0.2], [2, 0, 0.2], [2, 0, 0.8], [1, 0, 0.8]].map { |point| metres(point) }
    duplicate = Sketchup::Face.new(199, {}, :points => points)
    Z::Faces::FACE_STORE.write(duplicate, Z::Faces::FACE_STORE.read(target))
    Z::STAMP_STORE.write(duplicate, Z::STAMP_STORE.read(target))
    zone_a.entities << duplicate

    outcome = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 1.0 })
    assert_equal({ "selected" => 0, "not_selected" => 7, "unresolved" => 2 }, outcome.fetch("value"))
    assert_empty @model.selection.to_a

    @model.active_path = [zone_a]
    inside_a = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 1.0 })
    assert_equal({ "selected" => 3, "not_selected" => 4, "unresolved" => 2 }, inside_a.fetch("value"))
    assert_equal 3, @model.selection.to_a.length
    assert(@model.selection.to_a.all? { |entity| zone_a.entities.to_a.include?(entity) })
    refute_includes @model.selection.to_a, target
    refute_includes @model.selection.to_a, duplicate
    read_a = query("ph_composer.zones.faces.selection")
    assert_equal "completed", read_a.fetch("status"), read_a.inspect
    assert_equal 3, read_a.dig("value", "faces").length

    @model.active_path = [other]
    split_context = view("ph_composer.zones.grade.select_ground", "grade" => { "height_m" => 1.0 })
    assert_equal({ "selected" => 4, "not_selected" => 3, "unresolved" => 2 }, split_context.fetch("value"))
    assert(@model.selection.to_a.all? { |entity| other.entities.to_a.include?(entity) })
    read_other = query("ph_composer.zones.faces.selection")
    assert_equal "completed", read_other.fetch("status"), read_other.inspect
    assert_equal 4, read_other.dig("value", "faces").length
  end

  # A Zone whose Ground walls are all unresolved still reports them in `unresolved`, not 0 total.
  def test_select_ground_reports_unresolved_when_no_ground_wall_resolves
    zone_c = box("C", 300, [20, 0, 24, 3])
    c_walls = zone_c.entities.to_a.grep(Sketchup::Face).select do |entity|
      Z::Faces::FACE_STORE.read(entity)&.fetch("face_type") == "Wall"
    end
    c_walls.each_with_index do |wall, idx|
      rewrite(wall, "boundary_condition" => "Ground") if idx < 2
      rewrite(wall, "id" => Z::Faces::FACE_STORE.read(c_walls.first).fetch("id")) if idx == 1
    end
    @model.active_path = nil
    c_ref = { "zone_id" => "zon_CCCCCCCCCCCC", "zone_path" => [300] }
    all_unresolved = view("ph_composer.zones.grade.select_ground",
                          "grade" => { "height_m" => 0.0 }, "zones" => [c_ref])
    assert_equal({ "selected" => 0, "not_selected" => 0, "unresolved" => 2 }, all_unresolved.fetch("value"))
    assert_empty @model.selection.to_a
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
