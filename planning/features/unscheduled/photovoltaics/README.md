# Photovoltaic systems

DATE: 2026-12-16
STATUS: Implemented, waiting on METr. On 2026-12-24 host rows PV01 to PV03 passed and PV04 and PV05 failed ([evidence](../../../native-acceptance/evidence/photovoltaics-2026-12-24.md)) because of five problems in METr v.1.98/2.75. No workaround (PV-D28). The [report for METr's team](metr-report/report.md) is written; resume when they reply. Five stages; PV-U1 and PV-U2 are released, PV-01 and PV-02 are merged ([PR #843](https://github.com/ph-composer/ph-composer-skp/pull/843), [PR #844](https://github.com/ph-composer/ph-composer-skp/pull/844)), and PV-03 is implemented ([PR #846](https://github.com/ph-composer/ph-composer-skp/pull/846)). Ed gave the go for the build on 2026-12-16 ("Build them all"); every choice is in DECISIONS.md for him to veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#776](https://github.com/ph-composer/ph-composer-skp/issues/776)

The Mechanical tab gets a Photovoltaics table. Each array has a capacity in kW, a typed annual production and a
utilization factor, and belongs to one Building Segment. Arrays export once each to HBJSON, and through PHX to METr
and WUFI-Passive.

## Read order

1. [PRD.md](PRD.md): the job, the table, the values, the checks.
2. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
3. [PLAN.md](PLAN.md): evidence, record shapes, export path, stages, tests and SketchUp rows.

## Stages

| Stage | Where | Scope | State |
| --- | --- | --- | --- |
| PV-01 | here | The array record, its Segment, export and checks, on today's pins | Merged: [PR #843](https://github.com/ph-composer/ph-composer-skp/pull/843); PV01 passed |
| PV-02 | here | The Photovoltaics table and the user guide | Merged: [PR #844](https://github.com/ph-composer/ph-composer-skp/pull/844); PV02 and PV03 passed, PV04 failed |
| PV-U1 | honeybee-ph | Location, on-site method and off-site kind on the device; the array size's unit corrected | Merged 2026-12-16, [honeybee_ph#165](https://github.com/PH-Tools/honeybee_ph/pull/165), 1.33.86 |
| PV-U2 | PHX | Read the three, and write them to the right METr keys | Merged 2026-12-17, [PHX#236](https://github.com/PH-Tools/PHX/pull/236), 1.61.23 |
| PV-03 | here | Location and method in the record, table, export and checks | Implemented: [PR #846](https://github.com/ph-composer/ph-composer-skp/pull/846); PV05 failed |

PV-01 and PV-02 close most of #776 without waiting for a release: on-site arrays with a typed factor. PV-03 adds
off-site systems and METr's own utilization calculator.

## Related

- [#773](https://github.com/ph-composer/ph-composer-skp/issues/773), the Phius 2024 programs: PV-03's program
  checks read the program by name, so they cover 2024 once #773 adds it.
- [#764](https://github.com/ph-composer/ph-composer-skp/issues/764), WUFI-Passive export.
