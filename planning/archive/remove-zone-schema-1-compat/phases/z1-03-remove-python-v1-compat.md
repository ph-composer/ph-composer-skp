# Stage Z1-03: Remove Python ZoneSection v1 / legacy rows and FaceSection v1

DATE: 2026-12-09
STATUS: Merged to main
ISSUE: [#724](https://github.com/ph-composer/ph-composer-skp/issues/724)

## Objective

Remove Python `ZoneSection` v1 and legacy Zone rows (including `_segment_identifier` SHA-256 fallback)
and `FaceSection` v1 in `src/ph_composer/python/ph_composer_translation/model_sections.py`.

## Deliverables

1. Require `ZoneSection` version 2 and managed `building_segment_id` / `building_segment_export_identifier` in `model_sections.py`; remove `_segment_identifier` fallback and `FaceSection` v1.
2. Update Python tests (`tests/python/test_zone_segment_identity.py`, `tests/python/test_model_sections.py`, and related tests) to remove legacy Zone/Face v1 cases and verify v1 refusals.
3. Update `context/CONTRACTS.md` and refresh `runtime-manifest`.

## Acceptance

- `uv run pytest`, `make ci`, and `make runtime-check` pass.
