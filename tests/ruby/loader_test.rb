# frozen_string_literal: true

require_relative "../test_helper"

class LoaderTest < PhComposerTestCase
  EXTENSION_ROOT = File.join(SOURCE_ROOT, "ph_composer")

  def test_extension_identity_is_registered_once
    before = Sketchup.registered_extensions.length
    load File.join(SOURCE_ROOT, "ph_composer.rb")

    assert_equal before, Sketchup.registered_extensions.length
    extension = PhComposer::EXTENSION
    assert_equal "PH-Composer", extension.name
    assert_equal PhComposer::VERSION, extension.version
    assert_equal File.join(EXTENSION_ROOT, "extension"), extension.path
    assert_equal "Phius passive building model authoring for SketchUp. Alpha build, tested only on macOS with " \
                 "SketchUp #{PhComposer::HostVersions::SUPPORTED_YEARS}.", extension.description
  end

  # The release scheme of docs/DEVELOPMENT.md: MAJOR.MINOR.PATCH with an optional aN, bN or rcN
  # suffix, N from 1 with no leading zero. The release workflow tags `v` followed by this text.
  def test_version_follows_the_release_scheme
    assert_match(/\A(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:(?:a|b|rc)[1-9]\d*)?\z/, PhComposer::VERSION)
  end

  # The walk is the foundation's only require list, so a Ruby file outside its directories would
  # never load. Feature files are the exception: the composition root requires each by name.
  def test_every_foundation_source_file_sits_in_a_walked_directory_and_is_loaded
    walked = PhComposer::FOUNDATION_DIRECTORIES
    sources = Dir[File.join(EXTENSION_ROOT, "**", "*.rb")].reject { |path| path.include?("/vendor/") }
    sources.delete(File.join(EXTENSION_ROOT, "extension.rb"))
    # Loaded in place of the composition root in a SketchUp that is too old (older_sketchup_test.rb).
    sources.delete(File.join(EXTENSION_ROOT, "older_sketchup.rb"))
    sources.reject! { |path| path.start_with?(File.join(EXTENSION_ROOT, "features") + "/") }

    sources.each do |path|
      assert_includes walked, path.delete_prefix(EXTENSION_ROOT + "/").split("/").first, path
      assert_includes $LOADED_FEATURES, File.realpath(path), path
    end
  end

  def test_the_shipping_composition_root_lists_the_authoring_features
    assert_equal [PhComposer::Assemblies, PhComposer::BuildingVersions, PhComposer::Zones, PhComposer::Certification,
                  PhComposer::Windows, PhComposer::Spaces, PhComposer::ThermalBridges, PhComposer::Shading,
                  PhComposer::Climate, PhComposer::Project,
                  PhComposer::FoundationInterface, PhComposer::Programs,
                  PhComposer::Mechanical, PhComposer::Piping, PhComposer::NavigatorProject,
                  PhComposer::Underlays, PhComposer::WindowComfort, PhComposer::Ducting],
                 PhComposer::FEATURES
    assert PhComposer::Registry.installed?("ph_composer.assemblies")
    assert PhComposer::Registry.installed?("ph_composer.zones")
    refute PhComposer::Registry.installed?("ph_composer.face_assignment")
  end

  # Composition read in both directions (context/CONTRACTS.md, "Registration"): every shipped installer is
  # required by name, loaded, composed and registered, and every composed feature comes from a shipped
  # installer. Loading stays explicit; this compares what extension.rb lists with what ships.
  def test_every_shipped_feature_installer_is_required_composed_and_registered
    assert_empty composition_gaps(shipped_installers)
  end

  # An installer added beside the others but left out of extension.rb fails, though FEATURES is unchanged.
  def test_an_orphan_installer_is_a_composition_gap
    orphan = File.join(File.realpath(EXTENSION_ROOT), "features", "orphan", "install.rb")

    assert_equal ["#{orphan} is not required by extension.rb", "#{orphan} is not loaded",
                  "#{orphan} is not composed", "ph_composer.orphan is not registered"],
                 composition_gaps(shipped_installers + [orphan])
  end

  # The Model already open at load gets its session only after every feature has subscribed, so a
  # `session_created` subscriber hears it: Spaces protects the Volumes a file holds unlocked.
  def test_the_active_models_session_is_created_after_the_features_compose
    root = File.read(File.join(EXTENSION_ROOT, "extension.rb"))
    composed = root.index(/^ +compose$/)
    opened = root.index(/^ +Sessions\.open_active$/)
    assert composed && opened && opened > composed, "extension.rb must call Sessions.open_active after compose"
  end

  # One feature owns Zones, Faces and adjacency, so the published dependency graph is the whole truth
  # and no registered name survives from the retired face_assignment feature.
  def test_zones_owns_every_zone_face_and_adjacency_registration
    registry = PhComposer::Registry.current
    names = [registry.queries, registry.actions, registry.view_commands, registry.record_kinds,
             registry.reference_targets, registry.snapshot_sections, registry.export_contributors,
             registry.proposal_participants, registry.colour_modes, registry.menu_items].flat_map(&:keys)

    assert_equal ["ph_composer.assemblies", PhComposer::BuildingVersions::FEATURE_ID],
                 registry.features.fetch("ph_composer.zones").requires
    assert_empty names.grep(/face_assignment/)
    assert_includes names, "ph_composer.zones.faces.classify"
    names.grep(/\Aph_composer\.zones\./).each do |name|
      assert_equal "ph_composer.zones", registry.owner_of(name), name
    end
  end

  def test_reset_for_test_clears_every_registered_state_once_per_name
    cleared = []
    PhComposer.on_reset(:loader_test) { cleared << :first }
    PhComposer.on_reset(:loader_test) { cleared << :reregistered }

    PhComposer.reset_for_test

    assert_equal [:reregistered], cleared
  end

  # A session reads the registry as it is created, so a reset that opened it first would build the next test's
  # session from the features the last test left installed.
  def test_reset_for_test_restores_the_features_before_it_opens_the_session
    PhComposer::Registry.reset
    PhComposer::Registry.install(PhComposer::FOUNDATION_FEATURES)

    PhComposer.reset_for_test

    # Sessions.all, because Sessions.for would open the session a broken reset left out.
    sessions = PhComposer::Sessions.all
    assert_equal [Sketchup.active_model], sessions.map(&:model)
    assert_includes PhComposer::ColourBy.for(sessions.first).readouts_on, "ph_composer.spaces.show"
  end

  def test_reloading_the_composition_root_keeps_its_constants
    features = PhComposer::FEATURES
    load File.join(EXTENSION_ROOT, "extension.rb")

    assert_same features, PhComposer::FEATURES
  end

  # The record a failed load leaves when the logger itself could not load: the error's class and nothing else.
  def test_a_load_failure_before_the_logger_is_recorded_by_its_class_alone
    Dir.mktmpdir("phc-bootstrap-") do |directory|
      log = File.join(directory, "logs", "ph-composer.log")

      PhComposer.bootstrap_record(LoadError.new("cannot load /Users/example/Client Model"), log)

      record = JSON.parse(File.read(log))
      assert_equal %w[extension_load_failed LoadError failed], record.values_at("event", "error_class", "status")
      refute_includes File.read(log), "/Users/"
    end
  end

  private

  def shipped_installers
    Dir[File.join(EXTENSION_ROOT, "features", "*", "install.rb")].map { |path| File.realpath(path) }.sort
  end

  # Each installer is required by name, loaded, composed through FEATURES and registered as
  # `ph_composer.<directory>`; each composed feature's `install` lives in one of `installers`.
  def composition_gaps(installers)
    root = File.read(File.join(EXTENSION_ROOT, "extension.rb"))
    required = root.scan(%r{^\s*require_relative "(features/[a-z_]+/install)"$}).flatten.map do |path|
      File.expand_path("#{path}.rb", File.realpath(EXTENSION_ROOT))
    end
    composed = PhComposer::FEATURES.map { |feature| File.realpath(feature.method(:install).source_location.first) }
    registered = PhComposer::Registry.current.features.keys
    gaps = installers.flat_map do |path|
      id = "ph_composer.#{File.basename(File.dirname(path))}"
      [("#{path} is not required by extension.rb" unless required.include?(path)),
       ("#{path} is not loaded" unless File.exist?(path) && $LOADED_FEATURES.include?(File.realpath(path))),
       ("#{path} is not composed" unless composed.include?(path)),
       ("#{id} is not registered" unless registered.include?(id))]
    end
    unshipped = (required | composed).reject { |path| installers.include?(path) }
    gaps.concat(unshipped.map { |path| "#{path} is not shipped" })
    gaps.compact
  end
end
