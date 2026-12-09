# Remove pre-alpha Zone schema 1 and section v1 compatibility: status

DATE: 2026-12-09
STATUS: In progress
AUTHOR: Ed May, BLDGTYP
ISSUE: [#724](https://github.com/ph-composer/ph-composer-skp/issues/724)

## Current state

- Follow-up implementation to the compatibility audit in #690.
- `Z1-01` is `Implemented on branch` (`refactor/remove-zone-schema-1-z1-01`) with zero `src/` changes.

## Kept vs. removed boundary

- **Removed across `Z1-01`–`Z1-03`**: schema-1 Zone setup in tests/fixtures/UI-preview, Zone schema 1 storage/stamps/`legacy:` adoption/wholly-legacy Model mode, cross-feature v1 guards, panel JS v1 branches, `zones.update` `adapt_values`, dead `LegacyPublication` hook in `tools/hostkit/interaction_probe.rb`, and Python `ZoneSection` v1 / legacy rows (`_segment_identifier`) + `FaceSection` v1.
- **Explicitly kept**: Zone schema 2 (for `__test_project__/*.skp` and upgrade-on-write example), cross-Model `copied:` adoption, `zones.update_field` name resolution (`Options.existing_name`), `Options.export_identifier` (`bseg_` prefix), `AttachedZone::STORE`, `Mechanical::Serves` `schema_version => 6`, absent `user_data` reading as `{}`, `Zones::Names` stored name fallback, `SiteExport` `true_north_deg` omission when 0, and generic `schema_version` / `Records::Extension.status` / `migrations` mechanics.

## Stages

| Stage | State | PR / Issue | Notes |
| --- | --- | --- | --- |
| [`Z1-01`](phases/z1-01-migrate-test-fixtures.md) | Implemented on branch | [#724](https://github.com/ph-composer/ph-composer-skp/issues/724) | Branch `refactor/remove-zone-schema-1-z1-01`. Added `tests/support/managed_zone_fixtures.rb`; migrated `box_zone_fixtures.rb`, `space_fixtures.rb`, `window_record_fixtures.rb`, ~35 Ruby test files, 3 export golden owners, Python tests (`program_free.py` `without_segments` + 6 test modules), `tools/ui-preview/fixtures.js`, `tools/ui-preview/column_filter_checks.cjs`, and `tools/examples/authoring/corrections_walkthrough.rb`. Regenerated `two_zones_extraction.json`, `shading/extraction.json`, `thermal_bridges/extraction.json` (`two_zones.hbjson` and all 16 other extraction goldens unchanged). `make ci`: Ruby 3805 runs (0 failures, 0 errors, 1 skip), JS 198 tests pass, Python `uv run pytest` 548 passed / 1 skipped, `Fixtures up to date`, `RBZ verified: 902 files`. Browser checks (`zone_options_checks.cjs`, `segment_rows_checks.cjs`, `column_filter_checks.cjs`, `preview_checks.cjs`) passed. |
| [`Z1-02`](phases/z1-02-remove-ruby-js-v1-compat.md) | Scoped | [#724](https://github.com/ph-composer/ph-composer-skp/issues/724) | Depends on `Z1-01` |
| [`Z1-03`](phases/z1-03-remove-python-v1-compat.md) | Scoped | [#724](https://github.com/ph-composer/ph-composer-skp/issues/724) | Depends on `Z1-02` |
| [`Z1-04`](phases/z1-04-closeout-archive.md) | Scoped | [#724](https://github.com/ph-composer/ph-composer-skp/issues/724) | Depends on `Z1-03` |
