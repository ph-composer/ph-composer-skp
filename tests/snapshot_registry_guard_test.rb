# frozen_string_literal: true

require_relative "test_helper"

# Registry-level performance guardrails for snapshot sections (tracked in #898).
# Allowlists record current debt and must shrink — never grow — as follow-up fixes land.
class SnapshotRegistryGuardTest < PhComposerTestCase
  # Intentional or tracked duplicate (query, params) snapshot registrations.
  DUPLICATE_QUERY_ALLOWLIST = [
    %w[ph_composer.zones.faces.faces ph_composer.zones.faces.usage].freeze
  ].freeze

  # Existing snapshot sections whose query returns a top-level "records" array without
  # declaring row_field: "records" for row_splices.
  UNBUNDLED_RECORDS_ALLOWLIST = %w[
    ph_composer.ducting.duct_types
    ph_composer.mechanical.electric_heaters
    ph_composer.mechanical.fans
    ph_composer.mechanical.heat_pumps.indoor_equipment
    ph_composer.mechanical.heat_pumps.indoor_units
    ph_composer.mechanical.heat_pumps.outdoor_equipment
    ph_composer.mechanical.heat_pumps.outdoor_units
    ph_composer.mechanical.hot_water_heaters
    ph_composer.mechanical.hot_water_systems
    ph_composer.mechanical.hot_water_tanks
    ph_composer.mechanical.photovoltaics
    ph_composer.mechanical.pumps
    ph_composer.mechanical.ventilators
    ph_composer.piping.pipe_types
    ph_composer.programs.equipment_sets
    ph_composer.programs.programs
    ph_composer.programs.schedules
    ph_composer.thermal_bridges.types
    ph_composer.windows.frames
    ph_composer.windows.glazings
    ph_composer.windows.psi_install_types
    ph_composer.windows.types
    ph_composer.zones.faces.attached_zone.list
  ].freeze

  def test_no_unallowlisted_duplicate_snapshot_sections
    sections = PhComposer::Registry.current.snapshot_sections.values
    duplicates = sections.group_by { |section| [section.query, section.params] }
                         .values
                         .select { |group| group.size > 1 }
                         .map { |group| group.map(&:name).sort }
                         .sort
    assert_equal DUPLICATE_QUERY_ALLOWLIST, duplicates,
                 "duplicate snapshot_section registrations changed; share sections or update allowlist (#898)"
  end

  def test_new_records_inventory_sections_declare_row_field
    registry = PhComposer::Registry.current
    missing = registry.snapshot_sections.values.select do |section|
      query = registry.queries[section.query]
      records_array_query?(query) && section.row_field != "records"
    end.map(&:name).sort

    added = missing - UNBUNDLED_RECORDS_ALLOWLIST
    resolved = UNBUNDLED_RECORDS_ALLOWLIST - missing
    assert_empty added, "new records snapshot section(s) must declare row_field: \"records\": #{added.join(', ')}"
    assert_empty resolved,
                 "remove fixed section(s) from UNBUNDLED_RECORDS_ALLOWLIST: #{resolved.join(', ')}"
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
