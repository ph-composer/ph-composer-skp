# Building versions: what the code does today

DATE: 2026-12-11
STATUS: Read from source at `86638993`. Nothing here was run in SketchUp.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: none (local planning draft)

Paths under `src/ph_composer/` unless they say otherwise.

## Reading the Model

| Finding | Source |
| --- | --- |
| Export reads geometry through one walk, but its checks do not. `MetadataCheck.entity_records` makes its own, and the Shading, Piping and Ducting exports scan again | `export/geometry_snapshot.rb`, `export/metadata_check.rb`, `features/*/export.rb` |
| The panel reads share no walk. Zones, Spaces, Windows, Thermal bridges, Shading and the line groups behind Piping and Ducting each start at the Model root | each feature's scan or occurrence file; `line_groups/scan.rb` |
| Other whole-Model walks: Zone names, Zone options, adjacency counts, restorable Zones, container watching, reference targets | `features/zones/`, `session/container_watch.rb` |
| These walks read hidden entities. The few `hidden?` tests report a flag, limit Colour by drawing or guide Locate | `core/occurrence_path.rb`, `colour_by/` |
| Nothing reads SketchUp Scenes | no `pages` use in Ruby |
| Mechanical and Programs read no geometry of their own, but they count Zones, so an unfiltered Zone list gives them wrong sums | `features/mechanical/serves/balance.rb`, `features/programs/occupancy.rb` |

So filtering export in one place is not enough, and "about six scans" is an undercount.

## Copying

| Finding | Source |
| --- | --- |
| By the code, copying a plain Group that holds Zones works: the copy watcher separates the copied Group first, then repairs its Zones. The refusal for a Zone in a still-shared parent applies to the explicit command. [An older host row](../../../../context/SKETCHUP_HOST_BEHAVIOR.md#window-units-inside-a-copied-zone) says the opposite, and the two have not been compared in SketchUp (check 2) | `features/zones/zone/copied_groups.rb`; `context/CONTRACTS.md`, "Reconciliation" |
| Only the outermost shared Group is separated. A copied version holding a storey Group holding Zones is two deep and has not been checked | `CopiedGroups.roots` |
| A Zone copied in SketchUp gets new ids for itself, its Faces, its Spaces and its Window Units. A thermal-bridge Edge, a Piping or Ducting group and their lines keep the old id and read as `copied` | `features/zones/zone/repair.rb`; `features/windows/units/zone_copy.rb`; the records table in `context/CONTRACTS.md` |
| Features add their own work to a Zone's copy through a transition. Spaces and Windows do; Thermal bridges, Piping and Ducting would join them | `features/spaces/zone_copy.rb`, `features/windows/units/zone_copy.rb` |
| The id a Face was copied with goes into its new id as a hash and is not stored, so the source cannot be read back | `features/zones/zone/repair.rb`, `identity_mapping` |
| Every copied adjacency pair is removed. The contract rules out matching by geometry; it does not consider a pair whose two sides were copied together, where the ids say which Face came from which | `context/CONTRACTS.md`, "Splits and copies" |

## Records that assume one building

| Finding | Source |
| --- | --- |
| A Zone names a Building Segment by id, so a copied Zone keeps the original's Segment and its airtightness, set points, certification and cooling | `features/zones/options/definitions.rb` |
| Two Segments cannot have equal names (`zone.option_duplicate`), and the export id is a hash of the name, so equal names also collide there (`zone.option_export_conflict`). Copied Segments need both rules to apply within a version | `options/definitions.rb`, `validate_collection!` |
| The file has one default Building Segment | same, `SETTINGS` |
| A Zone keeps its Program, Dwelling and equipment when copied, because they are stored on it | `context/CONTRACTS.md`, "Occupancy" and "Mechanical equipment" |
| A pair stores the full path of both Faces. Moving Zones into a Group changes every path, so Use versions must rewrite every pair or they all go stale | `context/CONTRACTS.md`, "Adjacency pair" |
| A record marked as claiming its Group stops Make Zone inside it. The version record must not claim | `core/records/entity_store.rb`; `features/zones/zone/operations.rb`, `claim_refusal!` |
| Renaming a Level rewrites evidence on every Zone that uses it, and refuses if one is locked | `features/zones/options/operations.rb`, `target.locked` |
| A Zone in no Segment is left out of export, but its marked shading is exported | `context/CONTRACTS.md`, "Building Segments at export" |

## SketchUp behavior already measured

From [the host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md), on 26.1.188.

| Behavior | What it means here |
| --- | --- |
| Opening a Group from Ruby works, adds an "Open" entry to Undo, and clears Redo | Each switch shows in the Undo menu. Switch only when the user asks |
| Opening an empty Group made in the same operation crashed SketchUp, and the host record rules out opening any Group in the operation that made it | Duplicate finishes first; opening the copy is a second step |
| An empty Group is deleted when its operation ends | A version cannot start empty |
| Erasing a Group that is open raises an error unless the path is closed first | Delete closes the version first |
| SketchUp leaves a context that has a locked Group on its path when it saves | Do not lock a version while it is open |
| Grouping loose Faces or Edges keeps their ids and records | Encouraging for Use versions. Grouping whole Zone Groups has not been measured |

## To check in SketchUp

1. Grouping existing Zones, Spaces and line groups keeps their ids, records and glued windows.
2. Copying a version with a storey Group inside it, two Groups deep, gives Zones that can be repaired.
3. Make Unique on a version does not break glue, hosted windows or Space protection.
4. Undo after Switch, Duplicate and Delete returns to a state where the active mark and the hidden
   Groups agree.
5. Hidden versions do not slow orbit or selection, and SketchUp does not snap to their geometry.
6. Every modeling tool works one Group deeper, Mark floor and Create Space included.
7. Saving while a version is open leaves the user in it.
8. A locked version can be duplicated, with the copy unlocked before its ids are repaired.
9. A Scene that saves hidden objects does not show an inactive version again.

Checks 1, 8 and 9 were run on 2026-12-11 with the checks BV-18 added ([results](evidence/host-spikes.md)). Check 1 holds, though every adjacency pair's stored path must be rewritten. Check 8 was read for a Ruby copy only: it comes out unlocked. Check 9 fails: a Scene shows the version again.
