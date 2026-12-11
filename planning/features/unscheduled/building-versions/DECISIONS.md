# Building versions: decisions

DATE: 2026-12-11
STATUS: Decided rows are Ed's. Every proposed and open row below was decided or answered on 2026-12-11; each names the decision that settled it. The review (BV-13 to BV-33) and the host spikes of 2026-12-11 changed BV-11, BV-P2, BV-P3, BV-P4, BV-P7 and BV-Q1.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: none (local planning draft)

## Decided by Ed, 2026-12-11

| Id | Decision |
| --- | --- |
| BV-01 | This is a core PH-Composer feature |
| BV-02 | A file holds any number of named versions |
| BV-03 | One version can be marked as the existing building |
| BV-04 | Each version is a full copy of the building's geometry. Sharing geometry between versions is out of scope; larger files and repeated edits are accepted |
| BV-05 | Every version is modeled with the ordinary tools |
| BV-06 | File size and speed are measured from the start and watched as the feature grows |
| BV-07 | The word is **Version** in the panel and `building_version` in code. "State", "Variant", "Option" and "Case" already mean something else here or in WUFI-Passive |
| BV-08 | Pipes, ducts and the version's own shading are copied with it. Site shading, such as neighbors and trees, stays outside and is shared |
| BV-09 | Each version has its own Building Segments, copied on Duplicate. Climate, site and true north stay shared |
| BV-10 | Editing a catalog record that another version uses warns and offers **Make a copy for this version** |
| BV-11 | A version is one SketchUp Group. Switching opens it and hides the others. A file that never uses versions is unchanged. Cost found afterwards: SketchUp records opening a Group, so each switch adds entries to Undo and clears Redo |
| BV-12 | Marking a version as existing labels it and offers to lock it. Any version can be locked |

## Decided by Ed in review, 2026-12-11

The review compared the packet with PHX. PHX writes one WUFI-Passive or METr Variant for each Building
Segment (`PHX/from_HBJSON/create_project.py`), and an HBJSON holds one building, so a version exports as
one project with a Variant per Segment. `PhxProject` owns the assembly, window and shade types and the
utilization patterns. `PhxVariant` owns the building, its site, its certification and its HVAC.

| Id | Decision |
| --- | --- |
| BV-13 | Every file has a Building Group from the start and so at least one version. **Use versions** is dropped, and Duplicate adds a second version. This replaces the last part of BV-11: there is no file without versions. Single-building users also work one Group deep. A new file has no Building Group until its first Zone, which creates it: SketchUp deletes an empty Group, and both placeholders tried were erased by Edit > Delete Guides ([host spikes](evidence/host-spikes.md)). See BV-Q8 |
| BV-14 | BV-07 stands after the PHX check. The order is Project (the SKP), Version, Building Segment, Zone. "Variant" stays the WUFI word for what a Building Segment becomes |
| BV-15 | Mechanical equipment belongs to a version and is copied on Duplicate: Ventilators, Hot Water Systems, Heaters and Tanks, heat pump units, electric heaters, fans and pumps. Dwellings follow the same rule, which answers BV-Q1. Pipe Types, Duct Types, Programs, Schedules and Equipment Sets stay shared. This replaces the equipment part of BV-P7. Open: whether heat pump equipment models (`hpo_`, `hpi_`) are shared types |
| BV-16 | The ownership rule: a reusable Type belongs to the Project, and everything that describes one building belongs to its version. Levels and Attached zones therefore belong to a version and are copied on Duplicate. This replaces the rest of BV-P7 |
| BV-17 | Make Zone at the Model root works, and the new Zone is placed in the active version with a line saying so. Pipes and ducts linked at the root are adopted the same way; shading marked at the root stays site shading. This replaces BV-P4. Measured 2026-12-11 ([host spikes](evidence/host-spikes.md)): placing the Zone's definition in the Group, writing its instance dictionaries, erasing the original and then writing its name keeps the Zone record, every Face id, the Window Unit and its glue, as one Undo step. Writing the name before the erase gives every Face a new id |
| BV-18 | A version's records are stored on its Building Group: the version record, Building Segments and their settings, the default Segment, Levels, Attached zones, Dwellings and equipment, beside its geometry, pipes, ducts and own shading. The Model keeps the Types, Programs, Schedules, Equipment Sets, site and climate, and which version is active and their order. Measured 2026-12-11 ([host spikes](evidence/host-spikes.md)): the record store works on a Group through Undo, Redo, save and reopen, and Undo after a native or Ruby explode restores the Group, every record and every id with no crash. Ruby `Group#copy` carries no dictionaries, so Duplicate writes them itself. Ed made this final on 2026-12-11 with one reading owed, a native Option-Move or Paste of the Building Group, which needs a held drag or the clipboard. A blank file used as a template is set aside: templates get a library route later |
| BV-19 | An id is unique within a version, not within the file. Duplicate keeps every id: Zones, Faces, Spaces, Window Units, Edges, line groups, Building Segments, Levels, Attached zones, Dwellings and equipment. An object and its counterpart in another version are the ones with the same id, so comparison and carrying a fix across need no stored source, and the HBJSON identifiers of two versions line up. A repeated id inside one version is still a copy and is repaired as today. Every check that assumes file-wide uniqueness is narrowed to one version: copy watchers, reference lookup, export refusals and agent targets. This replaces BV-P3 and removes id repair and reference remapping from Duplicate. Duplicate is still not a plain copy: measured 2026-12-11, a copied Group shares the definitions of the Groups nested in it, and Make Unique reaches one level at a time, changing persistent ids as it goes. So Duplicate makes every level unique and then rewrites every stored path through the copy, the adjacency pairs' among them (BV-P2). Its cost at 30 and 200 Zones is unmeasured |
| BV-20 | The version bar shows in every file that has a building, a one-version file included. It is where Duplicate lives and where the panel says the user is at the Model root |
| BV-21 | A version's settings do not outlive its last Zone. When the last Zone is deleted SketchUp removes the emptied Group, and its Building Segments, Levels, Dwellings and equipment go with it. PH-Composer treats that as a lost version: the notice of BV-22, with Undo. No placeholder is kept in the Group. Answers BV-Q8 |
| BV-22 | Protection against Explode. An inactive version stays locked while it is hidden. When the active version's Group is exploded, deleted or emptied, the version bar says what was lost and offers **Undo**, and after an explode also **Rebuild**, which regroups the released contents and writes the records back from a copy kept in memory. Replaces BV-P9. The Group's lock is PH-Composer's own tool here |
| BV-23 | Locked is a mark PH-Composer's own operations respect, with the SketchUp lock added to stop native edits. Nothing in a Locked version changes: a file-wide edit that would rewrite it, such as deleting a Type with a replacement, is refused and names the Locked version that blocks it. Duplicate copies a Locked version and the copy is not Locked. Replaces BV-P5 and answers BV-Q7 |
| BV-24 | After a Scene is selected, PH-Composer shows the active version and hides the others again. Reads never depend on hiding. Needs a host check of the Scene-change callback and of whether the correction adds an Undo entry. Answers BV-Q9 |
| BV-25 | A version's Group may sit inside plain Groups, as a Zone may, and PH-Composer looks through them to find it. A version whose Group has become a component is listed but is not editable until it is a Group again. Answers BV-Q10 |
| BV-26 | One version is active. Every table, check, overlay and export reads the active version plus the shared site. Accepts BV-P1 |
| BV-27 | Export writes the active version and puts its name in the proposed file name. Accepts BV-P6 |
| BV-28 | Comparison (BV-S7) comes after the first release, with its own interview. Accepts BV-P8 |
| BV-29 | No start year per version in the first release; versions have an order only. An extension can store a year on the version. Answers BV-Q2 |
| BV-30 | Carrying a fix to the other versions comes later, with comparison. Under BV-19 the counterpart of an object is the one with the same id. Answers BV-Q3 |
| BV-31 | Size and speed limits are set from BV-S0's numbers. Answers BV-Q4 |
| BV-32 | There is no empty version. A version comes from the first Zone in a new file, or from Duplicate. Answers BV-Q5 |
| BV-33 | An agent may read and export a named version. It may not switch the active version, which stays with the user. Answers BV-Q6 |

## Proposed, for Ed's review

| Id | Proposal | Why |
| --- | --- | --- |
| BV-P1 | **Accepted as BV-26.** One version is active. Every table, check, overlay and export reads the active version plus the shared site | One rule the user can learn. Anything else needs a version column on every screen |
| BV-P2 | **Reduced by BV-19: ids do not change, so the pairs survive, but their stored paths are rewritten after the copy is made unique at every level.** Duplicate keeps adjacency pairs, remapped to the new ids | Otherwise every Duplicate ends in Solve adjacencies before the copy can export. Each pair is remapped from the ids it was copied with, never from geometry. It needs a new rule in the adjacency contract, which today removes every copied pair |
| BV-P3 | **Replaced by BV-19: the copy keeps the id.** Duplicate stores on each copied object the id it came from | Comparison needs it later, and it cannot be recovered afterwards |
| BV-P4 | **Overturned by BV-17.** Make Zone is refused at the Model root once a file has versions, with a button that opens the active version | The alternative is a Zone in no version, which no screen would show |
| BV-P5 | **Decided as BV-23.** Locking a version locks its SketchUp Group and marks the version Locked | Measured 2026-12-11 ([host spikes](evidence/host-spikes.md)): the Group's lock stops native Explode, Delete, Cut, Copy, Hide and Edit Group, but Ruby writes, `transform!`, `explode` and `erase!` all pass through it. So the SketchUp lock protects against native gestures only, and the Locked mark is a rule PH-Composer's own operations apply. It does not protect shared Types, which BV-10 covers |
| BV-P6 | **Accepted as BV-27.** Export writes the active version and puts its name in the proposed file name | Two versions exported in a row must not overwrite each other by default |
| BV-P7 | Levels, Programs, equipment and Attached zones stay shared. **Overturned: equipment by BV-15, Levels and Attached zones by BV-16.** Programs stay shared | They are catalog records or labels. A Zone names them, and the Zone is copied |
| BV-P9 | **Decided as BV-22.** A native Explode cannot be refused or warned about beforehand. Two protections instead. An inactive version stays locked while hidden. For the active version, PH-Composer notices that its Group has gone (exploded, deleted, or emptied of its last Zone), and the panel says what was lost, with **Undo** and, for an explode, **Rebuild** | Measured 2026-12-11 ([host spikes](evidence/host-spikes.md)). With a locked Group selected, SketchUp disables Explode, Delete, Cut, Copy, Hide and Edit Group. `onExplode` fires for a Group and a delete raises none, so the two are told apart; the Group is unreadable in every callback, so the notice names what was lost from a copy kept in memory. Undo restores everything. A rebuild from that copy brought every record back in one Undo step; only the adjacency pairs' stored paths needed rewriting. Locking the active version while it is closed is not proposed: its Undo entries differed from the host record's in one run that a save had confounded, which needs a clean rerun, and a file saved with the Group open reopens unlocked. The Group's lock is PH-Composer's own tool here, so it no longer equals the user's Locked mark (BV-12, BV-P5) |
| BV-P8 | **Accepted as BV-28.** Comparison (BV-S7) is planned after the first release | The recorded source makes it possible; its screens need their own interview |

## Open

| Id | Question | Recommendation |
| --- | --- | --- |
| BV-Q1 | **Answered by BV-15: copied.** Is a Dwelling shared or copied with a version? It is a file record that Zones name, and its unit count can differ between an existing house and a two-unit conversion | Copy it, as Segments are copied |
| BV-Q2 | **Answered by BV-29.** Does a file keep a start year per version, for phased work? | Order only in the first release. An extension can store a year on the version |
| BV-Q3 | **Answered by BV-30.** How does a fix to an unchanged wall reach the other versions? | Later, with comparison: show the objects that share a source and offer to apply the edit to them |
| BV-Q4 | **Answered by BV-31.** What size and speed limits apply? | Set them from BV-S0's numbers |
| BV-Q5 | **Answered by BV-32.** Can a version be made from nothing, or only by Duplicate? | Duplicate only. SketchUp deletes an empty Group when the operation ends |
| BV-Q6 | **Answered by BV-33.** May an agent switch the active version, or only read and export a named one? | Read and export by name. Switching changes what the user sees, so it stays with the user |
| BV-Q7 | **Answered by BV-23.** How does a lock treat work that must reach a locked version? Measured: a locked Group accepts every Ruby write, and a Ruby copy of one comes out unlocked, so nothing in SketchUp blocks it. It is a policy question only. Deleting a Type with a replacement rewrites Faces in every version | Unchanged by the measurement: Duplicate copies a locked version and the copy is not Locked. A file-wide edit says which locked version blocks it |
| BV-Q8 | **Answered by BV-21.** Should a version's settings outlive its last Zone? Deleting the last Zone, or Select All and Delete inside the Group, removes the Group with its Building Segments and equipment. No placeholder tried survives Edit > Delete Guides | No. Treat it as a lost version: the same notice as an explode, with Undo. A locked child Group holding a hidden Edge is untested and could be tried if this proves painful |
| BV-Q9 | **Answered by BV-24.** A Scene saved with hidden objects shows a hidden version again when selected, and hides the active one if it was saved under another | PH-Composer applies version visibility again after a Scene change. The reads never depended on hiding, so only the view is wrong in between. Needs its own check of the Scene-change callback and its Undo entry |
| BV-Q10 | **Answered by BV-25.** What if the user wraps the Building Group in another Group, or turns it into a component? Measured: a wrapper keeps the records but the Group is no longer a root child, and Make Component moves the records onto a ComponentInstance | A version Group may sit inside plain Groups, as a Zone may, and the walk looks through them. A version that has become a component is reported as not editable until it is a Group again |
