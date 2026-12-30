# frozen_string_literal: true

require "json"
require "minitest/autorun"
require "open3"
require "rbconfig"

# What an older SketchUp does with PH-Composer: it starts the shipped loader in a new Ruby, as SketchUp does. SketchUp
# 2021 to 2023 embed Ruby 2.7.2, which cannot read the rest of the extension or this suite's stub of SketchUp. So this
# file loads neither, keeps to Ruby 2.7 itself, and also runs there (`make older-sketchup-check`).
class OlderSketchupTest < Minitest::Test
  SOURCE = File.expand_path("../../src", __dir__)
  RELEASE = "https://github.com/ph-composer/ph-composer-skp/releases/tag/v0.2.0a5"

  # One start of SketchUp: ARGV is the source folder, SketchUp's version, the button the user presses or "", and the
  # preferences stored so far. Only what the loader calls is here. The extension's file is loaded when it is the one
  # for an older SketchUp; the rest of PH-Composer needs a full SketchUp.
  START = <<~'RUBY'
    require "json"
    source, version, button, stored = ARGV
    DEFAULTS = JSON.parse(stored)
    REPORT = { "messages" => [], "opened" => [] }
    module Kernel
      alias stub_require require
      def require(name)
        %w[sketchup.rb extensions.rb].include?(name) ? true : stub_require(name)
      end
    end
    SketchupExtension = Struct.new(:name, :path) do
      attr_accessor :version, :creator, :copyright, :description
    end
    module UI
      class Notification
        def initialize(extension, message)
          raise ArgumentError unless extension.is_a?(SketchupExtension)
          @message = message
          @buttons = {}
        end

        def on_accept(title, &block)
          @buttons["accept"] = [title, block]
        end

        def on_dismiss(title, &block)
          @buttons["dismiss"] = [title, block]
        end

        def show
          REPORT["messages"] << @message
          REPORT["buttons"] = @buttons.transform_values(&:first)
          pressed = @buttons[BUTTON]
          pressed.last.call if pressed
        end
      end

      def self.openURL(address)
        REPORT["opened"] << address
      end
    end
    BUTTON = button
    Sketchup = Module.new
    Sketchup.define_singleton_method(:version) { version }
    Sketchup.define_singleton_method(:platform) { :platform_osx }
    Sketchup.define_singleton_method(:read_default) { |section, key| DEFAULTS["#{section}/#{key}"] }
    Sketchup.define_singleton_method(:write_default) { |section, key, value| DEFAULTS["#{section}/#{key}"] = value }
    Sketchup.define_singleton_method(:register_extension) do |extension, load_now|
      REPORT.update("name" => extension.name, "file" => File.basename(extension.path), "load" => load_now,
                    "description" => extension.description)
      require extension.path if REPORT["file"] == "older_sketchup"
    end
    load File.join(source, "ph_composer.rb")
    REPORT["loaded"] = $LOADED_FEATURES.select { |path| path.include?("/ph_composer/") }.map { |path| File.basename(path) }
    REPORT.update("defaults" => DEFAULTS, "ruby" => RUBY_VERSION, "version" => PhComposer::VERSION,
                  "oldest" => PhComposer::HostVersions::OLDEST)
    puts JSON.generate(REPORT)
  RUBY

  def test_below_the_oldest_version_it_loads_nothing_else_and_says_what_it_needs
    %w[21.1.332 23.1.340 24.0.594 25.0.660].each do |version|
      report = start(version)

      assert_equal %w[host_versions.rb older_sketchup.rb], report["loaded"], version
      assert_equal ["PH-Composer", true], report.values_at("name", "load"), "Extension Manager still lists it"
      assert_match(/ Not loaded: it needs SketchUp #{report['oldest']} or newer\.\z/, report["description"])
      assert_equal ["PH-Composer #{report['version']} needs SketchUp #{report['oldest']} or newer, so it did not " \
                    "load. The last release built for SketchUp 2023 to 2025 is 0.2.0a5. It was never tested in " \
                    "those versions."], report["messages"]
      assert_equal({ "accept" => "Open release 0.2.0a5", "dismiss" => "Do not show again" }, report["buttons"])
      assert_empty report["opened"], "nothing opens before a button is pressed"
    end
  end

  def test_the_message_comes_back_until_a_button_is_pressed
    ignored = start("23.1.340")
    assert_equal 1, start("23.1.340", :stored => ignored["defaults"])["messages"].length

    { "accept" => [RELEASE], "dismiss" => [] }.each do |button, opened|
      read = start("23.1.340", :button => button)
      assert_equal opened, read["opened"]
      again = start("23.1.340", :stored => read["defaults"])
      assert_empty again["messages"], button
      assert_match(/Not loaded/, again["description"], "Extension Manager still says why")
      other = read["defaults"].transform_values { "0.1.0" }
      assert_equal 1, start("23.1.340", :stored => other)["messages"].length, "another PH-Composer version says so"
    end
  end

  def test_from_the_oldest_version_on_it_loads_the_extension
    oldest = start("23.1.340")["oldest"] - 2000
    ["#{oldest}.0.0", "#{oldest}.1.188", "#{oldest + 3}.0.1"].each do |version|
      report = start(version)
      assert_equal ["extension", true, []], report.values_at("file", "load", "messages"), version
      refute_match(/Not loaded/, report["description"])
    end
    assert_equal "older_sketchup", start("#{oldest - 1}.9.999")["file"]
  end

  # The message and its link are for SketchUp 2023 to 2025.
  def test_the_message_is_revised_when_a_version_is_dropped
    assert_equal 2026, start("23.1.340")["oldest"],
                 "A SketchUp version was dropped. In older_sketchup.rb name the last release that supported it, then " \
                 "change this test (docs/DEVELOPMENT.md, \"Supported SketchUp versions\")."
  end

  private

  def start(version, button: "", stored: {})
    arguments = [SOURCE, version, button, JSON.generate(stored)]
    out, error, result = Open3.capture3(RbConfig.ruby, "-W0", "-e", START, *arguments)
    assert result.success?, error
    report = JSON.parse(out)
    assert_equal RUBY_VERSION, report["ruby"]
    report
  end
end
