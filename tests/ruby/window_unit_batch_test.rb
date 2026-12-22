# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/window_record_fixtures"
require_relative "../support/assembly_assignment_fixtures"

# `units.place` and `units.move` take lists that are written together or not at all. Two Zones, each with one
# wall 10 m wide and 6 m high; every Window is 1 m by 1 m.
class WindowUnitBatchTest < PhComposerTestCase
  include WindowRecordFixtures
  include AssemblyAssignmentFixtures

  U = PhComposer::Windows::Units
  PREFIX = "ph_composer.windows"
  M = 1 / 0.0254

  def setup
    super
    assignment_setup
    PhComposer::Registry.install([W]) unless PhComposer::Registry.installed?(W::FEATURE_ID)
    @groups = [0, 1].map { |position| wall_zone(1000 + (position * 100), position * 20) }
    assignment_classify(assignment_faces, "face_type" => { "mode" => "set", "value" => "Wall" },
                                          "boundary_condition" => { "mode" => "set", "value" => "Outdoors" })
    references = assignment_faces.map { |row| row.fetch("reference") }
    @hosts = @groups.map { |group| references.find { |item| item["zone_path"].last == group.persistent_id } }
    @type_id = type("One metre")
  end

  def wall_zone(id, y_m)
    points = [[0, 0], [10, 0], [10, 6], [0, 6]].map { |x, z| Geom::Point3d.new(x * M, y_m * M, z * M) }
    @model.entities << Sketchup::Group.new(
      id, Sketchup::Entities.new([Sketchup::Face.new(id + 1, {}, :points => points)])
    )
    made = assignment_invoke("ph_composer.zones.make", "parent_path" => [], "entity_ids" => [id])
    assert_equal "completed", made.fetch("status"), made.inspect
    path = made.fetch("affected").find { |row| row["kind"] == "zone" }.dig("reference", "zone_path")
    PhComposer::OccurrencePath.entity_at(@model, path)
  end

  def type(name)
    assignment_invoke("#{PREFIX}.types.create", "values" => { "name" => name, "rows_m" => [1.0],
                                                              "columns_m" => [1.0] }).dig("value", "id")
  end

  def row(x_m, y_m = 1.0, host: 0, type_id: @type_id, anchor: "sill_center", **extra)
    { "host" => @hosts.fetch(host), "type_id" => type_id, "anchor" => anchor,
      "offsets" => { "x_m" => x_m, "y_m" => y_m } }.merge(extra.transform_keys(&:to_s))
  end

  def place(*rows)
    assignment_invoke("#{PREFIX}.units.place", "placements" => rows)
  end

  def placed(*rows)
    result = place(*rows)
    assert_equal "completed", result.fetch("status"), result.inspect
    result.dig("value", "unit_ids").map { |id| U::Occurrences.all(@model).find { |item| item.record["id"] == id } }
  end

  def move(*rows)
    assignment_invoke("#{PREFIX}.units.move", "moves" => rows.map do |item, offsets|
      { "unit" => item.reference, "offsets" => offsets }
    end)
  end

  # Where the Window stands now: its anchor's offsets on its own Face.
  def offsets(item, anchor = "sill_center")
    live = U::Occurrences.all(@model).find { |other| other.path == item.path }
    point = U::WorldGeometry.anchor(U::DefinitionPlan.build(stored_type(live)), anchor, live.transform.to_a)
    geometry = PhComposer::FaceCapture.call(live.entity.glued_to, live.parent_transform)
    W::Placement::Offsets.from_point(geometry, point).values_at("x_m", "y_m").map { |value| value.round(6) }
  end

  def stored_type(item)
    W::Types::KIND.store.read(@model, item.record.fetch("window_type_id"))
  end

  def state
    U::MutationScope.new.capture(@model)
  end

  def refused(result)
    assert_equal %w[refused none], result.values_at("status", "effect"), result.inspect
    result.fetch("detail").fetch("refused")
  end

  def codes(result)
    refused(result).map { |item| item.values_at("index", "code") }
  end

  # ---------------------------------------------------------------- place

  def test_a_list_on_two_hosts_and_two_types_is_one_undo_step_in_the_order_given
    before = state
    steps = @model.operation_starts.length
    other = type("Second")
    steps += 1
    items = placed(row(1), row(3, :host => 1, :type_id => other), row(3, :user_data => { "mark" => "W3" }))
    assert_equal steps + 1, @model.operation_starts.length
    assert_equal [[1.0, 1.0], [3.0, 1.0], [3.0, 1.0]], items.map { |item| offsets(item) }
    assert_equal [0, 1, 0].map { |host| @hosts.fetch(host).fetch("zone_path") }, items.map { |item| item.path[0...-1] }
    assert_equal({ "mark" => "W3" }, items.last.record.fetch("user_data"))
    assert_same items[0].entity.definition, items[2].entity.definition
    refute_same items[0].entity.definition, items[1].entity.definition
    @model.undo
    assert_empty U::Occurrences.all(@model)
    @model.undo
    assert_equal before, state
  end

  def test_one_refusal_places_none_and_every_refused_row_is_named
    placed(row(8))
    before = state
    unknown = row(4).merge("type_id" => "wnt_ZZZZZZZZZZZZ")
    result = place(row(1), row(9.8), row(8.4), unknown, row(5))
    assert_equal [[1, "window.overhang"], [2, "window.overlap"], [3, "target.not_found"]], codes(result)
    assert_equal "window.overhang", result.fetch("code"), "the first refused row's"
    assert_includes result.fetch("message"), "3 of 5 Windows were refused"
    assert_equal 1, result.fetch("message").scan("Nothing was written.").length
    refute(refused(result).any? { |item| item.fetch("message").include?("Nothing was written") })
    assert_equal before, state
  end

  def test_rows_that_overlap_each_other_are_both_refused_and_name_each_other
    result = place(row(1), row(5), row(1.5))
    assert_equal [[0, "window.overlap", 2], [2, "window.overlap", 0]],
                 refused(result).map { |item| item.values_at("index", "code", "overlaps") }
    placed(row(1), row(2))
  end

  def test_a_type_whose_definition_was_edited_refuses_each_of_its_rows
    first = placed(row(1)).first
    other = type("Untouched")
    first.entity.definition.behavior.no_scale_mask = 4
    result = place(row(3), row(5, :type_id => other), row(7))
    assert_equal [[0, "window.definition_changed"], [2, "window.definition_changed"]], codes(result)
  end

  def test_a_row_refused_for_its_fit_still_names_the_row_it_overlaps
    assert_equal [[0, "window.overhang", nil], [1, "window.overlap", 0]],
                 refused(place(row(0.2), row(0.8))).map { |item| item.values_at("index", "code", "overlaps") }
  end

  def test_one_row_alone_refuses_with_its_own_message
    result = place(row(0.2))
    assert_equal "The Window outline leaves its host Face or crosses a hole. Nothing was written.",
                 result.fetch("message")
  end

  def test_a_locked_zone_refuses_its_own_rows_only
    @groups.last.locked = true
    assert_equal [[1, "target.locked"]], codes(place(row(1), row(1, :host => 1)))
  end

  def test_the_longest_list_fits_one_reply_whether_it_is_placed_or_refused
    limit = U::Batch::LIMIT
    small = assignment_invoke("#{PREFIX}.types.create", "values" => { "name" => "Small", "rows_m" => [0.1],
                                                                      "columns_m" => [0.1] }).dig("value", "id")
    rows = limit.times.map { |index| row(0.5 + ((index % 25) * 0.3), 0.5 + (index / 25), :type_id => small) }
    result = place(*rows)
    assert_equal limit, result.dig("value", "unit_ids").length, result.inspect
    # As if every path were a Building Version, a Zone and a Window with the seven-digit ids of a large Model.
    longer = limit * ((3 * 8) - result.dig("affected", 0, "reference", "entity_path").join(",").length)
    assert_operator JSON.generate(result).bytesize + longer, :<, PhComposer::Pages::REPLY_BYTES
    assert_equal limit, refused(place(*rows)).length
    assert_equal "params.invalid", place(*rows, row(9)).fetch("code")
  end

  def test_a_full_list_of_the_longest_refusals_fits_one_reply
    batch = U::Batch.new(Array.new(U::Batch::LIMIT))
    # Longer than the longest message a row refuses with, the Zones resolver's 130 characters on a shared Group.
    batch.plan { raise PhComposer::CodedError.new("target.shared_definition", "x" * 160) }
    error = assert_raises(PhComposer::CodedError) { batch.planned! }
    answer = PhComposer::Outcome.refused(error.code, error.message, :revision => 1, :mutation => true,
                                                                    :detail => error.detail)
    assert_equal U::Batch::LIMIT, answer.dig("detail", "refused").length
    assert_operator JSON.generate(answer).bytesize, :<, PhComposer::Pages::REPLY_BYTES
  end

  # ---------------------------------------------------------------- move

  def test_a_new_sill_keeps_the_window_itself_and_undoes_in_one_step
    item = placed(row(2, :user_data => { "mark" => "W1" })).first
    item.entity.name = "W-101"
    entity, definition, record = item.entity, item.entity.definition, item.record
    before = state
    result = move([item, { "y_m" => 1.25 }])
    assert_equal "completed", result.fetch("status"), result.inspect
    assert_equal [record.fetch("id")], result.dig("value", "unit_ids")
    assert_equal ["moved"], result.fetch("affected").map { |change| change.fetch("change") }
    assert_equal [2.0, 1.25], offsets(item)
    assert_equal [record, "W-101", definition, item.entity.glued_to],
                 [U.read(entity), entity.name, entity.definition, @groups.first.entities.grep(Sketchup::Face).first]
    assert_empty assignment_query("#{PREFIX}.units.list").fetch("units").first.fetch("findings")
    @model.undo
    assert_equal before, state
  end

  def test_windows_moved_together_are_checked_where_they_end_up
    first, second, third = placed(row(1), row(2), row(8))
    result = move([first, { "x_m" => 2.0 }], [second, { "x_m" => 1.0 }])
    assert_equal "completed", result.fetch("status"), result.inspect
    assert_equal [[2.0, 1.0], [1.0, 1.0]], [first, second].map { |item| offsets(item) }
    before = state
    result = move([first, { "x_m" => 8.5 }], [second, { "x_m" => 9.9 }])
    assert_equal [[0, "window.overlap"], [1, "window.overhang"]], codes(result)
    result = move([first, { "x_m" => 5.0 }], [second, { "x_m" => 5.2 }], [third, { "x_m" => 8.0 }])
    assert_equal [[0, 1], [1, 0]], refused(result).map { |item| item.values_at("index", "overlaps") }
    assert_equal before, state
  end

  def test_a_window_already_there_writes_nothing
    item = placed(row(2)).first
    steps = @model.operation_starts.length
    result = move([item, { "x_m" => 2.0, "y_m" => 1.0 }])
    assert_equal %w[completed none], result.values_at("status", "effect")
    assert_equal steps, @model.operation_starts.length
  end

  def test_an_offset_is_measured_at_the_windows_own_anchor
    item = placed(row(2, 3, :anchor => "head_left")).first
    assert_equal({ "x_m" => 2.0, "y_m" => 3.0 },
                 assignment_query("#{PREFIX}.units.list").fetch("units").first.fetch("offsets"))
    assert_equal "completed", move([item, { "y_m" => 2.5 }]).fetch("status")
    assert_equal [2.0, 2.5], offsets(item, "head_left")
    listed = assignment_query("#{PREFIX}.units.list").fetch("units").first
    assert_equal({ "x_m" => 2.0, "y_m" => 2.5 }, listed.fetch("offsets"))
    assert_equal({ "x_m" => 2.0, "y_m" => 2.5 },
                 assignment_query("#{PREFIX}.units.all").fetch("units").first.fetch("offsets"))
    detail = assignment_query("#{PREFIX}.units.detail", "unit" => listed.fetch("reference"), "path" => ["offsets"])
    assert_equal({ "x_m" => 2.0, "y_m" => 2.5 }, JSON.parse(detail.dig("fragment", "text")))
  end

  def test_a_row_without_an_offset_or_naming_a_window_twice_is_refused
    first, second = placed(row(1), row(3))
    assert_equal [[0, "params.invalid"]], codes(move([first, {}], [second, { "y_m" => 2.0 }]))
    assert_equal [[0, "params.invalid"], [1, "params.invalid"]],
                 codes(move([first, { "y_m" => 2.0 }], [first, { "y_m" => 3.0 }], [second, { "y_m" => 2.0 }]))
  end

  def test_a_window_that_cannot_move_is_named_with_its_reason
    mirrored, locked, scaled, loose = placed(row(1), row(3), row(5), row(7))
    turn = mirrored.entity.transformation.to_a
    turn[0], turn[1], turn[2] = turn[0, 3].map(&:-@)
    mirrored.entity.transformation = Geom::Transformation.new(turn)
    locked.entity.locked = true
    size = scaled.entity.transformation.to_a
    size[0] *= 2
    scaled.entity.transformation = Geom::Transformation.new(size)
    loose.entity.glued_to = nil
    result = move(*[mirrored, locked, scaled, loose].map { |item| [item, { "y_m" => 2.0 }] })
    assert_equal [[0, "window.mirrored"], [1, "target.locked"], [2, "window.scaled"], [3, "window.unhosted"]],
                 codes(result)
  end

  def test_a_sheared_edited_or_lifted_window_is_named_and_its_siblings_stay
    sheared, edited, lifted, fine = placed(row(1), row(3, :type_id => type("Edited")), row(5), row(7))
    skew = sheared.entity.transformation.to_a
    leaning = skew[4, 3].zip(skew[0, 3]).map { |up, right| up + (0.5 * right) }
    skew[4], skew[5], skew[6] = leaning.map { |value| value / Math.sqrt(leaning.sum { |part| part * part }) }
    sheared.entity.transformation = Geom::Transformation.new(skew)
    edited.entity.definition.entities.grep(Sketchup::Face).first.reverse!
    lifted.entity.transformation = Geom::Transformation.translation([0, 0.5 * M, 0]) * lifted.entity.transformation
    before = state
    result = move(*[sheared, edited, lifted, fine].map { |item| [item, { "y_m" => 2.0 }] })
    assert_equal [[0, "window.sheared"], [1, "window.definition_changed"], [2, "window.off_host"]], codes(result)
    assert_equal before, state
  end

  # SketchUp leaves the glue on the original Face when a Face is cut (context/SKETCHUP_HOST_BEHAVIOR.md).
  def test_a_window_left_outside_its_face_by_a_cut_is_refused_and_one_still_on_it_moves
    inside, outside = placed(row(1), row(8))
    cut = [[0, 0], [5, 0], [5, 6], [0, 6]].map { |x, z| Geom::Point3d.new(x * M, 0, z * M) }
    recut(inside.entity.glued_to, cut)
    result = move([inside, { "y_m" => 2.0 }], [outside, { "y_m" => 2.0 }])
    assert_equal [[1, "window.overhang"]], codes(result)
    assert_includes result.fetch("message"), "re-host it first"
    assert_equal "completed", move([inside, { "y_m" => 2.0 }]).fetch("status")
    assert_equal [1.0, 2.0], offsets(inside)
  end

  def test_a_window_wholly_inside_a_hole_of_its_face_is_refused
    item = placed(row(2)).first
    face = item.entity.glued_to
    hole = [[1, 0.5], [1, 2.5], [3, 2.5], [3, 0.5]].map { |x, z| Geom::Point3d.new(x * M, 0, z * M) }
    outer = face.loops.first.vertices.map(&:position)
    face.instance_variable_set(:@loops, Sketchup::Face.new(9001, {}, :points => outer, :holes => [hole])
                                                       .instance_variable_get(:@loops))
    assert_equal [[0, "window.overhang"]], codes(move([item, { "x_m" => 6.0 }]))
  end

  def recut(face, points)
    fresh = Sketchup::Face.new(face.persistent_id, {}, :points => points)
    face.instance_variable_set(:@loops, fresh.instance_variable_get(:@loops))
  end

  def test_a_copy_pending_repair_moves_under_its_new_identity
    item = placed(row(2)).first
    copy = @groups.first.entities.add_instance(item.entity.definition,
                                               Geom::Transformation.translation([3 * M, 0, 0]) *
                                               item.entity.transformation)
    copy.glued_to = item.entity.glued_to
    U.write(copy, item.record)
    pasted = U::Occurrences.all(@model).find { |other| other.entity.equal?(copy) }
    result = move([pasted, { "y_m" => 2.0 }])
    assert_equal "completed", result.fetch("status"), result.inspect
    assert_equal [U.read(copy).fetch("id")], result.dig("value", "unit_ids")
    refute_equal item.record.fetch("id"), U.read(copy).fetch("id")
    assert_equal [[2.0, 1.0], [5.0, 2.0]], [item, pasted].map { |other| offsets(other) }
  end

  def test_a_failure_part_way_through_a_move_puts_every_window_back
    first, second = placed(row(1), row(3))
    before = state
    second.entity.define_singleton_method(:glued_to=) { |_face| raise "Synthetic glue failure" }
    result = move([first, { "y_m" => 2.0 }], [second, { "y_m" => 2.0 }])
    assert_equal %w[failed rolled_back], result.values_at("status", "effect")
    assert_equal before, state
  end
end
