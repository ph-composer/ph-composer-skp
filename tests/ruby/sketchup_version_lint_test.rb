# frozen_string_literal: true

require "fileutils"
require "minitest/autorun"
require "tmpdir"
require_relative "../../tools/lint_sketchup_versions"

class SketchupVersionLintTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  OWNER = <<~RUBY
    module HostVersions
      BUILDS = [
        "26.1.188", # 2026 only
        "27.0.300"
      ].freeze

      def commits_measured?
        BUILDS.include?(Sketchup.version)
      end

      def cuts_prompts? # 2026 only
        Sketchup.version.start_with?("26.")
      end
    end
  RUBY

  def test_the_shipped_extension_passes_within_the_limits
    report = SketchupVersionLint.scan(ROOT)

    assert_empty report.findings.map(&:format_line)
    assert_operator report.places, :<=, SketchupVersionLint::MAX_PLACES
    assert_operator report.lines, :<=, SketchupVersionLint::MAX_LINES
  end

  def test_a_version_test_in_ruby_is_refused_outside_the_one_file
    [
      'return if Sketchup.version == "26.1.188"', "version = Sketchup.version.to_s", "case Sketchup.version.to_i",
      "newer = Sketchup.version_number > 2_700_000_000", 'Sketchup.public_send(:version).start_with?("27")',
      'Sketchup.send("version")', "log(Sketchup.version)", '{ "sketchup" => Sketchup.version.to_i }',
      '{ "sketchup" => Sketchup.version < "27" }', 'old = "SketchUp #{Sketchup.version.to_i}"',
      "RUBY_VERSION < \"3.4\"", "fix(panel, Sketchup.version.to_i)", "x = 1; Sketchup.version.to_i > 26",
      '[a, Sketchup.version >= "27"]', 'major, = Sketchup.version.split(".")', "foo(major: Sketchup.version)",
      '"#{Sketchup.version}" < "27"', '"v#{Sketchup.version}".start_with?("v26")', 'build == "27.0.300"',
      'host["sketchup"].start_with?("27")', 'host.fetch("sketchup").to_i >= 27', 'row[:sketchup] < "27"',
      'host[:sketchup].to_s.start_with?("27.")'
    ].each do |line|
      findings = scan("src/ph_composer/shell/window.rb" => "# comment\n#{line}\n").findings
      refute_empty findings, line
      assert_equal ["src/ph_composer/shell/window.rb", 2], [findings.first.file, findings.first.line]
      assert_includes findings.first.message, "core/host_versions.rb"
    end
  end

  def test_a_version_shown_as_it_is_and_a_platform_test_pass
    assert_empty scan("src/ph_composer/shell/report.rb" => <<~'RUBY').findings.map(&:format_line)
      # Measured on "26.1.188": Sketchup.version == "26.1.188" in a comment is no test.
      HOST = { "sketchup" => Sketchup.version.to_s, "ruby" => RUBY_VERSION }
      log("started", sketchup: Sketchup.version)
      text = "SketchUp #{Sketchup.version}, Ruby #{RUBY_VERSION}"
      row("SketchUp: #{details.dig('host', 'sketchup')} on #{details.dig('host', 'platform')}")
      mac = Sketchup.platform == :platform_osx
      newer = extension.version > VERSION
      inch = "25.4"
      schema = "20.1.1"
    RUBY
  end

  def test_a_version_test_in_the_panel_is_refused
    [
      "if (navigator.userAgent.indexOf('Chrome/149') > -1) fix();", 'if (host.sketchup === "2027") fix();',
      'if (about.sketchup.startsWith("27")) fix();', "var major = parseInt(host.sketchup, 10);",
      "if (/^27/.test(state.host.sketchup)) fix();", "var kept = host.sketchup;", 'var old = build === "26.1.188";',
      'if ("27" === host.sketchup) fix();', 'if (host?.sketchup?.startsWith("27")) fix();',
      'if (host["sketchup"] > "26") fix();', "const { sketchup } = host;", "var n = Math.floor(+host.sketchup);",
      "[host.sketchup].some(is27);", 'if (state["host"].sketchup.startsWith("27")) fix();',
      "if (host().sketchup > 26) fix();", 'var s = "a // b"; if (navigator.userAgent) fix();'
    ].each do |line|
      findings = scan("src/ph_composer/html/page.js" => "/* one\n two */ // three\n#{line}\n").findings
      assert_equal [["src/ph_composer/html/page.js", 3]], findings.map { |found| [found.file, found.line] }.uniq, line
      assert_includes findings.first.message, "core/host_versions.rb"
    end
  end

  def test_the_panel_shows_a_version_and_reaches_ruby
    assert_empty scan("src/ph_composer/html/page.js" => <<~'JS').findings.map(&:format_line)
      // SketchUp "26.1.188" and userAgent in a comment
      if (!window.sketchup || !window.sketchup.ph_composer_message) return;
      global.sketchup.ph_composer_message("hello");
      row("SketchUp " + host.sketchup + " on " + host.platform);
      row(`SketchUp ${host.sketchup}`);
      show([about.sketchup, about.platform]);
      var size = "25.4";
    JS
  end

  def test_places_and_marked_lines_are_counted_in_ruby_and_the_panel
    report = scan(
      "src/ph_composer/shell/prompt.rb" => "PAD = 1 # 2026 only\nPAD if HostVersions.cuts_prompts? # 2026 only\n",
      "src/ph_composer/html/page.js" => "wait(5); // 2026 only\n"
    )

    assert_empty report.findings
    assert_equal [2, 7], [report.places, report.lines], "a build, three lines of a method, two in Ruby, one in the page"
  end

  def test_code_for_2026_that_is_not_marked_is_refused
    call = scan("src/ph_composer/shell/prompt.rb" => "x += PADDING if HostVersions.cuts_prompts?\n").findings
    build = scan({}, OWNER.sub('"26.1.188", # 2026 only', '"26.1.188",')).findings

    assert_equal ["src/ph_composer/shell/prompt.rb", SketchupVersionLint::OWNER], (call + build).map(&:file)
    (call + build).each { |finding| assert_includes finding.message, "# 2026 only" }
  end

  def test_a_mark_that_would_count_too_little_is_refused
    [
      "if HostVersions.cuts_prompts? # 2026 only\n  a\nend\n", "rows.each do |row| # 2026 only\n  a\nend\n",
      "value = if old # 2026 only\n  a\nend\n", "rows.each { |row| use(row) # 2026 only\n  a\n}\n",
      "a # for 2026 only\n", "a # 2026-only\n"
    ].each do |text|
      findings = scan("src/ph_composer/shell/prompt.rb" => text).findings
      assert_equal [1], findings.map(&:line), text
      assert_match(/counted|counts one line/, findings.first.message)
    end
    ["function old() { // 2026 only\n}\n", "function old() { prep(); // 2026 only\n  a();\n}\n"].each do |text|
      assert_equal [1], scan("src/ph_composer/html/page.js" => text).findings.map(&:line), text
    end
  end

  def test_the_owning_file_never_hands_the_version_on
    accessor = "  def major\n    Sketchup.version.to_i\n  end\n"
    bare = "  def old?\n    Sketchup.version.to_i == 26\n  end\n"

    [[accessor, "`?`"], [bare, "2026 only"]].each do |method, words|
      findings = scan({}, OWNER.sub("module HostVersions\n", "module HostVersions\n#{method}")).findings
      assert_equal 1, findings.length
      assert_includes findings.first.message, words
    end
  end

  def test_a_version_read_outside_a_method_is_refused_since_it_is_not_counted
    findings = scan({}, OWNER.sub("BUILDS = [", "OLD = Sketchup.version.to_i\n  BUILDS = [")).findings

    assert_equal [2], findings.map(&:line)
    assert_includes findings.first.message, "counted as a place"
  end

  def test_the_limits_are_five_places_and_fifty_lines
    methods = (1..4).map { |index| "  def rule_#{index}?\n    Sketchup.version\n  end\n" }.join
    places = scan({}, OWNER.sub("module HostVersions\n", "module HostVersions\n#{methods}"))
    lines = scan("src/ph_composer/shell/old.rb" => "old # 2026 only\n" * 47)

    assert_equal [6, 51], [places.places, lines.lines]
    [places, lines].each do |report|
      assert_equal 1, report.findings.length
      assert_includes report.findings.first.message, "over the limit"
    end
  end

  private

  def scan(files, owner = OWNER)
    Dir.mktmpdir("phc-version-lint-") do |root|
      files.merge(SketchupVersionLint::OWNER => owner).each do |rel, text|
        path = File.join(root, rel)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, text)
      end
      SketchupVersionLint.scan(root)
    end
  end
end
