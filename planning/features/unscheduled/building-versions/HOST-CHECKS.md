# Building versions: BV-S1 host checks

DATE: 2026-12-12
STATUS: Scoped. Awaits Ed's go and his answers to S1-1 and S1-2. Part 2 needs him at the Mac
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

BV-S1 answers in SketchUp what [PLAN.md](PLAN.md) still assumes: the open checks in
[RESEARCH](RESEARCH.md#to-check-in-sketchup), the four native gestures and the Scene check owed by the spikes
([SPIKES](SPIKES.md#outcome)), and the clean rerun of the re-lock reading (BV-54). It changes nothing under
`src/`. It is done, as [PLAN](PLAN.md#stages) says, when each check has an answer in
`context/SKETCHUP_HOST_BEHAVIOR.md`, the spikes' proposed rows included. If Duplicate breaks glue or Volumes,
or takes minutes on the large file, its route returns to Ed before BV-S3 is planned.

## Decisions for Ed

| # | Question | Recommendation |
| --- | --- | --- |
| S1-1 | Check 11, Undo after an explode of the Building Group on SketchUp 2023, needs a 2023 host. This Mac has SketchUp 2022 and 2026. The [2023 floor packet](../sketchup-2023-floor/STATUS.md) is blocked on a 2023 host, and Ed tests on 2026 only (E3, 2026-11-17) | Move check 11 into the 2023 floor packet's acceptance, and close BV-S1 without it. The risk row in PLAN stays. The alternatives are installing 2023 before the sitting, or running the plain-Ruby explode and Undo on 2022, which is below the floor and settles nothing about 2023 |
| S1-2 | Today's copy watchers repair a Ruby copy after its commit. They give it new ids, which BV-19 rules out, and on the large file one repair took 18.7 minutes in BV-S0 | For the Duplicate runs, a spike-only patch drops the `container_added` events for the copy, so the watchers never see it. The product narrows the watchers to one version in BV-S2. The repair's own time stays out of the numbers, as [MEASUREMENT](MEASUREMENT.md#timing-duplicate) already says |

## Part 1: bridge only, no cards

Run through the host bridge in fresh SketchUp processes on copies of the fixtures. It needs Ed's yes, not
his presence. Native Undo is pressed through System Events, which brings SketchUp to the front for about
15 s each time; Ed is told before the first.

| Check | How | Fixture |
| --- | --- | --- |
| 2, 3 and 13: Duplicate end to end | A prototype of [PLAN's](PLAN.md#duplicate) five steps in one operation: copy; make every level unique, reusing the BV-S0 fixture's routine; write the Building Group's dictionaries; rewrite every pair's paths by id; hide and lock the source and write a spike active mark. Each step and the commit timed, with counts of Groups made unique and paths rewritten. Read after the commit: every id kept (BV-19); every nested Group's instance dictionaries; each Window Unit glued, coplanar, with its findings unchanged; each Space Volume locked and protected; every pair resolving in both versions; one Undo step | The spike's `baseline.skp` for the readings. BV-S0's `medium-v1` and `large-v1` (30 and 200 Zones, a storey Group inside the Building Group) for the time, three runs each |
| 12: copy the open version | The same recipe with the source open, then closed first. Read the Undo list | `baseline.skp` |
| 4: Undo after Switch, Duplicate and Delete | Prototypes of Switch (hide and lock one, show and unlock the other, write the mark, then open) and Delete (close, erase, mark the next). After each, native Undo and `Sketchup.undo`: the mark and the hidden and locked Groups must agree | `baseline.skp` with a duplicated version |
| 10: a line group into the Group | The `add_instance` route BV-17 uses for a Zone, on a Piping group linked at the root: place, write the instance dictionaries, erase the original, then write the name. Ids, records and one Undo step | `baseline.skp` |
| 14: the first Zone | Make Zone through the shipping operation, then the Building Group around the new Zone, first in the same operation through a spike wrapper, then as a transparent operation right after. Read the Undo list and the ids | `baseline-root.skp`, its Zones erased |
| Re-lock rerun | SP-3's last row again, without the save that came before it in the spikes: close, transparent re-lock, then native Undo one step at a time | `baseline.skp` |
| 5: hidden versions and snapping | `View#inputpoint` and `View#pick_helper` at screen points over a hidden, locked version's edges: what inference and selection return. BV-S0's redraw times already cover the frame cost | `medium-v2` |
| 6: PH-Composer one Group deeper | Each operation-backed command with a parent path inside the open version: Mark floor, Create Space, Place Window, Piping and Ducting links, Shading mark, thermal-bridge assignment. Interactive tools, such as the edge tool, get one background `app_click` probe; if SketchUp refuses it, they move to Part 2 | `baseline.skp` |
| Scene callback (BV-24) | Which observer reports a Scene change by View > Animation and by `Pages#selected_page=`, among `PagesObserver#onContentsModified`, a frame-change observer (`Pages.add_frame_change_observer`) and
`ViewObserver#onViewChanged`. A prototype correction re-applies version visibility in a transparent operation; read whether it adds an Undo entry | `baseline.skp` with three Scenes |
| 16: overlay cost | A prototype of the corner ticks (BV-43), from `tools/spikes/overlay/`, reading the Building Group's bounds each frame. Frame time against the same view without it | `large-v2` |

## Part 2: Ed at the Mac

One sitting, one access card and one full-screen hold, after Part 1 is done and its prototypes are armed.
The [native acceptance skill](../../../../.agents/skills/ph-composer-native-acceptance/SKILL.md) applies,
and every card-free step runs before the cards. A background click is probed before the hold,
since the double-click and the Scene tab may land without it. About 20 minutes of Ed's time.

| Gesture | Reading |
| --- | --- |
| Native copy of the active Building Group, by Option-Move and by Copy and Paste (check 15, BV-37) | Do the instance dictionaries arrive? Does the prototype finisher recognise the copy (two Groups with one version id), finish it with Duplicate's steps 2 to 4, then hide and lock it? Then an array copy typed after the move ("3x"), and a distance typed after the move |
| Native Move, and Option-Move, of a locked Group | Does the Move tool pick a locked Group at all? |
| Double-click into the Building Group, and Escape out | Lock-while-closed by the native open and close, in place of `active_path` and `close_active` |
| Click on a Scene tab | Does Part 1's Scene callback fire, does the correction hide the inactive version again, and does it add an Undo entry? |
| The corner ticks on the large file | Ed reads them at ordinary zoom (check 16's visual half) |

## Part 3: the record

- `evidence/bv-s1-host-checks.md`: build, SketchUp version, fixture hashes, then one row per reading, as
  [host-spikes.md](evidence/host-spikes.md) has them.
- `context/SKETCHUP_HOST_BEHAVIOR.md`: the spikes' fifteen proposed rows and BV-S1's, each pinned by its
  evidence. The three contradictions the spikes found are settled there: what a native copy carries against
  `Group#copy`, the name-before-erase condition on re-placing a definition, and Undo after a transparent
  operation that follows a Close.
- RESEARCH's check states, PLAN's "not yet measured" list under Duplicate, MEASUREMENT's Duplicate row, and
  STATUS.

## Tools

The recorder in `tools/spikes/building-versions/` (merged in #739) gains the prototypes above, the
copy-watcher patch (S1-2) and timing. It is development only and outside the RBZ. The four P3 findings on
#739 were declined "if the recorder is reused"; BV-S1 reuses it, so they are fixed first:

- `launch.sh` discards a failed `host_bridge.py launch`.
- `snapshot`, `install` and `probe` fail on a ComponentInstance. Make Component and native copies make one.
- `wrap` and `zone_groups` miss `require_fixture_helpers` in a fresh process.
- `native.sh` finds the document window by ".skp" in its title, outside its `try` block.

One PR through `pr-loop`, opened after the runs, holds the tools, the evidence and the host-record rows.

## When a result changes the plan

| Result | Then |
| --- | --- |
| Duplicate loses an id or a dictionary, unglues a Unit, unlocks or unprotects a Volume, or is not one Undo step | Duplicate's route returns to Ed before BV-S3 |
| Duplicate on `large-v1` takes minutes | The same. The time is reported against MEASUREMENT's proposed 30 s, which Ed has not set (BV-31). BV-S0's Ruby copy and make-unique already took 13.4 s for the second large version |
| A native copy arrives without its dictionaries, or cannot be told from its source | BV-37's fallback is the route: the copy is erased with a notice that offers Duplicate. Ed confirms |
| No callback reports a Scene tab change, or the correction adds an Undo entry | BV-24 returns to Ed |
| SketchUp crashes twice on one step | That step stops and is reported |

## Not in BV-S1

- Check 11, if S1-1 is taken.
- The time of Switch and Delete (BV-S3) and of the shared-Type lookup (BV-S5).
- The limits (BV-31). BV-S0's Windows, walk, preflight and panel numbers predate the Windows read fix (#742):
  large-root `units.all` went from about 40 s to 2.0 s
  ([stage 1 on the host](../../../bugs/windows-read-neighbour-cost/README.md#stage-1-on-the-host)). Ed may want those reads measured again before he sets
  limits. That is BV-S0's question, not this stage's.
