# frozen_string_literal: true

module PhComposer
  # Every difference between SketchUp versions, and the only file that may test which version runs. A caller asks
  # about the behaviour and never about the version. `make lint-versions` refuses a version test anywhere else.
  # It counts each method here as one place, and each line marked `2026 only`, in any shipped file, as code to
  # delete with SketchUp 2026. A mark on a `def` line covers the whole method.
  module HostVersions
    # The macOS builds on which the order of commits is measured. Add a build only after measuring it.
    COMMITS_MEASURED = [
      "26.1.188", # 2026 only
      "27.0.300"
    ].freeze
    # The SketchUp that Help & Diagnostics and the support report call supported, on macOS.
    SUPPORTED_MAJOR = 26 # 2026 only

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
      Sketchup.platform == :platform_osx && Sketchup.version.to_i == SUPPORTED_MAJOR
    end
  end
end
