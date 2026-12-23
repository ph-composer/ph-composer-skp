# frozen_string_literal: true

require "minitest/autorun"
require_relative "../../tools/examples/authoring/rhino_zone_handoff"

class RhinoZoneHandoffTest < Minitest::Test
  def test_preserves_face_order_winding_and_metric_coordinates
    payload = document
    payload["zones"][0]["faces"][0]["vertices"][0] = [0.0, 0.0, 0.0]
    zone = parse(payload).first

    assert_equal "shell", zone.source_id
    assert_equal "Test Zone", zone.name
    assert_equal %w[shell:0 shell:1 shell:2 shell:3], zone.faces.map(&:source_id)
    assert_equal [[0.0, 0.0, 0.0], [0.0, 3.0, 0.0], [2.0, 0.0, 0.0]], zone.faces.first.vertices_m
    assert_equal [0.0, 0.0, -6.0], zone.faces.first.area_vector
  end

  def test_refuses_missing_reversed_and_inward_faces
    missing = document
    missing["zones"][0]["faces"].pop
    assert_match(/two oppositely wound Faces/, assert_raises(ArgumentError) { parse(missing) }.message)

    reversed = document
    reversed["zones"][0]["faces"][0]["vertices"].reverse!
    assert_match(/two oppositely wound Faces/, assert_raises(ArgumentError) { parse(reversed) }.message)

    inward = document
    inward["zones"][0]["faces"].each { |face| face["vertices"].reverse! }
    assert_match(/positive outward volume/, assert_raises(ArgumentError) { parse(inward) }.message)
  end

  def test_refuses_disconnected_solids_under_one_zone_id
    payload = document
    detached = tetrahedron.each_with_index.map do |loop, index|
      { "source_id" => "detached:#{index}", "vertices" => loop.map { |x, y, z| [x + 10, y, z] } }
    end
    payload["zones"][0]["faces"].concat(detached)
    assert_match(/must be connected/, assert_raises(ArgumentError) { parse(payload) }.message)
  end

  def test_refuses_repeated_source_ids_and_bad_face_coordinates
    repeated = document
    repeated["zones"][0]["faces"][1]["source_id"] = "shell:0"
    assert_match(/Repeated Rhino source ID/, assert_raises(ArgumentError) { parse(repeated) }.message)

    degenerate = document
    degenerate["zones"][0]["faces"][0]["vertices"] = [[0, 0, 0], [1, 0, 0], [2, 0, 0]]
    assert_match(/no usable area/, assert_raises(ArgumentError) { parse(degenerate) }.message)

    extra = document
    extra["zones"][0]["faces"][0]["vertices"][1].push(0)
    assert_match(/finite XYZ points/, assert_raises(ArgumentError) { parse(extra) }.message)
  end

  def test_requires_a_known_version_and_explicit_metric_coordinates
    assert_raises(ArgumentError) { parse(document.merge("version" => 2)) }
    assert_raises(ArgumentError) { parse(document.merge("units" => "mm")) }
  end

  private

  def parse(payload)
    PhComposerRhinoZoneHandoff.parse(JSON.generate(payload))
  end

  def document
    faces = tetrahedron.each_with_index.map { |loop, index| { "source_id" => "shell:#{index}", "vertices" => loop } }
    { "version" => 1, "units" => "m", "zones" => [{ "source_id" => "shell", "name" => "Test Zone", "faces" => faces }] }
  end

  def tetrahedron
    origin = [0, 0, 0]
    x = [2, 0, 0]
    y = [0, 3, 0]
    z = [0, 0, 4]
    [[origin, y, x], [origin, x, z], [origin, z, y], [x, y, z]]
  end
end
