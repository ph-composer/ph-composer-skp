# Opaque wall elements: doors and through-wall equipment

DATE: 2026-12-16
STATUS: Scoped. Five stages; OE-U1 is released, OE-U2 is held for Ed, and the rest wait on it. Ed gave the go for the build on 2026-12-16 ("Build them all"); every choice is in DECISIONS.md for him to veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

A Window Type element can be Opaque: an exterior door, the sleeve or louver of through-wall equipment, or a
panel. It has one U-value and the same installation edges as glazing. It is placed, copied and repeated like
any Window, and exports as its own opaque component, taken out of the host Wall's area.

## Read order

1. [PRD.md](PRD.md): the job, the screens, the values, the checks.
2. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
3. [PLAN.md](PLAN.md): evidence, record shape, export path, stages, tests and SketchUp rows.

## Stages

| Stage | Where | Scope | State |
| --- | --- | --- | --- |
| OE-U1 | honeybee-ph | An exterior door flag on a Honeybee Door | Merged 2026-12-16, [honeybee_ph#164](https://github.com/PH-Tools/honeybee_ph/pull/164), 1.33.85 |
| OE-U2 | PHX | Read Honeybee Doors as opaque components; write the flag | Held for Ed: it changes the results of any HBJSON that already holds opaque Doors |
| OE-01 | here | New pins, the Door export section, install edges as thermal bridges | Not started; needs OE-U2 released |
| OE-02 | here | The Opaque element: record, operations, geometry, export rows, checks | Not started; needs OE-01 |
| OE-03 | here | The panel and the user guide | Not started; needs OE-02 |

## Depends on

- [#777](https://github.com/ph-composer/ph-composer-skp/issues/777)
  ([PR #800](https://github.com/ph-composer/ph-composer-skp/pull/800), held for Ed): a door's sill lies on its
  Wall's bottom edge. OE-01 must use that PR's fit and inset for Doors too, so it goes first.
- [#793](https://github.com/ph-composer/ph-composer-skp/issues/793), place many and move: opaque elements get it
  with no extra work, in either order.
