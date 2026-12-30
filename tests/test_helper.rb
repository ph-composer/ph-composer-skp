# frozen_string_literal: true

# Source-scanning tests File.read UTF-8 files. Without this, Ruby takes the external encoding from the
# locale, which is US-ASCII in a shell with none, and matching on what they read raises.
Encoding.default_external = Encoding::UTF_8

require "fileutils"
require "json"
require "minitest/autorun"
require "minitest/mock"
require "tmpdir"
require_relative "support/sketchup_stub"
require_relative "support/fixture_files"
require_relative "support/hosted_library_fixtures"
require_relative "support/managed_zone_fixtures"

# The Rubies SketchUp embeds: 3.2.2 in 2026, the compatibility floor and the proving host, and 3.4.9 in 2027.
# A loop running on another Ruby cannot see what a host will do.
SUPPORTED_RUBIES = %w[3.2 3.4].freeze
unless SUPPORTED_RUBIES.include?(RUBY_VERSION[/\A\d+\.\d+/])
  raise "The offline suite runs on Ruby #{SUPPORTED_RUBIES.join(' or ')}; this is #{RUBY_VERSION}. " \
        "See docs/DEVELOPMENT.md \"Set up the checkout\"."
end

# See the note in support/sketchup/host.rb: this must outlive every test, so it is not an at_exit.
Minitest.after_run { FileUtils.rm_rf(STUB_LOAD_DIR) }

SOURCE_ROOT = File.expand_path("../src", __dir__)
TESTS_ROOT = __dir__
load File.join(SOURCE_ROOT, "ph_composer.rb")
load File.join(SOURCE_ROOT, "ph_composer", "extension.rb")

# Stands in for the agent listener's loopback server: it records the token snapshot and binds nothing.
StubAgentServer = Struct.new(:port, :tokens) do
  def start
    self
  end

  def stop
    true
  end

  def snapshot
    { "recent" => [] }
  end

  def stopped?
    false
  end

  def refuse_revoked(_live_ids)
    {}
  end
end

# The listener asks whether its port is free by binding it. A SketchUp running on this computer may hold
# the default port, so the suite assumes that one free; every other port goes through the shipped probe.
# A test that needs the shipped probe on the default port too sets `shipped_probe_only`.
module AssumeDefaultAgentPortFree
  class << self
    attr_accessor :shipped_probe_only
  end

  private

  def port_free?
    return super if AssumeDefaultAgentPortFree.shipped_probe_only

    port == PhComposer::AgentAccess::Server::DEFAULT_PORT || super
  end
end
PhComposer::AgentAccess::Listener.singleton_class.prepend(AssumeDefaultAgentPortFree)

class PhComposerTestCase < Minitest::Test
  include ManagedZoneFixtures

  def setup
    Sketchup.reset
    PhComposer.reset_for_test
    PhComposer::Diagnostics.strict = true
    # Issuing a token starts the agent listener; no test binds its port unless it supplies a server.
    PhComposer::AgentAccess::Listener.server_factory = ->(port) { StubAgentServer.new(port) }
    AssumeDefaultAgentPortFree.shipped_probe_only = false
    # Hermetic: a client's saved token and Codex's config go to a scratch folder, and no test runs a client.
    @agent_home = Dir.mktmpdir("ph_composer_agent_home")
    PhComposer::AgentAccess::Connections.directory = File.join(@agent_home, ".ph-composer")
    # Hermetic: PH-Composer's settings file on this computer goes to the same scratch home.
    PhComposer::ComputerSettings.directory = File.join(@agent_home, "Library", "Application Support", "PH-Composer")
    PhComposer::AgentAccess::ClientSetup.home = @agent_home
    PhComposer::AgentAccess::ClientSetup.timeout = nil
    PhComposer::AgentAccess::ClientSetup.runner = ->(argv) { raise "a test ran #{argv.first} without a runner" }
    # Hermetic: the real reader asks macOS `defaults`, which a test must not depend on.
    PhComposer::Preferences.apple_locale_reader = -> {}
    # Hermetic: no test reads or writes this machine's keychain or Credential Manager.
    PhComposer::Library::Connection::CredentialStore.backend = HostedLibraryFixtures::MemoryCredentials.new
    HostedLibraryFixtures.reset
    @undeclared_refusals = []
    PhComposer::Refusals.audit = lambda do |declaration, code|
      next if (PhComposer::Refusals.declared(declaration) + PhComposer::Refusals.common(declaration)).include?(code)

      @undeclared_refusals << "#{declaration.name} refused with #{code}"
    end
    # Last, so a test measuring host timers measures its own and none that setup started.
    UI.reset
  end

  # `setup` ends by clearing the host's timers, the watch for unannounced switches among them. A test of such a
  # switch starts it again.
  def watch_active_model
    PhComposer::ActiveModelWatch.stop
    PhComposer::ActiveModelWatch.start
  end

  # Runs the block on a stand-in Windows whose APPDATA is `value`, nil for none, with the settings folder resolved
  # as it ships.
  def with_appdata(value)
    Sketchup.platform_value = :platform_win
    PhComposer::ComputerSettings.directory = nil
    fetch = ENV.method(:fetch)
    stand_in = lambda do |name, *rest, &block|
      name == "APPDATA" ? value || rest.first : fetch.call(name, *rest, &block)
    end
    ENV.stub(:fetch, stand_in) { yield }
  end

  # Starts another Ruby with the extension loaded, as a second SketchUp would have it, and runs `script` there with
  # `arguments` as ARGV. Windows has no fork. Answers its output, once it has loaded; closing that sets `$?`.
  def start_other_process(script, *arguments)
    loader = <<~'RUBY'
      Encoding.default_external = Encoding::UTF_8
      require "support/sketchup_stub"
      Sketchup.reset
      load File.join(ARGV.shift, "ph_composer.rb")
      load File.join(PhComposer::ROOT, "extension.rb")
      $stdout.puts "ready"
      $stdout.flush
    RUBY
    # Its temporary files go in this test's scratch home, so a process that is killed leaves none.
    child = IO.popen([{ "TMPDIR" => @agent_home }, RbConfig.ruby, "-I", TESTS_ROOT, "-e", loader + script,
                      SOURCE_ROOT, *arguments])
    assert_equal "ready", child.gets.to_s.strip
    child
  end

  # A duplicate Zone or Space a fixture builds stands for one already in the Model, which the copy
  # watchers leave for the explicit command; only a native copy made during the session is repaired
  # automatically.
  def treat_duplicates_as_existing(model = Sketchup.active_model)
    session = PhComposer::Sessions.for(model)
    PhComposer::BuildingVersions::CopyWatch.state(session).reset
    PhComposer::Zones::CopyWatch.state(session).reset
    PhComposer::Spaces::CopyWatch.state(session).reset
  end

  # An operation that refuses with a code outside its `refuses` and its common sets publishes an
  # incomplete list (context/CONTRACTS.md, "Outcomes and codes"). Declare the code; never suppress this.
  def after_teardown
    super
    FileUtils.rm_rf(@agent_home) if @agent_home
    assert_empty Array(@undeclared_refusals), "Add each code to the operation's refuses:"
  end
end
