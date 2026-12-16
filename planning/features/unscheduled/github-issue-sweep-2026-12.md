# GitHub issue sweep, December 2026

DATE: 2026-12-16
STATUS: Scoped. Queue and rules below; no stage started. Ed's answers to the open questions decide Groups B and C.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: one per row below

The first 27-Zone, 15-unit multifamily model built in PH-Composer 0.2.0a5 produced 34 issues on
2026-12-15 and 2026-12-16 (#765 to #777, #779 to #799). On 2026-12-16 Ed asked for all of them that
can be done without him to run through `implement-loop` and `pr-loop` from one session.

## Rules for this run

- One conductor session, one background subagent per stage, one branch and one PR per issue. Stages run
  one after the other: nearly every one bumps `shell/api.rb` and regenerates the guide and API reference.
- The conductor compacts in place and continues. This file is the state of record: a row changes in the same
  turn as its PR.
- Claude merges every PR once its threads are answered and CI is green, including paths listed under
  "Always require human merge" in `REVIEW.md` (Ed, 2026-12-11). The final report names those PRs.
- Reviewer: `gpt-6.3-astra` through `codex_pr_review.py`, with the script's own fallback chain. Its version
  check exits 2 until Codex 0.178.0 is a day old (2026-12-16, 17:19 EST); the model answered a probe.
- A stage verifies the issue's cause against the code before it changes anything. An issue found wrong or
  already fixed is closed with the evidence.
- Native rows a stage cannot run are recorded under "Host rows owed", not waited on.
- Client files are read only as copies under `_private/`. Issues, PRs, fixtures and this file name no client.
- New defects found on the way become issues. They join the queue only if they block a row in it.
- Every choice made on Ed's behalf goes in "Decisions taken for Ed".

## Group A: Composer only, scope clear from the issue

| Order | Issue | Scope | Priority | State |
| --- | --- | --- | --- | --- |
| A1 | [#777](https://github.com/ph-composer/ph-composer-skp/issues/777) | Opening on its Face's edge stops the export; preflight says ready | P1 | Not started |
| A2 | [#769](https://github.com/ph-composer/ph-composer-skp/issues/769) | Heating coverage above 100%; METr will not calculate | P1 (was P2) | Not started |
| A3 | [#790](https://github.com/ph-composer/ph-composer-skp/issues/790) | Space created at the model root is written and never listed | P1 | Not started |
| A4 | [#779](https://github.com/ph-composer/ph-composer-skp/issues/779) | Number of floors on a Building Segment | P1 (was P2) | Not started |
| A5 | [#795](https://github.com/ph-composer/ph-composer-skp/issues/795) | One floor area for per-area ventilation | P1 (was P2) | Not started |
| A6 | [#770](https://github.com/ph-composer/ph-composer-skp/issues/770) | Dehumidification on the blended heat pump | P2 | Not started |
| A7 | [#787](https://github.com/ph-composer/ph-composer-skp/issues/787) | Solve cuts Faces that are not convex | P1 | Not started |
| A8 | [#788](https://github.com/ph-composer/ph-composer-skp/issues/788) | Solve warns only about real contacts | P2 | Not started |
| A9 | [#789](https://github.com/ph-composer/ph-composer-skp/issues/789) | Scans skip Groups with no PH-Composer records | P2 | Not started |
| A10 | [#783](https://github.com/ph-composer/ph-composer-skp/issues/783) | Hot water fixture flow | P2 | Not started |
| A11 | [#784](https://github.com/ph-composer/ph-composer-skp/issues/784) | Project and team details | P2 | Not started |
| A12 | [#765](https://github.com/ph-composer/ph-composer-skp/issues/765) | Average occupants, non-residential Segment | P2 | Not started |
| A13 | [#793](https://github.com/ph-composer/ph-composer-skp/issues/793) | Place many Windows in one step; move a placed one | P2 | Not started |
| A14 | [#775](https://github.com/ph-composer/ph-composer-skp/issues/775) | Pipe runs named after their Piping group | P3 | Not started |
| A15 | [#799](https://github.com/ph-composer/ph-composer-skp/issues/799) | Small fixes, except the `stale` pairs if they do not reproduce | P3 | Not started |
| A16 | [#794](https://github.com/ph-composer/ph-composer-skp/issues/794) | Zone or Space floor from an outline through the API | P3 | Not started |

## Group B: needs a change in honeybee-ph or PHX first

A merge to `main` in either repository publishes a release to PyPI. Group B starts only with Ed's go for
that. Each fix goes upstream, is released, and then the pins here move (now PHX 1.61.9 and honeybee-ph
1.33.77, behind 1.61.15 and 1.33.80).

| Order | Issue | Upstream part | Priority | State |
| --- | --- | --- | --- | --- |
| B1 | [#774](https://github.com/ph-composer/ph-composer-skp/issues/774) | PHX: distribution follows the trunks | P1 (was P2) | Waits on Ed's go |
| B2 | [#771](https://github.com/ph-composer/ph-composer-skp/issues/771) | honeybee-ph field, PHX writers | P2 | Waits on Ed's go |
| B3 | [#773](https://github.com/ph-composer/ph-composer-skp/issues/773) | Both program lists; METr's saved value must be read first | P2 | Waits on Ed's go |
| B4 | [#772](https://github.com/ph-composer/ph-composer-skp/issues/772) | Heater type that carries a UEF, if none exists | P2 | Waits on Ed's go |
| B5 | [#674](https://github.com/ph-composer/ph-composer-skp/issues/674) | PHX: station name in METr (older issue, same file) | P3 | Waits on Ed's go |

## Group C: new features with design choices

The issue states the need, not the screen or the contract. The default is a PRD and a clickable mockup per
row, then stop. Building them needs Ed's go.

| Order | Issue | What has to be decided | Priority | State |
| --- | --- | --- | --- | --- |
| C1 | [#782](https://github.com/ph-composer/ph-composer-skp/issues/782) | Foundation interface: on the Segment or the Zone; which values are suggested | P1 | Not started |
| C2 | [#781](https://github.com/ph-composer/ph-composer-skp/issues/781) | Phius limits: typed limits first; whether the location table can ship in a public repository | P1 | Not started |
| C3 | [#786](https://github.com/ph-composer/ph-composer-skp/issues/786) | Opaque doors and sleeves: a Window element or a new hosted type | P1 | Not started |
| C4 | [#785](https://github.com/ph-composer/ph-composer-skp/issues/785) | Multifamily lighting and plug loads: inputs, common-area types, export form | P1 | Not started |
| C5 | [#776](https://github.com/ph-composer/ph-composer-skp/issues/776) | PV: on the Segment or a Zone; where capacity goes | P2 | Not started |
| C6 | [#792](https://github.com/ph-composer/ph-composer-skp/issues/792) | Split walls at grade: plane or surface, areaway exemption (feeds C1) | P2 | Not started |
| C7 | [#791](https://github.com/ph-composer/ph-composer-skp/issues/791) | Repeat PH-Navigator imports: how changes are shown and chosen | P2 | Not started |
| C8 | [#796](https://github.com/ph-composer/ph-composer-skp/issues/796) | Window comfort and condensation checks | P3 | Not started |
| C9 | [#798](https://github.com/ph-composer/ph-composer-skp/issues/798) | CAD underlay import and placement | P3 | Not started |

## Group D: waits on an answer from outside

| Issue | Waits on | What can be done now |
| --- | --- | --- |
| [#766](https://github.com/ph-composer/ph-composer-skp/issues/766) | Phius, on shared Faces when both parts are certified | Record what each writer emits |
| [#767](https://github.com/ph-composer/ph-composer-skp/issues/767) | A honeybee-ph or PHX contract for shades per Variant | Design note with `zone-shading.md` |
| [#768](https://github.com/ph-composer/ph-composer-skp/issues/768) | #765, #766 and #767 | Tracking issue |
| [#797](https://github.com/ph-composer/ph-composer-skp/issues/797) | Phius, on the METr input for the seasonal method | The permanent or deciduous marker and the export choice |
| [#780](https://github.com/ph-composer/ph-composer-skp/issues/780) | Its own checklist | Tracking issue; ticked as rows merge |

## Decisions taken for Ed

None yet.

## Host rows owed

None yet.

## Resume

Read this file, then `gh pr list` and `git log origin/main`. Reconcile the first row that is not merged, and
continue from it.
