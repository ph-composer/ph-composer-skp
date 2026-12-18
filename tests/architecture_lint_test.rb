# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "test_helper"
require_relative "../tools/lint_architecture"

class ArchitectureLintTest < PhComposerTestCase
  ROOT = File.expand_path("..", __dir__)

  def test_repository_source_has_no_architecture_violations
    assert_empty ArchitectureLint.scan(ROOT)
  end

  def test_line_groups_operations_does_not_reference_building_versions_directly
    path = File.join(ROOT, "src/ph_composer/line_groups/group_operations.rb")
    refute_match(/\bBuildingVersions\b/, File.read(path, :encoding => "UTF-8"))
  end

  def test_foundation_isolation_rejects_feature_constant_and_allows_core_bv_substrate
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/core/safe.rb", <<~RUBY)
        # frozen_string_literal: true
        module PhComposer
          def self.check(entity)
            BuildingVersions.version_entity?(entity)
          end
        end
      RUBY
      write(root, "src/ph_composer/line_groups/bad.rb", <<~RUBY)
        # frozen_string_literal: true
        module PhComposer
          Zones::Operations.run
          BuildingVersions.install(nil)
          BuildingVersions::Codes.to_s
        end
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal 3, findings.length
      assert_equal %w[foundation-isolation foundation-isolation foundation-isolation], findings.map(&:check)
      assert_includes findings[0].message, "Zones::Operations"
      assert_includes findings[0].message, "context/EXTENSIBILITY.md"
      assert_includes findings[1].message, "BuildingVersions.install"
      assert_includes findings[2].message, "BuildingVersions::Codes"
    end
  end

  def test_feature_requires_enforces_declared_dependencies
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/features/zones/ok.rb", <<~RUBY)
        # frozen_string_literal: true
        module PhComposer
          module Zones
            Assemblies::Materials
          end
        end
      RUBY
      write(root, "src/ph_composer/features/spaces/bad.rb", <<~RUBY)
        # frozen_string_literal: true
        module PhComposer
          module Spaces
            Shading::Reads
          end
        end
      RUBY
      write(root, "src/ph_composer/features/spaces/ignored.rb", <<~RUBY)
        # frozen_string_literal: true
        AFTER_PERCENT_W = "ph_composer.shading"
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal 1, findings.length
      assert_equal "feature-requires", findings.first.check
      assert_includes findings.first.message, "ph_composer.shading"
      assert_includes findings.first.message, "features/spaces/install.rb"
    end
  end

  def test_percent_w_requires_stops_at_closing_delimiter
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/features/spaces/install.rb", <<~RUBY)
        # frozen_string_literal: true
        module PhComposer
          module Spaces
            def self.install(registry)
              registry.feature("ph_composer.spaces", :requires => %w[ph_composer.zones])
              "ph_composer.shading"
            end
          end
        end
      RUBY
      write(root, "src/ph_composer/features/spaces/bad.rb", <<~RUBY)
        # frozen_string_literal: true
        module PhComposer
          module Spaces
            Shading::Reads
          end
        end
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal 1, findings.length
      assert_equal "feature-requires", findings.first.check
      assert_includes findings.first.message, "ph_composer.shading"
    end
  end

  def test_transaction_boundary_flags_raw_operations_outside_allowlist
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/core/model_operation.rb", <<~RUBY)
        # frozen_string_literal: true
        model.start_operation("Safe", true)
        model.commit_operation
      RUBY
      write(root, "src/ph_composer/features/spaces/bad_op.rb", <<~RUBY)
        # frozen_string_literal: true
        model.start_operation("Direct", true)
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal 1, findings.length
      assert_equal "transaction-boundary", findings.first.check
      assert_includes findings.first.message, "PhComposer::ModelOperation"
      assert_includes findings.first.message, "context/SKETCHUP_HOST_BEHAVIOR.md"
    end
  end

  def test_escape_hatch_guard_flags_markers_and_unexplained_rubocop_disables
    with_synthetic_tree do |root|
      marker = "TO" + "DO"
      write(root, "src/ph_composer.rb", <<~RUBY)
        # frozen_string_literal: true
        rescue StandardError # rubocop:disable Lint/SuppressedException
      RUBY
      write(root, "src/ph_composer/features/spaces/comments.rb", <<~RUBY)
        # frozen_string_literal: true
        # #{marker}: temporary workaround
        # Explained why this broad rescue is required.
        rescue Exception # rubocop:disable Lint/RescueException
        rescue StandardError # rubocop:disable Lint/SuppressedException
        rescue StandardError # rubocop:disable Lint/SuppressedException -- intentional no-op
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal 3, findings.length
      assert_equal %w[escape-hatch-comment escape-hatch-comment escape-hatch-comment], findings.map(&:check)
      assert_equal "src/ph_composer.rb", findings[0].file
      assert_includes findings[0].message, "rubocop:disable"
      assert_includes findings[1].message, marker
      assert_includes findings[2].message, "rubocop:disable"
    end
  end

  def test_pure_host_boundary_enforces_always_pure_roles_and_default_pure_features
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/features/zones/reads.rb", <<~RUBY)
        # frozen_string_literal: true
        # Sketchup::Face in comment is ignored.
        "UI.messagebox"
        Sketchup::Face
      RUBY
      write(root, "src/ph_composer/features/zones/eligibility.rb", "UI.messagebox('x')\n")
      write(root, "src/ph_composer/features/zones/codes.rb", "Geom::Point3d\n")
      write(root, "src/ph_composer/features/zones/thermal.rb", "::Sketchup.active_model\n")
      write(root, "src/ph_composer/features/zones/schema.rb", "Sketchup::Group\n")
      write(root, "src/ph_composer/features/zones/helper_pure.rb", "puts ::Sketchup.active_model\n")
      write(root, "src/ph_composer/features/zones/pure/calc.rb", "Geom::Vector3d\n")
      write(root, "src/ph_composer/features/zones/legacy_plain.rb", "Sketchup::Face\n")
      write(root, "src/ph_composer/features/zones/safe_names.rb", "Foo::UI\n:Sketchup\n")
      write(root, "src/ph_composer/features/shading/bad_plain.rb", "Sketchup::Face\n")
      write(root, "src/ph_composer/features/shading/host/ok.rb", "Sketchup::Face\n")
      write(root, "src/ph_composer/features/shading/ok_host.rb", "UI.messagebox('ok')\n")
      write(root, "src/ph_composer/features/shading/ok_tool.rb", "Geom::Point3d\n")
      write(root, "src/ph_composer/features/shading/ok_menu.rb", "UI::Command\n")
      write(root, "src/ph_composer/features/shading/declarations/menu.rb", "Sketchup.status_text = 'ok'\n")

      findings = ArchitectureLint.scan(root).select { |finding| finding.check == "pure-host-boundary" }
      flagged = findings.map(&:file).sort
      assert_equal %w[
        src/ph_composer/features/shading/bad_plain.rb
        src/ph_composer/features/zones/codes.rb
        src/ph_composer/features/zones/eligibility.rb
        src/ph_composer/features/zones/helper_pure.rb
        src/ph_composer/features/zones/pure/calc.rb
        src/ph_composer/features/zones/reads.rb
        src/ph_composer/features/zones/schema.rb
        src/ph_composer/features/zones/thermal.rb
      ], flagged
      assert_includes findings.first.message, "context/CODING_STANDARDS.md"
    end
  end

  private

  def with_synthetic_tree
    Dir.mktmpdir do |root|
      write(root, "src/ph_composer/extension.rb", <<~RUBY)
        # frozen_string_literal: true
        FOUNDATION_DIRECTORIES = %w[core line_groups].freeze
        FEATURES = [Assemblies, BuildingVersions, Zones, Spaces, Shading].freeze
      RUBY
      write(root, "src/ph_composer/core/building_versions.rb", <<~RUBY)
        # frozen_string_literal: true
        module PhComposer
          module BuildingVersions
            class MutationScope; end
            def self.version_entity?(_entity); false; end
          end
        end
      RUBY
      write(root, "src/ph_composer/features/assemblies/install.rb",
            "# frozen_string_literal: true\nmodule PhComposer\n  module Assemblies\n  end\nend\n")
      write(root, "src/ph_composer/features/building_versions/install.rb",
            "# frozen_string_literal: true\nmodule PhComposer\n  module BuildingVersions\n  end\nend\n")
      write(root, "src/ph_composer/features/shading/install.rb",
            "# frozen_string_literal: true\nmodule PhComposer\n  module Shading\n  end\nend\n")
      write(root, "src/ph_composer/features/zones/install.rb", <<~RUBY)
        # frozen_string_literal: true
        module PhComposer
          module Zones
            def self.install(registry)
              registry.feature("ph_composer.zones", :requires => ["ph_composer.assemblies", BuildingVersions::FEATURE_ID])
            end
          end
        end
      RUBY
      write(root, "src/ph_composer/features/spaces/install.rb", <<~RUBY)
        # frozen_string_literal: true
        module PhComposer
          module Spaces
            def self.install(registry)
              registry.feature("ph_composer.spaces", :requires => %w[ph_composer.zones])
            end
          end
        end
      RUBY
      yield root
    end
  end

  def write(root, rel_path, content)
    path = File.join(root, rel_path)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
  end
end
