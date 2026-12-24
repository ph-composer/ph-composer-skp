# Excluded SketchUp tags: decisions

DATE: 2026-12-24
STATUS: Decided. The maintainer approved the mockup on 2026-12-24, with CT-M1 to CT-M12 as drawn and both questions as recommended
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#949](https://github.com/ph-composer/ph-composer-skp/issues/949)

## Decided

From the issue's [plan comment](https://github.com/ph-composer/ph-composer-skp/issues/949#issuecomment-8038358977).

| Id | Decision |
| --- | --- |
| CT-D1 | The setting is stored in the Model. There is no office default on this computer |
| CT-D2 | It names SketchUp tags and tag folders by persistent id, with the name kept for display. A rename changes nothing |
| CT-D3 | A folder covers the tags and folders inside it, later ones too |
| CT-D4 | A deleted tag or folder excludes nothing and shows as missing, with Remove |
| CT-D5 | A Group that holds PH-Composer data, itself or deeper inside, is always read, with a warning that names both. Marked shading still exports, with the same warning |
| CT-D6 | It applies to Groups and components outside every Zone. Nothing inside a Zone is excluded. Loose Edges at the Model root cannot be |
| CT-D7 | Marking an underlay stays separate. Placement, the grid check and the underlay list still need the mark |
| CT-D8 | One change is one Undo step. The setting does not travel with copied geometry, and every Building Version shares it |
| CT-D9 | A suggestion before an export names the actual tags and their Edge counts. It shows once per Model, can be dismissed, and excludes nothing without a click |
| CT-D10 | The panel is built only after this mockup is approved |

## Chosen in the mockup, approved 2026-12-24

| Id | Choice | Why |
| --- | --- | --- |
| CT-M1 | Setup gets two grey bands, **This Model** first, then **This computer**, each saying where its settings are kept | The two must not be confused, and a tinted band is quieter than cards |
| CT-M2 | The chosen tags and the warning show in Setup itself. Only choosing opens a dialog | What is excluded should be readable without a click. A Setup entry today is one line and one button, so CT-4 needs a new kind of section |
| CT-M3 | The dialog applies once, on its button, not on each tick | Several ticks stay one change and one Undo step |
| CT-M4 | A ticked folder locks the tags inside it. Ticking every tag does not tick the folder | Only the folder covers tags added later, so the two must not look the same |
| CT-M5 | Setup and the dialog count Groups. Only the suggestion counts Edges | Counting Edges means reading the drawings, which this feature exists to avoid |
| CT-M6 | Untagged is not in the list | Choosing it would exclude most of a Model |
| CT-M7 | The words are "SketchUp tag" and "excluded" | Tag alone already means an equipment item's name in PH-Composer |
| CT-M8 | The warning shows in Setup and under Worth checking on Export. It never blocks an export | The person exporting may never open Setup |
| CT-M9 | The suggestion is a grey box above the export buttons, not an amber one or a pop-up | It is an offer. Nothing is wrong, and Export stays the main button. Cost: at the smallest panel, 360 by 520, the export buttons are below it and need a scroll |
| CT-M10 | With no Model open, the panel's page of today covers Setup, the computer's settings included | It is how the panel works now. Keeping This computer in reach without a Model would be a separate change |
| CT-M11 | A missing row shows the name the tag or folder had when it was chosen | A later rename shows while it exists. Keeping the stored name current would mean writing to the Model on a rename. So a folder renamed and then deleted shows its old name |
| CT-M12 | **Don't suggest again** is stored in the Model as its own Undo step | Everyone who opens the file gets the same answer, and Undo brings the suggestion back |

## Questions, answered 2026-12-24 as recommended

| Id | Question | Answer |
| --- | --- | --- |
| CT-Q1 | If the user exports without answering the suggestion, has it been shown "once"? | No. Keep it on the Export tab until they exclude or dismiss, and store only that answer. Otherwise an export would have to write to the Model to remember it was shown |
| CT-Q2 | When every tag in a folder qualifies, should the suggestion exclude the folder or the tags? | The tags it names, as drawn. A click then covers exactly what was read. The folder, which also covers later tags, is one step away in **Choose tags…** |
