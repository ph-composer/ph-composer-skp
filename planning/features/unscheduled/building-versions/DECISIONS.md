# Building versions: decisions

DATE: 2026-12-11
STATUS: Decided rows are Ed's. Proposed rows wait for his review. The review (BV-13 to BV-20) changed BV-11, BV-P2, BV-P3, BV-P4, BV-P7 and BV-Q1.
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
| BV-13 | Every file has a Building Group from the start and so at least one version. **Use versions** is dropped, and Duplicate adds a second version. This replaces the last part of BV-11: there is no file without versions. Single-building users also work one Group deep. Open: SketchUp deletes an empty Group, so what a blank file holds before its first Zone waits on the storage decision |
| BV-14 | BV-07 stands after the PHX check. The order is Project (the SKP), Version, Building Segment, Zone. "Variant" stays the WUFI word for what a Building Segment becomes |
| BV-15 | Mechanical equipment belongs to a version and is copied on Duplicate: Ventilators, Hot Water Systems, Heaters and Tanks, heat pump units, electric heaters, fans and pumps. Dwellings follow the same rule, which answers BV-Q1. Pipe Types, Duct Types, Programs, Schedules and Equipment Sets stay shared. This replaces the equipment part of BV-P7. Open: whether heat pump equipment models (`hpo_`, `hpi_`) are shared types |
| BV-16 | The ownership rule: a reusable Type belongs to the Project, and everything that describes one building belongs to its version. Levels and Attached zones therefore belong to a version and are copied on Duplicate. This replaces the rest of BV-P7 |
| BV-17 | Make Zone at the Model root works, and the new Zone is placed in the active version with a line saying so. Pipes and ducts linked at the root are adopted the same way; shading marked at the root stays site shading. This replaces BV-P4. It needs a host check that moving a new Zone into the Group keeps its ids and glued windows |
| BV-18 | A version's records are stored on its Building Group: the version record, Building Segments and their settings, the default Segment, Levels, Attached zones, Dwellings and equipment, beside its geometry, pipes, ducts and own shading. The Model keeps the Types, Programs, Schedules, Equipment Sets, site and climate, and which version is active and their order. Final once [SP-1 and SP-2](SPIKES.md) pass; the fallback is records keyed by version in the Model. A blank file used as a template is set aside: templates get a library route later |
| BV-19 | An id is unique within a version, not within the file. Duplicate keeps every id: Zones, Faces, Spaces, Window Units, Edges, line groups, Building Segments, Levels, Attached zones, Dwellings and equipment. An object and its counterpart in another version are the ones with the same id, so comparison and carrying a fix across need no stored source, and the HBJSON identifiers of two versions line up. A repeated id inside one version is still a copy and is repaired as today. Every check that assumes file-wide uniqueness is narrowed to one version: copy watchers, reference lookup, export refusals and agent targets. This replaces BV-P3 and reduces BV-P2 to rewriting the stored paths of each pair |
| BV-20 | The version bar shows in every file that has a building, a one-version file included. It is where Duplicate lives and where the panel says the user is at the Model root |

## Proposed, for Ed's review

| Id | Proposal | Why |
| --- | --- | --- |
| BV-P1 | One version is active. Every table, check, overlay and export reads the active version plus the shared site | One rule the user can learn. Anything else needs a version column on every screen |
| BV-P2 | **Reduced by BV-19: ids do not change, so only each pair's stored paths are rewritten.** Duplicate keeps adjacency pairs, remapped to the new ids | Otherwise every Duplicate ends in Solve adjacencies before the copy can export. Each pair is remapped from the ids it was copied with, never from geometry. It needs a new rule in the adjacency contract, which today removes every copied pair |
| BV-P3 | **Replaced by BV-19: the copy keeps the id.** Duplicate stores on each copied object the id it came from | Comparison needs it later, and it cannot be recovered afterwards |
| BV-P4 | **Overturned by BV-17.** Make Zone is refused at the Model root once a file has versions, with a button that opens the active version | The alternative is a Zone in no version, which no screen would show |
| BV-P5 | Locking a version locks its SketchUp Group | Native edits and PH-Composer edits are then refused by rules that already exist. It does not protect shared catalog records, which BV-10 covers. It depends on BV-Q7 |
| BV-P6 | Export writes the active version and puts its name in the proposed file name | Two versions exported in a row must not overwrite each other by default |
| BV-P7 | Levels, Programs, equipment and Attached zones stay shared. **Overturned: equipment by BV-15, Levels and Attached zones by BV-16.** Programs stay shared | They are catalog records or labels. A Zone names them, and the Zone is copied |
| BV-P9 | A native Explode cannot be refused or warned about beforehand: the API documents no callback before it and no veto, and its events arrive after the commit. Two protections instead. An inactive version stays locked while hidden, so it cannot be exploded, deleted or moved. For the active version, PH-Composer notices the explode once it has committed and the panel says what was lost, with **Undo** | An inactive version is never opened by double-click, so its lock costs nothing; the Group's lock then no longer equals the user's Locked mark (BV-12, BV-P5), which becomes a rule PH-Composer applies itself. Locking the active version while it is closed, as Spaces protects a Volume, would also stop the explode, but double-click would no longer open it. It depends on SP-2 and SP-3 |
| BV-P8 | Comparison (BV-S7) is planned after the first release | The recorded source makes it possible; its screens need their own interview |

## Open

| Id | Question | Recommendation |
| --- | --- | --- |
| BV-Q1 | **Answered by BV-15: copied.** Is a Dwelling shared or copied with a version? It is a file record that Zones name, and its unit count can differ between an existing house and a two-unit conversion | Copy it, as Segments are copied |
| BV-Q2 | Does a file keep a start year per version, for phased work? | Order only in the first release. An extension can store a year on the version |
| BV-Q3 | How does a fix to an unchanged wall reach the other versions? | Later, with comparison: show the objects that share a source and offer to apply the edit to them |
| BV-Q4 | What size and speed limits apply? | Set them from BV-S0's numbers |
| BV-Q5 | Can a version be made from nothing, or only by Duplicate? | Duplicate only. SketchUp deletes an empty Group when the operation ends |
| BV-Q6 | May an agent switch the active version, or only read and export a named one? | Read and export by name. Switching changes what the user sees, so it stays with the user |
| BV-Q7 | How does a lock treat work that must reach a locked version? A locked Group refuses id repair, so duplicating a locked Existing, the usual retrofit path, needs a way through. Renaming a Level, or deleting an Assembly with a replacement, rewrites Zones and Faces in every version and would be refused too | Duplicate copies a locked version and unlocks the copy. A file-wide edit says which locked version blocks it |
