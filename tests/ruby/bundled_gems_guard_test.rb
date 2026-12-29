# frozen_string_literal: true

require_relative "../test_helper"

# Ruby 3.4, which SketchUp 2027 embeds, moved these libraries out of the standard library into gems that ship
# beside it. A host that leaves one out would stop the extension from loading, so shipping code uses none.
class BundledGemsGuardTest < PhComposerTestCase
  BUNDLED = %w[abbrev base64 bigdecimal csv drb getoptlong matrix mutex_m net/ftp net/imap net/pop net/smtp nkf
               observer prime racc resolv-replace rinda syslog].freeze
  REQUIRE = /^\s*require\s*\(?\s*["']([^"']+)["']/.freeze

  def test_shipping_ruby_requires_no_library_that_ruby_3_4_ships_only_as_a_gem
    offenders = Dir[File.join(SOURCE_ROOT, "**", "*.rb")].sort.flat_map do |path|
      File.foreach(path).with_index(1).filter_map do |line, number|
        library = line[REQUIRE, 1]
        "#{path.delete_prefix("#{SOURCE_ROOT}/")}:#{number}: #{library}" if library && bundled?(library)
      end
    end

    assert_empty offenders, "Use core Ruby instead, such as unpack1(\"m0\") for base64:\n#{offenders.join("\n")}"
  end

  private

  def bundled?(library)
    BUNDLED.any? { |name| library == name || library.start_with?("#{name}/") }
  end
end
