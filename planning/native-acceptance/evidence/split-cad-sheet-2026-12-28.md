# Split a CAD sheet into views: CU07 and CU08

DATE: 2026-12-28
STATUS: CU07 and CU08 passed.
ISSUE: [#1036](https://github.com/ph-composer/ph-composer-skp/issues/1036)

## CU07

SketchUp 26.1.188 on macOS, commit `2975f20666b2`, package SHA-256 `6544e98f08e6db53c259e4ad8b032d735f3f8319dbe42eaaa8b8cee027016a0a`, in a fresh process with a blank Model.
The development bridge called the public operations and read the Model back in separate calls. The drawing was a
synthetic DXF sheet of 45 lines: a plan with an arc, an elevation with a block placed twice, a border
and a text label. The file was chosen without the native picker, which CU03 covers.

| Assertion | Observed |
| --- | --- |
| split | A box with no line refused `underlay.empty` and changed nothing. Two boxes gave two locked Groups of 29 and 12 Edges on their own tags, with the sheet's file name and checksum. The 4 border lines were left out. Each view read the same lines the sheet read for its box |
| rollback | A failure forced at the second view answered `rolled_back`. The sheet kept its lock and tag, and no Group, tag or definition of the first view stayed |
| undo-redo | One Undo brought back the sheet with its id, lock and tag. One Redo gave both views again |
| place | The elevation, fitted with points read on the sheet, stood 1 to 1 from (0, 0, 3.2) to (9.144, 0, 6.4) m |
| reopen | Both views, the placement, file name, checksum and line counts were the same after save and reopen |

## CU08

SketchUp 26.1.188 on macOS, commit `375f23fbb343`, package SHA-256 `8758c797f0a3283274015b9d21971d5a580a4e4783722b266518e35e9beb7aa5`,
in a fresh process with a blank Model. `tools/hostkit/native_pointer.swift` posted every click, pointer move and the Escape
to macOS, with SketchUp in front, and SketchUp delivered them to the dialog and the tool. No tool method was called through the
bridge. The drawing was a synthetic DXF sheet of 24 lines: a plan, an elevation and a border.

| Assertion | Observed |
| --- | --- |
| import-in-dialog | **Import drawing…**, clicked in the dialog, imported the sheet as one locked Group and opened the **Place** step. The Open panel was answered by a stand-in, since CU03 covers the native picker |
| box-follows-pointer | Window captures at five pointer positions showed the box from the first corner to the pointer. The tool's own reading of the pointer was within 30 mm of each target, about one pixel on a drawing 36 m wide |
| escape-takes-corner-back | One Escape after the first corner removed the box, left a cross at the pointer and kept the tool picking |
| two-named-views | Four corners on blank paper gave rows of 7 and 13 lines, named First floor and South. **Split into 2 views** left two locked Groups on their own tags with those counts, and the message "Split A-301 into 2 views. Not in any view: 4 lines." |

The bridge set the camera to look straight down after the import. It also read the tool and the page. The names were typed with
key events sent to SketchUp. The run was in two parts: the first stopped when the driver's typed name came out empty, which was
a fault in the driver, and the second went on from the same open step.

After a click in the dialog, the first click in the viewport only made the Model window active, both times. The second click
took the corner.
