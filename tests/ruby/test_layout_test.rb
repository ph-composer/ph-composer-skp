# frozen_string_literal: true

require "open3"
require_relative "../test_helper"

# `make test` finds JavaScript tests only directly in tests/js, so one left elsewhere would never run. The
# runner refuses it. Each case runs a copy of the runner over its own small test tree.
class TestLayoutTest < Minitest::Test
  def test_the_runner_refuses_and_names_each_misplaced_test_file
    misplaced = %w[root_test.js root_test.rb ruby/wrong_test.js js/wrong_test.rb js/nested/deep_test.js]
    output, status = run_tree("ruby/good_test.rb", "js/good_test.js", *misplaced)

    refute status.success?
    assert_equal misplaced.sort.map { |file| "  tests/#{file}" }, output.lines(chomp: true).grep(/\A  /)
  end

  def test_the_runner_accepts_files_in_their_languages_folder
    output, status = run_tree("ruby/good_test.rb", "js/good_test.js", "python/test_good.py")

    assert status.success?, output
    assert_includes output, "1 runs, 1 assertions, 0 failures"
  end

  private

  def run_tree(*files)
    Dir.mktmpdir("phc-test-layout-") do |tree|
      files.each do |file|
        FileUtils.mkdir_p(File.dirname(File.join(tree, file)))
        File.write(File.join(tree, file), file == "ruby/good_test.rb" ? PASSING : "")
      end
      runner = File.join(tree, "parallel_tests.rb")
      FileUtils.cp(File.join(TESTS_ROOT, "parallel_tests.rb"), runner)
      Open3.capture2e(RbConfig.ruby, runner)
    end
  end

  PASSING = <<~RUBY
    require "minitest/autorun"
    Class.new(Minitest::Test) { define_method(:test_good) { assert true } }
  RUBY
  private_constant :PASSING
end
