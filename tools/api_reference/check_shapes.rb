# frozen_string_literal: true

require "json"
require "tmpdir"
require "rbconfig"

# Compare public declarations in two separate stubbed Ruby processes. Always use this version
# of the extractor, including against a base that predates the check.
module ApiShapes
  GROUPS = %w[queries actions view_commands setup_commands file_exports participants library_kinds
              record_kinds reference_targets extensions].freeze
  PROSE = %w[description examples preconditions label].freeze
  SETS = %w[required enum type anyOf oneOf allOf refuses common_refusal_sets capabilities requires
            participants transitions].freeze

  module_function

  def normalize(value, key = nil)
    case value
    when Hash
      # A property named "description" is still a field on the wire.
      value.keys.sort.each_with_object({}) do |name, result|
        next if key != "properties" && PROSE.include?(name)

        result[name] = normalize(value.fetch(name), name)
      end
    when Array
      items = value.map { |item| normalize(item) }
      SETS.include?(key) ? items.sort_by { |item| JSON.generate(item) } : items
    else
      value
    end
  end

  def capture
    api = PhComposer::API
    found = api.discover
    summaries = GROUPS.to_h do |group|
      rows = found.fetch(group).to_h do |row|
        [row["name"] || row["id"] || row.fetch("namespace"), normalize(row)]
      end
      [group, rows]
    end
    names = summaries.values.flat_map(&:keys) + PhComposer::Export::TaskContract::TASKS.keys
    shapes = names.to_h do |name|
      described = api.describe(:name => name)
      raise "Missing public description for #{name}" unless described

      [name, normalize(described)]
    end
    shapes["discovery"] = summaries
    shapes["envelopes"] = normalize(found.fetch("schemas"))
    %w[capabilities contract_versions snapshot_sections].each { |key| shapes[key] = found.fetch(key).sort }
    shapes["features"] = normalize(found.fetch("features").sort_by { |feature| feature.fetch("id") })
    shapes["tasks"] = normalize(found.fetch("tasks"))
    shapes["common_refusals"] = found.fetch("common_refusals").transform_values(&:sort)
    { "version" => found.fetch("api"), "changes" => api::CHANGES, "shapes" => shapes }
  end

  def check(base, head)
    major, minor = head.fetch("version").values_at("major", "minor")
    history = head.fetch("changes")
    unless history.map { |row| row.fetch("minor") } == (1..minor).to_a
      raise "shell/api.rb: API::CHANGES must have one row per minor through #{minor}"
    end
    return if major > base.dig("version", "major")
    raise "shell/api.rb: API major went backwards" if major < base.dig("version", "major")

    previous = base.dig("version", "minor")
    raise "shell/api.rb: API minor went backwards" if minor < previous

    unless history.take(previous) == base.fetch("changes")
      raise "shell/api.rb: append to API::CHANGES without replacing published entries"
    end

    history.drop(previous).each do |row|
      raise "shell/api.rb: describe the change for minor #{row['minor']}" if row["change"].to_s.strip.empty?
    end
    return if minor > previous

    old = base.fetch("shapes")
    current = head.fetch("shapes")
    changed = (old.keys | current.keys).reject { |key| old[key] == current[key] }
    return if changed.empty?

    raise "shell/api.rb: bump API::MINOR and append to CHANGES for #{changed.first(10).join(', ')}"
  end

  def extract(root, output)
    ok = system(RbConfig.ruby, File.expand_path(__FILE__), "--extract", output, :chdir => root, :out => File::NULL)
    raise "Could not extract API declarations" unless ok

    JSON.parse(File.read(output))
  end

  def compare(base)
    Dir.mktmpdir do |dir|
      archive = File.join(dir, "base.tar")
      raise "Cannot read base" unless system("git", "archive", "-o", archive, base, "src", "tests")
      raise "Cannot extract base" unless system("tar", "-xf", archive, "-C", dir)

      check(extract(dir, File.join(dir, "before.json")), extract(Dir.pwd, File.join(dir, "after.json")))
    end
  end
end

if $PROGRAM_NAME == __FILE__
  if ARGV.first == "--extract"
    output = ARGV.fetch(1)
    ARGV.clear
    require File.expand_path("tests/test_helper")
    PhComposer.compose
    File.write(output, JSON.generate(ApiShapes.capture))
  else
    ApiShapes.compare(ARGV.fetch(0))
  end
end
