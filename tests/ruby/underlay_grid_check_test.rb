# frozen_string_literal: true

require_relative "../test_helper"

# Each placed drawing against the project's grid lines and height lines: the longest run of drawn edges near each
# line, and how far it lies from it (context/CONTRACTS.md, "Underlays").
class UnderlayGridCheckTest < PhComposerTestCase
  Fit = PhComposer::Underlays::Fit
  GridCheck = PhComposer::Underlays::GridCheck

  GRID = { "lines" => [{ "label" => "A", "points_m" => [[0, -1], [0, 11]] }], "heights" => [] }.freeze

  def test_a_drawn_line_on_the_grid_line_agrees
    row = plan_check([[[0, 0], [0, 10]]]).first

    assert_equal ["grid", "A", "agrees"], row.values_at("kind", "label", "result")
    assert_in_delta 0.0, row.fetch("offset_m"), 1e-12
    assert_points [[0, 0, 3.2], [0, 10, 3.2]], row.fetch("run_m")
  end

  def test_grouping_does_not_round_the_offset_before_the_tolerance_check
    { 0.0016 => "agrees", 0.00161 => "off" }.each do |distance, expected|
      row = plan_check([[[distance, 0], [distance, 10]]]).first
      assert_equal expected, row.fetch("result")
      assert_in_delta distance, row.fetch("offset_m").abs, 1e-12
    end
  end

  def test_a_line_24_mm_off_is_reported_with_its_offset
    row = plan_check([[[0.024, 0], [0.024, 4]], [[0.024, 4], [0.024, 10]]]).first

    assert_equal "off", row.fetch("result")
    assert_in_delta 0.024, row.fetch("offset_m").abs, 1e-12
    assert_points [[0.024, 0, 3.2], [0.024, 10, 3.2]], row.fetch("run_m")
  end

  # The nearest line may be a wall; the run with the most drawn length is the grid line.
  def test_a_longer_line_wins_over_a_nearer_wall
    row = plan_check([[[0.05, 2], [0.05, 4]], [[0.2, 0], [0.2, 10]]]).first

    assert_in_delta 0.2, row.fetch("offset_m").abs, 1e-12
  end

  def test_nothing_near_or_nothing_parallel_finds_no_line
    edges = [[[1, 0], [1, 10]], [[0, 0], [10 * Math.sin(Math::PI / 180), 10]], [[-0.1, 5], [0.1, 5]]]
    row = plan_check(edges).first

    assert_equal ["none", nil, nil], row.values_at("result", "offset_m", "run_m")
  end

  def test_a_turned_plan_is_checked_where_it_is_placed
    fit = Fit.solve(:kind => "plan", :drawing_m => [[0, 0], [10, 0]], :model_m => [[0, 0, 0], [0, 10, 0]])
    # The drawing's X runs north once turned, so a drawn line along it lies on grid line A.
    row = GridCheck.check(:kind => "plan", :matrix => fit.matrix, :edges_m => [[[0, 0], [10, 0]]], :grid => GRID).first

    assert_equal "agrees", row.fetch("result")
  end

  def test_an_elevation_checks_crossing_grid_lines_as_upright_and_height_lines_as_level
    fit = Fit.solve(:kind => "upright", :drawing_m => [[0, 0], [10, 0]], :model_m => [[0, 0, 0], [10, 0, 0]])
    grid = { "lines" => [{ "label" => "1", "points_m" => [[3, -5], [3, 5]] },
                         { "label" => "2", "points_m" => [[7, -5], [7.5, 5]] },
                         { "label" => "Along", "points_m" => [[0, 1], [10, 1.5]] }],
             "heights" => [{ "label" => "Second floor", "height_m" => 3.0 }] }
    edges = [[[3, 0], [3, 8]], [[7.25, 0], [7.25, 8]], [[0, 3.03], [10, 3.03]]]
    rows = GridCheck.check(:kind => "upright", :matrix => fit.matrix, :edges_m => edges, :grid => grid)

    assert_equal [%w[grid 1 agrees], %w[grid 2 agrees], ["height", "Second floor", "off"]],
                 rows.map { |row| row.values_at("kind", "label", "result") }
    assert_in_delta 0.03, rows.last.fetch("offset_m").abs, 1e-9
    assert_points [[3, 0, 0], [3, 0, 8]], rows.first.fetch("run_m")
  end

  def test_a_plan_checks_no_height_line
    grid = GRID.merge("heights" => [{ "label" => "First floor", "height_m" => 0.0 }])
    fit = Fit.solve(:kind => "plan", :drawing_m => [[0, 0], [10, 0]], :model_m => [[0, 0, 0], [10, 0, 0]])
    rows = GridCheck.check(:kind => "plan", :matrix => fit.matrix, :edges_m => [], :grid => grid)

    assert_equal ["A"], rows.map { |row| row.fetch("label") }
  end

  def test_a_drawing_reads_as_its_worst_line_off_then_none_then_agrees
    row = ->(label, result, offset) { { "kind" => "grid", "label" => label, "result" => result, "offset_m" => offset } }
    agrees = row.call("A", "agrees", 0.001)
    none = row.call("B", "none", nil)
    small = row.call("C", "off", -0.01)
    large = row.call("D", "off", 0.03)

    assert_equal({ "result" => "off", "worst" => { "kind" => "grid", "label" => "D", "offset_m" => 0.03 } },
                 GridCheck.summary([agrees, none, small, large]))
    assert_equal "B", GridCheck.summary([agrees, none]).dig("worst", "label")
    assert_equal({ "result" => "agrees", "worst" => nil }, GridCheck.summary([agrees]))
    assert_equal({ "result" => "no_lines", "worst" => nil }, GridCheck.summary([]))
    refute GridCheck.lines?("plan", { "lines" => [], "heights" => [{ "label" => "F", "height_m" => 3 }] })
    assert GridCheck.lines?("upright", { "lines" => [], "heights" => [{ "label" => "F", "height_m" => 3 }] })
  end

  private

  def plan_check(edges)
    fit = Fit.solve(:kind => "plan", :drawing_m => [[0, 0], [10, 0]], :model_m => [[0, 0, 3.2], [10, 0, 3.2]])
    GridCheck.check(:kind => "plan", :matrix => fit.matrix, :edges_m => edges, :grid => GRID)
  end

  def assert_points(expected, actual)
    expected.flatten.zip(actual.flatten).each { |want, got| assert_in_delta want, got, 1e-9, actual.inspect }
  end
end
