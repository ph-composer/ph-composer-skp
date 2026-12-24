# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../tools/hostkit/opaque_elements_check"

# The host check for opaque elements runs whole against the stub, so its recipe cannot go stale unseen.
class OpaqueElementsCheckTest < PhComposerTestCase
  C = PhComposerOpaqueElementsCheck

  def test_the_check_places_a_door_and_sleeves_and_switches_the_door
    PhComposerMixedUseFixture.build!
    report = C.setup
    assert_equal({ C::ENTRY => %w[PhComposer_Window_Opaque PhComposer_Window_Glass],
                   C::SLEEVE => %w[PhComposer_Window_Opaque] }, report.fetch("panes"))
    assert_empty report.fetch("blocking")
    assert_empty report.fetch("unit_findings")
    areas = report.fetch("hosts").map do |row|
      row.values_at("glazed_area_m2", "opaque_element_area_m2", "net_opaque_area_m2").map { |value| value.round(6) }
    end
    assert_equal [[0, 1.5, 16.5], [1.05, 2.1, 14.85]], areas.sort
    assert_in_delta 1.2, report.dig("u_values", C::ENTRY, "u_opaque_w_m2k"), 1e-9

    window = C.door_as("window")
    assert_equal %w[PhComposer_Window_Glass], window.dig("panes", C::ENTRY).uniq
    assert_includes window.fetch("blocking"), "window_type.frame_width_unresolved", "the door has no products"
    assert_empty C.door_as("opaque_door").fetch("blocking")
  end
end
