# frozen_string_literal: true

require_relative "../test_helper"

# Registry-level performance guardrails for snapshot sections (tracked in #898).
class SnapshotRegistryGuardTest < PhComposerTestCase
  def test_no_duplicate_snapshot_sections
    registry = PhComposer::Registry.current
    sections = registry.panel_sections
    registry.snapshot_sections.each_value do |section|
      next unless section.alias_of

      target = registry.snapshot_sections.fetch(section.alias_of)
      assert_includes sections, target
      assert_equal [target.query, target.params, target.owner], [section.query, section.params, section.owner]
      refute_includes sections, section
    end
    duplicates = sections.group_by { |section| [section.query, section.params] }
                         .values
                         .select { |group| group.size > 1 }
                         .map { |group| group.map(&:name).sort }
                         .sort
    assert_empty duplicates,
                 "duplicate snapshot_section registrations changed; share sections (#898)"
  end

  def test_new_records_inventory_sections_declare_row_field
    registry = PhComposer::Registry.current
    missing = registry.snapshot_sections.values.select do |section|
      query = registry.queries[section.query]
      records_array_query?(query) && section.row_field != "records"
    end.map(&:name).sort

    assert_empty missing, 'records snapshot sections must declare row_field: "records"'
  end

  # A built-in section names what it reads (context/EXTENSIBILITY.md, "Snapshot section work"): its sources, or
  # `:always` for tool, session or machine state. An omitted declaration re-reads on every refresh. Another
  # extension's section may still omit it; registry_test.rb and panel_test.rb keep that legacy path.
  def test_every_built_in_section_declares_its_refresh_dependencies
    undeclared = PhComposer::Registry.current.snapshot_sections.values.reject(&:dependencies).map(&:name).sort

    assert_empty undeclared, "declare dependencies: on each built-in snapshot_section"
  end

  private

  def records_array_query?(query)
    return false unless query && query.result.is_a?(Hash)

    prop = query.result.dig("properties", "records")
    return false unless prop.is_a?(Hash)

    prop["type"] == "array" || (prop["type"].is_a?(Array) && prop["type"].include?("array"))
  end
end
