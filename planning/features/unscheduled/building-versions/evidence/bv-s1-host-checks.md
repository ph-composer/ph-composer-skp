# Building versions: BV-S1 host check results

DATE: 2026-12-12
STATUS: Measured on SketchUp 26.1.188 with no crash: Part 1 through the bridge, Part 2 in one sitting with Ed at
the Mac (2026-12-12). Folded into the host record the same day, after Ed's read
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

Results for [HOST-CHECKS.md](../HOST-CHECKS.md). Raw event logs, snapshots, product projections, drivers and the
running notes (`bv-s1/RESULTS.md`, `bv-s1/steps.md`) are in gitignored `_private/host/building-versions/`.

## Run identity

| Item | Value |
| --- | --- |
| Host | SketchUp 26.1.188, macOS, Ruby 3.2.2 |
| Extension | `ph_composer` 0.2.0a5, installed build `b6cf631786be` from `68610d0f`, all 12 features loaded, development host bridge installed. No `src/` or `tools/hostkit/` change between that commit and the main this stage branched from (`4bd949f3`) |
| Fixtures, unchanged since the spikes and BV-S0 | `baseline.skp` `c9c03361…faf0`; `baseline-root.skp` `e4301854…4ad4`; `bv-s0/medium-v1.skp` `7dba8bc9…8439`; `bv-s0/large-v1.skp` `581b25f1…2b10`; `bv-s0/medium-v2.skp` `14eb8e04…a75c`; `bv-s0/large-v2.skp` `d244cd87…14c3` (sha256) |
| Tools | `tools/spikes/building-versions/`: `spike.rb` (recorder, snapshots, native pair walk), `bv_s1.rb` (the prototypes and the copy-watcher patch), `launch.sh`, `native.sh` |
| Procedure | Every run a fresh SketchUp process on a fresh copy of a fixture (`launch.sh <run> <fixture>`). One action per bridge eval, read in a later eval. Native Undo and menu items pressed through System Events after reading the Edit menu, focus handed back after each. No card, no full-screen control, no screenshot in Part 1 |

## How the readings were taken

The three ways of [HOST-CHECKS](../HOST-CHECKS.md#how-the-readings-are-taken), never mixed:

- **Native readings** on a file holding a version and its copy: persistent ids, record and dictionary digests per
  Group, Window Unit glue and plane, Volume lock, and each adjacency endpoint's stored `zone_path` and
  `entity_path` walked from the root by persistent id (each id must name exactly one entity in the container the
  previous one opens), then the Face reached checked for the endpoint's record id. No product read ran on such a
  file.
- **The copy alone**: the source version erased in one operation, the file saved, reopened in a fresh process,
  then `zones.all`, `zones.faces.all`, `spaces.all` and `windows.units.all`, every page read. Each row is
  projected with every key named `*path`, `*paths`, `revision`, `persistent_id` or `pid` removed, rows sorted,
  and hashed. Make Unique gives the copy's Groups and Faces new persistent ids by design, so paths are left out
  and rows are matched by everything else, record ids included. The same projection of the source file before
  Duplicate is the reference.
- **The copy-watcher patch** (`BuildingVersionsS1.arm_copy_patch`): the session's `container_added` host event
  is dropped when its entity carries the version mark, shares a version's definition, or sits inside a version.
  Every other host event passes. Method only; BV-S2 narrows the watchers to one version.

## The copy-watcher patch, proven on a Ruby copy

| Run | Result | Reading |
| --- | --- | --- |
| Control, no patch, `baseline` | The copy watchers repair the copy | `container_added` for the copy (48992) reached the session; the Zones repair ran one pass (19.1 ms) and the Spaces repair one (3.5 ms), in three further transactions. Afterwards none of the copy's Zone or Face record ids matched the source's: today's build re-ids a Ruby copy of a version, which BV-19 forbids |
| Patch armed, `baseline` | Nothing repairs the copy | `container_added` for 48992 reached the session tap and was dropped (one drop, "version mark"); no repair pass; one transaction (Duplicate's own); every Zone and Face record id equal to the source's |

A first patched run was void: the session tap raised while the recorder was not installed and swallowed every
host event. The tap was fixed and both runs above were made after.

## Check 2, 3 and 13: Duplicate end to end

The prototype ([PLAN](../PLAN.md#duplicate)) in one operation: `Group#copy`; Make Unique at every level, top down,
with the BV-S0 fixture's routine; every dictionary on the source written on the copy, then a new version id, the
source's id as `copied_from`, and the name; each adjacency endpoint on a Face in the copy pointed at the copy's
own Zone and Face, found by Zone and Face record id; the source hidden and locked, the copy shown and unlocked,
and the active id written on the Model. Patch armed.

| Reading | Result | Detail |
| --- | --- | --- |
| Every id kept (BV-19) | Holds | Zone and Face record ids equal to the source's on baseline, medium and large |
| Every nested Group's instance dictionaries | Hold | Each Group and instance below the copy equal to the one at the same depth below the source in name, lock, visibility and every dictionary digest: 8 of 8 (baseline), 771 (medium), 5,121 (large). The Building Group's dictionaries equal the source's but for the mark |
| Face records | Change only in their stored paths | 2 of 12 (baseline), 54 of 180 (medium) and 360 of 1,200 (large) Face records differ, all of them pair Faces, and none once the endpoints' paths are set aside |
| Window Units glued and coplanar | Hold | 2, 360 and 2,400 Units, each glued to a Face in the same container inside the copy, on its plane |
| Space Volumes locked | Hold | 1, 180 and 1,200 Volumes in the copy, all locked |
| Pairs' stored paths walk inside the copy | Hold | 2, 54 and 360 pair Faces: both endpoints walk by persistent id to one Face inside the copy carrying the endpoint's record id; each Face's own endpoint names it. No endpoint missing |
| One Undo step | Holds | Edit read "Undo Spike Duplicate version"; one native Undo removed the copy, showed and unlocked the source and removed the active id; Redo restored it. Same label on large |
| The copy alone reads as its source | Holds (baseline) | Zones 2 rows, Faces with pairs 12, Spaces 1, Units 2: each projection equal to the source's |

Time on BV-S0's one-version files, three fresh runs each, in ms (the Groups made unique and endpoints rewritten
were the same in every run):

| File | Copy | Make Unique | Dictionaries | Paths | Activate | Commit | Total | Groups made unique | Endpoints rewritten |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| baseline | 0.8 | 1.4 | 0.6 | 0.3 | 0.1 | 2.7 | 10.2 | 6 | 4 |
| medium-v1 (30 Zones) | 1.5 to 6.2 | 315 to 328 | 0.9 to 1.0 | 8.7 to 10.4 | 2.6 to 5.6 | 162 to 174 | 498 to 518 | 411 | 108 |
| large-v1 (200 Zones) | 10.3 to 11.0 | 12,936 to 13,320 | 23 to 25 | 157 to 197 | 18 to 20 | 1,236 to 1,279 | 14,410 to 14,826 | 2,721 | 720 |

Make Unique is 90% of the large time, 4.9 ms per Group made unique; the commit is another 9%. Every run settled
within 0.3 s with no repair pass. On large the session is busy for the whole 14.8 s. The medium and large files
carry BV-S0's version records on the Building Group (1 Segment, 1 Segment settings, 10 Ventilators and 1 Hot Water
System on medium), not the spike's 80.

## Check 12: copy the open version

| Case | Result | Reading |
| --- | --- | --- |
| Source open (`active_path` [48987]) | Copies in place; the edit path is left inside the source | Committed in 11 ms; the copy lands at the Model root; every reading as above. The path stays [48987], inside the source now hidden and locked. Undo stack: "Spike Duplicate version", then "Open" |
| Closed first, as its own step | One more Undo entry | Undo stack: "Spike Duplicate version", "Close", "Open" |

## Check 4: Undo after Switch, Duplicate and Delete

Prototypes: Switch hides and locks every other version, shows and unlocks the target and writes the active id in
one operation, then opens it in a separate call; Delete closes the version if it is open, then erases it and
activates the next one in one operation, and refuses the last version. On a file holding a version and its
copy. "Agree" means exactly the marked version is shown and unlocked and every other is hidden and locked.

| Action | After it | After native Undo | After `Sketchup.redo`, then `Sketchup.undo` |
| --- | --- | --- | --- |
| Switch | Agree | "Undo Spike Switch version": agree, the previous version active | Agree, agree |
| Switch, then open | Agree, path in the target | "Undo Open", then "Undo Spike Switch version": agree after each | Not read |
| Duplicate (a third version) | Agree | "Undo Spike Duplicate version": agree, two versions | Agree, agree |
| Delete the open active version | Agree, the other active | "Undo Spike Delete version": agree, the deleted version back and active; the next entry is "Close" | Agree, agree |
| Delete the last version | Refused | | |

## Re-lock rerun (BV-54)

SP-3's last row again on a fresh `baseline` copy, with no save before it: "Spike lock version"; "Spike Open
Version" (unlock, then `active_path = [group]`); `close_active`; a transparent operation writing `locked = true`,
committed. Edit then read "Undo Close". Native Undo: "Close" returned the path into the Group **and left it
unlocked**; "Spike Open Version" left the root with the Group locked; "Spike lock version" unlocked it. The
transparent re-lock joined the Ruby `close_active`'s "Close" entry and was undone with it, as the host record's
"context changes" row says, and not as its "transparent Ruby operation" row says for a Volume left by Escape. A
native Escape in Part 2 gave the same result.

## Check 10: a line group into the Group

A Piping group made at the root by shipping `piping.groups.make` (48994, definition 48995, Edges 48989 and 48992),
then BV-17's route in one operation: `add_instance(definition)` in the Building Group, the instance dictionaries
written, the original erased, the name written. The new placement is 48996 over definition 48995, with the same
Edge ids and equal dictionaries. `piping.groups.all` lists the group at [48987, 48996] with no findings. Edit read
"Undo Spike adopt line group"; one native Undo restored 48994 at the root.

## Check 14: the first Zone

`baseline-root.skp` with its Zones and Space erased, a box Group drawn at the root, then shipping `zones.make`.

| Route | Result |
| --- | --- |
| The Building Group made inside Make Zone's own operation (a wrapper on `ModelOperation.perform`) | `zones.all` reads the Zone at [49017, 48986]: the Building Group 49017 around it, the Zone keeping its persistent id. Edit read "Undo Make Zone"; one Undo removed both, leaving the box at the root |
| A transparent operation right after Make Zone | The same ids and path. Edit still read "Undo Make Zone"; one Undo removed both |

Both routes give one Undo step.

## Check 5: hidden versions and snapping

`medium-v2`, the second version shown with the first, the camera framed on it and fixed, `view.refresh` after
each state, 12 Edge midpoints of the second version projected to the 2048 by 980 viewport, then
`View#inputpoint` and `View#pick_helper` at each.

| Second version | Result |
| --- | --- |
| Shown, unlocked or locked | Identical: every point picks it, and inference finds its vertices, Faces and Edges |
| Hidden, locked or not | Never picked and never inferred; 8 points find nothing, 4 near the seam pick the active version's own geometry |

A lock changes nothing; hiding takes the version out of inference and selection. A first pass without the redraw
after framing was discarded.

## Check 6: PH-Composer one Group deeper

On `baseline`, Zones at [Building, Storey, Zone].

| Command | Result |
| --- | --- |
| Create Space, a second Volume, Mark floor, Space and Volume updates, copy and Make independent, move to the other Zone | The shipping Spaces walkthrough passed every step. Create Space places the Space in the Storey, beside the Zones |
| Place Window | `windows.units.place` on a nested Zone's wall: placed, no findings |
| Piping and Ducting links | `context.open` on the Storey, lines drawn there, `piping.groups.make` and `ducting.groups.make`: each made at [Building, Storey, group] |
| Shading mark | `shading.assign` on a Group inside the Building Group: set |
| Thermal-bridge assignment | `types.create`, `edges.candidates` on a nested Zone, `edges.assign`: assigned |
| Interactive tools (Part 2) | The thermal-bridge edge tool, armed by `edge_tool.choose`: two background clicks on a nested Zone's Edge assigned nothing; one real pointer click assigned the type to that Edge, [Building, Storey, Zone, Edge], in one Undo step, "Assign Thermal Bridge" |

## Scene callback (BV-24)

On the two-version file with three Scenes: "Show Building Version A" and "Show Building Version A copy", each saved
with that version shown (`use_hidden_objects` true), and "No hidden objects" (false).

| Reading | Result |
| --- | --- |
| `FrameChangeObserver#frameChange` on `Pages#selected_page=` | Once per animation frame: 51 calls over the 2 s transition, `from` nil, `percent_done` 0.0 rising to exactly 1.0. With transitions off, one call at 1.0 |
| Native View > Animation > Previous Scene and Next Scene | The same: one call at 1.0 with transitions off |
| `PagesObserver#onContentsModified` | Fires twice on every selection, transitions on or off, though documented only for changes to the pages |
| What a Scene restores | Visibility only, never the lock: after "Show Building Version A" the source was shown but still locked, the copy hidden but unlocked |
| Undo entry for a Scene selection | None |
| Correction at `percent_done` 1.0, transparent | Deferred to a timer, it applied version visibility again and the versions agreed. **It added no Undo entry, but joined the previous one**: one native Undo of that entry reverted the earlier action and the correction together, leaving the Scene's visibility (source shown and locked, copy hidden and unlocked), and no callback ran to correct it again |
| Correction, not transparent | Its own entry, "Undo Spike Scene correction", which clears Redo; Undo restores the Scene's wrong visibility |
| A Scene tab click (Part 2) | The same as `selected_page=`: one `frameChange` at 1.0, two `onContentsModified`; the correction ran and the versions agreed. In a fresh process with nothing on the Undo stack, the transparent correction became its own entry, "Undo Spike Scene correction" |

## Check 16: the corner ticks' cost

`large-v2`, the first version active and the second hidden and locked. The prototype reads the Building Group's
bounds every frame and draws three ticks at each corner of a box 3% larger, with the version's name beside one
corner. Frame time over a 60-frame orbit, each frame forced by `view.refresh`, ticks off and on interleaved:

| Rounds | Off, median and p95 (ms) | On, median and p95 (ms) | Ruby draw, median and p95 (ms) |
| --- | --- | --- | --- |
| 2 | 67.07, 72.05 | 68.56, 71.93 | 0.08, 0.13 |
| 3 | 66.48, 69.98 | 66.31, 70.39 | 0.07, 0.10 |

No measurable cost at 200 Zones. Ed read them on `large-v2` at a three-quarter view (Part 2): clear enough.

## Check 11

Answered on the 2026 floor by SP-2 (BV-55); nothing run.

## Rehearsed for Part 2 (development evals, not native gestures)

- **The native-copy finisher**, on a copy simulated by `add_instance` of the version's definition at the root with
  its instance dictionaries: the arrival was logged with the version's id and a shared definition; the deferred
  pass found two Groups with one id and finished the copy in its own operation ("Spike finish copied version": 7
  Groups made unique, 81 records, 4 endpoints rewritten, hidden and locked, a new id). The patch dropped its
  `container_added`; no repair ran; the readings matched Duplicate's.
- **The open watch** (`InstanceObserver` on each version), driven by `active_path=` and `close_active`: `onOpen`
  and `onClose` logged, and the re-lock on close committed in a transparent operation.

## Part 2: the native gestures

One sitting, 2026-12-12, one access card and one full-screen hold. Each copy gesture ran in a fresh process on a
copy of the two-version file with every prototype armed: the recorder, the copy-watcher patch, the native-copy
finisher, the Scene correction and the open watch. Background clicks landed on the viewport and the Scene tabs;
held drags, the double-click, typing and the edge tool used the hold.

| Gesture | Result | Reading |
| --- | --- | --- |
| Option-Move of the active Building Group: click, move, click; and a held drag (check 15, BV-37) | The copy arrives with every instance dictionary and the name, and the finisher recognises and finishes it | Each copy (49076, 49160) arrived with all three dictionaries and the source's name, over the source's definition. The deferred finisher found two Groups with one version id, made the copy unique (7 Groups), wrote a new id and the records, rewrote 4 endpoints, then hid and locked it. The patch dropped its `container_added`; no repair ran. Readings against the source as Duplicate's: Groups, Units, Volume lock, pairs inside the copy, Face records differing only in paths |
| Undo after Option-Move, finisher in its own operation | Two entries | "Spike finish copied version", then "Copy". Undoing the finish alone left a visible, unfinished copy sharing every id with its source |
| Undo after Option-Move, finisher transparent | One entry | One "Undo Copy" removed the copy and the finish together |
| Copy, then Edit > Paste, click to place | As Option-Move | Copy 49260 arrived with its dictionaries and name, was finished, hidden and locked; one "Undo Paste" removed both (finisher transparent) |
| Option-Move, then "3x" typed (array) | **No array** with the transparent finisher armed | One copy, finished; the Measurements box held nothing after the finisher ran. Control with the finisher off: "3x" made three copies, each carrying the source's version id, and one "Undo Array" removed all three |
| Option-Move, then "20m" typed (distance) | **Ignored** with the transparent finisher armed | The Measurements box stayed empty and the finished copy stayed where it was dropped |
| Native Move (M) of a locked Group, by drag and by click, move, click; then with Option | Nothing moves and nothing is copied | Pressing M with the locked Group selected cleared the selection; it stayed in place and no copy was made. Inference still reached a Face inside it |
| Double-click into the active, unlocked Building Group, then Escape | Opens and closes; the re-lock joins the native "Close" | `onOpen` and `onClose` logged; the transparent re-lock on close committed. "Undo Close" put the path back inside the Group, unlocked; "Undo Open" left the root, and the watch then locked it again on the close that Undo caused, a Ruby write after an Undo |
| Double-click on a locked Building Group | Selects, does not open | Drawn red, selected; no `onOpen`, path unchanged |
| Scene tab click | See the Scene table | |
| The corner ticks on `large-v2` | Ed: clear enough | Three-quarter view of the 200-Zone version |
| The edge tool one Group deeper | See check 6 | |

## Results that change the plan

| Result | HOST-CHECKS row | Then |
| --- | --- | --- |
| The Scene correction cannot be both silent and safe: transparent, it joins the previous Undo entry (or becomes its own on an empty stack), so one Undo takes back the user's last action and the correction together; not transparent, it adds an entry and clears Redo. A Scene also restores visibility only, never the lock | "the correction adds an Undo entry" | BV-24 returns to Ed |
| A native copy arrives with its dictionaries and is recognised, but with the finisher armed a typed array count or distance after the move is lost. The finisher hides and locks the copy, and the Move tool does not act on a locked Group, so the cause is not yet separated; the owed reading is the same gesture with a finisher that does not hide and lock. Finished in its own operation, Undo takes two steps and the first leaves an unfinished copy; transparent, one step | "A native copy arrives without its dictionaries, or cannot be told from its source": not met. BV-37's finish timing is new | BV-37 returns to Ed |
| A double-click does not open a locked Group, so a version locked while closed (lock-while-closed) cannot be entered natively | None (BV-P9 already proposes no lock on the active version) | Recorded for BV-P9 |
| Copying the open version leaves the edit path inside the source, now hidden and locked; closing first costs one Undo entry | None | Recorded for BV-S3's Duplicate |
| Duplicate: every native reading holds and the copy alone reads as its source; large takes 14.8 s, under the 30 s limit Ed set (BV-56); progress is not yet shown | | No change |

## Contradictions with the host record

- **A transparent operation after a close.** The host record's row on a transparent Ruby operation says it joins
  the previous Ruby operation, not SketchUp's Open or Close, and that a Volume re-locked by Spaces after Escape
  stayed locked through "Undo Close". Here a transparent re-lock after a Ruby `close_active` and after a native
  Escape alike joined the "Close" entry: one "Undo Close" reopened the Group unlocked. The row on context changes
  already says a transparent protection joined to a close is undone with it. The Volume reading stands as
  measured; Spaces' own reconciler acts on Undo there, which a plain Group does not have.
- **A transparent operation with nothing before it.** On a fresh Undo stack it became its own named entry.

## Proposed rows for the host record

The spikes' fifteen rows stand as proposed in [host-spikes.md](host-spikes.md#proposed-rows-for-the-host-record).
BV-S1 adds these, all measured on 26.1.188, 2026-12-12:

| Fact | Consequence |
| --- | --- |
| A Ruby `Group#copy` of a Group holding nested Groups, then `make_unique` top down at every level, keeps every nested Group's and instance's dictionaries, name, lock and visibility, keeps Window Units glued and coplanar to the copy's own Faces, and keeps Space Volumes locked. Every Group and Face below the copy gets a new persistent id; record ids are untouched | A scripted copy of a whole building can keep its records, glue and Volume protection; only references by persistent-id path need rewriting |
| Making 2,721 nested Groups unique took 12.9 to 13.3 s on 200 Zones (4.9 ms a Group), and 0.32 s for 411 on 30 Zones; the commit after it 1.2 s and 0.17 s | A copy of a large building costs mostly in Make Unique, and runs in one operation the session waits on |
| A native copy of a Group (Option-Move by click or held drag, Copy and Paste) arrives with its instance dictionaries and its name, over the source's definition | A copy can be told from its source by a record id both carry |
| With a deferred transparent finisher that hides and locks the copy, a typed array count ("3x") or distance ("20m") after a native Option-Move is not applied; with no finisher, "3x" makes three copies. Owed: the same gesture with a finisher that does not hide and lock the copy, which separates the two | Until that reading, finishing a native copy waits until the Move tool has left it |
| A transparent operation committed right after a native gesture joins the gesture's Undo entry ("Copy", "Paste"); one in its own operation is a second entry, undone first | Follow-up work on a native copy that must undo with the copy is transparent |
| A transparent operation after a close (Ruby `close_active` or native Escape) joins the "Close" entry and is undone with it. On an empty Undo stack a transparent operation is an entry of its own | A re-lock on close is undone by "Undo Close"; a protection cannot rely on a transparent write to outlive the Undo of its trigger |
| A double-click on a locked Group selects it and does not open it; the native Move tool, with or without Option, neither moves nor copies a locked Group | A Group locked while closed cannot be entered or moved natively |
| `View#inputpoint` and `View#pick_helper` ignore a hidden Group's geometry; a locked, shown Group is inferred and picked as an unlocked one | Hiding, not locking, keeps the user from snapping to another version |
| Selecting a Scene (tab click, View > Animation, `Pages#selected_page=`) restores hidden flags but never a lock, adds no Undo entry, calls `FrameChangeObserver#frameChange` once per frame with `percent_done` ending at exactly 1.0 (once at 1.0 with transitions off), and calls `PagesObserver#onContentsModified` twice | A Scene change is heard at `percent_done` 1.0; correcting visibility after it either joins the previous Undo entry or adds one |
| The thermal-bridge edge tool, a Ruby tool, assigns from a real pointer click but not from a background (synthetic) click | Background control cannot drive PH-Composer's pointer tools |
| An overlay that reads a Group's bounds every frame and draws 24 lines and a label costs 0.07 to 0.08 ms of Ruby a frame and no measurable frame time at 200 Zones | The corner ticks can read live bounds every frame |
