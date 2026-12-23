# frozen_string_literal: true

require "json"
require "set"
require_relative "../test_helper"

# Verifies that tools/ui-preview/feature_map.json stays in sync with index.html tabs,
# shipped html/ JS modules, registered PhComposer::API features/operations, and all
# tools/ui-preview/*_checks.cjs browser check scripts.
class FeatureMapTest < PhComposerTestCase
  ROOT = File.expand_path("../..", __dir__)
  MAP_PATH = File.join(ROOT, "tools", "ui-preview", "feature_map.json")
  INDEX_PATH = File.join(ROOT, "src", "ph_composer", "html", "index.html")
  HTML_ROOT = File.join(ROOT, "src", "ph_composer", "html")
  CHECKS_GLOB = File.join(ROOT, "tools", "ui-preview", "*_checks.cjs")
  FUZZ_CHECK = "tools/ui-preview/fuzz_checks.cjs"

  def test_feature_map_covers_all_panel_tabs_operations_and_checks
    data = JSON.parse(File.read(MAP_PATH, :encoding => "UTF-8"))
    assert_equal 1, data.fetch("schema_version")

    assert_tabs_match_index(data.fetch("tabs"))
    assert_js_and_ruby_targets_exist(data)
    assert_named_dialogs_mapped(data)
    assert_all_ui_checks_accounted_for(data)
  end

  private

  def assert_named_dialogs_mapped(data)
    mapped = Set.new(data.fetch("dialogs").flat_map { |entry| entry.fetch("js_modules") })
    unmapped = []
    Dir.glob(File.join(HTML_ROOT, "**", "*.js")).sort.each do |file|
      rel = file.delete_prefix("#{HTML_ROOT}/")
      text = File.read(file, :encoding => "UTF-8")
      text.scan(/formDialog\(\s*"([^"]+)"/).flatten.each do |klass|
        next if klass == "phc-confirm-dialog" || klass.start_with?("phc-confirm-dialog ")
        next if mapped.include?(rel)

        unmapped << "#{rel} (#{klass})"
      end
    end
    assert_empty unmapped, "Named formDialog surfaces must be mapped under dialogs in feature_map.json"
  end

  def assert_tabs_match_index(tabs)
    index_html = File.read(INDEX_PATH, :encoding => "UTF-8")
    index_tabs = index_html.scan(/data-tab="([^"]+)"/).flatten.uniq.sort
    map_tabs = tabs.map { |entry| entry.fetch("id") }.sort
    assert_equal index_tabs, map_tabs, "feature_map.json tabs must match data-tab buttons in index.html"
  end

  def assert_js_and_ruby_targets_exist(data)
    discovered = PhComposer::API.discover
    known_features = Set.new(discovered.fetch("features").map { |entry| entry.fetch("id") }) + ["foundation"]
    known_ops = Set.new(
      %w[queries actions view_commands setup_commands file_exports].flat_map do |group|
        discovered.fetch(group).map { |entry| entry.fetch("name") }
      end
    )

    entries = data.fetch("tabs").flat_map { |tab| [tab] + tab.fetch("subtabs", []) } + data.fetch("dialogs")
    entries.each do |entry|
      assert_entry_targets(entry, known_features, known_ops)
    end
  end

  def assert_entry_targets(entry, known_features, known_ops)
    id = entry.fetch("id")
    if entry.key?("page")
      assert File.file?(File.join(ROOT, entry.fetch("page"))), "#{id}: missing page #{entry.fetch("page")}"
    end
    entry.fetch("js_modules").each do |mod|
      path = File.join(HTML_ROOT, mod)
      assert File.file?(path), "#{id}: missing js_module #{mod} (#{path})"
    end
    entry.fetch("ruby_features").each do |feat|
      assert_includes known_features, feat, "#{id}: unknown ruby_feature #{feat}"
    end
    entry.fetch("ruby_operations").each do |op|
      assert_includes known_ops, op, "#{id}: unknown ruby_operation #{op}"
    end
  end

  def assert_all_ui_checks_accounted_for(data)
    referenced = Set.new
    (data.fetch("tabs") + data.fetch("dialogs")).each do |entry|
      entry.fetch("ui_checks").each { |script| referenced.add(script) }
      entry.fetch("subtabs", []).each do |sub|
        sub.fetch("ui_checks").each { |script| referenced.add(script) }
      end
    end
    data.fetch("shared_checks").each { |entry| referenced.add(entry.fetch("path")) }

    referenced.each do |rel_path|
      assert File.file?(File.join(ROOT, rel_path)), "feature_map.json references missing check #{rel_path}"
    end

    on_disk = Dir.glob(CHECKS_GLOB).map { |abs| abs.delete_prefix("#{ROOT}/") }.reject { |p| p == FUZZ_CHECK }.sort
    missing = on_disk - referenced.to_a
    assert_empty missing, "Unmapped ui-preview check(s) missing from feature_map.json: #{missing.join(", ")}"
  end
end
