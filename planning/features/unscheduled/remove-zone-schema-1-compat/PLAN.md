# Remove pre-alpha Zone schema 1 and section v1 compatibility: plan

DATE: 2026-12-09
STATUS: In progress
AUTHOR: Ed May, BLDGTYP
ISSUE: [#724](https://github.com/ph-composer/ph-composer-skp/issues/724)

## Scope

### Removed

1. **Test and preview schema-1 Zone setup (`Z1-01`)**:
   - Shared deterministic schema-3 Zone seeding helper (`tests/support/managed_zone_fixtures.rb`).
   - Inline schema-1 Zone records and stamps across shared test helpers and Ruby test files that use Zones as test setup.
   - Legacy Zone rows in the 3 remaining legacy extraction fixtures (`tests/fixtures/phase_one/two_zones_extraction.json`, `tests/fixtures/shading/extraction.json`, `tests/fixtures/thermal_bridges/extraction.json`).
   - Schema-1 Zone fixtures in `tools/ui-preview/fixtures.js` and any `zones.update` string-writer calls in `tools/examples/authoring/*.rb`.
2. **Ruby and JS Zone schema 1 compatibility (`Z1-02`)**:
   - Zone schema 1 storage, stamps, legacy `legacy:` adoption, wholly-legacy Model mode, cross-feature guards in `certification/`, `mechanical/`, `programs/`, `spaces/`, and panel JS v1 branches.
   - `zones.update` string-writer `adapt_values` (`INPUT_VALUES` becomes `MEMBERSHIP_VALUES`; bump `API::MINOR`).
   - `serves.js` copied-Segment grouping fix and dead `LegacyPublication` hook in `tools/hostkit/interaction_probe.rb`.
3. **Python section v1 and legacy Zone rows (`Z1-03`)**:
   - `ZoneSection` v1 and legacy Zone rows (plus `_segment_identifier` SHA-256 fallback) and `FaceSection` v1 in `src/ph_composer/python/ph_composer_translation/model_sections.py`.
   - Corresponding Python legacy tests, `context/CONTRACTS.md`, and `runtime-manifest`.

### Explicitly kept out of scope

- **Zone schema 2** in `src/ph_composer/features/zones/zone/schema.rb` (~15 lines, zero cross-feature bleed): keeps `__test_project__/*.skp` readable and serves as the minimal worked example of upgrading on write.
- **Cross-Model copy/paste Option Adoption**: `copied:` via `choice_evidence` in `options/adoption.rb`, `options/registration.rb`, and `option_dialog.js`.
- **`zones.update_field` option-name resolution**: `Options.existing_name`, actively used by panel `segment_rows.js` and native SketchUp menus.
- **Generic and stable mechanics**: `Options.export_identifier` (`bseg_` prefix), `AttachedZone::STORE` dictionary name, `Mechanical::Serves` `schema_version => 6`, absent `user_data` reading as `{}`, `Zones::Names` stored name fallback, `SiteExport` `true_north_deg` omission when 0, and generic `schema_version` / `Records::Extension.status` / `migrations` mechanics.

## Stage sequence

| Stage | Delivers | Depends on | Done when |
| --- | --- | --- | --- |
| [`Z1-01`](phases/z1-01-migrate-test-fixtures.md) | Planning packet, shared deterministic schema-3 Zone seeding helper, migrated Ruby test stubs/helpers, regenerated 3 extraction fixtures, updated `tools/ui-preview/fixtures.js` and `tools/examples/authoring/*.rb`; zero `src/` edits | `#724` | Only the 3 legacy extraction fixtures change (`two_zones.hbjson` and other 16 fixtures unchanged), `make ci` and `uv run pytest` pass |
| [`Z1-02`](phases/z1-02-remove-ruby-js-v1-compat.md) | Remove Ruby/JS Zone schema 1 compat, `zones.update` `adapt_values`, `serves.js` grouping fix, `LegacyPublication` hook, update `context/CONTRACTS.md`, bump `API::MINOR`, refresh manifests/generated docs | `Z1-01` | All schema-1 Ruby/JS branches and v1-only tests removed, `make ci` and `make runtime-check` pass |
| [`Z1-03`](phases/z1-03-remove-python-v1-compat.md) | Remove `ZoneSection` v1 / legacy rows (`_segment_identifier`) and `FaceSection` v1 in `model_sections.py`, update Python tests, `context/CONTRACTS.md`, refresh `runtime-manifest` | `Z1-02` | `uv run pytest`, `make ci`, and `make runtime-check` pass |
| [`Z1-04`](phases/z1-04-closeout-archive.md) | Run `docs-pass`, verify contract/status docs, archive packet to `planning/archive/remove-zone-schema-1-compat/`, close `#724` | `Z1-03` | `make ci-docs` passes, packet archived, `#724` closed |
