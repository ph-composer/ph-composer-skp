# frozen_string_literal: true

require_relative "test_helper"

class ToolbarCommandsTest < PhComposerTestCase
  def setup
    super
    @model = Sketchup.active_model
  end

  def teardown
    Sketchup.platform_value = :platform_osx
    super
  end

  def test_install_creates_toolbar_with_open_panel_and_macos_pdf_icon
    Sketchup.platform_value = :platform_osx
    PhComposer::Commands.reset_for_test
    PhComposer::Commands.install

    toolbar = PhComposer::Commands.toolbar
    assert_equal PhComposer::EXTENSION_NAME, toolbar.name
    assert_equal [PhComposer::Commands.open_panel], toolbar.items
    assert toolbar.shown, "first install (TB_NEVER_SHOWN) shows the toolbar"
    refute toolbar.restored

    icon = PhComposer::Commands.open_panel.small_icon
    assert_equal icon, PhComposer::Commands.open_panel.large_icon
    assert icon.end_with?("lift-sketchup-plain.pdf"), "macOS uses PDF vector icon: #{icon}"
    assert File.file?(icon), "vendored macOS toolbar icon exists at #{icon}"
    assert File.file?(File.expand_path("../assets/extension-icon-256.png", __dir__)),
           "vendored 256px extension packaging icon exists"
  end

  def test_install_selects_windows_svg_icon_on_non_macos
    Sketchup.platform_value = :platform_win
    PhComposer::Commands.reset_for_test
    PhComposer::Commands.install

    icon = PhComposer::Commands.open_panel.small_icon
    assert_equal icon, PhComposer::Commands.open_panel.large_icon
    assert icon.end_with?("lift-sketchup-plain.svg"), "Windows uses SVG vector icon: #{icon}"
    assert File.file?(icon), "vendored Windows toolbar icon exists at #{icon}"
  end

  def test_toolbar_restores_instead_of_showing_when_previously_configured
    UI::Toolbar.last_state = 0
    PhComposer::Commands.reset_for_test
    PhComposer::Commands.install

    toolbar = PhComposer::Commands.toolbar
    assert toolbar.restored, "previously configured toolbar calls restore"
    refute toolbar.shown
  end

  def test_feature_declared_toolbar_item_appears_in_order_and_runs_with_session
    seen = []
    feature = Object.new
    feature.define_singleton_method(:install) do |registry|
      scope = registry.feature("example.demo", :contract_version => 1)
      scope.toolbar_item(
        "example.demo.action",
        :label => "Demo Action",
        :tooltip => "Run demo action",
        :status_bar_text => "Status text",
        :icon_mac => "/tmp/demo.pdf",
        :icon_win => "/tmp/demo.svg",
        :separator_after => true,
        :state => ->(_session) { MF_CHECKED }
      ) { |session| seen << session }
    end

    PhComposer::Registry.install([feature])
    PhComposer::Commands.reset_for_test
    PhComposer::Commands.install

    toolbar = PhComposer::Commands.toolbar
    command = PhComposer::Commands.toolbar_commands.fetch("example.demo.action")
    assert_equal [PhComposer::Commands.open_panel, command, :separator], toolbar.items
    assert_equal "Demo Action", command.menu_text
    assert_equal "Run demo action", command.tooltip
    assert_equal "Status text", command.status_bar_text
    assert_equal "/tmp/demo.pdf", command.small_icon
    assert_equal "/tmp/demo.pdf", command.large_icon
    assert_equal MF_CHECKED, command.validation_proc.call

    command.call
    assert_equal 1, seen.length
    assert_same PhComposer::Sessions.current, seen.first
  end

  def test_toolbar_item_without_session_runs_even_when_no_model_active
    ran = false
    state_seen = :unset
    feature = Object.new
    feature.define_singleton_method(:install) do |registry|
      scope = registry.feature("example.demo_nosess", :contract_version => 1)
      scope.toolbar_item(
        "example.demo_nosess.open",
        :label => "No Session Tool",
        :icon_mac => "/tmp/a.pdf",
        :icon_win => "/tmp/a.svg",
        :requires_session => false,
        :state => lambda { |session|
          state_seen = session
          MF_CHECKED
        }
      ) { ran = true }
    end

    Sketchup.platform_value = :platform_win
    PhComposer::Registry.install([feature])
    PhComposer::Commands.reset_for_test
    PhComposer::Commands.install
    Sketchup.active_model = nil

    command = PhComposer::Commands.toolbar_commands.fetch("example.demo_nosess.open")
    assert_equal "/tmp/a.svg", command.small_icon
    assert_equal MF_CHECKED, command.validation_proc.call
    assert_nil state_seen
    command.call
    assert ran
    assert PhComposer::Registry.current.toolbar_items.fetch("example.demo_nosess.open").frozen?
  end

  def test_raising_toolbar_state_proc_is_isolated_to_unchecked
    feature = Object.new
    feature.define_singleton_method(:install) do |registry|
      scope = registry.feature("example.demo_err", :contract_version => 1)
      scope.toolbar_item(
        "example.demo_err.item",
        :label => "Broken State",
        :icon_mac => "/tmp/e.pdf",
        :icon_win => "/tmp/e.svg",
        :state => ->(_session) { raise "boom" }
      ) { |_session| nil }
    end

    PhComposer::Registry.install([feature])
    PhComposer::Commands.reset_for_test
    PhComposer::Commands.install

    command = PhComposer::Commands.toolbar_commands.fetch("example.demo_err.item")
    assert_equal MF_UNCHECKED, command.validation_proc.call
  end

  def test_toolbar_item_registered_after_startup_appends_to_live_toolbar
    PhComposer::Commands.reset_for_test
    PhComposer::Commands.install
    toolbar = PhComposer::Commands.toolbar
    assert_equal [PhComposer::Commands.open_panel], toolbar.items

    late = Object.new
    late.define_singleton_method(:install) do |registry|
      scope = registry.feature("example.late_ext", :contract_version => 1)
      scope.toolbar_item(
        "example.late_ext.btn",
        :label => "Late Button",
        :icon_mac => "/tmp/late.pdf",
        :icon_win => "/tmp/late.svg"
      ) { |_session| nil }
    end

    PhComposer::Registry.install([late])

    command = PhComposer::Commands.toolbar_commands.fetch("example.late_ext.btn")
    assert_same toolbar, PhComposer::Commands.toolbar
    assert_equal [PhComposer::Commands.open_panel, command], toolbar.items
    assert_equal MF_ENABLED, command.validation_proc.call

    Sketchup.active_model = nil
    assert_equal MF_GRAYED, command.validation_proc.call

    Sketchup.active_model = @model
    assert_equal MF_ENABLED, command.validation_proc.call
    refute_equal MF_CHECKED, MF_GRAYED
  end

  def test_toolbar_attachment_failure_does_not_leave_registration_batch_half_published
    PhComposer::Commands.reset_for_test
    PhComposer::Commands.install
    toolbar = PhComposer::Commands.toolbar
    calls = 0
    toolbar.define_singleton_method(:add_item) do |cmd|
      calls += 1
      raise "native toolbar error" if calls == 2

      super(cmd)
    end

    feature = Object.new
    feature.define_singleton_method(:install) do |registry|
      scope = registry.feature("example.fault_tb", :contract_version => 1)
      scope.toolbar_item("example.fault_tb.first", :label => "First",
                                                   :icon_mac => "/a.pdf", :icon_win => "/a.svg") { |_s| nil }
      scope.toolbar_item("example.fault_tb.second", :label => "Second",
                                                    :icon_mac => "/b.pdf", :icon_win => "/b.svg") { |_s| nil }
    end

    PhComposer::Registry.install([feature])

    assert PhComposer::Registry.installed?("example.fault_tb")
    assert_includes PhComposer::Registry.current.installed_batches.last, feature
    assert PhComposer::Commands.toolbar_commands.key?("example.fault_tb.first")
    refute PhComposer::Commands.toolbar_commands.key?("example.fault_tb.second")
  end

  def test_invalid_toolbar_item_is_refused_at_registration
    bad = Object.new
    bad.define_singleton_method(:install) do |registry|
      scope = registry.feature("example.bad_tb", :contract_version => 1)
      scope.toolbar_item("example.bad_tb.missing", :label => "Ok", :icon_mac => "/a.pdf", :icon_win => "/a.svg",
                                                   :requires_session => "false") { nil }
    end

    error = assert_raises(PhComposer::RegistrationError) { PhComposer::Registry.install([bad]) }
    diag = error.diagnostics.find do |item|
      item.code == "registration.schema_invalid" && item.subject == "example.bad_tb.missing"
    end
    refute_nil diag
    assert_includes diag.message, "requires_session"
  end
end
