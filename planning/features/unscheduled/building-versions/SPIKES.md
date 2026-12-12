# Building versions: host spikes

DATE: 2026-12-11
STATUS: Run 2026-12-11 on SketchUp 26.1.188 with no crash. Results are in [evidence/host-spikes.md](evidence/host-spikes.md). The four owed native gestures ran in BV-S1's sitting on 2026-12-12 ([results](evidence/bv-s1-host-checks.md#part-2-the-native-gestures))
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

BV-18 stores a version's records on its Building Group. It is final when SP-1 and SP-2 pass. SP-3 and
SP-4 settle the lock, the explode protection and the open part of BV-13. All four run first, in one
sitting. The other checks in
[RESEARCH.md](RESEARCH.md#to-check-in-sketchup) stay in BV-S1.

## Outcome

| Spike | Answer |
| --- | --- |
| SP-1 | The record store works on a Group through Undo, Redo, save and reopen. Make Unique keeps the records; Make Component moves them to the new ComponentInstance. Ruby `Group#copy` carries none. A record write on a root Group raises no entity callback and costs the same as one on the Model |
| SP-2 | `onExplode` fires for a Group, last, and a delete raises none. The Group is unreadable in every callback. Child Groups, Faces, records below the Group and glue survive an explode; stored paths through it do not. Undo restores everything after a native or Ruby explode. A rebuild from a kept copy works |
| SP-3 | A lock disables native Explode, Delete, Cut, Copy, Hide and Edit Group. Ruby writes and edits pass through it. Lock-while-closed opens and closes, but its Undo entries differ from the host record's |
| SP-4 | An emptied Group goes at commit, or at close if emptied while open. Both guide placeholders die to Edit > Delete Guides. Grouping root Zones and adopting a root Zone both keep ids, records and glue. A Scene shows a hidden version again |

Owed, each needing a held drag, a double-click or the clipboard: a native copy of the Building Group,
read also as an array copy and with a distance typed after the move, since BV-37 finishes the copy as a
version right after the gesture; a native Move of a locked Group; a double-click into the Group and Escape out; a click on a Scene tab.

## What is known before running

Read from the [host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md) (26.1.188) and from a
search of the SketchUp forum on 2026-12-11.

| Fact | Source |
| --- | --- |
| A Group's dictionaries are on the instance, and a copy carries them | Host record, "A Group's attribute dictionaries live on the Group" and "Copying a Group" |
| Exploding a Group removes the Group and its dictionary; its Faces keep their own | Host record, "Explode of a Group" |
| A Group left empty is deleted when its operation commits | Host record, "A Group made empty in an operation" |
| The API documents no callback before an erase or explode and no way to refuse one. Every observer callback returns nil, and a transaction's events are queued and fired after it commits, `onTransactionStart` included | [ModelObserver](https://ruby.sketchup.com/Sketchup/ModelObserver.html), [EntityObserver](https://ruby.sketchup.com/Sketchup/EntityObserver.html), [EntitiesObserver](https://ruby.sketchup.com/Sketchup/EntitiesObserver.html), read 2026-12-11 |
| `ModelObserver#onExplode(model)` fires when a component is exploded. It names no entity, and the page does not say whether it fires for a Group | Same ModelObserver page |
| An `InstanceObserver` can be attached to a Group: `onOpen` and `onClose` report the user entering and leaving it | [InstanceObserver](https://ruby.sketchup.com/Sketchup/InstanceObserver.html) |
| Changing the Model inside an observer callback can crash or corrupt it, so any response is deferred | Same ModelObserver page |
| Undo after a Ruby `Group#explode` of a Group at the Model root crashed SketchUp 2023 and 2024. Users report no crash on 2025.0.2 | [Forum thread](https://forums.sketchup.com/t/after-exploding-a-group-at-the-root-context-undo-causes-a-bugsplat/268302). A manual explode did not crash in that thread |
| Since SketchUp 2017, Faces released by an explode are new entities with new persistent ids. Nested Groups are not covered | [Forum thread](https://forums.sketchup.com/t/since-su2017-exploding-a-group-replaces-all-entities/36102) |
| Spaces already protects a Volume this way: it is locked while closed, **Unprotect Volume** opens it, and Spaces locks it again in a transparent operation when the user leaves | Host record, "A transparent Ruby operation" |

## How they run

- **One sitting, one launch.** A subagent runs all four through the host bridge from the conductor
  session. Ed is at the Mac with the screen unlocked, and is told before SketchUp comes to the front.
- **Script.** `tools/spikes/building-versions/spike.rb`, development only, in the shape of
  `tools/spikes/copied-zone-independence/spike.rb`: a recorder that installs observers and reports the
  callbacks since the last report. Prototype steps are throwaway and name no shipping module they would
  have to change.
- **Fixture.** Built by the script on a blank Model and saved under gitignored
  `_private/host/building-versions/`. One root Group holding a storey Group with two Zones (classified
  Faces, one solved pair, two hosted Window Units, one Space) and a Piping group. On the root Group, the
  dictionaries the record store would write: 20 Building Segments and 60 equipment records.
- **Native and Ruby routes.** Explode, Delete and copy are each tried both ways, since the callbacks can
  differ. Native commands are pressed through System Events after reading the menu, never guessed by
  name. A step that needs a held drag, a double-click or a context menu is left for the conductor and
  listed as not run.
- **Reading.** State is read in a call of its own after each action, as the
  [host kit](../../../../tools/hostkit/.index.md) requires.
- **Results.** `evidence/host-spikes.md` in this packet: build, SketchUp version, fixture hash, then one
  row per question with what was observed. Rows for the host record are proposed there and folded into
  `context/SKETCHUP_HOST_BEHAVIOR.md` by the conductor after Ed has read them.

## SP-1 Records on the Group

Run first. It is the cheapest, and the storage choice rests on it.

| Question | How |
| --- | --- |
| Does `Records::DictionaryStore` work when handed the Group in place of the Model? | Write, read, list and delete records in an operation; Undo and Redo; save and reopen |
| Do all the dictionaries travel with the Group? | `Group#copy`, Make Unique, and Edit > Make Component on the Group. A native copy is already measured to arrive with its instance dictionaries (host record, "A native copy of a Group"); Option-Move and Paste need a held drag and the clipboard, so the conductor repeats them only if `Group#copy` disagrees |
| What does wrapping do? | Make Group over the Building Group: dictionaries kept, but it is no longer a root child. Record what a walk of the root's children then finds |
| What does a record write on a root Group cost? | Record the callbacks one `set_attribute` raises, and what `ContainerWatch` and the copy watchers do with them. Time 50 record writes on the Group against 50 on the Model |
| How large is it? | File size and full read time with the 80 records, against the same records on the Model |

**Decides:** whether the store keeps one class with a home per kind, and whether writes need batching.
If the first two rows fail, storage returns to Ed with records keyed by version in the Model as the
fallback.

## SP-2 Explode and delete

| Question | How |
| --- | --- |
| Which callbacks report a native Explode of the Building Group, and in what order? | Record `onExplode`, `onTransactionStart`, `onEraseEntity`, `onElementRemoved`, `onElementAdded` for each child arriving at the root, and `onTransactionCommit`. Whether `onExplode` fires for a Group at all is the first reading. Repeat for Ruby `Group#explode` in an operation, and for native Delete |
| Is the Group still valid, and its dictionary readable, in any of them? | Read both inside each callback. The API says every one arrives after the commit, so the expected answer is no, and a warning that names what was lost needs a copy of the records kept in memory from the last commit |
| What survives in the released contents? | Persistent ids and dictionaries of the storey Group, Zone Groups and Piping group; Face ids inside the Zones; glue of the Window Units; the stored paths of the solved pair |
| Does native Undo restore everything, without a crash? | Undo after the native Explode and after the Ruby one. Compare the Group's persistent id, every dictionary and every child id with the baseline. The forum crash was the Ruby route on 2023 and 2024 |
| Can an explode be told from a delete? | `onExplode` if it fires for a Group. Otherwise a marked Group erased with its children arriving at the root in the same commit, against one erased with nothing arriving |
| Can the building be rebuilt without Undo? | Prototype: group the arrived children again and write the kept dictionaries back, in one operation. Read whether ids, records and the pair still resolve |

**Decides:** how the explode warning is raised and what it offers: Undo only, or Undo and Rebuild. If
Undo after a native Explode crashes, or does not bring the dictionaries back, storage returns to Ed.

## SP-3 Lock

| Question | How |
| --- | --- |
| Does a locked Group accept dictionary writes from Ruby? | `set_attribute` and `delete_attribute` in an operation on a locked Group; then on a Zone and a Face inside it; Undo |
| What does SketchUp refuse on a locked root Group? | Read which of Explode, Delete, Move, Make Group and Make Component are offered. Ruby `explode`, `erase!`, `transform!` and `copy` |
| Is a copy of a locked Group locked, and can it be unlocked and made unique in the same operation? | RESEARCH check 8 |
| Does lock-while-closed work for a Building Group? | Prototype: unlock and open in one operation; lock again in a transparent operation when the path leaves it. Read the Undo list, and save while it is open |

**Decides:** BV-P5 and BV-Q7; whether locking a version also freezes its records; and whether a lock can
keep a version from being exploded at all (BV-P9).

## SP-4 An emptied Group, the first Group, and adoption

| Question | How |
| --- | --- |
| What happens to the records when the last Zone is deleted? | Erase every child. Expected: the Group goes at commit with its dictionaries, and Undo restores both |
| Can anything keep the Group alive? | Two candidates inside it, a construction point and a locked child Group holding one, against erasing every Zone, Select All and Delete inside the Group, Edit > Delete Guides, and Purge Unused |
| Does a file whose Zones sit at the root gain a Building Group cleanly? | `add_group` over existing Zone Groups and line groups: ids, records and glue kept, one Undo step (RESEARCH check 1) |
| How does a Zone made at the root get into the Group (BV-17)? | Two routes: open the Group, then make the Zone inside it; or place the new Zone's definition in the Group and erase the root one (host record, "Re-placing a Group's definition"). The second is already measured for a plain Group: the contents keep their ids and dictionaries, and the instance dictionaries and name must be written again. Still to read: a Zone with hosted Window Units, and that it is one Undo step |
| Does a Scene show a hidden version again? | Save a Scene with the version shown, hide the version, select the Scene |

**Decides:** what a new file holds before its first Zone (the open part of BV-13), the route for BV-17,
and whether a placeholder is worth having. Ed set aside the blank-file template on 2026-12-11; whether
settings should outlive the last Zone is still his to say.

## Brief for the subagent

- **Objective.** Answer every row above on the installed development build, and write
  `evidence/host-spikes.md`.
- **May edit.** `tools/spikes/building-versions/`, `_private/host/building-versions/` and
  `planning/features/unscheduled/building-versions/evidence/`. Nothing under `src/` or `context/`.
- **Commit nothing.** The checkout is shared and on `main`. The conductor branches and commits the spike
  script and the evidence after reading them.
- **Read first.** This file, `tools/hostkit/.index.md`, the native acceptance skill, and the host
  record's "Observers and edit contexts", "Entity dictionaries on Faces, Groups and instances", "Making a line group"
  and "Re-placing a Group's definition" sections.
- **Stop and report** if SketchUp crashes twice on the same step, if a step would need a full-screen
  hold, or if SP-1's first two rows fail.
- **Leave the machine clean.** Quit through the bridge, leave no file outside `_private/`, and leave the
  bridge installed.
- **Report.** One line per question: observed, not observed or not run, with the callback log or reading
  that shows it. No design proposals beyond what "Decides" asks.
