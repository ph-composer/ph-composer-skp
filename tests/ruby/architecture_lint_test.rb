# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../test_helper"
require_relative "../../tools/lint_architecture"

class ArchitectureLintTest < PhComposerTestCase
  ROOT = File.expand_path("../..", __dir__)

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
        model.abort_operation if started && !committed
      RUBY
      write(root, "src/ph_composer/features/spaces/bad_op.rb", <<~RUBY)
        # frozen_string_literal: true
        model.start_operation("Direct", true)
        model.abort_operation
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal [2, 3], findings.map(&:line)
      assert_equal %w[transaction-boundary transaction-boundary], findings.map(&:check)
      assert_includes findings.first.message, "PhComposer::ModelOperation"
      assert_includes findings.first.message, "context/SKETCHUP_HOST_BEHAVIOR.md"
    end
  end

  ADAPTERS = ArchitectureLint::TRANSPARENT_ADAPTERS.to_a.freeze

  def test_transparent_adapters_start_and_commit_but_never_abort
    with_synthetic_tree do |root|
      ADAPTERS.each do |rel|
        write(root, rel, <<~RUBY)
          # frozen_string_literal: true
          started = !busy && model.start_operation("Repair \#{name}", true, false, true)
          model.commit_operation if started
          model.abort_operation
        RUBY
      end

      findings = ArchitectureLint.scan(root)
      assert_equal ADAPTERS.sort, findings.map(&:file).sort
      assert_equal [4], findings.map(&:line).uniq
      assert(findings.all? { |finding| finding.message.include?("never call `abort_operation`") })
    end
  end

  def test_transparent_adapters_start_only_with_literal_transparent_flags
    with_synthetic_tree do |root|
      write(root, ADAPTERS.first, <<~RUBY)
        # frozen_string_literal: true
        model.start_operation(name.to_s, true, false, true)
        model.start_operation("Named", true)
        model.start_operation("Flagged", true, false, transparent)
        model.start_operation "Bare", true, false, false
        model.start_operation "Bare", true, false, true
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal [3, 4, 5], findings.map(&:line)
      assert_includes findings.first.message, "start_operation(name, true, false, true)"
    end
  end

  def test_edit_path_writes_belong_to_edit_context
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/session/edit_context.rb", "model.active_path = path\n")
      write(root, "src/ph_composer/features/zones/ok_path.rb", <<~RUBY)
        # frozen_string_literal: true
        # model.active_path = nil in a comment
        active_path = Array(model.active_path).map(&:persistent_id)
        same = model.active_path == active_path
        "model.active_path = nil"
      RUBY
      write(root, "src/ph_composer/features/zones/bad_path.rb", <<~RUBY)
        model.active_path = nil
        model.active_path += [entity]
        model.active_path, other = paths
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal %w[src/ph_composer/features/zones/bad_path.rb], findings.map(&:file).uniq
      assert_equal [1, 2, 3], findings.map(&:line)
      assert_equal "host-ownership", findings.first.check
      assert_includes findings.first.message, "session/edit_context.rb"
    end
  end

  def test_model_only_calls_flag_model_receivers_and_keep_entity_deletion
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/core/records/store_like.rb", <<~RUBY)
        # frozen_string_literal: true
        entity.delete_attribute(dictionary, key)
        tools.active_tool_name
        tools.active_tool
      RUBY
      write(root, "src/ph_composer/shell/bad_model.rb", <<~RUBY)
        # frozen_string_literal: true
        model.active_tool
        @model&.delete_attribute("ph_composer.settings", "key")
        Sketchup.active_model.delete_attribute("ph_composer.settings")
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal [2, 3, 4], findings.map(&:line)
      assert(findings.all? { |finding| finding.file == "src/ph_composer/shell/bad_model.rb" })
      assert_includes findings[0].message, "offline stub"
      assert_includes findings[1].message, "delete_key"
    end
  end

  def test_only_kept_dialogs_asks_to_hear_that_a_window_closed
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/shell/kept_dialogs.rb", "dialog.set_on_closed(&block)\n")
      write(root, "src/ph_composer/shell/good_window.rb", <<~RUBY)
        # dialog.set_on_closed { } in a comment
        KeptDialogs.on_closed(dialog) { closed }
      RUBY
      write(root, "src/ph_composer/shell/bad_window.rb", <<~RUBY)
        dialog.set_on_closed { closed }
        @dialog&.set_on_closed(&block)
        dialog.public_send(:set_on_closed) { closed }
        dialog.public_send("set_on_closed") { closed }
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal [["src/ph_composer/shell/bad_window.rb"], [1, 2, 3, 4]],
                   [findings.map(&:file).uniq, findings.map(&:line)]
      assert_equal %w[window-calls], findings.map(&:check).uniq
      assert_includes findings.first.message, "KeptDialogs.on_closed(dialog)"
    end
  end

  def test_an_overlay_or_observer_that_refers_to_its_owner_can_let_go_of_it
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/session/good_watch.rb", <<~RUBY)
        class Observer < Sketchup::EntitiesObserver
          def initialize(watch)
            @watch = watch
          end

          def release
            @watch = nil
          end
        end

        class ToolsObserver < Sketchup::ToolsObserver
          def initialize(model)
            @model = model
          end
        end
      RUBY

      assert_empty ArchitectureLint.scan(root)
    end
  end

  def test_an_overlay_or_observer_that_keeps_its_owner_is_refused
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/session/bad_watch.rb", <<~RUBY)
        class Overlay < Sketchup::Overlay
          def initialize(service)
            @service = service
          end
        end

        class Feature::Overlay < ::Sketchup::Overlay
          def draw(_view)
            @service ||= Service.new
          end

          def release; end
        end

        class Observer < Sketchup::EntityObserver
          def initialize(state)
            @state = state
          end

          class Helper
            def release
              @state = nil
            end
          end
        end
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal [["src/ph_composer/session/bad_watch.rb"], ["kept-objects"], [1, 7, 15]],
                   [findings.map(&:file).uniq, findings.map(&:check).uniq, findings.map(&:line)]
      assert_includes findings.first.message, "its @service"
      assert_includes findings.first.message, "Define `release`"
    end
  end

  def test_only_window_raise_brings_a_window_to_the_front
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/shell/window_raise.rb", "dialog.bring_to_front\n")
      write(root, "src/ph_composer/shell/good_window.rb", "WindowRaise.request(@dialog)\n")
      write(root, "src/ph_composer/shell/bad_window.rb", "@dialog.bring_to_front\n@dialog.tap(&:bring_to_front)\n")

      findings = ArchitectureLint.scan(root)
      assert_equal [["src/ph_composer/shell/bad_window.rb", 1], ["src/ph_composer/shell/bad_window.rb", 2]],
                   findings.map { |finding| [finding.file, finding.line] }
      assert_includes findings.first.message, "WindowRaise.request(dialog)"
    end
  end

  def test_pure_core_paths_reject_host_constants
    ArchitectureLint::PURE_CORE_PATHS.each { |rel| assert File.file?(File.join(ROOT, rel)), "#{rel} is missing" }
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/core/vector3.rb", "Sketchup.active_model\n")
      write(root, "src/ph_composer/core/records/fields.rb", "Geom::Point3d\n")
      write(root, "src/ph_composer/core/face_capture.rb", "Sketchup.active_model\n")

      findings = ArchitectureLint.scan(root)
      assert_equal %w[src/ph_composer/core/records/fields.rb src/ph_composer/core/vector3.rb], findings.map(&:file).sort
      assert_includes findings.first.message, "Pure core file"
    end
  end

  def test_features_leave_panel_handler_requests_and_record_writes_to_the_shell_and_store
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/features/spaces/schema.rb",
            "SPACE_STORE = Records::EntityStore.new(\"ph_composer.space\", :claims_entity => true)\n")
      write(root, "src/ph_composer/core/records/entity_store.rb", "entity.set_attribute(\"ph_composer.space\", k, v)\n")
      write(root, "src/ph_composer/shell/requests.rb", "HandlerRequest.for(session, :owner => o)\nPanel.publish(x)\n")
      write(root, "src/ph_composer/features/spaces/ok.rb", <<~RUBY)
        # frozen_string_literal: true
        model.set_attribute(GEOREF_DICT, key, value)
        copy.set_attribute(name, key, DeepCopy.call(value))
        group.set_attribute("ph_composer.not_a_store", "k", 1)
        Spaces::Panel
        value.with(:name => "other")
        # Panel.publish in a comment
      RUBY
      write(root, "src/ph_composer/features/spaces/bad.rb", <<~RUBY)
        # frozen_string_literal: true
        Panel.publish(message)
        PhComposer::Panel.publish(message)
        HandlerRequest.for(session, :owner => owner)
        HandlerRequest.new(session)
        group.set_attribute("ph_composer.space", "record", json)
        group.set_attribute "ph_composer.space", "record", json
        group&.set_attribute("ph_composer.zone", "record", json)
        group.set_attribute(Zones::ZONE_DICTIONARY, "record", json)
        group.set_attribute(ZONE_STORE.dictionary, "record", json)
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal %w[src/ph_composer/features/spaces/bad.rb], findings.map(&:file).uniq
      assert_equal (2..10).to_a, findings.map(&:line).sort
      assert(findings.all? { |finding| finding.check == "feature-shortcut" })
    end
  end

  def test_request_adaptations_are_limited_to_the_documented_path_and_key
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/features/zones/faces/steps.rb", <<~RUBY)
        @request.with(:scope => Scope.active(model))
        request.with(:scope => other)
      RUBY
      write(root, "src/ph_composer/features/thermal_bridges/run_locate.rb", <<~RUBY)
        request.with(:engine => other)
        request.with(:params => {})
      RUBY
      write(root, "src/ph_composer/features/zones/other.rb", "request.with(:params => {})")
      findings = ArchitectureLint.scan(root)
      assert_equal [1, 1, 2], findings.map(&:line).sort
      assert(findings.all? { |finding| finding.message.include?("named values") })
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

  def test_error_taxonomy_flags_untyped_raises_and_keeps_the_library_error
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/features/zones/bad.rb", <<~RUBY)
        # frozen_string_literal: true
        raise "text"
        raise(StandardError, "text")
        raise Error, "text"
        raise PhComposer::Error, "text"
        raise ::StandardError, "text"
        fail "text"
        raise <<~TEXT
          text
        TEXT
      RUBY
      write(root, "src/ph_composer/features/zones/good.rb", <<~RUBY)
        # frozen_string_literal: true
        raise UserError, "text"
        raise CodedError.new("zones.example", "text")
        raise Export::Blocked, "text"
        raise
        "a value on its own line"
      RUBY
      write(root, "src/ph_composer/library/good.rb", <<~RUBY)
        # frozen_string_literal: true
        raise Error.new("library.example", "text")
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal (2..8).to_a, findings.map(&:line)
      assert_equal ["error-taxonomy"], findings.map(&:check).uniq
      assert_equal ["src/ph_composer/features/zones/bad.rb"], findings.map(&:file).uniq
    end
  end

  def test_a_standard_error_rescue_around_a_contributed_call_is_refused_and_names_the_shared_list
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/shell/bad.rb", <<~RUBY)
        # frozen_string_literal: true
        def summary(item)
          item.summary.call(1)
        rescue UserError
        rescue StandardError, LoadError
        end
        def migrate(extension)
          extension.migrations.fetch(1).call(1)
        rescue StandardError => error
        end
        def follow
          HostFollowUp.run(session, "name", [])
        rescue StandardError
        end
      RUBY
      write(root, "src/ph_composer/shell/good.rb", <<~RUBY)
        # frozen_string_literal: true
        def summary(item)
          begin
            item.summary.call(1)
          rescue *CONTRIBUTED_ERRORS
          end
          block.call(@clock.call, DeepCopy.call(item))
        rescue StandardError
        end
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal [5, 9, 13], findings.map(&:line)
      assert_equal ["src/ph_composer/shell/bad.rb"], findings.map(&:file).uniq
      assert_equal ["contributed-rescue"], findings.map(&:check).uniq
      assert_includes findings.first.message, "*CONTRIBUTED_ERRORS"
    end
  end

  def test_the_contributed_rescue_check_sees_every_call_form_and_an_inner_handler
    calls = ["item.summary.call 1", "item.summary.(1)", "item&.summary&.call(1)", "HostFollowUp.run session, name, []",
             "begin\n x\n rescue *CONTRIBUTED_ERRORS\n item.summary.call(1)\n end",
             "begin\n x\n rescue *CONTRIBUTED_ERRORS\n nil\n ensure\n item.summary.call(1)\n end"]
    calls.each do |call|
      text = "def answer(item)\n #{call}\nrescue StandardError\n nil\nend\n"
      assert_equal 1, ArchitectureLint.check_contributed_rescues("src/ph_composer/shell/bad.rb", text).length, call
    end
  end

  # A helper that yields holds no contributed call of its own, so its file is named as a boundary.
  def test_a_boundary_file_rescues_no_standard_error_and_every_listed_file_exists
    helper = <<~RUBY
      # frozen_string_literal: true
      def contributed
        yield
      rescue StandardError
        nil
      end
    RUBY
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/shell/commands.rb", helper)
      write(root, "src/ph_composer/shell/pages.rb", helper)

      assert_equal [["src/ph_composer/shell/commands.rb", 4, "contributed-rescue"]],
                   ArchitectureLint.scan(root).map { |found| [found.file, found.line, found.check] }
    end
    assert_empty(ArchitectureLint::CONTRIBUTED_BOUNDARIES.reject { |path| File.file?(File.join(ROOT, path)) })
  end

  def test_newer_syntax_flags_what_ruby_2_7_lacks_and_keeps_ordinary_methods
    with_synthetic_tree do |root|
      write(root, "src/ph_composer/features/zones/bad.rb", <<~RUBY)
        # frozen_string_literal: true
        def area = 1
        def self.area(face) = face
        case { :a => 1 }
        in { a: Integer }
          area
        end
        row = { area: }
        def each(&) = nil
        def one(&); two(&); end
        def one(*); two(*); end
        def one(**); two(**); end
      RUBY
      write(root, "src/ph_composer/features/zones/good.rb", <<~RUBY)
        # frozen_string_literal: true
        Row = Data.define(:area)
        def none; end
        def one(face); face; end
        def two(*rest, **named, &block); one(*rest, **named, &block); end
        def self.guarded
          1
        rescue UserError
          2
        end
        row = { area: 1, "b" => nil, **{} }
      RUBY

      findings = ArchitectureLint.scan(root)
      assert_equal ["src/ph_composer/features/zones/bad.rb"], findings.map(&:file).uniq
      assert_equal ["newer-syntax"], findings.map(&:check).uniq
      ["endless method", "pattern matching", "hash shorthand", "block argument", "rest argument",
       "keyword argument"].each do |name|
        assert(findings.any? { |finding| finding.message.include?(name) }, name)
      end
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
