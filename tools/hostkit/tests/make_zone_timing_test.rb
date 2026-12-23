# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../make_zone_timing"

class MakeZoneTimingTest < PhComposerTestCase
  TIMING = PhComposerMakeZoneTiming

  def seeded(zones)
    Dir.mktmpdir do |folder|
      TIMING.seed(File.join(folder, "seed.skp"), zones)
      yield File.join(folder, "drawn.skp")
    end
  end

  def test_a_marked_seed_is_passed_by_and_a_locked_one_is_not
    seeded(2) { |path| assert_equal [2, 1, 40, 1], drawn(TIMING.draw(path, 40)) }
  end

  def test_an_unmarked_seed_is_only_locked
    seeded(2) { |path| assert_equal [2, 2, 40, 0], drawn(TIMING.draw(path, 20, :count => 2, :marked => false)) }
  end

  def test_the_first_make_zone_in_an_empty_seed_creates_the_version_and_every_call_adds_a_zone
    seeded(0) do |path|
      TIMING.draw(path, 20)
      result = TIMING.measure(:calls => 3, :edits => 1, :settle => true)
      assert_equal [0, 3], [result.dig("ready", "zones"), result.dig("after", "zones")]
      assert_equal [3, 1], [result.fetch("makes").length, result.fetch("edits").length]
      assert_equal %w[allocated gc_ms major minor ms], result.fetch("makes").first.keys.sort
    end
  end

  def test_an_uninstrumented_run_reads_only_the_clock
    seeded(1) { |_path| assert_equal [%w[ms]], TIMING.measure(:calls => 1, :instrument => false)["makes"].map(&:keys) }
  end

  def test_a_marked_drawing_leaves_the_extracted_document_as_it_was
    seeded(1) do |path|
      plain = TIMING.measure(:calls => 1, :exports => 2).fetch("documents")
      assert_equal 1, plain.length
      TIMING.draw(path, 20)
      before, after = Array.new(2) { TIMING.extraction(Sketchup.active_model, false).fetch(:text) }
      assert_equal before, after
      refute_includes after, "Underlay drawing"
    end
  end

  def test_a_seed_never_erases_a_model_someone_may_be_working_in
    Sketchup.active_model.entities.add_group
    error = assert_raises(RuntimeError) { TIMING.seed("unused.skp", 1) }
    assert_match(/empty unsaved Model/, error.message)
    assert_equal 1, Sketchup.active_model.entities.length
  end

  def test_an_unknown_hold_is_refused_before_anything_is_timed
    assert_raises(ArgumentError) { TIMING.hold_objects("paper:3") }
    assert_equal 5, TIMING.hold_objects("objects:5").length
  end

  private

  def drawn(state)
    state.values_at("zones", "drawings", "drawing_members", "marked")
  end
end
