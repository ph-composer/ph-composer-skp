# frozen_string_literal: true

require_relative "../test_helper"

# Feature, export, and line-group code walks entities through Scope rather than reading Model#entities directly.
class ModelEntitiesGuardTest < PhComposerTestCase
  SOURCE_ROOT = File.expand_path("../../src/ph_composer", __dir__)
  ALLOWLIST = %w[
    src/ph_composer/colour_by/view_state.rb
    src/ph_composer/core/building_versions.rb
    src/ph_composer/core/occurrence_path.rb
    src/ph_composer/core/operations/entity_scope.rb
    src/ph_composer/core/scope.rb
    src/ph_composer/session/container_watch.rb
    src/ph_composer/session/edit_context.rb
    src/ph_composer/shell/context_commands.rb
  ].freeze
  PATTERN = /(?:^|[^\w])model\.entities\b/.freeze

  def test_allowlisted_files_exist
    repo_root = File.expand_path("../..", __dir__)
    ALLOWLIST.each do |relative|
      assert File.file?(File.join(repo_root, relative)), "Missing allowlisted file #{relative}"
    end
  end

  def test_no_unallowlisted_direct_model_entities_reads
    repo_root = File.expand_path("../..", __dir__)
    offenders = []

    Dir.glob(File.join(SOURCE_ROOT, "**", "*.rb")).sort.each do |path|
      relative = path.delete_prefix("#{repo_root}/")
      next if ALLOWLIST.include?(relative)

      File.foreach(path).with_index(1) do |line, number|
        next if line.lstrip.start_with?("#")

        offenders << "#{relative}:#{number}: #{line.strip}" if PATTERN.match?(line)
      end
    end

    message = "Direct model.entities reads must go through Scope or OccurrencePath:\n#{offenders.join("\n")}"
    assert_empty offenders, message
  end
end
