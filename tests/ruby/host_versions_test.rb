# frozen_string_literal: true

require_relative "../test_helper"

# What differs between SketchUp versions, on the measured builds and on others (context/SKETCHUP_HOST_BEHAVIOR.md).
class HostVersionsTest < PhComposerTestCase
  HostVersions = PhComposer::HostVersions

  def test_each_build_answers_as_it_was_measured
    [
      # platform, build, commits measured, prompts cut, called supported
      [:platform_osx, "26.1.188", true, true, true],
      [:platform_osx, "27.0.300", true, false, false],
      [:platform_osx, "26.0.0", false, true, true],
      [:platform_osx, "27.1.0", false, false, false],
      [:platform_win, "26.1.188", false, true, false],
      [:platform_win, "27.0.300", false, false, false]
    ].each do |platform, build, *expected|
      Sketchup.platform_value = platform
      Sketchup.version_value = build

      assert_equal expected, [HostVersions.commits_measured?, HostVersions.cuts_prompts?, HostVersions.supported?],
                   "#{platform} #{build}"
    end
  end

  def test_a_prompt_is_padded_only_where_sketchup_would_cut_it
    prompts = %w[26.1.188 27.0.300].map do |build|
      Sketchup.version_value = build
      PhComposer::HostPrompt.measured("Supply", :quantity => "airflow", :system => "IP")
    end

    assert_equal ["Supply (cfm)#{' ' * 16}", "Supply (cfm)"], prompts
  end
end
