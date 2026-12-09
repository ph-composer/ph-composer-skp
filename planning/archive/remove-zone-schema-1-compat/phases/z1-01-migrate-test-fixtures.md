# Stage Z1-01: Migrate test fixtures, helpers, and preview data

DATE: 2026-12-09
STATUS: Merged to main
ISSUE: [#724](https://github.com/ph-composer/ph-composer-skp/issues/724)

## Objective

Migrate test helpers, test setup stubs, the 3 remaining legacy extraction fixtures, UI preview fixtures,
and authoring examples to schema-3 managed Zones without modifying `src/` production code.

## Deliverables

1. Planning packet under `planning/features/unscheduled/remove-zone-schema-1-compat/` and active row in `planning/STATUS.md`.
2. Shared deterministic schema-3 Zone seeding helper (`tests/support/managed_zone_fixtures.rb`):
   - Seeds Building Segment records with `Records::Identity.derived("bsg", "name" => name)`, `colour: "#1F7478"`, and `export_identifier: PhComposer::Zones::Options.export_identifier(name)` (preserving `bseg_<sha256(name)[:16]>`).
   - Seeds Level records when `level` is non-nil (`Records::Identity.derived("lvl", "name" => level)`, `colour: "#1F7478"`).
   - Seeds `option_settings` (`SETTINGS_ID`, `default_segment_id`, `source_model_id: Records::Identity.derived("zmo", "model" => model.guid)`) if absent.
   - Builds valid schema-3 Zone records (`schema_version: 3`, `building_segment_id`, `level_id`, `choice_evidence`) and matching schema-3 stamps (`Zones::Schema.stamp(zone)`).
   - Idempotent per Segment/Level name on the target Model.
3. Update `tests/support/box_zone_fixtures.rb`, `tests/support/space_fixtures.rb`, `tests/support/window_record_fixtures.rb`, and Ruby tests that write inline schema-1 Zones solely as test setup. Keep tests that explicitly verify schema-1 / legacy Zone behavior intact until `Z1-02`.
4. Update `tests/phase_one_export_test.rb`, `tests/shading_export_test.rb`, and `tests/thermal_bridge_export_test.rb` to write schema-3 managed Zones, regenerate `make fixtures`, and verify only `tests/fixtures/phase_one/two_zones_extraction.json`, `tests/fixtures/shading/extraction.json`, and `tests/fixtures/thermal_bridges/extraction.json` change (`two_zones.hbjson` and all 16 already-managed extraction fixtures stay untouched).
5. Update `tools/ui-preview/fixtures.js` Zones to schema 3 (`building_segment_id` / `level_id`) with matching `zoneOptions`, and check `tools/examples/authoring/*.rb` for string `building_segment` / `level` passed to `zones.update`.

## Acceptance

- Zero changes in `src/`.
- `make lint panel-manifest-check runtime-check` passes.
- `make ci` and `uv run pytest` pass.
