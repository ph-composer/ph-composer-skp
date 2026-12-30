# frozen_string_literal: true

require_relative "../test_helper"

# What differs between SketchUp versions, on the measured builds and on others (context/SKETCHUP_HOST_BEHAVIOR.md).
class HostVersionsTest < PhComposerTestCase
  HostVersions = PhComposer::HostVersions

  def test_each_build_answers_as_it_was_measured
    [
      # platform, build, commits measured, prompts cut
      [:platform_osx, "26.1.188", true, true],
      [:platform_osx, "27.0.300", true, false],
      [:platform_osx, "26.0.0", false, true],
      [:platform_osx, "27.1.0", false, false],
      [:platform_win, "26.1.188", false, true],
      [:platform_win, "27.0.300", false, false]
    ].each do |platform, build, *expected|
      Sketchup.platform_value = platform
      Sketchup.version_value = build

      assert_equal expected, [HostVersions.commits_measured?, HostVersions.cuts_prompts?], "#{platform} #{build}"
    end
  end

  # Whatever the list holds, so that adding a version to it changes no test.
  def test_a_version_in_the_list_is_supported_on_macos_and_no_other_is
    listed = HostVersions::SUPPORTED
    assert_equal listed.first, HostVersions::OLDEST

    ((listed.first - 1)..(listed.last + 1)).each do |year|
      Sketchup.version_value = "#{year - 2000}.1.188"
      { :platform_osx => listed.include?(year), :platform_win => false }.each do |platform, supported|
        Sketchup.platform_value = platform
        assert_equal supported, HostVersions.supported?, "#{platform} #{year}"
      end
    end
  end

  # The words are written out here, since every statement in the extension is made of them.
  def test_the_list_reads_as_words_from_one_version_to_several
    { [2026] => "2026", [2026, 2027] => "2026 and 2027", [2026, 2027, 2028] => "2026, 2027 and 2028" }
      .each do |years, words|
        Dir.mktmpdir do |folder|
          FileUtils.mkdir_p(File.join(folder, "core"))
          FileUtils.cp(File.join(SOURCE_ROOT, "ph_composer", "core", "host_versions.rb"), File.join(folder, "core"))
          File.write(File.join(folder, "supported_sketchup.json"), JSON.generate("sketchup" => years))
          load File.join(folder, "core", "host_versions.rb"), (read = Module.new)

          assert_equal [years, 2026, words], [:SUPPORTED, :OLDEST, :SUPPORTED_YEARS].map { |name|
            read::PhComposer::HostVersions.const_get(name)
          }
        end
      end
  end

  def test_a_sketchup_is_older_than_every_later_year_and_no_other
    Sketchup.version_value = "26.2.243"

    assert_equal [false, false, true], [2025, 2026, 2027].map { |year| HostVersions.older_than?(year) }
  end

  def test_a_prompt_is_padded_only_where_sketchup_would_cut_it
    prompts = %w[26.1.188 27.0.300].map do |build|
      Sketchup.version_value = build
      PhComposer::HostPrompt.measured("Supply", :quantity => "airflow", :system => "IP")
    end

    assert_equal ["Supply (cfm)#{' ' * 16}", "Supply (cfm)"], prompts
  end
end
