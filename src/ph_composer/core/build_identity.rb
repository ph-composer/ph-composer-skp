# frozen_string_literal: true

require "digest"
require "json"

module PhComposer
  # Which package is running, in values a support report can name without a path. The RBZ build writes
  # `build.json` beside the extension (tools/rbz/build.py): a digest of every shipped file, the source
  # commit it came from and the Ruby files it shipped. A source checkout has no such file and reports
  # itself as a development build.
  module BuildIdentity
    DEVELOPMENT = "development"
    UNAVAILABLE = "unavailable"
    BUILD_PATTERN = /\A[0-9a-f]{12}\z/.freeze
    COMMIT_PATTERN = /\A[0-9a-f]{7,40}(?:-dirty)?\z/.freeze

    class << self
      # Tests read a record from elsewhere rather than writing into the extension folder.
      attr_writer :record_path
    end

    module_function

    # Twelve hex characters of the package digest, or "development".
    def build
      recorded.fetch("build")
    end

    # The source commit the package was built from, or nil when unrecorded.
    def commit
      recorded.fetch("commit")
    end

    def development?
      build == DEVELOPMENT
    end

    # Twelve hex characters of the pinned runtime manifest's digest, or "unavailable".
    def manifest
      @manifest ||= begin
        Digest::SHA256.file(File.join(ROOT, "vendor", "manifest.json")).hexdigest[0, 12]
      rescue StandardError
        UNAVAILABLE
      end
    end

    # The build and commit, as the panel and support report name them.
    def recorded
      record.fetch(:identity)
    end

    # The foundation's Ruby files under `root`, in load order: directory by directory, files alphabetically
    # within each. A package loads only the files its record lists. Any other file is left from an older
    # build installed over this one (context/SKETCHUP_HOST_BEHAVIOR.md, "Installing a build"); it is skipped
    # and remembered for Help & Diagnostics. A source checkout, or a record this build cannot trust, loads
    # every file, and the untrusted record reports its build as unavailable.
    def foundation_files(root, directories)
      found = directories.flat_map { |directory| Dir[File.join(root, directory, "**", "*.rb")].sort }
      listed = record.fetch(:ruby_files)
      unless listed
        @leftover_files = []
        return found
      end

      prefix = "#{root}/"
      loaded, skipped = found.partition { |path| listed.key?(path.delete_prefix(prefix)) }
      @leftover_files = skipped.map { |path| path.delete_prefix(prefix) }.freeze
      loaded
    end

    # The foundation files the last walk skipped, relative to the extension folder.
    def leftover_files
      @leftover_files || []
    end

    # A record is trusted only whole: a package digest and a list of Ruby files. A record missing either is
    # unavailable, and nothing is skipped on its word.
    def record
      @record ||= begin
        stored = JSON.parse(File.read(@record_path || File.join(ROOT, "build.json")))
        build = stored["build"].to_s
        commit = stored["commit"].to_s
        files = ruby_file_lookup(stored["ruby_files"])
        trusted = files && BUILD_PATTERN.match?(build)
        { :identity => { "build" => trusted ? build : UNAVAILABLE,
                         "commit" => COMMIT_PATTERN.match?(commit) ? commit : nil }.freeze,
          :ruby_files => trusted ? files : nil }.freeze
      rescue Errno::ENOENT
        { :identity => { "build" => DEVELOPMENT, "commit" => nil }.freeze, :ruby_files => nil }.freeze
      rescue StandardError
        { :identity => { "build" => UNAVAILABLE, "commit" => nil }.freeze, :ruby_files => nil }.freeze
      end
    end
    private_class_method :record

    # The recorded list as a lookup, or nil unless it is a list of Ruby file names that includes the
    # composition root, which every build ships; an empty or cut-short list would otherwise load nothing.
    def ruby_file_lookup(listed)
      return nil unless listed.is_a?(Array) && listed.include?("extension.rb") &&
                        listed.all? { |name| name.is_a?(String) && name.end_with?(".rb") }

      listed.to_h { |name| [name, true] }.freeze
    end
    private_class_method :ruby_file_lookup

    def reset_for_test
      @record = nil
      @manifest = nil
      @record_path = nil
      @leftover_files = nil
    end
  end

  on_reset("build_identity") { BuildIdentity.reset_for_test }
end
