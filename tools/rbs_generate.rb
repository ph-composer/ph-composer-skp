# frozen_string_literal: true

require "fileutils"
require "optparse"
require "pathname"
require "rbconfig"
require "tmpdir"

# Generates and freshness-checks inline RBS signatures under `sig/generated/` for the Steep pilot scope.
module RbsGenerate
  ROOT = File.expand_path("..", __dir__)
  GENERATED_DIR = File.join(ROOT, "sig", "generated")
  # Must match `check` entries in `Steepfile` verbatim; verified by `tests/ruby/rbs_steep_pilot_test.rb`.
  PILOT_TARGETS = %w[
    src/ph_composer/core/records
    src/ph_composer/core/operations
    src/ph_composer/core/errors.rb
    src/ph_composer/core/occurrence_path.rb
    src/ph_composer/core/units.rb
    src/ph_composer/shell/registry.rb
    src/ph_composer/shell/outcome.rb
    src/ph_composer/export/task_contract.rb
  ].freeze

  module_function

  def pilot_files(root = ROOT)
    PILOT_TARGETS.flat_map do |target|
      full = File.join(root, target)
      if File.directory?(full)
        Dir.glob(File.join(full, "**", "*.rb")).sort.map { |path| relative_to(root, path) }
      elsif File.file?(full)
        [target]
      else
        raise "Missing Steep pilot target: #{target}"
      end
    end.uniq.sort
  end

  def relative_to(base, path)
    Pathname.new(path).relative_path_from(Pathname.new(base)).to_s
  end

  def rbs_inline_executable
    candidate = File.join(RbConfig::CONFIG["bindir"], "rbs-inline")
    return candidate if File.executable?(candidate)

    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).each do |dir|
      path = File.join(dir, "rbs-inline")
      return path if File.executable?(path)
    end
    "rbs-inline"
  end

  def snapshot(dir)
    return {} unless Dir.exist?(dir)

    Dir.glob(File.join(dir, "**", "*.rbs")).sort.each_with_object({}) do |path, map|
      next unless File.file?(path)

      map[relative_to(dir, path)] = File.read(path, :encoding => "UTF-8")
    end
  end

  def run_rbs_inline(out_dir)
    files = pilot_files
    Dir.chdir(ROOT) do
      # Do not invoke `rbs-inline --version` (exits 1 in 0.14.0). Always pass `--base=src`.
      success = system(
        rbs_inline_executable,
        "--opt-in",
        "--base=src",
        "--output=#{out_dir}",
        *files,
        :out => File::NULL,
        :err => $stderr
      )
      raise "rbs-inline failed with status #{$?&.exitstatus}" unless success
    end
  end

  def sync_directory(source_dir, target_dir)
    FileUtils.mkdir_p(target_dir)
    expected = snapshot(source_dir)
    existing = snapshot(target_dir)

    (existing.keys - expected.keys).each do |stale|
      FileUtils.rm_f(File.join(target_dir, stale))
    end
    expected.each do |rel, content|
      dest = File.join(target_dir, rel)
      FileUtils.mkdir_p(File.dirname(dest))
      File.write(dest, content, :encoding => "UTF-8") unless existing[rel] == content
    end
    prune_empty_dirs(target_dir)
    expected.size
  end

  def prune_empty_dirs(root_dir)
    Dir.glob(File.join(root_dir, "**", "*")).select { |p| File.directory?(p) }
       .sort_by { |p| -p.length }
       .each { |dir| Dir.rmdir(dir) if Dir.empty?(dir) }
  end

  def diff_snapshots(expected, actual)
    missing = expected.keys - actual.keys
    extra = actual.keys - expected.keys
    changed = (expected.keys & actual.keys).select { |key| expected[key] != actual[key] }
    { :missing => missing, :extra => extra, :changed => changed }
  end

  def main(argv)
    check_only = false
    OptionParser.new do |parser|
      parser.banner = "Usage: ruby tools/rbs_generate.rb [--check]"
      parser.on("--check", "Verify sig/generated/ matches rbs-inline output") { check_only = true }
    end.parse!(argv)

    Dir.mktmpdir("ph_composer_rbs") do |tmp_dir|
      run_rbs_inline(tmp_dir)
      if check_only
        diff = diff_snapshots(snapshot(tmp_dir), snapshot(GENERATED_DIR))
        unless diff.values.all?(&:empty?)
          warn "sig/generated/ is stale; run 'make rbs-generate' and commit sig/generated/"
          diff.each { |kind, paths| paths.each { |rel| warn "  #{kind}: sig/generated/#{rel}" } }
          return 1
        end
        puts "rbs-generate: sig/generated/ is up to date (#{snapshot(GENERATED_DIR).size} files)"
      else
        count = sync_directory(tmp_dir, GENERATED_DIR)
        puts "rbs-generate: wrote #{count} RBS file(s) under sig/generated/"
      end
    end
    0
  end
end

exit(RbsGenerate.main(ARGV)) if __FILE__ == $PROGRAM_NAME
