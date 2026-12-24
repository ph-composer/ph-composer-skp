# Building versions: plan

DATE: 2026-12-13
STATUS: In progress. BV-S0 (BV-56), BV-S1 (#749, BV-55 floor moved to SketchUp 2026), BV-S2 (#753–#756), BV-24 (BV-57), BV-37 (BV-58), and BV-S3 (#759–#762) are done; BV-S4 awaits authorization.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

## Storage options

| Route | For | Against |
| --- | --- | --- |
| **A Group per version** (chosen, BV-11) | One thing to hide, lock, copy and delete. A read skips a whole version by not entering one Group. Holds pipes, ducts and loose shading, and carries the version's records (BV-18) | Users work one Group deeper and can leave it by accident. Every stored path runs through the Group |
| An id on each Zone | No extra depth, no path changes | Pipes and ducts must be outside Zones and loose shading can be, so they need ids too. Reads still visit every Zone to skip it. Nothing stops drawing in the wrong version |
| A Tag per version | Familiar | The user has to keep it right on every object. Renaming or deleting a Tag would break the model |
| Active version at the root, others packed away | Modeling unchanged | Every switch regroups geometry and changes every stored path |
| Inactive versions as components not placed in the model | Nothing to hide | SketchUp's Purge Unused would delete them |
| A file per version | Smallest files | Ruled out: one file is the point |

Source paths below are under `src/ph_composer/`, read at `ceda71cc`. SketchUp behavior is cited to the
[host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md) or to the [host spikes](evidence/host-spikes.md) of 2026-12-11.

## A home for each record kind

BV-18 stores a version's records on its Building Group, and BV-16 says which those are. Each record kind
gets one home.

| Home | Record kinds |
| --- | --- |
| The Model (the Project) | Assemblies and Materials; Window Types, Frames, Glazings and Psi-Install Types; Thermal Bridge Types; Pipe Types and Duct Types; Programs, Schedules and Equipment Sets; the climate record; every Model settings dictionary (site, true north, design temperatures, and the Programs, Windows, Zones and Spaces settings); the Window definition index; Model metadata. New: one versions record holding the active version's id and the order. Heat pump equipment models (`hpo_`, `hpi_`) stay here as shared Types (BV-34) |
| The version's Building Group | New: the version record (id, name, Existing, Locked, and the id of the version it was copied from, BV-48). Moved from the Model: Building Segments with the settings other features keep on them, Levels, the Zone option settings record that names the default Segment, Attached zones, Dwellings, Ventilators, Hot Water Systems, Heaters and Tanks, heat pump outdoor and indoor units (`hou_`, `hiu_`), electric heaters, fans and pumps |
| An entity inside the version | Unchanged: Zone, Face, Space, Volume, Floor Segment, Window Unit, thermal-bridge Edge, Piping and Ducting groups and their Edges, the shading mark |

**What the code does today.** A catalog kind is a `Records::RecordKind` whose `store` defaults to a
`Records::DictionaryStore`, one attribute dictionary per kind. Every store method takes its holder as
the first argument, and that holder is always the Model: `Records::Engine` keeps `@model` and passes it
to `ids`, `read`, `write` and `delete` (`core/records/engine.rb`, `reference_resolution.rb`). Engines are
built in five places: `shell/handler_request.rb` for each request, `features/zones/zone/steps.rb`,
`features/zones/adjacency/adjacency_steps.rb` and twice in `export/collection.rb`. The engine is not the
only reader. Zones' export reads Building Segments and Attached zones through `kind.store` with the
Model in hand (`features/zones/export.rb`, `features/zones/faces/export.rb`).

**What the spikes measured.** The same store class, handed a Group, writes, reads, lists and deletes
through Undo, Redo, save and reopen, at the same cost and file size as on the Model, and a record write
on a root Group raises no entity callback ([SP-1](evidence/host-spikes.md#sp-1-records-on-the-group)).

**The change.**

- **Declaration.** `RecordKind` gains `home:`, `:model` by default or `:version`. It is published in the
  kind's descriptor, so discovery shows it, and an outside feature declares a per-building kind the same
  way a built-in one does.
- **Holder.** The engine is built with a scope (next section) in place of the bare Model, and asks it for
  each kind's holder: the Model, or the scope's Building Group. No store class changes.
- **Direct reads.** The reads that call `kind.store` with the Model go through the engine, so no feature
  picks a holder.
- **No building yet.** In a file with no version, a version-home kind reads as empty and a write refuses,
  naming the first Zone as the way forward. The panel's empty Mechanical tab is this state.
- **References across homes.** A version record may name a Model record: a Face names an Assembly, a Zone
  a Program, an installed heat pump unit its model. The other direction is refused at registration: with
  ids repeated in every version (BV-19), a Model record that named a Segment or a Ventilator would name
  one in each. A search of every declared reference found one record that does this today, the Zone
  option settings with `default_segment_id` (`features/zones/options/definitions.rb`), which is why it
  moves to the version. An extension payload
  on the Model (`ph_composer.model.metadata`) follows the same rule.
- **Deleting a Type.** `Engine#incoming_references` scans every kind and every entity target for
  referrers. For a Model record that scan runs over every version, and a refusal names the version. For
  a version record it runs inside that version.

## One rule for what is read

Features must not each learn what a version is. The shape is an inner part that knows versions and
nothing else, and outer parts that ask it.

- **Core: the versions index and the scope.** A small core module finds the Building Groups, reads their
  version records, and builds a scope: the Model plus at most one version. It knows no feature. Requests,
  engines and walks receive a scope where they receive the Model today.
- **The versions feature** owns the commands, the screens and the lost-version watch. It sits below
  Zones in the feature order and reads no other feature.
- **One filter in every walk.** A walk may descend plain Groups, and it never enters a Building Group
  that is not the scope's. Today about forty scans start at `model.entities`
  ([RESEARCH](RESEARCH.md#reading-the-model)); the largest shared one, `Zones::Occurrences.walk_zones`,
  already descends every Group and records the root-to-Zone path, wrapper Groups included. Each scan
  takes its children from the scope's helper instead. Paths still start at the Model root, so a
  reference keeps its meaning, and the Building Group is one more step in a Zone's path.
- **Three scopes.** `active` is the default on every request. A named version serves extension and
  agent reads and export (BV-33). `file` serves the reads the PRD lists: "used by" counts, the in-use and
  Locked refusals, a Window Type's redraw and Manage versions. A read that wants the whole file has to
  say so, so a new feature gets the safe answer without knowing about versions.
- **A guard test** fails if a feature reads `model.entities` directly, with a list of allowed
  exceptions: the scope helper, `ContainerWatch`, which must observe every container, and path
  resolution along a path already in hand.

**Finding the versions.** The index walks from the Model root through plain Groups and stops at the first
Group that carries a version record, a Zone record or a claiming record (BV-25). A wrapper keeps the
Building Group's records but takes it out of the root's children
([SP-1](evidence/host-spikes.md#sp-1-records-on-the-group)), which is why this is a walk and not a list of root
children. Native Make Component moves every dictionary to a new ComponentInstance (same rows), so a
version record on a ComponentInstance is listed with a "component" state and is not offered as a scope
for writes. The version record must not claim its Group, because a claiming record refuses Make Zone
inside it (`core/records/entity_store.rb`; `claim_refusal!` in `features/zones/zone/operations.rb`).

## Identity inside one version

BV-19 makes an id unique within a version. Each check below assumes file-wide uniqueness today and is
narrowed to the scope's version. None needs a new rule, only the scope.

| Check | Today | With versions |
| --- | --- | --- |
| Zone copy watcher | Tallies Zone ids over every occurrence in the Model; an added occurrence of an id held by one original is a copy and is made independent (`features/zones/zone/copy_watch.rb`) | Tallies inside the version that holds the added container. The same id in two versions is not a copy |
| Spaces and Window Unit copy repair | The same tally, over the Model (`features/spaces/copy_watch.rb`, `features/windows/units/identity_plan.rb`, `zone_copy.rb`) | Inside the version |
| `copied` marks on thermal-bridge Edges and line groups | An id counted more than once in the Model reads `copied` (`features/thermal_bridges/`, `line_groups/`) | Counted inside the version |
| Reference lookup | `Engine#resolve_reference` refuses `target.ambiguous` when an id occurs twice among a kind's records or an entity target's entries; `Occurrences.resolve_zone` and `faces_with_id` select by id over every Zone in the Model | Looks in the referrer's version only. An entity target's `records:` provider walks the scope |
| New ids | `Identity.fresh` reserves against the kind's ids on the Model | Against the kind's ids in its home |
| Name and export-id rules for Segments | `validate_collection!` over the Model's Segments (`zone.option_duplicate`, `zone.option_export_conflict`) | Over the version's Segments, which follows from their home |
| Export refusals | Zones preflight resolves each Zone by id; Spaces block `space.duplicate_identity`; Windows report `window.copy_id_pending`; `GeometrySnapshot` and `MetadataCheck` walk the Model (`export/`) | Every export read takes the scope of the version being written |
| Agent and script targets | A catalog record is `{kind, id}`; an entity is an occurrence reference such as `{zone_id, zone_path}`; both resolve over the Model through the same dispatch as the panel (`context/AGENT_INTERFACE.md`) | Each request carries a scope: the active version, or one named by id for a read or an export. A write names no version and reaches the active one |

A repeated id inside one version is still a copy and is repaired as today. That covers a Zone pasted
into a version that already holds its counterpart. A Zone pasted into a version that lacks the Segment or
Level it names should read as a Zone from another file does now, awaiting adoption; BV-S2 tests it.

The source read found one stored root-to-leaf path, the adjacency pair's: each side keeps `self` and
`counterpart` Face references with `zone_path` and `entity_path` (`features/zones/adjacency.rb`,
`faces/schema.rb`). Every other stored reference it found is an id. So wrapping, exploding, rebuilding
or copying a Building Group leaves one thing to rewrite. The spikes saw that for the first three: after
each, the pairs read unresolved until their paths were written again ([SP-2](evidence/host-spikes.md#sp-2-explode-and-delete),
[SP-4](evidence/host-spikes.md#sp-4-an-emptied-group-the-first-group-and-adoption)). The rewrite goes by id: each
side's `zone_id` and `entity_id` are looked up in the version, and their current paths are written. It
never matches by geometry.

## How a Building Group comes to exist

| Case | Route | Measured |
| --- | --- | --- |
| The first Zone in a file (BV-13) | Make Zone groups the Faces as today, then groups the new Zone as the Building Group and writes the version record and the default Segment, in the same operation. Nothing is opened, so the user stays at the root | `add_group` over Zone Groups made earlier keeps every id, record and glue as one Undo step ([SP-4](evidence/host-spikes.md#sp-4-an-emptied-group-the-first-group-and-adoption)). Grouping a Zone in the operation that makes it, or in a transparent operation right after, is one Undo step and keeps the Zone's id ([BV-S1](evidence/bv-s1-host-checks.md#check-14-the-first-zone)). An empty Group cannot be made ahead: it is deleted at commit ([host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md#making-a-line-group)) |
| Make Zone at the root with a version present (BV-17) | Make the Zone, place its definition in the active version's Group, write its instance dictionaries, erase the original, then write its name | The order matters: writing the name before the erase gives every Face a new id (SP-4; [host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md#re-placing-a-groups-definition)). One Undo step |
| Pipes and ducts linked at the root (BV-17) | The same re-placing, for the new line group | Measured for a Zone with a glued Unit and, in BV-S1, for a Piping group: its Edges and record kept, one Undo step ([BV-S1](evidence/bv-s1-host-checks.md#check-10-a-line-group-into-the-group)) |
| Zones already at the root (BV-35) | One command, run only when the user asks. With a version present it re-places each root Zone, Space and line group into the active version. With none it groups them as the first version, and moves every version-home record from the Model's dictionaries onto the new Group. Either way it rewrites the pairs' paths | Grouping root Zones, a Space and a Piping group kept every id, record and glue as one Undo step; the pairs read unresolved until rewritten (SP-4) |

The last row is also how a file made before this feature gains its Building Group. It needs no
migration of its own: the command loops over the kinds declared `home: :version`. PH-Composer has no
released files to protect, so no second route is planned.

Shading marked at the root is never moved. It is site shading (BV-08, BV-17).

**A native copy of a Building Group** (BV-37, settled by BV-58) is the fourth way a version comes to exist. The index finds
two Groups with one version id; the one remembered from before the commit is the original. Deferred work
immediately on drop runs Duplicate's steps 2 to 4 on the copy (make every level unique, write a new version
record named as a copy, rewrite the pairs' paths) in a transparent operation (`transparent: true`) that joins
SketchUp's `"Copy"` or `"Paste"` Undo entry so one Undo removes both, hides and locks it, and leaves the
active id alone. Unlike Duplicate it does not make the copy active. Measured in BV-S1 ([results](evidence/bv-s1-host-checks.md#part-2-the-native-gestures)):
the copy arrives with its instance dictionaries and name and is recognised; finishing immediately on drop
forfeits post-drop Move-tool Measurements-box typing (`20m` distance or `3x` array), which is accepted by BV-58
(the previously owed no-hide/lock host reading is closed as unnecessary). If the copy cannot be recognised as
that version's copy, it is erased with a notice that offers Duplicate. A locked Group cannot be copied natively
([SP-3](evidence/host-spikes.md#sp-3-lock)), so only the unlocked active version can be the source.

## Duplicate

BV-19 removes id repair and reference remapping from Duplicate. It is still not a plain copy. The versions
feature runs it as one operation:

1. **Copy** the Building Group. A Ruby `Group#copy` gives a Group with its own definition, no
   dictionaries and no name; the Groups nested in it are still the original's, under a second path
   ([SP-1](evidence/host-spikes.md#sp-1-records-on-the-group); [host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md#observers-and-edit-contexts),
   "Copying a Group does not copy what is inside it").
2. **Make every level unique**, from the copy down. `make_unique` reaches one level at a time: the Group
   keeps its id and dictionaries, and its direct child Groups get new persistent ids (SP-1). Make Zone
   independent already isolates a copied Group this way (`features/zones/zone/copied_groups.rb`), and
   Duplicate reuses that step without the identity repair that follows it today.
3. **Write the Building Group's dictionaries** on the copy: a new version record with the new name and
   id, not Existing and not Locked (BV-23), and every version-home record as it stands, ids kept.
4. **Rewrite the stored paths** of every adjacency pair in the copy, by id.
5. **Make it active**: hide and lock the source, and write the active id.

Opening the copy is a second step after the commit, since a Group is never opened in the operation that
made it ([host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md#making-a-line-group)). The copy watchers hear the new Group after the
commit and find nothing to repair, because its ids are unique in its own version.

Features join through a transition, as they join a Zone's copy today
(`ph_composer.zones.occurrence_independent`; `features/spaces/zone_copy.rb`,
`features/windows/units/zone_copy.rb`). The versions feature emits one for a duplicated version, with the
source and copy paths, and names no feature. A feature whose data make-unique disturbs adds its own step:
Zones rewrites the pairs, and Spaces and Windows add theirs if BV-S1 shows they need one.

Measured in BV-S1 on 2026-12-12 ([results](evidence/bv-s1-host-checks.md#check-2-3-and-13-duplicate-end-to-end)), with a prototype
of the five steps and today's copy watchers kept off the copy:

- Glued Window Units stay glued and coplanar to the copy's own Faces and Space Volumes stay locked, two Groups
  deep, after step 2.
- Every nested Group keeps its instance dictionaries, name, lock and visibility; only the pairs' stored paths
  differ from the source.
- The open version can be copied in place, but the edit path is left inside the source, which step 5 hides
  and locks; closing first adds one Undo entry ("Close").
- 14.4 to 14.8 s at 200 Zones, 90% of it in Make Unique; about 0.5 s at 30
  ([MEASUREMENT](MEASUREMENT.md#timing-duplicate)).

Today's copy watchers re-id every Zone and Face of such a copy after its commit, which BV-19 forbids. BV-S2's
narrowing of the watchers to one version is what keeps them off it.

## Switch, Delete, Locked and Scenes

**Switch** is one operation and then an open. The operation hides and locks the old version, shows and
unlocks the new one and writes the active id, so Undo takes the mark and the visibility back together.
Opening the Group follows, and SketchUp records it as its own "Open" entry and clears Redo
([host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md#observers-and-edit-contexts)). Unlocking and opening in one operation worked in
the spike ([SP-3](evidence/host-spikes.md#sp-3-lock)). A Locked version is shown and not opened.

**Delete** closes the version if it is open, since a Group on the open path cannot be erased
([host record](../../../../context/SKETCHUP_HOST_BEHAVIOR.md#observers-and-edit-contexts)), erases the Group with everything stored on it,
and makes the next version in the order active. It refuses the last version.

**Locked** (BV-23) is a field on the version record plus the SketchUp lock. A lock stops native Explode,
Delete, Cut, Copy, Hide and Edit Group and stops no Ruby write (SP-3), so the rule is PH-Composer's own:
a proposal that would write a record or an entity in a Locked version refuses, naming the version. The
scope applies it in one place. An inactive version carries the same SketchUp lock without the mark
(BV-22), and a file-wide edit writes through it. Today a locked Group above a Zone refuses the write
(`target.locked`, `features/zones/zone/occurrences.rb`), so that test learns to tell the Building
Group's own lock from one the user set. BV-45 extends the rule to Model records: a write to a
shared record refuses when a Locked version refers to it, directly or through another Model record. The
check is the file-scope `incoming_references` scan the delete refusal already runs, followed up the
chain of Model records that name the one being written, so it adds no new index; its cost on each edit
is unmeasured ([MEASUREMENT](MEASUREMENT.md#what-to-measure)). A version is never locked while it is open: SketchUp does not
restore a context with a locked Group on its path after a save (host record, same section), so locking
the active version closes it first.

**Scenes** (BV-24, settled by BV-57). No Scene observer is installed today. A new host event for a Scene change
queues deferred work (`FrameChangeObserver#frameChange` at `percent_done >= 1.0`). When version visibility
already agrees with the active mark (camera-, style-, or tag-only Scenes or Scenes matching the active
version), it is a no-op. When a Scene restores visibility to expose an inactive version or hide the active one,
PH-Composer applies version visibility again in its own named, non-transparent operation (`transparent: false`,
e.g. `"Restore version visibility"`), adding one Undo entry and clearing Redo rather than joining the prior
modeling Undo entry (BV-57). BV-S1 measured both
([results](evidence/bv-s1-host-checks.md#scene-callback-bv-24)): `FrameChangeObserver#frameChange` reports every
Scene change and reaches `percent_done` 1.0, and a Scene restores visibility but never the lock. A Scene saved
with hidden objects shows a hidden version again; one saved without does not
([SP-4](evidence/host-spikes.md#sp-4-an-emptied-group-the-first-group-and-adoption)).

## A lost version

BV-21 and BV-22. An explode or a delete cannot be refused, and the Group is unreadable in every callback
that reports one ([SP-2](evidence/host-spikes.md#sp-2-explode-and-delete)). So the versions feature keeps, for each
session, a copy in memory of every Building Group's dictionaries and the persistent ids of its children,
taken again after each commit that changes them. Reading 150 records took 0.6 ms (SP-1).

- **Noticing.** After each commit, Undo and Redo the index is read again. A remembered version with no
  Group is lost. `ModelObserver#onExplode`, which fires for a Group and not for a delete (SP-2), says
  which notice to show. The session forwards no explode event today (`session/host_observers.rb`), so
  one is added.
- **Emptied.** A Group emptied of its last Zone goes at the commit, or at the close if it was open
  (SP-4). It is noticed the same way, and offered Undo only.
- **Undo** is offered while the loss is still the last entry on the Undo stack. Native Undo restored the
  Group, every record and every id after a native and a Ruby explode, with no crash, on 26.1.188 (SP-2).
  That is the compatibility floor since BV-55. The forum's crash on 2023 and 2024
  ([SPIKES](SPIKES.md#what-is-known-before-running)) is below it.
- **Rebuild**, after an explode, is one operation: group the remembered children that are still at the
  root, write the name and the dictionaries back from the copy, and rewrite the pairs' paths. The
  rebuilt Group has a new persistent id and the same version id (SP-2).
- **Not recovered** (BV-36). A loss writes nothing: the active id keeps naming the lost version, so no
  version is active and every `active` read is empty. The versions feature reports that state, and the
  bar offers the other versions. Picking one is an ordinary Switch after a confirmation; it drops the
  copy kept in memory. After an explode the confirmation carries a choice (BV-49): erase the remembered
  children still at the root, in the same operation as the switch, or leave them as BV-35's. A dangling active id after a
  reopen reads the same way: no version is active until the user picks one. In that state a write to a
  version-home kind, Make Zone and a line-group link refuse with one reason, which the scope raises in one
  place (BV-38). It is a different reason from the no-building refusal above, which names the first Zone.
- **After a reopen** the copy is gone. A version lost and then saved that way is Zones at the root
  (BV-35).

## Extensions, agents and export

- **Reads.** A list of the versions, and one version's detail, are queries of the versions feature. Every
  existing read takes an optional version id, which the shell turns into the request's scope, so no
  feature adds a parameter of its own.
- **Extension data.** The version record is a record kind, so `user_data` and extension payloads on a
  version follow the existing metadata rules (`context/CONTRACTS.md`, "Records and extension data").
- **Counterparts.** The object with the same id in another version (BV-19). No stored source.
- **Export.** The task contract gains a version id, the active one by default (BV-27, BV-33). Collection
  builds its engines with that scope (`export/collection.rb`), and the proposed file name gains the
  version's name (`default_name` in `export/workflow.rb` uses the file's name alone today). The HBJSON
  holds one building, and PHX writes one Variant for each of its Building Segments.
- **Agents.** An agent may read and export a named version. Switch is not offered to it (BV-33).

Open API choices, settled in the stage that builds each: the name of the version parameter; the noun
for the new refusal codes, which core raises and a feature must declare; and how Switch is kept out of
an agent's grants (`context/AGENT_INTERFACE.md`, "User-controlled local access").

## Stages

Each is a pull request or a short run of them. BV-S0 and BV-S1 decide whether the rest goes ahead, and
each runs in SketchUp, so each needs Ed's yes.

| Stage | Delivers | Done when |
| --- | --- | --- |
| **BV-S0** Baseline | [The first measurement](MEASUREMENT.md#first-run-todays-build), with the building inside a Group and a root-level control. No product change | The table is filled, Ed sets limits (BV-31), and anything already too slow is named. Done 2026-12-12 (BV-56) |
| **BV-S1** Host checks | The checks still open in [RESEARCH](RESEARCH.md#to-check-in-sketchup): the Duplicate recipe end to end with its timing, a native copy of the Building Group finished as a version (BV-37), a first Zone grouped in its own operation, a line group re-placed into a Group, and Undo after an explode on the compatibility floor, with a throwaway prototype in `tools/spikes/`. Also the four owed native gestures and the Scene check, which need Ed at the Mac, and the clean rerun of the re-lock reading (BV-54). The spike script (#739) merged 2026-12-12 as `bfd33d34`. Scoped in [HOST-CHECKS.md](HOST-CHECKS.md) | Each has an answer in `context/SKETCHUP_HOST_BEHAVIOR.md`, the spikes' proposed rows included. If Duplicate breaks glue or Volumes, or takes minutes on the large file, its route returns to Ed |
| **BV-S2** Scope and homes | The versions index and scope in core; `home:` on record kinds and the engine's holder; the walk filter and its guard test; identity narrowed to a version; the version-home kinds moved. No commands and no screens | With a script-built two-version file, every table, check and export reads one version, and the other version's ids raise no finding. A one-version file exports the HBJSON its building gave at the root. Done 2026-12-12 (#753–#756) |
| **BV-S3** The Building Group | First Zone, adoption at the root, the root-Zones command (BV-35), Duplicate, a native copy finished as a version (BV-37), Switch, Delete, Locked, the Scene correction and the lost-version watch with Undo, Rebuild and the no-active-version state (BV-36), as operations | Duplicating a version and exporting the copy gives the original's HBJSON. Grouping a root-level file leaves its HBJSON unchanged. One Undo reverses each change to the Model. Done 2026-12-13 (#759–#762) |
| **BV-S4** Screens | The two-row tab bar with the Version row and its change animation (BV-39), the version name on the Schedule sub-tabs (BV-40), the corner-tick overlay at the root (BV-43), switcher, Manage versions, the root state, the lost-version notice, the Zones-outside notice (count Spaces outside too: until then the Spaces view names each one with its own move command, [#804](https://github.com/ph-composer/ph-composer-skp/issues/804)), Building Segment settings and Mechanical naming the version, the export name | The mockup's ten journeys work in SketchUp |
| **BV-S5** Shared Types | The caution that names the other versions, Make a copy for this version, Replace Assembly, the Locked refusal of a file-wide edit, and read-only pages for records a Locked version uses (BV-45) | Editing a copied Assembly in one version leaves the other's export unchanged |
| **BV-S6** Extensions | Version reads, reads and export of a named version, agent operations | A test extension exports two versions without changing the user's view, and an agent cannot switch |
| **BV-S7** Comparison | Later, after its own interview (BV-28) | |

Measurement is repeated at the end of BV-S2, S3 and S4. BV-S3 is not released without BV-S5.

One contributor task, traced through this plan: an outside feature that keeps a per-building record
declares its kind with `home: :version` and reads it through the request's engine. It walks geometry
through the scope's helper or the Zones index. It learns nothing else about versions, and Duplicate,
Delete and a named-version export carry its records with no code of its own.

## Risks

| Risk | Response |
| --- | --- |
| Users lose track of which version they are in | The bar is on every tab, and BV-S4 is tested with a real project before release |
| Users draw outside the version | The bar's root state, and Make Zone at the root lands in the version (BV-17) |
| A catalog edit silently changes the existing building | A record a Locked version uses is read-only (BV-45); between unlocked versions, BV-10's caution. BV-S3 is not released without BV-S5 |
| Ten large versions make the panel slow | BV-S0 first; the walk filter skips whole Groups |
| A feature forgets the filter and double-counts | `active` is the default scope, and the guard test |
| Duplicate is slow, or make-unique breaks glue or Volumes | BV-S1 runs and times the recipe before BV-S3 is planned in detail |
| A version is exploded or emptied | Inactive versions are locked; the active one gets the notice with Undo and Rebuild (BV-22) |
| A record on the Model names a version's record | Refused at registration; the one case today moves with its Segments |
| Grouping a root-level file damages it | One Undo step, measured on a fixture in the spikes, and BV-S1's check on fuller geometry |
