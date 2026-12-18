# frozen_string_literal: true

require_relative "test_helper"
require_relative "../tools/rbs_generate"

# Keeps the Steep pilot contract aligned across Steepfile, tools/rbs_generate.rb, pilot sources,
# and generated RBS files without requiring Bundler or the steep/rbs gems at test runtime.
class RbsSteepPilotTest < PhComposerTestCase
  ROOT = RbsGenerate::ROOT

  def test_steepfile_targets_match_generator_pilot_targets
    steepfile = File.read(File.join(ROOT, "Steepfile"), :encoding => "UTF-8")
    checked = steepfile.scan(/^\s*check\s+"([^"]+)"/).flatten
    assert_equal RbsGenerate::PILOT_TARGETS, checked
  end

  def test_every_pilot_ruby_file_opts_in_and_has_a_generated_rbs_file
    pilot_files = RbsGenerate.pilot_files(ROOT)
    assert_equal 27, pilot_files.length

    expected_rbs = pilot_files.map do |rel|
      File.join(RbsGenerate::GENERATED_DIR, "#{rel.delete_prefix('src/').delete_suffix('.rb')}.rbs")
    end

    pilot_files.zip(expected_rbs).each do |ruby_rel, rbs_path|
      content = File.read(File.join(ROOT, ruby_rel), :encoding => "UTF-8")
      assert_includes content, "# rbs_inline: enabled", "#{ruby_rel} must opt into rbs-inline"
      assert File.file?(rbs_path), "Missing generated RBS file for #{ruby_rel}: #{rbs_path}"
    end
  end

  def test_sig_and_steep_artifacts_stay_outside_shipped_src_tree
    assert_empty Dir.glob(File.join(ROOT, "src", "**", "*.rbs"))
    refute File.exist?(File.join(ROOT, "src", "Steepfile"))
  end
end
