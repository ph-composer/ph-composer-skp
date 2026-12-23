# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../tools/api_reference/check_shapes"

class ApiShapesTest < PhComposerTestCase
  def setup
    super
    @base = { "version" => { "major" => 1, "minor" => 1 }, "changes" => [{ "minor" => 1 }],
              "shapes" => { "read" => { "properties" => {} } } }
    @head = PhComposer::DeepCopy.call(@base)
  end

  def test_public_history_is_consecutive
    PhComposer.compose
    current = ApiShapes.capture
    assert_nil ApiShapes.check(current, current)
  end

  def test_discovery_only_fields_are_public
    PhComposer.compose
    before = ApiShapes.capture
    discovery = PhComposer::API.discover
    discovery.fetch("queries").first["additional_key"] = true
    after = PhComposer::API.stub(:discover, discovery) { ApiShapes.capture }
    assert_raises(RuntimeError) { ApiShapes.check(before, after) }
    assert_equal ApiShapes.normalize("participants" => %w[b a]), ApiShapes.normalize("participants" => %w[a b])
  end

  def test_an_additive_field_needs_a_minor_and_history
    @head["shapes"]["read"]["properties"]["description"] = { "type" => "string" }
    assert_raises(RuntimeError) { ApiShapes.check(@base, @head) }
    @head["version"]["minor"] = 2
    assert_raises(RuntimeError) { ApiShapes.check(@base, @head) }
    @head["changes"] << { "minor" => 2 }
    assert_raises(RuntimeError) { ApiShapes.check(@base, @head) }
    @head["changes"].last["change"] = "A new field on read"
    assert_nil ApiShapes.check(@base, @head)
    @head["changes"].first["change"] = "Replaced"
    assert_raises(RuntimeError) { ApiShapes.check(@base, @head) }
  end

  def test_prose_and_sets_ignore_order_but_field_names_and_units_matter
    raw = { "description" => "Words", "required" => %w[z a], "properties" => { "label" => { "x-unit" => "m" } } }
    shape = ApiShapes.normalize(raw)
    assert_equal shape, ApiShapes.normalize(raw.merge("description" => "Reworded", "required" => %w[a z]))
    raw["properties"]["label"]["x-unit"] = "mm"
    refute_equal shape, ApiShapes.normalize(raw)
  end
end
