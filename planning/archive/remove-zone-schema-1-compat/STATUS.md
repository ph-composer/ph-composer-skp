# Remove pre-alpha Zone schema 1 and section v1 compatibility: status

DATE: 2026-12-09
STATUS: Complete
AUTHOR: Ed May, BLDGTYP
ISSUE: [#724](https://github.com/ph-composer/ph-composer-skp/issues/724)

## Current state

- Follow-up implementation to the compatibility audit in #690.
- `Z1-01` merged to `main` via [#725](https://github.com/ph-composer/ph-composer-skp/pull/725) with zero `src/` changes.
- `Z1-02` merged to `main` via [#726](https://github.com/ph-composer/ph-composer-skp/pull/726).
- `Z1-03` merged to `main` via [#728](https://github.com/ph-composer/ph-composer-skp/pull/728).
- `Z1-04` complete: `docs-pass` completed, packet archived to `planning/archive/remove-zone-schema-1-compat/`.

## Kept vs. removed boundary

- **Removed across `Z1-01`–`Z1-03`**: schema-1 Zone setup in tests/fixtures/UI-preview, Zone schema 1 storage/stamps/`legacy:` adoption/wholly-legacy Model mode, cross-feature v1 guards, panel JS v1 branches, `zones.update` `adapt_values`, dead `LegacyPublication` hook in `tools/hostkit/interaction_probe.rb`, and Python `ZoneSection` v1 / legacy rows (`_segment_identifier`) + `FaceSection` v1.
- **Explicitly kept**: Zone schema 2 (for `__test_project__/*.skp` and upgrade-on-write example), cross-Model `copied:` adoption, `zones.update_field` name resolution (`Options.existing_name`), `Options.export_identifier` (`bseg_` prefix), `AttachedZone::STORE`, `Mechanical::Serves` `schema_version => 6`, absent `user_data` reading as `{}`, `Zones::Names` stored name fallback, `SiteExport` `true_north_deg` omission when 0, and generic `schema_version` / `Records::Extension.status` / `migrations` mechanics.

## Stages

| Stage | State | PR / Issue | Notes |
| --- | --- | --- | --- |
| [`Z1-01`](phases/z1-01-migrate-test-fixtures.md) | Merged to main | [#725](https://github.com/ph-composer/ph-composer-skp/pull/725) | Branch `refactor/remove-zone-schema-1-z1-01`. Added `tests/support/managed_zone_fixtures.rb` (with occupied-ID collision guard); migrated `box_zone_fixtures.rb`, `space_fixtures.rb`, `window_record_fixtures.rb`, Ruby test suites including `zone_payload_references_test.rb`, 3 export golden owners, Python tests (`program_free.py` `without_segments` + 7 test modules using literal `bseg_` export IDs), `tools/ui-preview/fixtures.js`, `tools/ui-preview/column_filter_checks.cjs`, and `tools/examples/authoring/corrections_walkthrough.rb`. Regenerated `two_zones_extraction.json`, `shading/extraction.json`, `thermal_bridges/extraction.json` (`two_zones.hbjson` and all 16 other extraction goldens unchanged). `make ci` and browser checks (`zone_options_checks.cjs`, `segment_rows_checks.cjs`, `column_filter_checks.cjs`, `preview_checks.cjs`) passed. |
| [`Z1-02`](phases/z1-02-remove-ruby-js-v1-compat.md) | Merged to main | [#726](https://github.com/ph-composer/ph-composer-skp/pull/726) | Branch `refactor/remove-zone-schema-1-z1-02`. Removed Zone schema 1 storage/stamps/`legacy:` adoption/wholly-legacy Model mode/`adapt_values`, cross-feature v1 guards, panel JS v1 branches, and `LegacyPublication` in `tools/hostkit/interaction_probe.rb`; upgraded restored member stamps to schema 3 in `MakeZoneStep`; fixed `serves.js` copied-Segment grouping via `building_segment_source` (`tests/mechanical_serves_test.js`, `tests/mechanical_serves_test.rb`), foreign display resolution on ID collision (`options/definitions.rb`), and Window Schedule `display.level` (`tests/window_schedule_test.js`); updated `tools/spikes/zone-field-options/native.rb`; bumped `API::MINOR` to 124; updated `context/CONTRACTS.md`, `context/EXTENSIBILITY.md`, `docs/API_QUICKSTART.md`, and `docs/AGENT_GUIDE.md`; refreshed `docs/API_REFERENCE.md`, `src/ph_composer/agent_access/guide.md`, and `src/ph_composer/vendor/manifest.json`. `make ci` (Ruby 3806 runs / 53522 assertions / 1 skip, JS 201 pass, Python 548 passed / 1 skipped, hostkit 68 runs, RBZ 902 files) and Playwright checks (`windows`, `mechanical`, `zone_options`, `segment_rows`, `preview`) passed. |
| [`Z1-03`](phases/z1-03-remove-python-v1-compat.md) | Merged to main | [#728](https://github.com/ph-composer/ph-composer-skp/pull/728) | Branch `refactor/remove-zone-schema-1-z1-03`. Restricted `FaceSection.versions` and `ZoneSection.versions` to `{2}` in `src/ph_composer/python/ph_composer_translation/model_sections.py`; made `ZoneRecord.building_segment_id` and `building_segment_export_identifier` required and validated unconditionally in `ZoneSection.read`; keyed `ZoneSection.attach` and `_segment_identity` directly on `building_segment_id`; removed `_segment_identifier` and unused `hashlib` import. Updated `tests/python/test_zone_segment_identity.py`, `tests/python/test_window_sections.py`, `tools/examples/phase_one/translate_two_zones.py`, `context/CONTRACTS.md`, and `src/ph_composer/vendor/manifest.json`. `make ci` (Ruby 3806 runs / 53522 assertions / 1 skip, JS 201 pass, Python 548 passed / 1 skipped, hostkit 68 runs, Runtime 245 assets / 9 wheels, RBZ 902 files) and `make phase-one-proof` passed. |
| [`Z1-04`](phases/z1-04-closeout-archive.md) | Complete | [#724](https://github.com/ph-composer/ph-composer-skp/issues/724) | Ran `docs-pass` across `context/`, `docs/`, `planning/`, and `src/` comments; updated stale schema-v1 fallback prose in `context/TECH_STACK.md` and `src/ph_composer/features/zones/zone/names.rb`; archived packet to `planning/archive/remove-zone-schema-1-compat/`; updated `planning/STATUS.md` and `planning/archive/README.md`. |

## Closure

- **Verification across `Z1-01`–`Z1-04`**:
  - `Z1-01` ([#725](https://github.com/ph-composer/ph-composer-skp/pull/725)): `make ci` and browser checks (`zone_options_checks.cjs`, `segment_rows_checks.cjs`, `column_filter_checks.cjs`, `preview_checks.cjs`).
  - `Z1-02` ([#726](https://github.com/ph-composer/ph-composer-skp/pull/726)): `make ci` and Playwright checks (`windows`, `mechanical`, `zone_options`, `segment_rows`, `preview`).
  - `Z1-03` ([#728](https://github.com/ph-composer/ph-composer-skp/pull/728)): `make ci` and `make phase-one-proof`.
  - `Z1-04`: `make lint panel-manifest-check runtime-check`, `make ci-docs`, and `make ci` (Ruby 3806 runs / 53522 assertions / 1 skip, JS 201 pass, Python 548 passed / 1 skipped, hostkit 68 runs, Runtime 245 assets / 9 wheels, RBZ 902 files).
- **Residual notes**:
  - Zone schema 2 in `src/ph_composer/features/zones/zone/schema.rb` remains readable so `__test_project__/*.skp` stays readable and serves as the minimal upgrade-on-write example; native SketchUp verification of schema-2 upgrade-on-write remains a host gate outside offline CI.
  - Historical `planning/native-acceptance/cases.json` evidence (including `AW01` and `AW05R`) is left untouched as observed past results; if `AW01` or `AW05R` are rerun on current `main`, their setup uses schema-3 managed Zones rather than schema-1 legacy Zone records.
