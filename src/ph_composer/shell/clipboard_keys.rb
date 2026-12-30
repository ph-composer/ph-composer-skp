# frozen_string_literal: true

require "json"
require "open3"

module PhComposer
  # The host half of Command-V in a PH-Composer window. SketchUp 2027 does not pass the clipboard keys to a page
  # (context/SKETCHUP_HOST_BEHAVIOR.md), and a page may not read the clipboard itself, so html/clipboard_keys.js
  # asks here once no native event has answered the user's key.
  #
  # The text goes only to that module, which drops it unless the user's own paste key asked for it, and it is
  # read only within KEY_WITHIN seconds of a key press on this computer. It is never logged or stored.
  # macOS only: elsewhere the callback does not exist and the page does nothing.
  module ClipboardKeys
    CALLBACK = "ph_composer_clipboard"
    KEY_WITHIN = 2.0
    MAX_BYTES = 1_000_000

    class << self
      # A test supplies its own; nil restores the computer's.
      attr_writer :clipboard

      # Gives a window its paste key, and answers the window.
      def attach(dialog)
        if Sketchup.platform == :platform_osx
          dialog.add_action_callback(CALLBACK) { |_context, request| answer(dialog, request) }
        end
        dialog
      end

      private

      # A press that cannot be answered pastes nothing, as an empty clipboard does.
      def answer(dialog, request)
        return unless request.is_a?(Numeric) && clipboard.seconds_since_key <= KEY_WITHIN

        text = clipboard.text.dup.force_encoding(Encoding::UTF_8).scrub
        return if text.empty? || text.bytesize > MAX_BYTES

        dialog.execute_script("PhComposerUI.get(\"clipboard_keys\").receive(#{request.to_i}, #{JSON.generate(text)})")
      rescue StandardError, LoadError => error
        Diagnostics.exception("clipboard_read", error)
      end

      def clipboard
        @clipboard ||= MacClipboard.new
      end
    end

    class MacClipboard
      HARDWARE_KEYS = 1 # kCGEventSourceStateHIDSystemState
      KEY_DOWN = 10 # kCGEventKeyDown

      def seconds_since_key
        api.CGEventSourceSecondsSinceLastEventType(HARDWARE_KEYS, KEY_DOWN)
      end

      # The plain text on the clipboard; "" when it holds none. SketchUp's own environment names no encoding.
      def text
        output, status = Open3.capture2({ "LC_ALL" => "en_US.UTF-8" }, "/usr/bin/pbpaste", "-Prefer", "txt")
        status.success? ? output : ""
      end

      private

      def api
        @api ||= begin
          require "fiddle"
          require "fiddle/import"
          Module.new do
            extend Fiddle::Importer

            dlload "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
            extern "double CGEventSourceSecondsSinceLastEventType(int, unsigned int)"
          end
        end
      end
    end
  end

  on_reset("clipboard_keys") { ClipboardKeys.clipboard = nil }
end
