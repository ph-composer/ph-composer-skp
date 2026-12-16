# Repeat PH-Navigator imports: what it does

DATE: 2026-12-16
STATUS: Scoped
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#791](https://github.com/ph-composer/ph-composer-skp/issues/791)

## The job

A project's Assemblies and windows are kept in PH-Navigator and change through design. The consultant imports them
once, models the building, and months later a wall gains insulation and a window supplier changes. They want to bring
in those changes, keep what they edited in the Model on purpose, and see both before anything is written.

## Getting the file

1. In PH-Navigator, download the saved version with **Project JSON**.
2. In PH-Composer, open the **Library** tab and choose **Import from library**. Pick the PH-Navigator project, or
   **Add a file** the first time.
3. For a later version, choose **Use a newer file** and pick the new download. It must be the same project.

This works for any library file, not only PH-Navigator's.

## Screen: Import from library

A form dialog. The library's name is the title's second line, with **Use a newer file** beside it.

Two groups, each with its own tick box for the whole group:

- **Assemblies**, then the Materials they use.
- **Window Types**, then the Frames, Glazings and Psi-Install Types they use.

Either group can be imported alone. Products no Assembly or Window Type uses are folded under "Not used in the
project" and start unticked. A library with other kinds shows each in its own group.

Each row has the name, its state, where it is used ("42 Faces", "6 Windows", in every Building
Version), and a choice. Opening a row
shows the fields that differ in three columns: **Here**, **In the library**, and **When imported**. Layers and window
elements are shown as a short table, not as raw data.

| State shown | When | Choices, default first |
| --- | --- | --- |
| New | Nothing here matches | Add, Skip |
| Changed in library | The library changed; the record here has not been edited | Use library's, Keep mine |
| Edited here | Edited here; the library has not changed | Keep mine, Use library's |
| Changed in both | Both changed since the last import | No default: the user must choose |
| Same name | A record with this name came from somewhere else and differs | No default: the user must choose |
| Two matches | More than one record here could be it | Choose one, then as above |
| No longer in library | Imported before, gone from the library now | None. Listed with where it is used |
| Cannot import | The library row is not complete, or names a product that is not there | None. The reason shows |

Records that already match are counted on one line: "31 records already match." If some were not linked to the library
yet, the line adds "6 will be linked."

A group with rows that need a choice shows the count and two buttons, **Keep all mine** and **Use all from library**.
**Import** is disabled until every row has a choice, with that as the reason.

Below the groups:

- **Set as the Model's default installation: Default**. It names the project's default Psi-Install Type. It starts
  ticked when the Model has no default Type, and unticked with "Now: <name>" when it has one. It shows when that
  product is in the Model or ticked to come in.
- "The default install depth is 0." with an amber mark when it is, and where to set it. PH-Navigator does not hold an
  install depth.

**Import** writes everything in one Undo step. The notice reads "Added 12, updated 5." If a resized window no longer
fits its wall, nothing is written; that row shows the reason and **Locate**, and the user keeps theirs or fixes the wall.

## Rules

**Matching.** First by source: the same library, kind and record id as the copy here stores. That survives a rename on
either side. Then by name, ignoring case, for a record with no such source. Records from the old script match by name
once, and are linked from then on.

**Changed in library** means the library's values differ from the ones last imported. **Edited here** means the values
here differ from the ones last imported. Notes and links count. A Window Type's install depth and an Assembly's colour
and photos are not in the library, so they never count and are never overwritten.

**Use library's** replaces the values and keeps the record's id, so every Face and Window keeps its assignment. The
record's `user_data` stays, and so does that of each Layer, segment and element the library still has. The row lists
any that go with a removed Layer or element.

**A changed Window Type** updates its placed Windows as an edit in the Builder does.

**Building Versions** share these lists, so an import changes every version that uses a record, as an edit does today.
Where an edit would be refused because a Locked version uses the record, the import is refused the same way, and the
row says so.

**Dependencies.** Adding an Assembly or Window Type brings any product it names. A product with its own row follows
that row's choice, so **Keep mine** on a Material makes the new Assembly use yours.

**Deleted in PH-Navigator.** Nothing is deleted here. The user deletes it from its own list, which asks for a
replacement where it is used.

**Keep mine** writes nothing, so the same difference shows again next time.

## Install depth of 0

A Model starts with a default install depth of 0, and a Window Type with no depth of its own takes it. The Export tab
warns, without blocking: "12 Window Types export with an install depth of 0. Enter the Model's default install depth,
or one on each Type." The default install depth control shows the amber mark until it is above 0.

## What a PH-Navigator file does not bring

Listed in the user guide, as the script's report did: evidence, moisture properties, sill height, whole-window ratings,
and an Assembly type PH-Composer does not have. A row is left out and shown under Cannot import when:

- an aperture edge is partly shared with another element;
- an installation product it uses has no psi-value.

A draft, or a file from an older PH-Navigator version, is refused whole with the reason.

## Agent access

- `ph_composer.library.load`, per kind, as today. Adding a file or picking a newer one needs the user, or a location
  the user approved.
- `ph_composer.library.compare`: every row of the chosen kinds with its state, differences, use counts and the choices
  it allows. Reads only, in pages.
- `ph_composer.library.import`: a list of records, each with a choice. One Undo step.
- `ph_composer.library.copy` stays for one record.

## Out of scope

- Signing in to PH-Navigator from PH-Composer. The hosted library contract allows it later, and the review would not
  change.
- Sending changes back to PH-Navigator.
- Choosing field by field within one record.
- Rooms, equipment, thermal bridges and other PH-Navigator tables.
