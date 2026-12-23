# Opaque wall elements: doors and through-wall equipment

DATE: 2026-12-16
STATUS: On hold for Ed's decisions. Research and mockup done 2026-12-22. Nothing below is authorized to build; see [RESEARCH.md](RESEARCH.md)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

A Window Type element can be Opaque: an exterior door, the sleeve or louver of through-wall equipment, or a
panel. It has one U-value and the same installation edges as glazing. It is placed, copied and repeated like
any Window, and exports as its own opaque component, taken out of the host Wall's area.

## Read order

1. [RESEARCH.md](RESEARCH.md): what was found, what Ed is asked. It wins over the files below.
2. [Mockup](mockups/README.md): the choices, clickable.
3. [PRD.md](PRD.md): the job, the screens, the values, the checks.
4. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
5. [PLAN.md](PLAN.md): evidence, record shape, export path, stages, tests and SketchUp rows.

## Stages

| Stage | Where | Scope | State |
| --- | --- | --- | --- |
| OE-U1 | honeybee-ph | An exterior door flag on a Honeybee Door | Merged 2026-12-16, [honeybee_ph#164](https://github.com/PH-Tools/honeybee_ph/pull/164), 1.33.85 |
| OE-U2 | PHX | Read Honeybee Doors as opaque components; write the flag | Held for Ed (OE-Q5): it changes the results of any HBJSON that already holds opaque Doors |
| OE-01 | here | New pins, the Door export section, install edges as thermal bridges | Not started; needs OE-U2 released |
| OE-02 | here | The Opaque element: record, operations, geometry, export rows, checks | Not started; needs OE-01 |
| OE-03 | here | The panel and the user guide | Not started; needs OE-02 |

## Depends on

- Done: [#777](https://github.com/ph-composer/ph-composer-skp/issues/777)
  ([PR #800](https://github.com/ph-composer/ph-composer-skp/pull/800), merged 2026-12-17): a door's sill lies on its
  Wall's bottom edge. OE-01 must use that PR's fit and inset for Doors too.
- [#793](https://github.com/ph-composer/ph-composer-skp/issues/793), place many and move: opaque elements get it
  with no extra work, in either order.

## Owed after the review

No stage is authorized until this table is empty.

| Document | What must be redone | Waits on |
| --- | --- | --- |
| [DECISIONS.md](DECISIONS.md) | Record Ed's answers to OE-Q1 to OE-Q5; replace OE-D1, the PHX half of OE-D3, OE-D4 to OE-D7 and OE-D9 where they change; drop OE-D11 | Ed |
| [PRD.md](PRD.md) | The element, Screens, Checks and Agent access, from the reviewed mockup; remove `zero_g_glazing` | OE-Q1 to OE-Q4 |
| [PLAN.md](PLAN.md) | The record, OE-02 and OE-03; move OE-U2 to PHX 2.x and OE-01 to the pins of that day | OE-Q1 to OE-Q5 |
