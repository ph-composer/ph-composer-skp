# Building versions: host spike results

DATE: 2026-12-11
STATUS: Measured in SketchUp 26.1.188; folded into the host record by BV-S1 on 2026-12-12, after Ed's read
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

Results for [SPIKES.md](../SPIKES.md) SP-1 to SP-4. Raw event logs (`events-*.jsonl`), snapshots
(`snap-*.json`) and fixture files are in gitignored `_private/host/building-versions/`, cited below by file
name.

## Run identity

| Item | Value |
| --- | --- |
| Host | SketchUp 26.1.188 (version number 2610000188), macOS, Ruby 3.2.2 |
| Extension | `ph_composer` 0.2.0a5, installed build, loaded with all 12 features; development host bridge installed |
| Repo HEAD | `17944b33` when SPIKES.md was read; `778e4e91` by the first SketchUp launch. That commit changed DECISIONS.md, STATUS.md and mockups only; SPIKES.md and all source are unchanged |
| Other loaded extensions | BT Attribute Inspector 0.1.0, designPH 3.0.7, Add Location 1.8.6, Claude Bridge 1.0.0, PH-Elements Library 0.1.0, PH-Navigator for SketchUp 0.4.0-b2, AI Assistant 1.0.8, AI Render 1.2026.07.31, Dynamic Components 1.8.5, Migrate Extensions 1.0.1, Sandbox Tools 2.3.5, Trimble Connect 2.0.10. Left enabled |
| Fixture, root-level | `baseline-root.skp`, sha256 `e43018545eabbbf938db6a22390e842011147cbe230b78995ea47ddb447e4ad4` |
| Fixture, nested (the baseline) | `baseline.skp`, sha256 `c9c0336114031db2de2ad3371319cbba9aaec3545d1719170ead3b5d9c27faf0` |
| Script | `tools/spikes/building-versions/spike.rb` (recorder, snapshot, compare, fixture), `native.sh` (System Events menu reads and presses), `launch.sh` |
| Procedure | One launch per spike step group, each from a fresh copy of a baseline (`launch.sh <name> baseline`). One action per bridge eval, state read in a later eval. Native commands pressed through System Events after reading the menu; focus handed back after each press. No screenshots, no clipboard, no full-screen control |

## How the fixture was built

On the blank template (`_private/host/blank-template.skp`), its scale figure erased first:

1. `GestureCostWalkthrough.build(2)`: two 3 m box Groups, flush, at the root (development-eval geometry),
   then shipping `zones.make`, `faces.auto_classify` and `zones.solve_adjacency`: 2 Zones, 12 classified
   Faces, one reciprocal Surface pair.
2. `PhComposerInteractionFixture.place_windows`: a Window Type through the shipping Windows operations, then
   shipping `units.place` on each Zone's south wall: 2 hosted Window Units.
3. `PhComposerInteractionFixture.add_spaces_and_ventilators` on the first Zone: a root-level outline Face
   (development-eval geometry), then shipping `spaces.create`, `ventilators.create` and `serves.assign`. The
   Space Group lands at the Model root, beside the Zones, not inside a Zone.
4. Shipping `hot_water_systems.create`, three loose lines at the root (development-eval geometry), then
   shipping `piping.groups.make`: one Piping group.
5. Saved as `baseline-root.skp` (all of the above at the root).
6. Development eval, one operation: `add_group` over the two Zones and the Space Group gave the storey Group
   `Storey 1`; `add_group` over the storey and the Piping group gave the Building Group `Building Version A`,
   with a spike marker dictionary `ph_composer.spike_building_version`. This step is also the SP-4 `add_group`
   reading below.
7. Shipping `zones.solve_adjacency` again, since the pair's stored paths no longer resolved (SP-4 row 3).
8. Development eval, one operation: `Records::DictionaryStore.new(kind).write(building_group, record)` for 20
   records of kind `ph_composer.zones.building_segment` and 60 of `ph_composer.mechanical.ventilator`
   (synthetic JSON, 150 to 250 characters each). The store wrote dictionaries
   `ph_composer.records.ph_composer.zones.building_segment` and
   `ph_composer.records.ph_composer.mechanical.ventilator` on the Group. The Model also holds one real
   Building Segment and one real Ventilator from steps 1 and 3 under the same dictionary names.
9. Saved as `baseline.skp`.

Baseline tree (persistent ids): Building Group 48987 > Storey 48985 > Zones 48881 and 48913 (each holding
a Unit, 48961 and 48962) and Space 48974 (Volume 48972); Building Group 48987 > Piping group 48983. The pair
is Face 48910 in Zone 48881 against Face 48938 in Zone 48913. `snap-baseline.json`.

## SP-1 Records on the Group

| Question | Result | Reading |
| --- | --- | --- |
| Does `Records::DictionaryStore` work when handed the Group? Write, read, list, delete in an operation | Observed | One operation: `write(bseg_99)`, `delete(bseg_00)` (returned the deleted text), `read(bseg_01)` and `ids` (20) all worked; after commit `bseg_99` present, `bseg_00` absent. `events-sp1-row1.jsonl` |
| Undo and Redo | Observed | `Sketchup.undo` from the bridge, SketchUp in the background: `bseg_99` gone, `bseg_00` back; `Sketchup.redo` reversed it. Native Edit > "Undo Spike record edit" and "Redo Spike record edit", pressed through System Events, did the same. Each delivered `onTransactionUndo` or `onTransactionRedo` only |
| Save and reopen | Observed | `host_bridge.py save`, quit, fresh launch of the saved file: Group 48987, `bseg_99` read back in full, `bseg_00` absent, 20 and 60 ids. Every Group id, dictionary digest, Face id and product read equal to the pre-save snapshot (`snap-sp1-before-save.json`, `snap-sp1-reopened.json`) |
| `Group#copy` | Not observed: no dictionary travels | Ruby `building.copy` in an operation gave Group 48992 with no attribute dictionaries at all, no name, and its own definition (`definition.instances` of the original stayed 1). Inside the copy: new Storey 48991 and Piping group 48990, but the Zones, Units and Space read the same ids as the originals (48913, 48881, 48962, 48961, 48974), each with its own dictionaries. Whether the copy's storey shares the original storey's definition was not read. `events-sp1-row2.jsonl`. Disagrees with the native copy row in the host record: see "Contradictions" |
| Make Unique | Observed: kept | Second placement made by `add_instance(definition)` (no dictionaries, as recorded), then `make_unique` on the original: it kept pid 48987 and every dictionary (equal by content, 20 and 60 records), definition 48988 became 48994. Its direct children got new ids (Storey 48996, Piping 48995); Zones, Units and Space kept theirs |
| Edit > Make Component on the Group | Observed: dictionaries move to the new instance | Pressed natively with the Group selected; the sheet's buttons read Create, Cancel, Set Component Axes; Create clicked. The Group 48987 was replaced by ComponentInstance 48997, definition named "Building Version A". All three dictionaries (`SU_InstanceSet` added) were on the instance; the definition carried only `SU_DefinitionSet`. Children kept their ids (Storey 48985, Piping 48983). Callbacks: `onTransactionCommit`, `onElementAdded` (48997), `onElementRemoved`, `onChangeEntity` (48987), then a second transaction in which the old Group read invalid (`onEraseEntities`, `onEraseEntity`). Native "Undo Make Component" restored Group 48987 with identical dictionaries and every id (`snap-sp1-mc-undone.json`) |
| Bridge while the Make Component sheet was open | Observed: not blocked | An eval answered (`[1, 1]`) with the sheet open |
| What does wrapping do? | Observed | Native Edit > Make Group with the single Group selected read disabled. Ruby `add_group([building])` in one operation: wrapper 48999 with no dictionaries; the Building Group kept pid 48987, the same Ruby object, all dictionaries; every child id and dictionary equal. A walk of the root's children found only the wrapper and no marked Group. The pair's stored paths no longer resolved: `CodedError` "The Zone occurrence path has changed." One `Sketchup.undo` restored it all (`snap-sp1-unwrapped.json`) |
| What does one record write on a root Group raise? | Observed | One `DictionaryStore.write` in an operation: `onTransactionStart`, then the session's `transaction_committed` host event, then `onTransactionCommit`, all before `commit_operation` returned. No `onElementModified` on the root entities, no `onChangeEntity` on the Group, nothing deferred afterwards. The session revision advanced by one. `events-sp1-row4.jsonl` |
| What ContainerWatch does with it | Observed | It heard only `transaction_committed`, which schedules one coalesced `discover`. `ContainerWatch#discover` on this fixture took 0.03 to 0.08 ms. No `container_added` or `instance_modified`, so no copy watcher ran |
| 50 writes on the Group against 50 on the Model | Observed: no material difference | Two runs, order reversed. 50 operations of one write: Group 51.5 and 29.8 ms, Model 33.2 and 46.9 ms (the first holder timed was slower each time). One operation of 50 writes: Group 1.7 and 0.9 ms, Model 1.1 and 1.2 ms. 50 writes with no operation: 31 to 36 ms either way. The session revision went from 13 to 417 over the two runs, so each write outside an operation advanced it (Undo entries for those writes were not read). Reading 150 records: 0.6 ms either way |
| File size with the 80 records | Observed | On the Group: 181,992 bytes (`baseline.skp`). Same records moved to the Model in one operation and saved: 182,064 bytes. Records removed (`save_copy`): 180,518 bytes. About 1.5 KB for the 80 records either way |
| Full read time | Observed | Fresh process, all 80 records read through `DictionaryStore`: first read on the Group 1.52 ms, again 1.40 ms; the same 80 moved to the Model, read there in a fresh process together with the Model's one real Segment and one real Ventilator (82 records): 1.63 ms, again 1.25 ms |

## SP-2 Explode and delete

Callback sequences below are in arrival order; "Group invalid" means `valid?` false and every read of its
persistent id, dictionaries and records raised `TypeError: reference to deleted Entity`.

| Question | Result | Reading |
| --- | --- | --- |
| Callbacks for a native Explode of the Building Group | Observed | Edit > "Group (1 in model)" > Explode, pressed natively: `onTransactionStart`, session `transaction_committed`, session `container_added` twice, `onTransactionCommit`, root `onElementAdded` Piping group 48983, root `onElementAdded` Storey 48985, root `onElementRemoved` (id 7818), root `onElementModified` 48983 and 48985, Group entities `onEraseEntities`, Group `onChangeEntity`, Group `onEraseEntity`, `onExplode` last. `events-sp2-native.jsonl` |
| Does `onExplode` fire for a Group? | Observed: yes | Fires for the native Explode and for Ruby `Group#explode`, once, after the Group's own `onEraseEntity`. It did not fire on Redo of the explode |
| Ruby `Group#explode` in an operation | Observed | All callbacks arrived inside `commit_operation`, after `explode` returned (it returned 4 entities): `onTransactionStart`, `container_added` twice, root `onElementAdded` 48983 and 48985, root `onElementRemoved`, Group entities `onElementRemoved` twice, Group `onEraseEntity`, `onExplode`, `transaction_committed`, `onTransactionCommit`, root `onElementModified` twice, `onEraseEntities`. `events-sp2-ruby.jsonl` |
| Native Delete | Observed | `onTransactionStart`, `transaction_committed`, `onTransactionCommit`, root `onElementRemoved`, Group entities `onEraseEntities`, Group `onChangeEntity`, Group `onEraseEntity`. No `onExplode`, no `onElementAdded`. `events-sp2-delete.jsonl` |
| Is the Group valid, its dictionary readable, in any callback? | Not observed | Invalid in every callback of all three routes, `onTransactionStart` included. In the Ruby route it was already invalid when `explode` returned, before commit |
| Can an explode be told from a delete? | Observed | Yes: `onExplode`, plus root `onElementAdded` for each released child in the same transaction. Delete raised neither |
| What survives the explode | Observed | Storey 48985 and Piping group 48983 at the root with the same ids and dictionaries; Zones 48881 and 48913, Units, Space and Volume at the same ids with identical dictionaries; every Face id and Face dictionary identical; both Units glued to the same Faces (48911, 48943), coplanar. The Building Group and its three dictionaries gone. The pair's stored paths (through 48987) no longer resolve (`CodedError` path changed); `faces.all` reads them `Surface/unresolved`. Native and Ruby routes left identical trees (`snap-sp2n-exploded.json`, `snap-sp2r-exploded.json`) |
| Native Undo after the native Explode | Observed: restores everything, no crash | "Undo Explode": Group 48987 back with every dictionary equal by content, every child id, Face id and dictionary equal, pair resolves, product reads equal (`snap-sp2n-undone.json`). The Ruby reference held from before the explode stayed invalid; `find_building` returned a new object for the same Group |
| Undo after the Ruby explode | Observed: restores everything, no crash | Native "Undo Spike Ruby explode", then `Sketchup.redo` and `Sketchup.undo`: SketchUp kept running (pid unchanged, bridge answered) and both Undo routes gave a tree equal to the baseline (`snap-sp2r-undone.json`, `snap-sp2r-undone2.json`). The forum's 2023 and 2024 crash did not reproduce |
| Native Undo after native Delete | Observed | "Undo Erase" restored everything equal to the baseline (`snap-sp2d-undone.json`) |
| Rebuild without Undo | Observed: records back, new Group id, pair unresolved | After native Redo of the explode, one operation: `add_group` over the remembered child ids (48985, 48983), the name and the dictionaries kept in memory at install written back. New Group 48989, dictionaries equal by content; every child Group id and dictionary, Face id and Face dictionary, and Unit glue equal to the baseline, compared by name between `snap-sp2n-before.json` and `snap-sp2n-rebuilt.json`; one Undo step "Undo Spike Rebuild Building". The pair's stored paths (through 48987) do not resolve (path changed) |

## SP-3 Lock

| Question | Result | Reading |
| --- | --- | --- |
| Does a locked Group accept dictionary writes from Ruby? | Observed: yes, all written | Building Group locked. One operation: `set_attribute` and `delete_attribute` on the Group, on a Zone Group inside it and on a Face of that Zone; `DictionaryStore.write` and `delete` on the Group. No exception, every return normal, every value read back as written. Native "Undo Spike write on locked" reverted all of them; the Group stayed locked |
| Edit menu with the locked Group selected | Observed | Enabled: Undo, Redo, Delete Guides, Purge Unused Assets, Select All, Select None, Invert Selection, Unhide, Unlock > Selected, Make Component..., Make Group, Intersect Faces, "Group (1 in model)" > Select, Intersect Faces, Zoom Selection, PH-Composer. Disabled: Cut, Copy, Paste, Delete, Hide, Lock, and in "Group (1 in model)": Edit Group, Explode, Make Component..., Unglue. Tools > Move, Rotate, Scale read enabled (tool items) |
| Native presses of the enabled top-level items | Observed: nothing happens | Edit > Make Group pressed: no new Group, no Undo entry. Edit > Make Component... pressed: no sheet, no change. These two top-level items also read enabled with nothing selected (first Edit read of SP-1), so their enabled state is not specific to a locked Group |
| Ruby on the locked Group | Observed | `transform!` moved it (still locked); `explode` released it (4 entities); `erase!` erased it; each was its own Undo step and undid. `model.entities.erase_entities([group])` returned nil, removed nothing and added no Undo step: a silent no-op |
| Is a copy of a locked Group locked? | Observed (Ruby route) | Ruby `Group#copy`: the copy was not locked, carried no dictionaries, and had its own definition. In the same operation `locked = false` and `make_unique` returned without error. A native copy is not available: Edit > Copy is disabled; Option-Move is left for the conductor |
| Lock-while-closed: unlock and open in one operation | Observed | Locked Group; one operation `locked = false` then `model.active_path = [group]`: committed, path `[48987]`, no crash. Callbacks: commit, root `onElementModified`, Group `onChangeEntity`, `onActivePathChanged`, then a second transaction with `onOpen`. Edit read "Undo Spike Open Version". `events-sp3-lockclosed.jsonl` |
| Save while it is open | Observed | `host_bridge.py save` with the Group open: `onPreSaveModel`, `onSaveModel`; afterwards `active_path` still `[48987]`, Group unlocked, `modified?` true, Edit read "Undo Close". Reopened in a fresh process (`sp3-saved-open.skp`): path at the root, Group unlocked, records intact |
| Lock again in a transparent operation when the path leaves it | Observed | `close_active`: commit with `onClose`, `onActivePathChanged`; Edit "Undo Close". Then `start_operation(name, true, false, true)`, `locked = true`, commit: Edit still "Undo Close". Native Undo stepping: first "Undo Close" put the path back in the Group and the Group read unlocked; second "Undo Close" (the save's) changed nothing visible; third "Undo Spike Open Version" left the root, Group locked |

## SP-4 An emptied Group, the first Group, and adoption

| Question | Result | Reading |
| --- | --- | --- |
| Erase every child of the Building Group in one operation | Observed | Inside the operation the Group was valid with 0 children; at commit it was deleted (`valid?` false, root empty). Callbacks: `onTransactionStart`, Group entities `onElementRemoved` twice, `onTransactionCommit`, root `onElementRemoved`, `onEraseEntities`, Group `onEraseEntity`. Native "Undo Spike erase every child" restored the Group, every dictionary and every child id (`snap-sp4a-undone.json`). `events-sp4-row1.jsonl` |
| Placeholder 1: a construction point in the Building Group | Observed | Every reading after the first was taken with the Group holding only the placeholder. Survived erasing every other child (Group kept with one ConstructionPoint, records intact). Survived native Purge Unused Assets (dialog "Purge Unused", Components ticked, Purge Selection clicked) and Ruby `definitions/layers/materials.purge_unused`. **Did not survive** Edit > Delete Guides pressed at the root with the Group closed: the guide inside the closed Group was erased, the Group with it, one Undo step "Undo Erase" that restored both. Inside the open Group, Delete Guides erased it and left the Group empty and open, still valid with its records; `close_active` then deleted the Group; "Undo Close" reopened the empty Group, "Undo Erase" brought the point back. Select All plus Delete inside the open Group: same, the Group deleted on close |
| Placeholder 2: a locked child Group holding a construction point | Observed | Every reading after the first was taken with the Building Group holding only the placeholder. Survived erasing every Zone, Ruby `purge_unused` and native Purge (Materials ticked). Survived Select All plus Delete inside the open Building Group: with the locked child selected, Edit > Delete read disabled. **Did not survive** Edit > Delete Guides, at the root with everything closed or inside the open Building Group: the point inside the locked child was erased, the child emptied and went, and the Building Group with it (at the root) or left empty (inside) |
| `add_group` over root-level Zone Groups and a line group | Observed | From `baseline-root.skp`, one operation: storey over both Zones and the Space Group, Building Group over the storey and the Piping group. Every Zone, Unit, Space, Volume and Piping group kept its id and dictionaries; every Face id and dictionary unchanged; both Units glued to the same Faces, coplanar. Edit read "Undo Spike wrap in Building Group", and one native Undo restored the root-level tree exactly (`snap-sp4c-undone.json`). The pair's stored paths stopped resolving (`Surface/unresolved`) until `solve_adjacency` was run again, which wrote nested paths that resolve |
| Zone made at the root, moved into the Group: `add_instance` route | Observed, with an ordering condition | A new box Zone 48990 made at the root through shipping `zones.make`, with a Unit placed by `units.place`. One operation: `add_instance(definition, local transform)` into the storey's entities, instance dictionaries written, original erased, name written. Written in that order: Zone record kept, world position kept, every Face id and the Unit id kept, Unit glued to the same Face 49020, one Undo step "Undo Spike adopt Zone", and one native Undo restored the root Zone exactly (`snap-sp4d-adopted3.json`, `snap-sp4d-undone3.json`). Writing `name` **before** erasing the original gave the placed Zone a new definition (48989 became 49023, `snap-sp4d-adopted.json`): every Face and the Unit got new ids, the Zone, Face and Unit records were copied and the Unit glued to the new copy of its wall. A staged rerun read the definition after each call: unchanged after `add_instance` and the dictionary writes, new (49054) right after `name=` (`snap-sp4d-adopted2.json`) |
| Zone made inside the open Group | Observed | `active_path = [building, storey]`, a box drawn in `active_entities`, shipping `zones.make` with `parent_path` `[48987, 48985]`: committed; `zones.all` listed the Zone at `[48987, 48985, 49084]` |
| Does a Scene show a hidden version again? | Observed: yes, unless the Scene does not save hidden objects | Scene "Version shown" added with the Group visible (`use_hidden_objects?` and `use_hidden_geometry?` true), Group hidden in an operation. `pages.selected_page =` that Scene: Group visible. Native View > Animation > Previous Scene to it: visible; Next Scene to a Scene saved with it hidden: hidden. A Scene saved with the Group visible and `use_hidden_objects = false`, `use_hidden_geometry = false`: selecting it natively left the Group hidden |

## Contradictions with the known facts

- **Copy (SPIKES "What is known", row 1).** The host record's native copy carries the instance dictionaries.
  Ruby `Group#copy` carries none, not the name, and gives the copy its own definition, matching the host
  record's note on `ComponentInstance#copy`. A native Option-Move or Paste of the Building Group was not run
  here (held drag, clipboard).
- **Re-placing a Group's definition (host record).** It says the entities inside keep their persistent ids.
  That held only while `Group#name=` was written after the original was erased. Written while the
  definition still had two instances, `name=` made the new placement unique: new Face and Unit ids, records
  and glue carried over.
- **Transparent operation after a Close (host record, "A transparent Ruby operation").** There, one native
  Undo of "Close" returned the path into the Volume while it stayed locked. Here a transparent re-lock after
  `close_active` was undone with the first "Undo Close": the path returned into the Group and the Group read
  unlocked. In this run a save with the Group open had left a "Close" entry before the one `close_active`
  made.
- **Make Component sheet.** The brief expected it to block bridge evals; an eval answered while it was open,
  as the host record's AW09M row says.
- **Forum crash on Undo after Ruby explode.** Not reproduced on 26.1.188, by native Undo or `Sketchup.undo`.
- **"Edit > Make Group is greyed for a single Group"** held for an unlocked Group; for a locked Group the
  item read enabled and did nothing when pressed.

## Left for the conductor

- Native copy of the Building Group by Option-Move (held drag) and by Copy and Paste (clipboard), to confirm
  the instance dictionaries arrive as the host record says, since `Group#copy` disagrees.
- Native Move of a locked Group, and its copy by Option-Move (held drag): whether the Move tool picks a locked
  Group at all.
- A double-click into the Group (the native open) for lock-while-closed, and Escape out of it, in place of
  `active_path` and `close_active`.
- Clicking a Scene tab (pointer) in place of View > Animation > Previous/Next Scene.

## Crashes

None. SketchUp did not crash in any step, including native Undo after the Ruby explode of the root Group and
closing a Group emptied while open.

## Proposed rows for the host record

| Fact | Consequence |
| --- | --- |
| `Records::DictionaryStore` handed a Group writes, reads, lists and deletes on the Group's instance dictionaries; native Undo, `Sketchup.undo`, Redo, save and a fresh-process reopen restore them exactly. Measured on 26.1.188, 2026-12-11 | A record kind can live on a Group with the same store class |
| Ruby `Group#copy` gives a Group with no attribute dictionaries, no name and its own definition | Scripted duplication writes the instance dictionaries and name itself |
| Native Edit > Make Component on a Group replaces it by a ComponentInstance with a new persistent id that carries every instance dictionary; children keep their ids; one Undo restores the Group | A version found by its dictionaries can come back as a ComponentInstance |
| `Group#make_unique` keeps the Group's id and dictionaries; its direct child Groups get new ids, deeper ones keep theirs | A reference by root-to-leaf path through a made-unique Group changes at the first child |
| A dictionary write in an operation raises only `onTransactionStart` and `onTransactionCommit`; no entity callback | A record write on a root Group costs the session one revision and one coalesced container discovery |
| `ModelObserver#onExplode` fires for a Group, native or Ruby, after the Group's `onEraseEntity`; not on Redo. For a native Explode it is the last callback of the transaction; for a Ruby `Group#explode` it comes inside `commit_operation`, before `onTransactionCommit`, the root's `onElementModified` and `onEraseEntities`. Native Delete raises no `onExplode` and no `onElementAdded` | An explode is told from a delete by `onExplode` and the released children's `onElementAdded` |
| In every callback of an explode or delete, the Group is already invalid and its dictionaries unreadable, `onTransactionStart` included | What an explode lost can only be named from a copy kept before it |
| Explode of a Group keeps the ids and dictionaries of its child Groups, the Faces inside those nested Groups and their glued Units; stored occurrence paths through the Group stop resolving | Records below the Group survive; references by path need rewriting |
| Native Undo after a native or a Ruby explode of a root Group restored its id, dictionaries and every child id, with no crash, on 26.1.188 | Undo is a full recovery on this host; older hosts are unmeasured |
| A locked Group accepts `set_attribute` and `delete_attribute` from Ruby on itself and on anything inside it; Ruby `transform!`, `explode`, `erase!` act on it; `Entities#erase_entities` silently skips it | A lock protects against native gestures only |
| With a locked Group selected, native Cut, Copy, Delete, Hide, Explode, Edit Group and the submenu's Make Component are disabled; the top-level Make Group and Make Component read enabled and do nothing | Explode, Delete and Copy read disabled in the menu for a locked version |
| Edit > Delete Guides erases construction points inside closed Groups and inside locked nested Groups, and a Group it empties is deleted | A guide is no placeholder for a Group |
| A Group emptied while open stays valid until the context closes, and is deleted at the close | An emptied version survives until the user leaves it |
| `Group#name=` on a Group whose definition has more than one instance makes it unique | When moving a Group by `add_instance`, erase the original before writing the name |
| Selecting a Scene saved with hidden objects shows a Group hidden since; one saved with `use_hidden_objects` false does not | A Scene restores version visibility only when it saves hidden objects |
