# Building versions: BV-S1 host checks

DATE: 2026-12-12
STATUS: Done 2026-12-12 ([results](evidence/bv-s1-host-checks.md)). BV-24 (BV-57) and BV-37 (BV-58) settled 2026-12-12
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

BV-S1 answers in SketchUp what [PLAN.md](PLAN.md) still assumes: the open checks in
[RESEARCH](RESEARCH.md#to-check-in-sketchup), the four native gestures and the Scene check owed by the spikes
([SPIKES](SPIKES.md#outcome)), and the clean rerun of the re-lock reading (BV-54). It changes nothing under
`src/`. It is done, as [PLAN](PLAN.md#stages) says, when each check has an answer in
`context/SKETCHUP_HOST_BEHAVIOR.md`, the spikes' proposed rows included. If Duplicate breaks glue or Volumes,
or takes minutes on the large file, its route returns to Ed before BV-S3 is planned.

## Check 11 and the floor

**Answered by BV-55** ([DECISIONS](DECISIONS.md#decided-by-ed-for-bv-s1-2026-12-12)): the compatibility floor moves to
SketchUp 2026, so check 11 is answered by SP-2's explode and Undo rows on 26.1.188 and BV-S1 runs nothing
more for it. The question as it was put:

**BV-Q16**. Check 11, Undo after an explode of the Building Group on
SketchUp 2023, needs a 2023 host. This Mac has SketchUp 2022 and 2026, the
[2023 floor packet](../../../archive/sketchup-2023-floor/STATUS.md) is blocked on a 2023 host, and Ed tests on 2026 only
(E3, 2026-11-17). Recommended: move check 11 into the 2023 floor packet's acceptance and close BV-S1
without it; PLAN's risk row stays. The alternatives are installing 2023 before the sitting, or running the
plain-Ruby explode and Undo on 2022, which is below the floor and settles nothing about 2023.

## How the readings are taken

Today's build treats every id as unique in the file, and BV-S2 is what narrows that to one version. A
prototype Duplicate keeps every id (BV-19), so a file holding the source and its copy reads wrong through
today's product for reasons that are not Duplicate's:

- Zone, Face and adjacency lookups refuse `target.ambiguous` when an id occurs twice
  (`features/zones/zone/occurrences.rb`, `features/zones/adjacency/adjacency.rb`).
- The copy watchers re-id a new Group after its commit (`container_added`); on the large file one such
  repair took 18.7 minutes in BV-S0.
- Every mutating Windows action repairs copied identities first (`Mutation.prepare`).

So the checks below read in three ways, and never mix them:

1. **Native readings** on the file holding both versions: persistent ids, records read from the
   dictionaries, glue, coplanarity, lock state, and each stored path walked by persistent id inside the copy.
   No product read or product action runs on that file.
2. **Product reads on the copy alone**: in a fresh process, a copy of the file with the source version
   erased in one operation, then `zones.all`, `faces.all` with its pairs, `spaces.all` and `units.all`
   hashed against the same reads of the source file before Duplicate.
3. **A spike-only patch** drops the `container_added` events for a copy, so the watchers never see it. It
   covers the Ruby copy in Part 1 and the native copy in Part 2, and is proven on a Ruby copy in Part 1
   before any card is raised. This is method, not product: BV-S2 narrows the watchers to one version.
   The repair's own time stays out of the numbers, as [MEASUREMENT](MEASUREMENT.md#timing-duplicate) says.

## Part 1: bridge only, no cards

Run through the host bridge in fresh SketchUp processes on copies of the fixtures. It needs Ed's yes, not
his presence. Native Undo is pressed through System Events, which brings SketchUp to the front for about
15 s each time; Ed is told before the first.

| Check | How | Fixture |
| --- | --- | --- |
| 2, 3 and 13: Duplicate end to end | A prototype of [PLAN's](PLAN.md#duplicate) five steps in one operation: copy; make every level unique, reusing the BV-S0 fixture's routine; write the Building Group's dictionaries; rewrite every pair's paths by id; hide and lock the source and write a spike active mark. Each step and the commit timed, with counts of Groups made unique and paths rewritten. Native readings after the commit: every id kept (BV-19); every nested Group's instance dictionaries; each Window Unit glued and coplanar; each Space Volume locked; each pair's stored paths walking to its two Faces inside the copy; one Undo step. Then the product reads on the copy alone, which must equal the source's | The spike's `baseline.skp` for the readings. BV-S0's `medium-v1` and `large-v1` (30 and 200 Zones, a storey Group inside the Building Group) for the time, three runs each |
| 12: copy the open version | The same recipe with the source open, then closed first. Read the Undo list | `baseline.skp` |
| 4: Undo after Switch, Duplicate and Delete | Prototypes of Switch (hide and lock one, show and unlock the other, write the mark, then open) and Delete (close, erase, mark the next). After each, native Undo and `Sketchup.undo`: the mark and the hidden and locked Groups must agree | `baseline.skp` with a duplicated version |
| 10: a line group into the Group | The `add_instance` route BV-17 uses for a Zone, on a Piping group linked at the root: place, write the instance dictionaries, erase the original, then write the name. Ids, records and one Undo step | `baseline.skp` |
| 14: the first Zone | Make Zone through the shipping operation, then the Building Group around the new Zone, first in the same operation through a spike wrapper, then as a transparent operation right after. Read the Undo list and the ids | `baseline-root.skp`, its Zones erased |
| Re-lock rerun | SP-3's last row again, without the save that came before it in the spikes: close, transparent re-lock, then native Undo one step at a time | `baseline.skp` |
| 5: hidden versions and snapping | `View#inputpoint` and `View#pick_helper` at screen points over a hidden, locked version's edges: what inference and selection return. BV-S0's redraw times already cover the frame cost | `medium-v2` |
| 6: PH-Composer one Group deeper | Each operation-backed command with a parent path inside the open version: Mark floor, Create Space, Place Window, Piping and Ducting links, Shading mark, thermal-bridge assignment. Interactive tools, such as the edge tool, get one background `app_click` probe; if SketchUp refuses it, they move to Part 2 | `baseline.skp` |
| Scene callback (BV-24) | The API documents one callback for a Scene change: `FrameChangeObserver#frameChange(from, to, percent_done)`, registered with `Pages.add_frame_change_observer` and called once per animation frame; `PagesObserver#onContentsModified` is documented only for changes to the pages (both read 2026-12-12 on ruby.sketchup.com). Record both for View > Animation and `Pages#selected_page=`, and whether `percent_done` reaches 1.0 with transitions off. A prototype correction at the last frame re-applies version visibility in a transparent operation; read whether it adds an Undo entry | `baseline.skp` with three Scenes |
| 16: overlay cost | A prototype of the corner ticks (BV-43), from `tools/spikes/overlay/`, reading the Building Group's bounds each frame. Frame time against the same view without it | `large-v2` |

## Part 2: Ed at the Mac

One sitting, one access card and one full-screen hold, after Part 1 is done and its prototypes are armed.
The [native acceptance skill](../../../../.agents/skills/ph-composer-native-acceptance/SKILL.md) applies,
and every card-free step runs before the cards. A background click is probed before the hold,
since the double-click and the Scene tab may land without it. About 20 minutes of Ed's time.

| Gesture | Reading |
| --- | --- |
| Native copy of the active Building Group, by Option-Move and by Copy and Paste (check 15, BV-37), with the watcher patch armed | Do the instance dictionaries arrive? Does the prototype finisher recognise the copy (two Groups with one version id), finish it with Duplicate's steps 2 to 4, then hide and lock it? Then an array copy typed after the move ("3x"), and a distance typed after the move |
| Native Move, and Option-Move, of a locked Group | Does the Move tool pick a locked Group at all? |
| Double-click into the Building Group, and Escape out | Lock-while-closed by the native open and close, in place of `active_path` and `close_active` |
| Click on a Scene tab | Does Part 1's Scene callback fire, does the correction hide the inactive version again, and does it add an Undo entry? |
| The corner ticks on the large file | Ed reads them at ordinary zoom (check 16's visual half) |

## Part 3: the record

- `evidence/bv-s1-host-checks.md`: build, SketchUp version, fixture hashes, then one row per reading, as
  [host-spikes.md](evidence/host-spikes.md) has them.
- `context/SKETCHUP_HOST_BEHAVIOR.md`: the spikes' fifteen proposed rows and BV-S1's, after Ed has read
  them, as SPIKES says. The record changes with the test stub, so each row is either pinned by a stub change
  and a test, or by its evidence alone. The three contradictions the spikes found need the stub: `Group#copy`
  carries no dictionaries and leaves nested definitions shared; `Group#name=` on a Group whose definition has
  two instances makes it unique, which the stub's `name=` does not; and Undo after a transparent operation
  that follows a Close. That PR gates with `make ci`.
- RESEARCH's check states, PLAN's "not yet measured" list under Duplicate, MEASUREMENT's Duplicate row, and
  STATUS.

## Tools

The recorder in `tools/spikes/building-versions/` (merged in #739) gains the prototypes above, the
copy-watcher patch and timing. It is development only and outside the RBZ. The four P3 findings on
#739 were declined "if the recorder is reused"; BV-S1 reuses it, so they are fixed first:

- `launch.sh` discards a failed `host_bridge.py launch`.
- `snapshot`, `install` and `probe` fail on a ComponentInstance. Make Component and native copies make one.
- `wrap` and `zone_groups` miss `require_fixture_helpers` in a fresh process.
- `native.sh` finds the document window by ".skp" in its title, outside its `try` block.

One PR through `pr-loop`, opened after the runs and after Ed has read the rows, holds the tools, the
evidence, the host-record rows and the stub changes.

## When a result changes the plan

| Result | Then |
| --- | --- |
| A native reading after Duplicate fails (an id or a dictionary lost, a Unit unglued, a Volume unlocked, a stored path not walking inside the copy, more than one Undo step), or the copy alone reads differently from its source | Duplicate's route returns to Ed before BV-S3 |
| Duplicate on `large-v1` takes minutes | The same. The time is reported against MEASUREMENT's proposed 30 s, which Ed has not set (BV-31). BV-S0's Ruby copy and make-unique already took 13.4 s for the second large version |
| A native copy arrives without its dictionaries, or cannot be told from its source | BV-37's fallback is the route: the copy is erased with a notice that offers Duplicate. Ed confirms |
| No callback reports a Scene tab change, or the correction adds an Undo entry | BV-24 returns to Ed |
| SketchUp crashes twice on one step | That step stops and is reported |

## Not in BV-S1

- Check 11: answered on the 2026 floor by SP-2 (BV-55).
- Moving the floor through the rest of the repository (BV-55).
- The time of Switch and Delete (BV-S3) and of the shared-Type lookup (BV-S5).
- The limits (BV-31). BV-S0's Windows, walk, preflight and panel numbers predate the Windows read fix (#742):
  large-root `units.all` went from about 40 s to 2.0 s
  ([stage 1 on the host](../../../archive/windows-read-neighbour-cost/README.md#stage-1-on-the-host)). Ed may want those reads measured again before he sets
  limits. That is BV-S0's question, not this stage's.
