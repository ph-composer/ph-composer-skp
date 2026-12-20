# frozen_string_literal: true

require "test_helper"
require_relative "../mixed_use_fixture"

class MixedUseFixtureTest < PhComposerTestCase
  def test_builds_synthetic_mixed_use_model_with_zero_blocking_findings
    summary = PhComposerMixedUseFixture.build!
    assert_equal 0, summary.fetch("blocking_count"), summary.inspect
    assert_equal 0, summary.fetch("findings_count"), summary.inspect
    ctx = PhComposerMixedUseFixture.connect
    options = PhComposerMixedUseFixture.query!(ctx, "ph_composer.zones.options.all", {})
    names = options.fetch("building_segments").map { |row| row.dig("values", "name") }.sort
    assert_equal %w[Apartments Retail], names

    PhComposerMixedUseFixture.set_retail_certified!(false, :context => ctx)
    cert = PhComposerMixedUseFixture.query!(
      ctx, "ph_composer.certification.segment.get", { "id" => summary.fetch("retail_segment_id") }
    )
    assert_equal false, cert.dig("values", "certified")
  end
end
