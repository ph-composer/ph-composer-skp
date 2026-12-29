# frozen_string_literal: true

require_relative "../test_helper"

# Ruby 3.4, which SketchUp 2027 embeds, moved these libraries out of the standard library into gems that ship
# beside it. A host that leaves one out would stop the extension from loading, so shipping code uses none.
class BundledGemsGuardTest < PhComposerTestCase
  BUNDLED = %w[abbrev base64 bigdecimal csv drb getoptlong kconv matrix mutex_m net/ftp net/imap net/pop net/smtp
               nkf observer prime racc resolv-replace rinda syslog].freeze
  REQUIRE = /^\s*(?:Kernel\.)?require[\s(]+["']([^"']+)["']/.freeze

  def test_shipping_ruby_requires_no_library_that_ruby_3_4_ships_only_as_a_gem
    offenders = Dir[File.join(SOURCE_ROOT, "**", "*.rb")].sort.flat_map do |path|
      bundled_requires(File.read(path)).map { |library| "#{path.delete_prefix("#{SOURCE_ROOT}/")}: #{library}" }
    end

    assert_empty offenders, "Use core Ruby instead, such as unpack1(\"m0\") for base64:\n#{offenders.join("\n")}"
  end

  def test_the_check_reads_each_way_to_write_a_require
    ['require "base64"', "require 'base64'", '  require("base64")', 'Kernel.require "base64"', 'require "base64.rb"',
     "require(\n  \"base64\"\n)", 'require "csv/table"', 'require "kconv"'].each do |source|
      assert_equal 1, bundled_requires(source).length, source
    end
    ['# require "base64"', 'require "json"', 'require "base64_helpers"', 'require_relative "base64"'].each do |source|
      assert_empty bundled_requires(source), source
    end
  end

  private

  def bundled_requires(source)
    source.scan(REQUIRE).flatten.select do |library|
      BUNDLED.any? { |name| library.delete_suffix(".rb") == name || library.start_with?("#{name}/") }
    end
  end
end
