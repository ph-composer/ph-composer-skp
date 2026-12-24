# frozen_string_literal: true

require_relative "../test_helper"

# The window comfort check's pure rules: the printed limits, the head height and what one lite's facts answer.
class WindowComfortRulesTest < PhComposerTestCase
  WC = PhComposer::WindowComfort
  CRITERIA = WC::Criteria
  HEAD = WC::HeadHeight
  CHECK = WC::Check
  FOOT_M = 0.3048
  # A 99% heating temperature of 10 °F.
  COLD_C = (10 - 32) / 1.8
  SIDES = PhComposer::Windows::Types::SIDES

  def ip(u_w_m2k)
    PhComposer::Units.to_display(u_w_m2k, :quantity => "u_value", :system => "IP")
  end

  def limits(feet, celsius = COLD_C)
    CRITERIA.comfort_limits(feet * FOOT_M, celsius)
  end

  # Head height in ft, then the U allowed at 10 °F in Btu/h·ft²·°F and in W/m²K.
  LIMITS = [[1, 0.3099, 1.760], [7, 0.2215, 1.258], [8, 0.2042, 1.159], [10, 0.1696, 0.963],
            [16, 0.1398, 0.794]].freeze

  def test_the_printed_limits_agree_in_both_unit_systems
    LIMITS.each do |feet, imperial, metric|
      found = limits(feet)
      assert_equal [imperial, metric], [ip(found.pass_w_m2k).round(4), found.pass_w_m2k.round(3)], "#{feet} ft"
      assert_equal found.pass_w_m2k, found.fail_w_m2k, "one limit at #{feet} ft"
    end
  end

  def test_between_10_and_16_ft_the_two_published_limits_bound_the_answer
    [10.001, 12, 15.999].each do |feet|
      assert_equal [limits(16).pass_w_m2k, limits(10).pass_w_m2k], limits(feet).to_h.values
    end
    assert_equal limits(16), limits(30)
  end

  def test_the_drop_is_capped_near_the_floor
    capped = 13.3 / (0.74 * 58)
    assert_in_delta capped, ip(limits(0.5).pass_w_m2k), 1e-9
    assert_equal limits(0.5), limits(1.88)
    assert_operator limits(1.89).pass_w_m2k, :<, limits(1.88).pass_w_m2k
  end

  def test_at_68_f_and_above_there_is_no_limit
    assert_nil limits(8, 20.0)
    assert_nil limits(8, 25.0)
    assert_operator limits(8, 19.99).pass_w_m2k, :>, 100
  end

  def test_the_temperature_factor_of_a_u_value
    assert_equal [0.8697, 0.7394], [1.0, 2.0].map { |u_w_m2k| CRITERIA.frsi(u_w_m2k).round(4) }
  end

  # Head height. A lite 1 m wide on the plane y = 0, from `sill` to `head`.
  def lite(sill, head, y: 0.0)
    [[1.0, y, sill], [2.0, y, sill], [2.0, y, head], [1.0, y, head]]
  end

  def floor(level, y: 0.0, x: 0.0, name: "Room", width: 4.0, holes: [])
    ring = [[x, y, level], [x + width, y, level], [x + width, y + 5, level], [x, y + 5, level]]
    HEAD.floor([ring, *holes.map { |hole| hole.map { |point| [*point, level] } }], :space_name => name)
  end

  def measure(outline, spaces: [], zones: [])
    HEAD.measure(outline, :space_floors => spaces, :zone_floors => zones)
  end

  def test_a_lite_is_measured_from_the_highest_space_floor_at_its_bottom
    found = measure(lite(0.9, 2.1), :spaces => [floor(0.0), floor(0.6, :name => "Raised")], :zones => [floor(-0.3)])
    assert_equal [1.5, "space_floor", "Raised", false], found.to_h.values
  end

  def test_corner_order_and_direction_do_not_change_the_height
    turned = lite(0.9, 2.1).rotate(2)
    [turned, turned.reverse].each do |outline|
      assert_equal 2.1, measure(outline, :spaces => [floor(0.0)]).height_m
      refute HEAD.sloped?(outline)
    end
  end

  def test_a_door_below_the_finished_floor_is_measured_from_that_floor
    assert_equal 2.0, measure(lite(-0.1, 2.0), :spaces => [floor(0.0)]).height_m
    # 0.3 m is still a low sill; past it the floor is the lowest one below the head.
    assert_equal [[2.0, false], [2.0, false]], [-0.3, -0.4].map { |sill|
      found = measure(lite(sill, 2.0), :spaces => [floor(0.0)])
      [found.height_m, found.crosses_floor]
    }
  end

  def test_a_lite_across_an_upper_floor_is_measured_from_the_lower_one_and_marked
    found = measure(lite(0.5, 5.0), :spaces => [floor(0.0), floor(3.0, :name => "Upper")])
    assert_equal [5.0, "space_floor", "Room", true], found.to_h.values
    upper = measure(lite(3.5, 5.0), :spaces => [floor(0.0), floor(3.0, :name => "Upper")])
    assert_equal [2.0, "space_floor", "Upper", false], upper.to_h.values
  end

  def test_a_floor_counts_up_to_1_m_away_in_plan_and_on_both_sides_of_a_hole
    assert_equal 2.0, measure(lite(0.5, 2.0), :spaces => [floor(0.0, :y => 1.0)]).height_m
    assert_nil measure(lite(0.5, 2.0), :spaces => [floor(0.0, :y => 1.001)]).height_m
    stair = [[0.0, -1.0], [4.0, -1.0], [4.0, 0.9], [0.0, 0.9]]
    around = ->(hole) { [floor(0.0, :y => -3.0, :holes => [hole]), floor(-2.0, :y => -3.0, :name => "Below")] }
    assert_equal "Room", measure(lite(0.5, 2.0), :spaces => around.call(stair)).space_name
    wide = [[-3.0, -2.5], [6.0, -2.5], [6.0, 1.5], [-3.0, 1.5]]
    assert_equal "Below", measure(lite(0.5, 2.0), :spaces => around.call(wide)).space_name
  end

  def test_the_zones_floor_answers_only_where_no_space_floor_does
    zones = [floor(-0.2, :name => nil)]
    assert_equal [2.2, "zone_floor"], measure(lite(0.5, 2.0), :zones => zones).to_h.values.first(2)
    above = measure(lite(0.5, 2.0), :spaces => [floor(3.0)], :zones => zones)
    assert_equal "zone_floor", above.source, "a Space floor over the lite is not under it"
    assert_equal [nil, nil, nil, false], measure(lite(0.5, 2.0)).to_h.values
    assert_nil measure(nil, :zones => zones).height_m
  end

  def test_a_floor_that_slopes_is_taken_at_its_mean_height
    ramp = HEAD.floor([[[0, 0, 0.0], [4, 0, 0.0], [4, 5, 0.4], [0, 5, 0.4]]])
    assert_in_delta 1.8, measure(lite(0.5, 2.0), :spaces => [ramp]).height_m, 1e-9
  end

  def test_a_lite_is_sloped_past_30_degrees_from_upright
    leaning = lambda do |degrees|
      run, rise = [Math.sin(degrees * Math::PI / 180), Math.cos(degrees * Math::PI / 180)]
      [[1, 0, 0], [2, 0, 0], [2, run, rise], [1, run, rise]]
    end
    assert_equal [false, false, true, true], [0, 30, 30.1, 90].map { |degrees| HEAD.sloped?(leaning.call(degrees)) }
  end

  # One lite's facts, passing both checks at 8 ft unless a test changes them.
  def facts(head_ft: 8, source: "space_floor", u_value: 1.0, other_size: false, uf_w_m2k: 1.0, frsi: nil, frames: nil,
            entered: {}, **changes)
    CHECK::Lite.new(:entered => entered, :placed => true, :sloped => false, :ug_w_m2k => 0.5,
                    :measured => HEAD::Measured.new(:height_m => head_ft && (head_ft * FOOT_M).round(6),
                                                    :source => source),
                    :u_value => CHECK::UValue.new(:value_w_m2k => u_value, :source => "calculated",
                                                  :other_size => other_size),
                    :frames => frames || SIDES.to_h { |side| [side, { "uf_w_m2k" => uf_w_m2k, "frsi" => frsi }] },
                    **changes)
  end

  def answer(result)
    [result.value, result.reason && result.reason.fetch("code").delete_prefix("window_comfort.")]
  end

  def comfort(heating_99_c: COLD_C, **changes)
    answer(CHECK.comfort(facts(**changes), heating_99_c))
  end

  def condensation(required: 0.7, **changes)
    answer(CHECK.condensation(facts(**changes), required))
  end

  def test_comfort_compares_unrounded_values_at_10_and_16_ft_exactly
    [8, 10, 16].each do |feet|
      limit = limits(feet).pass_w_m2k
      assert_equal [["pass", nil], %w[fail u_value_above_limit]],
                   [limit, limit + 1e-9].map { |u| comfort(:head_ft => feet, :u_value => u) }, "#{feet} ft"
    end
  end

  def test_between_the_heights_only_the_strict_limit_passes_and_only_the_loose_one_fails
    strict, loose = limits(12).to_h.values
    assert_equal [["pass", nil], %w[check between_heights], %w[check between_heights], %w[fail u_value_above_limit]],
                 [strict, strict + 1e-9, loose, loose + 1e-9].map { |u| comfort(:head_ft => 12, :u_value => u) }
  end

  def test_a_floor_at_or_over_a_short_lites_head_is_not_under_it
    [0.85, 0.89].each do |level|
      found = measure(lite(0.6, 0.85), :spaces => [floor(level)], :zones => [floor(0.0)])
      assert_equal [0.85, "zone_floor", false], [found.height_m, found.source, found.crosses_floor], level.to_s
      assert_nil measure(lite(0.6, 0.85), :spaces => [floor(level)]).height_m
    end
    assert_equal 0.15, measure(lite(0.6, 0.85), :spaces => [floor(0.7)]).height_m
  end

  def test_a_zone_floor_height_stands_for_a_pass_and_not_for_a_fail
    zone = { :source => "zone_floor" }
    assert_equal ["pass", nil], comfort(**zone)
    [8, 12, 16].each { |feet| assert_equal %w[check zone_floor], comfort(:head_ft => feet, :u_value => 3.0, **zone) }
  end

  def test_an_exemption_comes_before_a_missing_input_and_that_before_the_limits
    empty = { :head_ft => nil, :placed => false, :u_value => nil, :sloped => true }
    %w[not_regularly_occupied ada_door].each do |exemption|
      assert_equal ["exempt", exemption],
                   comfort(:heating_99_c => nil, :entered => { "comfort_exemption" => exemption }, **empty)
    end
    assert_equal %w[not_checked heating_temperature_missing], comfort(:heating_99_c => nil, **empty)
    assert_equal %w[not_checked geometry_unknown], comfort(**empty)
    assert_equal %w[not_checked no_floor], comfort(**empty, :placed => true)
    assert_equal %w[not_checked u_value_missing], comfort(**empty, :placed => true, :head_ft => 8)
    assert_equal %w[check sloped], comfort(:sloped => true)
  end

  def test_perimeter_heat_counts_over_6_ft_and_says_so_where_it_does_not
    heat = { :entered => { "comfort_exemption" => "perimeter_heat" }, :u_value => 3.0 }
    assert_equal %w[fail perimeter_heat_low], comfort(:head_ft => 6, **heat)
    assert_equal %w[exempt perimeter_heat], comfort(:head_ft => 6.01, **heat)
    assert_equal %w[pass perimeter_heat_low], comfort(:head_ft => 6, **heat, :u_value => 1.0)
    assert_equal %w[not_checked no_floor], comfort(:head_ft => nil, **heat)
    # A Zone's floor may be under the finished one, so the lite may be 6 ft high or less.
    assert_equal %w[check zone_floor], comfort(:head_ft => 6.5, :source => "zone_floor", **heat)
  end

  def test_no_limit_passes_every_lite_but_one_with_a_u_value_of_0_or_less
    assert_equal ["pass", nil], comfort(:heating_99_c => 20.0, :u_value => 9.0, :sloped => true)
    [0, -0.2].each do |u_value|
      [20.0, COLD_C].each do |celsius|
        assert_equal %w[check u_value_not_positive], comfort(:heating_99_c => celsius, :u_value => u_value)
      end
    end
  end

  def test_a_calculated_u_value_for_another_size_is_not_compared
    assert_equal %w[not_checked u_value_other_size], comfort(:other_size => true)
    door = { :entered => { "condensation_by" => "whole_door" } }
    assert_equal %w[not_checked u_value_other_size], condensation(:other_size => true, **door)
    assert_equal ["pass", nil], condensation(:other_size => true), "the glass and Frames are the Type's at any size"
  end

  def test_values_this_version_cannot_read_leave_both_results_open
    assert_equal [%w[not_checked values_unreadable]] * 2, [comfort(:entered => nil), condensation(:entered => nil)]
  end

  def test_a_frames_own_factor_wins_over_the_estimate_and_is_judged_exactly
    # Uf 2.0 estimates 0.7394.
    assert_equal %w[fail frsi_below_required], condensation(:required => 0.8, :uf_w_m2k => 2.0)
    assert_equal ["pass", nil], condensation(:required => 0.8, :uf_w_m2k => 2.0, :frsi => 0.8)
    assert_equal %w[fail frsi_below_required], condensation(:required => 0.8, :uf_w_m2k => 1.0, :frsi => 0.7999)
    lowest = CHECK.frame(facts(:frames => { "top" => { "uf_w_m2k" => 2.0, "frsi" => 0.9 },
                                            "left" => { "uf_w_m2k" => 1.0, "frsi" => nil } }))
    assert_equal [0.8697, true], [lowest.frsi.round(4), lowest.estimated]
  end

  def test_one_blank_frame_leaves_condensation_open_and_names_its_side
    frames = facts.frames.merge("left" => { "uf_w_m2k" => nil, "frsi" => nil })
    result = CHECK.condensation(facts(:frames => frames), 0.7)
    assert_equal %w[not_checked frame_value_missing], answer(result)
    assert_match(/Sides: left\.\z/, result.reason.fetch("message"))
    assert_nil CHECK.frame(facts(:frames => frames))
    assert_equal %w[not_checked glass_value_missing], condensation(:ug_w_m2k => nil)
  end

  def test_an_estimate_within_two_hundredths_is_not_judged_on_either_side
    estimate = CRITERIA.frsi(2.0)
    frame = { :uf_w_m2k => 2.0, :ug_w_m2k => 0.1 }
    { -0.0201 => ["pass", nil], -0.02 => %w[check frsi_too_close], 0.0 => %w[check frsi_too_close],
      0.02 => %w[check frsi_too_close], 0.0201 => %w[fail frsi_below_required] }.each do |offset, expected|
      assert_equal expected, condensation(:required => estimate + offset, **frame), offset.to_s
    end
    # One Frame that fails outright decides, though another is too close to call.
    frames = { "top" => { "uf_w_m2k" => 2.0, "frsi" => nil }, "left" => { "uf_w_m2k" => nil, "frsi" => 0.5 } }
    assert_equal %w[fail frsi_below_required], condensation(:required => estimate, :frames => frames)
    # An estimate too close to call is not hidden by a lower Frame whose own factor passes.
    frames["left"]["frsi"] = estimate - 0.005
    assert_equal %w[check frsi_too_close], condensation(:required => estimate - 0.005, :frames => frames)
  end

  def test_the_glass_alone_can_fail
    assert_equal %w[fail frsi_below_required], condensation(:ug_w_m2k => 5.0)
  end

  def test_a_whole_door_u_value_stands_for_the_glass_and_the_frame
    door = { :entered => { "condensation_by" => "whole_door" }, :ug_w_m2k => nil, :uf_w_m2k => nil }
    assert_equal ["pass", nil], condensation(:u_value => 1.0, **door)
    assert_equal %w[fail frsi_below_required], condensation(:u_value => 3.0, **door)
    assert_equal %w[not_checked u_value_missing], condensation(:u_value => nil, **door)
    assert_equal %w[check u_value_not_positive], condensation(:u_value => -0.1, **door)
    lite = facts(:u_value => 1.0, **door)
    assert_equal [CRITERIA.frsi(1.0)] * 2, [CHECK.glass(lite).frsi, CHECK.frame(lite).frsi]
  end

  def test_a_test_rating_is_not_judged_and_no_required_factor_leaves_the_rest_open
    test_rating = { :entered => { "condensation_by" => "test" }, :ug_w_m2k => nil }
    assert_equal %w[shown_by_test shown_by_test], condensation(:required => nil, **test_rating)
    assert_equal %w[not_checked required_frsi_missing], condensation(:required => nil)
    refute_nil CHECK.frame(facts)
  end

  def test_the_values_entered_for_a_window_are_closed_and_positive
    entry = { "comfort_exemption" => "ada_door", "condensation_by" => "test", "head_height_m" => 2.4,
              "rated_u_w_m2k" => 1.2 }
    payload = ->(lite) { { "window_type_id" => "wnt_Ab12Cd34Ef56", "lites" => { "wel_Ab12Cd34Ef56" => lite } } }
    problems = ->(change) { WC::UnitValues.problems(payload.call(entry.merge(change))) }
    assert_empty problems.call({})
    assert_empty WC::UnitValues.problems(payload.call({}))
    [{ "comfort_exemption" => "none" }, { "condensation_by" => nil }, { "head_height_m" => 0 },
     { "rated_u_w_m2k" => -1 }, { "note" => "x" }].each { |change| refute_empty problems.call(change), change.inspect }
    refute_empty WC::UnitValues.problems("lites" => {}), "the Type the values belong to is named"
  end
end
