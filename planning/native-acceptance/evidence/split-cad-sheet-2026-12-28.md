# Split a CAD sheet into views: CU07

DATE: 2026-12-28
STATUS: CU07 passed. CU08 is owed.
ISSUE: [#1036](https://github.com/ph-composer/ph-composer-skp/issues/1036)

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

## CU08 is owed

CU08 needs a real pointer in the viewport. On the branch builds, the dialog's own buttons and simulated tool clicks
split a sheet from end to end, and SketchUp's draw callback ran for a box larger than the drawing
([results](https://github.com/ph-composer/ph-composer-skp/pull/1041#issuecomment-8169360026)). Nobody has yet seen
the box follow a real pointer.
