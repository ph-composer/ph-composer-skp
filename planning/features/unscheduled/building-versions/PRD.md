# Building versions

DATE: 2026-12-11
STATUS: Draft for Ed's review. Predates BV-13 (every file has a Building Group; no Use versions) and BV-15 (equipment and Dwellings belong to a version)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: none (local planning draft)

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

A version is one Group at the Model root that holds one complete building. It has a stable id, a name
unique in the file, a place in the order, and optional Existing and Locked marks. At most one version
is marked Existing. Renaming changes nothing else, so results that name a version by id survive it.

| Belongs to one version | Shared by every version |
| --- | --- |
| Zones, Faces and their adjacency pairs | Assemblies, Materials, Window Types and their parts |
| Spaces | Programs, Schedules and Equipment Sets |
| Window Units | Ventilators, heat pumps, hot water and other equipment records |
| Thermal-bridge Edges | Thermal Bridge, Pipe and Duct Types |
| Piping and Ducting groups | Levels and Attached zones |
| Shading placed in the version | Site shading placed outside every version |
| Building Segments and every setting on them | Site, climate, true north and Model settings |

Which equipment serves a Zone, and which Program it has, is stored on the Zone, so it differs by
version although the equipment and Programs themselves are shared.

A file with no versions behaves exactly as it does now and shows one new command, **Use versions…**.

## The active version

One version is active (BV-P1). The file stores which, so it survives save and reopen and follows Undo.

- Tables, checks, Colour by, Solve adjacencies and export read the active version plus the shared site.
- Counts and lists never mention inactive versions, except the ones below.
- Inactive versions are hidden in SketchUp. Hiding is for the user's eyes; what is read depends on the
  active mark, so unhiding a version does not add it to a table.

Some reads must still see every version:

| Read | Why |
| --- | --- |
| "Used by" counts and the refusal to delete a record in use | Deleting an Assembly only the existing building uses would break that version |
| Identity checks and copy repair | Ids are unique in the file, not in a version |
| A change to a Window Type's drawn window | Every placed window of that Type changes |
| Version size and Zone counts in Manage versions | That is the screen's purpose |

An inactive version is not the same as a Zone in no Building Segment. Such a Zone still exports the
shading marked inside it, and its row stays in the Zones table. An inactive version exports nothing and
has no rows.

## Commands

**Use versions.** Puts the building into a first version. The dialog asks for a name, offers the
Existing mark, and lists what goes in and what stays shared before anything changes. Zones, Spaces,
pipes and ducts go in. Shading outside the Zones stays out unless the user moves it in.

**Duplicate.** Copies a version under a new name and opens the copy. The copy
itself is one Undo step; opening it adds another, as any switch does. Every copied object gets its own id and keeps the id it came from (BV-P3). The copy's Building Segments
are new records with the same names and settings. Adjacency pairs carry over (BV-P2).

**Switch.** Hides the old version, shows the new one and opens its Group, so drawing lands in it. Each
switch appears in the Undo list and clears Redo, because SketchUp records opening a Group. A
locked version is shown but not opened. Switching is refused while a SketchUp tool or an unsaved panel
form is partway through.

**Delete.** Removes the version's contents and its Segments after a confirmation that says what goes.
Undo restores it. The last version cannot be deleted. A separate **Stop using versions** command, which
returns a one-version file to normal, is for a later release.

**Rename, reorder, mark as existing, lock.** On the Manage versions page.

**Make a copy for this version.** On any catalog record another version uses (BV-10). It duplicates the
record and points the active version's uses of it at the copy, as one Undo step.

**Replace Assembly.** In the active version, replaces one Assembly with another on every Face. It is
the same reassignment the copy command does, with a target the user picks.

## What each feature must do

| Feature | Requirement |
| --- | --- |
| Zones and Faces | List, classify and colour only the active version. Make Zone at the root is refused (BV-P4). Building Segment lists show the active version's Segments |
| Adjacency | Solve within the active version. A pair never crosses versions |
| Windows | List and check active Units. A copied Zone already gives its Units new ids |
| Spaces | List and check active Spaces. Numbers are checked within a Zone, so they can repeat between versions |
| Thermal bridges | Schedule active Edges. Duplicate gives each Edge a new id |
| Piping and ducting | Schedule active groups. Duplicate gives each group and line a new id |
| Shading | Read the active version's shading and the shared site's |
| Mechanical | Serves, airflow balance and the per-Segment blend count only active Zones |
| Programs | Occupancy and Dwelling counts sum only active Zones |
| Certification and airtightness | Read the active version's Segments |
| Colour by and Locate | Draw and frame only the active version |
| Export | Write the active version, or one named by id, with nothing from the others |
| Copy watchers | Keep working when the user copies a version's Group natively. The copy becomes a version with a name that says it is a copy, or is undone with a notice |

The filter is one shared rule that each read asks, not a test written in each feature
([PLAN.md](PLAN.md#one-rule-for-what-is-read)).

## Screens

The [mockup](mockups/README.md) draws these. Managing versions can get confusing quickly, so the design
answers two questions on every screen: *which version am I in?* and *what will this edit change?*

| Question | Answer on screen |
| --- | --- |
| Which version am I in? | A bar under the tabs, on every tab, names it. It appears only when the file has versions |
| How do I change it? | The name in that bar opens the list |
| Am I drawing in the right place? | The bar says "Drawing in this version". It turns amber with a **Return** button when the user leaves the Group, which Escape or a click outside does |
| Is this the existing building? | The Existing badge and a lock icon sit beside the name |
| Will this edit change another version? | A shared record says how many versions use it, and offers a copy |
| What will export write? | The Export tab names the version beside the button |

The amber bar matters most. SketchUp leaves a Group on Escape, so users will end up at the root often.

## What an extension can read

- The versions in order: id, name, whether it is Existing, Locked or active.
- One version's content by id, without switching the user's view.
- An export of one version by id.
- For a copied object, the id of the object it came from.
- Its own data stored on a version, through the existing extension-data rules.

## Not in scope

- Geometry shared between versions.
- Editing two versions at once, or showing them side by side.
- Copying a fix from one version to the others automatically.
- Merging versions, or importing one from another file.
- Version history or snapshots. A version is a design, not a save.
- Lighter variations for studies of many cases that differ by one product.

## Later

**Comparison.** List what was added, removed and changed between two versions, matched by recorded
source. An object with no source in the other version is new or removed. One whose source was later
split or redrawn may need geometry as a second opinion.

**Carrying a fix across.** From an edited Face, show its counterparts in other versions and offer to
apply the change.
