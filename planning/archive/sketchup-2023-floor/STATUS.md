# SketchUp 2023 floor verification: status

DATE: 2026-09-30
STATUS: Superseded
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: none (local planning draft)

## State

Carried out of Phase 1 as a separate gate on 2026-09-30. Offline Ruby 2.7.2 and Chromium 88
checks pass in `make ci`; no 2023 host run exists.

## Next step

None. Superseded: the floor is SketchUp 2026 (BV-55), where every premise in the PRD was measured or sits below the floor.

## Blockers

None.

## Verification

None on a 2023 host.

## Ledger

| Date | Event |
| --- | --- |
| 2026-09-30 | Packet created from the Phase 1 separate-gate list. |
| 2026-11-17 | Carried from the Climate phase (Ed's answer E3; he tests on SketchUp 2026 only for now): with a second supported version installed, write a preference with `Sketchup.write_default` in one version and read it in the other, and confirm a climate data folder added in one version is listed in the other. See the Climate [PLAN](../phase-04-climate/PLAN.md#deferred-out-of-this-packet). |
| 2026-12-11 | Superseded by BV-55 (Building versions, [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)): the compatibility floor moved to SketchUp 2026 in [#746](https://github.com/ph-composer/ph-composer-skp/issues/746). The carried Climate item, preferences and the settings file across two installed versions, lives in SU27-02 of the [SketchUp 2027 migration](../../features/unscheduled/sketchup-2027-migration/PLAN.md). Archived. |
