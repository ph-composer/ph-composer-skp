# Multifamily lighting and plug loads

DATE: 2026-12-16
STATUS: In progress. MF-01 and MF-02 built; MF-03 not started. Ed gave the go for the build on 2026-12-16 ("Build them all"); every choice is in DECISIONS.md for him to veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#785](https://github.com/ph-composer/ph-composer-skp/issues/785)

A residential Building Segment with more than one dwelling unit exports its lighting and plug loads the way Phius
asks: one user-defined annual load each for interior lighting, exterior lighting and plug loads. PH-Composer works
them out from Dwellings, Spaces and a common-area type per Space. The user can type over any of them, and gets the
list of values to type into the Phius workbook, which is still what they submit.

## Read order

1. [PRD.md](PRD.md): the job, what is calculated and what is typed, the screens, the workbook list, the checks.
2. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
3. [PLAN.md](PLAN.md): evidence, record shapes, export path, stages, tests and SketchUp rows.

## Stages

| Stage | Where | Scope | State |
| --- | --- | --- | --- |
| MF-01 | here | Records, the calculation, common-area types, reads, the private workbook test | [PR #838](https://github.com/ph-composer/ph-composer-skp/pull/838); host row MF01 owed |
| MF-02 | here | The export switch, the checks and the report | [PR #840](https://github.com/ph-composer/ph-composer-skp/pull/840); host row MF06 owed |
| MF-03 | here | The settings section, the Common areas view and the user guide | Not started; needs MF-02 |

No change is needed in honeybee-ph or PHX.

## Related

- [#782](../foundation-interface/README.md), foundation interface: FI-03 and MF-03 both need a settings section
  that can receive the answer to a read. Whichever is built first adds it.
- [#765](https://github.com/ph-composer/ph-composer-skp/issues/765), average occupants in a non-residential Segment:
  separate. This feature is for residential Segments only.
