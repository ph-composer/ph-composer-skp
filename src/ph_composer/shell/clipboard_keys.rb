# frozen_string_literal: true

require "json"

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

      # Every request is answered, so the page never waits for a paste that will not come.
      def answer(dialog, request)
        return unless request.is_a?(Integer) || (request.is_a?(Float) && request.finite?)

        dialog.execute_script("PhComposerUI.get(\"clipboard_keys\").receive(#{request.to_i}, #{JSON.generate(text)})")
      end

      # The text to paste; nil when there is none, it is too long, no key was just pressed or it cannot be read.
      def text
        return if clipboard.seconds_since_key > KEY_WITHIN

        clipboard.text(MAX_BYTES)&.dup&.force_encoding(Encoding::UTF_8)&.scrub
      rescue StandardError, LoadError => error
        Diagnostics.exception("clipboard_read", error)
        nil
      end

      def clipboard
        @clipboard ||= MacClipboard.new
      end
    end

    # The computer's clipboard and keys, reached through Fiddle as CredentialStore reaches the keychain. `pbpaste`
    # cannot do this: it answers RTF source when there is no plain text.
    class MacClipboard
      APPKIT = "/System/Library/Frameworks/AppKit.framework/AppKit"
      CORE_GRAPHICS = "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"
      OBJECTIVE_C = "/usr/lib/libobjc.A.dylib"
      # Keys from the keyboard and from other programs, such as Screen Sharing. The hardware state misses the second.
      SESSION_KEYS = 0 # kCGEventSourceStateCombinedSessionState
      KEY_DOWN = 10 # kCGEventKeyDown
      PLAIN_TEXT = "public.utf8-plain-text"
      UTF8 = 4 # NSUTF8StringEncoding

      # `pasteboard` names another than the user's own clipboard, for a test.
      def initialize(pasteboard = nil)
        require "fiddle"
        Fiddle.dlopen(APPKIT)
        @pasteboard = pasteboard
      end

      def seconds_since_key
        function(CORE_GRAPHICS, "CGEventSourceSecondsSinceLastEventType", [Fiddle::TYPE_INT, Fiddle::TYPE_INT],
                 Fiddle::TYPE_DOUBLE).call(SESSION_KEYS, KEY_DOWN)
      end

      # The plain text on the clipboard; nil when it holds none, or more than `limit` bytes, which are not copied.
      def text(limit)
        string = send_message(board, "stringForType:", nsstring(PLAIN_TEXT))
        return if string.null?

        bytes = function(OBJECTIVE_C, "objc_msgSend", [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP, Fiddle::TYPE_LONG],
                         Fiddle::TYPE_LONG).call(string, selector("lengthOfBytesUsingEncoding:"), UTF8)
        send_message(string, "UTF8String")[0, bytes] if bytes.positive? && bytes <= limit
      end

      private

      def board
        return send_message(named("NSPasteboard"), "generalPasteboard") unless @pasteboard

        send_message(named("NSPasteboard"), "pasteboardWithName:", nsstring(@pasteboard))
      end

      def nsstring(text)
        send_message(named("NSString"), "stringWithUTF8String:", text)
      end

      def named(name)
        function(OBJECTIVE_C, "objc_getClass", [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP).call(name)
      end

      def selector(name)
        function(OBJECTIVE_C, "sel_registerName", [Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOIDP).call(name)
      end

      # An Objective-C message whose arguments and answer are all pointers.
      def send_message(receiver, name, *arguments)
        function(OBJECTIVE_C, "objc_msgSend", [Fiddle::TYPE_VOIDP] * (arguments.length + 2), Fiddle::TYPE_VOIDP)
          .call(receiver, selector(name), *arguments)
      end

      def function(library, name, arguments, answer)
        Fiddle::Function.new(Fiddle.dlopen(library)[name], arguments, answer)
      end
    end
  end

  on_reset("clipboard_keys") { ClipboardKeys.clipboard = nil }
end
