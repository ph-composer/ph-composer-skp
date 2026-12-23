# CAD underlays: decisions

DATE: 2026-12-16
STATUS: Implemented. The CU02 investigation closed with [#912](https://github.com/ph-composer/ph-composer-skp/issues/912). Excluding CAD by tag follows in [#949](https://github.com/ph-composer/ph-composer-skp/issues/949). See [stage results](README.md#stages).
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#798](https://github.com/ph-composer/ph-composer-skp/issues/798)

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| CU-D1 | SketchUp's own importer reads the file | A DXF reader in PH-Composer | It reads DXF and DWG and is kept up by Trimble. A reader of our own would be large and would never read DWG |
| CU-D2 | Measure the importer first (CU-S1) | Building on the documentation | The documentation says nothing of Undo, dialogs or macOS, and this repository has measured none of it |
| CU-D3 | One drawing per file, one file at a time | Splitting sheets; a batch | Two drawings on a sheet need two fits. Splitting is cleaning, which is out of scope |
| CU-D4 | Two picked points set position, turn and scale together | A units choice on import; three points; separate move, rotate and scale | SketchUp's documented DXF and DWG options have no units. Two points fix all a flat drawing needs, with no stretch |
| CU-D5 | A scale within 0.1% of 1, or of a unit slip, is taken as exactly that | Always using the measured scale | A pick a hair off would otherwise scale the whole drawing |
| CU-D6 | Elevations and sections are placed by the same two points, level in the drawing | Picking a wall Face; typing a plane | The user has the plan already and can pick the same two grid lines on it. It fixes the facing too |
| CU-D7 | An upright drawing can never be mirrored | Offering a flip | A mirrored elevation looks right and puts every window in the wrong place |
| CU-D8 | The height is typed | Taking it from a Level | A Level holds no height |
| CU-D9 | An underlay carries its own mark, and a scan stops at a marked Group | Relying on #789 alone; a tag name | #789 skips Groups that hold no records. The mark is itself a record, and someone can draw anything inside the Group. A tag can be renamed |
| CU-D10 | The mark claims the Group and does not end the Building Versions walk as other claims do | The default for a claiming record | That default would list the drawing as building geometry left outside, and offer to move it into a version |
| CU-D11 | Underlays sit at the Model root | Inside the active Building Version | A version copy would copy 100,000 edges |
| CU-D12 | Faces, text and the file's layers are dropped | Keeping them | Faces would take the Classify and Place tools' picks. An architect's file can bring hundreds of tags |
| CU-D13 | Height and plane show in the list, and the points are stored | Only the Group's position | **Place again** starts from them |
| CU-D14 | The file's name and checksum are stored, never its folder | The full path | No file location is kept in a Model anywhere else |
| CU-D15 | The grid is typed or picked once and kept in the Model | Reading it from grid bubbles | Bubble text is often lost in cleaning, and each office draws it differently |
| CU-D16 | The check reports and never moves a drawing | Snapping to the grid | The nearest line may be a wall. The user decides |
| CU-D17 | A dialog from the Zones page | A tab of its own; the Setup tab | It is used for an hour at the start of a project. Setup is for this computer, not the Model |

## Import route

CU-S1 selected **A**. The definition import joins the action's Undo step. Use a temporary copy to
keep the source directory private. See [measurements](README.md#importer-measurement).
