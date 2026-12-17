# frozen_string_literal: true

require "test_helper"
require_relative "../underlay_fixture"

class UnderlayFixtureTest < PhComposerTestCase
  FIXTURE = PhComposerUnderlayFixture

  def test_the_fixture_builds_measures_and_agrees_with_the_plain_walk
    read = FIXTURE.build(40)
    assert_equal [4, 4, 40, true], read.values_at("zones", "spaces", "drawing_edges", "locked")

    timed = FIXTURE.measure(2)
    assert_equal([2, 2, 2], %w[committed_edit make_zone spaces_read].map { |name| timed.dig(name, "runs") })
    assert_equal 6, FIXTURE.readback.fetch("zones")
    UI.run_timers
    assert_equal [true] * 4, FIXTURE.test_cost(1).fetch("passed_by")
  end

  def test_every_planted_record_is_found
    FIXTURE.build(40)
    UI.run_timers
    zones = FIXTURE.compare.dig("reads", "zones")
    planted = 0
    %w[zone grouped_edge explode swapped_component].each_with_index do |way, index|
      FIXTURE.plant(way)
      result = FIXTURE.compare
      assert result.fetch("agree"), "#{way}: #{result}"
      planted += 1
      assert_equal planted, result.fetch("planted"), way
      FIXTURE.undo
      UI.run_timers
      undone = FIXTURE.compare
      assert_equal [true, planted - 1], undone.values_at("agree", "planted"), way
      FIXTURE.redo
      UI.run_timers
      result = FIXTURE.compare
      assert_equal [true, planted], result.values_at("agree", "planted"), way
      assert_equal [zones + index + 1, false], [result.dig("reads", "zones"), result.fetch("passed_by").first], way
      UI.run_timers
    end
    rows = FIXTURE.compare.dig("reads", "zone_rows")
    length = FIXTURE.drawings.first.entities.length
    assert_equal length, FIXTURE.plant("face_at_the_same_length").fetch("drawing_length")
    assert_equal [true, rows + 1], [FIXTURE.compare["agree"], FIXTURE.compare.dig("reads", "zone_rows")]
  end

  def test_a_plant_that_fails_leaves_no_operation_open
    FIXTURE.build(40)
    model = Sketchup.active_model
    assert_raises(NoMethodError) { FIXTURE.plant("nothing") }
    assert_nil model.instance_variable_get(:@current_operation)
    assert_equal :aborted, model.operations.last.last
  end
end
