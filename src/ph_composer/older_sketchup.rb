# frozen_string_literal: true

module PhComposer
  # What SketchUp loads in place of `extension.rb` when it is older than PH-Composer supports: one message, and
  # nothing else. With `ph_composer.rb` and `core/host_versions.rb` this file runs on Ruby 2.7, which SketchUp 2021
  # to 2023 embed (`make older-sketchup-check`), so it uses no newer syntax and requires nothing.
  module OlderSketchup
    # The last release built for the versions below. A published release and its address never change.
    LAST_RELEASE = "0.2.0a5"
    LAST_RELEASE_URL = "https://github.com/ph-composer/ph-composer-skp/releases/tag/v#{LAST_RELEASE}"
    MESSAGE = "PH-Composer #{VERSION} needs SketchUp #{HostVersions::OLDEST} or newer, so it did not load. The last " \
              "release built for SketchUp 2023 to 2025 is #{LAST_RELEASE}. It was never tested in those versions."
    READ = "older_sketchup_message_read"

    class << self
      # SketchUp's own notification box, which stops nothing. Either button means the user has read it, and it is
      # then not shown again for this version of PH-Composer. Left alone, it goes after about 11 seconds and shows
      # again at the next start (context/SKETCHUP_HOST_BEHAVIOR.md, "Saving, dialogs and the panel").
      def tell
        return if Sketchup.read_default(EXTENSION_ID, READ) == VERSION

        # Kept in a variable of the module, so that Ruby does not free it before a button is pressed.
        @notification = UI::Notification.new(EXTENSION, MESSAGE)
        @notification.on_accept("Open release #{LAST_RELEASE}") do
          read
          UI.openURL(LAST_RELEASE_URL)
        end
        @notification.on_dismiss("Do not show again") { read }
        @notification.show
      end

      private

      def read
        Sketchup.write_default(EXTENSION_ID, READ, VERSION)
      end
    end
  end

  OlderSketchup.tell
end
