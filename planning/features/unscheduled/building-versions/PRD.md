# Building versions

DATE: 2026-12-12
STATUS: Accepted through Ed's review, host checks, and decision follow-ups (BV-01 to BV-58). No decision row is open, and Ed's click-through of the mockup is complete
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

Decision ids (BV-) are in [DECISIONS.md](DECISIONS.md). What the code does today is in
[RESEARCH.md](RESEARCH.md).

## Who it is for

- **Design options.** A team compares large and small glazing, or a house with and without an addition.
- **Retrofits.** The existing building and the proposed one differ in area, openings and layout, not
  only in their Assemblies. A list of Assembly swaps cannot describe a resized window or a demolished
  porch.
- **Phased work.** Each phase is a whole building that has to be modeled and exported.

Today a team keeps separate SketchUp files, so Assemblies and Window Types drift apart, or hides
alternatives on Tags, which PH-Composer still reads and exports.

Planned extensions need the same thing. A REVIVE extension, for example, would run the existing
building and its retrofit from one file.

## What a version is

A version is one complete building, held in one SketchUp Group: its Building Group (BV-11). It has a
stable id, a name unique in the file, a place in the order, and optional Existing and Locked marks. A
version made by Duplicate or by a native copy also records which version it was copied from (BV-48). At
most one version is marked Existing. Renaming changes nothing else, so results that name a version by id
survive it.

Every file that has a building has at least one version (BV-13). There is no step that turns versions
on: a single-building file is a one-version file, and Duplicate adds the second. The order of things is
Project (the SKP), Version, Building Segment, Zone (BV-14).

One rule says what a version owns (BV-16): a reusable Type belongs to the Project, and everything that
describes one building belongs to its version.

| Belongs to one version | Shared by the Project |
| --- | --- |
| Zones, Faces and their adjacency pairs | Assemblies, Materials, Window Types and their parts |
| Spaces | Thermal Bridge, Pipe and Duct Types |
| Window Units | Programs, Schedules and Equipment Sets |
| Thermal-bridge Edges | Heat pump equipment models (BV-34) |
| Piping and Ducting groups | Site shading placed outside every version (BV-08) |
| Shading placed in the version (BV-08) | Site, climate, true north and Model settings (BV-09) |
| Building Segments, every setting on them, and which Segment new Zones join (BV-09) | Which version is active, and the order of the versions |
| Levels and Attached zones (BV-16) | |
| Dwellings (BV-15) | |
| Ventilators, Hot Water Systems, Heaters and Tanks, heat pump units, electric heaters, fans and pumps (BV-15) | |

Heat pump equipment models are shared Types (BV-34). The heat pump units installed from them belong to
the version, and each names a shared model.

A version's records are stored on its Building Group, beside its geometry (BV-18). Deleting the Group
removes the building's settings with it, and Undo brings both back.

An id is unique within a version, not within the file (BV-19). Duplicate keeps every id, so an object
and its counterpart in another version are the ones with the same id: the HBJSON identifiers of two
versions line up, and comparing them needs no stored source. A repeated id inside one version is still a
copy and is repaired as it is today.

Which equipment serves a Zone is stored on the Zone and names equipment of the same version. A Zone's
Program is also stored on the Zone, and names a shared Program.

## The first Zone

A new file has no Building Group and no version. SketchUp deletes an empty Group, so there is nothing to
create ahead of time, and there is no empty version (BV-13, BV-32). A version comes from the first Zone,
from Duplicate, from grouping Zones already at the root (BV-35), or from a native copy of a Building
Group (BV-37).

- **Before the first Zone.** The shared tabs work: Climate, Programs, Assemblies and Window Types. The
  Zones tab says there are no Zones yet. Mechanical says equipment belongs to a building and asks for the
  first Zone, and still lists the shared heat pump models (BV-34). The Version row reads "No building yet"; if
  Zones are already at the root, their notice sits under it (BV-35).
- **Make Zone.** The first Make Zone creates the Building Group around the new Zone, as the first
  version, and says so in one line. It is one Undo step. The user stays at the Model root, so the bar
  shows the root state and offers **Open**.
- **From then on** the Version row names the version, in a one-version file too (BV-20, BV-39). It is
  where Duplicate lives and where the panel says the user is at the Model root.

## The active version

One version is active (BV-26). The file stores which, so it survives save and reopen and follows Undo.

- Every table, check, overlay, Colour by, Solve adjacencies and export reads the active version plus the
  shared site.
- Counts and lists never mention inactive versions, except the ones below.
- Inactive versions are hidden in SketchUp and locked (BV-22). Hiding is for the user's eyes; what is read
  depends on the active mark, so unhiding a version does not add it to a table.
- A Scene saved with hidden objects can show an inactive version again. After a Scene is selected,
  PH-Composer checks version visibility and, only if the Scene changed it, restores the active version
  shown and the others hidden in its own Undo entry (BV-24, BV-57). The reads were never wrong in between,
  only the view.

Identity is checked inside one version (BV-19). A few reads still cover the whole file:

| Read | Why |
| --- | --- |
| "Used by" counts on a Type, and the refusal to delete one in use | Deleting an Assembly only the existing building uses would break that version. The list names each version that uses it |
| A file-wide edit that would rewrite a Locked version | It is refused and names the Locked version (BV-23) |
| Whether a Locked version uses a shared record, before any edit to it | The record is read-only if one does (BV-45) |
| A change to a Window Type's drawn window | Every placed window of that Type changes, in every version |
| Version size and Zone counts in Manage versions | That is the screen's purpose |
| Finding the versions themselves | A Building Group may sit inside plain Groups (BV-25) |

An inactive version is not the same as a Zone in no Building Segment. Such a Zone still exports the
shading marked inside it, and its row stays in the Zones table. An inactive version exports nothing and
has no rows.

## Commands

**Make Zone.** In the open version it works as it does today, one Group deeper. At the Model root it
still works: the new Zone is placed in the active version, with a line saying so (BV-17). Pipes and ducts
linked at the root are adopted the same way. Shading marked at the root stays site shading, shared by
every version.

**Duplicate.** Copies a version under a new name and opens the copy (BV-19). The copy itself is one Undo
step; opening it adds another, as any switch does. The copy holds everything the version owns: its
geometry, pipes, ducts and shading, and its Building Segments, Levels, Attached zones, Dwellings and
equipment. Every id is kept, and adjacency pairs carry over. Types are not copied. The copy is not marked
Existing, and a copy of a Locked version is not Locked (BV-23). A large building shows progress while it
copies.

**Switch.** Hides the old version and locks it, shows the new one and opens its Group, so drawing lands
in it. Each switch appears in the Undo list and clears Redo, because SketchUp records opening a Group
(BV-11). A Locked version is shown but not opened. Switching is refused while a SketchUp tool or an
unsaved panel form is partway through.

**Delete.** Removes the version after a confirmation that says what goes: its Zones and everything in
them, and its Building Segments, Levels, Attached zones, Dwellings and equipment. Shared Types stay. Undo
restores it. The command refuses the last version.

**Rename, reorder, mark as existing, lock.** On the Manage versions page, which lists each version's Zone
count, size and the version it was copied from (BV-48). Rename is in the row. Marking a version as
existing labels it and offers to lock it (BV-12). A Locked version can be renamed and reordered, and
cannot be deleted until it is unlocked.

**Make a copy for this version.** On any Type another version uses (BV-10). It duplicates the Type and
points the active version's uses of it at the copy, as one Undo step. When a Locked version uses the Type
it is the only way to change it without unlocking (BV-45). It is not offered while the active version is
itself Locked.

**Replace Assembly.** In the active version, replaces one Assembly with another on every Face. It is
the same reassignment the copy command does, with a target the user picks.

**Export.** Writes the active version, with nothing from the others, and puts the version's name in the
proposed file name, so two versions exported in a row do not overwrite each other (BV-27).

## Locked

Any version can be Locked (BV-12). Locked is a mark that PH-Composer's own operations respect, with the
SketchUp lock added on the Group to stop native edits (BV-23).

- Nothing stored in a Locked version changes. Its tables and settings dialogs open read-only.
- A file-wide edit that would rewrite it, such as deleting a Type with a replacement, is refused and names
  the Locked version that blocks it.
- A shared record that a Locked version uses is read-only too, directly or through another record: an
  Assembly and its Materials, a Window Type and its parts, a Program (BV-45). Otherwise an edit to a shared
  Assembly would change what the Locked version exports. Its page names the Locked version and offers a
  copy for the active version, or the way to unlock.
- The lock does not reach climate, site, true north or Model settings. They belong to the Project, so a
  Locked version's results still follow them.
- A Locked version can be made active, viewed, exported and duplicated.
- An inactive version is locked in SketchUp while it is hidden, whether or not it is marked Locked
  (BV-22). That lock is PH-Composer's own and is not shown as the Locked mark.

## When a version is lost

SketchUp cannot be asked to refuse or warn before an Explode or a Delete, so the protection has two parts
(BV-22).

- **Inactive versions** stay locked while hidden. With a locked Group selected, SketchUp disables
  Explode, Delete, Cut, Copy, Hide and Edit Group.
- **The active version** is open for editing, so its Group can be exploded or deleted, or emptied of its
  last Zone. PH-Composer notices that the Group has gone. A notice under the Version row then says which version was
  lost and what went with it (its Building Segments, Levels, Dwellings and equipment), and offers **Undo**.
  After an explode it also offers **Rebuild**, which groups the released Zones again and writes the
  records back from a copy kept in memory, as one Undo step.

A version's settings do not outlive its last Zone (BV-21). Deleting the last Zone removes the emptied
Group, and its settings go with it. That is a lost version: the same notice, with Undo. No placeholder is
kept in the Group to prevent it.

A loss never changes the active version by itself (BV-36). Until the user takes Undo or Rebuild, no
version is active: the notice stays and the panel shows no building. The bar keeps the list of the other
versions. Picking one asks for confirmation, because it ends the Undo and Rebuild offer. After an explode the
confirmation also asks what happens to the loose Zones: delete them, the default, or keep them at the
Model root as Zones outside the building (below). They sit where the other version has its own Zones, so
moving them into it would double the building (BV-49). A one-version file is back to the state before
its first Zone.

While no version is active, Make Zone is refused and says why beside the button: take Undo or Rebuild, or
pick a version (BV-38). So is a pipe or duct link at the root, and any edit to a record a version owns.

## Groups around a version

A version's Building Group may sit inside plain Groups, as a Zone may, and PH-Composer looks through them
to find it (BV-25). A version whose Group has become a component is listed, but it cannot be edited
until it is a Group again; the list says so.

**Zones outside the building** (BV-35). Zones can be found at the Model root, outside every version: a
pasted Zone, the Zones left by an explode that was not undone, or a file made before this feature.
PH-Composer never moves them without being asked. A notice under the Version row says how many there are and that they
are not listed or exported, and offers one command, as one Undo step: move them into the active version,
or group them as the first version when the file has none. A Locked active version takes none, and the
notice says so. Nothing moves when a file opens or after a paste.

**A native copy of a Building Group** (BV-37, settled by BV-58). At the Model root the user can Option-Move
or Copy and Paste the active version's Group. BV-S1 confirmed that its instance dictionaries and name arrive, so
PH-Composer recognises and finishes it immediately on drop in a transparent operation that undoes with Copy/Paste
(making it unique, naming it as a copy, rewriting pair paths, then hiding and locking it as an inactive
version). The active version does not change, and the copy stays where it was dropped. The line stays under the
Version row until the next action and offers a switch to the copy (BV-53). Post-drop Move-tool typing
(`20m` distance or `3x` array) does not apply to a copied Building Group (BV-58). A hidden or Locked version
cannot be copied this way, because SketchUp disables Copy on a locked Group. If a copy cannot be recognised, it
is removed with a notice that offers Duplicate.

## What each feature must do

| Feature | Requirement |
| --- | --- |
| Zones and Faces | List, classify and colour only the active version. Make Zone at the root adopts the Zone into it (BV-17). Building Segment and Level lists show the active version's own |
| Building Segments | The settings dialog edits the Segment of the active version and names the version. A Segment with the same name in another version is a separate record with its own settings |
| Adjacency | Solve within the active version. A pair never crosses versions |
| Windows | List and check active Units. Duplicate keeps each Unit's id; a Zone copied inside a version gets new ids as today |
| Spaces | List and check active Spaces. Numbers are checked within a Zone, so they can repeat between versions |
| Thermal bridges | Schedule active Edges. Duplicate keeps each Edge's id |
| Piping and ducting | Schedule active groups, each linked to equipment of the same version. Duplicate keeps group and line ids |
| Shading | Read the active version's shading and the shared site's. An inactive version never shades |
| Mechanical | List the active version's equipment. Heat pump models are shared and list the same in every version (BV-34). Serves, airflow balance and the per-Segment blend count only its Zones |
| Programs | Programs, Schedules and Equipment Sets are shared. Dwellings are the active version's. Occupancy and Dwelling counts sum only its Zones |
| Certification and airtightness | Read the active version's Segments |
| Colour by and Locate | Draw and frame only the active version |
| Export | Write the active version, or one named by id, with nothing from the others |
| Copy watchers | Check identity inside one version. A copy made inside a version is repaired as today. The same id in two versions is not a copy |
| Agent access | Read and export a named version. Switching the active version stays with the user (BV-33) |

The filter is one shared rule that each read asks, not a test written in each feature
([PLAN.md](PLAN.md#one-rule-for-what-is-read)).

## Screens

The [mockup](mockups/README.md) draws these as ten journeys. Managing versions can get confusing
quickly, so the design answers two questions on every screen: *which version am I in?* and *what will
this edit change?*

| Question | Answer on screen |
| --- | --- |
| Which version am I in? | The Version row under the tab bar, on every tab, names it (BV-39) |
| What belongs to the version? | The tab bar holds the shared tabs: Climate, Programs, Assemblies, Window Types, Thermal Bridges, Library. The Version row holds Zones, Mechanical and Export. An info icon beside the label says what a version is |
| What changed when I switched? | The Version row pulses and its tabs tick. A page that shows the version's content fades in; a shared page stays still (BV-39) |
| How do I change it? | The name in the Version row opens the list, with Duplicate and Manage versions below it |
| Am I drawing in the right place? | The row says "Drawing in this version". At the Model root it says so, says that a new Zone still joins this version, and offers **Open** on the version. In the SketchUp window, corner ticks and the version's name mark the closed building (BV-43) |
| Is this the existing building? | The Existing badge and a lock icon sit beside the name |
| Whose windows and Edges are these? | The Schedule sub-tabs of Window Types and Thermal Bridges carry the active version's name (BV-40) |
| Will this edit change another version? | A shared Type names the other versions that use it and offers a copy for this one. If a Locked version uses it, the page is read-only and says which version holds it (BV-45) |
| Whose equipment and Segments are these? | The Mechanical tab and the Building Segment settings dialog name the version |
| What will export write? | The Export tab names the version beside the button |
| What happened to my building? | A lost version puts a notice under the Version row with **Undo**, and **Rebuild** after an explode. No version is active until the user takes one or picks another version (BV-36) |
| Why is this Zone not in my table? | A notice under the Version row counts the Zones outside the building and offers to move them in (BV-35) |
| Where did my copy go? | A native copy of the Building Group is listed as a new version, hidden, and a line says so (BV-37) |

The root state matters most. SketchUp leaves a Group on Escape, so users will end up at the root often,
and a closed Group looks the same as loose geometry. So the cue is drawn where the user is looking: an
overlay puts tick marks at the corners of a box just outside the building, with the version's name
(BV-43). It is not geometry, so it cannot be edited and is never out of date. Inside an open version
SketchUp's own dotted edit box does that job.

## What an extension can read

- The versions in order: id, name, whether it is Existing, Locked or active, and the version it was copied
  from.
- One version's content by id, without switching the user's view.
- An export of one version by id.
- The counterpart of an object in another version: the object with the same id there (BV-19).
- Its own data stored on a version, through the existing extension-data rules. A start year for phased
  work is an example (BV-29).

An agent has the same reads and may export a named version. It may not switch the active version
(BV-33).

## Not in scope

- Geometry shared between versions (BV-04).
- An empty version, or one made from nothing (BV-32).
- Editing two versions at once, or showing them side by side.
- Copying a fix from one version to the others automatically (BV-30).
- A start year per version (BV-29).
- Merging versions, or importing one from another file.
- A blank file used as a template. Templates get a library route later (BV-18).
- Version history or snapshots. A version is a design, not a save.
- Lighter variations for studies of many cases that differ by one product.

## Later

**Comparison.** List what was added, removed and changed between two versions, matched by id (BV-19,
BV-28). An object whose id is absent from the other version is new or removed. One that was later split
or redrawn may need geometry as a second opinion. It has its own interview first.

**Carrying a fix across.** From an edited Face, show the Faces with the same id in the other versions and
offer to apply the change (BV-30).
