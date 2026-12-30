# frozen_string_literal: true

require "json"

module PhComposer
  # Every difference between SketchUp versions, and the only file that may test which version runs. A caller asks
  # about the behaviour and never about the version. `make lint-versions` refuses a version test anywhere else.
  # It counts each method here as one place, and each line marked `2026 only`, in any shipped file, as code to
  # delete with SketchUp 2026. A mark on a `def` line covers the whole method.
  #
  # The loader reads this file in every SketchUp, so it also runs on Ruby 2.7 (`make older-sketchup-check`).
  module HostVersions
    # The macOS builds on which the order of commits is measured. Add a build only after measuring it.
    COMMITS_MEASURED = [
      "26.1.188", # 2026 only
      "27.0.300"
    ].freeze
    # The one list of supported and tested SketchUp versions, by year and oldest first. The documents, the release
    # notes and ph-composer.com read the same file (docs/DEVELOPMENT.md, "Supported SketchUp versions").
    SUPPORTED = JSON.parse(File.read(File.join(__dir__, "..", "supported_sketchup.json"))).fetch("sketchup").freeze
    OLDEST = SUPPORTED.first
    # "2026", "2026 and 2027", "2026, 2027 and 2028".
    SUPPORTED_YEARS = [SUPPORTED[0..-2].join(", "), SUPPORTED.last.to_s].reject(&:empty?).join(" and ").freeze

    module_function

    # The Line tool stays in its drawing state after each segment's commit, and a commit that only opens or closes
    # a Group arrives with the new path already set. On any other build each commit counts as a change of the
    # Model, which is slower and never wrong. Measured on 26.1.188 and 27.0.300, 2026-12-29.
    def commits_measured?
      Sketchup.platform == :platform_osx && COMMITS_MEASURED.include?(Sketchup.version)
    end

    # `UI.inputbox` hides the last word of a prompt that is not padded. Measured on 26.1.188, 2026-11-09. 27.0.300
    # shows the whole prompt, and a padded one sits left of the others, 2026-12-29.
    def cuts_prompts? # 2026 only
      Sketchup.version.start_with?("26.")
    end

    # Changes what Help & Diagnostics and the support report say, and nothing else.
    def supported?
      Sketchup.platform == :platform_osx && SUPPORTED.include?(Sketchup.version.to_i + 2000)
    end

    # Whether this SketchUp came out before the one of that year. Below `OLDEST` PH-Composer does not load, and
    # Check for updates offers no build that needs a later SketchUp than this.
    def older_than?(year)
      Sketchup.version.to_i + 2000 < year
    end
  end
end
