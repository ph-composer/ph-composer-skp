# Import a PH-Navigator project

A project saved in PH-Navigator can supply the Assemblies and windows of your SketchUp model. Import it once to
start, then import later versions as the design changes. Each import shows what changed, and you choose what to
bring in. The project stays in PH-Navigator, and nothing is sent back to it.

## Get the file

1. In PH-Navigator, open the saved version of the project.
2. Choose **Project JSON** from the project actions menu and save the file.

Use a saved version. A draft cannot be read, and neither can a file from an older version of PH-Navigator. The
message says which it is. Download the file again from the current PH-Navigator to replace an old one.

## Import it

1. In PH-Composer, open the **Library** tab and choose **Import from library**.
2. Choose **Add a file** and pick the project file. Next time, pick the project from the list.
3. Review the records. Assemblies are listed with the Materials they use, and Window Types with their Frames,
   Glazings and Psi-Install Types. You can import either group alone: clear the tick beside the other.
4. Choose what to do with each record, then choose **Import**.

Products that no Assembly or Window Type uses are folded under **Not used in the project**. Tick them to bring
them in.

The whole import is one Undo step. If one record cannot be written, nothing is. The reason shows on its row, with
**Locate** when a placed Window is the cause.

## Bring in a later version

1. Download the later version from PH-Navigator.
2. Choose **Import from library** and pick the project.
3. Choose **Use a newer file** and pick the new download. It must be the same project.

PH-Composer compares three sets of values: yours, the library's now, and the library's when you last imported.

| Shown | What it means | What you can choose |
| --- | --- | --- |
| New | Nothing here matches it | **Add** or **Skip** |
| Changed in library | PH-Navigator changed it and you did not | **Use library's**, or **Keep mine** |
| Edited here | You changed it and PH-Navigator did not | **Keep mine**, or **Use library's** |
| Changed in both | Both changed since the last import | You must choose |
| Same name | A record of this name came from somewhere else and has other values | You must choose |
| Two matches | More than one record here could be it | Choose which one, then as above |
| No longer in library | You imported it before, and it is gone from the project | Nothing. It stays in your model |
| Cannot import | The row is not complete, or uses a record that is not in the project | Nothing. The reason shows |

The first choice in each row of the table is already made for you. **Import** waits until you have answered the
rest. **Keep all mine** and **Use all from library** answer them for a whole group.

Click a record's name to see the values that differ: **Here**, **In the library** and **When imported**.

- **Use library's** replaces the values and keeps the record, so every Face and Window that uses it follows.
  Placed Windows are redrawn, as they are after an edit in the Builder.
- **Keep mine** changes nothing. The same difference shows again next time.
- Building Versions share these records. An import changes every version that uses one.
- Nothing is deleted. To remove a record that is no longer in the project, delete it from its own list.

A Window Type's install depth and an Assembly's color and photos are not in a PH-Navigator project. They are never
compared, and an import leaves yours as they are.

A project does not say what a window element exports as either, so each of its elements is a window. If you set one
to **Opaque door**, **Through-wall equipment** or **Opaque panel**, its Window Type reads **Edited here**, and
**Keep mine** is the suggested answer. **Use library's** sets the element back to **Window**.

## Set the installation

The review offers **Set as the Model's default installation** for the project's default Psi-Install Type. It is
ticked when your model has no default yet.

PH-Navigator does not hold an install depth, and a new model starts with a default of 0. An amber mark shows until
you type one: open the **Psi-Install Types** tab of the **Library** and set **Depth**. A Window Type can also have
its own. The **Export** tab warns about Window Types that would export with a depth of 0. The warning does not stop
the export.

## What does not come across

These stay in PH-Navigator:

- Evidence and its assignments
- Moisture properties of a Material, such as its vapor resistance
- The sill height of an opening
- Whole-window ratings, such as an NFRC U-value
- What a window element exports as, when it is not a window
- An Assembly's type, where PH-Composer has no matching one
- Rooms, equipment, thermal bridges and the project's other tables

A row is left out, and shown as **Cannot import**, when:

- an edge of a window element is partly shared with another element
- the installation product it uses has no psi-value
- a value it needs is missing or not valid

Correct the row in PH-Navigator, save a new version and choose **Use a newer file**.
