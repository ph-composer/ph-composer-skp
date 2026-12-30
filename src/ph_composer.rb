# frozen_string_literal: true

require "sketchup.rb"
require "extensions.rb"

# The loader SketchUp reads from the Plugins folder. It registers the extension and nothing else;
# `ph_composer/extension.rb`, the composition root, runs when SketchUp loads the extension. In a SketchUp older
# than PH-Composer supports, `ph_composer/older_sketchup.rb` runs in its place. The extension is registered there
# too, so that Extension Manager lists it and can uninstall it.
#
# This file runs in every SketchUp, so it keeps to Ruby 2.7 (`make older-sketchup-check`).
require_relative "ph_composer/core/host_versions"

module PhComposer
  EXTENSION_ID = "ph_composer" unless const_defined?(:EXTENSION_ID)
  EXTENSION_NAME = "PH-Composer" unless const_defined?(:EXTENSION_NAME)
  VERSION = "0.2.0a6" unless const_defined?(:VERSION)
  ROOT = File.join(__dir__, EXTENSION_ID).freeze unless const_defined?(:ROOT)

  unless const_defined?(:EXTENSION)
    older = HostVersions.older_than?(HostVersions::OLDEST)
    EXTENSION = SketchupExtension.new(EXTENSION_NAME, File.join(ROOT, older ? "older_sketchup" : "extension"))
    EXTENSION.version = VERSION
    EXTENSION.creator = "BLDGTYP, LLC and contributors"
    EXTENSION.copyright = "Copyright 2026 BLDGTYP, LLC and contributors. AGPL-3.0-or-later."
    EXTENSION.description = "Phius passive building model authoring for SketchUp. Alpha build, tested only on macOS " \
                            "with SketchUp #{HostVersions::SUPPORTED_YEARS}." \
                            "#{" Not loaded: it needs SketchUp #{HostVersions::OLDEST} or newer." if older}"
    Sketchup.register_extension(EXTENSION, true)
  end
end
