# Building versions: what the code does today

DATE: 2026-12-11
STATUS: Read from source at `86638993`, and again at `ceda71cc` on 2026-12-11 for the rewritten plan. The host checks that have run are in [evidence/host-spikes.md](evidence/host-spikes.md)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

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
| Only the outermost shared Group is separated. A copied version holding a storey Group holding Zones is two deep, so Duplicate makes every level unique itself (BV-19) and does not rely on the watcher | `CopiedGroups.roots` |
| A Zone copied in SketchUp gets new ids for itself, its Faces, its Spaces and its Window Units. A thermal-bridge Edge, a Piping or Ducting group and their lines keep the old id and read as `copied` | `features/zones/zone/repair.rb`; `features/windows/units/zone_copy.rb`; the records table in `context/CONTRACTS.md` |
| Features add their own work to a Zone's copy through a transition. Spaces and Windows do; Thermal bridges, Piping and Ducting would join them | `features/spaces/zone_copy.rb`, `features/windows/units/zone_copy.rb` |
| The id a Face was copied with goes into its new id as a hash and is not stored, so the source cannot be read back. This no longer matters to Duplicate, which keeps every id (BV-19) | `features/zones/zone/repair.rb`, `identity_mapping` |
| Every copied adjacency pair is removed. The contract rules out matching by geometry. The rule stays for a copy made inside a version, whose ids change. Duplicate keeps every id, so its pairs survive and only their stored paths are rewritten (BV-19) | `context/CONTRACTS.md`, "Splits and copies" |

## Records that assume one building

| Finding | Source |
| --- | --- |
| A Zone names a Building Segment by id. Under BV-19 the copied version holds its own Segment with the same id, so the copied Zone names its own version's Segment and that Segment's airtightness, set points, certification and cooling | `features/zones/options/definitions.rb` |
| Two Segments cannot have equal names (`zone.option_duplicate`), and the export id is a hash of the name, so equal names also collide there (`zone.option_export_conflict`). Both rules check the Segments of one holder, so with Segments on the Building Group they apply within a version | `options/definitions.rb`, `validate_collection!` |
| The file has one default Building Segment: the singleton option settings record `zop_AAAAAAAAAAAA` holds `default_segment_id`. It is the one Model record that names a record BV-18 moves, so it moves to the version with its Segments | same, `SETTINGS` |
| A Zone keeps its Program, Dwelling and equipment when copied, because they are stored on it | `context/CONTRACTS.md`, "Occupancy" and "Mechanical equipment" |
| A pair stores the full path of both Faces, and no other record stores a root-to-leaf path. Grouping root Zones, Duplicate and Rebuild each change every path, so each rewrites every pair by id or the pairs read unresolved | `context/CONTRACTS.md`, "Adjacency pair"; `features/zones/adjacency.rb` |
| A record marked as claiming its Group stops Make Zone inside it. The version record must not claim | `core/records/entity_store.rb`; `features/zones/zone/operations.rb`, `claim_refusal!` |
| Renaming a Level rewrites evidence on every Zone that uses it, and refuses if one is locked. With Levels on the Building Group (BV-16) a rename reaches one version | `features/zones/options/operations.rb`, `target.locked` |
| A Zone in no Segment is left out of export, but its marked shading is exported | `context/CONTRACTS.md`, "Building Segments at export" |

## The record engine and identity

Read on 2026-12-11 for [PLAN.md](PLAN.md).

| Finding | Source |
| --- | --- |
| A catalog kind's store takes its holder as the first argument of every method, and the engine always passes the Model. Engines are built in five places | `core/records/dictionary_store.rb`, `engine.rb`, `reference_resolution.rb`; `shell/handler_request.rb`, `features/zones/zone/steps.rb`, `features/zones/adjacency/adjacency_steps.rb`, `export/collection.rb` |
| Some reads call `kind.store` with the Model directly, past the engine: Zones' export for Building Segments and Attached zones, and the Window Unit steps for Window Types | `features/zones/export.rb`, `features/zones/faces/export.rb`, `features/windows/units/*_step.rb` |
| Every per-building kind BV-15 and BV-16 name is a catalog kind on the Model today: Building Segments, Levels, Attached zones, Dwellings, Ventilators, Hot Water Systems, Heaters, Tanks, heat pump units, electric heaters, fans and pumps. Segment settings are extension payloads on the Segment record, not records of their own | each feature's `schema.rb`; `features/zones/options/segment_settings.rb` |
| Heat pumps are four kinds: outdoor and indoor equipment models (`hpo_`, `hpi_`) and the units installed from them (`hou_`, `hiu_`). A model names nothing it is used by | `features/mechanical/heat_pumps/outdoor_equipment.rb`, `units.rb` |
| A copy is recognised by counting: an id held by one original and by Groups the gesture added. The count runs over every Zone, Space or Unit in the Model. No stamp marks a copy | `features/zones/zone/copy_watch.rb`, `features/spaces/copy_watch.rb`, `features/windows/units/identity_plan.rb` |
| A reference resolves only when its id occurs once: `resolve_reference` over a kind's records or an entity target's entries, `resolve_zone` and `faces_with_id` over every Zone in the Model. Twice refuses `target.ambiguous` | `core/records/reference_resolution.rb`, `features/zones/zone/occurrences.rb` |
| "Used by" counts and in-use refusals read the whole Model: `incoming_references` scans every kind and every entity target | `core/records/reference_resolution.rb`; `features/zones/options/inventory.rb` |
| The session forwards commit, Undo, Redo, active path and save callbacks. It forwards no explode callback and installs no Scene observer. Spaces already locks a Volume while it is closed and locks it again in a transparent operation | `session/host_observers.rb`, `session/sessions.rb`; `features/spaces/context/protection.rb` |
| The proposed export file name is the `.skp` file's name. The export task takes no Zone, Segment or version selector | `export/workflow.rb`, `export/task_contract.rb` |

## SketchUp behavior already measured

From [the host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md), on 26.1.188.

| Behavior | What it means here |
| --- | --- |
| Opening a Group from Ruby works, adds an "Open" entry to Undo, and clears Redo | Each switch shows in the Undo menu. Switch only when the user asks |
| Opening an empty Group made in the same operation crashed SketchUp, and the host record rules out opening any Group in the operation that made it | Duplicate finishes first; opening the copy is a second step |
| An empty Group is deleted when its operation ends | A version cannot start empty |
| Erasing a Group that is open raises an error unless the path is closed first | Delete closes the version first |
| SketchUp leaves a context that has a locked Group on its path when it saves | Do not lock a version while it is open |
| Grouping loose Faces or Edges keeps their ids and records | Grouping whole Zone Groups, a Space and a Piping group was measured on 2026-12-11 and keeps them too ([host spikes](evidence/host-spikes.md)) |

## To check in SketchUp

Checks 1, 8 and 9 were run on 2026-12-11 with the checks BV-18 added ([results](evidence/host-spikes.md)).
BV-S1 ran the rest on 2026-12-12 ([results](evidence/bv-s1-host-checks.md)).

| # | Check | State |
| --- | --- | --- |
| 1 | Grouping existing Zones, Spaces and line groups keeps their ids, records and glued windows | Holds. Every adjacency pair's stored path must be rewritten |
| 2 | Duplicate's recipe on a version with a storey Group inside it, two Groups deep: copy, make every level unique, write the dictionaries, rewrite the paths. It replaces the earlier question of whether the copy watcher can repair such a copy, since BV-19 keeps every id | Holds on 2, 30 and 200 Zones: every id and nested dictionary kept, every pair walking inside the copy, one Undo step. The copy alone reads as its source on the 2-Zone baseline, the only file read that way ([BV-S1](evidence/bv-s1-host-checks.md#check-2-3-and-13-duplicate-end-to-end)) |
| 3 | Make Unique at every level does not break glue, hosted windows or Space protection | Holds at every level: Units glued and coplanar to the copy's Faces, Volumes locked |
| 4 | Undo after Switch, Duplicate and Delete returns to a state where the active mark and the hidden Groups agree | Holds: the active mark and the hidden, locked Groups agree after native Undo, `Sketchup.undo` and Redo |
| 5 | Hidden versions do not slow orbit or selection, and SketchUp does not snap to their geometry | Holds: a hidden version is never inferred or picked; a lock alone changes nothing. Redraw cost is BV-S0's |
| 6 | Every modeling tool works one Group deeper, Mark floor and Create Space included | Holds for every operation-backed command and for the edge tool by pointer. Create Space puts the Space in the Storey |
| 7 | Saving while a version is open leaves the user in it | Holds in the session. The saved file reopens at the root, with the Group unlocked |
| 8 | A locked version can be duplicated | Holds for a Ruby copy, which comes out unlocked. A native copy is disabled by the lock |
| 9 | A Scene that saves hidden objects does not show an inactive version again | Fails: the Scene shows it. BV-24 corrects the view afterwards (settled by BV-57: own named non-transparent operation when visibility disagrees) |
| 10 | A line group made at the root can be re-placed into the Building Group, as a Zone can (BV-17) | Holds: one Undo step; the Group gets a new persistent id, its Edges and record are kept |
| 11 | Undo after an explode of the Building Group on the compatibility floor, SketchUp 2026 since BV-55 | Holds on 26.1.188: native and Ruby explode, then Undo, restore everything with no crash (SP-2). The forum reports a crash on 2023 and 2024, now below the floor |
| 12 | Whether the open version can be copied in place, or must be closed first | In place works but leaves the edit path inside the source, now hidden and locked. Closing first costs one Undo entry |
| 13 | Duplicate's time at 30 and 200 Zones | 14.4 to 14.8 s at 200 Zones, about 0.5 s at 30 ([MEASUREMENT](MEASUREMENT.md#timing-duplicate)) |
| 14 | Make Zone and the Building Group around the new Zone in one operation, for the first Zone in a file | Holds: in Make Zone's own operation or a transparent one right after, one Undo step, the Zone's id kept |
| 15 | A native copy of the Building Group can be recognised and finished as a version in deferred work (BV-37): whether its instance dictionaries arrive, and what an array copy or a typed distance does once the copy is hidden and locked | The dictionaries and the name arrive and the copy is recognised. With the finisher armed a typed array or distance is lost, cause not yet separated from its hide and lock; settled by BV-58 (immediate transparent finish on drop, post-drop array/distance accepted as not applying) |
| 16 | The corner-tick overlay at the root (BV-43) reads clearly at ordinary zoom on a large building, and reading the Building Group's bounds each frame costs nothing measurable at 200 Zones | Holds: no measurable frame cost at 200 Zones; Ed read them as clear enough |

The four native gestures and the Scene-change check are listed in [SPIKES.md](SPIKES.md#outcome).
