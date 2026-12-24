# frozen_string_literal: true

require "tmpdir"
require "test_helper"
require_relative "../mixed_use_fixture"

class MixedUseFixtureTest < PhComposerTestCase
  def test_builds_synthetic_mixed_use_model_with_zero_blocking_findings
    summary = PhComposerMixedUseFixture.build!
    assert_equal 0, summary.fetch("blocking_count"), summary.inspect
    assert_equal({ "certification.program_not_in_wufi" => 2 }, summary.fetch("finding_codes"), summary.inspect)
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

  def test_refuses_populated_model_and_open_edit_path_without_erasing_geometry
    model = Sketchup.active_model
    group = model.entities.add_group
    err = assert_raises(RuntimeError) { PhComposerMixedUseFixture.build! }
    assert_match(/empty Model/, err.message)
    assert_equal [group], model.entities.to_a

    model.active_path = [group]
    err = assert_raises(RuntimeError) { PhComposerMixedUseFixture.build! }
    assert_match(/open edit path/, err.message)
    assert_equal [group], model.entities.to_a
  end

  def test_raises_when_export_preflight_is_refused
    refusal = PhComposer::Outcome.refused("session.busy", "busy", :revision => 0)
    PhComposer::API.stub(:export_preflight, refusal) do
      err = assert_raises(RuntimeError) { PhComposerMixedUseFixture.build! }
      assert_match(/export_preflight failed/, err.message)
    end
  end

  def test_helpers_connect_to_active_session_instead_of_caching_context
    summary = PhComposerMixedUseFixture.build!
    fresh_ctx = PhComposerMixedUseFixture.connect
    calls = 0
    fake_connect = lambda do
      calls += 1
      fresh_ctx
    end
    PhComposerMixedUseFixture.stub(:connect, fake_connect) do
      PhComposerMixedUseFixture.set_retail_certified!(false)
      PhComposerMixedUseFixture.export_status(:task_id => "missing")
    end
    assert_equal 2, calls
    cert = PhComposerMixedUseFixture.query!(
      fresh_ctx, "ph_composer.certification.segment.get", { "id" => summary.fetch("retail_segment_id") }
    )
    assert_equal false, cert.dig("values", "certified")
  end

  def test_export_status_reuses_starting_context_for_its_task
    PhComposerMixedUseFixture.build!
    Dir.mktmpdir do |dir|
      dest = File.join(dir, "mixed-use.hbjson")
      started = PhComposerMixedUseFixture.start_metr_export!(dest)
      assert_equal "completed", started.dig("res", "status"), started.inspect
      refute_nil started["task_id"]

      polled = PhComposerMixedUseFixture.export_status
      assert_equal "completed", polled["status"], polled.inspect
      by_id = PhComposerMixedUseFixture.export_status(:task_id => started["task_id"])
      assert_equal "completed", by_id["status"], by_id.inspect

      refused = PhComposerMixedUseFixture.start_metr_export!(File.join(dir, "bad.metr.json"))
      assert_equal "refused", refused.dig("res", "status"), refused.inspect
      assert_nil refused["task_id"]
      assert_equal "refused", PhComposerMixedUseFixture.export_status["status"]
    end
  end
end
